///|
/// What of the payload of an operation is neither stored in the row of its event nor told in
/// telemetry. A field inside an item is taken out only where the item is declared as an entity or
/// a relation, and that column of it is secret: JSON of no declared shape is kept as it is, as a
/// field in it that has the name of a secret column may be anything.
#derive(Eq, Debug)
pub(all) struct PayloadSecrets {
  /// The items left out as a whole.
  items : ReadOnlyArray[String]
  /// The items that are kept without some of their fields.
  parts : ReadOnlyArray[PayloadItemSecrets]
}

///|
/// The fields that are taken out of one item of a payload, of each element where it is a list.
#derive(Eq, Debug)
pub(all) struct PayloadItemSecrets {
  item : String
  fields : ReadOnlyArray[String]
}

///|
/// The names of the secret columns of all entities and relations of `schema`.
fn secret_columns_of(schema : Schema) -> Map[String, Bool] {
  let names : Map[String, Bool] = Map([])
  let note = fn(properties : ArrayView[Property]) -> Unit {
    for property in properties {
      if property.sensitivity.is_secret() {
        names[property.name] = true
      }
    }
  }
  for entity in schema.entities {
    note(entity.declared_properties())
  }
  for relation in schema.relations {
    note(relation.declared_properties())
  }
  names
}

///|
/// The names of all secret columns and all secret payload items of `schema`.
fn secret_names_of(schema : Schema) -> Map[String, Bool] {
  let names = secret_columns_of(schema)
  for interaction in schema.interactions {
    if interaction.payload is Some(payload) {
      for item in payload.items {
        if item.sensitivity.is_secret() {
          names[item.name] = true
        }
      }
    }
  }
  names
}

///|
fn secret_parts(
  payload : Payload?,
  idx : SchemaIndex,
) -> ReadOnlyArray[PayloadItemSecrets] {
  let parts : Array[PayloadItemSecrets] = []
  if payload is Some(payload) {
    for item in payload.items {
      let (record, is_relation) = match item.item_type {
        EntityRef(name) if !item.is_ref => (name, false)
        RelationRef(name) if !item.is_ref => (name, true)
        _ => continue
      }
      let (fields, _, _) = collect_pass4_annotations_for_record(
        record, is_relation, idx,
      )
      if !fields.is_empty() {
        parts.push({
          item: item.name,
          fields: ReadOnlyArray::from_array(fields),
        })
      }
    }
  }
  ReadOnlyArray::from_array(parts)
}

///|
/// `secret_columns` are those of the schema. An item that is called as one of them is left out
/// unless it is declared public.
fn PayloadSecrets::of_interaction(
  interaction : Interaction,
  secret_columns : Map[String, Bool],
  idx : SchemaIndex,
) -> PayloadSecrets {
  let left_out = secret_columns.copy()
  if interaction.payload is Some(payload) {
    for item in payload.items {
      match item.sensitivity {
        Secret | SecretPii(..) => left_out[item.name] = true
        Public => left_out.remove(item.name)
        Pii(..) => ()
      }
    }
  }
  {
    items: ReadOnlyArray::from_array(sort_dedup_strings([..left_out.keys()])),
    parts: secret_parts(interaction.payload, idx),
  }
}

///|
/// An event source declares no payload but that of the interaction of its name, if there is one.
/// `secret_names` are those of the schema, and an item that is called as one of them is left out.
fn PayloadSecrets::of_event_source(
  source : EventSource,
  secret_names : Map[String, Bool],
  idx : SchemaIndex,
) -> PayloadSecrets {
  let payload = match idx.interaction_map.get(source.name) {
    Some(interaction) => interaction.payload
    None => None
  }
  {
    items: ReadOnlyArray::from_array(
      sort_dedup_strings([..secret_names.keys()]),
    ),
    parts: secret_parts(payload, idx),
  }
}

///|
/// Why what `steps` lead to in a payload is not what was sent, if it is not. Of an item without
/// some of its fields this is so only for one who takes the `whole` of it.
fn PayloadSecrets::hides(
  self : PayloadSecrets,
  steps : ArrayView[String],
  whole~ : Bool,
) -> String? {
  guard steps is [item, .. rest] else { return None }
  if self.items.contains(item) {
    return Some("'\{item}' is secret, or has the name of a secret")
  }
  for part in self.parts {
    if part.item == item {
      match rest {
        [] if whole => return Some("'\{item}.\{part.fields[0]}' is secret")
        [field, ..] if part.fields.contains(field) =>
          return Some("'\{item}.\{field}' is secret")
        _ => ()
      }
    }
  }
  None
}

///|
/// A path that a computation reads in the rows of a record.
priv struct RowRead {
  record : String
  path : String
  /// The operations whose events it is read of; those of the record where it is not said.
  operations : Array[String]?
  /// Whether all that is at `path` is taken, and not an id or a field looked for in it.
  whole : Bool
}

///|
fn collect_event_paths(expr : FieldPatchExpr, paths : Array[String]) -> Unit {
  match expr {
    EventPath(path) => paths.push(path)
    AddDecimal(delta_expr~, ..)
    | SubDecimal(delta_expr~, ..)
    | AddInt(delta_expr~, ..)
    | SubInt(delta_expr~, ..) => collect_event_paths(delta_expr, paths)
    If(then_expr~, else_expr~, ..) => {
      collect_event_paths(then_expr, paths)
      collect_event_paths(else_expr, paths)
    }
    Literal(_)
    | DecimalLiteral(_)
    | Null
    | NowMs
    | OutcomePath(_)
    | HostField(_)
    | IncrementInt(..)
    | Scalar(_) => ()
  }
}

///|
/// The paths that `binding` declares to read. What a callback reads in a row it is given is not
/// known here.
fn row_reads_of(binding : ComputationBinding) -> Array[RowRead] {
  let reads : Array[RowRead] = []
  let add = fn(
    record : String,
    match_exp : BoolExp?,
    paths : ArrayView[String],
    taken : ArrayView[String],
  ) -> Unit {
    let operations = extract_constrained_interaction_names(match_exp)
    let push = (path : String, whole : Bool) => {
      reads.push({ record, path, operations, whole, })
    }
    if match_exp is Some(exp) {
      for key in exp.referenced_keys() {
        push(key, false)
      }
    }
    for path in paths {
      push(path, false)
    }
    for path in taken {
      push(path, true)
    }
  }
  let add_event_deps = fn(deps : ArrayView[EventDepSpec]) -> Unit {
    for dep in deps {
      for key in dep.keys {
        reads.push({
          record: dep.record_name,
          path: key,
          operations: if dep.interaction_names.is_empty() {
            None
          } else {
            Some([..dep.interaction_names])
          },
          whole: false,
        })
      }
    }
  }
  let add_data_deps = fn(deps : ArrayView[DataDepSpec]) -> Unit {
    for dep in deps {
      if dep.dep is RecordDep(record_name~, attribute_query~, match_exp~) {
        add(record_name, match_exp, attribute_query, [])
      }
    }
  }
  let source_keys = (own : JoinKeySpec?) => {
    match (own, binding.join_key) {
      (Some(KeyEquiJoin(pairs~)), _) | (None, Some(KeyEquiJoin(pairs~))) =>
        [..pairs.map(pair => pair.source_property)]
      _ => []
    }
  }
  match binding.spec {
    Count(c) => {
      add(c.record_name, c.match_exp, c.attribute_query, [])
      add(c.record_name, c.match_exp, source_keys(None), [])
    }
    Every(e) => {
      add(e.record_name, e.match_exp, e.attribute_query, [])
      add(e.record_name, e.match_exp, source_keys(None), [])
    }
    Any(a) => {
      add(a.record_name, a.match_exp, a.attribute_query, [])
      add(a.record_name, a.match_exp, source_keys(None), [])
    }
    Summation(s) => {
      add(s.record_name, s.match_exp, s.attribute_query, [s.value_field])
      add(s.record_name, s.match_exp, source_keys(None), [])
    }
    WeightedSummation(s) => {
      add(s.record_name, s.match_exp, s.attribute_query, [
        s.value_field,
        s.weight_field,
      ])
      add(s.record_name, s.match_exp, source_keys(None), [])
    }
    Average(a) => {
      add(a.record_name, a.match_exp, a.attribute_query, [a.value_field])
      add(a.record_name, a.match_exp, source_keys(None), [])
    }
    Min(m) => {
      add(m.record_name, m.match_exp, m.attribute_query, [m.value_field])
      add(m.record_name, m.match_exp, source_keys(m.join_key), [])
    }
    Max(m) => {
      add(m.record_name, m.match_exp, m.attribute_query, [m.value_field])
      add(m.record_name, m.match_exp, source_keys(m.join_key), [])
    }
    LatestBy(l) => {
      add(l.record_name, l.match_exp, l.attribute_query, [
        l.value_field,
        l.order_field,
      ])
      if l.tie_breaker_field is Some(field) {
        add(l.record_name, l.match_exp, [field], [])
      }
      add(l.record_name, l.match_exp, source_keys(l.join_key), [])
    }
    Lookup(l) => {
      add(
        l.target_entity,
        None,
        [l.target_key],
        [..l.projections.map(one => one.target_property)],
      )
      add(l.target_entity, None, source_keys(l.join_key), [])
    }
    KeyedProjection(k) => {
      for source in k.sources {
        add(source.record_name, source.match_exp, source.attribute_query, [])
      }
      add_data_deps(k.data_deps)
    }
    Transform(t) =>
      match t.track {
        DataTrack(record_name~, attribute_query~) =>
          add(record_name, None, attribute_query, [])
        EventTrack(event_deps~) => add_event_deps(event_deps)
      }
    StateMachine(s) =>
      for t in s.transfers {
        add(t.trigger_record, t.trigger_match, t.trigger_keys, [])
        add(t.trigger_record, t.trigger_match, [t.target_id_path], [])
      }
    RecordStateMachine(s) =>
      for t in s.transfers {
        add(t.trigger_record, t.trigger_match, t.trigger_keys, [])
        add(t.trigger_record, t.trigger_match, [t.target_id_path], [])
        for
          told in [
            (t.version_guard, s.expected_version_path),
            (t.fence_guard, s.expected_fence_path),
          ] {
          match told {
            (RequirePath(path), _) | (Inherit, Some(path)) =>
              add(t.trigger_record, t.trigger_match, [path], [])
            (Inherit, None) | (HostSnapshot, _) => ()
          }
        }
        let taken = []
        for patch in t.patch_fields {
          collect_event_paths(patch.expr, taken)
        }
        add(t.trigger_record, t.trigger_match, [], taken)
      }
    RealTime(r) => add_data_deps(r.data_deps)
    RealDictionary(d) => add_data_deps(d.data_deps)
    ScopedSequence(s) =>
      if binding_owner_record(binding.target) is Some(host) {
        let paths = s.scope.map(item => {
          match item {
            ScalarScope(path~, ..) | RefScope(path~, ..) => path
          }
        })
        add(host, s.match_exp, paths, [])
      }
    Custom(c) => {
      add_data_deps(c.data_deps)
      add_event_deps(c.event_deps)
      if binding_owner_record(binding.target) is Some(host) {
        add(host, None, c.attribute_query, [])
      }
    }
  }
  reads
}

///|
/// Why `read` finds nothing in the rows of the events it is read of, if it does not: the secrets
/// are not stored there.
fn payload_read_refused(
  read : RowRead,
  schema : Schema,
  idx : SchemaIndex,
  secret_columns : Map[String, Bool],
  secret_names : Map[String, Bool],
) -> String? {
  let steps = match
    split_dotted_segments(strip_event_record_prefix(read.path)) {
    ["payload" | "payload_json", .. steps] if !steps.is_empty() => steps
    _ => return None
  }
  let records : Array[String] = [read.record]
  collect_concrete_entity_roots(read.record, idx.entity_map, Map([]), records)
  let is_read = (record : String, operation : String) => {
    records.contains(record) &&
    interaction_filter_matches(read.operations, operation)
  }
  let told = (why : String, operation : String) => {
    "'\{read.path}' is not in the event of '\{operation}', where it would be read: \{why}, and is not stored with it. Use an item that is not secret and does not have the name of a secret, or a column that an action writes"
  }
  let mut declared = false
  let mut undeclared : String? = None
  for interaction in schema.interactions {
    guard is_read(interaction.event_entity_name, interaction.name) else {
      continue
    }
    let why = PayloadSecrets::of_interaction(interaction, secret_columns, idx).hides(
      steps,
      whole=read.whole,
    )
    if interaction.payload is Some(payload) &&
      payload.items.iter().any(item => item.name == steps[0]) {
      declared = true
      if why is Some(why) {
        return Some(told(why, interaction.name))
      }
    } else if why is Some(why) {
      undeclared = Some(told(why, interaction.name))
    }
  }
  for source in schema.event_sources {
    if is_read(source.entity_name, source.name) &&
      PayloadSecrets::of_event_source(source, secret_names, idx).hides(
        steps,
        whole=read.whole,
      )
      is Some(why) {
      return Some(told(why, source.name))
    }
  }
  // An interaction that does not declare the item is not expected to be sent it, unless there is no
  // other that is.
  if declared {
    None
  } else {
    undeclared
  }
}

///|
/// Refuses the computations, the outboxes and the timers that declare to read in the row of an
/// event what is not stored there. They would read nothing, and what they derive or send would be
/// wrong with nobody told.
fn validate_payload_reads(
  schema : Schema,
  idx : SchemaIndex,
) -> Unit raise SchemaError {
  let secret_columns = secret_columns_of(schema)
  let secret_names = secret_names_of(schema)
  if secret_names.is_empty() {
    return
  }
  let refused = (read : RowRead) => {
    payload_read_refused(read, schema, idx, secret_columns, secret_names)
  }
  for binding in schema.computation_bindings {
    for read in row_reads_of(binding) {
      if refused(read) is Some(detail) {
        raise SchemaError::InvalidComputation(
          owner=binding_owner_label(binding),
          detail~,
        )
      }
    }
  }
  let port_reads = (
    record : String,
    names : ArrayView[String],
    match_exp : BoolExp?,
    fields : ArrayView[String],
  ) => {
    let operations = if names.is_empty() {
      extract_constrained_interaction_names(match_exp)
    } else {
      Some([..names])
    }
    let paths = match match_exp {
      Some(exp) => [..exp.referenced_keys(), ..fields]
      None => [..fields]
    }
    paths.map(path => RowRead::{ record, path, operations, whole: false, })
  }
  for outbox in schema.outboxes {
    for
      read in port_reads(
        outbox.source_record,
        outbox.interaction_names,
        outbox.match_exp,
        outbox.payload_fields,
      ) {
      if refused(read) is Some(detail) {
        raise SchemaError::InvalidOutbox(outbox=outbox.name, detail~)
      }
    }
  }
  for trigger in schema.scheduled_triggers {
    for
      read in port_reads(
        trigger.host_entity,
        [],
        trigger.match_exp,
        trigger.payload_fields,
      ) {
      if refused(read) is Some(detail) {
        raise SchemaError::InvalidScheduledTrigger(
          trigger=trigger.name,
          detail~,
        )
      }
    }
  }
}
