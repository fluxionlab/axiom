///|
/// Six Backward-Inference Static Compiler Passes (Pass 1 - Pass 6) producing
/// the immutable, cycle-free, self-describing `CompiledSchemaPlan`.
///
/// Strictly pure, zero FFI, zero closures in public types, zero `Ref`, Perceus cycle-free.

///|
fn sort_dedup_strings(items : ArrayView[String]) -> Array[String] {
  let out : Array[String] = []
  let seen : Map[String, Bool] = Map([])
  for s in items {
    if !seen.contains(s) {
      seen[s] = true
      out.push(s)
    }
  }
  out.sort_by(fn(a, b) { a.lexical_compare(b) })
  out
}

///|
fn intersect_sorted_strings(
  a : ArrayView[String],
  b : ArrayView[String],
) -> Array[String] {
  let set_b : Map[String, Bool] = Map([])
  for s in b {
    set_b[s] = true
  }
  let out : Array[String] = []
  for s in a {
    if set_b.contains(s) {
      out.push(s)
    }
  }
  sort_dedup_strings(out)
}

///|
fn union_sorted_strings(
  a : ArrayView[String],
  b : ArrayView[String],
) -> Array[String] {
  let merged : Array[String] = []
  for s in a {
    merged.push(s)
  }
  for s in b {
    merged.push(s)
  }
  sort_dedup_strings(merged)
}

///|
fn strip_event_record_prefix(key : String) -> String {
  if key.has_prefix("record.") {
    key[7:].to_owned()
  } else if key.has_prefix("old_record.") {
    key[11:].to_owned()
  } else {
    key
  }
}

///|
fn normalized_field_root(key : String) -> String {
  dotted_root_segment(strip_event_record_prefix(key))
}

///|
fn mutation_kind_rank(k : MutationEventKind) -> Int32 {
  match k {
    Create => 0
    Update => 1
    Delete => 2
    Any => 3
  }
}

///|
fn mutation_kind_matches_event(
  watched : MutationEventKind,
  emitted : MutationEventKind,
) -> Bool {
  watched == MutationEventKind::Any ||
  emitted == MutationEventKind::Any ||
  watched == emitted
}

///|
fn mutation_list_matches(
  list : ArrayView[MutationEventKind],
  target : MutationEventKind,
) -> Bool {
  for k in list {
    if mutation_kind_matches_event(k, target) {
      return true
    }
  }
  false
}

///|
fn action_kind_to_mutation_kind(kind : ActionKind) -> MutationEventKind {
  match kind {
    Create => MutationEventKind::Create
    Update => MutationEventKind::Update
    Delete => MutationEventKind::Delete
    Get => MutationEventKind::Create
    Custom(_) => MutationEventKind::Any
  }
}

///|
/// Pure static extractor returning the exact sorted set of `interaction_name` values
/// permitted by `match_exp`, or `None` when the expression is unrestricted (wildcard).
///
/// Used by Compiler Passes 1 & 2 and reusable by runtime `StateMachineHandle` routing
/// as the single source of truth for four-dimensional interaction subscription narrowing.
pub fn extract_constrained_interaction_names(
  match_exp : BoolExp?,
) -> Array[String]? {
  match match_exp {
    None => None
    Some(expr) => extract_constrained_interaction_names_expr(expr)
  }
}

///|
fn extract_constrained_interaction_names_expr(expr : BoolExp) -> Array[String]? {
  match expr {
    True => None
    False => Some([])
    Atom(a) =>
      if a.key == "interaction_name" || a.key == "record.interaction_name" {
        match a.op {
          Eq({ value: String(s), }) => Some([s])
          In(vals) => {
            let names : Array[String] = []
            for v in vals {
              match v {
                { value: String(s), } => names.push(s)
                _ => ()
              }
            }
            Some(sort_dedup_strings(names))
          }
          _ => None
        }
      } else {
        None
      }
    And(l, r) =>
      match
        (
          extract_constrained_interaction_names_expr(l),
          extract_constrained_interaction_names_expr(r),
        ) {
        (None, x) => x
        (x, None) => x
        (Some(a), Some(b)) => Some(intersect_sorted_strings(a, b))
      }
    Or(l, r) =>
      match
        (
          extract_constrained_interaction_names_expr(l),
          extract_constrained_interaction_names_expr(r),
        ) {
        (Some(a), Some(b)) => Some(union_sorted_strings(a, b))
        _ => None
      }
    Not(_) | FieldRef(..) | HierarchyMatch(..) | Exists(..) | NotExists(..) =>
      None
  }
}

///|
fn interaction_filter_matches(
  filter : Array[String]?,
  interaction_name : String,
) -> Bool {
  match filter {
    None => true
    Some(names) => names.contains(interaction_name)
  }
}

///|
priv struct WatchAccumulator {
  watches : Array[RecordMutationWatch]
  interaction_names : Array[String]
  mut wildcard_interaction : Bool
  // Maps custom/system event entity name -> (wildcard, exact_names)
  event_entity_wildcards : Map[String, Bool]
  event_entity_names : Map[String, Array[String]]
}

///|
fn WatchAccumulator::new() -> WatchAccumulator {
  {
    watches: [],
    interaction_names: [],
    wildcard_interaction: false,
    event_entity_wildcards: Map([]),
    event_entity_names: Map([]),
  }
}

///|
fn attr_query_contains_wildcard(attribute_query : ArrayView[String]) -> Bool {
  for k in attribute_query {
    if k == "*" || strip_event_record_prefix(k) == "*" {
      return true
    }
  }
  false
}

///|
fn attr_query_is_full_projection(attribute_query : ArrayView[String]) -> Bool {
  attribute_query.length() == 0 || attr_query_contains_wildcard(attribute_query)
}

///|
fn WatchAccumulator::add_watch(
  self : WatchAccumulator,
  record_name : String,
  mutation_kind : MutationEventKind,
  watched_fields : ArrayView[String],
) -> Unit {
  let clean_fields = if attr_query_contains_wildcard(watched_fields) {
    []
  } else {
    let normalized : Array[String] = []
    for f in watched_fields {
      let root = normalized_field_root(f)
      if root.length() > 0 {
        normalized.push(root)
      }
    }
    sort_dedup_strings(normalized)
  }
  for i = 0; i < self.watches.length(); i = i + 1 {
    let cur = self.watches[i]
    if cur.record_name == record_name && cur.mutation_kind == mutation_kind {
      let merged = if cur.watched_fields.length() == 0 ||
        clean_fields.length() == 0 {
        []
      } else {
        union_sorted_strings(cur.watched_fields, clean_fields)
      }
      self.watches[i] = {
        record_name,
        mutation_kind,
        watched_fields: ReadOnlyArray::from_array(merged),
      }
      return
    }
  }
  self.watches.push({
    record_name,
    mutation_kind,
    watched_fields: ReadOnlyArray::from_array(clean_fields),
  })
}

///|
fn WatchAccumulator::record_event_entity_subscription(
  self : WatchAccumulator,
  record_name : String,
  match_exp : BoolExp?,
  interaction_event_entities : Map[String, Bool],
) -> Unit {
  if !interaction_event_entities.contains(record_name) {
    return
  }
  let is_default_event_entity = record_name == interaction_event_entity_name
  match extract_constrained_interaction_names(match_exp) {
    None => {
      self.event_entity_wildcards[record_name] = true
      if is_default_event_entity {
        self.wildcard_interaction = true
      }
    }
    Some(names) => {
      let prev = self.event_entity_names.get(record_name).unwrap_or([])
      self.event_entity_names[record_name] = union_sorted_strings(prev, names)
      if is_default_event_entity {
        for n in names {
          self.interaction_names.push(n)
        }
      }
    }
  }
}

///|
fn WatchAccumulator::record_event_entity_interaction_names(
  self : WatchAccumulator,
  record_name : String,
  interaction_names : ArrayView[String],
  interaction_event_entities : Map[String, Bool],
) -> Unit {
  if !interaction_event_entities.contains(record_name) {
    return
  }
  let is_default_event_entity = record_name == interaction_event_entity_name
  if interaction_names.length() == 0 {
    self.event_entity_wildcards[record_name] = true
    if is_default_event_entity {
      self.wildcard_interaction = true
    }
  } else {
    let prev = self.event_entity_names.get(record_name).unwrap_or([])
    self.event_entity_names[record_name] = union_sorted_strings(
      prev,
      sort_dedup_strings(interaction_names),
    )
    if is_default_event_entity {
      for n in interaction_names {
        self.interaction_names.push(n)
      }
    }
  }
}

///|
fn WatchAccumulator::finalize(
  self : WatchAccumulator,
  binding_id : String,
  target : BindingTarget,
) -> ComputationRoutingPlan {
  let sorted_watches = self.watches.copy()
  sorted_watches.sort_by(fn(a, b) {
    let cmp = a.record_name.lexical_compare(b.record_name)
    if cmp != 0 {
      cmp
    } else {
      mutation_kind_rank(a.mutation_kind).compare(
        mutation_kind_rank(b.mutation_kind),
      )
    }
  })
  {
    binding_id,
    target,
    interaction_names: ReadOnlyArray::from_array(
      sort_dedup_strings(self.interaction_names),
    ),
    wildcard_interaction: self.wildcard_interaction,
    record_watches: ReadOnlyArray::from_array(sorted_watches),
  }
}

///|
fn add_relation_join_watch(
  rel_name : String,
  source_record : String,
  inline_fk_map : Map[String, (String, String)],
  acc : WatchAccumulator,
  source_update_fields : Array[String],
) -> Unit {
  acc.add_watch(rel_name, MutationEventKind::Create, [])
  acc.add_watch(rel_name, MutationEventKind::Update, [])
  acc.add_watch(rel_name, MutationEventKind::Delete, [])
  match inline_fk_map.get(rel_name) {
    Some((fk_host, fk_prop)) =>
      if fk_host == source_record {
        source_update_fields.push(fk_prop)
      } else {
        acc.add_watch(fk_host, MutationEventKind::Update, [fk_prop])
      }
    None => ()
  }
}

///|
fn add_join_key_watches(
  host_record : String?,
  source_record : String,
  property_name : String?,
  join_key : JoinKeySpec?,
  idx : SchemaIndex,
  inline_fk_map : Map[String, (String, String)],
  acc : WatchAccumulator,
  source_update_fields : Array[String],
) -> Unit {
  match (host_record, property_name) {
    (Some(hr), Some(rp)) =>
      match idx.entity_rel_props.get(hr) {
        Some(rmap) =>
          match rmap.get(rp) {
            Some(rel_name) =>
              add_relation_join_watch(
                rel_name, source_record, inline_fk_map, acc, source_update_fields,
              )
            None => ()
          }
        None => ()
      }
    _ => ()
  }
  match join_key {
    None => ()
    Some(RelationPath(relation_name~, ..)) =>
      add_relation_join_watch(
        relation_name, source_record, inline_fk_map, acc, source_update_fields,
      )
    Some(KeyEquiJoin(pairs~)) => {
      let host_keys : Array[String] = []
      for pair in pairs {
        source_update_fields.push(pair.source_property)
        host_keys.push(pair.host_property)
      }
      match host_record {
        Some(hr) if host_keys.length() > 0 =>
          acc.add_watch(hr, MutationEventKind::Update, host_keys)
        _ => ()
      }
    }
  }
}

///|
fn add_data_deps_watches(
  owner_record : String?,
  data_deps : ArrayView[DataDepSpec],
  interaction_event_entities : Map[String, Bool],
  acc : WatchAccumulator,
) -> Unit {
  for d in data_deps {
    match d.dep {
      RecordDep(record_name~, attribute_query~, match_exp~) => {
        acc.add_watch(record_name, MutationEventKind::Create, [])
        acc.add_watch(record_name, MutationEventKind::Delete, [])
        acc.record_event_entity_subscription(
          record_name, match_exp, interaction_event_entities,
        )
        if attr_query_is_full_projection(attribute_query) {
          acc.add_watch(record_name, MutationEventKind::Update, [])
        } else {
          let upd_fields : Array[String] = []
          for k in attribute_query {
            upd_fields.push(k)
          }
          match match_exp {
            Some(expr) =>
              for k in expr.referenced_keys() {
                upd_fields.push(k)
              }
            None => ()
          }
          if upd_fields.length() > 0 {
            acc.add_watch(record_name, MutationEventKind::Update, upd_fields)
          }
        }
      }
      PropertyDep(property_path~) =>
        match owner_record {
          Some(hr) => {
            acc.add_watch(hr, MutationEventKind::Create, [])
            acc.add_watch(hr, MutationEventKind::Update, [property_path])
          }
          None => ()
        }
      DictionaryDep(_) => ()
    }
  }
}

///|
fn add_aggregation_watches(
  host_record : String?,
  source_record : String,
  property_name : String?,
  join_key : JoinKeySpec?,
  match_exp : BoolExp?,
  attribute_query : ArrayView[String],
  extra_fields : ArrayView[String],
  has_callback : Bool,
  idx : SchemaIndex,
  inline_fk_map : Map[String, (String, String)],
  interaction_event_entities : Map[String, Bool],
  acc : WatchAccumulator,
) -> Unit {
  acc.add_watch(source_record, MutationEventKind::Create, [])
  acc.add_watch(source_record, MutationEventKind::Delete, [])
  acc.record_event_entity_subscription(
    source_record, match_exp, interaction_event_entities,
  )
  let upd_fields : Array[String] = []
  for f in extra_fields {
    upd_fields.push(f)
  }
  for k in attribute_query {
    upd_fields.push(k)
  }
  match match_exp {
    Some(expr) =>
      for k in expr.referenced_keys() {
        upd_fields.push(k)
      }
    None => ()
  }
  add_join_key_watches(
    host_record, source_record, property_name, join_key, idx, inline_fk_map, acc,
    upd_fields,
  )
  let needs_wildcard = attr_query_contains_wildcard(attribute_query) ||
    (has_callback && attr_query_is_full_projection(attribute_query))
  if needs_wildcard {
    acc.add_watch(source_record, MutationEventKind::Update, [])
  } else if upd_fields.length() > 0 {
    acc.add_watch(source_record, MutationEventKind::Update, upd_fields)
  }
}

///|
priv struct Pass2BindingResult {
  route : ComputationRoutingPlan
  event_entity_wildcards : Map[String, Bool]
  event_entity_names : Map[String, Array[String]]
}

///|
/// Pass 2: Extracts exact four-dimensional routing descriptors for a single `ComputationBinding`.
fn run_pass_2_for_binding(
  b : ComputationBinding,
  idx : SchemaIndex,
  inline_fk_map : Map[String, (String, String)],
  interaction_event_entities : Map[String, Bool],
) -> Pass2BindingResult {
  let acc = WatchAccumulator::new()
  let owner_rec = binding_owner_record(b.target)
  match b.spec {
    Count(c) =>
      add_aggregation_watches(
        owner_rec,
        c.record_name,
        c.property_name,
        b.join_key,
        c.match_exp,
        c.attribute_query,
        [],
        c.callback_name is Some(_),
        idx,
        inline_fk_map,
        interaction_event_entities,
        acc,
      )
    Summation(s) =>
      add_aggregation_watches(
        owner_rec,
        s.record_name,
        s.property_name,
        b.join_key,
        s.match_exp,
        s.attribute_query,
        [s.value_field],
        s.callback_name is Some(_),
        idx,
        inline_fk_map,
        interaction_event_entities,
        acc,
      )
    WeightedSummation(ws) =>
      add_aggregation_watches(
        owner_rec,
        ws.record_name,
        ws.property_name,
        b.join_key,
        ws.match_exp,
        ws.attribute_query,
        [ws.weight_field, ws.value_field],
        ws.callback_name is Some(_),
        idx,
        inline_fk_map,
        interaction_event_entities,
        acc,
      )
    Average(avg) =>
      add_aggregation_watches(
        owner_rec,
        avg.record_name,
        avg.property_name,
        b.join_key,
        avg.match_exp,
        avg.attribute_query,
        [avg.value_field],
        avg.callback_name is Some(_),
        idx,
        inline_fk_map,
        interaction_event_entities,
        acc,
      )
    Every(ev) =>
      add_aggregation_watches(
        owner_rec,
        ev.record_name,
        ev.property_name,
        b.join_key,
        ev.match_exp,
        ev.attribute_query,
        [],
        ev.callback_name is Some(_),
        idx,
        inline_fk_map,
        interaction_event_entities,
        acc,
      )
    Any(an) =>
      add_aggregation_watches(
        owner_rec,
        an.record_name,
        an.property_name,
        b.join_key,
        an.match_exp,
        an.attribute_query,
        [],
        an.callback_name is Some(_),
        idx,
        inline_fk_map,
        interaction_event_entities,
        acc,
      )
    Min(m) => {
      let jk = match m.join_key {
        Some(j) => Some(j)
        None => b.join_key
      }
      add_aggregation_watches(
        owner_rec,
        m.record_name,
        m.property_name,
        jk,
        m.match_exp,
        m.attribute_query,
        [m.value_field],
        false,
        idx,
        inline_fk_map,
        interaction_event_entities,
        acc,
      )
    }
    Max(m) => {
      let jk = match m.join_key {
        Some(j) => Some(j)
        None => b.join_key
      }
      add_aggregation_watches(
        owner_rec,
        m.record_name,
        m.property_name,
        jk,
        m.match_exp,
        m.attribute_query,
        [m.value_field],
        false,
        idx,
        inline_fk_map,
        interaction_event_entities,
        acc,
      )
    }
    LatestBy(lb) => {
      let jk = match lb.join_key {
        Some(j) => Some(j)
        None => b.join_key
      }
      let extra = [lb.order_field, lb.value_field]
      match lb.tie_breaker_field {
        Some(tb) => extra.push(tb)
        None => ()
      }
      add_aggregation_watches(
        owner_rec,
        lb.record_name,
        lb.property_name,
        jk,
        lb.match_exp,
        lb.attribute_query,
        extra,
        false,
        idx,
        inline_fk_map,
        interaction_event_entities,
        acc,
      )
    }
    Lookup(lk) => {
      let jk = match lk.join_key {
        Some(j) => Some(j)
        None => b.join_key
      }
      let host_upd = [lk.pointer_property]
      let target_upd = [lk.target_key]
      for proj in lk.projections {
        target_upd.push(proj.target_property)
      }
      match jk {
        Some(RelationPath(relation_name~, ..)) => {
          add_relation_join_watch(
            relation_name,
            lk.target_entity,
            inline_fk_map,
            acc,
            target_upd,
          )
          match (owner_rec, inline_fk_map.get(relation_name)) {
            (Some(hr), Some((fk_host, fk_prop))) if fk_host == hr =>
              host_upd.push(fk_prop)
            _ => ()
          }
        }
        Some(KeyEquiJoin(pairs~)) =>
          for pair in pairs {
            host_upd.push(pair.host_property)
            target_upd.push(pair.source_property)
          }
        None => ()
      }
      match owner_rec {
        Some(hr) => {
          acc.add_watch(hr, MutationEventKind::Create, [])
          acc.add_watch(hr, MutationEventKind::Update, host_upd)
        }
        None => ()
      }
      acc.add_watch(lk.target_entity, MutationEventKind::Create, [])
      acc.add_watch(lk.target_entity, MutationEventKind::Delete, [])
      acc.add_watch(lk.target_entity, MutationEventKind::Update, target_upd)
      acc.record_event_entity_subscription(
        lk.target_entity,
        None,
        interaction_event_entities,
      )
    }
    KeyedProjection(kp) => {
      for src in kp.sources {
        acc.add_watch(src.record_name, MutationEventKind::Create, [])
        acc.add_watch(src.record_name, MutationEventKind::Delete, [])
        acc.record_event_entity_subscription(
          src.record_name,
          src.match_exp,
          interaction_event_entities,
        )
        if attr_query_is_full_projection(src.attribute_query) {
          acc.add_watch(src.record_name, MutationEventKind::Update, [])
        } else {
          let fields : Array[String] = []
          for k in src.attribute_query {
            fields.push(k)
          }
          match src.match_exp {
            Some(expr) =>
              for k in expr.referenced_keys() {
                fields.push(k)
              }
            None => ()
          }
          acc.add_watch(src.record_name, MutationEventKind::Update, fields)
        }
      }
      add_data_deps_watches(
        owner_rec,
        kp.data_deps,
        interaction_event_entities,
        acc,
      )
    }
    Transform(t) =>
      match t.track {
        DataTrack(record_name~, attribute_query~) => {
          acc.add_watch(record_name, MutationEventKind::Create, [])
          acc.add_watch(record_name, MutationEventKind::Delete, [])
          let upd : ReadOnlyArray[String] = if attr_query_is_full_projection(
              attribute_query,
            ) {
            []
          } else {
            attribute_query
          }
          acc.add_watch(record_name, MutationEventKind::Update, upd)
          acc.record_event_entity_subscription(
            record_name,
            None,
            interaction_event_entities,
          )
        }
        EventTrack(event_deps~) =>
          for ed in event_deps {
            acc.add_watch(ed.record_name, ed.mutation_type, ed.keys)
            if mutation_kind_matches_event(
                ed.mutation_type,
                MutationEventKind::Create,
              ) {
              acc.record_event_entity_interaction_names(
                ed.record_name,
                ed.interaction_names,
                interaction_event_entities,
              )
            }
          }
      }
    StateMachine(sm) =>
      for tr in sm.transfers {
        let fields : ReadOnlyArray[String] = match tr.trigger_mutation {
          Create | Delete => []
          Update | Any => tr.trigger_keys
        }
        acc.add_watch(tr.trigger_record, tr.trigger_mutation, fields)
        if mutation_kind_matches_event(
            tr.trigger_mutation,
            MutationEventKind::Create,
          ) {
          acc.record_event_entity_subscription(
            tr.trigger_record,
            tr.trigger_match,
            interaction_event_entities,
          )
        }
      }
    RecordStateMachine(rsm) =>
      for tr in rsm.transfers {
        let fields : ReadOnlyArray[String] = match tr.trigger_mutation {
          Create | Delete => []
          Update | Any => tr.trigger_keys
        }
        acc.add_watch(tr.trigger_record, tr.trigger_mutation, fields)
        if mutation_kind_matches_event(
            tr.trigger_mutation,
            MutationEventKind::Create,
          ) {
          acc.record_event_entity_subscription(
            tr.trigger_record,
            tr.trigger_match,
            interaction_event_entities,
          )
        }
      }
    ScopedSequence(seq) =>
      match owner_rec {
        Some(hr) => {
          acc.add_watch(hr, MutationEventKind::Create, [])
          acc.record_event_entity_subscription(
            hr,
            seq.match_exp,
            interaction_event_entities,
          )
        }
        None => ()
      }
    RealTime(rt) => {
      add_data_deps_watches(
        owner_rec,
        rt.data_deps,
        interaction_event_entities,
        acc,
      )
      match owner_rec {
        Some(hr) if rt.attribute_query.length() > 0 => {
          acc.add_watch(hr, MutationEventKind::Create, [])
          acc.add_watch(hr, MutationEventKind::Update, rt.attribute_query)
        }
        _ => ()
      }
    }
    RealDictionary(dc) =>
      add_data_deps_watches(
        owner_rec,
        dc.data_deps,
        interaction_event_entities,
        acc,
      )
    Custom(cc) => {
      add_data_deps_watches(
        owner_rec,
        cc.data_deps,
        interaction_event_entities,
        acc,
      )
      for ed in cc.event_deps {
        acc.add_watch(ed.record_name, ed.mutation_type, ed.keys)
        if mutation_kind_matches_event(
            ed.mutation_type,
            MutationEventKind::Create,
          ) {
          acc.record_event_entity_interaction_names(
            ed.record_name,
            ed.interaction_names,
            interaction_event_entities,
          )
        }
      }
      match owner_rec {
        Some(hr) if cc.attribute_query.length() > 0 => {
          acc.add_watch(hr, MutationEventKind::Create, [])
          acc.add_watch(hr, MutationEventKind::Update, cc.attribute_query)
        }
        _ => ()
      }
    }
  }
  {
    route: acc.finalize(b.id, b.target),
    event_entity_wildcards: acc.event_entity_wildcards,
    event_entity_names: acc.event_entity_names,
  }
}

///|
fn binding_subscribes_to_interaction(
  res : Pass2BindingResult,
  it : Interaction,
) -> Bool {
  if res.event_entity_wildcards.contains(it.event_entity_name) {
    return true
  }
  binding_names_interaction(res, it)
}

///|
/// True when the binding subscribes to `it` by naming it explicitly (as opposed to an
/// unconstrained subscription over the whole event entity).
fn binding_names_interaction(
  res : Pass2BindingResult,
  it : Interaction,
) -> Bool {
  match res.event_entity_names.get(it.event_entity_name) {
    Some(names) => names.contains(it.name)
    None => false
  }
}

///|
fn conditions_have_admission_locks(conds : Conditions) -> Bool {
  match conds {
    Single(c) =>
      match c.admission_snapshot {
        Some(snap) => snap.locks.length() > 0
        None => false
      }
    And(l, r) | Or(l, r) =>
      conditions_have_admission_locks(l) || conditions_have_admission_locks(r)
    Not(inner) => conditions_have_admission_locks(inner)
  }
}

///|
fn interaction_has_admission_locks(schema : Schema, it : Interaction) -> Bool {
  match it.admission_snapshot {
    Some(snap) if snap.locks.length() > 0 => return true
    _ => ()
  }
  match schema.effective_conditions(it.name) {
    Some(conds) => conditions_have_admission_locks(conds)
    None => false
  }
}

///|
fn collect_admission_locked_records_from_snapshot(
  snap : AdmissionSnapshot?,
  out : Array[String],
) -> Unit {
  match snap {
    None => ()
    Some(s) =>
      for lock in s.locks {
        match lock {
          RecordLock(record_name~, ..)
          | MatchLock(record_name~, ..)
          | AdmissionLockMode::HierarchyLock(record_name~, ..) =>
            out.push(record_name)
          AdmissionLockMode::RelatedRecordLock(
            child_record_name~,
            parent_record_name~,
            ..
          ) => {
            out.push(child_record_name)
            out.push(parent_record_name)
          }
        }
      }
  }
}

///|
fn collect_admission_locked_records_from_conditions(
  conds : Conditions,
  out : Array[String],
) -> Unit {
  match conds {
    Single(c) =>
      collect_admission_locked_records_from_snapshot(c.admission_snapshot, out)
    And(l, r) | Or(l, r) => {
      collect_admission_locked_records_from_conditions(l, out)
      collect_admission_locked_records_from_conditions(r, out)
    }
    Not(inner) => collect_admission_locked_records_from_conditions(inner, out)
  }
}

///|
fn collect_interaction_locked_records(
  schema : Schema,
  it : Interaction,
) -> Array[String] {
  let out : Array[String] = []
  collect_admission_locked_records_from_snapshot(it.admission_snapshot, out)
  match schema.effective_conditions(it.name) {
    Some(conds) => collect_admission_locked_records_from_conditions(conds, out)
    None => ()
  }
  sort_dedup_strings(out)
}

///|
fn binding_requires_serializable(b : ComputationBinding) -> Bool {
  if b.requires_serializable {
    return true
  }
  match b.spec {
    Transform(t) =>
      match t.track {
        DataTrack(..) => true
        EventTrack(..) => false
      }
    _ => false
  }
}

///|
/// Strictest isolation required by any binding of `schema`, derived from the same
/// `binding_requires_serializable` predicate that Pass 6 applies to reachable bindings.
fn max_binding_isolation(schema : Schema) -> ExecutionIsolation {
  for b in schema.computation_bindings {
    if binding_requires_serializable(b) {
      return ExecutionIsolation::Serializable
    }
  }
  ExecutionIsolation::ReadCommitted
}

///|
/// Cycle-proof BFS over the dependency graph adjacency list returning reachable
/// `ComputationBinding` IDs in deterministic topological order.
fn compute_reachable_bindings(
  seed_indices : ArrayView[Int32],
  dep_graph : DepGraphResult,
  binding_by_id : Map[String, ComputationBinding],
) -> (Array[String], Bool) {
  let n = dep_graph.nodes.length()
  let visited : Array[Bool] = []
  for _i = 0; _i < n; _i = _i + 1 {
    visited.push(false)
  }
  let queue : Array[Int32] = []
  for s in seed_indices {
    if s >= 0 && s < n && !visited[s] {
      visited[s] = true
      queue.push(s)
    }
  }
  let mut head = 0
  while head < queue.length() {
    let u = queue[head]
    head = head + 1
    for v in dep_graph.adj[u] {
      if !visited[v] {
        visited[v] = true
        queue.push(v)
      }
    }
  }
  let reachable : Array[String] = []
  let mut needs_serializable = false
  for i in dep_graph.topological_order {
    if visited[i] &&
      dep_graph.nodes[i].key is Binding(id) &&
      binding_by_id.get(id) is Some(b) {
      reachable.push(id)
      if binding_requires_serializable(b) {
        needs_serializable = true
      }
    }
  }
  (reachable, needs_serializable)
}

///|
fn route_watches_record(
  route : ComputationRoutingPlan,
  record_name : String,
  mutation_kind : MutationEventKind,
) -> Bool {
  for w in route.record_watches {
    if w.record_name == record_name &&
      mutation_kind_matches_event(w.mutation_kind, mutation_kind) {
      return true
    }
  }
  false
}

///|
fn collect_direct_view_and_binding_nodes_watching_record(
  schema : Schema,
  record_name : String,
  mutation_kind : MutationEventKind,
  pass2_results : ArrayView[Pass2BindingResult],
  node_idx_by_key : Map[DepGraphKey, Int32],
  seeds : Array[Int32],
) -> Unit {
  for r in pass2_results {
    if route_watches_record(r.route, record_name, mutation_kind) {
      match node_idx_by_key.get(Binding(r.route.binding_id)) {
        Some(i) => seeds.push(i)
        None => ()
      }
    }
  }
  for e in schema.entities {
    let matches_view = match e.filtered {
      Some(f) => f.base_entity == record_name
      None =>
        match e.merged {
          Some(m) => m.input_entities.contains(record_name)
          None => false
        }
    }
    if matches_view {
      match node_idx_by_key.get(EntityView(e.name)) {
        Some(i) => seeds.push(i)
        None => ()
      }
    }
  }
  for r in schema.relations {
    let matches_view = match r.filtered {
      Some(f) => f.base_relation == record_name
      None =>
        match r.merged {
          Some(m) => m.input_relations.contains(record_name)
          None => false
        }
    }
    if matches_view {
      match node_idx_by_key.get(RelationView(r.name)) {
        Some(i) => seeds.push(i)
        None => ()
      }
    }
  }
}

///|
/// Passes 1, 2, 4 (payload side), and 6 for all Interactions and EventSources.
fn run_passes_1_2_4_6_interactions_and_events(
  schema : Schema,
  idx : SchemaIndex,
  dep_graph : DepGraphResult,
  inline_fk_map : Map[String, (String, String)],
) -> (
  Array[InteractionExecutionPlan],
  Array[EventSourceExecutionPlan],
  Array[ComputationRoutingPlan],
  Map[String, Array[String]],
) raise SchemaError {
  // Collect all entity names that can carry interaction events
  let interaction_event_entities : Map[String, Bool] = Map([])
  interaction_event_entities[interaction_event_entity_name] = true
  for it in schema.interactions {
    interaction_event_entities[it.event_entity_name] = true
  }

  // Pass 2: Build four-dimensional routing descriptors for all normalized ComputationBindings
  let pass2_results : Array[Pass2BindingResult] = []
  let computation_routes : Array[ComputationRoutingPlan] = []
  let binding_by_id : Map[String, ComputationBinding] = Map([])
  for b in schema.computation_bindings {
    let res = run_pass_2_for_binding(
      b, idx, inline_fk_map, interaction_event_entities,
    )
    pass2_results.push(res)
    computation_routes.push(res.route)
    binding_by_id[b.id] = b
  }

  let node_idx_by_key : Map[DepGraphKey, Int32] = Map([])
  for i = 0; i < dep_graph.nodes.length(); i = i + 1 {
    node_idx_by_key[dep_graph.nodes[i].key] = i
  }

  // Pass 1 + Pass 4 (payload) + Pass 6 for every Interaction
  let interaction_plans : Array[InteractionExecutionPlan] = []
  let non_wildcard_subscribers_by_interaction : Map[String, Array[String]] = Map([],
  )
  for it in schema.interactions {
    let direct_subscribers : Array[String] = []
    // Subset of `direct_subscribers` that consume this interaction's own event
    // row (recorded at the same decision points; see
    // `Schema::non_wildcard_subscribers_for_interaction`). Ports declared on
    // other records are direct subscribers for persistence inference but only
    // fire when the interaction mutates those records.
    let event_row_subscribers : Array[String] = []
    // Subset of `event_row_subscribers` that name this interaction explicitly.
    let named_subscribers : Array[String] = []
    let event_seed_indices : Array[Int32] = []

    // 1a. ComputationBindings subscribing to this interaction's event
    for r in pass2_results {
      if binding_subscribes_to_interaction(r, it) {
        direct_subscribers.push(r.route.binding_id)
        event_row_subscribers.push(r.route.binding_id)
        if binding_names_interaction(r, it) {
          named_subscribers.push(r.route.binding_id)
        }
        match node_idx_by_key.get(Binding(r.route.binding_id)) {
          Some(ni) => event_seed_indices.push(ni)
          None => ()
        }
      }
    }

    // 1b. Filtered / Merged views over this interaction's event entity
    for e in schema.entities {
      match e.filtered {
        Some(f) if f.base_entity == it.event_entity_name => {
          let view_filter = extract_constrained_interaction_names(
            Some(f.match_exp),
          )
          if interaction_filter_matches(view_filter, it.name) {
            let vid = "entity:" + e.name
            direct_subscribers.push(vid)
            event_row_subscribers.push(vid)
            if view_filter is Some(_) {
              named_subscribers.push(vid)
            }
            match node_idx_by_key.get(EntityView(e.name)) {
              Some(ni) => event_seed_indices.push(ni)
              None => ()
            }
          }
        }
        _ =>
          match e.merged {
            Some(m) if m.input_entities.contains(it.event_entity_name) => {
              let vid = "entity:" + e.name
              direct_subscribers.push(vid)
              event_row_subscribers.push(vid)
              match node_idx_by_key.get(EntityView(e.name)) {
                Some(ni) => event_seed_indices.push(ni)
                None => ()
              }
            }
            _ => ()
          }
      }
    }

    // 1c. OutboxSpecs subscribing to this interaction
    for ob in schema.outboxes {
      let ob_filter = if ob.interaction_names.length() > 0 {
        Some([..ob.interaction_names])
      } else {
        extract_constrained_interaction_names(ob.match_exp)
      }
      let matches_ob = if ob.interaction_names.length() > 0 {
        ob.interaction_names.contains(it.name)
      } else {
        ob.source_record == it.event_entity_name &&
        mutation_list_matches(ob.mutation_types, MutationEventKind::Create) &&
        interaction_filter_matches(ob_filter, it.name)
      }
      if matches_ob {
        direct_subscribers.push("outbox:" + ob.name)
        // An outbox declared on another record (e.g. an `Update` outbox on a
        // business entity listing `interaction_names`) only fires when the
        // interaction mutates that record; it does not consume the event row.
        if ob.source_record == it.event_entity_name &&
          mutation_list_matches(ob.mutation_types, MutationEventKind::Create) {
          event_row_subscribers.push("outbox:" + ob.name)
          if ob_filter is Some(_) {
            named_subscribers.push("outbox:" + ob.name)
          }
        }
      }
    }

    // 1d. ExternalProcessSpecs triggered by this interaction
    for ep in schema.external_processes {
      let ep_filter = if ep.trigger_interaction_names.length() > 0 {
        Some([..ep.trigger_interaction_names])
      } else {
        extract_constrained_interaction_names(ep.trigger_match)
      }
      let matches_ep = if ep.trigger_interaction_names.length() > 0 {
        ep.trigger_interaction_names.contains(it.name)
      } else {
        ep.host_entity == it.event_entity_name &&
        interaction_filter_matches(ep_filter, it.name)
      }
      if matches_ep {
        direct_subscribers.push("external_process:" + ep.name)
        // A process hosted on another record only starts when the interaction
        // mutates a host row; it does not consume the event row.
        if ep.host_entity == it.event_entity_name {
          event_row_subscribers.push("external_process:" + ep.name)
          if ep_filter is Some(_) {
            named_subscribers.push("external_process:" + ep.name)
          }
        }
      }
    }

    // 1e. RecordMutationSideEffects subscribing to this interaction's event entity
    for se in schema.side_effects {
      if se.record_name == it.event_entity_name &&
        mutation_list_matches(se.mutation_types, MutationEventKind::Create) {
        direct_subscribers.push("side_effect:" + se.name)
        event_row_subscribers.push("side_effect:" + se.name)
      }
    }

    let sorted_direct_subscribers = sort_dedup_strings(direct_subscribers)
    // An unconstrained subscription is a wildcard only on the shared default
    // event entity; on a dedicated `event_entity_name` it subscribes to that
    // entity's own event stream, so every event-row subscriber there counts.
    non_wildcard_subscribers_by_interaction[it.name] = if it.event_entity_name ==
      interaction_event_entity_name {
      sort_dedup_strings(named_subscribers)
    } else {
      sort_dedup_strings(event_row_subscribers)
    }
    let has_consumers = sorted_direct_subscribers.length() > 0
    let has_locks = interaction_has_admission_locks(schema, it)
    let has_idempotency = it.idempotency is Some(_)
    let is_get = it.action.kind == ActionKind::Get

    // Pass 1 Conflict Check 1: Ephemeral with active consumers
    if it.persistence == EventPersistence::Ephemeral && has_consumers {
      raise SchemaError::ConflictingPersistenceAnnotation(
        interaction=it.name,
        detail="interaction '\{it.name}' is annotated EventPersistence::Ephemeral but has active event subscribers: [" +
          sorted_direct_subscribers.join(", ") +
          "]",
      )
    }

    // Pass 1 Conflict Check 2: Get + Replica with AdmissionSnapshot row locks or IdempotencySpec
    if is_get &&
      it.read_consistency is ReadConsistency::Replica(_) &&
      (has_locks || has_idempotency) {
      raise SchemaError::ConflictingReadConsistencyAnnotation(
        interaction=it.name,
        detail="Get interaction '\{it.name}' cannot combine ReadConsistency::Replica with AdmissionSnapshot locks or IdempotencySpec",
      )
    }

    let (capture_result_ids, audit_retention_ttl_ms) = match it.persistence {
      TransactionalAudit(capture_result_ids~, retention_ttl_ms~) =>
        (capture_result_ids, retention_ttl_ms)
      _ => (false, None)
    }
    let emit_telemetry = match it.persistence {
      TelemetryStream => true
      _ => false
    }

    let (execution_mode, persist_interaction_event, run_retention_hook) = if is_get {
      match it.persistence {
        TransactionalAudit(..) =>
          (ExecutionMode::TransactionalWrite, true, true)
        Auto | TelemetryStream | Ephemeral =>
          if has_consumers {
            (ExecutionMode::TransactionalWrite, true, true)
          } else if has_locks || has_idempotency {
            (ExecutionMode::TransactionalRead, false, false)
          } else {
            (ExecutionMode::ReadOnlyQuery, false, false)
          }
      }
    } else {
      let persist = match it.persistence {
        Auto | TransactionalAudit(..) => true
        TelemetryStream => has_consumers
        Ephemeral => false
      }
      (ExecutionMode::TransactionalWrite, persist, true)
    }

    // Pass 6: Reachable computation closure (cycle-proof BFS)
    let reach_seeds : Array[Int32] = []
    if persist_interaction_event {
      for s in event_seed_indices {
        reach_seeds.push(s)
      }
    }
    if !is_get {
      let mut_kind = action_kind_to_mutation_kind(it.action.kind)
      match it.data {
        Some(ds) =>
          collect_direct_view_and_binding_nodes_watching_record(
            schema,
            ds.record_name,
            mut_kind,
            pass2_results,
            node_idx_by_key,
            reach_seeds,
          )
        None =>
          for locked_rec in collect_interaction_locked_records(schema, it) {
            collect_direct_view_and_binding_nodes_watching_record(
              schema,
              locked_rec,
              MutationEventKind::Any,
              pass2_results,
              node_idx_by_key,
              reach_seeds,
            )
          }
      }
    }

    let (reachable_computation_ids, needs_serializable) = compute_reachable_bindings(
      reach_seeds, dep_graph, binding_by_id,
    )

    let skip_scheduler_wakeup = if is_get {
      !persist_interaction_event || reachable_computation_ids.length() == 0
    } else {
      it.auto_erase_subject is None &&
      reachable_computation_ids.length() == 0 &&
      (it.data is Some(_) || dep_graph.nodes.length() == 0)
    }

    let isolation = match execution_mode {
      ExecutionMode::ReadOnlyQuery => ExecutionIsolation::ReadOnly
      ExecutionMode::TransactionalRead | ExecutionMode::TransactionalWrite =>
        if needs_serializable {
          ExecutionIsolation::Serializable
        } else {
          ExecutionIsolation::ReadCommitted
        }
    }
    let route_to_read_replica = isolation == ExecutionIsolation::ReadOnly &&
      it.read_consistency is ReadConsistency::Replica(_)

    // Pass 4: Payload pruning, @secret, and @storageMode(ExternalBlobRef)
    let redacted_payload : Array[String] = []
    let blob_payload : Array[String] = []
    match it.payload {
      Some(payload) =>
        for item in payload.items {
          if item.sensitivity.is_secret() {
            redacted_payload.push(item.name)
          }
          if item.storage_mode is StorageMode::ExternalBlobRef(_) {
            blob_payload.push(item.name)
          }
        }
      None => ()
    }
    let retain_payload_after_commit = persist_interaction_event ||
      has_idempotency ||
      emit_telemetry

    interaction_plans.push({
      interaction_name: it.name,
      action_kind: it.action.kind,
      visibility: it.visibility,
      persistence: it.persistence,
      read_consistency: it.read_consistency,
      execution_mode,
      persist_interaction_event,
      emit_telemetry,
      capture_result_ids,
      audit_retention_ttl_ms,
      run_retention_hook,
      skip_scheduler_wakeup,
      isolation,
      route_to_read_replica,
      direct_subscriber_ids: ReadOnlyArray::from_array(
        sorted_direct_subscribers,
      ),
      reachable_computation_ids: ReadOnlyArray::from_array(
        reachable_computation_ids,
      ),
      redacted_payload_items: ReadOnlyArray::from_array(
        sort_dedup_strings(redacted_payload),
      ),
      external_blob_payload_items: ReadOnlyArray::from_array(
        sort_dedup_strings(blob_payload),
      ),
      retain_payload_after_commit,
    })
  }

  // Pass 1 + Pass 6 for every EventSource
  let event_source_plans : Array[EventSourceExecutionPlan] = []
  for es in schema.event_sources {
    let es_seeds : Array[Int32] = []
    collect_direct_view_and_binding_nodes_watching_record(
      schema,
      es.entity_name,
      MutationEventKind::Create,
      pass2_results,
      node_idx_by_key,
      es_seeds,
    )
    let mut has_port_consumer = false
    for ob in schema.outboxes {
      if ob.interaction_names.length() == 0 &&
        ob.source_record == es.entity_name &&
        mutation_list_matches(ob.mutation_types, MutationEventKind::Create) {
        has_port_consumer = true
      }
    }
    for ep in schema.external_processes {
      if ep.trigger_interaction_names.length() == 0 &&
        ep.host_entity == es.entity_name {
        has_port_consumer = true
      }
    }
    for se in schema.side_effects {
      if se.record_name == es.entity_name &&
        mutation_list_matches(se.mutation_types, MutationEventKind::Create) {
        has_port_consumer = true
      }
    }
    let has_consumers = es_seeds.length() > 0 || has_port_consumer
    if es.persistence == EventPersistence::Ephemeral && has_consumers {
      raise SchemaError::ConflictingPersistenceAnnotation(
        interaction=es.name,
        detail="EventSource '\{es.name}' is annotated EventPersistence::Ephemeral but has active consumers on entity '\{es.entity_name}'",
      )
    }
    let emit_telemetry = match es.persistence {
      TelemetryStream => true
      _ => false
    }
    let persist_event = match es.persistence {
      Auto | TransactionalAudit(..) => true
      TelemetryStream => has_consumers
      Ephemeral => false
    }
    let (reachable_computation_ids, needs_serializable) = if persist_event {
      compute_reachable_bindings(es_seeds, dep_graph, binding_by_id)
    } else {
      ([], false)
    }
    let skip_scheduler_wakeup = !persist_event ||
      reachable_computation_ids.length() == 0
    let isolation = if needs_serializable {
      ExecutionIsolation::Serializable
    } else {
      ExecutionIsolation::ReadCommitted
    }
    event_source_plans.push({
      event_source_name: es.name,
      entity_name: es.entity_name,
      persistence: es.persistence,
      persist_event,
      emit_telemetry,
      skip_scheduler_wakeup,
      isolation,
      reachable_computation_ids: ReadOnlyArray::from_array(
        reachable_computation_ids,
      ),
    })
  }

  (
    interaction_plans, event_source_plans, computation_routes, non_wildcard_subscribers_by_interaction,
  )
}

///|
fn add_live_old_col(
  record_name : String,
  col : String,
  known_fields_cache : Map[String, Map[String, Bool]],
  live_map : Map[String, Map[String, Bool]],
) -> Unit {
  if col.length() == 0 {
    return
  }
  match known_fields_cache.get(record_name) {
    None => ()
    Some(known) =>
      if known.contains(col) {
        match live_map.get(record_name) {
          Some(m) => m[col] = true
          None => {
            let m : Map[String, Bool] = Map([])
            m[col] = true
            live_map[record_name] = m
          }
        }
      }
  }
}

///|
fn mark_full_old_snapshot(
  record_name : String,
  known_fields_cache : Map[String, Map[String, Bool]],
  full_map : Map[String, Bool],
) -> Unit {
  if known_fields_cache.contains(record_name) {
    full_map[record_name] = true
  }
}

///|
fn add_dotted_live_old_path(
  start_record : String,
  raw_path : String,
  idx : SchemaIndex,
  known_fields_cache : Map[String, Map[String, Bool]],
  live_map : Map[String, Map[String, Bool]],
) -> Unit {
  let clean = strip_event_record_prefix(raw_path)
  let segs = split_dotted_segments(clean)
  if segs.length() == 0 {
    return
  }
  add_live_old_col(start_record, segs[0], known_fields_cache, live_map)
  if segs.length() == 1 {
    return
  }
  let mut cur_rec = start_record
  for i = 0; i < segs.length() - 1; i = i + 1 {
    let seg = segs[i]
    let next_seg = segs[i + 1]
    let rel_name_opt = match idx.entity_rel_props.get(cur_rec) {
      Some(rmap) => rmap.get(seg)
      None => None
    }
    match rel_name_opt {
      None => break
      Some(rel_name) =>
        match idx.relation_map.get(rel_name) {
          None => break
          Some(rel) => {
            guard idx.other_end(rel, cur_rec, seg) is Some(next_rec) else {
              break
            }
            add_live_old_col(next_rec, next_seg, known_fields_cache, live_map)
            cur_rec = next_rec
          }
        }
    }
  }
}

///|
fn add_match_exp_live_old(
  record_name : String,
  match_exp : BoolExp?,
  idx : SchemaIndex,
  known_fields_cache : Map[String, Map[String, Bool]],
  live_map : Map[String, Map[String, Bool]],
) -> Unit {
  match match_exp {
    None => ()
    Some(expr) =>
      for k in expr.referenced_keys() {
        add_dotted_live_old_path(
          record_name, k, idx, known_fields_cache, live_map,
        )
      }
  }
}

///|
fn add_relation_join_live_old(
  rel_name : String,
  inline_fk_map : Map[String, (String, String)],
  known_fields_cache : Map[String, Map[String, Bool]],
  live_map : Map[String, Map[String, Bool]],
) -> Unit {
  add_live_old_col(rel_name, "source", known_fields_cache, live_map)
  add_live_old_col(rel_name, "target", known_fields_cache, live_map)
  match inline_fk_map.get(rel_name) {
    Some((fk_host, fk_prop)) =>
      add_live_old_col(fk_host, fk_prop, known_fields_cache, live_map)
    None => ()
  }
}

///|
fn add_join_key_live_old(
  host_record : String?,
  source_record : String,
  property_name : String?,
  join_key : JoinKeySpec?,
  idx : SchemaIndex,
  inline_fk_map : Map[String, (String, String)],
  known_fields_cache : Map[String, Map[String, Bool]],
  live_map : Map[String, Map[String, Bool]],
) -> Unit {
  match (host_record, property_name) {
    (Some(hr), Some(rp)) =>
      match idx.entity_rel_props.get(hr) {
        Some(rmap) =>
          match rmap.get(rp) {
            Some(rel_name) =>
              add_relation_join_live_old(
                rel_name, inline_fk_map, known_fields_cache, live_map,
              )
            None => ()
          }
        None => ()
      }
    _ => ()
  }
  match join_key {
    None => ()
    Some(RelationPath(relation_name~, ..)) =>
      add_relation_join_live_old(
        relation_name, inline_fk_map, known_fields_cache, live_map,
      )
    Some(KeyEquiJoin(pairs~)) =>
      for pair in pairs {
        match host_record {
          Some(hr) =>
            add_live_old_col(
              hr,
              pair.host_property,
              known_fields_cache,
              live_map,
            )
          None => ()
        }
        add_live_old_col(
          source_record,
          pair.source_property,
          known_fields_cache,
          live_map,
        )
      }
  }
}

///|
fn add_data_deps_live_old(
  owner_record : String?,
  data_deps : ArrayView[DataDepSpec],
  idx : SchemaIndex,
  known_fields_cache : Map[String, Map[String, Bool]],
  live_map : Map[String, Map[String, Bool]],
  full_map : Map[String, Bool],
) -> Unit {
  for d in data_deps {
    match d.dep {
      RecordDep(record_name~, attribute_query~, match_exp~) => {
        add_match_exp_live_old(
          record_name, match_exp, idx, known_fields_cache, live_map,
        )
        if attr_query_is_full_projection(attribute_query) {
          mark_full_old_snapshot(record_name, known_fields_cache, full_map)
        } else {
          for k in attribute_query {
            add_dotted_live_old_path(
              record_name, k, idx, known_fields_cache, live_map,
            )
          }
        }
      }
      PropertyDep(property_path~) =>
        match owner_record {
          Some(hr) =>
            add_dotted_live_old_path(
              hr, property_path, idx, known_fields_cache, live_map,
            )
          None => ()
        }
      DictionaryDep(_) => ()
    }
  }
}

///|
fn add_aggregation_live_old(
  host_record : String?,
  source_record : String,
  property_name : String?,
  join_key : JoinKeySpec?,
  match_exp : BoolExp?,
  attribute_query : ArrayView[String],
  extra_fields : ArrayView[String],
  has_callback : Bool,
  idx : SchemaIndex,
  inline_fk_map : Map[String, (String, String)],
  known_fields_cache : Map[String, Map[String, Bool]],
  live_map : Map[String, Map[String, Bool]],
  full_map : Map[String, Bool],
) -> Unit {
  for f in extra_fields {
    add_dotted_live_old_path(
      source_record, f, idx, known_fields_cache, live_map,
    )
  }
  for k in attribute_query {
    if k != "*" && strip_event_record_prefix(k) != "*" {
      add_dotted_live_old_path(
        source_record, k, idx, known_fields_cache, live_map,
      )
    }
  }
  add_match_exp_live_old(
    source_record, match_exp, idx, known_fields_cache, live_map,
  )
  add_join_key_live_old(
    host_record, source_record, property_name, join_key, idx, inline_fk_map, known_fields_cache,
    live_map,
  )
  if attr_query_contains_wildcard(attribute_query) ||
    (has_callback && attr_query_is_full_projection(attribute_query)) {
    mark_full_old_snapshot(source_record, known_fields_cache, full_map)
  }
}

///|
fn propagate_view_liveness_to_bases(
  record_name : String,
  idx : SchemaIndex,
  known_fields_cache : Map[String, Map[String, Bool]],
  live_map : Map[String, Map[String, Bool]],
  full_map : Map[String, Bool],
) -> Unit {
  let src_cols : Array[String] = match live_map.get(record_name) {
    Some(m) => {
      let arr : Array[String] = []
      m.each(fn(k, _v) { arr.push(k) })
      arr
    }
    None => []
  }
  let src_full = full_map.contains(record_name)
  if src_cols.length() == 0 && !src_full {
    return
  }
  let visited : Map[String, Bool] = Map([])
  let queue : Array[String] = [record_name]
  let mut head = 0
  while head < queue.length() {
    let cur = queue[head]
    head = head + 1
    if visited.contains(cur) {
      continue
    }
    visited[cur] = true
    if cur != record_name {
      for col in src_cols {
        add_live_old_col(cur, col, known_fields_cache, live_map)
      }
      if src_full {
        mark_full_old_snapshot(cur, known_fields_cache, full_map)
      }
    }
    match idx.entity_map.get(cur) {
      Some(e) => {
        match e.filtered {
          Some(f) => queue.push(f.base_entity)
          None => ()
        }
        match e.merged {
          Some(m) =>
            for inp in m.input_entities {
              queue.push(inp)
            }
          None => ()
        }
      }
      None => ()
    }
    match idx.relation_map.get(cur) {
      Some(r) => {
        match r.filtered {
          Some(f) => queue.push(f.base_relation)
          None => ()
        }
        match r.merged {
          Some(m) =>
            for inp in m.input_relations {
              queue.push(inp)
            }
          None => ()
        }
      }
      None => ()
    }
  }
}

///|
/// Pass 4 conservative annotation join across all reachable view layers (`FilteredEntity`,
/// `MergedEntity`, `FilteredRelation`, `MergedRelation`, arbitrary nesting, cycle-proof BFS).
/// Guarantees:
/// - `Secret` and `ExternalBlobRef` are of the column, so what one record of a table declares
///   holds for every record in that table, `table_records`: `Secret` is never downgraded to
///   `Public`, nor `ExternalBlobRef` to `Inline`, taking the conservative minimum
///   `max_inline_bytes`;
/// - `Pii` bindings tell whose a row is, so they are those of the record, of what it is made of
///   and of `wholes`, what it is a part of, but not those of another input. They are unioned and
///   deduplicated by `(column, subject_kind, subject_key_path)`.
fn collect_pass4_annotations_for_record(
  record_name : String,
  is_relation : Bool,
  idx : SchemaIndex,
  table_records : Array[String],
  wholes : Array[String],
) -> (Array[String], Array[PiiFieldBinding], Array[ExternalBlobColumn]) {
  let secret_set : Map[String, Bool] = Map([])
  let pii_seen : Map[String, Bool] = Map([])
  let pii_bindings : Array[PiiFieldBinding] = []
  let blob_min_bytes : Map[String, Int32] = Map([])

  let record_pii = fn(p : Property) -> Unit {
    if p.sensitivity
      is (Pii(subject_kind~, subject_key_path~)
      | SecretPii(subject_kind~, subject_key_path~)) {
      let key = p.name + "\u0000" + subject_kind + "\u0000" + subject_key_path
      if !pii_seen.contains(key) {
        pii_seen[key] = true
        pii_bindings.push({ column: p.name, subject_kind, subject_key_path, })
      }
    }
  }
  let declared = fn(name : String) -> Array[Property] {
    if is_relation {
      idx.relation_map
      .get(name)
      .map_or([], relation => relation.declared_properties())
    } else {
      idx.entity_map
      .get(name)
      .map_or([], entity => entity.declared_properties())
    }
  }
  for name in table_records {
    for p in declared(name) {
      if p.sensitivity.is_secret() {
        secret_set[p.name] = true
      }
      if p.storage_mode is ExternalBlobRef(max_inline_bytes~) {
        let least = blob_min_bytes.get_or_default(p.name, max_inline_bytes)
        blob_min_bytes[p.name] = if max_inline_bytes < least {
          max_inline_bytes
        } else {
          least
        }
      }
    }
  }
  for name in wholes {
    for p in declared(name) {
      record_pii(p)
    }
  }

  let visited : Map[String, Bool] = Map([])
  let queue : Array[String] = [record_name]
  let mut head = 0
  while head < queue.length() {
    let cur = queue[head]
    head = head + 1
    if visited.contains(cur) {
      continue
    }
    visited[cur] = true
    if !is_relation {
      match idx.entity_map.get(cur) {
        None => ()
        Some(e) => {
          for p in e.declared_properties() {
            record_pii(p)
          }
          match e.filtered {
            Some(f) => queue.push(f.base_entity)
            None => ()
          }
          match e.merged {
            Some(m) =>
              for inp in m.input_entities {
                queue.push(inp)
              }
            None => ()
          }
        }
      }
    } else {
      match idx.relation_map.get(cur) {
        None => ()
        Some(r) => {
          for p in r.declared_properties() {
            record_pii(p)
          }
          match r.filtered {
            Some(f) => queue.push(f.base_relation)
            None => ()
          }
          match r.merged {
            Some(m) =>
              for inp in m.input_relations {
                queue.push(inp)
              }
            None => ()
          }
        }
      }
    }
  }

  let secrets : Array[String] = []
  secret_set.each(fn(k, _v) { secrets.push(k) })
  pii_bindings.sort_by(fn(a, b) {
    let c1 = a.column.lexical_compare(b.column)
    if c1 != 0 {
      return c1
    }
    let c2 = a.subject_kind.lexical_compare(b.subject_kind)
    if c2 != 0 {
      return c2
    }
    a.subject_key_path.lexical_compare(b.subject_key_path)
  })
  let external_blobs : Array[ExternalBlobColumn] = []
  blob_min_bytes.each(fn(col, max_inline_bytes) {
    external_blobs.push({ column: col, max_inline_bytes, })
  })
  external_blobs.sort_by(fn(a, b) { a.column.lexical_compare(b.column) })
  (sort_dedup_strings(secrets), pii_bindings, external_blobs)
}

///|
/// Passes 3 & 4 (record side):
/// Computes `live_old_columns`, `requires_full_old_record_snapshot`,
/// `redacted_secret_columns`, `pii_bindings`, and `external_blob_columns` for every Entity & Relation.
fn run_passes_3_4_records(
  schema : Schema,
  idx : SchemaIndex,
) -> Array[RecordAnalysisPlan] {
  let known_fields_cache : Map[String, Map[String, Bool]] = Map([])
  for e in schema.entities {
    known_fields_cache[e.name] = collect_known_fields_for_record(e.name, idx)
  }
  for r in schema.relations {
    known_fields_cache[r.name] = collect_known_fields_for_record(r.name, idx)
  }
  let entity_wholes = entity_wholes(idx.entity_map)
  let entity_roots = record_roots(idx.entity_map.keys(), entity_wholes)
  // The foreign key is in the table of the host, though the relation may be
  // declared on a view of it. Whatever is in this table has it: a row of a
  // merged entity is written, and told of, as one of its input
  let inline_fk_map = foreign_key_hosts(schema, idx)
  for _, host in inline_fk_map {
    for name, root in entity_roots {
      if entity_roots.get(host.0) == Some(root) &&
        known_fields_cache.get(name) is Some(known) {
        known[host.1] = true
      }
    }
  }

  let live_map : Map[String, Map[String, Bool]] = Map([])
  let full_map : Map[String, Bool] = Map([])

  // 1. FilteredEntity / FilteredRelation predicates
  for e in schema.entities {
    match e.filtered {
      Some(f) =>
        add_match_exp_live_old(
          f.base_entity,
          Some(f.match_exp),
          idx,
          known_fields_cache,
          live_map,
        )
      None => ()
    }
  }
  for r in schema.relations {
    match r.filtered {
      Some(f) =>
        add_match_exp_live_old(
          f.base_relation,
          Some(f.match_exp),
          idx,
          known_fields_cache,
          live_map,
        )
      None => ()
    }
  }

  // 2. All normalized ComputationBindings (exhaustive over all 18 ComputationSpec variants)
  for b in schema.computation_bindings {
    let owner_rec = binding_owner_record(b.target)
    match b.spec {
      Count(c) =>
        add_aggregation_live_old(
          owner_rec,
          c.record_name,
          c.property_name,
          b.join_key,
          c.match_exp,
          c.attribute_query,
          [],
          c.callback_name is Some(_),
          idx,
          inline_fk_map,
          known_fields_cache,
          live_map,
          full_map,
        )
      Summation(s) =>
        add_aggregation_live_old(
          owner_rec,
          s.record_name,
          s.property_name,
          b.join_key,
          s.match_exp,
          s.attribute_query,
          [s.value_field],
          s.callback_name is Some(_),
          idx,
          inline_fk_map,
          known_fields_cache,
          live_map,
          full_map,
        )
      WeightedSummation(ws) =>
        add_aggregation_live_old(
          owner_rec,
          ws.record_name,
          ws.property_name,
          b.join_key,
          ws.match_exp,
          ws.attribute_query,
          [ws.weight_field, ws.value_field],
          ws.callback_name is Some(_),
          idx,
          inline_fk_map,
          known_fields_cache,
          live_map,
          full_map,
        )
      Average(avg) =>
        add_aggregation_live_old(
          owner_rec,
          avg.record_name,
          avg.property_name,
          b.join_key,
          avg.match_exp,
          avg.attribute_query,
          [avg.value_field],
          avg.callback_name is Some(_),
          idx,
          inline_fk_map,
          known_fields_cache,
          live_map,
          full_map,
        )
      Every(ev) =>
        add_aggregation_live_old(
          owner_rec,
          ev.record_name,
          ev.property_name,
          b.join_key,
          ev.match_exp,
          ev.attribute_query,
          [],
          ev.callback_name is Some(_),
          idx,
          inline_fk_map,
          known_fields_cache,
          live_map,
          full_map,
        )
      Any(an) =>
        add_aggregation_live_old(
          owner_rec,
          an.record_name,
          an.property_name,
          b.join_key,
          an.match_exp,
          an.attribute_query,
          [],
          an.callback_name is Some(_),
          idx,
          inline_fk_map,
          known_fields_cache,
          live_map,
          full_map,
        )
      Min(m) => {
        let jk = match m.join_key {
          Some(j) => Some(j)
          None => b.join_key
        }
        add_aggregation_live_old(
          owner_rec,
          m.record_name,
          m.property_name,
          jk,
          m.match_exp,
          m.attribute_query,
          [m.value_field],
          false,
          idx,
          inline_fk_map,
          known_fields_cache,
          live_map,
          full_map,
        )
      }
      Max(m) => {
        let jk = match m.join_key {
          Some(j) => Some(j)
          None => b.join_key
        }
        add_aggregation_live_old(
          owner_rec,
          m.record_name,
          m.property_name,
          jk,
          m.match_exp,
          m.attribute_query,
          [m.value_field],
          false,
          idx,
          inline_fk_map,
          known_fields_cache,
          live_map,
          full_map,
        )
      }
      LatestBy(lb) => {
        let jk = match lb.join_key {
          Some(j) => Some(j)
          None => b.join_key
        }
        let extra = [lb.order_field, lb.value_field]
        match lb.tie_breaker_field {
          Some(tb) => extra.push(tb)
          None => ()
        }
        add_aggregation_live_old(
          owner_rec,
          lb.record_name,
          lb.property_name,
          jk,
          lb.match_exp,
          lb.attribute_query,
          extra,
          false,
          idx,
          inline_fk_map,
          known_fields_cache,
          live_map,
          full_map,
        )
      }
      Lookup(lk) => {
        let jk = match lk.join_key {
          Some(j) => Some(j)
          None => b.join_key
        }
        match owner_rec {
          Some(hr) =>
            add_live_old_col(
              hr,
              lk.pointer_property,
              known_fields_cache,
              live_map,
            )
          None => ()
        }
        add_live_old_col(
          lk.target_entity,
          lk.target_key,
          known_fields_cache,
          live_map,
        )
        for proj in lk.projections {
          add_live_old_col(
            lk.target_entity,
            proj.target_property,
            known_fields_cache,
            live_map,
          )
        }
        add_join_key_live_old(
          owner_rec,
          lk.target_entity,
          None,
          jk,
          idx,
          inline_fk_map,
          known_fields_cache,
          live_map,
        )
      }
      KeyedProjection(kp) => {
        for src in kp.sources {
          add_match_exp_live_old(
            src.record_name,
            src.match_exp,
            idx,
            known_fields_cache,
            live_map,
          )
          if attr_query_is_full_projection(src.attribute_query) {
            mark_full_old_snapshot(
              src.record_name,
              known_fields_cache,
              full_map,
            )
          } else {
            for k in src.attribute_query {
              add_dotted_live_old_path(
                src.record_name,
                k,
                idx,
                known_fields_cache,
                live_map,
              )
            }
          }
        }
        add_data_deps_live_old(
          owner_rec,
          kp.data_deps,
          idx,
          known_fields_cache,
          live_map,
          full_map,
        )
      }
      Transform(t) =>
        match t.track {
          DataTrack(record_name~, attribute_query~) =>
            if attr_query_is_full_projection(attribute_query) {
              mark_full_old_snapshot(record_name, known_fields_cache, full_map)
            } else {
              for k in attribute_query {
                add_dotted_live_old_path(
                  record_name, k, idx, known_fields_cache, live_map,
                )
              }
            }
          EventTrack(event_deps~) =>
            for ed in event_deps {
              if ed.mutation_type != MutationEventKind::Create {
                if ed.keys.length() > 0 {
                  for k in ed.keys {
                    add_dotted_live_old_path(
                      ed.record_name,
                      k,
                      idx,
                      known_fields_cache,
                      live_map,
                    )
                  }
                } else {
                  mark_full_old_snapshot(
                    ed.record_name,
                    known_fields_cache,
                    full_map,
                  )
                }
              }
            }
        }
      StateMachine(sm) =>
        for tr in sm.transfers {
          if tr.trigger_mutation != MutationEventKind::Create {
            for k in tr.trigger_keys {
              add_dotted_live_old_path(
                tr.trigger_record,
                k,
                idx,
                known_fields_cache,
                live_map,
              )
            }
            add_match_exp_live_old(
              tr.trigger_record,
              tr.trigger_match,
              idx,
              known_fields_cache,
              live_map,
            )
            add_dotted_live_old_path(
              tr.trigger_record,
              tr.target_id_path,
              idx,
              known_fields_cache,
              live_map,
            )
            if tr.trigger_keys.length() == 0 && tr.trigger_match is None {
              mark_full_old_snapshot(
                tr.trigger_record,
                known_fields_cache,
                full_map,
              )
            }
          }
        }
      RecordStateMachine(rsm) =>
        for tr in rsm.transfers {
          match (owner_rec, tr.host_match) {
            (Some(hr), Some(_)) =>
              add_match_exp_live_old(
                hr,
                tr.host_match,
                idx,
                known_fields_cache,
                live_map,
              )
            _ => ()
          }
          if tr.trigger_mutation != MutationEventKind::Create {
            for k in tr.trigger_keys {
              add_dotted_live_old_path(
                tr.trigger_record,
                k,
                idx,
                known_fields_cache,
                live_map,
              )
            }
            add_match_exp_live_old(
              tr.trigger_record,
              tr.trigger_match,
              idx,
              known_fields_cache,
              live_map,
            )
            add_dotted_live_old_path(
              tr.trigger_record,
              tr.target_id_path,
              idx,
              known_fields_cache,
              live_map,
            )
            if tr.trigger_keys.length() == 0 && tr.trigger_match is None {
              mark_full_old_snapshot(
                tr.trigger_record,
                known_fields_cache,
                full_map,
              )
            }
          }
        }
      ScopedSequence(_) => ()
      RealTime(rt) => {
        add_data_deps_live_old(
          owner_rec,
          rt.data_deps,
          idx,
          known_fields_cache,
          live_map,
          full_map,
        )
        match owner_rec {
          Some(hr) =>
            if attr_query_contains_wildcard(rt.attribute_query) {
              mark_full_old_snapshot(hr, known_fields_cache, full_map)
            } else {
              for k in rt.attribute_query {
                add_dotted_live_old_path(
                  hr, k, idx, known_fields_cache, live_map,
                )
              }
            }
          None => ()
        }
      }
      RealDictionary(dc) =>
        add_data_deps_live_old(
          owner_rec,
          dc.data_deps,
          idx,
          known_fields_cache,
          live_map,
          full_map,
        )
      Custom(cc) => {
        add_data_deps_live_old(
          owner_rec,
          cc.data_deps,
          idx,
          known_fields_cache,
          live_map,
          full_map,
        )
        for ed in cc.event_deps {
          if ed.mutation_type != MutationEventKind::Create {
            if ed.keys.length() > 0 {
              for k in ed.keys {
                add_dotted_live_old_path(
                  ed.record_name,
                  k,
                  idx,
                  known_fields_cache,
                  live_map,
                )
              }
            } else {
              mark_full_old_snapshot(
                ed.record_name,
                known_fields_cache,
                full_map,
              )
            }
          }
        }
        match owner_rec {
          Some(hr) =>
            if attr_query_contains_wildcard(cc.attribute_query) {
              mark_full_old_snapshot(hr, known_fields_cache, full_map)
            } else {
              for k in cc.attribute_query {
                add_dotted_live_old_path(
                  hr, k, idx, known_fields_cache, live_map,
                )
              }
            }
          None => ()
        }
      }
    }
  }

  // 3. OutboxSpec Update/Delete subscriptions & rising-edge match_exp liveness
  for ob in schema.outboxes {
    let watches_upd_or_del = mutation_list_matches(
        ob.mutation_types,
        MutationEventKind::Update,
      ) ||
      mutation_list_matches(ob.mutation_types, MutationEventKind::Delete)
    if watches_upd_or_del || ob.trigger_on_enter_match {
      add_match_exp_live_old(
        ob.source_record,
        ob.match_exp,
        idx,
        known_fields_cache,
        live_map,
      )
    }
    if watches_upd_or_del && ob.include_old_record {
      if ob.payload_fields.length() > 0 {
        for pf in ob.payload_fields {
          add_dotted_live_old_path(
            ob.source_record,
            pf,
            idx,
            known_fields_cache,
            live_map,
          )
        }
      } else {
        mark_full_old_snapshot(ob.source_record, known_fields_cache, full_map)
      }
    }
  }

  // 4. RecordMutationSideEffect Update/Delete subscriptions
  for se in schema.side_effects {
    let watches_upd_or_del = mutation_list_matches(
        se.mutation_types,
        MutationEventKind::Update,
      ) ||
      mutation_list_matches(se.mutation_types, MutationEventKind::Delete)
    if watches_upd_or_del {
      mark_full_old_snapshot(se.record_name, known_fields_cache, full_map)
    }
  }

  // 5. ExternalProcessSpec & ScheduledTriggerSpec host transition detection
  for ep in schema.external_processes {
    match (ep.state_property, ep.trigger_state) {
      (Some(sp), Some(_)) =>
        add_live_old_col(ep.host_entity, sp, known_fields_cache, live_map)
      _ => ()
    }
    add_match_exp_live_old(
      ep.host_entity,
      ep.trigger_match,
      idx,
      known_fields_cache,
      live_map,
    )
    add_match_exp_live_old(
      ep.host_entity,
      ep.settle_host_match,
      idx,
      known_fields_cache,
      live_map,
    )
  }
  for st in schema.scheduled_triggers {
    add_live_old_col(
      st.host_entity,
      st.due_at_property,
      known_fields_cache,
      live_map,
    )
    match st.fence_property {
      Some(fp) =>
        add_live_old_col(st.host_entity, fp, known_fields_cache, live_map)
      None => ()
    }
    add_match_exp_live_old(
      st.host_entity,
      st.match_exp,
      idx,
      known_fields_cache,
      live_map,
    )
  }

  // 6. Propagate view liveness down to physical base records (cycle-proof BFS)
  for e in schema.entities {
    if e.filtered is Some(_) || e.merged is Some(_) {
      propagate_view_liveness_to_bases(
        e.name,
        idx,
        known_fields_cache,
        live_map,
        full_map,
      )
    }
  }
  for r in schema.relations {
    if r.filtered is Some(_) || r.merged is Some(_) {
      propagate_view_liveness_to_bases(
        r.name,
        idx,
        known_fields_cache,
        live_map,
        full_map,
      )
    }
  }

  // Build deterministic RecordAnalysisPlan for every Entity and Relation
  let record_plans : Array[RecordAnalysisPlan] = []
  let tables_of = fn(roots : Map[String, String]) {
    let tables : Map[String, Array[String]] = Map([])
    for name, root in roots {
      tables.get_or_init(root, () => []).push(name)
    }
    tables
  }
  let entity_tables = tables_of(entity_roots)
  let relation_wholes = relation_wholes(idx.relation_map)
  let relation_roots = record_roots(idx.relation_map.keys(), relation_wholes)
  let relation_tables = tables_of(relation_roots)
  let build_record_plan = fn(
    record_name : String,
    is_relation : Bool,
  ) -> RecordAnalysisPlan {
    let (wholes, roots, tables) = if is_relation {
      (relation_wholes, relation_roots, relation_tables)
    } else {
      (entity_wholes, entity_roots, entity_tables)
    }
    let live_cols : Array[String] = []
    match live_map.get(record_name) {
      Some(m) => m.each(fn(k, _v) { live_cols.push(k) })
      None => ()
    }
    let (secrets, pii_bindings, external_blobs) = collect_pass4_annotations_for_record(
      record_name,
      is_relation,
      idx,
      tables[roots[record_name]],
      record_and_wholes(record_name, wholes),
    )
    {
      record_name,
      is_relation,
      live_old_columns: ReadOnlyArray::from_array(sort_dedup_strings(live_cols)),
      requires_full_old_record_snapshot: full_map.contains(record_name),
      redacted_secret_columns: ReadOnlyArray::from_array(secrets),
      pii_bindings: ReadOnlyArray::from_array(pii_bindings),
      external_blob_columns: ReadOnlyArray::from_array(external_blobs),
    }
  }

  for e in schema.entities {
    record_plans.push(build_record_plan(e.name, false))
  }
  for r in schema.relations {
    record_plans.push(build_record_plan(r.name, true))
  }
  record_plans
}

///|
priv struct IndexKeyEntry {
  owner_record : String
  columns : ReadOnlyArray[String]
  where_clause : BoolExp?
  index_method : IndexMethod
}

///|
priv struct IndexCandidate {
  owner_record : String
  is_relation : Bool
  columns : Array[String]
  where_clause : BoolExp?
  reason : String
}

///|
fn index_key_subsumes(
  covering : IndexKeyEntry,
  cand_owner : String,
  cand_columns : ArrayView[String],
  cand_where : BoolExp?,
) -> Bool {
  if covering.owner_record != cand_owner {
    return false
  }
  if covering.index_method != IndexMethod::BTree {
    return false
  }
  if covering.where_clause != cand_where {
    return false
  }
  if covering.columns.length() < cand_columns.length() {
    return false
  }
  for i = 0; i < cand_columns.length(); i = i + 1 {
    if covering.columns[i] != cand_columns[i] {
      return false
    }
  }
  true
}

///|
fn resolve_physical_base_record(
  record_name : String,
  idx : SchemaIndex,
) -> (String, Bool)? {
  let visited : Map[String, Bool] = Map([])
  let mut cur = record_name
  while !visited.contains(cur) {
    visited[cur] = true
    match idx.entity_map.get(cur) {
      Some(e) =>
        match e.filtered {
          Some(f) => cur = f.base_entity
          None =>
            if e.merged is Some(_) {
              return None
            } else {
              return Some((e.name, false))
            }
        }
      None =>
        match idx.relation_map.get(cur) {
          Some(r) =>
            match r.filtered {
              Some(f) => cur = f.base_relation
              None =>
                if r.merged is Some(_) {
                  return None
                } else {
                  return Some((r.name, true))
                }
            }
          None => return None
        }
    }
  }
  None
}

///|
/// The end of `r` whose rows hold its foreign key, and the property of it.
/// `None`: its links have a table of their own.
fn foreign_key_end(r : Relation) -> (String, String)? {
  guard r.properties.is_empty() else { return None }
  match r.cardinality {
    ManyToOne | OneToOne => Some((r.source, r.source_property))
    OneToMany => Some((r.target, r.target_property))
    ManyToMany => None
  }
}

///|
/// By each relation that has a foreign key, the entity whose rows hold it, and
/// the column. The entity is no view, and may be merged.
fn foreign_key_hosts(
  schema : Schema,
  idx : SchemaIndex,
) -> Map[String, (String, String)] {
  let hosts : Map[String, (String, String)] = Map([])
  for r in schema.relations {
    guard r.filtered is None &&
      r.merged is None &&
      foreign_key_end(r) is Some((end, property)) else {
      continue
    }
    let seen : Map[String, Bool] = Map([])
    let mut host = end
    while idx.entity_map.get(host) is Some({ filtered: Some(view), .. }) &&
          !seen.contains(host) {
      seen[host] = true
      host = view.base_entity
    }
    hosts[r.name] = (host, property)
  }
  hosts
}

///|
fn collect_physical_indexable_columns(
  schema : Schema,
  idx : SchemaIndex,
) -> (Map[String, Map[String, Bool]], Map[String, (String, String)]) {
  // 1. Determine physical columns for every non-filtered, non-merged Entity & Relation
  // 2. Also record inline FK map: relation_name -> (host_entity, fk_property)
  let cols_map : Map[String, Map[String, Bool]] = Map([])
  let inline_fk_map : Map[String, (String, String)] = Map([])

  for e in schema.entities {
    if e.filtered is None && e.merged is None {
      let m : Map[String, Bool] = Map([])
      m["id"] = true
      for p in e.declared_properties() {
        m[p.name] = true
      }
      cols_map[e.name] = m
    }
  }
  for r in schema.relations {
    if r.filtered is None && r.merged is None {
      match foreign_key_end(r) {
        None => {
          let m : Map[String, Bool] = Map([])
          m["id"] = true
          m["source"] = true
          m["target"] = true
          for p in r.declared_properties() {
            m[p.name] = true
          }
          cols_map[r.name] = m
        }
        Some((raw_host, fk_prop)) =>
          match resolve_physical_base_record(raw_host, idx) {
            Some((phys_host, false)) => {
              inline_fk_map[r.name] = (phys_host, fk_prop)
              match cols_map.get(phys_host) {
                Some(m) => m[fk_prop] = true
                None => ()
              }
            }
            _ => ()
          }
      }
    }
  }
  (cols_map, inline_fk_map)
}

///|
fn push_index_candidate(
  raw_record : String,
  raw_columns : ArrayView[String],
  where_clause : BoolExp?,
  reason : String,
  idx : SchemaIndex,
  phys_cols_map : Map[String, Map[String, Bool]],
  candidates : Array[IndexCandidate],
) -> Unit {
  match resolve_physical_base_record(raw_record, idx) {
    None => ()
    Some((phys_rec, is_rel)) =>
      match phys_cols_map.get(phys_rec) {
        None => ()
        Some(valid_cols) => {
          let deduped : Array[String] = []
          let seen : Map[String, Bool] = Map([])
          for raw in raw_columns {
            let col = strip_event_record_prefix(raw)
            // Only index direct local physical columns (skip dotted relation traversals)
            if !col.contains(".") &&
              valid_cols.contains(col) &&
              !seen.contains(col) {
              seen[col] = true
              deduped.push(col)
            }
          }
          if deduped.length() > 0 {
            candidates.push({
              owner_record: phys_rec,
              is_relation: is_rel,
              columns: deduped,
              where_clause,
              reason,
            })
          }
        }
      }
  }
}

///|
fn extract_exists_index_candidates(
  target_entity : String,
  join_pairs : ArrayView[KeyEquiJoinPair],
  filter : BoolExp,
  reason_prefix : String,
  idx : SchemaIndex,
  phys_cols_map : Map[String, Map[String, Bool]],
  candidates : Array[IndexCandidate],
) -> Unit {
  let join_cols : Array[String] = []
  let seen_join : Map[String, Bool] = Map([])
  for pair in join_pairs {
    let col = strip_event_record_prefix(pair.source_property)
    if !col.contains(".") && !seen_join.contains(col) {
      seen_join[col] = true
      join_cols.push(col)
    }
  }
  let filter_eq : Array[String] = []
  let filter_range : Array[String] = []
  let seen_feq : Map[String, Bool] = Map([])
  let seen_frange : Map[String, Bool] = Map([])

  fn collect_filter_top_conjunction(node : BoolExp) -> Unit {
    match node {
      True
      | False
      | FieldRef(..)
      | HierarchyMatch(..)
      | Exists(..)
      | NotExists(..)
      | Or(_, _)
      | Not(_) => ()
      And(l, r) => {
        collect_filter_top_conjunction(l)
        collect_filter_top_conjunction(r)
      }
      Atom(a) => {
        let col = strip_event_record_prefix(a.key)
        if !col.contains(".") {
          match a.op {
            Eq(_) | In(_) =>
              if !seen_feq.contains(col) {
                seen_feq[col] = true
                filter_eq.push(col)
              }
            Gt(_) | Gte(_) | Lt(_) | Lte(_) | StartsWith(_) =>
              if !seen_frange.contains(col) {
                seen_frange[col] = true
                filter_range.push(col)
              }
            Ne(_) | NotIn(_) | IsNull | IsNotNull | Contains(_) | EndsWith(_) =>
              ()
          }
        }
      }
    }
  }

  fn scan_filter_nested(node : BoolExp) -> Unit {
    match node {
      True | False | Atom(_) | FieldRef(..) => ()
      And(l, r) | Or(l, r) => {
        scan_filter_nested(l)
        scan_filter_nested(r)
      }
      Not(inner) => scan_filter_nested(inner)
      HierarchyMatch(parent_key~, ..) =>
        push_index_candidate(
          target_entity,
          [parent_key],
          None,
          "inferred from nested Exists/NotExists HierarchyMatch parent_key (\{reason_prefix})",
          idx,
          phys_cols_map,
          candidates,
        )
      Exists(
        target_entity=nested_target,
        join_pairs=nested_pairs,
        filter=nested_filter,
      )
      | NotExists(
        target_entity=nested_target,
        join_pairs=nested_pairs,
        filter=nested_filter,
      ) =>
        extract_exists_index_candidates(
          nested_target, nested_pairs, nested_filter, reason_prefix, idx, phys_cols_map,
          candidates,
        )
    }
  }

  collect_filter_top_conjunction(filter)
  if join_cols.length() > 0 {
    push_index_candidate(
      target_entity,
      join_cols,
      None,
      "inferred from Exists/NotExists join_pairs (\{reason_prefix})",
      idx,
      phys_cols_map,
      candidates,
    )
    let combined : Array[String] = []
    let seen_comb : Map[String, Bool] = Map([])
    for c in join_cols {
      if !seen_comb.contains(c) {
        seen_comb[c] = true
        combined.push(c)
      }
    }
    for c in filter_eq {
      if !seen_comb.contains(c) {
        seen_comb[c] = true
        combined.push(c)
      }
    }
    for c in filter_range {
      if !seen_comb.contains(c) {
        seen_comb[c] = true
        combined.push(c)
      }
    }
    if combined.length() > join_cols.length() {
      push_index_candidate(
        target_entity,
        combined,
        None,
        "inferred from Exists/NotExists join_pairs and filter (\{reason_prefix})",
        idx,
        phys_cols_map,
        candidates,
      )
    }
  }
  scan_filter_nested(filter)
}

///|
fn extract_conjunction_columns_and_hierarchy(
  raw_record : String,
  expr : BoolExp,
  reason_prefix : String,
  idx : SchemaIndex,
  phys_cols_map : Map[String, Map[String, Bool]],
  candidates : Array[IndexCandidate],
) -> Unit {
  // Flatten top-level And conjunctions into equality & range columns; recurse into Or/Not
  let eq_cols : Array[String] = []
  let range_cols : Array[String] = []
  let seen_eq : Map[String, Bool] = Map([])
  let seen_range : Map[String, Bool] = Map([])
  let or_branches : Array[BoolExp] = []

  fn scan_hierarchy_only(node : BoolExp) -> Unit {
    match node {
      True | False | Atom(_) | FieldRef(..) => ()
      And(l, r) | Or(l, r) => {
        scan_hierarchy_only(l)
        scan_hierarchy_only(r)
      }
      Not(inner) => scan_hierarchy_only(inner)
      HierarchyMatch(parent_key~, ..) =>
        push_index_candidate(
          raw_record,
          [parent_key],
          None,
          "inferred from HierarchyMatch parent_key (\{reason_prefix})",
          idx,
          phys_cols_map,
          candidates,
        )
      Exists(target_entity~, join_pairs~, filter~)
      | NotExists(target_entity~, join_pairs~, filter~) =>
        extract_exists_index_candidates(
          target_entity, join_pairs, filter, reason_prefix, idx, phys_cols_map, candidates,
        )
    }
  }

  fn collect_and(node : BoolExp) -> Unit {
    match node {
      True | False | FieldRef(..) => ()
      And(l, r) => {
        collect_and(l)
        collect_and(r)
      }
      Atom(a) => {
        let col = strip_event_record_prefix(a.key)
        if !col.contains(".") {
          match a.op {
            Eq(_) | In(_) =>
              if !seen_eq.contains(col) {
                seen_eq[col] = true
                eq_cols.push(col)
              }
            Gt(_) | Gte(_) | Lt(_) | Lte(_) | StartsWith(_) =>
              if !seen_range.contains(col) {
                seen_range[col] = true
                range_cols.push(col)
              }
            Ne(_) | NotIn(_) | IsNull | IsNotNull | Contains(_) | EndsWith(_) =>
              ()
          }
        }
      }
      HierarchyMatch(parent_key~, ..) =>
        push_index_candidate(
          raw_record,
          [parent_key],
          None,
          "inferred from HierarchyMatch parent_key (\{reason_prefix})",
          idx,
          phys_cols_map,
          candidates,
        )
      Exists(target_entity~, join_pairs~, filter~)
      | NotExists(target_entity~, join_pairs~, filter~) =>
        extract_exists_index_candidates(
          target_entity, join_pairs, filter, reason_prefix, idx, phys_cols_map, candidates,
        )
      Or(l, r) => {
        or_branches.push(l)
        or_branches.push(r)
      }
      Not(inner) =>
        // Still extract HierarchyMatch and Exists/NotExists inside negated predicates
        scan_hierarchy_only(inner)
    }
  }

  collect_and(expr)

  // Equality columns lead, followed by range columns (standard B-Tree prefix rule)
  let composite : Array[String] = []
  for c in eq_cols {
    composite.push(c)
  }
  for c in range_cols {
    if !seen_eq.contains(c) {
      composite.push(c)
    }
  }
  if composite.length() > 0 {
    push_index_candidate(
      raw_record,
      composite,
      None,
      "inferred from \{reason_prefix}",
      idx,
      phys_cols_map,
      candidates,
    )
  }
  for branch in or_branches {
    extract_conjunction_columns_and_hierarchy(
      raw_record, branch, reason_prefix, idx, phys_cols_map, candidates,
    )
  }
}

///|
fn extract_indexes_from_admission_snapshot(
  snap : AdmissionSnapshot?,
  owner_label : String,
  idx : SchemaIndex,
  phys_cols_map : Map[String, Map[String, Bool]],
  candidates : Array[IndexCandidate],
) -> Unit {
  match snap {
    None => ()
    Some(s) =>
      for lock in s.locks {
        match lock {
          RecordLock(..) => ()
          MatchLock(record_name~, match_exp~, ..) =>
            extract_conjunction_columns_and_hierarchy(
              record_name,
              match_exp,
              "AdmissionSnapshot MatchLock on \{owner_label}",
              idx,
              phys_cols_map,
              candidates,
            )
          AdmissionLockMode::HierarchyLock(record_name~, parent_key~, ..) =>
            push_index_candidate(
              record_name,
              [parent_key],
              None,
              "inferred from AdmissionSnapshot HierarchyLock parent_key on \{owner_label}",
              idx,
              phys_cols_map,
              candidates,
            )
          AdmissionLockMode::RelatedRecordLock(
            child_record_name~,
            foreign_key_field~,
            ..
          ) =>
            push_index_candidate(
              child_record_name,
              [foreign_key_field],
              None,
              "inferred from AdmissionSnapshot RelatedRecordLock foreign_key_field on \{owner_label}",
              idx,
              phys_cols_map,
              candidates,
            )
        }
      }
  }
}

///|
fn extract_indexes_from_conditions(
  conds : Conditions,
  interaction_name : String,
  idx : SchemaIndex,
  phys_cols_map : Map[String, Map[String, Bool]],
  candidates : Array[IndexCandidate],
) -> Unit {
  match conds {
    Single(c) =>
      extract_indexes_from_admission_snapshot(
        c.admission_snapshot,
        "\{interaction_name}.\{c.name}",
        idx,
        phys_cols_map,
        candidates,
      )
    And(l, r) | Or(l, r) => {
      extract_indexes_from_conditions(
        l, interaction_name, idx, phys_cols_map, candidates,
      )
      extract_indexes_from_conditions(
        r, interaction_name, idx, phys_cols_map, candidates,
      )
    }
    Not(inner) =>
      extract_indexes_from_conditions(
        inner, interaction_name, idx, phys_cols_map, candidates,
      )
  }
}

///|
fn resolve_source_group_key_columns(
  host_record : String?,
  source_record : String,
  property_name : String?,
  join_key : JoinKeySpec?,
  idx : SchemaIndex,
  inline_fk_map : Map[String, (String, String)],
) -> Array[String] {
  match join_key {
    Some(KeyEquiJoin(pairs~)) => [ for p in pairs => p.source_property ]
    Some(RelationPath(relation_name~, ..)) =>
      match inline_fk_map.get(relation_name) {
        Some((fk_host, fk_prop)) =>
          match resolve_physical_base_record(source_record, idx) {
            Some((phys_src, false)) if phys_src == fk_host => [fk_prop]
            _ => []
          }
        None => []
      }
    None =>
      match (host_record, property_name) {
        (Some(hr), Some(rp)) =>
          match idx.entity_rel_props.get(hr) {
            Some(rmap) =>
              match rmap.get(rp) {
                Some(rel_name) =>
                  match inline_fk_map.get(rel_name) {
                    Some((fk_host, fk_prop)) =>
                      match resolve_physical_base_record(source_record, idx) {
                        Some((phys_src, false)) if phys_src == fk_host =>
                          [fk_prop]
                        _ => []
                      }
                    None => []
                  }
                None => []
              }
            None => []
          }
        _ => []
      }
  }
}

///|
fn compare_string_arrays(a : ArrayView[String], b : ArrayView[String]) -> Int32 {
  let min_len = if a.length() < b.length() { a.length() } else { b.length() }
  for i = 0; i < min_len; i = i + 1 {
    let cmp = a[i].lexical_compare(b[i])
    if cmp != 0 {
      return cmp
    }
  }
  a.length().compare(b.length())
}

///|
/// Pass 5: Automatically synthesizes secondary indexes from policies, filtered views,
/// inline FKs, `Lookup`, `Keyed GroupBy`, `Min`/`Max`/`LatestBy`, state machines,
/// `HierarchyMatch`, `EntityRetention`, `KeyedProjection`, `ScopedSequence`, and ports,
/// then deduplicates deterministically via left-prefix subsumption against explicit
/// `UniqueConstraint`, `Entity.identity`, explicit `IndexSpec`, implicit PK `["id"]`,
/// and longer synthesized B-Tree indexes.
fn run_pass_5_inferred_indexes(
  schema : Schema,
  idx : SchemaIndex,
  phys_cols_map : Map[String, Map[String, Bool]],
  inline_fk_map : Map[String, (String, String)],
) -> Array[InferredIndexSpec] {

  // 1. Seed explicit covering indexes (implicit PK ["id"], UniqueConstraint, EntityIdentity, explicit IndexSpec)
  let explicit_keys : Array[IndexKeyEntry] = []
  for e in schema.entities {
    if e.filtered is None && e.merged is None {
      explicit_keys.push({
        owner_record: e.name,
        columns: ["id"],
        where_clause: None,
        index_method: IndexMethod::BTree,
      })
      for c in e.constraints {
        explicit_keys.push({
          owner_record: e.name,
          columns: c.properties,
          where_clause: c.where_clause,
          index_method: IndexMethod::BTree,
        })
      }
      match e.identity {
        Some(id_spec) =>
          explicit_keys.push({
            owner_record: e.name,
            columns: id_spec.properties,
            where_clause: None,
            index_method: IndexMethod::BTree,
          })
        None => ()
      }
      for ix in e.indexes {
        explicit_keys.push({
          owner_record: e.name,
          columns: ix.columns,
          where_clause: ix.where_clause,
          index_method: ix.index_method,
        })
      }
    }
  }
  for r in schema.relations {
    if r.filtered is None && r.merged is None {
      let use_join_table = r.cardinality == Cardinality::ManyToMany ||
        r.properties.length() > 0
      if use_join_table {
        explicit_keys.push({
          owner_record: r.name,
          columns: ["id"],
          where_clause: None,
          index_method: IndexMethod::BTree,
        })
        for c in r.constraints {
          explicit_keys.push({
            owner_record: r.name,
            columns: c.properties,
            where_clause: c.where_clause,
            index_method: IndexMethod::BTree,
          })
        }
        for ix in r.indexes {
          explicit_keys.push({
            owner_record: r.name,
            columns: ix.columns,
            where_clause: ix.where_clause,
            index_method: ix.index_method,
          })
        }
      }
    }
  }

  let candidates : Array[IndexCandidate] = []

  // 2. PolicyBinding / inline Conditions (AdmissionSnapshot locks) / DataPolicy
  for it in schema.interactions {
    extract_indexes_from_admission_snapshot(
      it.admission_snapshot,
      it.name,
      idx,
      phys_cols_map,
      candidates,
    )
    match schema.effective_conditions(it.name) {
      Some(conds) =>
        extract_indexes_from_conditions(
          conds,
          it.name,
          idx,
          phys_cols_map,
          candidates,
        )
      None => ()
    }
    match it.data {
      Some(ds) =>
        match ds.policy {
          Some(pol) =>
            match pol.match_exp {
              Some(expr) =>
                extract_conjunction_columns_and_hierarchy(
                  ds.record_name,
                  expr,
                  "DataPolicy on \{it.name}",
                  idx,
                  phys_cols_map,
                  candidates,
                )
              None => ()
            }
          None => ()
        }
      None => ()
    }
  }

  // 3. FilteredEntity & FilteredRelation predicates
  for e in schema.entities {
    match e.filtered {
      Some(f) =>
        extract_conjunction_columns_and_hierarchy(
          f.base_entity,
          f.match_exp,
          "FilteredEntity \{e.name}",
          idx,
          phys_cols_map,
          candidates,
        )
      None => ()
    }
  }
  for r in schema.relations {
    match r.filtered {
      Some(f) =>
        extract_conjunction_columns_and_hierarchy(
          f.base_relation,
          f.match_exp,
          "FilteredRelation \{r.name}",
          idx,
          phys_cols_map,
          candidates,
        )
      None => ()
    }
  }

  // 4. Inline Foreign Keys from physical Relations
  for r in schema.relations {
    match inline_fk_map.get(r.name) {
      Some((fk_host, fk_prop)) =>
        push_index_candidate(
          fk_host,
          [fk_prop],
          None,
          "inferred from inline FK relation \{r.name}",
          idx,
          phys_cols_map,
          candidates,
        )
      None => ()
    }
  }

  // 5. All normalized ComputationBindings (exhaustive over all 18 ComputationSpec variants)
  for b in schema.computation_bindings {
    let owner_rec = binding_owner_record(b.target)
    match b.spec {
      Count(c) => {
        match b.join_key {
          Some(KeyEquiJoin(pairs~)) =>
            push_index_candidate(
              c.record_name,
              pairs.map(fn(p) { p.source_property }),
              None,
              "inferred from Keyed GroupBy Count \{b.id}",
              idx,
              phys_cols_map,
              candidates,
            )
          _ => ()
        }
        match c.match_exp {
          Some(expr) =>
            extract_conjunction_columns_and_hierarchy(
              c.record_name,
              expr,
              "Count \{b.id}",
              idx,
              phys_cols_map,
              candidates,
            )
          None => ()
        }
      }
      Summation(s) => {
        match b.join_key {
          Some(KeyEquiJoin(pairs~)) =>
            push_index_candidate(
              s.record_name,
              pairs.map(fn(p) { p.source_property }),
              None,
              "inferred from Keyed GroupBy Summation \{b.id}",
              idx,
              phys_cols_map,
              candidates,
            )
          _ => ()
        }
        match s.match_exp {
          Some(expr) =>
            extract_conjunction_columns_and_hierarchy(
              s.record_name,
              expr,
              "Summation \{b.id}",
              idx,
              phys_cols_map,
              candidates,
            )
          None => ()
        }
      }
      WeightedSummation(ws) => {
        match b.join_key {
          Some(KeyEquiJoin(pairs~)) =>
            push_index_candidate(
              ws.record_name,
              pairs.map(fn(p) { p.source_property }),
              None,
              "inferred from Keyed GroupBy WeightedSummation \{b.id}",
              idx,
              phys_cols_map,
              candidates,
            )
          _ => ()
        }
        match ws.match_exp {
          Some(expr) =>
            extract_conjunction_columns_and_hierarchy(
              ws.record_name,
              expr,
              "WeightedSummation \{b.id}",
              idx,
              phys_cols_map,
              candidates,
            )
          None => ()
        }
      }
      Average(avg) => {
        match b.join_key {
          Some(KeyEquiJoin(pairs~)) =>
            push_index_candidate(
              avg.record_name,
              pairs.map(fn(p) { p.source_property }),
              None,
              "inferred from Keyed GroupBy Average \{b.id}",
              idx,
              phys_cols_map,
              candidates,
            )
          _ => ()
        }
        match avg.match_exp {
          Some(expr) =>
            extract_conjunction_columns_and_hierarchy(
              avg.record_name,
              expr,
              "Average \{b.id}",
              idx,
              phys_cols_map,
              candidates,
            )
          None => ()
        }
      }
      Every(ev) => {
        match b.join_key {
          Some(KeyEquiJoin(pairs~)) =>
            push_index_candidate(
              ev.record_name,
              pairs.map(fn(p) { p.source_property }),
              None,
              "inferred from Keyed GroupBy Every \{b.id}",
              idx,
              phys_cols_map,
              candidates,
            )
          _ => ()
        }
        match ev.match_exp {
          Some(expr) =>
            extract_conjunction_columns_and_hierarchy(
              ev.record_name,
              expr,
              "Every \{b.id}",
              idx,
              phys_cols_map,
              candidates,
            )
          None => ()
        }
      }
      Any(an) => {
        match b.join_key {
          Some(KeyEquiJoin(pairs~)) =>
            push_index_candidate(
              an.record_name,
              pairs.map(fn(p) { p.source_property }),
              None,
              "inferred from Keyed GroupBy Any \{b.id}",
              idx,
              phys_cols_map,
              candidates,
            )
          _ => ()
        }
        match an.match_exp {
          Some(expr) =>
            extract_conjunction_columns_and_hierarchy(
              an.record_name,
              expr,
              "Any \{b.id}",
              idx,
              phys_cols_map,
              candidates,
            )
          None => ()
        }
      }
      Min(m) => {
        let jk = match m.join_key {
          Some(j) => Some(j)
          None => b.join_key
        }
        let cols = resolve_source_group_key_columns(
          owner_rec,
          m.record_name,
          m.property_name,
          jk,
          idx,
          inline_fk_map,
        )
        cols.push(normalized_field_root(m.value_field))
        push_index_candidate(
          m.record_name,
          cols,
          None,
          "inferred from Min \{b.id} (group_key, value_field)",
          idx,
          phys_cols_map,
          candidates,
        )
        match m.match_exp {
          Some(expr) =>
            extract_conjunction_columns_and_hierarchy(
              m.record_name,
              expr,
              "Min \{b.id}",
              idx,
              phys_cols_map,
              candidates,
            )
          None => ()
        }
      }
      Max(m) => {
        let jk = match m.join_key {
          Some(j) => Some(j)
          None => b.join_key
        }
        let cols = resolve_source_group_key_columns(
          owner_rec,
          m.record_name,
          m.property_name,
          jk,
          idx,
          inline_fk_map,
        )
        cols.push(normalized_field_root(m.value_field))
        push_index_candidate(
          m.record_name,
          cols,
          None,
          "inferred from Max \{b.id} (group_key, value_field)",
          idx,
          phys_cols_map,
          candidates,
        )
        match m.match_exp {
          Some(expr) =>
            extract_conjunction_columns_and_hierarchy(
              m.record_name,
              expr,
              "Max \{b.id}",
              idx,
              phys_cols_map,
              candidates,
            )
          None => ()
        }
      }
      LatestBy(lb) => {
        let jk = match lb.join_key {
          Some(j) => Some(j)
          None => b.join_key
        }
        let cols = resolve_source_group_key_columns(
          owner_rec,
          lb.record_name,
          lb.property_name,
          jk,
          idx,
          inline_fk_map,
        )
        cols.push(normalized_field_root(lb.order_field))
        match lb.tie_breaker_field {
          Some(tb) => cols.push(normalized_field_root(tb))
          None => ()
        }
        push_index_candidate(
          lb.record_name,
          cols,
          None,
          "inferred from LatestBy \{b.id} (group_key, order_field)",
          idx,
          phys_cols_map,
          candidates,
        )
        match lb.match_exp {
          Some(expr) =>
            extract_conjunction_columns_and_hierarchy(
              lb.record_name,
              expr,
              "LatestBy \{b.id}",
              idx,
              phys_cols_map,
              candidates,
            )
          None => ()
        }
      }
      Lookup(lk) => {
        let jk = match lk.join_key {
          Some(j) => Some(j)
          None => b.join_key
        }
        match owner_rec {
          Some(hr) =>
            push_index_candidate(
              hr,
              [lk.pointer_property],
              None,
              "inferred from Lookup \{hr}.\{lk.pointer_property} -> \{lk.target_entity}.\{lk.target_key}",
              idx,
              phys_cols_map,
              candidates,
            )
          None => ()
        }
        push_index_candidate(
          lk.target_entity,
          [lk.target_key],
          None,
          "inferred from Lookup target_key \{lk.target_entity}.\{lk.target_key}",
          idx,
          phys_cols_map,
          candidates,
        )
        match jk {
          Some(KeyEquiJoin(pairs~)) =>
            push_index_candidate(
              lk.target_entity,
              pairs.map(fn(p) { p.source_property }),
              None,
              "inferred from Lookup KeyEquiJoin \{b.id}",
              idx,
              phys_cols_map,
              candidates,
            )
          _ => ()
        }
      }
      KeyedProjection(kp) => {
        match owner_rec {
          Some(target_rec) =>
            push_index_candidate(
              target_rec,
              kp.key_properties,
              None,
              "inferred from KeyedProjection \{b.id} key_properties",
              idx,
              phys_cols_map,
              candidates,
            )
          None => ()
        }
        for src in kp.sources {
          match src.match_exp {
            Some(expr) =>
              extract_conjunction_columns_and_hierarchy(
                src.record_name,
                expr,
                "KeyedProjection \{b.id} source \{src.alias_name}",
                idx,
                phys_cols_map,
                candidates,
              )
            None => ()
          }
        }
      }
      Transform(_) => ()
      StateMachine(sm) =>
        for tr in sm.transfers {
          match tr.trigger_match {
            Some(expr) =>
              extract_conjunction_columns_and_hierarchy(
                tr.trigger_record,
                expr,
                "StateMachine \{b.id} trigger",
                idx,
                phys_cols_map,
                candidates,
              )
            None => ()
          }
        }
      RecordStateMachine(rsm) => {
        match (owner_rec, rsm.target_lookup_key) {
          (Some(hr), Some(lk)) if lk != "id" =>
            push_index_candidate(
              hr,
              [lk],
              None,
              "inferred from RecordStateMachine \{b.id} target_lookup_key",
              idx,
              phys_cols_map,
              candidates,
            )
          _ => ()
        }
        for tr in rsm.transfers {
          match tr.trigger_match {
            Some(expr) =>
              extract_conjunction_columns_and_hierarchy(
                tr.trigger_record,
                expr,
                "RecordStateMachine \{b.id} trigger",
                idx,
                phys_cols_map,
                candidates,
              )
            None => ()
          }
          match (owner_rec, tr.host_match) {
            (Some(hr), Some(hm)) =>
              extract_conjunction_columns_and_hierarchy(
                hr,
                hm,
                "RecordStateMachine \{b.id} host_match",
                idx,
                phys_cols_map,
                candidates,
              )
            _ => ()
          }
        }
      }
      ScopedSequence(seq) =>
        match owner_rec {
          Some(hr) => {
            let scope_cols : Array[String] = []
            for item in seq.scope {
              match item {
                ScalarScope(path~, ..) | RefScope(path~, ..) =>
                  scope_cols.push(normalized_field_root(path))
              }
            }
            if scope_cols.length() > 0 {
              push_index_candidate(
                hr,
                scope_cols,
                None,
                "inferred from ScopedSequence \{seq.name} scope",
                idx,
                phys_cols_map,
                candidates,
              )
            }
            match seq.match_exp {
              Some(expr) =>
                extract_conjunction_columns_and_hierarchy(
                  hr,
                  expr,
                  "ScopedSequence \{seq.name}",
                  idx,
                  phys_cols_map,
                  candidates,
                )
              None => ()
            }
          }
          None => ()
        }
      RealTime(rt) =>
        for d in rt.data_deps {
          match d.dep {
            RecordDep(record_name~, match_exp=Some(expr), ..) =>
              extract_conjunction_columns_and_hierarchy(
                record_name,
                expr,
                "RealTime \{b.id}",
                idx,
                phys_cols_map,
                candidates,
              )
            _ => ()
          }
        }
      RealDictionary(dc) =>
        for d in dc.data_deps {
          match d.dep {
            RecordDep(record_name~, match_exp=Some(expr), ..) =>
              extract_conjunction_columns_and_hierarchy(
                record_name,
                expr,
                "RealDictionary \{b.id}",
                idx,
                phys_cols_map,
                candidates,
              )
            _ => ()
          }
        }
      Custom(cc) =>
        for d in cc.data_deps {
          match d.dep {
            RecordDep(record_name~, match_exp=Some(expr), ..) =>
              extract_conjunction_columns_and_hierarchy(
                record_name,
                expr,
                "Custom \{b.id}",
                idx,
                phys_cols_map,
                candidates,
              )
            _ => ()
          }
        }
    }
  }

  // 6. EntityRetention (Cap / Ttl)
  for e in schema.entities {
    match e.retention {
      None | Some(EntityRetention::Forever) => ()
      Some(EntityRetention::Cap(partition_by~, order_by~, ttl~, ..)) => {
        let cap_cols : Array[String] = []
        for c in partition_by {
          cap_cols.push(c)
        }
        for c in order_by {
          cap_cols.push(c)
        }
        if cap_cols.length() > 0 {
          push_index_candidate(
            e.name,
            cap_cols,
            None,
            "inferred from EntityRetention::Cap on \{e.name}",
            idx,
            phys_cols_map,
            candidates,
          )
        }
        match ttl {
          Some(t) => {
            let ttl_cols : Array[String] = []
            for c in partition_by {
              ttl_cols.push(c)
            }
            ttl_cols.push(t.timestamp_property)
            push_index_candidate(
              e.name,
              ttl_cols,
              None,
              "inferred from EntityRetention::Cap TTL on \{e.name}",
              idx,
              phys_cols_map,
              candidates,
            )
          }
          None => ()
        }
      }
      Some(EntityRetention::Ttl(partition_by~, ttl~)) => {
        let ttl_cols : Array[String] = []
        for c in partition_by {
          ttl_cols.push(c)
        }
        ttl_cols.push(ttl.timestamp_property)
        push_index_candidate(
          e.name,
          ttl_cols,
          None,
          "inferred from EntityRetention::Ttl on \{e.name}",
          idx,
          phys_cols_map,
          candidates,
        )
      }
    }
  }

  // 7. Ports (OutboxSpec, ScheduledTriggerSpec, ExternalProcessSpec)
  for ob in schema.outboxes {
    match ob.match_exp {
      Some(expr) =>
        extract_conjunction_columns_and_hierarchy(
          ob.source_record,
          expr,
          "OutboxSpec \{ob.name}",
          idx,
          phys_cols_map,
          candidates,
        )
      None => ()
    }
  }
  for st in schema.scheduled_triggers {
    push_index_candidate(
      st.host_entity,
      [st.due_at_property],
      None,
      "inferred from ScheduledTrigger \{st.name} due_at_property",
      idx,
      phys_cols_map,
      candidates,
    )
    match st.match_exp {
      Some(expr) =>
        extract_conjunction_columns_and_hierarchy(
          st.host_entity,
          expr,
          "ScheduledTrigger \{st.name}",
          idx,
          phys_cols_map,
          candidates,
        )
      None => ()
    }
  }
  for ep in schema.external_processes {
    match (ep.state_property, ep.trigger_state) {
      (Some(sp), Some(_)) =>
        push_index_candidate(
          ep.host_entity,
          [sp],
          None,
          "inferred from ExternalProcess \{ep.name} trigger_state",
          idx,
          phys_cols_map,
          candidates,
        )
      _ => ()
    }
    match ep.trigger_match {
      Some(expr) =>
        extract_conjunction_columns_and_hierarchy(
          ep.host_entity,
          expr,
          "ExternalProcess \{ep.name}",
          idx,
          phys_cols_map,
          candidates,
        )
      None => ()
    }
  }

  // 8. Left-prefix subsumption deduplication:
  //    a) Drop candidates already covered by explicit indexes / UniqueConstraints / EntityIdentity / PK ["id"]
  let surviving : Array[IndexCandidate] = []
  for cand in candidates {
    let mut covered = false
    for ek in explicit_keys {
      if index_key_subsumes(
          ek,
          cand.owner_record,
          cand.columns,
          cand.where_clause,
        ) {
        covered = true
        break
      }
    }
    if !covered {
      surviving.push(cand)
    }
  }

  //    b) Sort surviving candidates by column length DESCENDING so composite indexes
  //       deterministically subsume shorter left-prefix candidates
  surviving.sort_by(fn(a, b) {
    let len_cmp = b.columns.length().compare(a.columns.length())
    if len_cmp != 0 {
      return len_cmp
    }
    let rec_cmp = a.owner_record.lexical_compare(b.owner_record)
    if rec_cmp != 0 {
      return rec_cmp
    }
    let cols_cmp = compare_string_arrays(a.columns, b.columns)
    if cols_cmp != 0 {
      return cols_cmp
    }
    a.reason.lexical_compare(b.reason)
  })

  //    c) Greedily accept non-subsumed candidates
  let accepted_keys : Array[IndexKeyEntry] = []
  let accepted : Array[IndexCandidate] = []
  for cand in surviving {
    let mut covered = false
    for ak in accepted_keys {
      if index_key_subsumes(
          ak,
          cand.owner_record,
          cand.columns,
          cand.where_clause,
        ) {
        covered = true
        break
      }
    }
    if !covered {
      accepted_keys.push({
        owner_record: cand.owner_record,
        columns: ReadOnlyArray::from_array(cand.columns),
        where_clause: cand.where_clause,
        index_method: IndexMethod::BTree,
      })
      accepted.push(cand)
    }
  }

  //    d) Final deterministic ordering and unique SQL-safe index name generation
  accepted.sort_by(fn(a, b) {
    let rec_cmp = a.owner_record.lexical_compare(b.owner_record)
    if rec_cmp != 0 {
      return rec_cmp
    }
    let cols_cmp = compare_string_arrays(a.columns, b.columns)
    if cols_cmp != 0 {
      return cols_cmp
    }
    a.reason.lexical_compare(b.reason)
  })

  let used_names : Map[String, Bool] = Map([])
  let out : Array[InferredIndexSpec] = []
  for cand in accepted {
    let base_name = "idx_inf_" +
      cand.owner_record +
      "_" +
      cand.columns.join("_")
    let mut name = base_name
    let mut suffix = 2
    while used_names.contains(name) {
      name = base_name + "_" + suffix.to_string()
      suffix = suffix + 1
    }
    used_names[name] = true
    out.push({
      owner_record: cand.owner_record,
      is_relation: cand.is_relation,
      index: IndexSpec::new(
        name,
        cand.columns,
        unique=false,
        where_clause=cand.where_clause,
        index_method=IndexMethod::BTree,
      ),
      reason: cand.reason,
    })
  }
  out
}

///|
/// Executes all 6 backward-inference static compiler passes (Pass 1 - Pass 6)
/// and returns the immutable, cycle-free `CompiledSchemaPlan` together with the
/// per-interaction non-wildcard subscriber ids recorded by Pass 1.
fn run_backward_inference_passes(
  schema : Schema,
  idx : SchemaIndex,
  dep_graph : DepGraphResult,
) -> (CompiledSchemaPlan, Map[String, Array[String]]) raise SchemaError {
  let (phys_cols_map, inline_fk_map) = collect_physical_indexable_columns(
    schema, idx,
  )
  let (
    interaction_plans,
    event_source_plans,
    computation_routes,
    non_wildcard_subscribers,
  ) = run_passes_1_2_4_6_interactions_and_events(
    schema, idx, dep_graph, inline_fk_map,
  )
  let record_plans = run_passes_3_4_records(schema, idx)
  let inferred_indexes = run_pass_5_inferred_indexes(
    schema, idx, phys_cols_map, inline_fk_map,
  )
  (
    {
      interaction_plans: ReadOnlyArray::from_array(interaction_plans),
      event_source_plans: ReadOnlyArray::from_array(event_source_plans),
      computation_routes: ReadOnlyArray::from_array(computation_routes),
      record_plans: ReadOnlyArray::from_array(record_plans),
      inferred_indexes: ReadOnlyArray::from_array(inferred_indexes),
      topological_order: ReadOnlyArray::from_array(
        dep_graph.topological_order.map(i => dep_graph.nodes[i].key.shown()),
      ),
      max_binding_isolation: max_binding_isolation(schema),
    },
    non_wildcard_subscribers,
  )
}
