///|
/// Refuses `exp`, a condition on `record_name`, by `refuse` if no record can be
/// asked it. The columns of an event that is not declared are not known here.
fn RecordPaths::validate_condition(
  self : RecordPaths,
  record_name : String,
  exp : BoolExp?,
  used : ConditionUse,
  refuse : (String) -> SchemaError,
) -> Unit raise SchemaError {
  if exp is Some(exp) &&
    (
      self.entities.contains(record_name) ||
      self.relations.contains(record_name)
    ) &&
    self.match_problem(record_name, exp, used) is Some(problem) {
    raise refuse("the condition on '\{record_name}': \{problem}")
  }
}

///|
/// Where an aggregation finds the links between its host and the rows it is of.
priv enum LinksOf {
  /// On the row, or it is of all rows, or of those with equal columns.
  Row
  /// On the host.
  Host
  /// In a table of their own, or in a view of links.
  Apart
}

///|
/// Where `host` finds its links by the relation it has as `property_name`, or by
/// `join_key`.
fn RecordPaths::links_of(
  self : RecordPaths,
  host : String?,
  property_name : String?,
  join_key : JoinKeySpec?,
) -> LinksOf {
  let of_source = (relation : Relation) => {
    host is Some(host) &&
    relation.source_property == property_name.unwrap_or("") &&
    self.root_of(relation.source) == self.root_of(host)
  }
  let of_target = (relation : Relation) => {
    host is Some(host) &&
    relation.target_property == property_name.unwrap_or("") &&
    self.root_of(relation.target) == self.root_of(host)
  }
  let found = match join_key {
    Some(RelationPath(relation_name~, direction~)) =>
      self.relations
      .get(relation_name)
      .map(relation => (relation, direction is FromSource))
    _ =>
      self.relations
      .values()
      .find_first(relation => of_source(relation) || of_target(relation))
      .map(relation => (relation, of_source(relation)))
  }
  match found {
    None => Row
    Some((relation, from_source)) =>
      if self.relation_roots[relation.name] != relation.name ||
        !self.is_foreign_key(relation.name) {
        Apart
      } else if from_source == (relation.cardinality is OneToMany) {
        Row
      } else {
        Host
      }
  }
}

///|
fn RecordPaths::root_of(self : RecordPaths, entity : String) -> String {
  self.entity_roots.get_or_default(entity, entity)
}

///|
/// How the condition `exp` of a computation or a sequence is asked: as `used`,
/// but of the rows if they are links, or if it asks what the database is not
/// asked.
fn RecordPaths::computed_use(
  self : RecordPaths,
  record_name : String,
  exp : BoolExp,
  used : ConditionUse,
) -> ConditionUse {
  if self.relations.contains(record_name) || self.needs_rows(record_name, exp) {
    InMemory(joined=false)
  } else {
    used
  }
}

///|
/// Whether `exp` goes on into a column of JSON, or asks for more or less than
/// null.
fn RecordPaths::needs_rows(
  self : RecordPaths,
  record_name : String,
  exp : BoolExp,
) -> Bool {
  let goes_into_json = (path : String) => {
    self.json_column(record_name, path, false) is Some(_)
  }
  match exp {
    Atom(atom) =>
      goes_into_json(atom.key) ||
      (
        atom.op is (Gt(literal) | Gte(literal) | Lt(literal) | Lte(literal)) &&
        literal.is_null()
      )
    FieldRef(lhs~, rhs~, ..) => goes_into_json(lhs) || goes_into_json(rhs)
    And(left, right) | Or(left, right) =>
      self.needs_rows(record_name, left) || self.needs_rows(record_name, right)
    Not(inner) => self.needs_rows(record_name, inner)
    True | False | HierarchyMatch(..) | Exists(..) | NotExists(..) => false
  }
}

///|
/// Refuses the conditions that are asked elsewhere than of what a view or a
/// policy lets through, and that no record can be asked there. Those that a
/// state machine and an outbox ask of an event are not among them: a path that
/// leads nowhere has no value there.
fn validate_condition_places(
  schema : Schema,
  idx : SchemaIndex,
) -> Unit raise SchemaError {
  let paths = RecordPaths::new(idx.entity_map, idx.relation_map)
  for binding in schema.computation_bindings {
    paths.validate_sources_tell(binding)
    paths.validate_aggregated_fields(binding)
    paths.validate_computation_conditions(binding)
  }
  for entity in schema.entities {
    paths.validate_index_conditions(
      entity.name,
      entity.indexes,
      entity.constraints,
    )
  }
  for relation in schema.relations {
    paths.validate_index_conditions(
      relation.name,
      relation.indexes,
      relation.constraints,
    )
  }
  for outbox in schema.outboxes {
    paths.validate_tells(outbox.source_record, outbox.match_exp, detail => {
      InvalidOutbox(outbox=outbox.name, detail~)
    })
  }
  for effect in schema.side_effects {
    paths.validate_tells(effect.record_name, None, detail => {
      ConflictingDeclaration(
        kind="RecordMutationSideEffect",
        name=effect.name,
        detail~,
      )
    })
  }
  for timer in schema.scheduled_triggers {
    // Its hosts are all asked again when a record that its condition names
    // changes, but not when one changes that only a view names
    if paths.decided_by_others(timer.host_entity) is Some(cause) {
      raise InvalidScheduledTrigger(
        trigger=timer.name,
        detail=untold_changes("'\{timer.host_entity}'", cause),
      )
    }
    if timer.match_exp is Some(exp) &&
      paths.views_decided_by_others(timer.host_entity, exp, Map([]))
      is Some(cause) {
      raise InvalidScheduledTrigger(
        trigger=timer.name,
        detail=untold_changes("the condition on '\{timer.host_entity}'", cause),
      )
    }
    paths.validate_condition(timer.host_entity, timer.match_exp, Read, detail => {
      InvalidScheduledTrigger(trigger=timer.name, detail~)
    })
  }
  for process in schema.external_processes {
    paths.validate_tells(process.host_entity, process.trigger_match, detail => {
      InvalidExternalProcess(process=process.name, detail~)
    })
    for exp in [process.trigger_match, process.settle_host_match] {
      paths.validate_condition(process.host_entity, exp, Read, detail => {
        InvalidExternalProcess(process=process.name, detail~)
      })
    }
  }
  for interaction in schema.interactions {
    paths.validate_lock_conditions(
      interaction.name,
      interaction.admission_snapshot,
    )
    if schema.effective_conditions(interaction.name) is Some(conditions) {
      paths.validate_locks_of_conditions(interaction.name, conditions)
    }
  }
}

///|
fn RecordPaths::validate_computation_conditions(
  self : RecordPaths,
  binding : ComputationBinding,
) -> Unit raise SchemaError {
  let owner = binding_owner_display(binding.target)
  let refuse = (detail : String) => {
    SchemaError::InvalidComputation(owner~, detail~)
  }
  let host = binding_owner_record(binding.target)
  let check_as = fn(
    record_name : String,
    exp : BoolExp?,
    used : ConditionUse,
  ) raise SchemaError {
    guard exp is Some(asked) else { return }
    let used = self.computed_use(record_name, asked, used)
    self.validate_condition(record_name, exp, used, refuse)
  }
  let check = fn(record_name : String, exp : BoolExp?) raise SchemaError {
    check_as(record_name, exp, Read)
  }
  let check_deps = fn(deps : ReadOnlyArray[DataDepSpec]) raise SchemaError {
    for dep in deps {
      if dep.dep is RecordDep(record_name~, match_exp~, ..) {
        check(record_name, match_exp)
      }
    }
  }
  match binding.spec {
    Count({ record_name, property_name, match_exp, .. })
    | WeightedSummation({ record_name, property_name, match_exp, .. })
    | Average({ record_name, property_name, match_exp, .. }) =>
      check_as(
        record_name,
        match_exp,
        match self.links_of(host, property_name, None) {
          Row => Read
          Host => InMemory(joined=true)
          Apart => InMemory(joined=false)
        },
      )
    Summation(spec) =>
      check_as(
        spec.record_name,
        spec.match_exp,
        match self.links_of(host, spec.property_name, None) {
          Row | Host => Read
          Apart => InMemory(joined=false)
        },
      )
    Min({ record_name, property_name, join_key, match_exp, .. })
    | Max({ record_name, property_name, join_key, match_exp, .. })
    | LatestBy({ record_name, property_name, join_key, match_exp, .. }) =>
      check_as(
        record_name,
        match_exp,
        match self.links_of(host, property_name, join_key) {
          Row => Read
          Host | Apart => InMemory(joined=false)
        },
      )
    Any({ record_name, property_name, match_exp, .. })
    | Every({ record_name, property_name, match_exp, .. }) => {
      let links = self.links_of(host, property_name, None)
      check_as(record_name, match_exp, InMemory(joined=!(links is Apart)))
    }
    KeyedProjection(spec) => {
      for source in spec.sources {
        check(source.record_name, source.match_exp)
      }
      check_deps(spec.data_deps)
    }
    ScopedSequence(spec) => {
      if host is Some(host) {
        check(host, spec.match_exp)
      }
      if spec.initialize_from is Some(from) {
        check(from.record_name, from.match_exp)
      }
    }
    RealTime(spec) => check_deps(spec.data_deps)
    RealDictionary(spec) => check_deps(spec.data_deps)
    Custom(spec) => check_deps(spec.data_deps)
    Transform(_) | StateMachine(_) | RecordStateMachine(_) | Lookup(_) => ()
  }
}

///|
fn RecordPaths::validate_index_conditions(
  self : RecordPaths,
  owner : String,
  indexes : ReadOnlyArray[IndexSpec],
  constraints : ReadOnlyArray[UniqueConstraint],
) -> Unit raise SchemaError {
  for unique in constraints {
    self.validate_condition(owner, unique.where_clause, Indexed, detail => {
      InvalidConstraint(owner~, constraint=unique.name, detail~)
    })
  }
  for index in indexes {
    self.validate_condition(owner, index.where_clause, Indexed, detail => {
      InvalidIndex(owner~, index=index.name, detail~)
    })
  }
}

///|
fn RecordPaths::validate_lock_conditions(
  self : RecordPaths,
  interaction : String,
  snapshot : AdmissionSnapshot?,
) -> Unit raise SchemaError {
  guard snapshot is Some(snapshot) else { return }
  let refuse = (detail : String) => {
    SchemaError::InvalidInteraction(interaction~, detail~)
  }
  for lock in snapshot.locks {
    match lock {
      MatchLock(record_name~, match_exp~, ..) =>
        self.validate_condition(record_name, Some(match_exp), Locked, refuse)
      HierarchyLock(
        record_name~,
        parent_key~,
        direction~,
        include_self~,
        max_depth~,
        ..
      ) =>
        self.validate_condition(
          record_name,
          Some(
            HierarchyMatch(
              parent_key~,
              root_id=JsonLiteral::new(Json::string("")),
              direction~,
              include_self~,
              max_depth~,
            ),
          ),
          Locked,
          refuse,
        )
      RecordLock(..) | RelatedRecordLock(..) => ()
    }
  }
}

///|
fn RecordPaths::validate_locks_of_conditions(
  self : RecordPaths,
  interaction : String,
  conditions : Conditions,
) -> Unit raise SchemaError {
  match conditions {
    Single(condition) =>
      self.validate_lock_conditions(interaction, condition.admission_snapshot)
    And(left, right) | Or(left, right) => {
      self.validate_locks_of_conditions(interaction, left)
      self.validate_locks_of_conditions(interaction, right)
    }
    Not(inner) => self.validate_locks_of_conditions(interaction, inner)
  }
}
