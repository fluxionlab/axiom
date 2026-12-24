///|
/// Validated container of all declarative domain concepts.
/// Replaces legacy global static registries with explicit, isolated schema values.
/// Holds `plan : CompiledSchemaPlan` unidirectionally (Perceus cycle-free).
///
/// The kernel goes by the very value it is given, not a copy, so what was validated and compiled
/// has to stay what the kernel reads: every list in it and in the declarations it was compiled from
/// is a `ReadOnlyArray`, and JSON in them is a `JsonLiteral`. The constructors take ordinary arrays
/// and JSON and copy them. A public field of a declaration must not be of a type that can be
/// changed in place (`Array`, `Map`, `Json`).
#derive(Eq, Debug)
pub struct Schema {
  entities : ReadOnlyArray[Entity]
  relations : ReadOnlyArray[Relation]
  dictionaries : ReadOnlyArray[RealDictionary]
  event_sources : ReadOnlyArray[EventSource]
  interactions : ReadOnlyArray[Interaction]
  side_effects : ReadOnlyArray[RecordMutationSideEffect]
  custom_property_types : ReadOnlyArray[CustomPropertyTypeDesc]
  computation_bindings : ReadOnlyArray[ComputationBinding]
  policy_bindings : ReadOnlyArray[PolicyBinding]
  outboxes : ReadOnlyArray[OutboxSpec]
  scheduled_triggers : ReadOnlyArray[ScheduledTriggerSpec]
  external_processes : ReadOnlyArray[ExternalProcessSpec]
  plan : CompiledSchemaPlan
  priv entity_index_by_name : Map[String, Int32]
  priv relation_index_by_name : Map[String, Int32]
  priv derived_fields_cache : Array[(String, String)]
  priv derived_field_set : Map[String, Bool]
  priv manual_value_field_set : Map[String, Bool]
  priv data_based_derived_fields_cache : Array[(String, String)]
  priv data_based_derived_field_set : Map[String, Bool]
  priv derived_entities_cache : Array[String]
  priv derived_entity_set : Map[String, Bool]
  priv derived_relations_cache : Array[String]
  priv derived_relation_set : Map[String, Bool]
  priv event_folded_entity_set : Map[String, Bool]
  priv event_folded_relation_set : Map[String, Bool]
  priv non_wildcard_interaction_subscribers : Map[String, Array[String]]
}

///|
/// Validates and constructs a `Schema`, failing fast on duplicate names,
/// invalid identifiers, unknown references, invalid cardinalities, or conflicting declarations.
/// Delegates to `Schema::compile` with `CompileOptions::legacy_compat()` so both entrypoints
/// execute the single authoritative validation and compilation pipeline.
pub fn Schema::new(
  entities~ : ArrayView[Entity] = [],
  relations~ : ArrayView[Relation] = [],
  dictionaries~ : ArrayView[RealDictionary] = [],
  event_sources~ : ArrayView[EventSource] = [],
  interactions~ : ArrayView[Interaction] = [],
  side_effects~ : ArrayView[RecordMutationSideEffect] = [],
  custom_property_types~ : ArrayView[CustomPropertyTypeDesc] = [],
) -> Schema raise SchemaError {
  Schema::compile(
    [
      SchemaModule::new(
        "default",
        entities~,
        relations~,
        dictionaries~,
        event_sources~,
        interactions~,
        side_effects~,
        custom_property_types~,
      ),
    ],
    options=CompileOptions::legacy_compat(),
  )
}

///|
/// Returns the compiled plan owned unidirectionally by this schema: the very value the kernel
/// goes by, not a copy. Nothing in it can be changed.
pub fn Schema::plan(self : Schema) -> CompiledSchemaPlan {
  self.plan
}

///|
/// Returns the sorted subset of `plan.subscribers_for_interaction(interaction_name)`
/// that consume this interaction's own event row and subscribe to it specifically
/// rather than by wildcard, as recorded by compiler Pass 1 at the same decision
/// points that build `direct_subscriber_ids`.
///
/// A subscriber is specific when it names the interaction: a computation's event
/// trigger / `interaction_names`, or an `OutboxSpec` (sourced on the interaction
/// event entity, matching `Create`) / `ExternalProcessSpec` (hosted on the
/// interaction event entity) that lists the interaction or constrains its
/// `match_exp` on `interaction_name`. An unconstrained subscription over the shared
/// default event entity (`interaction_event_entity_name`) is a wildcard and is
/// excluded. Outboxes and external processes declared on other records are excluded
/// even when they list the interaction: they fire only when the interaction mutates
/// those records. When the interaction declares a dedicated `event_entity_name`,
/// every event-row subscriber of that entity counts as specific.
///
/// Approximations: `interaction_name == X OR <other>` and `NOT(...)` do not
/// constrain the name and count as wildcards; with several interactions sharing one
/// dedicated event entity, an unconstrained subscriber of it counts for all of them.
/// Returns `[]` for unknown interaction names.
pub fn Schema::non_wildcard_subscribers_for_interaction(
  self : Schema,
  interaction_name : String,
) -> Array[String] {
  match self.non_wildcard_interaction_subscribers.get(interaction_name) {
    Some(ids) => ids.copy()
    None => []
  }
}

///|
/// Returns all normalized computation bindings (inline-desugared + external).
pub fn Schema::resolved_bindings(
  self : Schema,
) -> ReadOnlyArray[ComputationBinding] {
  self.computation_bindings
}

///|
/// Looks up a normalized computation binding by its canonical `id`.
pub fn Schema::find_computation_binding(
  self : Schema,
  id : String,
) -> ComputationBinding? {
  for b in self.computation_bindings {
    if b.id == id {
      return Some(b)
    }
  }
  None
}

///|
/// Returns the monotonically conjoined (`AND`) effective admission conditions for an interaction
/// (combining inline `interaction.conditions` and all matching external `PolicyBinding`s).
pub fn Schema::effective_conditions(
  self : Schema,
  interaction_name : String,
) -> Conditions? {
  let mut acc : Conditions? = match self.find_interaction(interaction_name) {
    Some(it) => it.conditions
    None => None
  }
  for pb in self.policy_bindings {
    if pb.interaction_name == interaction_name {
      acc = match acc {
        None => Some(pb.conditions)
        Some(prev) => Some(Conditions::and_(prev, pb.conditions))
      }
    }
  }
  acc
}

///|
/// Returns all declared transactional `_Outbox_` subscriptions in this schema.
pub fn Schema::outboxes(self : Schema) -> ReadOnlyArray[OutboxSpec] {
  self.outboxes
}

///|
/// Returns all declared persistent `_ScheduledTrigger_` specs in this schema.
pub fn Schema::scheduled_triggers(
  self : Schema,
) -> ReadOnlyArray[ScheduledTriggerSpec] {
  self.scheduled_triggers
}

///|
/// Returns all declared `ExternalProcess` ports in this schema.
pub fn Schema::external_processes(
  self : Schema,
) -> ReadOnlyArray[ExternalProcessSpec] {
  self.external_processes
}

///|
/// Renders a deterministic diagnostic explanation of this schema's `CompiledSchemaPlan`.
pub fn Schema::explain_plan(self : Schema) -> String {
  self.plan.explain()
}

///|
/// Looks up an entity by name in O(1) via the compile-time entity index map.
pub fn Schema::find_entity(self : Schema, name : String) -> Entity? {
  match self.entity_index_by_name.get(name) {
    Some(idx) if idx >= 0 && idx < self.entities.length() =>
      Some(self.entities[idx])
    _ => None
  }
}

///|
/// Looks up a relation by name in O(1) via the compile-time relation index map.
pub fn Schema::find_relation(self : Schema, name : String) -> Relation? {
  match self.relation_index_by_name.get(name) {
    Some(idx) if idx >= 0 && idx < self.relations.length() =>
      Some(self.relations[idx])
    _ => None
  }
}

///|
/// Looks up a real dictionary by name.
pub fn Schema::find_dictionary(self : Schema, name : String) -> RealDictionary? {
  for d in self.dictionaries {
    if d.name == name {
      return Some(d)
    }
  }
  None
}

///|
/// Looks up an event source by name.
pub fn Schema::find_event_source(self : Schema, name : String) -> EventSource? {
  for es in self.event_sources {
    if es.name == name {
      return Some(es)
    }
  }
  None
}

///|
/// Looks up an interaction by name.
pub fn Schema::find_interaction(self : Schema, name : String) -> Interaction? {
  for it in self.interactions {
    if it.name == name {
      return Some(it)
    }
  }
  None
}

///|
/// Returns all declared entity names in declaration order.
pub fn Schema::entity_names(self : Schema) -> Array[String] {
  [
    for e in self.entities => e.name
  ]
}

///|
/// Returns all declared relation names in declaration order.
pub fn Schema::relation_names(self : Schema) -> Array[String] {
  [
    for r in self.relations => r.name
  ]
}

///|
fn expand_derived_field_owners(
  schema : Schema,
  record_name : String,
) -> Array[String] {
  let out : Array[String] = []
  let visited : Map[String, Bool] = Map([])
  let queue : Array[String] = [record_name]
  visited[record_name] = true
  let mut head = 0
  while head < queue.length() {
    let cur = queue[head]
    head = head + 1
    out.push(cur)
    match schema.find_entity(cur) {
      Some(ent) => {
        match ent.merged {
          Some(ms) =>
            for inp in ms.input_entities {
              if !visited.contains(inp) {
                visited[inp] = true
                queue.push(inp)
              }
            }
          None => ()
        }
        match ent.filtered {
          Some(fs) =>
            if !visited.contains(fs.base_entity) {
              visited[fs.base_entity] = true
              queue.push(fs.base_entity)
            }
          None => ()
        }
      }
      None => ()
    }
    match schema.find_relation(cur) {
      Some(rel) => {
        match rel.merged {
          Some(ms) =>
            for inp in ms.input_relations {
              if !visited.contains(inp) {
                visited[inp] = true
                queue.push(inp)
              }
            }
          None => ()
        }
        match rel.filtered {
          Some(fs) =>
            if !visited.contains(fs.base_relation) {
              visited[fs.base_relation] = true
              queue.push(fs.base_relation)
            }
          None => ()
        }
      }
      None => ()
    }
  }
  out
}

///|
/// The records the rows of `record_name` are of: itself, or those a view and a merged record come
/// down to, by any number of steps.
fn concrete_records(schema : Schema, record_name : String) -> Array[String] {
  expand_derived_field_owners(schema, record_name).filter(name => {
    !(schema.find_entity(name) is Some(e) &&
    (e.filtered is Some(_) || e.merged is Some(_))) &&
    !(schema.find_relation(name) is Some(r) &&
    (r.filtered is Some(_) || r.merged is Some(_)))
  })
}

///|
/// Adds to `owned`, which has the columns by the records the declarations name and by those these
/// are views of or merge, the same columns by every other name: a column of a view or of a merged
/// record is owned when it is on each of the records its rows are of, and in `manual` when it is
/// there on each.
fn add_owned_by_other_names(
  schema : Schema,
  owned : Map[String, Bool],
  manual : Map[String, Bool],
) -> Unit {
  let add = fn(name : String) {
    let records = concrete_records(schema, name)
    guard records is [first, ..] else { return }
    let columns : Array[String] = []
    let prefix = derived_field_cache_key(first, "")
    for key, _ in owned {
      if key.strip_prefix(prefix) is Some(column) {
        columns.push(column.to_owned())
      }
    }
    for column in columns {
      if records.all(record => {
          owned.contains(derived_field_cache_key(record, column))
        }) {
        let key = derived_field_cache_key(name, column)
        owned[key] = true
        if records.all(record => {
            manual.contains(derived_field_cache_key(record, column))
          }) {
          manual[key] = true
        }
      }
    }
  }
  for e in schema.entities {
    if e.filtered is Some(_) || e.merged is Some(_) {
      add(e.name)
    }
  }
  for r in schema.relations {
    if r.filtered is Some(_) || r.merged is Some(_) {
      add(r.name)
    }
  }
}

///|
fn derived_field_cache_key(
  record_name : String,
  property_name : String,
) -> String {
  record_name + "\u0000" + property_name
}

///|
/// The columns the declarations of `schema` own, as pairs, as a set that also has them by every
/// other name of their records (`add_owned_by_other_names`), and the
/// subset of them that takes a value from the writer of the row: the columns
/// whose every declaration is a `ScopedSequence` with `allow_manual_value`.
fn compute_derived_fields_cache(
  schema : Schema,
) -> (Array[(String, String)], Map[String, Bool], Map[String, Bool]) {
  let out : Array[(String, String)] = []
  let seen : Map[String, Bool] = Map([])
  let manual : Map[String, Bool] = Map([])
  let add_owned = fn(
    rec : String,
    prop : String,
    accepts_manual_value : Bool,
  ) -> Unit {
    for owner in expand_derived_field_owners(schema, rec) {
      let key = derived_field_cache_key(owner, prop)
      if !seen.contains(key) {
        seen[key] = true
        out.push((owner, prop))
        if accepts_manual_value {
          manual[key] = true
        }
      } else if !accepts_manual_value {
        manual.remove(key)
      }
    }
  }
  let add = fn(rec : String, prop : String) -> Unit {
    add_owned(rec, prop, false)
  }
  let accepts_manual_value = fn(spec : ComputationSpec) -> Bool {
    match spec {
      ScopedSequence(sequence) => sequence.allow_manual_value
      _ => false
    }
  }
  for e in schema.entities {
    for p in e.declared_properties() {
      match p.computation {
        Some(spec) => add_owned(e.name, p.name, accepts_manual_value(spec))
        None => ()
      }
    }
  }
  for r in schema.relations {
    for p in r.declared_properties() {
      match p.computation {
        Some(spec) => add_owned(r.name, p.name, accepts_manual_value(spec))
        None => ()
      }
    }
  }
  for b in schema.computation_bindings {
    match b.target {
      BindingTarget::Property(record~, property~) => {
        add_owned(record, property, accepts_manual_value(b.spec))
        match b.spec {
          Lookup(lk) =>
            for p in lk.owned_properties() {
              add(record, p)
            }
          RecordStateMachine(rsm) =>
            for p in rsm.all_owned_properties() {
              add(record, p)
            }
          _ => ()
        }
      }
      BindingTarget::Properties(record~, properties~) => {
        for p in properties {
          add(record, p)
        }
        match b.spec {
          Lookup(lk) =>
            for p in lk.owned_properties() {
              add(record, p)
            }
          RecordStateMachine(rsm) =>
            for p in rsm.all_owned_properties() {
              add(record, p)
            }
          _ => ()
        }
      }
      _ => ()
    }
  }
  for ep in schema.external_processes {
    add(ep.host_entity, ep.attempt_fence_property)
    match ep.state_property {
      Some(sp) => add(ep.host_entity, sp)
      None => ()
    }
    let ep_patch_lists = [
      ep.on_started,
      ep.on_completed,
      ep.on_failed,
      ep.on_cancelled,
      ep.on_expired,
    ]
    for patch_list in ep_patch_lists {
      for pf in patch_list {
        add(ep.host_entity, pf.property)
      }
    }
    for prop in ep.co_owned_properties {
      add(ep.host_entity, prop)
    }
  }
  for st in schema.scheduled_triggers {
    for pf in st.on_due_patches {
      add(st.host_entity, pf.property)
    }
  }
  add_owned_by_other_names(schema, seen, manual)
  (out, seen, manual)
}

///|
fn compute_derived_entities_cache(
  schema : Schema,
) -> (Array[String], Map[String, Bool]) {
  let out : Array[String] = []
  let seen : Map[String, Bool] = Map([])
  let add = fn(name : String) -> Unit {
    if !seen.contains(name) {
      seen[name] = true
      out.push(name)
    }
  }
  for e in schema.entities {
    if e.is_derived() {
      add(e.name)
    }
  }
  for b in schema.computation_bindings {
    match b.target {
      BindingTarget::Entity(name) => add(name)
      _ => ()
    }
  }
  (out, seen)
}

///|
fn compute_derived_relations_cache(
  schema : Schema,
) -> (Array[String], Map[String, Bool]) {
  let out : Array[String] = []
  let seen : Map[String, Bool] = Map([])
  let add = fn(name : String) -> Unit {
    if !seen.contains(name) {
      seen[name] = true
      out.push(name)
    }
  }
  for r in schema.relations {
    if r.is_derived() {
      add(r.name)
    }
  }
  for b in schema.computation_bindings {
    match b.target {
      BindingTarget::Relation(name) => add(name)
      _ => ()
    }
  }
  (out, seen)
}

///|
/// Single authoritative classification of whole-record derived targets by their
/// binding spec: an entity / relation is event-folded when it is the target of an
/// `Entity` / `Relation` `ComputationBinding` (inline computations are desugared
/// into bindings) whose spec `is_event_based()`. Such rows are folded from events
/// and cannot be rebuilt from other live state; every other derived target is a
/// state-derived view whose rows are recomputed from its sources.
fn compute_event_folded_target_sets(
  schema : Schema,
) -> (Map[String, Bool], Map[String, Bool]) {
  let entities : Map[String, Bool] = Map([])
  let relations : Map[String, Bool] = Map([])
  for b in schema.computation_bindings {
    if !b.spec.is_event_based() {
      continue
    }
    match b.target {
      BindingTarget::Entity(name) => entities[name] = true
      BindingTarget::Relation(name) => relations[name] = true
      _ => ()
    }
  }
  (entities, relations)
}

///|
fn compute_data_based_derived_fields_cache(
  schema : Schema,
) -> (Array[(String, String)], Map[String, Bool]) {
  let out : Array[(String, String)] = []
  let seen : Map[String, Bool] = Map([])
  let add = fn(rec : String, prop : String) -> Unit {
    for owner in expand_derived_field_owners(schema, rec) {
      let key = derived_field_cache_key(owner, prop)
      if !seen.contains(key) {
        seen[key] = true
        out.push((owner, prop))
      }
    }
  }
  for e in schema.entities {
    for p in e.declared_properties() {
      match p.computation {
        Some(spec) if !spec.is_event_based() => add(e.name, p.name)
        _ => ()
      }
    }
  }
  for r in schema.relations {
    for p in r.declared_properties() {
      match p.computation {
        Some(spec) if !spec.is_event_based() => add(r.name, p.name)
        _ => ()
      }
    }
  }
  for b in schema.computation_bindings {
    if b.spec.is_event_based() {
      continue
    }
    match b.target {
      BindingTarget::Property(record~, property~) => {
        add(record, property)
        match b.spec {
          Lookup(lk) =>
            for p in lk.owned_properties() {
              add(record, p)
            }
          _ => ()
        }
      }
      BindingTarget::Properties(record~, properties~) => {
        for p in properties {
          add(record, p)
        }
        match b.spec {
          Lookup(lk) =>
            for p in lk.owned_properties() {
              add(record, p)
            }
          _ => ()
        }
      }
      _ => ()
    }
  }
  add_owned_by_other_names(schema, seen, Map([]))
  (out, seen)
}

///|
/// Returns all `(record_name, property_name)` pairs owned by reactive computations
/// (inline or external `ComputationBinding`, including multi-column `Properties`,
/// `Lookup`, `RecordStateMachine`), row-local computed expressions, or `ExternalProcess` ports,
/// including transitive propagation from `MergedEntity`/`MergedRelation` views onto their
/// concrete members. Backed by the compile-time cache built once in `Schema::compile`.
pub fn Schema::derived_fields(self : Schema) -> Array[(String, String)] {
  self.derived_fields_cache.copy()
}

///|
/// Expands `record_name` across recursive `MergedEntity` / `MergedRelation`
/// concrete inputs without crossing `FilteredEntity` / `FilteredRelation` views.
pub fn Schema::merged_record_owners(
  self : Schema,
  record_name : String,
) -> Array[String] {
  let out : Array[String] = []
  let visited : Map[String, Bool] = Map([])
  let queue : Array[String] = [record_name]
  visited[record_name] = true
  let mut head = 0
  while head < queue.length() {
    let cur = queue[head]
    head = head + 1
    out.push(cur)
    match self.find_entity(cur) {
      Some(ent) =>
        match ent.merged {
          Some(ms) =>
            for inp in ms.input_entities {
              if !visited.contains(inp) {
                visited[inp] = true
                queue.push(inp)
              }
            }
          None => ()
        }
      None => ()
    }
    match self.find_relation(cur) {
      Some(rel) =>
        match rel.merged {
          Some(ms) =>
            for inp in ms.input_relations {
              if !visited.contains(inp) {
                visited[inp] = true
                queue.push(inp)
              }
            }
          None => ()
        }
      None => ()
    }
  }
  out
}

///|
/// Returns all `(record_name, property_name)` pairs that are guaranteed to be
/// atomically materialized on record insertion by a `RecordStateMachineSpec`
/// (including concrete members of `MergedEntity`/`MergedRelation` hosts, while
/// excluding `FilteredEntity`/`FilteredRelation` views, `fence_property`,
/// non-target properties, and `state_property` when any reachable initial state
/// uses a custom `compute_value_name`).
pub fn Schema::insert_materialized_rsm_fields(
  self : Schema,
) -> Array[(String, String)] {
  let out : Array[(String, String)] = []
  let seen : Map[String, Bool] = Map([])
  let add = fn(rec : String, prop : String) -> Unit {
    for owner in self.merged_record_owners(rec) {
      let key = derived_field_cache_key(owner, prop)
      if !seen.contains(key) {
        seen[key] = true
        out.push((owner, prop))
      }
    }
  }
  let target_allows = fn(target : BindingTarget, prop : String) -> Bool {
    match target {
      BindingTarget::Property(property~, ..) => property == prop
      BindingTarget::Properties(properties~, ..) => properties.contains(prop)
      _ => false
    }
  }
  for b in self.resolved_bindings() {
    match b.spec {
      ComputationSpec::RecordStateMachine(rsm) => {
        let host_opt = match b.target {
          BindingTarget::Property(record~, ..)
          | BindingTarget::Properties(record~, ..) => Some(record)
          _ => None
        }
        match host_opt {
          Some(host) => {
            if rsm.is_state_insert_materializable() &&
              target_allows(b.target, rsm.state_property) {
              add(host, rsm.state_property)
            }
            match rsm.version_property {
              Some(vp) => {
                let is_fence = match rsm.fence_property {
                  Some(fp) => fp == vp
                  None => false
                }
                if !is_fence && target_allows(b.target, vp) {
                  add(host, vp)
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
  out
}

///|
/// Returns all entity names whose rows are derived (inline computed/filtered/merged
/// or bound via an external `ComputationBinding`).
pub fn Schema::derived_entities(self : Schema) -> Array[String] {
  self.derived_entities_cache.copy()
}

///|
/// Returns all relation names whose edges are derived (inline computed/filtered/merged
/// or bound via an external `ComputationBinding`).
pub fn Schema::derived_relations(self : Schema) -> Array[String] {
  self.derived_relations_cache.copy()
}

///|
/// Authoritative compiled O(1) check for whether `entity_name` is a derived entity
/// (via inline `computation`/`filtered`/`merged` OR external `ComputationBinding`).
pub fn Schema::is_derived_entity(self : Schema, entity_name : String) -> Bool {
  self.derived_entity_set.contains(entity_name)
}

///|
/// Authoritative compiled O(1) check for whether `relation_name` is a derived relation
/// (via inline `computation`/`filtered`/`merged` OR external `ComputationBinding`).
pub fn Schema::is_derived_relation(
  self : Schema,
  relation_name : String,
) -> Bool {
  self.derived_relation_set.contains(relation_name)
}

///|
/// Authoritative compiled O(1) check for whether `entity_name` is an event-folded
/// entity: the target of an `Entity` `ComputationBinding` (inline or external) whose
/// spec `is_event_based()`. Its rows are folded from events and cannot be rebuilt
/// from other live state, so they are authoritative state (subject to `@pii`
/// erasure and `Entity.retention` like fact rows). A derived entity that is not
/// event-folded is a state-derived view whose rows are recomputed from its sources.
/// Every event-folded entity is also `is_derived_entity`.
pub fn Schema::is_event_folded_entity(
  self : Schema,
  entity_name : String,
) -> Bool {
  self.event_folded_entity_set.contains(entity_name)
}

///|
/// Authoritative compiled O(1) check for whether `relation_name` is an event-folded
/// relation: the target of a `Relation` `ComputationBinding` (inline or external)
/// whose spec `is_event_based()`. See `Schema::is_event_folded_entity`.
/// Every event-folded relation is also `is_derived_relation`.
pub fn Schema::is_event_folded_relation(
  self : Schema,
  relation_name : String,
) -> Bool {
  self.event_folded_relation_set.contains(relation_name)
}

///|
/// Authoritative compiled O(1) check for whether `(record_name, property_name)` is a derived
/// field (via inline `computation`, external `ComputationBinding`
/// `Property`/`Properties`/`Lookup`/`RecordStateMachine`, `ExternalProcess`, or
/// transitive `MergedEntity`/`MergedRelation` propagation).
///
/// It is the same column under every name of its record: owned on an entity, it is on the views of
/// it. On a merged record it is when it is on each input. `derived_fields` lists it by the names
/// the declarations give and those below them only.
pub fn Schema::is_derived_field(
  self : Schema,
  record_name : String,
  property_name : String,
) -> Bool {
  self.derived_field_set.contains(
    derived_field_cache_key(record_name, property_name),
  )
}

///|
/// Whether the writer who creates a row may give a value for the derived column
/// `(record_name, property_name)`: true when the declaration that owns the
/// column (`Schema::is_derived_field`) is a `ScopedSequence` declared with
/// `allow_manual_value = true`. The value of a row that exists is settled. False
/// for a column no declaration owns.
pub fn Schema::accepts_manual_value(
  self : Schema,
  record_name : String,
  property_name : String,
) -> Bool {
  self.manual_value_field_set.contains(
    derived_field_cache_key(record_name, property_name),
  )
}

///|
/// Returns all `(record_name, property_name)` pairs owned by pure `DataBased`
/// reactive computations (inline or external `ComputationBinding` where
/// `ComputationSpec::is_event_based()` is `false`, including `Count`, `Summation`,
/// `WeightedSummation`, `Average`, `Every`, `Any`, `Min`, `Max`, `LatestBy`,
/// `Lookup`, `RealTime`, data-track `Transform`, and data-based `Custom`),
/// including transitive propagation from `MergedEntity`/`MergedRelation` views
/// onto their concrete members.
///
/// Excludes event-folding & persistent state-governed columns (`StateMachine`,
/// `RecordStateMachine`, `ScopedSequence`, event-track `Transform`, event-only
/// `Custom`, `ExternalProcess`, and `ScheduledTrigger` patch columns).
pub fn Schema::data_based_derived_fields(
  self : Schema,
) -> Array[(String, String)] {
  self.data_based_derived_fields_cache.copy()
}

///|
/// Authoritative compiled O(1) check for whether `(record_name, property_name)` is owned
/// by a pure `DataBased` computation (excluding event-folding `RecordStateMachine`,
/// `StateMachine`, `ScopedSequence`, and `ExternalProcess` governed columns).
pub fn Schema::is_data_based_derived_field(
  self : Schema,
  record_name : String,
  property_name : String,
) -> Bool {
  self.data_based_derived_field_set.contains(
    derived_field_cache_key(record_name, property_name),
  )
}

///|
fn is_reserved_entity_property_name(name : String) -> Bool {
  name == "id" || name == "_rowId"
}

///|
fn is_reserved_relation_property_name(name : String) -> Bool {
  name == "id" || name == "_rowId" || name == "source" || name == "target"
}

///|
fn validate_scalar_type(
  owner_prop : String,
  scalar : ScalarType,
) -> Unit raise SchemaError {
  match scalar {
    Decimal(precision~, scale~) =>
      if precision < 1 || precision > 38 || scale < 0 || scale > precision {
        raise SchemaError::InvalidPropertyType(
          property=owner_prop,
          type_name=scalar.as_str(),
          detail="Decimal requires 1 <= precision <= 38 and 0 <= scale <= precision",
        )
      }
    _ => ()
  }
}

///|
fn validate_custom_property_type(
  owner_prop : String,
  desc : CustomPropertyTypeDesc,
) -> Unit raise SchemaError {
  if !is_valid_identifier(desc.name) {
    raise SchemaError::InvalidPropertyType(
      property=owner_prop,
      type_name=desc.name,
      detail="custom property type name must be a valid identifier",
    )
  }
  if is_reserved_property_type_name(desc.name) {
    raise SchemaError::InvalidPropertyType(
      property=owner_prop,
      type_name=desc.name,
      detail="custom property type name collides with built-in or reserved type",
    )
  }
  if desc.sqlite_type.length() == 0 || desc.postgres_type.length() == 0 {
    raise SchemaError::InvalidPropertyType(
      property=owner_prop,
      type_name=desc.name,
      detail="custom property type must declare non-empty sqlite_type and postgres_type",
    )
  }
}

///|
fn validate_bool_exp_hierarchy_depths(
  owner_kind : String,
  owner_name : String,
  exp : BoolExp,
) -> Unit raise SchemaError {
  match exp {
    True | False | Atom(_) | FieldRef(..) => ()
    And(_, _) | Or(_, _) =>
      for term in exp.terms() {
        validate_bool_exp_hierarchy_depths(owner_kind, owner_name, term)
      }
    Not(inner) =>
      validate_bool_exp_hierarchy_depths(owner_kind, owner_name, inner)
    HierarchyMatch(max_depth~, ..) =>
      if max_depth <= 0 {
        raise SchemaError::ConflictingDeclaration(
          kind="\{owner_kind}.HierarchyMatch",
          name=owner_name,
          detail="HierarchyMatch max_depth must be positive",
        )
      }
    Exists(target_entity~, join_pairs~, filter~)
    | NotExists(target_entity~, join_pairs~, filter~) => {
      assert_valid_identifier(
        "\{owner_kind}.Exists.target_entity",
        target_entity,
      )
      if join_pairs.length() == 0 {
        raise SchemaError::ConflictingDeclaration(
          kind="\{owner_kind}.Exists",
          name=owner_name,
          detail="Exists/NotExists join_pairs must not be empty",
        )
      }
      for pair in join_pairs {
        if !is_valid_dotted_path(pair.host_property) {
          raise SchemaError::InvalidIdentifier(
            kind="\{owner_kind}.Exists",
            name=pair.host_property,
            detail="Exists/NotExists host_property '\{pair.host_property}' on '\{owner_name}' must be a valid dotted identifier path",
          )
        }
        if !is_valid_dotted_path(pair.source_property) {
          raise SchemaError::InvalidIdentifier(
            kind="\{owner_kind}.Exists",
            name=pair.source_property,
            detail="Exists/NotExists source_property '\{pair.source_property}' on '\{owner_name}' must be a valid dotted identifier path",
          )
        }
      }
      validate_bool_exp_keys(owner_kind, owner_name, filter)
    }
  }
}

///|
fn validate_bool_exp_keys(
  owner_kind : String,
  owner_name : String,
  exp : BoolExp,
) -> Unit raise SchemaError {
  validate_bool_exp_hierarchy_depths(owner_kind, owner_name, exp)
  for key in exp.referenced_keys() {
    if !is_valid_dotted_path(key) {
      raise SchemaError::InvalidIdentifier(
        kind="\{owner_kind}.BoolExp",
        name=key,
        detail="predicate key '\{key}' on '\{owner_name}' must be a valid dotted identifier path",
      )
    }
  }
}

///|
fn dotted_root_segment(key : String) -> String {
  let chars = key.to_array()
  let buf = StringBuilder()
  for c in chars {
    if c == '.' {
      break
    }
    buf.write_char(c)
  }
  buf.to_string()
}

///|
fn collect_entity_known_fields(
  entity_name : String,
  entity_map : Map[String, Entity],
  entity_prop_maps : Map[String, Map[String, Property]],
  entity_rel_props : Map[String, Map[String, String]],
  visited : Map[String, Bool],
  out : Map[String, Bool],
) -> Unit {
  if visited.contains(entity_name) {
    return
  }
  visited[entity_name] = true
  out["id"] = true
  match entity_prop_maps.get(entity_name) {
    Some(pm) => pm.each(fn(k, _v) { out[k] = true })
    None => ()
  }
  match entity_rel_props.get(entity_name) {
    Some(rm) => rm.each(fn(k, _v) { out[k] = true })
    None => ()
  }
  match entity_map.get(entity_name) {
    Some(e) => {
      match e.filtered {
        Some(f) =>
          collect_entity_known_fields(
            f.base_entity,
            entity_map,
            entity_prop_maps,
            entity_rel_props,
            visited,
            out,
          )
        None => ()
      }
      match e.merged {
        Some(m) => {
          out["__type"] = true
          for cp in m.common_properties {
            out[cp.name] = true
          }
          for inp in m.input_entities {
            collect_entity_known_fields(
              inp, entity_map, entity_prop_maps, entity_rel_props, visited, out,
            )
          }
        }
        None => ()
      }
    }
    None => ()
  }
}

///|
fn collect_relation_known_fields(
  relation_name : String,
  relation_map : Map[String, Relation],
  relation_prop_maps : Map[String, Map[String, Property]],
  visited : Map[String, Bool],
  out : Map[String, Bool],
) -> Unit {
  if visited.contains(relation_name) {
    return
  }
  visited[relation_name] = true
  out["id"] = true
  out["source"] = true
  out["target"] = true
  match relation_prop_maps.get(relation_name) {
    Some(pm) => pm.each(fn(k, _v) { out[k] = true })
    None => ()
  }
  match relation_map.get(relation_name) {
    Some(r) => {
      match r.filtered {
        Some(f) =>
          collect_relation_known_fields(
            f.base_relation,
            relation_map,
            relation_prop_maps,
            visited,
            out,
          )
        None => ()
      }
      match r.merged {
        Some(m) => {
          out["__type"] = true
          for cp in m.common_properties {
            out[cp.name] = true
          }
          for inp in m.input_relations {
            collect_relation_known_fields(
              inp, relation_map, relation_prop_maps, visited, out,
            )
          }
        }
        None => ()
      }
    }
    None => ()
  }
}

///|
fn merge_compatible_property_entry(
  owner_kind : String,
  owner_name : String,
  source_name : String,
  prop : Property,
  merged : Map[String, Property],
) -> Unit raise SchemaError {
  if prop.name == "__type" {
    raise SchemaError::ConflictingDeclaration(
      kind=owner_kind,
      name=owner_name,
      detail="property '__type' on '\{source_name}' collides with merged discriminator column '__type'",
    )
  }
  match merged.get(prop.name) {
    Some(existing) =>
      if existing.kind != prop.kind || existing.collection != prop.collection {
        raise SchemaError::ConflictingDeclaration(
          kind=owner_kind,
          name=owner_name,
          detail="property '\{prop.name}' on input '\{source_name}' conflicts with existing merged property declaration (type or collection mismatch)",
        )
      }
    None => merged[prop.name] = prop
  }
}

///|
fn check_entity_derivation_cycle(
  start_name : String,
  cur_name : String,
  entity_map : Map[String, Entity],
  visiting : Map[String, Bool],
) -> Unit raise SchemaError {
  if visiting.contains(cur_name) {
    raise SchemaError::ConflictingDeclaration(
      kind="Entity",
      name=start_name,
      detail="cyclic filtered/merged entity reference chain detected at '\{cur_name}'",
    )
  }
  visiting[cur_name] = true
  match entity_map.get(cur_name) {
    Some(ent) => {
      match ent.filtered {
        Some(f) =>
          check_entity_derivation_cycle(
            start_name,
            f.base_entity,
            entity_map,
            visiting,
          )
        None => ()
      }
      match ent.merged {
        Some(m) =>
          for inp in m.input_entities {
            check_entity_derivation_cycle(start_name, inp, entity_map, visiting)
          }
        None => ()
      }
    }
    None => ()
  }
  visiting.remove(cur_name)
}

///|
fn check_relation_derivation_cycle(
  start_name : String,
  cur_name : String,
  relation_map : Map[String, Relation],
  visiting : Map[String, Bool],
) -> Unit raise SchemaError {
  if visiting.contains(cur_name) {
    raise SchemaError::ConflictingDeclaration(
      kind="Relation",
      name=start_name,
      detail="cyclic filtered/merged relation reference chain detected at '\{cur_name}'",
    )
  }
  visiting[cur_name] = true
  match relation_map.get(cur_name) {
    Some(rel) => {
      match rel.filtered {
        Some(f) =>
          check_relation_derivation_cycle(
            start_name,
            f.base_relation,
            relation_map,
            visiting,
          )
        None => ()
      }
      match rel.merged {
        Some(m) =>
          for inp in m.input_relations {
            check_relation_derivation_cycle(
              start_name, inp, relation_map, visiting,
            )
          }
        None => ()
      }
    }
    None => ()
  }
  visiting.remove(cur_name)
}

///|
fn collect_merged_entity_properties_checked(
  owner_name : String,
  cur_name : String,
  entity_map : Map[String, Entity],
  visited : Map[String, Bool],
  merged : Map[String, Property],
) -> Unit raise SchemaError {
  if visited.contains(cur_name) {
    return
  }
  visited[cur_name] = true
  match entity_map.get(cur_name) {
    None => ()
    Some(ent) => {
      for p in ent.properties {
        merge_compatible_property_entry(
          "MergedEntity",
          owner_name,
          ent.name,
          p,
          merged,
        )
      }
      match ent.filtered {
        Some(f) =>
          collect_merged_entity_properties_checked(
            owner_name,
            f.base_entity,
            entity_map,
            visited,
            merged,
          )
        None => ()
      }
      match ent.merged {
        Some(m) => {
          for cp in m.common_properties {
            merge_compatible_property_entry(
              "MergedEntity",
              owner_name,
              ent.name,
              cp,
              merged,
            )
          }
          for inp in m.input_entities {
            collect_merged_entity_properties_checked(
              owner_name, inp, entity_map, visited, merged,
            )
          }
        }
        None => ()
      }
    }
  }
}

///|
fn collect_merged_relation_properties_checked(
  owner_name : String,
  cur_name : String,
  relation_map : Map[String, Relation],
  visited : Map[String, Bool],
  merged : Map[String, Property],
) -> Unit raise SchemaError {
  if visited.contains(cur_name) {
    return
  }
  visited[cur_name] = true
  match relation_map.get(cur_name) {
    None => ()
    Some(rel) => {
      for p in rel.properties {
        merge_compatible_property_entry(
          "MergedRelation",
          owner_name,
          rel.name,
          p,
          merged,
        )
      }
      match rel.filtered {
        Some(f) =>
          collect_merged_relation_properties_checked(
            owner_name,
            f.base_relation,
            relation_map,
            visited,
            merged,
          )
        None => ()
      }
      match rel.merged {
        Some(m) => {
          for cp in m.common_properties {
            merge_compatible_property_entry(
              "MergedRelation",
              owner_name,
              rel.name,
              cp,
              merged,
            )
          }
          for inp in m.input_relations {
            collect_merged_relation_properties_checked(
              owner_name, inp, relation_map, visited, merged,
            )
          }
        }
        None => ()
      }
    }
  }
}

///|
fn collect_concrete_entity_roots(
  cur_name : String,
  entity_map : Map[String, Entity],
  visited : Map[String, Bool],
  out : Array[String],
) -> Unit {
  if visited.contains(cur_name) {
    return
  }
  visited[cur_name] = true
  match entity_map.get(cur_name) {
    None => ()
    Some(ent) =>
      match (ent.filtered, ent.merged) {
        (Some(f), _) =>
          collect_concrete_entity_roots(f.base_entity, entity_map, visited, out)
        (None, Some(m)) =>
          for inp in m.input_entities {
            collect_concrete_entity_roots(inp, entity_map, visited, out)
          }
        (None, None) => if !out.contains(ent.name) { out.push(ent.name) }
      }
  }
}

///|
fn collect_concrete_relation_roots(
  cur_name : String,
  relation_map : Map[String, Relation],
  visited : Map[String, Bool],
  out : Array[String],
) -> Unit {
  if visited.contains(cur_name) {
    return
  }
  visited[cur_name] = true
  match relation_map.get(cur_name) {
    None => ()
    Some(rel) =>
      match (rel.filtered, rel.merged) {
        (Some(f), _) =>
          collect_concrete_relation_roots(
            f.base_relation,
            relation_map,
            visited,
            out,
          )
        (None, Some(m)) =>
          for inp in m.input_relations {
            collect_concrete_relation_roots(inp, relation_map, visited, out)
          }
        (None, None) => if !out.contains(rel.name) { out.push(rel.name) }
      }
  }
}

///|
fn entity_is_compatible_with_endpoint(
  candidate : String,
  endpoint : String,
  entity_map : Map[String, Entity],
  entity_top_merged : Map[String, String],
) -> Bool {
  if candidate == endpoint {
    return true
  }
  let cand_top = entity_top_merged.get(candidate)
  let ep_top = entity_top_merged.get(endpoint)
  match (cand_top, ep_top) {
    (Some(ct), Some(et)) if ct == et => return true
    _ => ()
  }
  let visited : Map[String, Bool] = Map([])
  let mut cur = candidate
  for ;; {
    if cur == endpoint {
      return true
    }
    if visited.contains(cur) {
      return false
    }
    visited[cur] = true
    match entity_map.get(cur) {
      Some(e) =>
        match e.filtered {
          Some(f) => cur = f.base_entity
          None => return false
        }
      None => return false
    }
  }
}

///|
fn validate_bool_exp_exists_targets(
  owner_kind : String,
  owner_name : String,
  exp : BoolExp,
  entity_map : Map[String, Entity],
  relation_map : Map[String, Relation],
  entity_prop_maps : Map[String, Map[String, Property]],
  entity_rel_props : Map[String, Map[String, String]],
  relation_prop_maps : Map[String, Map[String, Property]],
) -> Unit raise SchemaError {
  match exp {
    True | False | Atom(_) | FieldRef(..) | HierarchyMatch(..) => ()
    And(_, _) | Or(_, _) =>
      for term in exp.terms() {
        validate_bool_exp_exists_targets(
          owner_kind, owner_name, term, entity_map, relation_map, entity_prop_maps,
          entity_rel_props, relation_prop_maps,
        )
      }
    Not(inner) =>
      validate_bool_exp_exists_targets(
        owner_kind, owner_name, inner, entity_map, relation_map, entity_prop_maps,
        entity_rel_props, relation_prop_maps,
      )
    Exists(target_entity~, join_pairs~, filter~)
    | NotExists(target_entity~, join_pairs~, filter~) => {
      if !entity_map.contains(target_entity) {
        raise SchemaError::UnknownReference(
          owner_kind~,
          owner_name~,
          ref_kind="Entity",
          ref_name=target_entity,
        )
      }
      let target_known : Map[String, Bool] = Map([])
      let target_visited : Map[String, Bool] = Map([])
      collect_entity_known_fields(
        target_entity, entity_map, entity_prop_maps, entity_rel_props, target_visited,
        target_known,
      )
      for pair in join_pairs {
        let src_root = dotted_root_segment(pair.source_property)
        if !target_known.contains(src_root) {
          raise SchemaError::UnknownReference(
            owner_kind~,
            owner_name~,
            ref_kind="Property",
            ref_name="\{target_entity}.\{src_root}",
          )
        }
      }
      validate_record_match_exp(
        owner_kind, owner_name, target_entity, filter, entity_map, relation_map,
        entity_prop_maps, entity_rel_props, relation_prop_maps,
      )
    }
  }
}

///|
/// With `link_ids`, `exp` may name the two ids of the links of a relation.
fn validate_record_match_exp(
  owner_kind : String,
  owner_name : String,
  record_name : String,
  exp : BoolExp,
  entity_map : Map[String, Entity],
  relation_map : Map[String, Relation],
  entity_prop_maps : Map[String, Map[String, Property]],
  entity_rel_props : Map[String, Map[String, String]],
  relation_prop_maps : Map[String, Map[String, Property]],
  link_ids~ : Bool = false,
) -> Unit raise SchemaError {
  validate_bool_exp_keys(owner_kind, owner_name, exp)
  validate_bool_exp_exists_targets(
    owner_kind, owner_name, exp, entity_map, relation_map, entity_prop_maps, entity_rel_props,
    relation_prop_maps,
  )
  if record_name == interaction_event_entity_name {
    return
  }
  let known : Map[String, Bool] = Map([])
  let visited : Map[String, Bool] = Map([])
  if entity_map.contains(record_name) {
    collect_entity_known_fields(
      record_name, entity_map, entity_prop_maps, entity_rel_props, visited, known,
    )
  } else if relation_map.contains(record_name) {
    collect_relation_known_fields(
      record_name, relation_map, relation_prop_maps, visited, known,
    )
    if link_ids {
      known["source_id"] = true
      known["target_id"] = true
    }
  } else {
    return
  }
  for key in exp.referenced_keys() {
    let root = dotted_root_segment(key)
    if !known.contains(root) {
      raise SchemaError::UnknownReference(
        owner_kind~,
        owner_name~,
        ref_kind="Property",
        ref_name="\{record_name}.\{root}",
      )
    }
  }
}

///|
fn validate_field_annotations(
  owner_prop : String,
  sensitivity : FieldSensitivity,
  storage_mode : StorageMode,
) -> Unit raise SchemaError {
  match sensitivity {
    Public | Secret => ()
    Pii(subject_kind~, subject_key_path~) => {
      assert_valid_identifier("FieldSensitivity.Pii", subject_kind)
      if !is_valid_dotted_path(subject_key_path) {
        raise SchemaError::InvalidIdentifier(
          kind="FieldSensitivity.Pii",
          name=subject_key_path,
          detail="Pii subject_key_path on '\{owner_prop}' must be a valid dotted identifier path",
        )
      }
    }
    SecretPii(subject_kind~, subject_key_path~) => {
      assert_valid_identifier("FieldSensitivity.SecretPii", subject_kind)
      if !is_valid_dotted_path(subject_key_path) {
        raise SchemaError::InvalidIdentifier(
          kind="FieldSensitivity.SecretPii",
          name=subject_key_path,
          detail="SecretPii subject_key_path on '\{owner_prop}' must be a valid dotted identifier path",
        )
      }
    }
  }
  match storage_mode {
    Inline => ()
    ExternalBlobRef(max_inline_bytes~) =>
      if max_inline_bytes < 0 {
        raise SchemaError::ConflictingDeclaration(
          kind="StorageMode",
          name=owner_prop,
          detail="ExternalBlobRef max_inline_bytes must be non-negative",
        )
      }
  }
}

///|
fn validate_properties(
  owner_kind : String,
  owner_name : String,
  properties : ArrayView[Property],
  is_relation : Bool,
  custom_types : Map[String, CustomPropertyTypeDesc],
) -> Map[String, Property] raise SchemaError {
  let seen : Map[String, Property] = Map([])
  for p in properties {
    assert_valid_identifier("Property", p.name)
    let reserved = if is_relation {
      is_reserved_relation_property_name(p.name)
    } else {
      is_reserved_entity_property_name(p.name)
    }
    if reserved {
      raise SchemaError::InvalidIdentifier(
        kind="Property",
        name=p.name,
        detail="property name '\{p.name}' on \{owner_kind} '\{owner_name}' is reserved by the framework",
      )
    }
    if seen.contains(p.name) {
      raise SchemaError::DuplicateName(
        kind="Property",
        name="\{owner_name}.\{p.name}",
      )
    }
    if p.default_value is Some(_) && p.computation is Some(_) {
      raise SchemaError::ConflictingDeclaration(
        kind="Property",
        name="\{owner_name}.\{p.name}",
        detail="cannot declare both default_value and computation",
      )
    }
    validate_field_annotations(
      "\{owner_name}.\{p.name}",
      p.sensitivity,
      p.storage_mode,
    )
    match p.kind {
      Scalar(st) => validate_scalar_type("\{owner_name}.\{p.name}", st)
      Custom(desc) => {
        validate_custom_property_type("\{owner_name}.\{p.name}", desc)
        match custom_types.get(desc.name) {
          Some(reg) =>
            if reg.sqlite_type != desc.sqlite_type ||
              reg.postgres_type != desc.postgres_type {
              raise SchemaError::ConflictingDeclaration(
                kind="CustomPropertyType",
                name="\{owner_name}.\{p.name}",
                detail="custom property type '\{desc.name}' disagrees with schema-registered dialect mappings",
              )
            }
          None => ()
        }
      }
      _ => ()
    }
    seen[p.name] = p
  }
  seen
}

///|
fn validate_unique_constraints(
  owner_name : String,
  constraints : ArrayView[UniqueConstraint],
  prop_map : Map[String, Property],
) -> Map[String, Bool] raise SchemaError {
  let seen_names : Map[String, Bool] = Map([])
  for c in constraints {
    assert_valid_identifier("UniqueConstraint", c.name)
    if seen_names.contains(c.name) {
      raise SchemaError::DuplicateName(
        kind="UniqueConstraint",
        name="\{owner_name}.\{c.name}",
      )
    }
    seen_names[c.name] = true
    if c.properties.length() == 0 {
      raise SchemaError::InvalidConstraint(
        owner=owner_name,
        constraint=c.name,
        detail="unique constraint must declare at least one property",
      )
    }
    let seen_props : Map[String, Bool] = Map([])
    for pname in c.properties {
      if seen_props.contains(pname) {
        raise SchemaError::InvalidConstraint(
          owner=owner_name,
          constraint=c.name,
          detail="duplicate property '\{pname}' in unique constraint",
        )
      }
      seen_props[pname] = true
      if !prop_map.contains(pname) {
        raise SchemaError::UnknownReference(
          owner_kind="UniqueConstraint",
          owner_name="\{owner_name}.\{c.name}",
          ref_kind="Property",
          ref_name=pname,
        )
      }
    }
    match c.where_clause {
      None => ()
      Some(expr) => {
        if bool_exp_contains_exists(expr) {
          raise SchemaError::InvalidConstraint(
            owner=owner_name,
            constraint=c.name,
            detail="UniqueConstraint where_clause cannot contain Exists/NotExists",
          )
        }
        for key in expr.referenced_keys() {
          if !prop_map.contains(key) {
            raise SchemaError::UnknownReference(
              owner_kind="UniqueConstraintWhere",
              owner_name="\{owner_name}.\{c.name}",
              ref_kind="Property",
              ref_name=key,
            )
          }
        }
      }
    }
  }
  seen_names
}

///|
fn validate_entity_identity(
  entity : Entity,
  prop_map : Map[String, Property],
) -> Unit raise SchemaError {
  match entity.identity {
    None => ()
    Some(id_spec) => {
      if entity.filtered is Some(_) || entity.merged is Some(_) {
        raise SchemaError::InvalidIdentity(
          entity=entity.name,
          detail="filtered or merged entity cannot declare identity",
        )
      }
      assert_valid_identifier("EntityIdentity", id_spec.name)
      if id_spec.properties.length() == 0 {
        raise SchemaError::InvalidIdentity(
          entity=entity.name,
          detail="identity must declare at least one property",
        )
      }
      let seen : Map[String, Bool] = Map([])
      for pname in id_spec.properties {
        if seen.contains(pname) {
          raise SchemaError::InvalidIdentity(
            entity=entity.name,
            detail="duplicate property '\{pname}' in identity",
          )
        }
        seen[pname] = true
        match prop_map.get(pname) {
          None =>
            raise SchemaError::UnknownReference(
              owner_kind="EntityIdentity",
              owner_name=entity.name,
              ref_kind="Property",
              ref_name=pname,
            )
          Some(prop) => {
            if prop.collection {
              raise SchemaError::InvalidIdentity(
                entity=entity.name,
                detail="identity property '\{pname}' cannot be a collection",
              )
            }
            if prop.computation is Some(_) {
              raise SchemaError::InvalidIdentity(
                entity=entity.name,
                detail="identity property '\{pname}' cannot be owned by a computation",
              )
            }
            if prop.backfill_generator is Some(_) {
              raise SchemaError::InvalidIdentity(
                entity=entity.name,
                detail="identity property '\{pname}' cannot declare a backfill generator",
              )
            }
            if prop.default_value is Some(_) {
              raise SchemaError::InvalidIdentity(
                entity=entity.name,
                detail="identity property '\{pname}' cannot declare default_value",
              )
            }
            match prop.kind {
              Scalar(
                String
                | Int
                | Float
                | Boolean
                | Timestamp
                | Id
                | Decimal(..),
              ) => ()
              _ =>
                raise SchemaError::InvalidIdentity(
                  entity=entity.name,
                  detail="identity property '\{pname}' must be a scalar comparable type",
                )
            }
          }
        }
      }
      for c in entity.constraints {
        if c.where_clause is None {
          let c_set : Map[String, Bool] = Map([])
          for cp in c.properties {
            c_set[cp] = true
          }
          if c_set.length() == seen.length() {
            let mut same_set = true
            c_set.each(fn(k, _v) { if !seen.contains(k) { same_set = false } })
            if same_set {
              raise SchemaError::InvalidIdentity(
                entity=entity.name,
                detail="entity cannot declare both identity '\{id_spec.name}' and unconditional UniqueConstraint '\{c.name}' on the same property set",
              )
            }
          }
        }
      }
    }
  }
}

///|
fn validate_retention_ttl(
  entity_name : String,
  ttl : RetentionTtl,
  prop_map : Map[String, Property],
) -> Unit raise SchemaError {
  if ttl.max_age_ms <= 0L {
    raise SchemaError::InvalidRetention(
      entity=entity_name,
      detail="retention ttl.max_age_ms must be positive",
    )
  }
  match prop_map.get(ttl.timestamp_property) {
    None =>
      raise SchemaError::UnknownReference(
        owner_kind="EntityRetention",
        owner_name=entity_name,
        ref_kind="Property",
        ref_name=ttl.timestamp_property,
      )
    Some(prop) =>
      match prop.kind {
        Scalar(Int | Timestamp) => ()
        _ =>
          raise SchemaError::InvalidRetention(
            entity=entity_name,
            detail="retention ttl.timestamp_property '\{ttl.timestamp_property}' must have Int or Timestamp scalar type",
          )
      }
  }
}

///|
fn validate_entity_retention(
  entity : Entity,
  prop_map : Map[String, Property],
) -> Unit raise SchemaError {
  match entity.retention {
    None => ()
    Some(ret) => {
      if entity.filtered is Some(_) || entity.merged is Some(_) {
        raise SchemaError::InvalidRetention(
          entity=entity.name,
          detail="filtered or merged entity cannot declare retention",
        )
      }
      if prop_map.contains(hard_deletion_property_name) {
        raise SchemaError::InvalidRetention(
          entity=entity.name,
          detail="entity cannot combine retention with hard-deletion property '\{hard_deletion_property_name}'",
        )
      }
      match ret {
        Forever => ()
        Cap(partition_by~, retain_latest~, order_by~, ttl~) => {
          if retain_latest <= 0 {
            raise SchemaError::InvalidRetention(
              entity=entity.name,
              detail="retention cap.retain_latest must be positive",
            )
          }
          if order_by.length() == 0 {
            raise SchemaError::InvalidRetention(
              entity=entity.name,
              detail="retention cap.order_by must be non-empty",
            )
          }
          for key in order_by {
            if !prop_map.contains(key) {
              raise SchemaError::UnknownReference(
                owner_kind="EntityRetention",
                owner_name=entity.name,
                ref_kind="Property",
                ref_name=key,
              )
            }
          }
          for key in partition_by {
            if !prop_map.contains(key) {
              raise SchemaError::UnknownReference(
                owner_kind="EntityRetention",
                owner_name=entity.name,
                ref_kind="Property",
                ref_name=key,
              )
            }
          }
          match ttl {
            Some(t) => validate_retention_ttl(entity.name, t, prop_map)
            None => ()
          }
        }
        Ttl(partition_by~, ttl~) => {
          for key in partition_by {
            if !prop_map.contains(key) {
              raise SchemaError::UnknownReference(
                owner_kind="EntityRetention",
                owner_name=entity.name,
                ref_kind="Property",
                ref_name=key,
              )
            }
          }
          validate_retention_ttl(entity.name, ttl, prop_map)
        }
      }
    }
  }
}

///|
/// Rejects `Entity.retention` on a state-derived view: an entity owned by an
/// `Entity` `ComputationBinding` whose spec is not event-based. Its rows are
/// recomputed from source state, so pruning them would be undone by the next
/// recomputation and the declaration cannot be honoured. Event-folded entities
/// keep their retention (their rows are authoritative state). Runs after the
/// unique derived owner check so the owning binding is unambiguous, and reads
/// the event-folded classification (`Schema::is_event_folded_entity`); the
/// binding loop only supplies the owning binding id for the error.
fn validate_state_derived_view_retention(
  schema : Schema,
) -> Unit raise SchemaError {
  for b in schema.computation_bindings {
    match b.target {
      BindingTarget::Entity(name) if !schema.is_event_folded_entity(name) =>
        match schema.find_entity(name) {
          Some(e) if e.retention is Some(_) =>
            raise SchemaError::InvalidRetention(
              entity=name,
              detail="entity '\{name}' is a state-derived view of ComputationBinding '\{b.id}' (its rows are recomputed from source state) and cannot declare retention",
            )
          _ => ()
        }
      _ => ()
    }
  }
}

///|
fn validate_async_config(
  owner : String,
  cfg : AsyncConfig?,
) -> Unit raise SchemaError {
  match cfg {
    None => ()
    Some(c) => {
      if c.max_retries < 0 {
        raise SchemaError::InvalidComputation(
          owner~,
          detail="async_config.max_retries must be non-negative",
        )
      }
      match c.timeout_ms {
        Some(t) if t <= 0L =>
          raise SchemaError::InvalidComputation(
            owner~,
            detail="async_config.timeout_ms must be positive",
          )
        _ => ()
      }
      match c.retention_ms {
        Some(r) if r <= 0L =>
          raise SchemaError::InvalidComputation(
            owner~,
            detail="async_config.retention_ms must be positive",
          )
        _ => ()
      }
      if c.task_record_name.length() > 0 &&
        !is_valid_identifier(c.task_record_name) {
        raise SchemaError::InvalidComputation(
          owner~,
          detail="async_config.task_record_name must be a valid identifier when specified",
        )
      }
    }
  }
}

///|
fn is_known_record(
  name : String,
  entity_map : Map[String, Entity],
  relation_map : Map[String, Relation],
) -> Bool {
  entity_map.contains(name) ||
  relation_map.contains(name) ||
  name == interaction_event_entity_name
}

///|
fn validate_data_deps(
  owner : String,
  deps : ArrayView[DataDepSpec],
  entity_map : Map[String, Entity],
  relation_map : Map[String, Relation],
  entity_prop_maps : Map[String, Map[String, Property]],
  entity_rel_props : Map[String, Map[String, String]],
  relation_prop_maps : Map[String, Map[String, Property]],
  dict_map : Map[String, RealDictionary],
) -> Unit raise SchemaError {
  let seen : Map[String, Bool] = Map([])
  for d in deps {
    assert_valid_identifier("DataDepSpec", d.alias_name)
    if seen.contains(d.alias_name) {
      raise SchemaError::DuplicateName(
        kind="DataDepSpec",
        name="\{owner}.\{d.alias_name}",
      )
    }
    seen[d.alias_name] = true
    match d.dep {
      RecordDep(record_name~, match_exp~, ..) => {
        if !is_known_record(record_name, entity_map, relation_map) {
          raise SchemaError::UnknownReference(
            owner_kind="Computation",
            owner_name=owner,
            ref_kind="Record",
            ref_name=record_name,
          )
        }
        match match_exp {
          Some(expr) =>
            validate_record_match_exp(
              "DataDepSpec",
              "\{owner}.\{d.alias_name}",
              record_name,
              expr,
              entity_map,
              relation_map,
              entity_prop_maps,
              entity_rel_props,
              relation_prop_maps,
            )
          None => ()
        }
      }
      PropertyDep(property_path~) =>
        if !is_valid_dotted_path(property_path) {
          raise SchemaError::InvalidComputation(
            owner~,
            detail="invalid property_path '\{property_path}' in data dep",
          )
        }
      DictionaryDep(dictionary_name~) =>
        if !dict_map.contains(dictionary_name) {
          raise SchemaError::UnknownReference(
            owner_kind="Computation",
            owner_name=owner,
            ref_kind="RealDictionary",
            ref_name=dictionary_name,
          )
        }
    }
  }
}

///|
fn validate_mutation_event_keys(
  owner_kind : String,
  owner : String,
  record_name : String,
  mutation_type : MutationEventKind,
  keys : ArrayView[String],
  entity_map : Map[String, Entity],
  relation_map : Map[String, Relation],
  entity_prop_maps : Map[String, Map[String, Property]],
  entity_rel_props : Map[String, Map[String, String]],
  relation_prop_maps : Map[String, Map[String, Property]],
) -> Unit raise SchemaError {
  if keys.length() == 0 {
    return
  }
  if mutation_type != MutationEventKind::Update {
    raise SchemaError::InvalidComputation(
      owner~,
      detail="\{owner_kind} keys can only be declared on MutationEventKind::Update events",
    )
  }
  for key in keys {
    if !is_valid_dotted_path(key) {
      raise SchemaError::InvalidComputation(
        owner~,
        detail="\{owner_kind} key '\{key}' must be a valid dotted identifier path",
      )
    }
  }
  if record_name == interaction_event_entity_name {
    return
  }
  let known : Map[String, Bool] = Map([])
  let visited : Map[String, Bool] = Map([])
  if entity_map.contains(record_name) {
    collect_entity_known_fields(
      record_name, entity_map, entity_prop_maps, entity_rel_props, visited, known,
    )
  } else if relation_map.contains(record_name) {
    collect_relation_known_fields(
      record_name, relation_map, relation_prop_maps, visited, known,
    )
  } else {
    return
  }
  for key in keys {
    let root = dotted_root_segment(key)
    if !known.contains(root) {
      raise SchemaError::UnknownReference(
        owner_kind~,
        owner_name=owner,
        ref_kind="Property",
        ref_name="\{record_name}.\{root}",
      )
    }
  }
}

///|
fn validate_event_deps(
  owner : String,
  deps : ArrayView[EventDepSpec],
  entity_map : Map[String, Entity],
  relation_map : Map[String, Relation],
  entity_prop_maps : Map[String, Map[String, Property]],
  entity_rel_props : Map[String, Map[String, String]],
  relation_prop_maps : Map[String, Map[String, Property]],
  interaction_map : Map[String, Interaction],
) -> Unit raise SchemaError {
  let seen : Map[String, Bool] = Map([])
  for d in deps {
    assert_valid_identifier("EventDepSpec", d.alias_name)
    if seen.contains(d.alias_name) {
      raise SchemaError::DuplicateName(
        kind="EventDepSpec",
        name="\{owner}.\{d.alias_name}",
      )
    }
    seen[d.alias_name] = true
    if !is_known_record(d.record_name, entity_map, relation_map) {
      raise SchemaError::UnknownReference(
        owner_kind="Computation",
        owner_name=owner,
        ref_kind="Record",
        ref_name=d.record_name,
      )
    }
    for iname in d.interaction_names {
      match interaction_map.get(iname) {
        None =>
          raise SchemaError::UnknownReference(
            owner_kind="EventDepSpec",
            owner_name="\{owner}.\{d.alias_name}",
            ref_kind="Interaction",
            ref_name=iname,
          )
        Some(it) =>
          if it.event_entity_name != d.record_name {
            raise SchemaError::InvalidComputation(
              owner~,
              detail="EventDepSpec '\{d.alias_name}' interaction_names entry '\{iname}' uses event entity '\{it.event_entity_name}', not '\{d.record_name}'",
            )
          }
      }
    }
    validate_mutation_event_keys(
      "EventDepSpec",
      "\{owner}.\{d.alias_name}",
      d.record_name,
      d.mutation_type,
      d.keys,
      entity_map,
      relation_map,
      entity_prop_maps,
      entity_rel_props,
      relation_prop_maps,
    )
  }
}

///|
fn validate_relation_property_ref(
  owner_kind : String,
  owner : String,
  owner_record : String?,
  property_name : String?,
  entity_rel_props : Map[String, Map[String, String]],
) -> Unit raise SchemaError {
  match property_name {
    None => ()
    Some(rel_prop) =>
      match owner_record {
        None =>
          raise SchemaError::InvalidComputation(
            owner~,
            detail="\{owner_kind} cannot declare relation property_name '\{rel_prop}' on a global dictionary computation",
          )
        Some(rec_name) => {
          let exists = match entity_rel_props.get(rec_name) {
            Some(rmap) => rmap.contains(rel_prop)
            None => false
          }
          if !exists {
            raise SchemaError::UnknownReference(
              owner_kind~,
              owner_name=owner,
              ref_kind="RelationProperty",
              ref_name="\{rec_name}.\{rel_prop}",
            )
          }
        }
      }
  }
}

///|
fn validate_computation_spec(
  owner : String,
  owner_record : String?,
  spec : ComputationSpec,
  entity_map : Map[String, Entity],
  relation_map : Map[String, Relation],
  entity_prop_maps : Map[String, Map[String, Property]],
  entity_rel_props : Map[String, Map[String, String]],
  relation_prop_maps : Map[String, Map[String, Property]],
  dict_map : Map[String, RealDictionary],
  interaction_map : Map[String, Interaction],
) -> Unit raise SchemaError {
  validate_async_config(owner, spec.async_config())
  match spec {
    Count(c) => {
      if !is_known_record(c.record_name, entity_map, relation_map) {
        raise SchemaError::UnknownReference(
          owner_kind="Count",
          owner_name=owner,
          ref_kind="Record",
          ref_name=c.record_name,
        )
      }
      validate_relation_property_ref(
        "Count",
        owner,
        owner_record,
        c.property_name,
        entity_rel_props,
      )
      match c.match_exp {
        Some(expr) =>
          validate_record_match_exp(
            "Count",
            owner,
            c.record_name,
            expr,
            entity_map,
            relation_map,
            entity_prop_maps,
            entity_rel_props,
            relation_prop_maps,
          )
        None => ()
      }
    }
    Summation(s) => {
      if !is_known_record(s.record_name, entity_map, relation_map) {
        raise SchemaError::UnknownReference(
          owner_kind="Summation",
          owner_name=owner,
          ref_kind="Record",
          ref_name=s.record_name,
        )
      }
      validate_relation_property_ref(
        "Summation",
        owner,
        owner_record,
        s.property_name,
        entity_rel_props,
      )
      if !is_valid_dotted_path(s.value_field) {
        raise SchemaError::InvalidComputation(
          owner~,
          detail="Summation requires a valid value_field path",
        )
      }
      match s.match_exp {
        Some(expr) =>
          validate_record_match_exp(
            "Summation",
            owner,
            s.record_name,
            expr,
            entity_map,
            relation_map,
            entity_prop_maps,
            entity_rel_props,
            relation_prop_maps,
          )
        None => ()
      }
    }
    WeightedSummation(ws) => {
      if !is_known_record(ws.record_name, entity_map, relation_map) {
        raise SchemaError::UnknownReference(
          owner_kind="WeightedSummation",
          owner_name=owner,
          ref_kind="Record",
          ref_name=ws.record_name,
        )
      }
      validate_relation_property_ref(
        "WeightedSummation",
        owner,
        owner_record,
        ws.property_name,
        entity_rel_props,
      )
      if !is_valid_dotted_path(ws.weight_field) ||
        !is_valid_dotted_path(ws.value_field) {
        raise SchemaError::InvalidComputation(
          owner~,
          detail="WeightedSummation requires valid weight_field and value_field paths",
        )
      }
      match ws.match_exp {
        Some(expr) =>
          validate_record_match_exp(
            "WeightedSummation",
            owner,
            ws.record_name,
            expr,
            entity_map,
            relation_map,
            entity_prop_maps,
            entity_rel_props,
            relation_prop_maps,
          )
        None => ()
      }
    }
    Average(avg) => {
      if !is_known_record(avg.record_name, entity_map, relation_map) {
        raise SchemaError::UnknownReference(
          owner_kind="Average",
          owner_name=owner,
          ref_kind="Record",
          ref_name=avg.record_name,
        )
      }
      validate_relation_property_ref(
        "Average",
        owner,
        owner_record,
        avg.property_name,
        entity_rel_props,
      )
      if !is_valid_dotted_path(avg.value_field) {
        raise SchemaError::InvalidComputation(
          owner~,
          detail="Average requires a valid value_field path",
        )
      }
      match avg.match_exp {
        Some(expr) =>
          validate_record_match_exp(
            "Average",
            owner,
            avg.record_name,
            expr,
            entity_map,
            relation_map,
            entity_prop_maps,
            entity_rel_props,
            relation_prop_maps,
          )
        None => ()
      }
    }
    Every(ev) => {
      if !is_known_record(ev.record_name, entity_map, relation_map) {
        raise SchemaError::UnknownReference(
          owner_kind="Every",
          owner_name=owner,
          ref_kind="Record",
          ref_name=ev.record_name,
        )
      }
      validate_relation_property_ref(
        "Every",
        owner,
        owner_record,
        ev.property_name,
        entity_rel_props,
      )
      match ev.match_exp {
        Some(expr) =>
          validate_record_match_exp(
            "Every",
            owner,
            ev.record_name,
            expr,
            entity_map,
            relation_map,
            entity_prop_maps,
            entity_rel_props,
            relation_prop_maps,
          )
        None => ()
      }
    }
    Any(an) => {
      if !is_known_record(an.record_name, entity_map, relation_map) {
        raise SchemaError::UnknownReference(
          owner_kind="Any",
          owner_name=owner,
          ref_kind="Record",
          ref_name=an.record_name,
        )
      }
      validate_relation_property_ref(
        "Any",
        owner,
        owner_record,
        an.property_name,
        entity_rel_props,
      )
      match an.match_exp {
        Some(expr) =>
          validate_record_match_exp(
            "Any",
            owner,
            an.record_name,
            expr,
            entity_map,
            relation_map,
            entity_prop_maps,
            entity_rel_props,
            relation_prop_maps,
          )
        None => ()
      }
    }
    Transform(t) => {
      if t.callback_name.length() == 0 {
        raise SchemaError::InvalidComputation(
          owner~,
          detail="Transform requires a non-empty callback_name",
        )
      }
      match t.track {
        DataTrack(record_name~, ..) =>
          if !is_known_record(record_name, entity_map, relation_map) {
            raise SchemaError::UnknownReference(
              owner_kind="Transform",
              owner_name=owner,
              ref_kind="Record",
              ref_name=record_name,
            )
          }
        EventTrack(event_deps~) => {
          if event_deps.length() == 0 {
            raise SchemaError::InvalidComputation(
              owner~,
              detail="EventTrack Transform requires at least one event dependency",
            )
          }
          validate_event_deps(
            owner, event_deps, entity_map, relation_map, entity_prop_maps, entity_rel_props,
            relation_prop_maps, interaction_map,
          )
        }
      }
    }
    StateMachine(sm) => {
      if sm.states.length() == 0 {
        raise SchemaError::InvalidComputation(
          owner~,
          detail="StateMachine requires a non-empty states list",
        )
      }
      let state_set : Map[String, Bool] = Map([])
      for st in sm.states {
        assert_valid_identifier("StateNode", st.name)
        if state_set.contains(st.name) {
          raise SchemaError::DuplicateName(
            kind="StateNode",
            name="\{owner}.\{st.name}",
          )
        }
        state_set[st.name] = true
      }
      if !state_set.contains(sm.initial_state) {
        raise SchemaError::UnknownReference(
          owner_kind="StateMachine",
          owner_name=owner,
          ref_kind="StateNode",
          ref_name=sm.initial_state,
        )
      }
      for tr in sm.transfers {
        if !state_set.contains(tr.current) {
          raise SchemaError::UnknownReference(
            owner_kind="StateTransfer",
            owner_name=owner,
            ref_kind="StateNode",
            ref_name=tr.current,
          )
        }
        if !state_set.contains(tr.next) {
          raise SchemaError::UnknownReference(
            owner_kind="StateTransfer",
            owner_name=owner,
            ref_kind="StateNode",
            ref_name=tr.next,
          )
        }
        if !is_known_record(tr.trigger_record, entity_map, relation_map) {
          raise SchemaError::UnknownReference(
            owner_kind="StateTransfer",
            owner_name=owner,
            ref_kind="Record",
            ref_name=tr.trigger_record,
          )
        }
        if !is_valid_dotted_path(tr.target_id_path) {
          raise SchemaError::InvalidComputation(
            owner~,
            detail="StateTransfer target_id_path '\{tr.target_id_path}' must be a valid dotted path",
          )
        }
        validate_mutation_event_keys(
          "StateTransfer",
          owner,
          tr.trigger_record,
          tr.trigger_mutation,
          tr.trigger_keys,
          entity_map,
          relation_map,
          entity_prop_maps,
          entity_rel_props,
          relation_prop_maps,
        )
        match tr.trigger_match {
          Some(expr) =>
            validate_record_match_exp(
              "StateTransfer",
              owner,
              tr.trigger_record,
              expr,
              entity_map,
              relation_map,
              entity_prop_maps,
              entity_rel_props,
              relation_prop_maps,
            )
          None => ()
        }
      }
    }
    RealTime(rt) => {
      if rt.callback_name.length() == 0 {
        raise SchemaError::InvalidComputation(
          owner~,
          detail="RealTime requires a non-empty callback_name",
        )
      }
      validate_data_deps(
        owner,
        rt.data_deps,
        entity_map,
        relation_map,
        entity_prop_maps,
        entity_rel_props,
        relation_prop_maps,
        dict_map,
      )
    }
    ScopedSequence(seq) => {
      assert_valid_identifier("ScopedSequence", seq.name)
      if seq.scope.length() == 0 {
        raise SchemaError::InvalidComputation(
          owner~,
          detail="ScopedSequence requires a non-empty scope",
        )
      }
      if seq.step <= 0L {
        raise SchemaError::InvalidComputation(
          owner~,
          detail="ScopedSequence step must be positive",
        )
      }
      let scope_names : Map[String, Bool] = Map([])
      for item in seq.scope {
        match item {
          ScalarScope(name~, scalar_type~, path~) => {
            assert_valid_identifier("ScopedSequenceScopeItem", name)
            validate_scalar_type("\{seq.name}.\{name}", scalar_type)
            if scope_names.contains(name) {
              raise SchemaError::DuplicateName(
                kind="ScopedSequenceScopeItem",
                name="\{seq.name}.\{name}",
              )
            }
            scope_names[name] = true
            if !is_valid_dotted_path(path) {
              raise SchemaError::InvalidComputation(
                owner~,
                detail="ScopedSequence scope path '\{path}' is invalid",
              )
            }
          }
          RefScope(name~, base_entity~, path~) => {
            assert_valid_identifier("ScopedSequenceScopeItem", name)
            if scope_names.contains(name) {
              raise SchemaError::DuplicateName(
                kind="ScopedSequenceScopeItem",
                name="\{seq.name}.\{name}",
              )
            }
            scope_names[name] = true
            if !entity_map.contains(base_entity) {
              raise SchemaError::UnknownReference(
                owner_kind="ScopedSequence",
                owner_name=owner,
                ref_kind="Entity",
                ref_name=base_entity,
              )
            }
            if !is_valid_dotted_path(path) {
              raise SchemaError::InvalidComputation(
                owner~,
                detail="ScopedSequence scope path '\{path}' is invalid",
              )
            }
          }
        }
      }
      match seq.match_exp {
        Some(expr) =>
          match owner_record {
            Some(rec) =>
              validate_record_match_exp(
                "ScopedSequence", owner, rec, expr, entity_map, relation_map, entity_prop_maps,
                entity_rel_props, relation_prop_maps,
              )
            None => validate_bool_exp_keys("ScopedSequence", owner, expr)
          }
        None => ()
      }
      match seq.initialize_from {
        None => ()
        Some(init) => {
          if !entity_map.contains(init.record_name) {
            raise SchemaError::UnknownReference(
              owner_kind="ScopedSequenceInitializer",
              owner_name=owner,
              ref_kind="Entity",
              ref_name=init.record_name,
            )
          }
          if !is_valid_dotted_path(init.value_path) {
            raise SchemaError::InvalidComputation(
              owner~,
              detail="ScopedSequence initializer value_path '\{init.value_path}' is invalid",
            )
          }
          match init.match_exp {
            Some(expr) =>
              validate_record_match_exp(
                "ScopedSequenceInitializer",
                owner,
                init.record_name,
                expr,
                entity_map,
                relation_map,
                entity_prop_maps,
                entity_rel_props,
                relation_prop_maps,
              )
            None => ()
          }
        }
      }
    }
    RealDictionary(dc) => {
      if !dict_map.contains(dc.dictionary_name) {
        raise SchemaError::UnknownReference(
          owner_kind="RealDictionaryComputation",
          owner_name=owner,
          ref_kind="RealDictionary",
          ref_name=dc.dictionary_name,
        )
      }
      validate_data_deps(
        owner,
        dc.data_deps,
        entity_map,
        relation_map,
        entity_prop_maps,
        entity_rel_props,
        relation_prop_maps,
        dict_map,
      )
    }
    Custom(cc) => {
      assert_valid_identifier("CustomComputation", cc.name)
      validate_data_deps(
        owner,
        cc.data_deps,
        entity_map,
        relation_map,
        entity_prop_maps,
        entity_rel_props,
        relation_prop_maps,
        dict_map,
      )
      validate_event_deps(
        owner,
        cc.event_deps,
        entity_map,
        relation_map,
        entity_prop_maps,
        entity_rel_props,
        relation_prop_maps,
        interaction_map,
      )
    }
    Min(m) => {
      if !is_known_record(m.record_name, entity_map, relation_map) {
        raise SchemaError::UnknownReference(
          owner_kind="Min",
          owner_name=owner,
          ref_kind="Record",
          ref_name=m.record_name,
        )
      }
      validate_relation_property_ref(
        "Min",
        owner,
        owner_record,
        m.property_name,
        entity_rel_props,
      )
      if !is_valid_dotted_path(m.value_field) {
        raise SchemaError::InvalidComputation(
          owner~,
          detail="Min requires a valid value_field path",
        )
      }
      match m.match_exp {
        Some(expr) =>
          validate_record_match_exp(
            "Min",
            owner,
            m.record_name,
            expr,
            entity_map,
            relation_map,
            entity_prop_maps,
            entity_rel_props,
            relation_prop_maps,
          )
        None => ()
      }
    }
    Max(m) => {
      if !is_known_record(m.record_name, entity_map, relation_map) {
        raise SchemaError::UnknownReference(
          owner_kind="Max",
          owner_name=owner,
          ref_kind="Record",
          ref_name=m.record_name,
        )
      }
      validate_relation_property_ref(
        "Max",
        owner,
        owner_record,
        m.property_name,
        entity_rel_props,
      )
      if !is_valid_dotted_path(m.value_field) {
        raise SchemaError::InvalidComputation(
          owner~,
          detail="Max requires a valid value_field path",
        )
      }
      match m.match_exp {
        Some(expr) =>
          validate_record_match_exp(
            "Max",
            owner,
            m.record_name,
            expr,
            entity_map,
            relation_map,
            entity_prop_maps,
            entity_rel_props,
            relation_prop_maps,
          )
        None => ()
      }
    }
    LatestBy(lb) => {
      if !is_known_record(lb.record_name, entity_map, relation_map) {
        raise SchemaError::UnknownReference(
          owner_kind="LatestBy",
          owner_name=owner,
          ref_kind="Record",
          ref_name=lb.record_name,
        )
      }
      validate_relation_property_ref(
        "LatestBy",
        owner,
        owner_record,
        lb.property_name,
        entity_rel_props,
      )
      if !is_valid_dotted_path(lb.order_field) ||
        !is_valid_dotted_path(lb.value_field) {
        raise SchemaError::InvalidComputation(
          owner~,
          detail="LatestBy requires valid order_field and value_field paths",
        )
      }
      match lb.match_exp {
        Some(expr) =>
          validate_record_match_exp(
            "LatestBy",
            owner,
            lb.record_name,
            expr,
            entity_map,
            relation_map,
            entity_prop_maps,
            entity_rel_props,
            relation_prop_maps,
          )
        None => ()
      }
    }
    Lookup(lk) => {
      if !is_known_record(lk.target_entity, entity_map, relation_map) {
        raise SchemaError::UnknownReference(
          owner_kind="Lookup",
          owner_name=owner,
          ref_kind="Record",
          ref_name=lk.target_entity,
        )
      }
      if !is_valid_identifier(lk.pointer_property) ||
        !is_valid_identifier(lk.target_key) {
        raise SchemaError::InvalidComputation(
          owner~,
          detail="Lookup requires valid pointer_property and target_key identifiers",
        )
      }
      if lk.projections.length() == 0 {
        raise SchemaError::InvalidComputation(
          owner~,
          detail="Lookup requires at least one projection field",
        )
      }
    }
    KeyedProjection(kp) => {
      if kp.sources.length() == 0 {
        raise SchemaError::InvalidComputation(
          owner~,
          detail="KeyedProjection requires at least one driving source",
        )
      }
      if kp.key_properties.length() == 0 {
        raise SchemaError::InvalidComputation(
          owner~,
          detail="KeyedProjection requires at least one natural key property",
        )
      }
      if kp.callback_name.length() == 0 {
        raise SchemaError::InvalidComputation(
          owner~,
          detail="KeyedProjection requires a non-empty callback_name",
        )
      }
      for src in kp.sources {
        if !is_known_record(src.record_name, entity_map, relation_map) {
          raise SchemaError::UnknownReference(
            owner_kind="KeyedProjection",
            owner_name=owner,
            ref_kind="Record",
            ref_name=src.record_name,
          )
        }
        match src.match_exp {
          Some(expr) =>
            validate_record_match_exp(
              "KeyedProjection",
              owner,
              src.record_name,
              expr,
              entity_map,
              relation_map,
              entity_prop_maps,
              entity_rel_props,
              relation_prop_maps,
            )
          None => ()
        }
      }
      validate_data_deps(
        owner,
        kp.data_deps,
        entity_map,
        relation_map,
        entity_prop_maps,
        entity_rel_props,
        relation_prop_maps,
        dict_map,
      )
    }
    RecordStateMachine(rsm) => {
      if !is_valid_identifier(rsm.state_property) {
        raise SchemaError::InvalidComputation(
          owner~,
          detail="RecordStateMachine requires a valid state_property identifier",
        )
      }
      if rsm.states.length() == 0 {
        raise SchemaError::InvalidComputation(
          owner~,
          detail="RecordStateMachine requires at least one state node",
        )
      }
      let state_names : Map[String, Bool] = Map([])
      for s in rsm.states {
        assert_valid_identifier("RecordStateNode", s.name)
        if state_names.contains(s.name) {
          raise SchemaError::DuplicateName(
            kind="RecordStateNode",
            name="\{owner}.\{s.name}",
          )
        }
        state_names[s.name] = true
      }
      if !state_names.contains(rsm.initial_state) {
        raise SchemaError::InvalidComputation(
          owner~,
          detail="RecordStateMachine initial_state '\{rsm.initial_state}' is not declared in states",
        )
      }
      for rule in rsm.initial_state_rules {
        let (rule_expr, rule_state) = rule
        if !state_names.contains(rule_state) {
          raise SchemaError::InvalidComputation(
            owner~,
            detail="RecordStateMachine initial_state_rules references undeclared state '\{rule_state}'",
          )
        }
        if bool_exp_contains_hierarchy_match(rule_expr) {
          raise SchemaError::InvalidComputation(
            owner~,
            detail="RecordStateMachine initial_state_rules does not allow HierarchyMatch",
          )
        }
        if bool_exp_contains_exists(rule_expr) {
          raise SchemaError::InvalidComputation(
            owner~,
            detail="RecordStateMachine initial_state_rules does not allow Exists/NotExists",
          )
        }
        validate_bool_exp_keys(
          "RecordStateMachine.initial_state_rules", owner, rule_expr,
        )
      }
      for tr in rsm.transfers {
        let sources = tr.source_states()
        if sources.length() == 0 {
          raise SchemaError::InvalidComputation(
            owner~,
            detail="RecordStateMachine transfer requires at least one source state",
          )
        }
        for st in tr.from_states {
          if !state_names.contains(st) {
            raise SchemaError::InvalidComputation(
              owner~,
              detail="RecordStateMachine transfer from_states references undeclared state '\{st}'",
            )
          }
        }
        if tr.current.length() > 0 && !state_names.contains(tr.current) {
          raise SchemaError::InvalidComputation(
            owner~,
            detail="RecordStateMachine transfer references undeclared state ('\{tr.current}' -> '\{tr.next}')",
          )
        }
        if !state_names.contains(tr.next) {
          raise SchemaError::InvalidComputation(
            owner~,
            detail="RecordStateMachine transfer references undeclared state ('\{tr.current}' -> '\{tr.next}')",
          )
        }
        match tr.host_match {
          Some(hm) => {
            if bool_exp_contains_hierarchy_match(hm) {
              raise SchemaError::InvalidComputation(
                owner~,
                detail="RecordStateTransfer host_match does not allow HierarchyMatch",
              )
            }
            if bool_exp_contains_exists(hm) {
              raise SchemaError::InvalidComputation(
                owner~,
                detail="RecordStateTransfer host_match does not allow Exists/NotExists",
              )
            }
            validate_bool_exp_keys("RecordStateTransfer.host_match", owner, hm)
          }
          None => ()
        }
        if !is_known_record(tr.trigger_record, entity_map, relation_map) {
          raise SchemaError::UnknownReference(
            owner_kind="RecordStateMachine",
            owner_name=owner,
            ref_kind="Record",
            ref_name=tr.trigger_record,
          )
        }
      }
    }
  }
}

///|
fn resolve_entity_base_name_for_fk(
  entity_name : String,
  entity_map : Map[String, Entity],
) -> String {
  let visited : Map[String, Bool] = Map([])
  let mut cur = entity_name
  while !visited.contains(cur) {
    visited[cur] = true
    match entity_map.get(cur) {
      Some(e) =>
        match e.filtered {
          Some(f) => cur = f.base_entity
          None => return cur
        }
      None => return cur
    }
  }
  cur
}

///|
fn merged_entity_contains_member(
  merged_name : String,
  target_base : String,
  entity_map : Map[String, Entity],
  visited : Map[String, Bool],
) -> Bool {
  if visited.contains(merged_name) {
    return false
  }
  visited[merged_name] = true
  match entity_map.get(merged_name) {
    Some(e) =>
      match e.merged {
        Some(m) => {
          for inp in m.input_entities {
            let inp_base = resolve_entity_base_name_for_fk(inp, entity_map)
            if inp == target_base ||
              inp_base == target_base ||
              merged_entity_contains_member(
                inp, target_base, entity_map, visited,
              ) {
              return true
            }
          }
          false
        }
        None => false
      }
    None => false
  }
}

///|
fn collect_entity_scalar_and_inline_fk_fields(
  entity_name : String,
  entity_map : Map[String, Entity],
  relation_map : Map[String, Relation],
  entity_prop_maps : Map[String, Map[String, Property]],
  visited : Map[String, Bool],
  out : Map[String, Bool],
) -> Unit {
  if visited.contains(entity_name) {
    return
  }
  visited[entity_name] = true
  match entity_prop_maps.get(entity_name) {
    Some(pm) => pm.each(fn(k, _v) { out[k] = true })
    None => ()
  }
  let target_base = resolve_entity_base_name_for_fk(entity_name, entity_map)
  relation_map.each(fn(_rname, r) {
    if r.filtered is None && r.merged is None {
      let use_join_table = r.cardinality == Cardinality::ManyToMany ||
        r.properties.length() > 0
      if !use_join_table {
        let (raw_host, fk_prop) = match r.cardinality {
          ManyToOne | OneToOne => (r.source, r.source_property)
          OneToMany => (r.target, r.target_property)
          ManyToMany => (r.source, r.source_property)
        }
        let host_base = resolve_entity_base_name_for_fk(raw_host, entity_map)
        let mvis : Map[String, Bool] = Map([])
        if raw_host == entity_name ||
          host_base == target_base ||
          merged_entity_contains_member(
            host_base, target_base, entity_map, mvis,
          ) {
          out[fk_prop] = true
        }
      }
    }
  })
  match entity_map.get(entity_name) {
    Some(e) => {
      match e.filtered {
        Some(f) =>
          collect_entity_scalar_and_inline_fk_fields(
            f.base_entity,
            entity_map,
            relation_map,
            entity_prop_maps,
            visited,
            out,
          )
        None => ()
      }
      match e.merged {
        Some(m) => {
          for cp in m.common_properties {
            out[cp.name] = true
          }
          for inp in m.input_entities {
            collect_entity_scalar_and_inline_fk_fields(
              inp, entity_map, relation_map, entity_prop_maps, visited, out,
            )
          }
        }
        None => ()
      }
    }
    None => ()
  }
}

///|
fn validate_admission_snapshot(
  owner_kind : String,
  owner_name : String,
  snap : AdmissionSnapshot?,
  entity_map : Map[String, Entity],
  relation_map : Map[String, Relation],
  entity_prop_maps : Map[String, Map[String, Property]],
  entity_rel_props : Map[String, Map[String, String]],
  relation_prop_maps : Map[String, Map[String, Property]],
) -> Unit raise SchemaError {
  match snap {
    None => ()
    Some(s) =>
      for lock_mode in s.locks {
        match lock_mode {
          RecordLock(record_name~, id_path~, ..) => {
            if !is_known_record(record_name, entity_map, relation_map) {
              raise SchemaError::UnknownReference(
                owner_kind~,
                owner_name~,
                ref_kind="Record",
                ref_name=record_name,
              )
            }
            if !is_valid_dotted_path(id_path) {
              raise SchemaError::InvalidInteraction(
                interaction=owner_name,
                detail="RecordLock id_path '\{id_path}' must be a valid dotted path",
              )
            }
          }
          MatchLock(record_name~, match_exp~, ..) => {
            if !is_known_record(record_name, entity_map, relation_map) {
              raise SchemaError::UnknownReference(
                owner_kind~,
                owner_name~,
                ref_kind="Record",
                ref_name=record_name,
              )
            }
            validate_record_match_exp(
              owner_kind, owner_name, record_name, match_exp, entity_map, relation_map,
              entity_prop_maps, entity_rel_props, relation_prop_maps,
            )
          }
          AdmissionLockMode::HierarchyLock(
            record_name~,
            parent_key~,
            root_id_path~,
            direction~,
            include_self~,
            max_depth~,
            ..
          ) => {
            if !is_known_record(record_name, entity_map, relation_map) {
              raise SchemaError::UnknownReference(
                owner_kind~,
                owner_name~,
                ref_kind="Record",
                ref_name=record_name,
              )
            }
            if !is_valid_dotted_path(root_id_path) {
              raise SchemaError::InvalidInteraction(
                interaction=owner_name,
                detail="HierarchyLock root_id_path '\{root_id_path}' must be a valid dotted path",
              )
            }
            if max_depth <= 0 {
              raise SchemaError::InvalidInteraction(
                interaction=owner_name,
                detail="HierarchyLock max_depth must be positive on '\{record_name}'",
              )
            }
            validate_record_match_exp(
              owner_kind,
              owner_name,
              record_name,
              BoolExp::HierarchyMatch(
                parent_key~,
                root_id=JsonLiteral::new("__placeholder__"),
                direction~,
                include_self~,
                max_depth~,
              ),
              entity_map,
              relation_map,
              entity_prop_maps,
              entity_rel_props,
              relation_prop_maps,
            )
          }
          AdmissionLockMode::RelatedRecordLock(
            child_record_name~,
            child_id_path~,
            foreign_key_field~,
            parent_record_name~,
            ..
          ) => {
            if !entity_map.contains(child_record_name) {
              raise SchemaError::UnknownReference(
                owner_kind~,
                owner_name~,
                ref_kind="Entity",
                ref_name=child_record_name,
              )
            }
            if !entity_map.contains(parent_record_name) {
              raise SchemaError::UnknownReference(
                owner_kind~,
                owner_name~,
                ref_kind="Entity",
                ref_name=parent_record_name,
              )
            }
            if !is_valid_dotted_path(child_id_path) {
              raise SchemaError::InvalidInteraction(
                interaction=owner_name,
                detail="RelatedRecordLock child_id_path '\{child_id_path}' must be a valid dotted path",
              )
            }
            if !is_valid_identifier(foreign_key_field) {
              raise SchemaError::InvalidInteraction(
                interaction=owner_name,
                detail="RelatedRecordLock foreign_key_field '\{foreign_key_field}' must be a valid identifier",
              )
            }
            let valid_fk_fields : Map[String, Bool] = Map([])
            let visited_fk : Map[String, Bool] = Map([])
            collect_entity_scalar_and_inline_fk_fields(
              child_record_name, entity_map, relation_map, entity_prop_maps, visited_fk,
              valid_fk_fields,
            )
            if !valid_fk_fields.contains(foreign_key_field) {
              raise SchemaError::UnknownReference(
                owner_kind~,
                owner_name~,
                ref_kind="Property",
                ref_name="\{child_record_name}.\{foreign_key_field}",
              )
            }
          }
        }
      }
  }
}

///|
fn validate_condition_predicate_supported(
  interaction_name : String,
  cond_name : String,
  expr : BoolExp,
) -> Unit raise SchemaError {
  match expr {
    True | False | Atom(_) | FieldRef(..) => ()
    And(_, _) | Or(_, _) =>
      for term in expr.terms() {
        validate_condition_predicate_supported(
          interaction_name, cond_name, term,
        )
      }
    Not(inner) =>
      validate_condition_predicate_supported(interaction_name, cond_name, inner)
    Exists(..) =>
      raise SchemaError::InvalidInteraction(
        interaction=interaction_name,
        detail="Condition '\{cond_name}' predicate does not support BoolExp::Exists (payload-only evaluation); use DataPolicy.match_exp, AdmissionLockMode::MatchLock, Condition::record_guard, or Condition.handler_name instead",
      )
    NotExists(..) =>
      raise SchemaError::InvalidInteraction(
        interaction=interaction_name,
        detail="Condition '\{cond_name}' predicate does not support BoolExp::NotExists (payload-only evaluation); use DataPolicy.match_exp, AdmissionLockMode::MatchLock, Condition::record_guard, or Condition.handler_name instead",
      )
    HierarchyMatch(..) =>
      raise SchemaError::InvalidInteraction(
        interaction=interaction_name,
        detail="Condition '\{cond_name}' predicate does not support BoolExp::HierarchyMatch (payload-only evaluation); use DataPolicy.match_exp, AdmissionLockMode::HierarchyLock, Condition::record_guard, or Condition.handler_name instead",
      )
  }
}

///|
fn record_lock_covers_guard(
  snap_opt : AdmissionSnapshot?,
  rg : RecordGuardSpec,
) -> Bool {
  match snap_opt {
    None => false
    Some(snap) => {
      for lock in snap.locks {
        match lock {
          AdmissionLockMode::RecordLock(
            record_name~,
            id_path~,
            attribute_query~,
          ) =>
            if record_name == rg.record_name && id_path == rg.id_path {
              match rg.owner_field {
                None => return true
                Some(f) => {
                  if attribute_query.length() == 0 {
                    return true
                  }
                  for attr in attribute_query {
                    if attr == "*" || attr.has_suffix(".*") || attr == f {
                      return true
                    }
                  }
                }
              }
            }
          _ => ()
        }
      }
      false
    }
  }
}

///|
fn validate_record_guard(
  interaction_name : String,
  cond_name : String,
  rg : RecordGuardSpec,
  cond_snapshot : AdmissionSnapshot?,
  interaction_snapshot : AdmissionSnapshot?,
  entity_map : Map[String, Entity],
  relation_map : Map[String, Relation],
  entity_prop_maps : Map[String, Map[String, Property]],
) -> Unit raise SchemaError {
  if !entity_map.contains(rg.record_name) {
    raise SchemaError::UnknownReference(
      owner_kind="Condition",
      owner_name="\{interaction_name}.\{cond_name}",
      ref_kind="Entity",
      ref_name=rg.record_name,
    )
  }
  if !rg.id_path.has_prefix("payload.") ||
    rg.id_path.length() <= 8 ||
    !is_valid_dotted_path(rg.id_path) {
    raise SchemaError::InvalidInteraction(
      interaction=interaction_name,
      detail="Condition '\{cond_name}' record_guard id_path '\{rg.id_path}' must be a non-empty valid 'payload.<field>' dotted path",
    )
  }
  if rg.not_found_code is None && rg.owner_field is None {
    raise SchemaError::InvalidInteraction(
      interaction=interaction_name,
      detail="Condition '\{cond_name}' record_guard must configure at least one of not_found_code or owner_field",
    )
  }
  match rg.not_found_code {
    Some(nfc) if nfc.length() == 0 =>
      raise SchemaError::InvalidInteraction(
        interaction=interaction_name,
        detail="Condition '\{cond_name}' record_guard not_found_code must be non-empty",
      )
    _ => ()
  }
  match rg.owner_field {
    Some(owner_col) => {
      let valid_fields : Map[String, Bool] = Map([])
      valid_fields["id"] = true
      let visited : Map[String, Bool] = Map([])
      collect_entity_scalar_and_inline_fk_fields(
        rg.record_name,
        entity_map,
        relation_map,
        entity_prop_maps,
        visited,
        valid_fields,
      )
      if !valid_fields.contains(owner_col) {
        raise SchemaError::UnknownReference(
          owner_kind="Condition",
          owner_name="\{interaction_name}.\{cond_name}",
          ref_kind="Property",
          ref_name="\{rg.record_name}.\{owner_col}",
        )
      }
      match rg.forbidden_code {
        Some(fc) if fc.length() > 0 => ()
        _ =>
          raise SchemaError::InvalidInteraction(
            interaction=interaction_name,
            detail="Condition '\{cond_name}' record_guard with owner_field '\{owner_col}' must configure a non-empty forbidden_code",
          )
      }
    }
    None => ()
  }
  let covered = record_lock_covers_guard(cond_snapshot, rg) ||
    record_lock_covers_guard(interaction_snapshot, rg)
  if !covered {
    raise SchemaError::InvalidInteraction(
      interaction=interaction_name,
      detail="Condition '\{cond_name}' record_guard on '\{rg.record_name}' (id_path='\{rg.id_path}') requires a covering AdmissionLockMode::RecordLock in Condition.admission_snapshot or Interaction.admission_snapshot",
    )
  }
}

///|
fn validate_conditions(
  interaction_name : String,
  conds : Conditions,
  interaction_admission_snapshot : AdmissionSnapshot?,
  entity_map : Map[String, Entity],
  relation_map : Map[String, Relation],
  entity_prop_maps : Map[String, Map[String, Property]],
  entity_rel_props : Map[String, Map[String, String]],
  relation_prop_maps : Map[String, Map[String, Property]],
) -> Unit raise SchemaError {
  match conds {
    Single(c) => {
      assert_valid_identifier("Condition", c.name)
      if c.predicate is None && c.handler_name is None && c.record_guard is None {
        raise SchemaError::InvalidInteraction(
          interaction=interaction_name,
          detail="Condition '\{c.name}' must declare at least a predicate, handler_name, or record_guard",
        )
      }
      match c.predicate {
        Some(expr) => {
          validate_condition_predicate_supported(interaction_name, c.name, expr)
          validate_bool_exp_keys(
            "Condition",
            "\{interaction_name}.\{c.name}",
            expr,
          )
        }
        None => ()
      }
      match c.record_guard {
        Some(rg) =>
          validate_record_guard(
            interaction_name,
            c.name,
            rg,
            c.admission_snapshot,
            interaction_admission_snapshot,
            entity_map,
            relation_map,
            entity_prop_maps,
          )
        None => ()
      }
      validate_admission_snapshot(
        "Condition",
        "\{interaction_name}.\{c.name}",
        c.admission_snapshot,
        entity_map,
        relation_map,
        entity_prop_maps,
        entity_rel_props,
        relation_prop_maps,
      )
    }
    And(_, _) | Or(_, _) =>
      for term in conds.terms() {
        validate_conditions(
          interaction_name, term, interaction_admission_snapshot, entity_map, relation_map,
          entity_prop_maps, entity_rel_props, relation_prop_maps,
        )
      }
    Not(inner) =>
      validate_conditions(
        interaction_name, inner, interaction_admission_snapshot, entity_map, relation_map,
        entity_prop_maps, entity_rel_props, relation_prop_maps,
      )
  }
}

///|
priv struct SchemaIndex {
  entity_map : Map[String, Entity]
  entity_prop_maps : Map[String, Map[String, Property]]
  entity_top_merged : Map[String, String]
  relation_map : Map[String, Relation]
  relation_prop_maps : Map[String, Map[String, Property]]
  /// The relations that each entity has, those of what it is a part of included.
  entity_rel_props : Map[String, Map[String, String]]
  entity_tables : RecordTables
  relation_tables : RecordTables
  dict_map : Map[String, RealDictionary]
  event_source_map : Map[String, EventSource]
  interaction_map : Map[String, Interaction]
}

///|
/// Refuses a relation that is known on an entity by a name that another relation,
/// or a property, has in the same table. A path is resolved by the table, so it
/// would lead by one of the two for all rows, and a foreign key would be the
/// column of both.
fn validate_names_of_tables(
  schema : Schema,
  wholes : Map[String, Array[String]],
) -> Unit raise SchemaError {
  let roots = record_roots(schema.entities.iter().map(e => e.name), wholes)
  let taken : Map[String, Map[String, (String, String?)]] = Map([])
  for entity in schema.entities {
    let names = taken.get_or_init(roots[entity.name], () => Map([]))
    for property in entity.declared_properties() {
      names[property.name] = (entity.name, None)
    }
  }
  for relation in schema.relations {
    let source = (relation.source, relation.source_property)
    let target = (relation.target, relation.target_property)
    for end in (if source == target { [source] } else { [source, target] }) {
      let (entity, name) = end
      let names = taken.get_or_init(roots[entity], () => Map([]))
      if names.get(name) is Some((other, of_relation)) {
        let own = "ive each a name of its own"
        let (what, advice) = match of_relation {
          None => ("a property", "G" + own)
          Some(first) => {
            // The nearest record that has the rows of both
            let of_other = record_and_wholes(other, wholes)
            let both = record_and_wholes(entity, wholes)
              .iter()
              .find_first(whole => of_other.contains(whole))
              .unwrap_or(roots[entity])
            (
              "an end of the relation '\{first}'",
              if entity == other {
                "G" + own
              } else {
                "If they mean the same relation, declare it once, on '\{both}', and both have it; else g" +
                own
              },
            )
          }
        }
        raise ConflictingDeclaration(
          kind="Relation",
          name=relation.name,
          detail="'\{entity}.\{name}' has the name of '\{other}.\{name}', \{what}, and their rows are in one table. \{advice}",
        )
      }
      names[name] = (entity, Some(relation.name))
    }
  }
}

///|
/// Where `relation` leads from `record`, which has it as `property`.
fn SchemaIndex::other_end(
  self : SchemaIndex,
  relation : Relation,
  record : String,
  property : String,
) -> String? {
  let same = record_and_wholes(record, self.entity_tables.wholes)
  if relation.source_property == property && same.contains(relation.source) {
    Some(relation.target)
  } else if relation.target_property == property &&
    same.contains(relation.target) {
    Some(relation.source)
  } else {
    None
  }
}

///|
fn validate_schema_base(schema : Schema) -> SchemaIndex raise SchemaError {
  // 1. Validate schema-level custom property type registry (idempotent merge on structural equality)
  let custom_types : Map[String, CustomPropertyTypeDesc] = Map([])
  for ct in schema.custom_property_types {
    validate_custom_property_type(ct.name, ct)
    match custom_types.get(ct.name) {
      Some(existing) =>
        if existing != ct {
          raise SchemaError::ConflictingDeclaration(
            kind="CustomPropertyType",
            name=ct.name,
            detail="conflicting custom property type declarations for '\{ct.name}' (sqlite_type/postgres_type/args differ)",
          )
        }
      None => custom_types[ct.name] = ct
    }
  }

  // 2. Index and validate entities
  let entity_map : Map[String, Entity] = Map([])
  let entity_prop_maps : Map[String, Map[String, Property]] = Map([])
  for e in schema.entities {
    assert_valid_identifier("Entity", e.name)
    if entity_map.contains(e.name) {
      raise SchemaError::DuplicateName(kind="Entity", name=e.name)
    }
    if e.filtered is Some(_) && e.merged is Some(_) {
      raise SchemaError::ConflictingDeclaration(
        kind="Entity",
        name=e.name,
        detail="entity cannot declare both filtered and merged specifications",
      )
    }
    if e.computation is Some(_) &&
      (e.filtered is Some(_) || e.merged is Some(_)) {
      raise SchemaError::ConflictingDeclaration(
        kind="Entity",
        name=e.name,
        detail="entity cannot declare both computation and filtered/merged specifications",
      )
    }
    let prop_map = validate_properties(
      "Entity",
      e.name,
      e.properties,
      false,
      custom_types,
    )
    let _ = validate_unique_constraints(e.name, e.constraints, prop_map)
    let nn_names : Map[String, Bool] = Map([])
    for nn in e.non_null_constraints {
      assert_valid_identifier("NonNullConstraint", nn.name)
      if nn_names.contains(nn.name) {
        raise SchemaError::DuplicateName(
          kind="NonNullConstraint",
          name="\{e.name}.\{nn.name}",
        )
      }
      nn_names[nn.name] = true
      if !prop_map.contains(nn.property) {
        raise SchemaError::UnknownReference(
          owner_kind="NonNullConstraint",
          owner_name="\{e.name}.\{nn.name}",
          ref_kind="Property",
          ref_name=nn.property,
        )
      }
    }
    validate_entity_identity(e, prop_map)
    validate_entity_retention(e, prop_map)
    entity_map[e.name] = e
    entity_prop_maps[e.name] = prop_map
  }

  // 2b. Cross-entity filtered / merged reference validation
  for e in schema.entities {
    match e.filtered {
      None => ()
      Some(f) => {
        if f.base_entity == e.name {
          raise SchemaError::ConflictingDeclaration(
            kind="FilteredEntity",
            name=e.name,
            detail="filtered entity cannot reference itself as base_entity",
          )
        }
        if !entity_map.contains(f.base_entity) {
          raise SchemaError::UnknownReference(
            owner_kind="FilteredEntity",
            owner_name=e.name,
            ref_kind="Entity",
            ref_name=f.base_entity,
          )
        }
        let visiting : Map[String, Bool] = Map([])
        visiting[e.name] = true
        let mut cur_base = f.base_entity
        for ;; {
          if visiting.contains(cur_base) {
            raise SchemaError::ConflictingDeclaration(
              kind="FilteredEntity",
              name=e.name,
              detail="cyclic base_entity reference chain detected for filtered entity '\{e.name}'",
            )
          }
          visiting[cur_base] = true
          match entity_map.get(cur_base) {
            Some(base_ent) =>
              match base_ent.filtered {
                Some(bf) => cur_base = bf.base_entity
                None => break
              }
            None => break
          }
        }
        validate_bool_exp_keys("FilteredEntity", e.name, f.match_exp)
      }
    }
    match e.merged {
      None => ()
      Some(m) => {
        if m.input_entities.length() == 0 {
          raise SchemaError::ConflictingDeclaration(
            kind="MergedEntity",
            name=e.name,
            detail="merged entity must declare at least one input entity",
          )
        }
        let seen_inputs : Map[String, Bool] = Map([])
        for inp in m.input_entities {
          if inp == e.name {
            raise SchemaError::ConflictingDeclaration(
              kind="MergedEntity",
              name=e.name,
              detail="merged entity cannot include itself in input_entities",
            )
          }
          if seen_inputs.contains(inp) {
            raise SchemaError::DuplicateName(
              kind="MergedEntityInput",
              name="\{e.name}.\{inp}",
            )
          }
          seen_inputs[inp] = true
          if !entity_map.contains(inp) {
            raise SchemaError::UnknownReference(
              owner_kind="MergedEntity",
              owner_name=e.name,
              ref_kind="Entity",
              ref_name=inp,
            )
          }
        }
        let _ = validate_properties(
          "MergedEntity",
          e.name,
          m.common_properties,
          false,
          custom_types,
        )
      }
    }
  }

  // 2c. Validate cycles, property type/collection compatibility, discriminator collisions,
  // and single-table-inheritance top-level merge ownership across all MergedEntity trees.
  let merged_entity_parents : Map[String, Array[String]] = Map([])
  for e in schema.entities {
    if e.filtered is Some(_) || e.merged is Some(_) {
      check_entity_derivation_cycle(e.name, e.name, entity_map, Map([]))
    }
    match e.merged {
      None => ()
      Some(m) => {
        let merged_props : Map[String, Property] = Map([])
        for cp in m.common_properties {
          merge_compatible_property_entry(
            "MergedEntity",
            e.name,
            e.name,
            cp,
            merged_props,
          )
        }
        for p in e.properties {
          merge_compatible_property_entry(
            "MergedEntity",
            e.name,
            e.name,
            p,
            merged_props,
          )
        }
        let visited_props : Map[String, Bool] = Map([])
        visited_props[e.name] = true
        for inp in m.input_entities {
          collect_merged_entity_properties_checked(
            e.name,
            inp,
            entity_map,
            visited_props,
            merged_props,
          )
          // Track which MergedEntities reference another MergedEntity (via direct or filtered input)
          let mut root = inp
          for ;; {
            match entity_map.get(root) {
              Some(re) =>
                match re.filtered {
                  Some(f) => root = f.base_entity
                  None => break
                }
              None => break
            }
          }
          match merged_entity_parents.get(root) {
            Some(arr) => if !arr.contains(e.name) { arr.push(e.name) }
            None => merged_entity_parents[root] = [e.name]
          }
        }
      }
    }
  }
  let entity_top_merged : Map[String, String] = Map([])
  for e in schema.entities {
    match e.merged {
      None => ()
      Some(_) => {
        let roots : Array[String] = []
        collect_concrete_entity_roots(e.name, entity_map, Map([]), roots)
        for rname in roots {
          match entity_map.get(rname) {
            Some(rent) if rent.identity is Some(_) =>
              raise SchemaError::InvalidIdentity(
                entity=rname,
                detail="entity '\{rname}' declaring identity cannot share a physical table via MergedEntity '\{e.name}'",
              )
            _ => ()
          }
        }
        let is_top = match merged_entity_parents.get(e.name) {
          Some(ps) => ps.length() == 0
          None => true
        }
        if is_top {
          entity_top_merged[e.name] = e.name
          for rname in roots {
            match entity_top_merged.get(rname) {
              Some(other_top) if other_top != e.name =>
                raise SchemaError::ConflictingDeclaration(
                  kind="MergedEntity",
                  name=e.name,
                  detail="entity '\{rname}' cannot belong to two unrelated top-level merged entities ('\{other_top}' and '\{e.name}')",
                )
              _ => entity_top_merged[rname] = e.name
            }
          }
        }
      }
    }
  }
  for e in schema.entities {
    if !entity_top_merged.contains(e.name) {
      let mut cur = e.name
      for ;; {
        match entity_top_merged.get(cur) {
          Some(top) => {
            entity_top_merged[e.name] = top
            break
          }
          None =>
            match entity_map.get(cur) {
              Some(ce) =>
                match ce.filtered {
                  Some(f) => cur = f.base_entity
                  None => break
                }
              None => break
            }
        }
      }
    }
  }

  // 3. Index and validate relations
  let relation_map : Map[String, Relation] = Map([])
  let relation_prop_maps : Map[String, Map[String, Property]] = Map([])
  let entity_rel_props : Map[String, Map[String, String]] = Map([])
  for r in schema.relations {
    assert_valid_identifier("Relation", r.name)
    if entity_map.contains(r.name) || relation_map.contains(r.name) {
      raise SchemaError::DuplicateName(kind="Relation", name=r.name)
    }
    if r.filtered is Some(_) && r.merged is Some(_) {
      raise SchemaError::ConflictingDeclaration(
        kind="Relation",
        name=r.name,
        detail="relation cannot declare both filtered and merged specifications",
      )
    }
    if r.computation is Some(_) &&
      (r.filtered is Some(_) || r.merged is Some(_)) {
      raise SchemaError::ConflictingDeclaration(
        kind="Relation",
        name=r.name,
        detail="relation cannot declare both computation and filtered/merged specifications",
      )
    }
    for
      end in [
        ("RelationSourceProperty", "source_property", r.source_property),
        ("RelationTargetProperty", "target_property", r.target_property),
      ] {
      let (kind, end, property) = end
      assert_valid_identifier(kind, property)
      if property == "link" {
        raise SchemaError::InvalidIdentifier(
          kind~,
          name=property,
          detail="the \{end} of the relation '\{r.name}' cannot be 'link': where a record is reached along a relation, 'link' is that relation with its columns. Give this end another name",
        )
      }
    }
    let is_self_same_prop = r.source == r.target &&
      r.source_property == r.target_property
    if r.is_symmetric && !is_self_same_prop {
      raise SchemaError::InvalidCardinality(
        relation=r.name,
        detail="symmetric relation requires source == target and source_property == target_property",
      )
    }
    if (r.is_symmetric || is_self_same_prop) &&
      r.cardinality != Cardinality::ManyToMany {
      raise SchemaError::InvalidCardinality(
        relation=r.name,
        detail="symmetric relation is only supported for ManyToMany cardinality",
      )
    }
    if r.is_target_reliance && !r.cardinality.source_is_one() {
      raise SchemaError::InvalidCardinality(
        relation=r.name,
        detail="is_target_reliance requires source cardinality 1 (OneToOne or OneToMany)",
      )
    }
    let rel_prop_map = validate_properties(
      "Relation",
      r.name,
      r.properties,
      true,
      custom_types,
    )
    let _ = validate_unique_constraints(r.name, r.constraints, rel_prop_map)
    relation_map[r.name] = r
    relation_prop_maps[r.name] = rel_prop_map
  }

  // 3b. Validate relation endpoint references, property collisions, filtered/merged relations
  for r in schema.relations {
    validate_relation_end(r.name, "source", r.source, entity_map, relation_map)
    validate_relation_end(r.name, "target", r.target, entity_map, relation_map)
    // Check collision with scalar properties on source / target entities
    match entity_prop_maps.get(r.source) {
      Some(pm) if pm.contains(r.source_property) =>
        raise SchemaError::ConflictingDeclaration(
          kind="Relation",
          name=r.name,
          detail="source_property '\{r.source_property}' collides with scalar property on '\{r.source}'",
        )
      _ => ()
    }
    match entity_prop_maps.get(r.target) {
      Some(pm) if pm.contains(r.target_property) =>
        raise SchemaError::ConflictingDeclaration(
          kind="Relation",
          name=r.name,
          detail="target_property '\{r.target_property}' collides with scalar property on '\{r.target}'",
        )
      _ => ()
    }
    // Check relation property name uniqueness per endpoint entity
    let src_map = match entity_rel_props.get(r.source) {
      Some(m) => m
      None => {
        let m : Map[String, String] = Map([])
        entity_rel_props[r.source] = m
        m
      }
    }
    if src_map.contains(r.source_property) {
      raise SchemaError::DuplicateName(
        kind="RelationProperty",
        name="\{r.source}.\{r.source_property}",
      )
    }
    src_map[r.source_property] = r.name

    let is_self_same_prop = r.source == r.target &&
      r.source_property == r.target_property
    if !is_self_same_prop {
      let tgt_map = match entity_rel_props.get(r.target) {
        Some(m) => m
        None => {
          let m : Map[String, String] = Map([])
          entity_rel_props[r.target] = m
          m
        }
      }
      if tgt_map.contains(r.target_property) {
        raise SchemaError::DuplicateName(
          kind="RelationProperty",
          name="\{r.target}.\{r.target_property}",
        )
      }
      tgt_map[r.target_property] = r.name
    }

    match r.filtered {
      None => ()
      Some(f) => {
        if f.base_relation == r.name {
          raise SchemaError::ConflictingDeclaration(
            kind="FilteredRelation",
            name=r.name,
            detail="filtered relation cannot reference itself as base_relation",
          )
        }
        match relation_map.get(f.base_relation) {
          None =>
            raise SchemaError::UnknownReference(
              owner_kind="FilteredRelation",
              owner_name=r.name,
              ref_kind="Relation",
              ref_name=f.base_relation,
            )
          Some(base_rel) =>
            if base_rel.source != r.source ||
              base_rel.target != r.target ||
              base_rel.cardinality != r.cardinality {
              raise SchemaError::ConflictingDeclaration(
                kind="FilteredRelation",
                name=r.name,
                detail="filtered relation must match source, target, and cardinality of base_relation '\{f.base_relation}'",
              )
            }
        }
        let visiting : Map[String, Bool] = Map([])
        visiting[r.name] = true
        let mut cur_base = f.base_relation
        for ;; {
          if visiting.contains(cur_base) {
            raise SchemaError::ConflictingDeclaration(
              kind="FilteredRelation",
              name=r.name,
              detail="cyclic base_relation reference chain detected for filtered relation '\{r.name}'",
            )
          }
          visiting[cur_base] = true
          match relation_map.get(cur_base) {
            Some(base_rel) =>
              match base_rel.filtered {
                Some(bf) => cur_base = bf.base_relation
                None => break
              }
            None => break
          }
        }
        if bool_exp_contains_exists(f.match_exp) {
          raise SchemaError::ConflictingDeclaration(
            kind="FilteredRelation",
            name=r.name,
            detail="FilteredRelation match_exp does not allow Exists/NotExists",
          )
        }
        validate_record_match_exp(
          "FilteredRelation",
          r.name,
          f.base_relation,
          f.match_exp,
          entity_map,
          relation_map,
          entity_prop_maps,
          entity_rel_props,
          relation_prop_maps,
        )
      }
    }

    match r.merged {
      None => ()
      Some(m) => {
        if m.input_relations.length() == 0 {
          raise SchemaError::ConflictingDeclaration(
            kind="MergedRelation",
            name=r.name,
            detail="merged relation must declare at least one input relation",
          )
        }
        let seen_inputs : Map[String, Bool] = Map([])
        for inp in m.input_relations {
          if inp == r.name {
            raise SchemaError::ConflictingDeclaration(
              kind="MergedRelation",
              name=r.name,
              detail="merged relation cannot include itself in input_relations",
            )
          }
          if seen_inputs.contains(inp) {
            raise SchemaError::DuplicateName(
              kind="MergedRelationInput",
              name="\{r.name}.\{inp}",
            )
          }
          seen_inputs[inp] = true
          match relation_map.get(inp) {
            None =>
              raise SchemaError::UnknownReference(
                owner_kind="MergedRelation",
                owner_name=r.name,
                ref_kind="Relation",
                ref_name=inp,
              )
            Some(inp_rel) => {
              if !entity_is_compatible_with_endpoint(
                  inp_rel.source,
                  r.source,
                  entity_map,
                  entity_top_merged,
                ) ||
                !entity_is_compatible_with_endpoint(
                  inp_rel.target,
                  r.target,
                  entity_map,
                  entity_top_merged,
                ) ||
                inp_rel.cardinality != r.cardinality ||
                inp_rel.is_symmetric != r.is_symmetric {
                raise SchemaError::ConflictingDeclaration(
                  kind="MergedRelation",
                  name=r.name,
                  detail="merged relation input '\{inp}' must share compatible source, target, cardinality, and symmetry",
                )
              }
              if r.is_target_reliance && !inp_rel.is_target_reliance {
                raise SchemaError::ConflictingDeclaration(
                  kind="MergedRelation",
                  name=r.name,
                  detail="merged relation declares is_target_reliance=true but input '\{inp}' has is_target_reliance=false",
                )
              }
            }
          }
        }
        let _ = validate_properties(
          "MergedRelation",
          r.name,
          m.common_properties,
          true,
          custom_types,
        )
      }
    }
  }

  // 3b2. Validate cycles, property compatibility, discriminator collisions, and STI ownership for MergedRelation
  let merged_rel_parents : Map[String, Array[String]] = Map([])
  for r in schema.relations {
    if r.filtered is Some(_) || r.merged is Some(_) {
      check_relation_derivation_cycle(r.name, r.name, relation_map, Map([]))
    }
    match r.merged {
      None => ()
      Some(m) => {
        let merged_props : Map[String, Property] = Map([])
        for cp in m.common_properties {
          merge_compatible_property_entry(
            "MergedRelation",
            r.name,
            r.name,
            cp,
            merged_props,
          )
        }
        for p in r.properties {
          merge_compatible_property_entry(
            "MergedRelation",
            r.name,
            r.name,
            p,
            merged_props,
          )
        }
        let visited_props : Map[String, Bool] = Map([])
        visited_props[r.name] = true
        for inp in m.input_relations {
          collect_merged_relation_properties_checked(
            r.name,
            inp,
            relation_map,
            visited_props,
            merged_props,
          )
          let mut root = inp
          for ;; {
            match relation_map.get(root) {
              Some(rr) =>
                match rr.filtered {
                  Some(f) => root = f.base_relation
                  None => break
                }
              None => break
            }
          }
          match merged_rel_parents.get(root) {
            Some(arr) => if !arr.contains(r.name) { arr.push(r.name) }
            None => merged_rel_parents[root] = [r.name]
          }
        }
      }
    }
  }
  let rel_top_merged : Map[String, String] = Map([])
  for r in schema.relations {
    match r.merged {
      None => ()
      Some(_) => {
        let is_top = match merged_rel_parents.get(r.name) {
          Some(ps) => ps.length() == 0
          None => true
        }
        if is_top {
          let roots : Array[String] = []
          collect_concrete_relation_roots(r.name, relation_map, Map([]), roots)
          rel_top_merged[r.name] = r.name
          for rname in roots {
            match rel_top_merged.get(rname) {
              Some(other_top) if other_top != r.name =>
                raise SchemaError::ConflictingDeclaration(
                  kind="MergedRelation",
                  name=r.name,
                  detail="relation '\{rname}' cannot belong to two unrelated top-level merged relations ('\{other_top}' and '\{r.name}')",
                )
              _ => rel_top_merged[rname] = r.name
            }
          }
        }
      }
    }
  }

  // What is a view or an input has the relations of what it is a part of too
  let declared_ends = Map::from_iter(
    entity_rel_props.iter().map(pair => (pair.0, pair.1.copy())),
  )
  let wholes = entity_wholes(entity_map)
  validate_names_of_tables(schema, wholes)
  for name in entity_map.keys() {
    for whole in record_and_wholes(name, wholes) {
      if whole != name && declared_ends.get(whole) is Some(ends) {
        let known = entity_rel_props.get_or_init(name, () => Map([]))
        for property, relation in ends {
          if !known.contains(property) {
            known[property] = relation
          }
        }
      }
    }
  }

  // 3c. Validate FilteredEntity match_exp field references now that relation properties are indexed
  for e in schema.entities {
    match e.filtered {
      None => ()
      Some(f) =>
        validate_record_match_exp(
          "FilteredEntity",
          e.name,
          f.base_entity,
          f.match_exp,
          entity_map,
          relation_map,
          entity_prop_maps,
          entity_rel_props,
          relation_prop_maps,
        )
    }
  }

  // 4. Dictionaries
  let dict_map : Map[String, RealDictionary] = Map([])
  for d in schema.dictionaries {
    assert_valid_identifier("RealDictionary", d.name)
    // The keys with this prefix hold the state of computations: no read or
    // write of a declared entry would ever be let through to one.
    if d.name.has_prefix("__axiom_") {
      raise SchemaError::InvalidIdentifier(
        kind="RealDictionary",
        name=d.name,
        detail="names that begin with '__axiom_' are kept for the state of computations",
      )
    }
    if dict_map.contains(d.name) {
      raise SchemaError::DuplicateName(kind="RealDictionary", name=d.name)
    }
    if d.default_value is Some(_) && d.computation is Some(_) {
      raise SchemaError::ConflictingDeclaration(
        kind="RealDictionary",
        name=d.name,
        detail="dictionary cannot declare both default_value and computation",
      )
    }
    validate_scalar_type(d.name, d.scalar_type)
    dict_map[d.name] = d
  }

  // 5. Event sources
  let event_source_map : Map[String, EventSource] = Map([])
  for es in schema.event_sources {
    assert_valid_namespaced_identifier("EventSource", es.name)
    if event_source_map.contains(es.name) {
      raise SchemaError::DuplicateName(kind="EventSource", name=es.name)
    }
    if !entity_map.contains(es.entity_name) &&
      es.entity_name != interaction_event_entity_name {
      raise SchemaError::UnknownReference(
        owner_kind="EventSource",
        owner_name=es.name,
        ref_kind="Entity",
        ref_name=es.entity_name,
      )
    }
    match es.idempotency {
      Some(idem) if !is_valid_dotted_path(idem.key_path) =>
        raise SchemaError::InvalidEventSource(
          event_source=es.name,
          detail="idempotency.key_path '\{idem.key_path}' must be a valid dotted path",
        )
      _ => ()
    }
    event_source_map[es.name] = es
  }

  // 6. Interactions
  let interaction_map : Map[String, Interaction] = Map([])
  let record_paths = RecordPaths::new(entity_map, relation_map)
  for e in schema.entities {
    if e.filtered is Some(view) {
      record_paths.validate_view("FilteredEntity", e.name, view.match_exp)
    }
  }
  for r in schema.relations {
    if r.filtered is Some(view) {
      record_paths.validate_view("FilteredRelation", r.name, view.match_exp)
    }
  }
  for it in schema.interactions {
    assert_valid_namespaced_identifier("Interaction", it.name)
    if interaction_map.contains(it.name) {
      raise SchemaError::DuplicateName(kind="Interaction", name=it.name)
    }
    assert_valid_identifier("Action", it.action.name)
    if !entity_map.contains(it.event_entity_name) &&
      it.event_entity_name != interaction_event_entity_name {
      raise SchemaError::UnknownReference(
        owner_kind="Interaction",
        owner_name=it.name,
        ref_kind="Entity",
        ref_name=it.event_entity_name,
      )
    }
    match it.payload {
      None => ()
      Some(pl) => {
        let seen_items : Map[String, Bool] = Map([])
        for item in pl.items {
          assert_valid_identifier("PayloadItem", item.name)
          if seen_items.contains(item.name) {
            raise SchemaError::DuplicateName(
              kind="PayloadItem",
              name="\{it.name}.\{item.name}",
            )
          }
          seen_items[item.name] = true
          validate_field_annotations(
            "\{it.name}.\{item.name}",
            item.sensitivity,
            item.storage_mode,
          )
          match item.item_type {
            Scalar(st) => validate_scalar_type("\{it.name}.\{item.name}", st)
            EntityRef(ename) =>
              if !entity_map.contains(ename) {
                raise SchemaError::UnknownReference(
                  owner_kind="PayloadItem",
                  owner_name="\{it.name}.\{item.name}",
                  ref_kind="Entity",
                  ref_name=ename,
                )
              }
            RelationRef(rname) =>
              if !relation_map.contains(rname) {
                raise SchemaError::UnknownReference(
                  owner_kind="PayloadItem",
                  owner_name="\{it.name}.\{item.name}",
                  ref_kind="Relation",
                  ref_name=rname,
                )
              }
          }
        }
      }
    }
    match it.conditions {
      None => ()
      Some(conds) =>
        validate_conditions(
          it.name,
          conds,
          it.admission_snapshot,
          entity_map,
          relation_map,
          entity_prop_maps,
          entity_rel_props,
          relation_prop_maps,
        )
    }
    match it.data {
      None => ()
      Some(ds) => {
        if !entity_map.contains(ds.record_name) &&
          !relation_map.contains(ds.record_name) {
          raise SchemaError::UnknownReference(
            owner_kind="InteractionData",
            owner_name=it.name,
            ref_kind="Record",
            ref_name=ds.record_name,
          )
        }
        match ds.policy {
          Some(pol) => {
            if pol.match_exp is Some(expr) {
              validate_record_match_exp(
                "InteractionDataPolicy",
                it.name,
                ds.record_name,
                expr,
                entity_map,
                relation_map,
                entity_prop_maps,
                entity_rel_props,
                relation_prop_maps,
                link_ids=true,
              )
            }
            let known : Map[String, Bool] = Map([])
            let visited : Map[String, Bool] = Map([])
            if entity_map.contains(ds.record_name) {
              collect_entity_known_fields(
                ds.record_name,
                entity_map,
                entity_prop_maps,
                entity_rel_props,
                visited,
                known,
              )
            } else {
              collect_relation_known_fields(
                ds.record_name,
                relation_map,
                relation_prop_maps,
                visited,
                known,
              )
            }
            record_paths.validate_policy(it.name, ds.record_name, pol, known)
          }
          None => ()
        }
      }
    }
    validate_admission_snapshot(
      "Interaction",
      it.name,
      it.admission_snapshot,
      entity_map,
      relation_map,
      entity_prop_maps,
      entity_rel_props,
      relation_prop_maps,
    )
    match it.idempotency {
      Some(idem) if !is_valid_dotted_path(idem.key_path) =>
        raise SchemaError::InvalidInteraction(
          interaction=it.name,
          detail="idempotency.key_path '\{idem.key_path}' must be a valid dotted path",
        )
      _ => ()
    }
    match it.persistence {
      TransactionalAudit(retention_ttl_ms=Some(ttl), ..) if ttl <= 0L =>
        raise SchemaError::InvalidInteraction(
          interaction=it.name,
          detail="TransactionalAudit retention_ttl_ms must be positive",
        )
      _ => ()
    }
    match it.read_consistency {
      Replica(max_staleness_ms=Some(ms)) if ms < 0L =>
        raise SchemaError::InvalidInteraction(
          interaction=it.name,
          detail="Replica max_staleness_ms must be non-negative",
        )
      _ => ()
    }
    interaction_map[it.name] = it
  }

  // 7. RecordMutationSideEffects
  let side_effect_map : Map[String, Bool] = Map([])
  for se in schema.side_effects {
    assert_valid_identifier("RecordMutationSideEffect", se.name)
    if side_effect_map.contains(se.name) {
      raise SchemaError::DuplicateName(
        kind="RecordMutationSideEffect",
        name=se.name,
      )
    }
    side_effect_map[se.name] = true
    if !is_known_record(se.record_name, entity_map, relation_map) {
      raise SchemaError::UnknownReference(
        owner_kind="RecordMutationSideEffect",
        owner_name=se.name,
        ref_kind="Record",
        ref_name=se.record_name,
      )
    }
    if se.mutation_types.length() == 0 {
      raise SchemaError::ConflictingDeclaration(
        kind="RecordMutationSideEffect",
        name=se.name,
        detail="side effect must subscribe to at least one mutation type",
      )
    }
    if se.handler_name.length() == 0 {
      raise SchemaError::ConflictingDeclaration(
        kind="RecordMutationSideEffect",
        name=se.name,
        detail="side effect requires a non-empty handler_name",
      )
    }
  }

  {
    entity_map,
    entity_prop_maps,
    entity_top_merged,
    relation_map,
    relation_prop_maps,
    entity_rel_props,
    entity_tables: RecordTables::new([..entity_map.keys()], wholes),
    relation_tables: RecordTables::new(
      [..relation_map.keys()],
      relation_wholes(relation_map),
    ),
    dict_map,
    event_source_map,
    interaction_map,
  }
}
