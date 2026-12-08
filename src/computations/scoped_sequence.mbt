///|
/// Built-in `ScopedSequence` computation handle (`D-05`, `REQ-05`):
/// - Event-based monotonic sequence allocator mounted on `ComputationTarget::Property`.
/// - Phase A (`compute_full`): checks `match_exp`, resolves multi-dimensional `scope`
///   (`ScalarScope` with strict scalar typing & `RefScope` with dotted/relation path
///   resolution), optionally seeds from `initialize_from` on first encounter of a scope,
///   and atomically allocates the next monotonic number via `ERStorage`'s transactional
///   `atomic_compare_and_set_global_in_tx` + `atomic_increment_global_in_tx` primitives
///   under `__axiom_seq__:<seq_name>:<canonical_scope_json>`.
/// - Phase B (`resolve_target_ids` + `apply_event`): inspects the original `Create`
///   event snapshot to enforce `allow_manual_value` (rejecting manual values when false
///   and validating finite numeric manual values without consuming the sequence counter
///   when true) while strictly skipping normal empty-value creates so no double allocation
///   ever occurs.

///|
/// Transactional Phase-A -> Phase-B coordination state persisted strictly inside
/// `_RealDictionary_` (`__axiom_seq_pa__:<handle_id>:<rid>`, per `D-01`) so every
/// SQL `ROLLBACK` and `ROLLBACK TO SAVEPOINT` rolls it back atomically with zero
/// in-memory state on `ScopedSequenceHandle`.
#derive(Eq)
priv enum ViewPhaseAState {
  Untouched
  Pending
  Restorable
  Confirmed
  ConfirmedDirty
  AssumedInit
  AssumedInitUsed
}

///|
priv struct ViewPhaseANote {
  tx_id : Int64
  allocated : Int64
  prev_marker : Int64?
  state : ViewPhaseAState
}

///|
/// Single authoritative dynamic-view physical-delete tracker used identically at
/// construction time (`from_table_map`) and at runtime (`resolve_target_ids`,
/// `compute_full`, `apply_event`).
///
/// Returns `Some((delete_source_names, is_relation))` ONLY when `host_entity` is a
/// genuinely re-enterable view (i.e. NOT an ordinary physical table and NOT a concrete
/// input of a `MergedEntity`/`MergedRelation`, whose discriminator `__entity_type` is
/// immutable so `Create` is always a brand-new physical insert and never a view re-entry).
///
/// For non-synthetic physical bases, `delete_source_names` is `[resolved_base_name]`.
/// For synthetic merged bases (`__<Top>_base`, whose events are suppressed by
/// `ERStorage::push_mutation_event`), `delete_source_names` is the sorted list of
/// non-synthetic concrete input names backing `host_entity`, since every physical row
/// deletion emits a `Delete` event on its immutable concrete input.
fn view_delete_sources_for_host(
  tm : @storage.EntityToTableMap,
  host_entity : String,
) -> (Array[String], Bool)? {
  if tm.get_merged_entity_input(host_entity) is Some(_) ||
    tm.get_merged_relation_input(host_entity) is Some(_) {
    return None
  }
  match tm.get_view(host_entity) {
    Some(v) if v.resolved_base_name != host_entity => {
      let base_name = v.resolved_base_name
      if !tm.is_synthetic_record(base_name) {
        Some(([base_name], v.base_is_relation))
      } else {
        let concrete : Array[String] = []
        if v.base_is_relation {
          match tm.resolve_merged_relation_input(host_entity) {
            Some(inp) => concrete.push(inp.input_name)
            None =>
              tm.merged_relation_inputs.each(fn(cname, inp) {
                if inp.physical_base_name == base_name {
                  push_unique_str(concrete, cname)
                }
              })
          }
        } else {
          match tm.resolve_merged_entity_input(host_entity) {
            Some(inp) => concrete.push(inp.input_name)
            None =>
              tm.merged_entity_inputs.each(fn(cname, inp) {
                if inp.physical_base_name == base_name {
                  push_unique_str(concrete, cname)
                }
              })
          }
        }
        concrete.sort()
        Some((concrete, v.base_is_relation))
      }
    }
    _ => None
  }
}

///|
pub struct ScopedSequenceHandle {
  priv handle_id : String
  priv target_scope : @runtime.ComputationTarget
  priv host_entity : String
  priv host_property : String
  priv view_delete_sources : Array[String]
  priv view_base_is_relation : Bool
  priv spec : @core.ScopedSequenceSpec
  trace : ExecutionTrace
}

///|
fn ScopedSequenceHandle::from_table_map(
  id : String,
  target : @runtime.ComputationTarget,
  spec : @core.ScopedSequenceSpec,
  table_map : @storage.EntityToTableMap?,
  trace : ExecutionTrace,
) -> ScopedSequenceHandle raise @runtime.RuntimeError {
  let (host_entity, host_property) = match target {
    @runtime.ComputationTarget::Property(entity~, property~) =>
      (entity, property)
    _ =>
      raise @runtime.RuntimeError::ComputationFailed(
        computation=id,
        message="ScopedSequence '" +
          spec.name +
          "' must be mounted on a Property target",
      )
  }
  if spec.name.length() == 0 {
    raise @runtime.RuntimeError::ComputationFailed(
      computation=id,
      message="ScopedSequence requires a non-empty name",
    )
  }
  if spec.scope.length() == 0 {
    raise @runtime.RuntimeError::ComputationFailed(
      computation=id,
      message="ScopedSequence '" + spec.name + "' requires a non-empty scope",
    )
  }
  if spec.step <= 0L {
    raise @runtime.RuntimeError::ComputationFailed(
      computation=id,
      message="ScopedSequence '" +
        spec.name +
        "' step must be strictly positive (> 0)",
    )
  }
  match spec.match_exp {
    Some(expr) =>
      for rk in expr.referenced_keys() {
        if top_level_segment(rk) == host_property {
          raise @runtime.RuntimeError::ComputationFailed(
            computation=id,
            message="ScopedSequence.match_exp for " +
              host_entity +
              "." +
              host_property +
              " cannot reference target sequence property '" +
              host_property +
              "'",
          )
        }
      }
    None => ()
  }
  let (view_delete_sources, view_base_is_relation) = match table_map {
    Some(tm) =>
      match view_delete_sources_for_host(tm, host_entity) {
        Some((del_sources, is_rel)) => (del_sources, is_rel)
        None => ([], false)
      }
    None => ([], false)
  }
  {
    handle_id: id,
    target_scope: target,
    host_entity,
    host_property,
    view_delete_sources,
    view_base_is_relation,
    spec,
    trace,
  }
}

///|
pub fn ScopedSequenceHandle::new(
  id : String,
  target : @runtime.ComputationTarget,
  spec : @core.ScopedSequenceSpec,
  schema~ : @core.Schema? = None,
  trace~ : ExecutionTrace? = None,
) -> ScopedSequenceHandle raise @runtime.RuntimeError {
  let table_map = match schema {
    Some(s) => Some(@storage.EntityToTableMap::from_schema(s))
    None => None
  }
  let resolved_trace = match trace {
    Some(t) => t
    None => ExecutionTrace::new()
  }
  ScopedSequenceHandle::from_table_map(
    id, target, spec, table_map, resolved_trace,
  )
}

///|
fn canonicalize_json_for_scope(val : Json) -> Json {
  match val {
    Object(map) => {
      let keys : Array[String] = []
      map.each(fn(k, _v) { keys.push(k) })
      keys.sort()
      let sorted : Map[String, Json] = Map([])
      for k in keys {
        match map.get(k) {
          Some(v) => sorted.set(k, canonicalize_json_for_scope(v))
          None => ()
        }
      }
      Json::object(sorted)
    }
    Array(items) => Json::array(items.map(canonicalize_json_for_scope))
    Number(n, ..) => if n == 0.0 { Json::number(0.0) } else { Json::number(n) }
    other => other
  }
}

///|
fn hex_nibble(n : Int32) -> Char {
  match n {
    0 => '0'
    1 => '1'
    2 => '2'
    3 => '3'
    4 => '4'
    5 => '5'
    6 => '6'
    7 => '7'
    8 => '8'
    9 => '9'
    10 => 'a'
    11 => 'b'
    12 => 'c'
    13 => 'd'
    14 => 'e'
    _ => 'f'
  }
}

///|
fn bytes_to_hex(bs : Bytes) -> String {
  let buf = StringBuilder()
  for b in bs {
    let iv = b.to_int()
    buf.write_char(hex_nibble((iv >> 4) & 0xf))
    buf.write_char(hex_nibble(iv & 0xf))
  }
  buf.to_string()
}

///|
fn extract_ref_scope_value(
  rec : @storage.Record,
  path : String,
) -> @driver.SqlValue? {
  match extract_value_from_hydrated_record(rec, path) {
    Some(v) => return Some(v)
    None => ()
  }
  if !path.has_suffix(".id") {
    match extract_value_from_hydrated_record(rec, path + ".id") {
      Some(v) => return Some(v)
      None => ()
    }
  }
  None
}

///|
fn extract_ref_id_checked(
  handle_id : String,
  scope_name : String,
  raw : @driver.SqlValue?,
) -> String raise @runtime.RuntimeError {
  match raw {
    Some(@driver.SqlValue::Text(s)) => {
      let trimmed = s.trim().to_owned()
      if trimmed.has_prefix("{") {
        let parsed = @json.parse(trimmed) catch {
          _ =>
            if s.length() > 0 {
              return s
            } else {
              raise @runtime.RuntimeError::ComputationFailed(
                computation=handle_id,
                message="ScopedSequence ref scope '" +
                  scope_name +
                  "' must be a non-empty id",
              )
            }
        }
        match parsed {
          Object(obj) =>
            match obj.get("id") {
              Some(String(id_s)) if id_s.length() > 0 => return id_s
              Some(Number(n, ..)) => {
                let iv = n.to_int64()
                if iv.to_double() == n {
                  return iv.to_string()
                }
                raise @runtime.RuntimeError::ComputationFailed(
                  computation=handle_id,
                  message="ScopedSequence ref scope '" +
                    scope_name +
                    "' embedded JSON id must be a string or integer",
                )
              }
              _ =>
                raise @runtime.RuntimeError::ComputationFailed(
                  computation=handle_id,
                  message="ScopedSequence ref scope '" +
                    scope_name +
                    "' JSON object is missing a valid id field",
                )
            }
          _ =>
            if s.length() > 0 {
              return s
            } else {
              raise @runtime.RuntimeError::ComputationFailed(
                computation=handle_id,
                message="ScopedSequence ref scope '" +
                  scope_name +
                  "' must be a non-empty id",
              )
            }
        }
      }
      if s.length() == 0 {
        raise @runtime.RuntimeError::ComputationFailed(
          computation=handle_id,
          message="ScopedSequence ref scope '" +
            scope_name +
            "' must be a non-empty id",
        )
      }
      s
    }
    Some(@driver.SqlValue::Int(i)) => i.to_string()
    None | Some(@driver.SqlValue::Null) =>
      raise @runtime.RuntimeError::ComputationFailed(
        computation=handle_id,
        message="ScopedSequence ref scope '" + scope_name + "' is missing",
      )
    Some(_) =>
      raise @runtime.RuntimeError::ComputationFailed(
        computation=handle_id,
        message="ScopedSequence ref scope '" +
          scope_name +
          "' must be an id string or integer",
      )
  }
}

///|
fn encode_scope_item_json(
  handle_id : String,
  item : @core.ScopedSequenceScopeItem,
  rec : @storage.Record,
  override_path : String?,
) -> Json raise @runtime.RuntimeError {
  match item {
    @core.ScopedSequenceScopeItem::ScalarScope(name~, scalar_type~, path~) => {
      let eff_path = override_path.unwrap_or(path)
      let raw = extract_value_from_hydrated_record(rec, eff_path)
      match raw {
        None | Some(@driver.SqlValue::Null) =>
          raise @runtime.RuntimeError::ComputationFailed(
            computation=handle_id,
            message="ScopedSequence scalar scope '" +
              name +
              "' at path '" +
              eff_path +
              "' is missing",
          )
        Some(v) =>
          match scalar_type {
            @core.ScalarType::String =>
              match v {
                @driver.SqlValue::Text(s) =>
                  Json::array([
                    Json::string(name),
                    Json::string("string"),
                    Json::string(s),
                  ])
                _ =>
                  raise @runtime.RuntimeError::ComputationFailed(
                    computation=handle_id,
                    message="ScopedSequence scope '" +
                      name +
                      "' must be a string",
                  )
              }
            @core.ScalarType::Id =>
              match v {
                @driver.SqlValue::Text(s) if s.length() > 0 =>
                  Json::array([
                    Json::string(name),
                    Json::string("id"),
                    Json::string(s),
                  ])
                @driver.SqlValue::Int(i) =>
                  Json::array([
                    Json::string(name),
                    Json::string("id"),
                    Json::string(i.to_string()),
                  ])
                _ =>
                  raise @runtime.RuntimeError::ComputationFailed(
                    computation=handle_id,
                    message="ScopedSequence scope '" +
                      name +
                      "' must be a non-empty id",
                  )
              }
            @core.ScalarType::Int | @core.ScalarType::Timestamp =>
              match v {
                @driver.SqlValue::Int(i) =>
                  Json::array([
                    Json::string(name),
                    Json::string(scalar_type.as_str()),
                    Json::string(i.to_string()),
                  ])
                _ =>
                  raise @runtime.RuntimeError::ComputationFailed(
                    computation=handle_id,
                    message="ScopedSequence scope '" +
                      name +
                      "' must be an integer",
                  )
              }
            @core.ScalarType::Float =>
              match v {
                @driver.SqlValue::Float(f) => {
                  if f.is_nan() || f.is_inf() {
                    raise @runtime.RuntimeError::ComputationFailed(
                      computation=handle_id,
                      message="ScopedSequence scope '" +
                        name +
                        "' must be a finite float",
                    )
                  }
                  let norm = if f == 0.0 { 0.0 } else { f }
                  Json::array([
                    Json::string(name),
                    Json::string("float"),
                    Json::number(norm),
                  ])
                }
                @driver.SqlValue::Int(i) => {
                  let f = i.to_double()
                  let norm = if f == 0.0 { 0.0 } else { f }
                  Json::array([
                    Json::string(name),
                    Json::string("float"),
                    Json::number(norm),
                  ])
                }
                _ =>
                  raise @runtime.RuntimeError::ComputationFailed(
                    computation=handle_id,
                    message="ScopedSequence scope '" +
                      name +
                      "' must be a finite number",
                  )
              }
            @core.ScalarType::Boolean =>
              match v {
                @driver.SqlValue::Bool(b) =>
                  Json::array([
                    Json::string(name),
                    Json::string("boolean"),
                    Json::boolean(b),
                  ])
                _ =>
                  raise @runtime.RuntimeError::ComputationFailed(
                    computation=handle_id,
                    message="ScopedSequence scope '" +
                      name +
                      "' must be a boolean",
                  )
              }
            @core.ScalarType::Json =>
              match v {
                @driver.SqlValue::Text(raw_json) => {
                  let parsed = @json.parse(raw_json) catch {
                    _ =>
                      raise @runtime.RuntimeError::ComputationFailed(
                        computation=handle_id,
                        message="ScopedSequence scope '" +
                          name +
                          "' contains invalid JSON",
                      )
                  }
                  let canonical = canonicalize_json_for_scope(parsed)
                  Json::array([
                    Json::string(name),
                    Json::string("json"),
                    canonical,
                  ])
                }
                _ =>
                  raise @runtime.RuntimeError::ComputationFailed(
                    computation=handle_id,
                    message="ScopedSequence scope '" +
                      name +
                      "' must be a JSON value",
                  )
              }
            @core.ScalarType::Bytes =>
              match v {
                @driver.SqlValue::Bytes(bs) =>
                  Json::array([
                    Json::string(name),
                    Json::string("bytes"),
                    Json::string(bytes_to_hex(bs)),
                  ])
                _ =>
                  raise @runtime.RuntimeError::ComputationFailed(
                    computation=handle_id,
                    message="ScopedSequence scope '" + name + "' must be bytes",
                  )
              }
          }
      }
    }
    @core.ScopedSequenceScopeItem::RefScope(name~, base_entity~, path~) => {
      let eff_path = override_path.unwrap_or(path)
      let raw = extract_ref_scope_value(rec, eff_path)
      let id_str = extract_ref_id_checked(handle_id, name, raw)
      Json::array([
        Json::string(name),
        Json::string("ref"),
        Json::string(base_entity),
        Json::string(id_str),
      ])
    }
  }
}

///|
fn lookup_scope_override_path(
  scope_paths : Array[(String, String)]?,
  scope_name : String,
) -> String? {
  match scope_paths {
    None => None
    Some(pairs) => {
      for pair in pairs {
        if pair.0 == scope_name {
          return Some(pair.1)
        }
      }
      None
    }
  }
}

///|
fn resolve_canonical_scope_json(
  handle_id : String,
  scope : Array[@core.ScopedSequenceScopeItem],
  rec : @storage.Record,
  scope_paths_override~ : Array[(String, String)]? = None,
) -> String raise @runtime.RuntimeError {
  let encoded : Array[Json] = []
  for item in scope {
    let item_name = match item {
      @core.ScopedSequenceScopeItem::ScalarScope(name~, ..) => name
      @core.ScopedSequenceScopeItem::RefScope(name~, ..) => name
    }
    let ov = lookup_scope_override_path(scope_paths_override, item_name)
    encoded.push(encode_scope_item_json(handle_id, item, rec, ov))
  }
  Json::array(encoded).stringify()
}

///|
fn seq_counter_key(seq_name : String, canonical_scope_json : String) -> String {
  "__axiom_seq__:" + seq_name + ":" + canonical_scope_json
}

///|
fn seq_view_alloc_marker_key(handle_id : String, rid : String) -> String {
  "__axiom_seq_alloc__:" + handle_id + ":" + rid
}

///|
fn seq_view_pa_note_key(handle_id : String, rid : String) -> String {
  "__axiom_seq_pa__:" + handle_id + ":" + rid
}

///|
fn collect_scope_hydrate_paths(
  scope : Array[@core.ScopedSequenceScopeItem],
  match_exp : @core.BoolExp?,
  scope_paths_override~ : Array[(String, String)]? = None,
  extra_path~ : String? = None,
) -> Array[String] {
  let paths : Array[String] = []
  for item in scope {
    match item {
      @core.ScopedSequenceScopeItem::ScalarScope(name~, path~, ..) => {
        let eff = lookup_scope_override_path(scope_paths_override, name).unwrap_or(
          path,
        )
        push_unique_str(paths, eff)
      }
      @core.ScopedSequenceScopeItem::RefScope(name~, path~, ..) => {
        let eff = lookup_scope_override_path(scope_paths_override, name).unwrap_or(
          path,
        )
        push_unique_str(paths, eff)
        if !eff.has_suffix(".id") {
          push_unique_str(paths, eff + ".id")
        }
      }
    }
  }
  match match_exp {
    Some(expr) =>
      for rk in expr.referenced_keys() {
        push_unique_str(paths, rk)
      }
    None => ()
  }
  match extra_path {
    Some(p) => push_unique_str(paths, p)
    None => ()
  }
  paths
}

///|
/// Evaluates `expr` against a single persisted record `(record_name, rid)` inside
/// `ctx.tx` with full SQL 3VL fidelity (local columns, JSON dot-paths, to-one/to-many
/// relation hops, relation `source.*`/`target.*`, and ordered `Null` comparisons).
async fn record_matches_bool_exp_in_tx(
  ctx : @runtime.ComputationContext,
  record_name : String,
  hydrated_rec : @storage.Record,
  rid : String,
  expr : @core.BoolExp,
) -> Bool raise @runtime.RuntimeError {
  let tm = ctx.storage.table_map
  if tm.is_relation_or_relation_view(record_name) {
    let (source_entity, target_entity) = resolve_relation_logical_endpoints(
      tm, record_name,
    )
    let src_ids : Array[String] = match
      record_field_id(hydrated_rec, "source_id") {
      Some(sid) => [sid]
      None => []
    }
    let tgt_ids : Array[String] = match
      record_field_id(hydrated_rec, "target_id") {
      Some(tid) => [tid]
      None => []
    }
    let pre = precompute_unbound_relation_nested_atoms(
      ctx, source_entity, src_ids, target_entity, tgt_ids, expr,
    )
    let sid = if src_ids.length() > 0 { src_ids[0] } else { "" }
    let tid = if tgt_ids.length() > 0 { tgt_ids[0] } else { "" }
    let wrapped = wrap_link_record_prefixes(hydrated_rec)
    let mut atom_idx : Int32 = 0
    eval_bool_exp_with_atom_eval(expr, fn(atom) {
      let cur = atom_idx
      atom_idx = atom_idx + 1
      if cur < pre.length() {
        match pre[cur] {
          Some((side, sets)) => {
            let ep_id = if side == "source" { sid } else { tid }
            return lookup_precomputed_atom_tri(sets, ep_id)
          }
          None => ()
        }
      }
      eval_match_op_tri(extract_field_from_record(wrapped, atom.key), atom.op)
    })
  } else if bool_exp_all_atoms_sql_compilable(tm, record_name, expr) {
    let compiled = @storage.bool_exp_to_match_exp(expr)
    let combined = @storage.MatchExp::And(
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
      compiled,
    )
    ctx.find_one(record_name, combined) is Some(_)
  } else {
    let pre = precompute_entity_atoms(ctx, record_name, [rid], expr)
    let mut atom_idx : Int32 = 0
    eval_bool_exp_with_atom_eval(expr, fn(atom) {
      let cur = atom_idx
      atom_idx = atom_idx + 1
      if cur < pre.length() {
        match pre[cur] {
          Some(sets) => return lookup_precomputed_atom_tri(sets, rid)
          None => ()
        }
      }
      eval_match_op_tri(
        extract_field_from_record(hydrated_rec, atom.key),
        atom.op,
      )
    })
  }
}

///|
fn validate_manual_sequence_value(
  handle_id : String,
  host_entity : String,
  host_property : String,
  val : @driver.SqlValue,
) -> Unit raise @runtime.RuntimeError {
  match val {
    @driver.SqlValue::Int(_) => ()
    @driver.SqlValue::Float(f) =>
      if f.is_nan() || f.is_inf() {
        raise @runtime.RuntimeError::ComputationFailed(
          computation=handle_id,
          message="ScopedSequence property " +
            host_entity +
            "." +
            host_property +
            " manual value must be a finite number",
        )
      }
    _ =>
      raise @runtime.RuntimeError::ComputationFailed(
        computation=handle_id,
        message="ScopedSequence property " +
          host_entity +
          "." +
          host_property +
          " manual value must be a finite number",
      )
  }
}

///|
async fn ScopedSequenceHandle::compute_seed_from_initializer(
  self : ScopedSequenceHandle,
  ctx : @runtime.ComputationContext,
  init : @core.ScopedSequenceInitializer,
  target_scope_json : String,
) -> Int64? raise @runtime.RuntimeError {
  let tm = ctx.storage.table_map
  let init_paths = collect_scope_hydrate_paths(
    self.spec.scope,
    init.match_exp,
    scope_paths_override=Some(init.scope_paths),
    extra_path=Some(init.value_path),
  )
  let rows = if tm.is_relation_or_relation_view(init.record_name) {
    filter_relation_records_in_tx(
      ctx,
      init.record_name,
      init_paths,
      init.match_exp,
    )
  } else {
    filter_entity_records_in_tx(
      ctx,
      init.record_name,
      init_paths,
      init.match_exp,
    )
  }
  let mut max_val : Int64? = None
  for row in rows {
    let row_scope_opt : String? = Some(
      resolve_canonical_scope_json(
        self.handle_id,
        self.spec.scope,
        row,
        scope_paths_override=Some(init.scope_paths),
      ),
    ) catch {
      _ => None
    }
    match row_scope_opt {
      Some(row_scope) if row_scope == target_scope_json => {
        let num_opt : Int64? = match
          extract_value_from_hydrated_record(row, init.value_path) {
          Some(@driver.SqlValue::Int(i)) => Some(i)
          Some(@driver.SqlValue::Float(f)) if !f.is_nan() && !f.is_inf() =>
            Some(f.floor().to_int64())
          _ => None
        }
        match num_opt {
          Some(v) =>
            match max_val {
              None => max_val = Some(v)
              Some(cur) => if v > cur { max_val = Some(v) }
            }
          None => ()
        }
      }
      _ => ()
    }
  }
  max_val
}

///|
async fn ScopedSequenceHandle::allocate_next_in_tx(
  self : ScopedSequenceHandle,
  ctx : @runtime.ComputationContext,
  canonical_scope_json : String,
) -> Int64 raise @runtime.RuntimeError {
  let counter_key = seq_counter_key(self.spec.name, canonical_scope_json)
  let existing = ctx.get_global_value(counter_key)
  let mut seeded_by_concurrent_tx = false
  match existing {
    Some(@driver.SqlValue::Int(_)) => ()
    _ => {
      let mut seed_before_first = self.spec.initial_value - self.spec.step
      match self.spec.initialize_from {
        Some(init) =>
          match
            self.compute_seed_from_initializer(ctx, init, canonical_scope_json) {
            Some(max_existing) =>
              if max_existing > seed_before_first {
                seed_before_first = max_existing
              }
            None => ()
          }
        None => ()
      }
      // Step A: Atomic first-write seed via INSERT ... ON CONFLICT ("key") DO NOTHING.
      // Concurrent racers on a brand-new scope block on the PK lock until the first
      // transaction commits (returning false) or rolls back (letting the next racer seed).
      let inserted_seed = ctx.storage.atomic_compare_and_set_global_in_tx(
        ctx.tx,
        counter_key,
        @driver.SqlValue::Null,
        @driver.SqlValue::Int(seed_before_first),
        default_value=Some(@driver.SqlValue::Null),
      ) catch {
        err => raise @runtime.RuntimeError::Storage(err)
      }
      if !inserted_seed {
        seeded_by_concurrent_tx = true
      }
    }
  }

  // Step B: Row-locked atomic increment returning the exact allocated value.
  let next_val = ctx.storage.atomic_increment_global_in_tx(
    ctx.tx,
    counter_key,
    @driver.SqlValue::Int(self.spec.step),
  ) catch {
    @storage.StorageError::InvalidRecord(msg) if seeded_by_concurrent_tx =>
      // Under PostgreSQL SERIALIZABLE isolation, a concurrent transaction may have
      // committed the brand-new counter row after this snapshot began, causing Step B's
      // UPDATE to see 0 rows in the stale snapshot. Surface as RetryableWriteConflict
      // so Controller::dispatch retries cleanly.
      raise @runtime.RuntimeError::RetryableWriteConflict(
        reason="ScopedSequence '" +
          self.spec.name +
          "' concurrent scope initialization conflict: " +
          msg,
      )
    err => raise @runtime.RuntimeError::Storage(err)
  }
  match next_val {
    @driver.SqlValue::Int(allocated) => allocated
    _ =>
      raise @runtime.RuntimeError::ComputationFailed(
        computation=self.handle_id,
        message="ScopedSequence '" +
          self.spec.name +
          "' atomic increment returned non-integer value",
      )
  }
}

///|
pub impl @runtime.ComputationHandle for ScopedSequenceHandle with fn id(self) {
  self.handle_id
}

///|
pub impl @runtime.ComputationHandle for ScopedSequenceHandle with fn target(
  self,
) {
  self.target_scope
}

///|
pub impl @runtime.ComputationHandle for ScopedSequenceHandle with fn kind(_self) {
  @runtime.ComputationKind::EventBased
}

///|
pub impl @runtime.ComputationHandle for ScopedSequenceHandle with fn data_dep_sources(
  _self,
) {
  []
}

///|
/// Reads the committed view allocation marker stored under
/// `__axiom_seq_alloc__:<handle_id>:<rid>`.
/// Returns `Some(allocated_value)` when live, or `None` when absent/cleared.
/// Never stores or relies on any cross-transaction pending state.
async fn read_view_alloc_marker_in_tx(
  ctx : @runtime.ComputationContext,
  handle_id : String,
  rid : String,
) -> Int64? raise @runtime.RuntimeError {
  match ctx.get_global_value(seq_view_alloc_marker_key(handle_id, rid)) {
    Some(@driver.SqlValue::Int(allocated)) => Some(allocated)
    _ => None
  }
}

///|
async fn write_view_alloc_marker_in_tx(
  ctx : @runtime.ComputationContext,
  handle_id : String,
  rid : String,
  allocated : Int64,
) -> Unit raise @runtime.RuntimeError {
  set_internal_state_in_tx(
    ctx,
    seq_view_alloc_marker_key(handle_id, rid),
    @driver.SqlValue::Int(allocated),
  )
}

///|
async fn clear_view_alloc_marker_in_tx(
  ctx : @runtime.ComputationContext,
  handle_id : String,
  rid : String,
) -> Unit raise @runtime.RuntimeError {
  set_internal_state_in_tx(
    ctx,
    seq_view_alloc_marker_key(handle_id, rid),
    @driver.SqlValue::Null,
  )
}

///|
fn view_pa_state_to_str(st : ViewPhaseAState) -> String {
  match st {
    Untouched => "U"
    Pending => "P"
    Restorable => "R"
    Confirmed => "C"
    ConfirmedDirty => "CD"
    AssumedInit => "AI"
    AssumedInitUsed => "AIU"
  }
}

///|
fn view_pa_state_from_str(s : String) -> ViewPhaseAState? {
  match s {
    "U" => Some(ViewPhaseAState::Untouched)
    "P" => Some(ViewPhaseAState::Pending)
    "R" => Some(ViewPhaseAState::Restorable)
    "C" => Some(ViewPhaseAState::Confirmed)
    "CD" => Some(ViewPhaseAState::ConfirmedDirty)
    "AI" => Some(ViewPhaseAState::AssumedInit)
    "AIU" => Some(ViewPhaseAState::AssumedInitUsed)
    _ => None
  }
}

///|
fn parse_decimal_i64(s : String) -> Int64? {
  let chars = s.to_array()
  if chars.length() == 0 {
    return None
  }
  let mut idx = 0
  let mut neg = false
  if chars[0] == '-' {
    neg = true
    idx = 1
    if chars.length() == 1 {
      return None
    }
  }
  let mut acc : Int64 = 0L
  while idx < chars.length() {
    let ch = chars[idx]
    if ch < '0' || ch > '9' {
      return None
    }
    let digit = (ch.to_int() - '0'.to_int()).to_int64()
    acc = acc * 10L + digit
    idx = idx + 1
  }
  Some(if neg { -acc } else { acc })
}

///|
fn parse_json_i64_field(obj : Map[String, Json], key : String) -> Int64? {
  match obj.get(key) {
    Some(Json::String(s)) => parse_decimal_i64(s)
    Some(Json::Number(n, ..)) => Some(n.to_int64())
    _ => None
  }
}

///|
async fn read_view_pa_note_in_tx(
  ctx : @runtime.ComputationContext,
  handle_id : String,
  rid : String,
) -> ViewPhaseANote? raise @runtime.RuntimeError {
  match ctx.get_global_value(seq_view_pa_note_key(handle_id, rid)) {
    Some(@driver.SqlValue::Text(raw)) => {
      let parsed = @json.parse(raw) catch { _ => return None }
      match parsed {
        Json::Object(obj) => {
          let tx_id = match parse_json_i64_field(obj, "tx") {
            Some(t) => t
            None => return None
          }
          // Strictly ignore coordination notes from earlier committed transactions
          // so cross-transaction operations never see any pending state (`D-C15-01`).
          if tx_id != ctx.tx.tx_id() {
            return None
          }
          let allocated = match parse_json_i64_field(obj, "alloc") {
            Some(a) => a
            None => return None
          }
          let prev_marker = parse_json_i64_field(obj, "prev")
          let state = match obj.get("st") {
            Some(Json::String(st_s)) =>
              match view_pa_state_from_str(st_s) {
                Some(st) => st
                None => return None
              }
            _ => return None
          }
          Some({ tx_id, allocated, prev_marker, state, })
        }
        _ => None
      }
    }
    _ => None
  }
}

///|
async fn write_view_pa_note_in_tx(
  ctx : @runtime.ComputationContext,
  handle_id : String,
  rid : String,
  note : ViewPhaseANote,
) -> Unit raise @runtime.RuntimeError {
  let obj : Map[String, Json] = Map([])
  obj.set("tx", Json::string(note.tx_id.to_string()))
  obj.set("alloc", Json::string(note.allocated.to_string()))
  match note.prev_marker {
    Some(p) => obj.set("prev", Json::string(p.to_string()))
    None => obj.set("prev", Json::null())
  }
  obj.set("st", Json::string(view_pa_state_to_str(note.state)))
  set_internal_state_in_tx(
    ctx,
    seq_view_pa_note_key(handle_id, rid),
    @driver.SqlValue::Text(Json::object(obj).stringify()),
  )
}

///|
async fn clear_view_pa_note_in_tx(
  ctx : @runtime.ComputationContext,
  handle_id : String,
  rid : String,
) -> Unit raise @runtime.RuntimeError {
  set_internal_state_in_tx(
    ctx,
    seq_view_pa_note_key(handle_id, rid),
    @driver.SqlValue::Null,
  )
}

///|
fn event_record_non_null_prop(
  rec_opt : @storage.Record?,
  prop : String,
) -> @driver.SqlValue? {
  match rec_opt {
    Some(rec) =>
      match rec.get(prop) {
        None | Some(@driver.SqlValue::Null) => None
        Some(v) => Some(v)
      }
    None => None
  }
}

///|
async fn host_currently_holds_allocated_in_tx(
  ctx : @runtime.ComputationContext,
  host_entity : String,
  host_property : String,
  rid : String,
  allocated : Int64,
) -> Bool raise @runtime.RuntimeError {
  match load_property_host_record(ctx, host_entity, rid, []) {
    Some(live_host) =>
      match live_host.get(host_property) {
        Some(v) => sql_value_matches_allocated_int(v, allocated)
        None => false
      }
    None => false
  }
}

///|
/// Checks whether `val` (read from a DB column or Create event snapshot) matches
/// the exact integer value previously allocated by this `ScopedSequence` (allowing
/// lossless `Float` representation when the sequence is mounted on a `Float` column).
fn sql_value_matches_allocated_int(
  val : @driver.SqlValue,
  allocated : Int64,
) -> Bool {
  match val {
    @driver.SqlValue::Int(i) => i == allocated
    @driver.SqlValue::Float(f) =>
      !f.is_nan() &&
      !f.is_inf() &&
      f == allocated.to_double() &&
      f.to_int64() == allocated
    _ => false
  }
}

///|
pub impl @runtime.ComputationHandle for ScopedSequenceHandle with fn event_dep_sources(
  self,
) {
  let sources : Array[String] = [self.host_entity]
  for del_src in self.view_delete_sources {
    // Subscribe strictly to fine-grained lifecycle keys of the underlying physical
    // entity/relation (or non-synthetic concrete merged inputs) so physical deletions
    // terminate the view allocation marker without ever introducing bare-record
    // dependency cycles with sibling properties.
    if self.view_base_is_relation {
      push_unique_str(sources, del_src + ".id")
      push_unique_str(sources, del_src + ".source_id")
      push_unique_str(sources, del_src + ".target_id")
    } else {
      push_unique_str(sources, del_src + ".id")
    }
  }
  sources
}

///|
pub impl @runtime.ComputationHandle for ScopedSequenceHandle with fn plan_incremental(
  _self,
  _event,
) {
  @runtime.IncrementalPlan::Skip(
    "ScopedSequence executes via Phase A compute_full and Phase B apply_event",
  )
}

///|
pub impl @runtime.ComputationHandle for ScopedSequenceHandle with fn resolve_target_ids(
  self,
  ctx,
  event,
) {
  if event.record_id.length() == 0 {
    return []
  }
  if event.kind == @core.MutationEventKind::Create &&
    event.record_name == self.host_entity {
    return [event.record_id]
  }
  match view_delete_sources_for_host(ctx.storage.table_map, self.host_entity) {
    Some((del_sources, _)) =>
      match event.kind {
        @core.MutationEventKind::Delete =>
          if del_sources.contains(event.record_name) ||
            event.record_name == self.host_entity {
            return [event.record_id]
          }
        @core.MutationEventKind::Update =>
          if event.record_name == self.host_entity &&
            event.changed_keys.contains(self.host_property) {
            return [event.record_id]
          }
        @core.MutationEventKind::Create =>
          if del_sources.contains(event.record_name) {
            return [event.record_id]
          }
        _ => ()
      }
    None => ()
  }
  []
}

///|
pub impl @runtime.ComputationHandle for ScopedSequenceHandle with fn compute_full(
  self,
  ctx,
  host_id,
) {
  let rid = match host_id {
    Some(id) if id.length() > 0 => id
    _ => {
      self.trace.record_skip()
      return @runtime.ComputationOutput::Skip
    }
  }
  let hydrate_paths = collect_scope_hydrate_paths(
    self.spec.scope,
    self.spec.match_exp,
  )
  let host_rec = match
    load_property_host_record(ctx, self.host_entity, rid, hydrate_paths) {
    Some(r) => r
    None => {
      self.trace.record_skip()
      return @runtime.ComputationOutput::Skip
    }
  }
  match self.spec.match_exp {
    Some(expr) => {
      let matched = record_matches_bool_exp_in_tx(
        ctx,
        self.host_entity,
        host_rec,
        rid,
        expr,
      )
      if !matched {
        self.trace.record_skip()
        return @runtime.ComputationOutput::Skip
      }
    }
    None => ()
  }
  let canonical_scope_json = resolve_canonical_scope_json(
    self.handle_id,
    self.spec.scope,
    host_rec,
  )
  let allocated = self.allocate_next_in_tx(ctx, canonical_scope_json)
  if view_delete_sources_for_host(ctx.storage.table_map, self.host_entity)
    is Some(_) {
    let prev_marker = read_view_alloc_marker_in_tx(ctx, self.handle_id, rid)
    write_view_alloc_marker_in_tx(ctx, self.handle_id, rid, allocated)
    write_view_pa_note_in_tx(ctx, self.handle_id, rid, {
      tx_id: ctx.tx.tx_id(),
      allocated,
      prev_marker,
      state: ViewPhaseAState::Untouched,
    })
  }
  self.trace.record_full_recompute()
  @runtime.ComputationOutput::Value(@driver.SqlValue::Int(allocated))
}

///|
pub impl @runtime.ComputationHandle for ScopedSequenceHandle with fn compute_incremental(
  self,
  _ctx,
  _event,
  _host_id,
  _last_value,
) {
  self.trace.record_skip()
  @runtime.ComputationOutput::Skip
}

///|
async fn ScopedSequenceHandle::matches_spec_for_event(
  self : ScopedSequenceHandle,
  ctx : @runtime.ComputationContext,
  event : @storage.RecordMutationEvent,
  rid : String,
) -> Bool raise @runtime.RuntimeError {
  match self.spec.match_exp {
    None => true
    Some(expr) => {
      let hydrate_paths = collect_scope_hydrate_paths(
        self.spec.scope,
        self.spec.match_exp,
      )
      match
        load_property_host_record(ctx, self.host_entity, rid, hydrate_paths) {
        Some(db_rec) =>
          record_matches_bool_exp_in_tx(
            ctx,
            self.host_entity,
            db_rec,
            rid,
            expr,
          )
        None =>
          match event.record {
            Some(ev_rec) => eval_record_bool_exp(expr, ev_rec)
            None => false
          }
      }
    }
  }
}

///|
pub impl @runtime.ComputationHandle for ScopedSequenceHandle with fn apply_event(
  self,
  ctx,
  event,
  host_id,
  current_value,
) {
  let view_del_opt = view_delete_sources_for_host(
    ctx.storage.table_map,
    self.host_entity,
  )
  let rid = match host_id {
    Some(id) if id.length() > 0 => id
    _ => event.record_id
  }
  if rid.length() == 0 {
    self.trace.record_skip()
    return @runtime.ComputationOutput::Skip
  }

  // Handle view-lifecycle coordination events strictly inside `_RealDictionary_` (`D-01`).
  match view_del_opt {
    Some((del_sources, _)) => {
      let is_del_src = del_sources.contains(event.record_name)
      let is_view_host = event.record_name == self.host_entity

      // 1. Physical base record Create (`Cb`): guarantees a brand-new row in this batch,
      //    so an `Untouched` Phase-A note cannot belong to a prior `initialize_all`.
      if event.kind == @core.MutationEventKind::Create &&
        is_del_src &&
        !is_view_host {
        match read_view_pa_note_in_tx(ctx, self.handle_id, rid) {
          Some(note) if note.state == ViewPhaseAState::Untouched =>
            write_view_pa_note_in_tx(ctx, self.handle_id, rid, {
              ..note,
              state: ViewPhaseAState::Pending,
            })
          _ => ()
        }
        self.trace.record_skip()
        return @runtime.ComputationOutput::Skip
      }

      // 2. Physical base record Delete (`Db`): UNCONDITIONALLY terminate persisted marker.
      if event.kind == @core.MutationEventKind::Delete && is_del_src {
        clear_view_alloc_marker_in_tx(ctx, self.handle_id, rid)
        match read_view_pa_note_in_tx(ctx, self.handle_id, rid) {
          Some(note) => {
            let holds_alloc = host_currently_holds_allocated_in_tx(
              ctx,
              self.host_entity,
              self.host_property,
              rid,
              note.allocated,
            )
            if !holds_alloc {
              clear_view_pa_note_in_tx(ctx, self.handle_id, rid)
            } else {
              match note.state {
                ViewPhaseAState::Untouched
                | ViewPhaseAState::Pending
                | ViewPhaseAState::Restorable
                | ViewPhaseAState::ConfirmedDirty
                | ViewPhaseAState::AssumedInit
                | ViewPhaseAState::AssumedInitUsed =>
                  write_view_pa_note_in_tx(ctx, self.handle_id, rid, {
                    ..note,
                    prev_marker: None,
                    state: ViewPhaseAState::Restorable,
                  })
                ViewPhaseAState::Confirmed =>
                  match
                    event_record_non_null_prop(
                      event.old_record,
                      self.host_property,
                    ) {
                    None =>
                      write_view_pa_note_in_tx(ctx, self.handle_id, rid, {
                        ..note,
                        prev_marker: None,
                        state: ViewPhaseAState::Restorable,
                      })
                    Some(_) =>
                      clear_view_pa_note_in_tx(ctx, self.handle_id, rid)
                  }
              }
            }
          }
          None => ()
        }
        self.trace.record_skip()
        return @runtime.ComputationOutput::Skip
      }

      // 3. View host Delete (`Dv` — leaving view, view part of physical delete, or schema=None fallback).
      if event.kind == @core.MutationEventKind::Delete && is_view_host {
        if self.view_delete_sources.length() == 0 {
          // Fallback when constructed with schema=None (only subscribed to host_entity):
          // clear marker & coordination note when physically absent from all backing sources.
          let mut any_exists = false
          for src_name in del_sources {
            if load_property_host_record(ctx, src_name, rid, []) is Some(_) {
              any_exists = true
              break
            }
          }
          if !any_exists {
            clear_view_alloc_marker_in_tx(ctx, self.handle_id, rid)
            clear_view_pa_note_in_tx(ctx, self.handle_id, rid)
            self.trace.record_skip()
            return @runtime.ComputationOutput::Skip
          }
        }
        match read_view_pa_note_in_tx(ctx, self.handle_id, rid) {
          None => ()
          Some(note) => {
            let holds_alloc = host_currently_holds_allocated_in_tx(
              ctx,
              self.host_entity,
              self.host_property,
              rid,
              note.allocated,
            )
            if !holds_alloc {
              clear_view_pa_note_in_tx(ctx, self.handle_id, rid)
            } else {
              let old_val_opt = event_record_non_null_prop(
                event.old_record,
                self.host_property,
              )
              match note.state {
                ViewPhaseAState::Untouched => {
                  let old_matches_alloc = match old_val_opt {
                    Some(v) =>
                      sql_value_matches_allocated_int(v, note.allocated)
                    None => false
                  }
                  if old_matches_alloc &&
                    note.prev_marker != Some(note.allocated) {
                    write_view_pa_note_in_tx(ctx, self.handle_id, rid, {
                      ..note,
                      state: ViewPhaseAState::AssumedInit,
                    })
                  } else {
                    write_view_pa_note_in_tx(ctx, self.handle_id, rid, {
                      ..note,
                      state: ViewPhaseAState::Pending,
                    })
                  }
                }
                ViewPhaseAState::Confirmed =>
                  match old_val_opt {
                    None => {
                      // Row left view with Null sequence property -> earlier empty Create
                      // did not remain in view for Phase A; clear marker and arm restore.
                      clear_view_alloc_marker_in_tx(ctx, self.handle_id, rid)
                      write_view_pa_note_in_tx(ctx, self.handle_id, rid, {
                        ..note,
                        prev_marker: None,
                        state: ViewPhaseAState::Restorable,
                      })
                    }
                    Some(_) =>
                      // Non-null sequence property on leave after Confirmed proves the
                      // Confirmed note belonged to an earlier propagate() call.
                      clear_view_pa_note_in_tx(ctx, self.handle_id, rid)
                  }
                ViewPhaseAState::ConfirmedDirty =>
                  write_view_pa_note_in_tx(ctx, self.handle_id, rid, {
                    ..note,
                    prev_marker: None,
                    state: ViewPhaseAState::Restorable,
                  })
                ViewPhaseAState::Pending
                | ViewPhaseAState::Restorable
                | ViewPhaseAState::AssumedInit
                | ViewPhaseAState::AssumedInitUsed => ()
              }
            }
          }
        }
        self.trace.record_skip()
        return @runtime.ComputationOutput::Skip
      }

      // 4. External in-view Update modifying `host_property` (`Uv`):
      //    Phase A's own writeback is routed at `min_topo_rank = rank + 1`, so any
      //    Update arriving here is guaranteed to be an external caller modification.
      if event.kind == @core.MutationEventKind::Update &&
        is_view_host &&
        event.changed_keys.contains(self.host_property) {
        let old_val_opt = event_record_non_null_prop(
          event.old_record,
          self.host_property,
        )
        match read_view_pa_note_in_tx(ctx, self.handle_id, rid) {
          None => ()
          Some(note) =>
            match note.state {
              ViewPhaseAState::Untouched =>
                write_view_pa_note_in_tx(ctx, self.handle_id, rid, {
                  ..note,
                  state: ViewPhaseAState::Pending,
                })
              ViewPhaseAState::Confirmed =>
                match old_val_opt {
                  None => {
                    // External overwrite of an empty-created row inside the same batch:
                    // clear the restored/eager marker and mark dirty for any subsequent
                    // same-batch Delete + Create(empty) restoration.
                    clear_view_alloc_marker_in_tx(ctx, self.handle_id, rid)
                    write_view_pa_note_in_tx(ctx, self.handle_id, rid, {
                      ..note,
                      prev_marker: None,
                      state: ViewPhaseAState::ConfirmedDirty,
                    })
                  }
                  Some(_) =>
                    // Row already held a non-null sequence value before this Update:
                    // Confirmed note belonged to an earlier propagate() call.
                    clear_view_pa_note_in_tx(ctx, self.handle_id, rid)
                }
              ViewPhaseAState::Pending
              | ViewPhaseAState::Restorable
              | ViewPhaseAState::ConfirmedDirty
              | ViewPhaseAState::AssumedInit
              | ViewPhaseAState::AssumedInitUsed => ()
            }
        }
        self.trace.record_skip()
        return @runtime.ComputationOutput::Skip
      }
    }
    None => ()
  }

  if event.kind != @core.MutationEventKind::Create ||
    event.record_name != self.host_entity {
    self.trace.record_skip()
    return @runtime.ComputationOutput::Skip
  }

  // 5. View/entity Create (`Cv`): inspect the original Create event snapshot (not
  //    `current_value`, which Phase A already populated for normal empty creates)
  //    per `D-05` Phase B protocol.
  let manual_val_opt = event_record_non_null_prop(
    event.record,
    self.host_property,
  )
  match manual_val_opt {
    None => {
      if view_del_opt is Some(_) {
        match read_view_pa_note_in_tx(ctx, self.handle_id, rid) {
          Some(note) => {
            let cur_matches = match current_value {
              Some(cv) => sql_value_matches_allocated_int(cv, note.allocated)
              None => false
            }
            match note.state {
              ViewPhaseAState::AssumedInitUsed =>
                if cur_matches {
                  clear_view_pa_note_in_tx(ctx, self.handle_id, rid)
                  raise @runtime.RuntimeError::ComputationFailed(
                    computation=self.handle_id,
                    message="ScopedSequence property " +
                      self.host_entity +
                      "." +
                      self.host_property +
                      " cannot be set manually (allow_manual_value=false)",
                  )
                } else {
                  clear_view_pa_note_in_tx(ctx, self.handle_id, rid)
                }
              ViewPhaseAState::Restorable => {
                let db_marker = read_view_alloc_marker_in_tx(
                  ctx,
                  self.handle_id,
                  rid,
                )
                if db_marker is None && cur_matches {
                  write_view_alloc_marker_in_tx(
                    ctx,
                    self.handle_id,
                    rid,
                    note.allocated,
                  )
                  write_view_pa_note_in_tx(ctx, self.handle_id, rid, {
                    ..note,
                    prev_marker: Some(note.allocated),
                    state: ViewPhaseAState::Confirmed,
                  })
                } else {
                  clear_view_pa_note_in_tx(ctx, self.handle_id, rid)
                }
              }
              ViewPhaseAState::Untouched
              | ViewPhaseAState::Pending
              | ViewPhaseAState::AssumedInit
              | ViewPhaseAState::Confirmed
              | ViewPhaseAState::ConfirmedDirty =>
                if cur_matches {
                  let db_marker = read_view_alloc_marker_in_tx(
                    ctx,
                    self.handle_id,
                    rid,
                  )
                  if db_marker != Some(note.allocated) {
                    write_view_alloc_marker_in_tx(
                      ctx,
                      self.handle_id,
                      rid,
                      note.allocated,
                    )
                  }
                  write_view_pa_note_in_tx(ctx, self.handle_id, rid, {
                    ..note,
                    prev_marker: Some(note.allocated),
                    state: ViewPhaseAState::Confirmed,
                  })
                } else {
                  clear_view_pa_note_in_tx(ctx, self.handle_id, rid)
                }
            }
          }
          None => ()
        }
      }
      self.trace.record_skip()
      @runtime.ComputationOutput::Skip
    }
    Some(manual_val) => {
      if view_del_opt is Some(_) {
        let db_marker = read_view_alloc_marker_in_tx(ctx, self.handle_id, rid)
        let pa_opt = read_view_pa_note_in_tx(ctx, self.handle_id, rid)
        let mut effective_marker = db_marker
        match pa_opt {
          None => ()
          Some(note) =>
            match note.state {
              ViewPhaseAState::Untouched => {
                effective_marker = note.prev_marker
                match effective_marker {
                  Some(allocated) if sql_value_matches_allocated_int(
                      manual_val, allocated,
                    ) => {
                    write_view_pa_note_in_tx(ctx, self.handle_id, rid, {
                      ..note,
                      state: ViewPhaseAState::Pending,
                    })
                    self.trace.record_skip()
                    return @runtime.ComputationOutput::Skip
                  }
                  _ => ()
                }
              }
              ViewPhaseAState::Pending
              | ViewPhaseAState::Restorable
              | ViewPhaseAState::ConfirmedDirty =>
                effective_marker = note.prev_marker
              ViewPhaseAState::Confirmed => effective_marker = db_marker
              ViewPhaseAState::AssumedInit | ViewPhaseAState::AssumedInitUsed =>
                if sql_value_matches_allocated_int(manual_val, note.allocated) {
                  if self.spec.allow_manual_value {
                    validate_manual_sequence_value(
                      self.handle_id,
                      self.host_entity,
                      self.host_property,
                      manual_val,
                    )
                    self.trace.record_skip()
                    return @runtime.ComputationOutput::Skip
                  }
                  if !self.matches_spec_for_event(ctx, event, rid) {
                    self.trace.record_skip()
                    return @runtime.ComputationOutput::Skip
                  }
                  write_view_pa_note_in_tx(ctx, self.handle_id, rid, {
                    ..note,
                    state: ViewPhaseAState::AssumedInitUsed,
                  })
                  self.trace.record_skip()
                  return @runtime.ComputationOutput::Skip
                } else {
                  effective_marker = note.prev_marker
                }
            }
        }
        match effective_marker {
          Some(allocated) if sql_value_matches_allocated_int(
              manual_val, allocated,
            ) => {
            self.trace.record_skip()
            return @runtime.ComputationOutput::Skip
          }
          _ => ()
        }
      }
      if !self.matches_spec_for_event(ctx, event, rid) {
        self.trace.record_skip()
        return @runtime.ComputationOutput::Skip
      }
      if !self.spec.allow_manual_value {
        raise @runtime.RuntimeError::ComputationFailed(
          computation=self.handle_id,
          message="ScopedSequence property " +
            self.host_entity +
            "." +
            self.host_property +
            " cannot be set manually (allow_manual_value=false)",
        )
      }
      validate_manual_sequence_value(
        self.handle_id,
        self.host_entity,
        self.host_property,
        manual_val,
      )
      // Valid finite numeric manual value preserved as written without consuming counter.
      self.trace.record_skip()
      @runtime.ComputationOutput::Skip
    }
  }
}
