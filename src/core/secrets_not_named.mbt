///|
/// The names of all secret columns and all secret payload items of `schema`: what the framework
/// takes out, by name, of whatever JSON it stores or sends.
fn secret_names_of(schema : Schema) -> Map[String, Bool] {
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
/// Why a declaration may not name `path` of a row of `record` as what it stores or sends, if it may
/// not: `path` leads to a secret column, one of a view or an input of a view included, or into a
/// JSON value by the name of a secret, which is taken out of it.
fn secret_named_by_field(
  record : String,
  path : String,
  secret_names : Map[String, Bool],
  idx : SchemaIndex,
) -> String? {
  let steps = [..path.split(".").map(step => step.to_owned())]
  let (columns, _, _) = collect_pass4_annotations_for_record(
    record,
    idx.relation_map.contains(record),
    idx,
  )
  if columns.contains(steps[0]) {
    return Some("'\{record}.\{steps[0]}' is secret")
  }
  for step in steps[1:] {
    if secret_names.contains(step) {
      return Some("'\{step}' is the name of a secret")
    }
  }
  None
}

///|
/// Why `key_path` may not be the idempotency key of an operation with `payload`, if it may not. The
/// key is stored as it is given. What `payload` declares is as secret as it says; any other name,
/// one of the metadata for instance, is taken as a secret where the schema has a secret so named.
fn secret_named_by_key(
  payload : Payload?,
  key_path : String,
  secret_names : Map[String, Bool],
) -> String? {
  let steps = [..key_path.split(".").map(step => step.to_owned())]
  let (from, rest) = match steps {
    ["payload" | "metadata" as from, _, ..] => (from, steps[1:])
    _ => ("", steps[:])
  }
  if from != "metadata" && payload is Some(payload) {
    for item in payload.items {
      if item.name == rest[0] {
        if item.sensitivity.is_secret() {
          return Some("the payload item '\{item.name}' is secret")
        }
        for step in rest[1:] {
          if secret_names.contains(step) {
            return Some("'\{step}' is the name of a secret")
          }
        }
        return None
      }
    }
  }
  for step in rest {
    if secret_names.contains(step) {
      return Some("'\{step}' is the name of a secret")
    }
  }
  None
}

///|
/// Refuses the declarations that would store or send a secret by naming it: the fields of an
/// outbox, of a scheduled trigger and of an external process, and an idempotency key.
fn validate_secrets_not_named(
  schema : Schema,
  idx : SchemaIndex,
) -> Unit raise SchemaError {
  let secret_names = secret_names_of(schema)
  if secret_names.is_empty() {
    return
  }
  for outbox in schema.outboxes {
    for field in outbox.payload_fields {
      if secret_named_by_field(outbox.source_record, field, secret_names, idx)
        is Some(why) {
        raise SchemaError::InvalidOutbox(
          outbox=outbox.name,
          detail="payload field '\{field}' cannot be sent: \{why}",
        )
      }
    }
  }
  for trigger in schema.scheduled_triggers {
    let refuse = fn(what : String, field : String) -> Unit raise SchemaError {
      if secret_named_by_field(trigger.host_entity, field, secret_names, idx)
        is Some(why) {
        raise SchemaError::InvalidScheduledTrigger(
          trigger=trigger.name,
          detail="\{what} '\{field}' cannot be stored with the trigger: \{why}",
        )
      }
    }
    refuse("due_at_property", trigger.due_at_property)
    if trigger.fence_property is Some(fence) {
      refuse("fence_property", fence)
    }
    for field in trigger.payload_fields {
      refuse("payload field", field)
    }
  }
  for process in schema.external_processes {
    let refuse = fn(what : String, field : String) -> Unit raise SchemaError {
      if secret_named_by_field(process.host_entity, field, secret_names, idx)
        is Some(why) {
        raise SchemaError::InvalidExternalProcess(
          process=process.name,
          detail="\{what} '\{field}' cannot be sent: \{why}",
        )
      }
    }
    refuse("attempt_fence_property", process.attempt_fence_property)
    for field in process.input_projection {
      refuse("input_projection field", field)
    }
  }
  for interaction in schema.interactions {
    if interaction.idempotency is Some(spec) &&
      secret_named_by_key(interaction.payload, spec.key_path, secret_names)
      is Some(why) {
      raise SchemaError::InvalidInteraction(
        interaction=interaction.name,
        detail="'\{spec.key_path}' cannot be the idempotency key, which is stored as it is given: \{why}",
      )
    }
  }
  for source in schema.event_sources {
    let payload = match idx.interaction_map.get(source.name) {
      Some(interaction) => interaction.payload
      None => None
    }
    if source.idempotency is Some(spec) &&
      secret_named_by_key(payload, spec.key_path, secret_names) is Some(why) {
      raise SchemaError::InvalidEventSource(
        event_source=source.name,
        detail="'\{spec.key_path}' cannot be the idempotency key, which is stored as it is given: \{why}",
      )
    }
  }
}
