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
/// How the condition `exp` of a computation or a sequence is asked: of the
/// database, or of the rows if they are links, or if it asks what the database
/// is not asked.
fn RecordPaths::computed_use(
  self : RecordPaths,
  record_name : String,
  exp : BoolExp,
) -> ConditionUse {
  if self.relations.contains(record_name) || self.needs_rows(record_name, exp) {
    InMemory(joined=false)
  } else {
    Read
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
    paths.validate_computation_conditions(binding)
  }
  for entity in schema.entities {
    paths.validate_index_conditions(entity.name, entity.indexes)
  }
  for relation in schema.relations {
    paths.validate_index_conditions(relation.name, relation.indexes)
  }
  for timer in schema.scheduled_triggers {
    paths.validate_condition(timer.host_entity, timer.match_exp, Read, detail => {
      InvalidScheduledTrigger(trigger=timer.name, detail~)
    })
  }
  for process in schema.external_processes {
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
  let check = fn(record_name : String, exp : BoolExp?) raise SchemaError {
    guard exp is Some(asked) else { return }
    let used = self.computed_use(record_name, asked)
    self.validate_condition(record_name, exp, used, refuse)
  }
  let check_rows = fn(record_name : String, exp : BoolExp?) raise SchemaError {
    guard exp is Some(asked) else { return }
    let joined = self.computed_use(record_name, asked) is Read
    self.validate_condition(record_name, exp, InMemory(joined~), refuse)
  }
  let check_deps = fn(deps : ReadOnlyArray[DataDepSpec]) raise SchemaError {
    for dep in deps {
      if dep.dep is RecordDep(record_name~, match_exp~, ..) {
        check(record_name, match_exp)
      }
    }
  }
  match binding.spec {
    Count(spec) => check(spec.record_name, spec.match_exp)
    Summation(spec) => check(spec.record_name, spec.match_exp)
    WeightedSummation(spec) => check(spec.record_name, spec.match_exp)
    Average(spec) => check(spec.record_name, spec.match_exp)
    Min(spec) => check(spec.record_name, spec.match_exp)
    Max(spec) => check(spec.record_name, spec.match_exp)
    LatestBy(spec) => check(spec.record_name, spec.match_exp)
    Any(spec) => check_rows(spec.record_name, spec.match_exp)
    Every(spec) => check_rows(spec.record_name, spec.match_exp)
    KeyedProjection(spec) => {
      for source in spec.sources {
        check(source.record_name, source.match_exp)
      }
      check_deps(spec.data_deps)
    }
    ScopedSequence(spec) => {
      if binding_owner_record(binding.target) is Some(host) {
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
) -> Unit raise SchemaError {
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
