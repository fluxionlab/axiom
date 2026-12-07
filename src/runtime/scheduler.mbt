///|
/// Internal transactional state table storing global dictionary & global computation values.
pub let real_dictionary_table_name : String = "_RealDictionary_"

///|
/// Creates the transactional `_RealDictionary_` state table if it does not already exist.
async fn setup_real_dictionary_table(
  driver : &@driver.DatabaseDriver,
) -> Unit raise RuntimeError {
  let d = driver.dialect()
  let (int_ty, float_ty, bytes_ty) = match d {
    @driver.Dialect::Sqlite => ("INTEGER", "REAL", "BLOB")
    @driver.Dialect::Postgres => ("BIGINT", "DOUBLE PRECISION", "BYTEA")
  }
  let sql = "CREATE TABLE IF NOT EXISTS " +
    d.quote_identifier(real_dictionary_table_name) +
    " (" +
    d.quote_identifier("key") +
    " TEXT PRIMARY KEY, " +
    d.quote_identifier("value_type") +
    " TEXT NOT NULL, " +
    d.quote_identifier("value_int") +
    " " +
    int_ty +
    ", " +
    d.quote_identifier("value_float") +
    " " +
    float_ty +
    ", " +
    d.quote_identifier("value_text") +
    " TEXT, " +
    d.quote_identifier("value_bytes") +
    " " +
    bytes_ty +
    ")"
  let _ = driver.execute(sql, []) catch {
    err => raise RuntimeError::Driver(err)
  }
}

///|
fn decode_global_row(row : @driver.SqlRow) -> @driver.SqlValue {
  match row.get("value_type") {
    Some(@driver.SqlValue::Text("int")) =>
      match row.get("value_int") {
        Some(@driver.SqlValue::Int(i)) => @driver.SqlValue::Int(i)
        _ => @driver.SqlValue::Null
      }
    Some(@driver.SqlValue::Text("float")) =>
      match row.get("value_float") {
        Some(@driver.SqlValue::Float(f)) => @driver.SqlValue::Float(f)
        Some(@driver.SqlValue::Int(i)) => @driver.SqlValue::Float(i.to_double())
        _ => @driver.SqlValue::Null
      }
    Some(@driver.SqlValue::Text("text")) =>
      match row.get("value_text") {
        Some(@driver.SqlValue::Text(s)) => @driver.SqlValue::Text(s)
        _ => @driver.SqlValue::Null
      }
    Some(@driver.SqlValue::Text("bool")) =>
      match row.get("value_int") {
        Some(@driver.SqlValue::Int(i)) => @driver.SqlValue::Bool(i != 0L)
        Some(@driver.SqlValue::Bool(b)) => @driver.SqlValue::Bool(b)
        _ => @driver.SqlValue::Null
      }
    Some(@driver.SqlValue::Text("bytes")) =>
      match row.get("value_bytes") {
        Some(@driver.SqlValue::Bytes(b)) => @driver.SqlValue::Bytes(b)
        _ => @driver.SqlValue::Null
      }
    _ => @driver.SqlValue::Null
  }
}

///|
fn encode_global_params(
  key : String,
  val : @driver.SqlValue,
) -> Array[@driver.SqlValue] {
  match val {
    @driver.SqlValue::Null =>
      [
        @driver.SqlValue::Text(key),
        @driver.SqlValue::Text("null"),
        @driver.SqlValue::Null,
        @driver.SqlValue::Null,
        @driver.SqlValue::Null,
        @driver.SqlValue::Null,
      ]
    @driver.SqlValue::Int(i) =>
      [
        @driver.SqlValue::Text(key),
        @driver.SqlValue::Text("int"),
        @driver.SqlValue::Int(i),
        @driver.SqlValue::Null,
        @driver.SqlValue::Null,
        @driver.SqlValue::Null,
      ]
    @driver.SqlValue::Float(f) =>
      [
        @driver.SqlValue::Text(key),
        @driver.SqlValue::Text("float"),
        @driver.SqlValue::Null,
        @driver.SqlValue::Float(f),
        @driver.SqlValue::Null,
        @driver.SqlValue::Null,
      ]
    @driver.SqlValue::Text(s) =>
      [
        @driver.SqlValue::Text(key),
        @driver.SqlValue::Text("text"),
        @driver.SqlValue::Null,
        @driver.SqlValue::Null,
        @driver.SqlValue::Text(s),
        @driver.SqlValue::Null,
      ]
    @driver.SqlValue::Bool(b) =>
      [
        @driver.SqlValue::Text(key),
        @driver.SqlValue::Text("bool"),
        @driver.SqlValue::Int(if b { 1L } else { 0L }),
        @driver.SqlValue::Null,
        @driver.SqlValue::Null,
        @driver.SqlValue::Null,
      ]
    @driver.SqlValue::Bytes(bs) =>
      [
        @driver.SqlValue::Text(key),
        @driver.SqlValue::Text("bytes"),
        @driver.SqlValue::Null,
        @driver.SqlValue::Null,
        @driver.SqlValue::Null,
        @driver.SqlValue::Bytes(bs),
      ]
  }
}

///|
fn build_select_global_sql(d : @driver.Dialect) -> String {
  "SELECT " +
  d.quote_identifier("value_type") +
  ", " +
  d.quote_identifier("value_int") +
  ", " +
  d.quote_identifier("value_float") +
  ", " +
  d.quote_identifier("value_text") +
  ", " +
  d.quote_identifier("value_bytes") +
  " FROM " +
  d.quote_identifier(real_dictionary_table_name) +
  " WHERE " +
  d.quote_identifier("key") +
  " = " +
  d.placeholder(1)
}

///|
fn build_upsert_global_sql(d : @driver.Dialect) -> String {
  let k = d.quote_identifier("key")
  let vt = d.quote_identifier("value_type")
  let vi = d.quote_identifier("value_int")
  let vf = d.quote_identifier("value_float")
  let vs = d.quote_identifier("value_text")
  let vb = d.quote_identifier("value_bytes")
  "INSERT INTO " +
  d.quote_identifier(real_dictionary_table_name) +
  " (" +
  k +
  ", " +
  vt +
  ", " +
  vi +
  ", " +
  vf +
  ", " +
  vs +
  ", " +
  vb +
  ") VALUES (" +
  d.placeholder(1) +
  ", " +
  d.placeholder(2) +
  ", " +
  d.placeholder(3) +
  ", " +
  d.placeholder(4) +
  ", " +
  d.placeholder(5) +
  ", " +
  d.placeholder(6) +
  ") ON CONFLICT (" +
  k +
  ") DO UPDATE SET " +
  vt +
  " = excluded." +
  vt +
  ", " +
  vi +
  " = excluded." +
  vi +
  ", " +
  vf +
  " = excluded." +
  vf +
  ", " +
  vs +
  " = excluded." +
  vs +
  ", " +
  vb +
  " = excluded." +
  vb
}

///|
async fn get_global_value_in_tx(
  tx : &@driver.TransactionConn,
  key : String,
) -> @driver.SqlValue? raise RuntimeError {
  let sql = build_select_global_sql(tx.dialect())
  let rows = tx.query(sql, [@driver.SqlValue::Text(key)]) catch {
    err => raise RuntimeError::Driver(err)
  }
  if rows.length() == 0 {
    None
  } else {
    Some(decode_global_row(rows[0]))
  }
}

///|
async fn get_global_value_with_driver(
  driver : &@driver.DatabaseDriver,
  key : String,
) -> @driver.SqlValue? raise RuntimeError {
  let sql = build_select_global_sql(driver.dialect())
  let rows = driver.query(sql, [@driver.SqlValue::Text(key)]) catch {
    err => raise RuntimeError::Driver(err)
  }
  if rows.length() == 0 {
    None
  } else {
    Some(decode_global_row(rows[0]))
  }
}

///|
async fn set_global_value_in_tx(
  tx : &@driver.TransactionConn,
  key : String,
  val : @driver.SqlValue,
) -> Unit raise RuntimeError {
  let sql = build_upsert_global_sql(tx.dialect())
  let _ = tx.execute(sql, encode_global_params(key, val)) catch {
    err => raise RuntimeError::Driver(err)
  }
}

///|
/// Arena node identifier inside `ComputationSourceMap`.
#derive(Eq, Debug)
pub(all) struct NodeId {
  index : Int32
}

///|
/// Immutable computation vertex descriptor in `ComputationSourceMap`.
#derive(Eq, Debug)
pub(all) struct ComputationNode {
  node_id : NodeId
  computation_id : String
  target : ComputationTarget
  kind : ComputationKind
  data_dep_sources : Array[String]
  event_dep_sources : Array[String]
}

///|
/// Acyclic Arena-indexed computation dependency graph with Kahn topological ordering.
/// Represents all edges via integer indices to remain strictly cycle-free under Perceus RC.
#derive(Eq, Debug)
pub(all) struct ComputationSourceMap {
  nodes : Array[ComputationNode]
  node_index : Map[String, Int32]
  edges : Array[Array[Int32]]
  reverse_edges : Array[Array[Int32]]
  topo_order : Array[Int32]
  topo_rank : Array[Int32]
  data_source_subscribers : Map[String, Array[Int32]]
  event_source_subscribers : Map[String, Array[Int32]]
}

///|
fn dep_matches_producer(
  dep : String,
  producer : ComputationNode,
  consumer : ComputationNode,
) -> Bool {
  match producer.target {
    ComputationTarget::Global(g) =>
      dep == "global:" + g || dep == "dict:" + g || dep == g
    ComputationTarget::Entity(e) =>
      dep == e ||
      dep == "entity:" + e ||
      dep.has_prefix(e + ".") ||
      dep.has_prefix("property:" + e + ".")
    ComputationTarget::Relation(r) =>
      dep == r ||
      dep == "relation:" + r ||
      dep.has_prefix(r + ".") ||
      dep.has_prefix("property:" + r + ".")
    ComputationTarget::Property(entity=e, property=p) => {
      if dep == e + "." + p || dep == "property:" + e + "." + p {
        return true
      }
      if dep == e || dep == "entity:" + e {
        // Avoid false cycles between sibling properties mounted on the same entity
        // unless one explicitly depends on the other's dotted property key.
        match consumer.target {
          ComputationTarget::Property(entity=ce, ..) => ce != e
          _ => true
        }
      } else {
        false
      }
    }
  }
}

///|
fn consumer_depends_on_producer(
  consumer : ComputationNode,
  producer : ComputationNode,
) -> Bool {
  // Structural ownership edge: an Entity/Relation computation producing rows
  // must always execute before any Property computation mounted on that Entity/Relation
  // so dynamically created rows undergo Phase A derived-property initialization.
  match (producer.target, consumer.target) {
    (ComputationTarget::Entity(pe), ComputationTarget::Property(entity=ce, ..)) if pe ==
      ce => return true
    (ComputationTarget::Relation(pr), ComputationTarget::Property(entity=ce, ..)
    ) if pr == ce => return true
    _ => ()
  }
  for dep in consumer.data_dep_sources {
    if dep_matches_producer(dep, producer, consumer) {
      return true
    }
  }
  for dep in consumer.event_dep_sources {
    if dep_matches_producer(dep, producer, consumer) {
      return true
    }
  }
  false
}

///|
fn extract_cycle_ids(
  nodes : Array[ComputationNode],
  edges : Array[Array[Int32]],
  in_degree : Array[Int32],
) -> Array[String] {
  let n = nodes.length()
  // 0 = unvisited, 1 = on current DFS stack, 2 = fully explored
  let color : Array[Int32] = Array::make(n, 0)
  let stack : Array[Int32] = []
  let found : Array[String] = []

  fn dfs(u : Int32) -> Bool {
    color[u] = 1
    stack.push(u)
    for v in edges[u] {
      if in_degree[v] <= 0 {
        continue
      }
      if color[v] == 1 {
        let mut start_pos = 0
        for idx = 0; idx < stack.length(); idx = idx + 1 {
          if stack[idx] == v {
            start_pos = idx
            break
          }
        }
        for idx = start_pos; idx < stack.length(); idx = idx + 1 {
          found.push(nodes[stack[idx]].computation_id)
        }
        found.push(nodes[v].computation_id)
        return true
      }
      if color[v] == 0 {
        if dfs(v) {
          return true
        }
      }
    }
    let _ = stack.pop()
    color[u] = 2
    false
  }

  for i = 0; i < n; i = i + 1 {
    if in_degree[i] > 0 && color[i] == 0 {
      if dfs(i) {
        return found
      }
    }
  }
  // Defensive fallback: list all remaining nodes with non-zero in-degree
  for i = 0; i < n; i = i + 1 {
    if in_degree[i] > 0 {
      found.push(nodes[i].computation_id)
    }
  }
  found
}

///|
fn add_subscriber(
  table : Map[String, Array[Int32]],
  source_key : String,
  node_idx : Int32,
) -> Unit {
  match table.get(source_key) {
    Some(list) => if !list.contains(node_idx) { list.push(node_idx) }
    None => table.set(source_key, [node_idx])
  }
}

///|
/// Builds and validates an acyclic Arena-indexed `ComputationSourceMap` using
/// Kahn's topological sort. Rejects duplicate computation IDs and raises
/// `RuntimeError::CyclicComputationDependency` on any dependency cycle.
pub fn ComputationSourceMap::build(
  handles : Array[&ComputationHandle],
) -> ComputationSourceMap raise RuntimeError {
  let n = handles.length()
  let nodes : Array[ComputationNode] = []
  let node_index : Map[String, Int32] = Map([])
  let edges : Array[Array[Int32]] = []
  let reverse_edges : Array[Array[Int32]] = []
  let in_degree : Array[Int32] = Array::make(n, 0)
  let data_source_subscribers : Map[String, Array[Int32]] = Map([])
  let event_source_subscribers : Map[String, Array[Int32]] = Map([])

  for i = 0; i < n; i = i + 1 {
    let h = handles[i]
    let cid = h.id()
    if node_index.contains(cid) {
      raise RuntimeError::DuplicateComputation(cid)
    }
    node_index.set(cid, i)
    let data_deps = h.data_dep_sources()
    let event_deps = h.event_dep_sources()
    let node : ComputationNode = {
      node_id: { index: i, },
      computation_id: cid,
      target: h.target(),
      kind: h.kind(),
      data_dep_sources: data_deps,
      event_dep_sources: event_deps,
    }
    nodes.push(node)
    edges.push([])
    reverse_edges.push([])
    for src in data_deps {
      add_subscriber(data_source_subscribers, src, i)
    }
    for src in event_deps {
      add_subscriber(event_source_subscribers, src, i)
    }
  }

  for u = 0; u < n; u = u + 1 {
    for v = 0; v < n; v = v + 1 {
      if consumer_depends_on_producer(nodes[v], nodes[u]) {
        edges[u].push(v)
        reverse_edges[v].push(u)
        in_degree[v] = in_degree[v] + 1
      }
    }
  }

  // Kahn's topological sort
  let queue : Array[Int32] = []
  for i = 0; i < n; i = i + 1 {
    if in_degree[i] == 0 {
      queue.push(i)
    }
  }
  let topo_order : Array[Int32] = []
  let topo_rank : Array[Int32] = Array::make(n, 0)
  let mut head = 0
  while head < queue.length() {
    let u = queue[head]
    head = head + 1
    topo_rank[u] = topo_order.length()
    topo_order.push(u)
    for v in edges[u] {
      in_degree[v] = in_degree[v] - 1
      if in_degree[v] == 0 {
        queue.push(v)
      }
    }
  }

  if topo_order.length() < n {
    let cycle = extract_cycle_ids(nodes, edges, in_degree)
    raise RuntimeError::CyclicComputationDependency(cycle)
  }

  {
    nodes,
    node_index,
    edges,
    reverse_edges,
    topo_order,
    topo_rank,
    data_source_subscribers,
    event_source_subscribers,
  }
}

///|
/// Returns the total number of computation nodes in this source map.
pub fn ComputationSourceMap::node_count(self : ComputationSourceMap) -> Int32 {
  self.nodes.length()
}

///|
/// Returns the computation IDs in validated Kahn topological execution order.
pub fn ComputationSourceMap::topo_order_ids(
  self : ComputationSourceMap,
) -> Array[String] {
  self.topo_order.map(fn(idx) { self.nodes[idx].computation_id })
}

///|
/// Looks up a computation node by its computation ID.
pub fn ComputationSourceMap::find_node(
  self : ComputationSourceMap,
  computation_id : String,
) -> ComputationNode? {
  match self.node_index.get(computation_id) {
    Some(idx) => Some(self.nodes[idx])
    None => None
  }
}

///|
/// Returns Arena node indices subscribed to a data source key.
pub fn ComputationSourceMap::subscribers_for_data_source(
  self : ComputationSourceMap,
  source_key : String,
) -> Array[Int32] {
  match self.data_source_subscribers.get(source_key) {
    Some(arr) => arr.copy()
    None => []
  }
}

///|
/// Returns Arena node indices subscribed to an event source key.
pub fn ComputationSourceMap::subscribers_for_event_source(
  self : ComputationSourceMap,
  source_key : String,
) -> Array[Int32] {
  match self.event_source_subscribers.get(source_key) {
    Some(arr) => arr.copy()
    None => []
  }
}

///|
/// Topological reactive scheduler executing `DataBased` (via 4-branch `plan_incremental`)
/// and `EventBased` computations inside a single database transaction.
pub struct Scheduler {
  source_map : ComputationSourceMap
  priv handles : Array[&ComputationHandle]
}

///|
/// Constructs a `Scheduler` from `handles`, validating topological acyclicity immediately.
pub fn Scheduler::new(
  handles : Array[&ComputationHandle],
) -> Scheduler raise RuntimeError {
  let source_map = ComputationSourceMap::build(handles)
  { source_map, handles: handles.copy(), }
}

///|
fn collect_event_source_keys(
  event : @storage.RecordMutationEvent,
) -> Array[String] {
  let keys : Array[String] = []
  let seen : Map[String, Bool] = Map([])
  let add = fn(k : String) -> Unit {
    if !seen.contains(k) {
      seen.set(k, true)
      keys.push(k)
    }
  }
  add(event.record_name)
  add("entity:" + event.record_name)
  add("relation:" + event.record_name)
  if event.record_name == real_dictionary_table_name {
    add("global:" + event.record_id)
    add("dict:" + event.record_id)
    add(event.record_id)
  }
  for k in event.changed_keys {
    add(event.record_name + "." + k)
    add("property:" + event.record_name + "." + k)
  }
  match event.kind {
    @core.MutationEventKind::Create =>
      match event.record {
        Some(rec) =>
          rec.fields.each(fn(k, _v) {
            add(event.record_name + "." + k)
            add("property:" + event.record_name + "." + k)
          })
        None => ()
      }
    @core.MutationEventKind::Delete =>
      match event.old_record {
        Some(rec) =>
          rec.fields.each(fn(k, _v) {
            add(event.record_name + "." + k)
            add("property:" + event.record_name + "." + k)
          })
        None => ()
      }
    _ => ()
  }
  keys
}

///|
fn Scheduler::route_event(
  self : Scheduler,
  event : @storage.RecordMutationEvent,
  min_topo_rank : Int32,
  is_initial_wave : Bool,
  pending : Array[Array[(@storage.RecordMutationEvent, Bool)]],
  extra_source_keys~ : Array[String] = [],
) -> Unit {
  let source_keys = collect_event_source_keys(event)
  for extra in extra_source_keys {
    if !source_keys.contains(extra) {
      source_keys.push(extra)
    }
  }
  let routed_nodes : Map[Int32, Bool] = Map([])
  for sk in source_keys {
    match self.source_map.data_source_subscribers.get(sk) {
      Some(subs) =>
        for node_idx in subs {
          if self.source_map.nodes[node_idx].kind == ComputationKind::DataBased &&
            self.source_map.topo_rank[node_idx] >= min_topo_rank &&
            !routed_nodes.contains(node_idx) {
            routed_nodes.set(node_idx, true)
            pending[node_idx].push((event, is_initial_wave))
          }
        }
      None => ()
    }
    match self.source_map.event_source_subscribers.get(sk) {
      Some(subs) =>
        for node_idx in subs {
          if self.source_map.nodes[node_idx].kind == ComputationKind::EventBased &&
            self.source_map.topo_rank[node_idx] >= min_topo_rank &&
            !routed_nodes.contains(node_idx) {
            routed_nodes.set(node_idx, true)
            pending[node_idx].push((event, is_initial_wave))
          }
        }
      None => ()
    }
  }
}

///|
async fn read_target_current_value(
  ctx : ComputationContext,
  target : ComputationTarget,
  host_id : String?,
) -> @driver.SqlValue? raise RuntimeError {
  match target {
    ComputationTarget::Global(key) => get_global_value_in_tx(ctx.tx, key)
    ComputationTarget::Property(entity~, property~) =>
      match host_id {
        Some(rid) => {
          let row = ctx.storage.find_one_in_tx(
            ctx.tx,
            entity,
            @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
          ) catch {
            err => raise RuntimeError::Storage(err)
          }
          match row {
            Some(rec) => rec.get(property)
            None => None
          }
        }
        None => None
      }
    ComputationTarget::Entity(_) | ComputationTarget::Relation(_) => None
  }
}

///|
async fn resolve_target_hosts(
  handle : &ComputationHandle,
  ctx : ComputationContext,
  event : @storage.RecordMutationEvent,
) -> Array[String?] raise RuntimeError {
  match handle.target() {
    ComputationTarget::Property(..) => {
      let ids = handle.resolve_target_ids(ctx, event)
      let out : Array[String?] = []
      let seen : Map[String, Bool] = Map([])
      for rid in ids {
        if rid.length() > 0 && !seen.contains(rid) {
          seen.set(rid, true)
          out.push(Some(rid))
        }
      }
      out
    }
    _ => [None]
  }
}

///|
async fn apply_computation_output(
  handle : &ComputationHandle,
  ctx : ComputationContext,
  host_id : String?,
  output : ComputationOutput,
  hooks : Array[&RuntimeHook],
  emitted_out : Array[@storage.RecordMutationEvent],
) -> Unit raise RuntimeError {
  let target = handle.target()
  match output {
    ComputationOutput::Skip => ()
    ComputationOutput::FullRecomputeFallback(_) => ()
    ComputationOutput::AsyncScheduled(payload) =>
      for hook in hooks {
        hook.on_async_scheduled(ctx, handle.id(), target, host_id, payload)
      }
    ComputationOutput::Mutations(muts) =>
      for m in muts {
        emitted_out.push(m)
      }
    ComputationOutput::Value(new_val) =>
      match target {
        ComputationTarget::Global(key) => {
          let old_val = get_global_value_in_tx(ctx.tx, key)
          if old_val != Some(new_val) {
            set_global_value_in_tx(ctx.tx, key, new_val)
            let new_fields : Map[String, @driver.SqlValue] = Map([])
            new_fields.set("key", @driver.SqlValue::Text(key))
            new_fields.set("value", new_val)
            let old_rec = match old_val {
              Some(ov) => {
                let ofields : Map[String, @driver.SqlValue] = Map([])
                ofields.set("key", @driver.SqlValue::Text(key))
                ofields.set("value", ov)
                Some(@storage.Record::new(fields=ofields))
              }
              None => None
            }
            let kind = match old_val {
              None => @core.MutationEventKind::Create
              Some(_) => @core.MutationEventKind::Update
            }
            emitted_out.push(
              @storage.RecordMutationEvent::new(
                kind~,
                record_name=real_dictionary_table_name,
                record_id=key,
                record=Some(@storage.Record::new(fields=new_fields)),
                old_record=old_rec,
                changed_keys=["value"],
              ),
            )
          }
        }
        ComputationTarget::Property(entity~, property~) =>
          match host_id {
            Some(rid) => {
              let existing = ctx.storage.find_one_in_tx(
                ctx.tx,
                entity,
                @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
              ) catch {
                err => raise RuntimeError::Storage(err)
              }
              match existing {
                None => ()
                Some(rec) =>
                  if rec.get(property) != Some(new_val) {
                    let patch : Map[String, @driver.SqlValue] = Map([])
                    patch.set(property, new_val)
                    let _ = ctx.storage.update_in_tx(
                      ctx.tx,
                      entity,
                      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
                      patch,
                      emitted_out,
                    ) catch {
                      err => raise RuntimeError::Storage(err)
                    }
                  }
              }
            }
            None => ()
          }
        ComputationTarget::Entity(_) | ComputationTarget::Relation(_) => ()
      }
  }
}

///|
/// Initializes all registered computations in Kahn topological order inside `tx`
/// during `Controller::setup`. Idempotent across repeated `setup` calls.
pub async fn Scheduler::initialize_all(
  self : Scheduler,
  storage : @storage.ERStorage,
  tx : &@driver.TransactionConn,
  now_ms : Int64,
  hooks : Array[&RuntimeHook],
) -> Unit raise RuntimeError {
  let ctx : ComputationContext = { storage, tx, now_ms, }
  for node_idx in self.source_map.topo_order {
    let handle = self.handles[node_idx]
    let emitted : Array[@storage.RecordMutationEvent] = []
    match handle.target() {
      ComputationTarget::Global(key) => {
        let existing = get_global_value_in_tx(tx, key)
        if existing is None {
          let out = handle.compute_full(ctx, None)
          apply_computation_output(handle, ctx, None, out, hooks, emitted)
        }
      }
      ComputationTarget::Property(entity~, property~) => {
        let rows = storage.find_in_tx(tx, entity) catch {
          err => raise RuntimeError::Storage(err)
        }
        for row in rows {
          match row.id() {
            Some(rid) =>
              match row.get(property) {
                None | Some(@driver.SqlValue::Null) => {
                  let out = handle.compute_full(ctx, Some(rid))
                  apply_computation_output(
                    handle,
                    ctx,
                    Some(rid),
                    out,
                    hooks,
                    emitted,
                  )
                }
                Some(_) => ()
              }
            None => ()
          }
        }
      }
      ComputationTarget::Entity(_) | ComputationTarget::Relation(_) => {
        let out = handle.compute_full(ctx, None)
        apply_computation_output(handle, ctx, None, out, hooks, emitted)
      }
    }
  }
}

///|
/// Propagates all mutation events recorded in `events` forward along the validated
/// topological DAG inside `tx`. Appends newly emitted derived mutation events to `events`.
pub async fn Scheduler::propagate(
  self : Scheduler,
  storage : @storage.ERStorage,
  tx : &@driver.TransactionConn,
  now_ms : Int64,
  events : Array[@storage.RecordMutationEvent],
  hooks : Array[&RuntimeHook],
) -> Unit raise RuntimeError {
  let n = self.handles.length()
  if n == 0 {
    return
  }
  let ctx : ComputationContext = { storage, tx, now_ms, }
  let initial_count = events.length()

  // Index newly created record IDs by entity name so Property computations initialize them.
  let created_by_entity : Map[String, Array[String]] = Map([])
  let record_created = fn(ev : @storage.RecordMutationEvent) -> Unit {
    if ev.kind == @core.MutationEventKind::Create && ev.record_id.length() > 0 {
      match created_by_entity.get(ev.record_name) {
        Some(list) =>
          if !list.contains(ev.record_id) {
            list.push(ev.record_id)
          }
        None => created_by_entity.set(ev.record_name, [ev.record_id])
      }
    }
  }
  for i = 0; i < initial_count; i = i + 1 {
    record_created(events[i])
  }

  let pending : Array[Array[(@storage.RecordMutationEvent, Bool)]] = []
  for i = 0; i < n; i = i + 1 {
    ignore(i)
    pending.push([])
  }
  for i = 0; i < initial_count; i = i + 1 {
    self.route_event(events[i], 0, true, pending)
  }

  for rank = 0; rank < self.source_map.topo_order.length(); rank = rank + 1 {
    let node_idx = self.source_map.topo_order[rank]
    let handle = self.handles[node_idx]
    let target = handle.target()
    let initialized_hosts : Map[String, Bool] = Map([])
    let full_recomputed_hosts : Map[String, Bool] = Map([])
    let host_key_of = fn(hid : String?) -> String {
      match hid {
        Some(rid) => rid
        None => "__global__"
      }
    }

    // Phase A: Initialize derived properties on newly created host records.
    match target {
      ComputationTarget::Property(entity~, property~) =>
        match created_by_entity.get(entity) {
          Some(new_ids) =>
            for rid in new_ids {
              let existing = storage.find_one_in_tx(
                tx,
                entity,
                @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
              ) catch {
                err => raise RuntimeError::Storage(err)
              }
              match existing {
                Some(rec) =>
                  match rec.get(property) {
                    None | Some(@driver.SqlValue::Null) => {
                      let out = handle.compute_full(ctx, Some(rid))
                      let emitted : Array[@storage.RecordMutationEvent] = []
                      apply_computation_output(
                        handle,
                        ctx,
                        Some(rid),
                        out,
                        hooks,
                        emitted,
                      )
                      initialized_hosts.set(rid, true)
                      full_recomputed_hosts.set(rid, true)
                      for em in emitted {
                        events.push(em)
                        record_created(em)
                        self.route_event(em, rank + 1, false, pending)
                      }
                    }
                    Some(_) => ()
                  }
                None => ()
              }
            }
          None => ()
        }
      _ => ()
    }

    // Phase B: Process routed events for this computation node.
    for item in pending[node_idx] {
      let (ev, is_initial_wave) = item
      let emitted : Array[@storage.RecordMutationEvent] = []
      match handle.kind() {
        ComputationKind::DataBased => {
          let plan = handle.plan_incremental(ev)
          match plan {
            IncrementalPlan::Skip(_) => ()
            IncrementalPlan::Async(payload) => {
              let hosts = resolve_target_hosts(handle, ctx, ev)
              for host_id in hosts {
                for hook in hooks {
                  hook.on_async_scheduled(
                    ctx,
                    handle.id(),
                    target,
                    host_id,
                    payload,
                  )
                }
              }
            }
            IncrementalPlan::FullRecompute(_) => {
              let hosts = resolve_target_hosts(handle, ctx, ev)
              for host_id in hosts {
                let hk = host_key_of(host_id)
                if full_recomputed_hosts.contains(hk) {
                  continue
                }
                let out = handle.compute_full(ctx, host_id)
                full_recomputed_hosts.set(hk, true)
                apply_computation_output(
                  handle, ctx, host_id, out, hooks, emitted,
                )
              }
            }
            IncrementalPlan::Incremental(_dep_keys, needs_last_value) => {
              let hosts = resolve_target_hosts(handle, ctx, ev)
              for host_id in hosts {
                match host_id {
                  Some(rid) if is_initial_wave &&
                    initialized_hosts.contains(rid) => continue
                  _ => ()
                }
                let hk = host_key_of(host_id)
                if full_recomputed_hosts.contains(hk) {
                  continue
                }
                let last_val = if needs_last_value {
                  read_target_current_value(ctx, target, host_id)
                } else {
                  None
                }
                let mut out = handle.compute_incremental(
                  ctx, ev, host_id, last_val,
                )
                match out {
                  ComputationOutput::FullRecomputeFallback(_) => {
                    out = handle.compute_full(ctx, host_id)
                    full_recomputed_hosts.set(hk, true)
                  }
                  _ => ()
                }
                apply_computation_output(
                  handle, ctx, host_id, out, hooks, emitted,
                )
              }
            }
          }
        }
        ComputationKind::EventBased => {
          let hosts = resolve_target_hosts(handle, ctx, ev)
          for host_id in hosts {
            let current_val = read_target_current_value(ctx, target, host_id)
            let mut out = handle.apply_event(ctx, ev, host_id, current_val)
            match out {
              ComputationOutput::FullRecomputeFallback(_) =>
                out = handle.compute_full(ctx, host_id)
              _ => ()
            }
            apply_computation_output(handle, ctx, host_id, out, hooks, emitted)
          }
        }
      }
      let extra_keys = match target {
        ComputationTarget::Relation(rel_name) =>
          [rel_name, "relation:" + rel_name]
        _ => []
      }
      for em in emitted {
        events.push(em)
        record_created(em)
        self.route_event(
          em,
          rank + 1,
          false,
          pending,
          extra_source_keys=extra_keys,
        )
      }
    }
  }
}
