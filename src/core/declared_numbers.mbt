// The numbers that a declaration compares a column with, or gives it. `Json` holds a number as a
// `Double`, and where it is no longer the integer that was written, only the text that was kept
// with it says so. A declaration whose number may be another one than its author wrote does not
// compile, nor one that no column of integers can hold or be asked for.
//
// `Schema::written_numbers` lists every place of a schema that can write one. It takes each
// declaration apart with all its fields, and none is left out with `..`: a field that is added
// does not compile until it is said here whether numbers are written in it. (`moon.pkg` makes an
// error of the field that a pattern leaves out.) That goes for the types taken apart here. One
// that a declaration holds and that is passed over whole, `identity: _`, writes no number of
// `Json` today, and a field added to it is not noticed. What is not `Json` is no concern of this
// file: an `Int64` and a `DecimalValue` hold what was written, and a `Double` is one to its
// author.

///|
/// Numbers of `Json` that a declaration writes in one place, by what is done with them.
priv enum WrittenNumbers {
  /// A column of this kind gets it, where no other value is given.
  Default(PropertyKind, JsonLiteral)
  /// A column of this kind gets it, or its sum with it.
  Assigned(PropertyKind?, JsonLiteral)
  /// Rows of the record are asked, by the database (`held`) or in memory.
  Asked(String, BoolExp, held~ : Bool)
  /// A payload with items of these kinds is asked, in memory.
  AskedOfPayload(Map[String, PropertyKind], BoolExp)
}

///|
/// One place, and the error for what is wrong with a number there.
priv struct WrittenPlace {
  numbers : WrittenNumbers
  refuse : (String) -> SchemaError
}

///|
/// Refuses the numbers of the places that `Schema::written_numbers` lists.
fn validate_declared_numbers(
  schema : Schema,
  idx : SchemaIndex,
) -> Unit raise SchemaError {
  let paths = RecordPaths::new(idx.entity_map, idx.relation_map)
  let of_record = (record_name : String, path : String) => {
    match paths.column(record_name, path, false) {
      Ok(kind) => Some(kind)
      Err(_) => None
    }
  }
  for place in schema.written_numbers(of_record) {
    let problem = match place.numbers {
      Default(kind, literal) =>
        match number_problem(Some(kind), literal, true) {
          None => custom_default_problem(kind, literal)
          problem => problem
        }
      Assigned(kind, literal) => number_problem(kind, literal, false)
      Asked(record_name, exp, held~) =>
        exp.number_problem(record_name, held, of_record)
      AskedOfPayload(items, exp) =>
        exp.number_problem("", false, (_, path) => {
          items.get(path.strip_prefix("payload.").unwrap_or(path).to_owned())
        })
    }
    if problem is Some(problem) {
      raise (place.refuse)(problem)
    }
  }
}

///|
/// Why `literal` is not a number to compare a column of `kind` with, or to give it. With
/// `held`, a column of integers holds it, or the database is asked for it there. `None` for a
/// kind that is not known: a path into an event or into JSON, or one that leads nowhere, which
/// is refused elsewhere.
fn number_problem(
  kind : PropertyKind?,
  literal : JsonLiteral,
  held : Bool,
) -> String? {
  let whole = match kind {
    // The number is read as a `Double` there, wherever it is asked for or stored.
    Some(Scalar(Float)) => return None
    // No number is one of these.
    Some(Scalar(Boolean | Bytes)) => return None
    Some(Scalar(Int | Timestamp)) => true
    // What a custom type is a column of is known to its codec alone, and a number in JSON may be
    // an integer.
    None
    | Some(Scalar(String | Id | Decimal(..) | Json) | JsonObject | Custom(_)) =>
      false
  }
  let json = literal.to_json()
  guard json is Number(n, repr~) else { return json_number_problem(json) }
  let written = @text.number_text(n, repr)
  let lost = lost_number_problem(n, repr)
  if whole && held && !is_int64(written) {
    // Whatever was written is none either, except where the largest ones are read as 2^63.
    match lost {
      Some(lost) if n == 9223372036854775808.0 =>
        Some(
          "\{written} is no integer of 64 bits, as the column holds, and \{lost}",
        )
      _ => Some("\{written} is no integer of 64 bits, as the column holds")
    }
  } else {
    lost
  }
}

///|
/// Why the number may be another one than was written.
fn lost_number_problem(n : Double, repr : String?) -> String? {
  guard @text.may_be_rounded(n, repr) else { return None }
  Some(
    "\{@text.number_text(n, repr)} may be another number than the one written: beyond 2^53 a number of `Json` needs its text, `Json::number(n, repr=\"...\")`",
  )
}

///|
/// Why a number inside `json`, an array or an object, may be another one than was written.
fn json_number_problem(json : Json) -> String? {
  let rest = [json]
  while rest.pop() is Some(json) {
    match json {
      Number(n, repr~) =>
        if lost_number_problem(n, repr) is Some(problem) {
          return Some(problem)
        }
      Array(items) => rest.append(items)
      Object(fields) => rest.append(fields.values().collect())
      Null | True | False | String(_) => ()
    }
  }
  None
}

///|
/// Why a column of a custom type cannot get `literal` as it is written. Its codec is given an
/// `Int64` or a `Double`.
fn custom_default_problem(
  kind : PropertyKind,
  literal : JsonLiteral,
) -> String? {
  guard kind is Custom(_) &&
    literal.is_scalar() &&
    literal.to_json() is Number(n, repr~) else {
    return None
  }
  let written = @text.number_text(n, repr)
  if is_int64(written) ||
    (
      written_decimal(written) is Some(number) &&
      written_decimal(@text.number_text(n, None)) is Some(held) &&
      number.compare(held) == 0
    ) {
    None
  } else {
    Some(
      "\{written} is neither an integer of 64 bits nor a number that a `Double` holds: write it as a string",
    )
  }
}

///|
fn written_decimal(written : String) -> DecimalValue? {
  guard @text.without_exponent(written) is Some(fixed) else { return None }
  Some(DecimalValue::from_string(fixed)) catch {
    _ => None
  }
}

///|
/// Whether a number is written that an `Int64` is.
fn is_int64(written : String) -> Bool {
  guard written_decimal(written) is Some(number) else { return false }
  let whole = number.normalize()
  whole.scale <= 0 &&
  ({
    let limit = (n : Int64) => DecimalValue::from_int64(n)
    try
      number.compare(limit(-9223372036854775808L)) >= 0 &&
      number.compare(limit(9223372036854775807L)) <= 0
    catch {
      _ => false
    }
  })
}

///|
/// The first problem that `exp` has with a number. `kind_of` gives the kind of what a path of a
/// record leads to, if it is known.
fn BoolExp::number_problem(
  self : BoolExp,
  record_name : String,
  held : Bool,
  kind_of : (String, String) -> PropertyKind?,
) -> String? {
  let rest = [(record_name, self)]
  while rest.pop() is Some((record, exp)) {
    match exp {
      Atom({ key, op, }) => {
        let literals = match op {
          Eq(literal)
          | Ne(literal)
          | Gt(literal)
          | Gte(literal)
          | Lt(literal)
          | Lte(literal) => [literal]
          In(literals) | NotIn(literals) => [..literals]
          IsNull | IsNotNull | Contains(_) | StartsWith(_) | EndsWith(_) => []
        }
        let kind = kind_of(record, key)
        for literal in literals {
          if number_problem(kind, literal, held) is Some(problem) {
            return Some("'\{key}' is compared with a number: \{problem}")
          }
        }
      }
      And(left, right) | Or(left, right) => {
        rest.push((record, right))
        rest.push((record, left))
      }
      Not(inner) => rest.push((record, inner))
      Exists(target_entity~, join_pairs=_, filter~)
      | NotExists(target_entity~, join_pairs=_, filter~) =>
        rest.push((target_entity, filter))
      // The id of a row, which is text.
      HierarchyMatch(
        root_id~,
        parent_key=_,
        direction=_,
        include_self=_,
        max_depth=_,
      ) =>
        if number_problem(Some(Scalar(Id)), root_id, held) is Some(problem) {
          return Some("the root of a hierarchy is a number: \{problem}")
        }
      True | False | FieldRef(lhs=_, op=_, rhs=_) => ()
    }
  }
  None
}

///|
/// Every place of the schema that can write a number of `Json` for a column, or for what is
/// compared with one. `kind_of` gives the kind of a column of a record.
fn Schema::written_numbers(
  self : Schema,
  kind_of : (String, String) -> PropertyKind?,
) -> Array[WrittenPlace] {
  let places : Array[WrittenPlace] = []
  // Computed from the declarations
  let {
    entities,
    relations,
    dictionaries,
    interactions,
    computation_bindings,
    policy_bindings,
    outboxes,
    scheduled_triggers,
    external_processes,
    event_sources,
    side_effects,
    custom_property_types,
    plan: _,
    entity_index_by_name: _,
    relation_index_by_name: _,
    derived_fields_cache: _,
    derived_field_set: _,
    manual_value_field_set: _,
    data_based_derived_fields_cache: _,
    data_based_derived_field_set: _,
    derived_entities_cache: _,
    derived_entity_set: _,
    derived_relations_cache: _,
    derived_relation_set: _,
    event_folded_entity_set: _,
    event_folded_relation_set: _,
    non_wildcard_interaction_subscribers: _,
  } = self
  for source in event_sources {
    // Names and keys
    let {
      name: _,
      entity_name: _,
      idempotency: _,
      idempotency_interaction_key: _,
      persistence: _,
    } = source
  }
  for effect in side_effects {
    let { name: _, record_name: _, mutation_types: _, handler_name: _, } = effect
  }
  for described in custom_property_types {
    // `args` is for the codec alone, which is given the JSON as it is.
    let { name: _, sqlite_type: _, postgres_type: _, args: _, } = described
  }
  for entity in entities {
    places.append(entity.written_numbers())
  }
  for relation in relations {
    places.append(relation.written_numbers())
  }
  for dictionary in dictionaries {
    // One of `computation_bindings`
    let {
      name,
      scalar_type,
      default_value,
      collection: _,
      computation: _,
      computation_version: _,
    } = dictionary
    if default_value is Some(value) {
      places.push_default(Scalar(scalar_type), value, detail => {
        ConflictingDeclaration(
          kind="RealDictionary",
          name~,
          detail="the default is a number: \{detail}",
        )
      })
    }
  }
  let payloads : Map[String, Map[String, PropertyKind]] = Map([])
  for interaction in interactions {
    let {
      name,
      payload,
      conditions,
      data,
      admission_snapshot,
      action: _,
      idempotency: _,
      event_entity_name: _,
      visibility: _,
      persistence: _,
      read_consistency: _,
      auto_erase_subject: _,
    } = interaction
    let refuse = (detail : String) => {
      SchemaError::InvalidInteraction(interaction=name, detail~)
    }
    let items : Map[String, PropertyKind] = Map([])
    if payload is Some({ items: declared, }) {
      for item in declared {
        let {
          name,
          item_type,
          is_ref: _,
          required: _,
          is_collection: _,
          sensitivity: _,
          storage_mode: _,
        } = item
        match item_type {
          Scalar(scalar) => items[name] = Scalar(scalar)
          EntityRef(_) | RelationRef(_) => ()
        }
      }
    }
    payloads[name] = items
    if data is Some({ record_name, policy: Some(policy), }) {
      // How many rows, and which first
      let { match_exp, attribute_query: _, modifier: _, } = policy
      places.push_asked(record_name, match_exp, held=true, refuse)
    }
    places.push_locks(admission_snapshot, refuse)
    if conditions is Some(conditions) {
      places.push_conditions(conditions, items, refuse)
    }
  }
  for binding in policy_bindings {
    let { interaction_name, conditions, module_name: _, } = binding
    places.push_conditions(
      conditions,
      payloads.get(interaction_name).unwrap_or(Map([])),
      detail => InvalidInteraction(interaction=interaction_name, detail~),
    )
  }
  for outbox in outboxes {
    let {
      name,
      source_record,
      match_exp,
      topic: _,
      mutation_types: _,
      interaction_names: _,
      payload_fields: _,
      include_old_record: _,
      max_retries: _,
      retry_backoff_ms: _,
      lease_timeout_ms: _,
      trigger_on_enter_match: _,
    } = outbox
    places.push_asked(source_record, match_exp, held=false, detail => {
      InvalidOutbox(outbox=name, detail~)
    })
  }
  for timer in scheduled_triggers {
    let {
      name,
      host_entity,
      match_exp,
      on_due_patches,
      due_at_property: _,
      fence_property: _,
      target_interaction: _,
      target_event_source: _,
      payload_fields: _,
    } = timer
    let refuse = (detail : String) => {
      SchemaError::InvalidScheduledTrigger(trigger=name, detail~)
    }
    places.push_asked(host_entity, match_exp, held=true, refuse)
    places.push_patches(host_entity, on_due_patches, kind_of, refuse)
  }
  for process in external_processes {
    let {
      name,
      host_entity,
      trigger_match,
      settle_host_match,
      on_started,
      on_completed,
      on_failed,
      on_cancelled,
      on_expired,
      state_property: _,
      trigger_state: _,
      trigger_interaction_names: _,
      attempt_fence_property: _,
      outbox_topic: _,
      input_projection: _,
      timeout_ms: _,
      co_owned_properties: _,
    } = process
    let refuse = (detail : String) => {
      SchemaError::InvalidExternalProcess(process=name, detail~)
    }
    for exp in [trigger_match, settle_host_match] {
      places.push_asked(host_entity, exp, held=true, refuse)
    }
    for
      patches in [on_started, on_completed, on_failed, on_cancelled, on_expired] {
      places.push_patches(host_entity, patches, kind_of, refuse)
    }
  }
  // Those that an entity, a relation, a property or a dictionary declares are among them.
  for binding in computation_bindings {
    let {
      target,
      spec,
      id: _,
      join_key: _,
      version: _,
      requires_serializable: _,
      module_name: _,
      auto_create_host: _,
    } = binding
    let owner = binding_owner_display(target)
    places.append(
      spec.written_numbers(binding_owner_record(target), kind_of, detail => {
        InvalidComputation(owner~, detail~)
      }),
    )
  }
  places
}

///|
fn Array::push_default(
  self : Array[WrittenPlace],
  kind : PropertyKind,
  value : DefaultValueSpec,
  refuse : (String) -> SchemaError,
) -> Unit {
  match value {
    Literal(literal) => self.push({ numbers: Default(kind, literal), refuse, })
    NowMs | NamedGenerator(_) => ()
  }
}

///|
fn Array::push_asked(
  self : Array[WrittenPlace],
  record_name : String,
  exp : BoolExp?,
  held~ : Bool,
  refuse : (String) -> SchemaError,
) -> Unit {
  if exp is Some(exp) {
    self.push({ numbers: Asked(record_name, exp, held~), refuse, })
  }
}

///|
fn Array::push_locks(
  self : Array[WrittenPlace],
  snapshot : AdmissionSnapshot?,
  refuse : (String) -> SchemaError,
) -> Unit {
  guard snapshot is Some({ locks, seal_before_conditions: _, }) else { return }
  for lock in locks {
    match lock {
      MatchLock(record_name~, match_exp~, attribute_query=_) =>
        self.push_asked(record_name, Some(match_exp), held=true, refuse)
      // By ids that the payload names
      RecordLock(record_name=_, id_path=_, attribute_query=_)
      | HierarchyLock(
        record_name=_,
        parent_key=_,
        root_id_path=_,
        direction=_,
        include_self=_,
        max_depth=_,
        attribute_query=_,
      )
      | RelatedRecordLock(
        child_record_name=_,
        child_id_path=_,
        foreign_key_field=_,
        parent_record_name=_,
        child_attribute_query=_,
        parent_attribute_query=_,
      ) => ()
    }
  }
}

///|
/// `items` are the kinds of the items of the payload that is asked.
fn Array::push_conditions(
  self : Array[WrittenPlace],
  conditions : Conditions,
  items : Map[String, PropertyKind],
  refuse : (String) -> SchemaError,
) -> Unit {
  match conditions {
    Single(condition) => {
      let {
        name,
        predicate,
        admission_snapshot,
        handler_name: _,
        violation_code: _,
        record_guard: _,
        status_hint: _,
      } = condition
      self.push_locks(admission_snapshot, refuse)
      if predicate is Some(exp) {
        self.push({
          numbers: AskedOfPayload(items, exp),
          refuse: detail => refuse("the condition '\{name}': \{detail}"),
        })
      }
    }
    And(left, right) | Or(left, right) => {
      self.push_conditions(left, items, refuse)
      self.push_conditions(right, items, refuse)
    }
    Not(inner) => self.push_conditions(inner, items, refuse)
  }
}

///|
/// The patches of a row of `record_name`.
fn Array::push_patches(
  self : Array[WrittenPlace],
  record_name : String,
  patches : ReadOnlyArray[FieldPatchSpec],
  kind_of : (String, String) -> PropertyKind?,
  refuse : (String) -> SchemaError,
) -> Unit {
  for patch in patches {
    let { property, expr, } = patch
    let refuse = (detail : String) => {
      refuse("the patch of '\{property}' is a number: \{detail}")
    }
    let rest = [(kind_of(record_name, property), expr)]
    while rest.pop() is Some((kind, expr)) {
      match expr {
        Literal(literal) =>
          self.push({ numbers: Assigned(kind, literal), refuse, })
        AddInt(field=_, delta_expr~) | SubInt(field=_, delta_expr~) =>
          rest.push((Some(Scalar(Int)), delta_expr))
        AddDecimal(field~, delta_expr~) | SubDecimal(field~, delta_expr~) =>
          rest.push((kind_of(record_name, field), delta_expr))
        If(cond=_, then_expr~, else_expr~) => {
          rest.push((kind, else_expr))
          rest.push((kind, then_expr))
        }
        DecimalLiteral(_)
        | Null
        | NowMs
        | OutcomePath(_)
        | HostField(_)
        | EventPath(_)
        | IncrementInt(field=_, delta=_)
        | Scalar(_) => ()
      }
    }
  }
}

///|
fn Entity::written_numbers(self : Entity) -> Array[WrittenPlace] {
  // One of `computation_bindings`
  // `ScalarExpr` writes an `Int64`, a `DecimalValue` or a `Double`.
  let {
    name,
    properties,
    constraints,
    indexes,
    filtered,
    merged,
    computation: _,
    computation_version: _,
    identity: _,
    retention: _,
    non_null_constraints: _,
    check_constraints: _,
  } = self
  let places = table_written_numbers(name, properties, constraints, indexes)
  if filtered is Some({ match_exp, base_entity: _, }) {
    places.push_asked(name, Some(match_exp), held=true, detail => {
      ConflictingDeclaration(kind="FilteredEntity", name~, detail~)
    })
  }
  if merged is Some({ common_properties, input_entities: _, }) {
    places.append(table_written_numbers(name, common_properties, [], []))
  }
  places
}

///|
fn Relation::written_numbers(self : Relation) -> Array[WrittenPlace] {
  // One of `computation_bindings`
  // `ScalarExpr` writes an `Int64`, a `DecimalValue` or a `Double`.
  let {
    name,
    properties,
    constraints,
    indexes,
    filtered,
    merged,
    source: _,
    source_property: _,
    target: _,
    target_property: _,
    cardinality: _,
    is_symmetric: _,
    is_target_reliance: _,
    computation: _,
    computation_version: _,
    check_constraints: _,
  } = self
  let places = table_written_numbers(name, properties, constraints, indexes)
  if filtered is Some({ match_exp, base_relation: _, }) {
    places.push_asked(name, Some(match_exp), held=true, detail => {
      ConflictingDeclaration(kind="FilteredRelation", name~, detail~)
    })
  }
  if merged is Some({ common_properties, input_relations: _, }) {
    places.append(table_written_numbers(name, common_properties, [], []))
  }
  places
}

///|
fn table_written_numbers(
  owner : String,
  properties : ReadOnlyArray[Property],
  constraints : ReadOnlyArray[UniqueConstraint],
  indexes : ReadOnlyArray[IndexSpec],
) -> Array[WrittenPlace] {
  let places : Array[WrittenPlace] = []
  for property in properties {
    // One of `computation_bindings`
    let {
      name,
      kind,
      default_value,
      collection: _,
      nullable: _,
      computation: _,
      computation_version: _,
      sensitivity: _,
      storage_mode: _,
      join_key: _,
    } = property
    if default_value is Some(value) {
      places.push_default(kind, value, detail => {
        InvalidPropertyType(
          property="\{owner}.\{name}",
          type_name=match kind {
            Scalar(scalar) => scalar.as_str()
            JsonObject => "JsonObject"
            Custom(custom) => custom.name
          },
          detail="the default of the column is a number: \{detail}",
        )
      })
    }
  }
  for constraint in constraints {
    let { name, where_clause, properties: _, violation_code: _, } = constraint
    places.push_asked(owner, where_clause, held=true, detail => {
      InvalidConstraint(owner~, constraint=name, detail~)
    })
  }
  for index in indexes {
    let {
      name,
      where_clause,
      columns: _,
      unique: _,
      index_method: _,
      skip_if_unsupported: _,
    } = index
    places.push_asked(owner, where_clause, held=true, detail => {
      InvalidIndex(owner~, index=name, detail~)
    })
  }
  places
}

///|
/// `host` is the record whose rows the computation writes, if it is one that writes rows.
fn ComputationSpec::written_numbers(
  self : ComputationSpec,
  host : String?,
  kind_of : (String, String) -> PropertyKind?,
  refuse : (String) -> SchemaError,
) -> Array[WrittenPlace] {
  let places : Array[WrittenPlace] = []
  let ask = (record_name : String, exp : BoolExp?) => {
    places.push_asked(record_name, exp, held=false, refuse)
  }
  let ask_deps = (deps : ReadOnlyArray[DataDepSpec]) => {
    for item in deps {
      let { dep, alias_name: _, } = item
      match dep {
        RecordDep(record_name~, match_exp~, attribute_query=_) =>
          ask(record_name, match_exp)
        PropertyDep(property_path=_) | DictionaryDep(dictionary_name=_) => ()
      }
    }
  }
  let host = host.unwrap_or("")
  match self {
    Count(
      {
        record_name,
        match_exp,
        property_name: _,
        attribute_query: _,
        callback_name: _,
      },
    )
    | Summation(
      {
        record_name,
        match_exp,
        property_name: _,
        value_field: _,
        attribute_query: _,
        callback_name: _,
      },
    )
    | WeightedSummation(
      {
        record_name,
        match_exp,
        property_name: _,
        weight_field: _,
        value_field: _,
        attribute_query: _,
        callback_name: _,
      },
    )
    | Average(
      {
        record_name,
        match_exp,
        property_name: _,
        value_field: _,
        attribute_query: _,
        callback_name: _,
      },
    )
    | Every(
      {
        record_name,
        match_exp,
        property_name: _,
        attribute_query: _,
        callback_name: _,
        not_empty: _,
      },
    )
    | Any(
      {
        record_name,
        match_exp,
        property_name: _,
        attribute_query: _,
        callback_name: _,
      },
    )
    | Min(
      {
        record_name,
        match_exp,
        property_name: _,
        join_key: _,
        value_field: _,
        attribute_query: _,
        version: _,
      },
    )
    | Max(
      {
        record_name,
        match_exp,
        property_name: _,
        join_key: _,
        value_field: _,
        attribute_query: _,
        version: _,
      },
    )
    | LatestBy(
      {
        record_name,
        match_exp,
        property_name: _,
        join_key: _,
        order_field: _,
        value_field: _,
        tie_breaker_field: _,
        attribute_query: _,
        version: _,
      },
    ) => ask(record_name, match_exp)
    // It follows names of records and columns.
    Transform({ track: _, callback_name: _, async_config: _, }) => ()
    RealTime(
      {
        data_deps,
        attribute_query: _,
        callback_name: _,
        next_recompute_name: _,
      },
    )
    | RealDictionary({ data_deps, dictionary_name: _, callback_name: _, })
    // For the callback alone, which is given the JSON as it is
    | Custom(
      {
        data_deps,
        name: _,
        event_deps: _,
        attribute_query: _,
        use_last_value: _,
        async_config: _,
        config: _,
      },
    ) => ask_deps(data_deps)
    ScopedSequence(
      {
        match_exp,
        initialize_from,
        name: _,
        scope: _,
        initial_value: _,
        step: _,
        allow_manual_value: _,
      },
    ) => {
      ask(host, match_exp)
      if initialize_from
        is Some({ record_name, match_exp, value_path: _, scope_paths: _, }) {
        ask(record_name, match_exp)
      }
    }
    Lookup(
      {
        projections,
        pointer_property: _,
        target_entity: _,
        target_key: _,
        join_key: _,
        version: _,
      },
    ) =>
      for projection in projections {
        let { host_property, default_value, target_property: _, } = projection
        if default_value is Some(literal) {
          places.push({
            numbers: match kind_of(host, host_property) {
              Some(kind) => Default(kind, literal)
              None => Assigned(None, literal)
            },
            refuse: detail => {
              refuse("the default of '\{host_property}' is a number: \{detail}")
            },
          })
        }
      }
    KeyedProjection(
      {
        sources,
        data_deps,
        key_properties: _,
        callback_name: _,
        async_config: _,
        version: _,
      },
    ) => {
      for source in sources {
        let { record_name, match_exp, alias_name: _, attribute_query: _, } = source
        ask(record_name, match_exp)
      }
      ask_deps(data_deps)
    }
    StateMachine({ transfers, states: _, initial_state: _, }) =>
      for transfer in transfers {
        let {
          trigger_record,
          trigger_match,
          current: _,
          next: _,
          trigger_mutation: _,
          trigger_keys: _,
          target_id_path: _,
          compute_target_name: _,
        } = transfer
        ask(trigger_record, trigger_match)
      }
    RecordStateMachine(
      {
        initial_state_rules,
        transfers,
        state_property: _,
        owned_properties: _,
        states: _,
        initial_state: _,
        target_lookup_key: _,
        version_property: _,
        expected_version_path: _,
        fence_property: _,
        expected_fence_path: _,
        cas_conflict_policy: _,
        version: _,
        allow_implicit_cas_paths: _,
      },
    ) => {
      for rule in initial_state_rules {
        ask(host, Some(rule.0))
      }
      for transfer in transfers {
        let {
          trigger_record,
          trigger_match,
          host_match,
          patch_fields,
          current: _,
          from_states: _,
          next: _,
          trigger_mutation: _,
          trigger_keys: _,
          target_id_path: _,
          compute_target_name: _,
          compute_patch_name: _,
          version_guard: _,
          fence_guard: _,
        } = transfer
        ask(trigger_record, trigger_match)
        ask(host, host_match)
        places.push_patches(host, patch_fields, kind_of, refuse)
      }
    }
  }
  places
}
