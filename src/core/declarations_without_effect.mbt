// The checks on declarations that have the right shape and name things that exist, but that
// nothing can carry out, or that nothing goes by. Each error names the declaration and what of
// it is wrong. `Schema::compile` calls `refuse_declarations_without_effect` once, when it knows
// which columns the declarations own.

///|
fn refuse_declarations_without_effect(
  schema : Schema,
  idx : SchemaIndex,
) -> Unit raise SchemaError {
  for e in schema.entities {
    validate_backfill_generators(schema, e.name, e.properties)
    if e.filtered is Some(view) {
      validate_view_columns(
        "Entity",
        e.name,
        e.properties,
        view.base_entity,
        idx,
      )
    }
  }
  for r in schema.relations {
    validate_backfill_generators(schema, r.name, r.properties)
    if r.filtered is Some(view) {
      validate_view_columns(
        "Relation",
        r.name,
        r.properties,
        view.base_relation,
        idx,
      )
    }
  }
  for b in schema.computation_bindings {
    validate_operator_target(b)
    match b.spec {
      RecordStateMachine(machine) =>
        validate_state_machine_columns(schema, b, machine)
      ScopedSequence(sequence) => validate_sequence_host(b, sequence, idx)
      Custom(custom) =>
        if !custom.data_deps.is_empty() && !custom.event_deps.is_empty() {
          raise computation_error(
            b,
            "Custom '\{custom.name}' declares data_deps and event_deps; a computation follows either records or events",
          )
        }
      _ => ()
    }
  }
  validate_dictionary_defaults(schema)
  validate_processes_of_one_state(schema, idx)
  for trigger in schema.scheduled_triggers {
    if trigger.fence_property is Some(fence) &&
      schema.record_with_a_fact(trigger.host_entity, fence) is Some(record) {
      raise SchemaError::InvalidScheduledTrigger(
        trigger=trigger.name,
        detail=fence_nobody_advances(trigger.host_entity, fence, record),
      )
    }
  }
}

///|
/// The entities of the events that are kept can take them. Which events are is in the plan, so
/// `Schema::compile` calls this when it has one: an event that is not kept makes no row.
fn refuse_event_entities_that_take_no_event(
  schema : Schema,
  idx : SchemaIndex,
) -> Unit raise SchemaError {
  for interaction in schema.interactions {
    if schema.plan.find_interaction_plan(interaction.name) is Some(plan) &&
      !plan.persist_interaction_event {
      continue
    }
    validate_event_entity(
      schema,
      idx,
      interaction.event_entity_name,
      all_columns=true,
      without_user=schema.scheduled_triggers
        .iter()
        .find_first(it => it.target_interaction == Some(interaction.name)),
      detail => {
        SchemaError::InvalidInteraction(interaction=interaction.name, detail~)
      },
    )
  }
  for source in schema.event_sources {
    if schema.plan.find_event_source_plan(source.name) is Some(plan) &&
      !plan.persist_event {
      continue
    }
    validate_event_entity(
      schema,
      idx,
      source.entity_name,
      // An entity of the application's own gets the columns it has.
      all_columns=source.entity_name == interaction_event_entity_name,
      without_user=schema.scheduled_triggers
        .iter()
        .find_first(it => it.target_event_source == Some(source.name)),
      detail => {
        SchemaError::InvalidEventSource(event_source=source.name, detail~)
      },
    )
  }
}

///|
/// A migration has the owner of a column give the rows that are there their values, and does not
/// ask a generator for them.
fn validate_backfill_generators(
  schema : Schema,
  record : String,
  properties : ReadOnlyArray[Property],
) -> Unit raise SchemaError {
  for p in properties {
    if p.backfill_generator is Some(generator) &&
      schema.is_derived_field(record, p.name) {
      raise SchemaError::ConflictingDeclaration(
        kind="Property",
        name="\{record}.\{p.name}",
        detail="is backfilled by '\{generator}' and written by another declaration; a migration does not ask a generator for such a column",
      )
    }
  }
}

///|
fn computation_error(b : ComputationBinding, detail : String) -> SchemaError {
  SchemaError::InvalidComputation(
    owner=binding_owner_display(b.target),
    detail="computation '\{b.computation_id()}': \{detail}",
  )
}

///|
/// Refuses a relation as `end` (`source` or `target`) of the relation `relation`: the row of a
/// relation is not one a foreign key or a link table can point at.
fn validate_relation_end(
  relation : String,
  end : String,
  record : String,
  entity_map : Map[String, Entity],
  relation_map : Map[String, Relation],
) -> Unit raise SchemaError {
  if entity_map.contains(record) {
    return
  }
  if relation_map.contains(record) {
    raise SchemaError::ConflictingDeclaration(
      kind="Relation",
      name=relation,
      detail="\{end} '\{record}' is a relation; both ends of a relation are entities",
    )
  }
  raise SchemaError::UnknownReference(
    owner_kind="Relation",
    owner_name=relation,
    ref_kind="Entity",
    ref_name=record,
  )
}

///|
/// The declarations of the column `property` that the rows of `record` have.
fn column_declarations(
  record : String,
  property : String,
  idx : SchemaIndex,
) -> Array[Property] {
  let out = []
  let own = fn(declared : Property?) { if declared is Some(p) { out.push(p) } }
  let from = fn(name : String) {
    out.append(column_declarations(name, property, idx))
  }
  match (idx.entity_map.get(record), idx.relation_map.get(record)) {
    (Some(e), _) => {
      match e.filtered {
        Some(view) => from(view.base_entity)
        None => own(e.find_property(property))
      }
      if e.merged is Some(merged) {
        for name in merged.input_entities {
          from(name)
        }
      }
    }
    (_, Some(r)) => {
      match r.filtered {
        Some(view) => from(view.base_relation)
        None => own(r.find_property(property))
      }
      if r.merged is Some(merged) {
        for name in merged.input_relations {
          from(name)
        }
      }
    }
    _ => ()
  }
  out
}

///|
/// The property without what computes it: what a view has to say as its base does.
fn as_a_column(p : Property) -> Property {
  { ..p, computation: None, join_key: None, computation_version: None, }
}

///|
/// The rows of a view are those of its base, with the columns of its base. A view names one of
/// them again to have it computed for its rows; it adds none and changes none.
fn validate_view_columns(
  kind : String,
  view : String,
  properties : ReadOnlyArray[Property],
  base : String,
  idx : SchemaIndex,
) -> Unit raise SchemaError {
  for p in properties {
    let declared = column_declarations(base, p.name, idx)
    if declared.is_empty() {
      raise SchemaError::ConflictingDeclaration(
        kind~,
        name=view,
        detail="property '\{p.name}' is not one of the base '\{base}'; a view has no columns of its own, declare it on the base",
      )
    }
    if !declared.iter().any(d => as_a_column(d) == as_a_column(p)) {
      raise SchemaError::ConflictingDeclaration(
        kind~,
        name=view,
        detail="property '\{p.name}' is declared otherwise than on the base '\{base}'; the column is as the base declares it",
      )
    }
  }
}

///|
/// An operator that gives one value is on a column or on a dictionary. On a whole record it
/// would run and write nothing.
fn validate_operator_target(b : ComputationBinding) -> Unit raise SchemaError {
  let (operator, fits, where_) = match b.spec {
    Count(_) => ("Count", is_one_value(b.target), one_value_targets)
    Summation(_) => ("Summation", is_one_value(b.target), one_value_targets)
    WeightedSummation(_) =>
      ("WeightedSummation", is_one_value(b.target), one_value_targets)
    Average(_) => ("Average", is_one_value(b.target), one_value_targets)
    Every(_) => ("Every", is_one_value(b.target), one_value_targets)
    Any(_) => ("Any", is_one_value(b.target), one_value_targets)
    Min(_) => ("Min", is_one_value(b.target), one_value_targets)
    Max(_) => ("Max", is_one_value(b.target), one_value_targets)
    LatestBy(_) => ("LatestBy", is_one_value(b.target), one_value_targets)
    RealTime(_) => ("RealTime", is_one_value(b.target), one_value_targets)
    ScopedSequence(_) =>
      ("ScopedSequence", b.target is Property(..), "a column of a record")
    RealDictionary(spec) =>
      (
        "RealDictionary",
        b.target is Global(name) && name == spec.dictionary_name,
        "the dictionary '\{spec.dictionary_name}' it names",
      )
    StateMachine(_)
    | RecordStateMachine(_)
    | Transform(_)
    | KeyedProjection(_)
    | Lookup(_)
    | Custom(_) => return
  }
  if !fits {
    raise computation_error(b, "\{operator} is computed for \{where_} only")
  }
}

///|
let one_value_targets : String = "a column of a record or a dictionary"

///|
fn is_one_value(target : BindingTarget) -> Bool {
  target is (Property(..) | Global(_))
}

///|
/// A state machine writes the columns of its target and no others, and it only reads the fence.
fn validate_state_machine_columns(
  schema : Schema,
  b : ComputationBinding,
  machine : RecordStateMachineSpec,
) -> Unit raise SchemaError {
  let (record, targets) = match b.target {
    Property(record~, property~) => (record, [property])
    Properties(record~, properties~) => (record, [..properties])
    _ => return
  }
  let written = [("state_property", machine.state_property)]
  for column in machine.owned_properties {
    written.push(("owned property", column))
  }
  if machine.version_property is Some(column) {
    written.push(("version_property", column))
  }
  for transfer in machine.transfers {
    for patch in transfer.patch_fields {
      written.push(("patched property", patch.property))
    }
  }
  for (what, column) in written {
    if machine.fence_property == Some(column) {
      raise computation_error(
        b,
        "the \{what} is also its fence_property '\{column}'; a state machine compares its fence and does not write it",
      )
    }
    if !targets.contains(column) {
      raise computation_error(
        b,
        "\{what} '\{column}' is not in its target; the target of a state machine has every column it writes ('RecordStateMachineSpec::all_owned_properties')",
      )
    }
  }
  if machine.fence_property is Some(fence) &&
    schema.record_with_a_fact(record, fence) is Some(where_) {
    raise computation_error(b, fence_nobody_advances(record, fence, where_))
  }
}

///|
/// Of the records the rows of `record` are of, one whose `column` actions write; `None` when a
/// declaration writes it on all of them.
fn Schema::record_with_a_fact(
  self : Schema,
  record : String,
  column : String,
) -> String? {
  concrete_records(self, record)
  .iter()
  .find_first(name => {
    !self.is_derived_field(name, column) ||
    self.accepts_manual_value(name, column)
  })
}

///|
fn fence_nobody_advances(
  record : String,
  fence : String,
  fact_of : String,
) -> String {
  let rows = if fact_of == record {
    ""
  } else {
    ", whose rows are also those of '\{fact_of}', where it"
  }
  "fence_property '\{fence}' on '\{record}'\{rows} is a column actions write, and an action that forgets to advance it lets what is out of date through; have a declaration own it, such as the version_property or an 'IncrementInt' patch of a state machine, or the attempt_fence_property of an external process"
}

///|
/// Whether rows come into the record and leave it as they change: it is a view, or merges one.
fn has_changing_rows(record : String, idx : SchemaIndex) -> Bool {
  match (idx.entity_map.get(record), idx.relation_map.get(record)) {
    (Some(e), _) =>
      e.filtered is Some(_) ||
      (
        e.merged is Some(merged) &&
        merged.input_entities.iter().any(name => has_changing_rows(name, idx))
      )
    (_, Some(r)) =>
      r.filtered is Some(_) ||
      (
        r.merged is Some(merged) &&
        merged.input_relations.iter().any(name => has_changing_rows(name, idx))
      )
    _ => false
  }
}

///|
/// A sequence gives a row its number when the row is made.
fn validate_sequence_host(
  b : ComputationBinding,
  sequence : ScopedSequenceSpec,
  idx : SchemaIndex,
) -> Unit raise SchemaError {
  if b.target is Property(record~, ..) && has_changing_rows(record, idx) {
    raise computation_error(
      b,
      "ScopedSequence '\{sequence.name}' is on '\{record}', a view or a merged record with a view among its inputs, which rows come into and leave; put it on the base and say which rows it numbers in match_exp",
    )
  }
}

///|
/// A dictionary has its default until something writes it. One that is computed is never without a
/// value, save that an extremum of no rows gives the default.
fn validate_dictionary_defaults(schema : Schema) -> Unit raise SchemaError {
  for d in schema.dictionaries {
    guard d.default_value is Some(default_value) else { continue }
    let is_unread = schema.computation_bindings
      .iter()
      .any(b => {
        b.target == Global(d.name) &&
        !(b.spec is (Min(_) | Max(_) | LatestBy(_)))
      })
    let problem = if is_unread {
      Some(
        "nothing reads it: of the computations of a dictionary, only a Min, Max or LatestBy gives it, when it has no rows",
      )
    } else {
      match default_value {
        NowMs => Some("the time is another one at every read")
        Literal(literal) => dictionary_default_problem(d, literal.to_json())
      }
    }
    if problem is Some(problem) {
      raise SchemaError::ConflictingDeclaration(
        kind="RealDictionary",
        name=d.name,
        detail="the default_value cannot be: \{problem}",
      )
    }
  }
}

///|
/// Why `json` is no value of the dictionary. That a number is an integer of 64 bits, and the one
/// that was written, is seen to by `validate_declared_numbers`, save in a list.
fn dictionary_default_problem(d : RealDictionary, json : Json) -> String? {
  if json is Null {
    return Some("null is no value; leave the default out")
  }
  if d.collection {
    guard json is Array(items) else {
      return Some("the dictionary is a collection, and this is no array")
    }
    for item in items {
      // In the JSON of a list a number stays one, where a text column makes text of it.
      if d.scalar_type is (String | Id) && item is Number(_, repr=_) {
        return Some(
          "\{@text.json_text(item)} is no value of type \{d.scalar_type.as_str()}",
        )
      }
      let problem = match scalar_problem(d.scalar_type, item) {
        None =>
          number_problem(
            Some(Scalar(d.scalar_type)),
            JsonLiteral::new(item),
            true,
          )
        problem => problem
      }
      if problem is Some(problem) {
        return Some(problem)
      }
    }
    None
  } else {
    scalar_problem(d.scalar_type, json)
  }
}

///|
fn scalar_problem(scalar_type : ScalarType, json : Json) -> String? {
  let is_one = match (scalar_type, json) {
    (Json, _) => true
    // A text column takes a number too, as it is written.
    (String | Id, String(_) | Number(_, repr=_)) => true
    (Int | Timestamp | Float, Number(_, repr=_)) => true
    (Boolean, True | False) => true
    (Decimal(precision~, scale~), String(_) | Number(_, repr=_)) => {
      let written = match json {
        String(text) => text
        Number(n, repr~) => @text.number_text(n, repr)
        _ => ""
      }
      let value = DecimalValue::from_string(written) catch {
        _ => return Some("\{written} is no decimal; write its digits")
      }
      if !value.fits_precision(precision, scale) {
        return Some("\{written} does not fit \{scalar_type.as_str()}")
      }
      true
    }
    // JSON has no bytes.
    _ => false
  }
  if is_one {
    None
  } else {
    Some("\{@text.json_text(json)} is no value of type \{scalar_type.as_str()}")
  }
}

///|
/// What the runtime writes to a column of the row of an event.
priv enum EventColumn {
  Words
  Document
  Millis
}

///|
let interaction_event_columns : Array[(String, EventColumn)] = [
  ("interaction_name", Words),
  ("user_id", Words),
  ("payload_json", Document),
  ("created_at", Millis),
]

///|
/// The entity can take the row the runtime writes for an event: rows are made in it, it has the
/// columns of an event (`all_columns`) or those it has are of the right type, and nobody else
/// writes them. Where `all_columns` says that those are all the runtime writes, no other column
/// needs a value.
///
/// `user_id` may have to be there: the constraint then stops a dispatch without a user, as it is
/// meant to. A trigger that dispatches, `without_user`, never has one.
fn validate_event_entity(
  schema : Schema,
  idx : SchemaIndex,
  name : String,
  all_columns~ : Bool,
  without_user~ : ScheduledTriggerSpec?,
  error : (String) -> SchemaError,
) -> Unit raise SchemaError {
  // The entity of the framework, unless the application declares it.
  guard idx.entity_map.get(name) is Some(entity) else { return }
  let refuse = fn(why : String) -> Unit raise SchemaError {
    raise error("event entity '\{name}' \{why}")
  }
  if entity.filtered is Some(_) || entity.merged is Some(_) {
    refuse(
      "is a view or a merged entity; rows are made in an entity with a table of its own",
    )
  }
  if schema.is_derived_entity(name) {
    refuse(
      "has rows a computation makes; give the events an entity of their own",
    )
  }
  let required = fn(p : Property) {
    !p.nullable ||
    entity.non_null_constraints.iter().any(c => c.property == p.name)
  }
  let columns = if all_columns {
    interaction_event_columns
  } else {
    [("event_source_name", Words), ..interaction_event_columns]
  }
  for (column, holds) in columns {
    match entity.find_property(column) {
      None =>
        if all_columns {
          refuse(
            "has no property '\{column}'; the row of an event has 'interaction_name' (string), 'user_id' (string, nullable), 'payload_json' (string) and 'created_at' (int or timestamp)",
          )
        }
      Some(p) => {
        let fits = !p.collection &&
          (match holds {
            Words => p.kind is Scalar(String | Id)
            Document => p.kind is (Scalar(String | Json) | JsonObject)
            Millis => p.kind is Scalar(Int | Timestamp)
          })
        if !fits {
          let wanted = match holds {
            Words => "string"
            Document => "string or json"
            Millis => "int or timestamp"
          }
          refuse("has a property '\{column}' that is not a single \{wanted}")
        }
        if column == "user_id" && required(p) && without_user is Some(trigger) {
          refuse(
            "does not let 'user_id' be null, and the scheduled trigger '\{trigger.name}' dispatches without a user; let it be null, or give what the trigger dispatches an event entity of its own",
          )
        }
        if schema.is_derived_field(name, column) {
          refuse(
            "has its property '\{column}' written by another declaration; the runtime writes it",
          )
        }
      }
    }
  }
  if all_columns {
    for p in entity.properties {
      if required(p) &&
        p.default_value is None &&
        !schema.is_derived_field(name, p.name) &&
        !columns.iter().any(c => c.0 == p.name) {
        refuse(
          "needs a value for '\{p.name}', and the row of an event has none for it; let it be null, or give it a default_value or a declaration that writes it",
        )
      }
    }
  }
}
