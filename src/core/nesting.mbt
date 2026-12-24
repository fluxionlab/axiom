// Limits for what is really nested. How long an `And` or an `Or` is does not count, see
// `BoolExp::terms`; what is in a `Not`, in an `Exists`, or in an `And` within an `Or` is gone into by
// calls of functions, here and in the database, and a stack that is used up ends the process on js.

///|
/// How many conditions may be nested in one another, of a schema and of a query.
pub const MAX_NESTED_CONDITIONS = 32

///|
/// The same for the values that checks and patches compute, where each case of
/// an `If` in the `else_expr` of the one before is one more.
pub const MAX_NESTED_EXPRESSIONS = 100

///|
fn bool_exp_is_deeper(exp : BoolExp, limit : Int32) -> Bool {
  match exp {
    And(_, _) | Or(_, _) =>
      limit == 0 || exp.terms().any(term => bool_exp_is_deeper(term, limit - 1))
    Not(inner) | Exists(filter=inner, ..) | NotExists(filter=inner, ..) =>
      limit == 0 || bool_exp_is_deeper(inner, limit - 1)
    True | False | Atom(_) | FieldRef(..) | HierarchyMatch(..) => false
  }
}

///|
fn conditions_are_deeper(conds : Conditions, limit : Int32) -> Bool {
  match conds {
    And(_, _) | Or(_, _) =>
      limit == 0 ||
      conds.terms().any(term => conditions_are_deeper(term, limit - 1))
    Not(inner) => limit == 0 || conditions_are_deeper(inner, limit - 1)
    Single(_) => false
  }
}

///|
fn scalar_expr_is_deeper(expr : ScalarExpr, limit : Int32) -> Bool {
  let inner = match expr {
    Column(_)
    | IntLit(_)
    | FloatLit(_)
    | DecimalLit(_)
    | StringLit(_)
    | BoolLit(_)
    | NullLit => return false
    And(_, _) | Or(_, _) => expr.terms()
    Neg(inner) | Abs(inner) | Not(inner) | IsNull(inner) | IsNotNull(inner) =>
      [inner]
    Binary(lhs~, rhs~, ..) | Compare(lhs~, rhs~, ..) => [lhs, rhs]
    Coalesce(items) => [..items]
    If(cond~, then_expr~, else_expr~) => [cond, then_expr, else_expr]
  }
  limit == 0 || inner.any(expr => scalar_expr_is_deeper(expr, limit - 1))
}

///|
fn patch_expr_is_deeper(expr : FieldPatchExpr, limit : Int32) -> Bool {
  match expr {
    Scalar(inner) => scalar_expr_is_deeper(inner, limit)
    If(cond~, then_expr~, else_expr~) =>
      limit == 0 ||
      scalar_expr_is_deeper(cond, limit - 1) ||
      patch_expr_is_deeper(then_expr, limit - 1) ||
      patch_expr_is_deeper(else_expr, limit - 1)
    AddInt(delta_expr=inner, ..)
    | SubInt(delta_expr=inner, ..)
    | AddDecimal(delta_expr=inner, ..)
    | SubDecimal(delta_expr=inner, ..) =>
      limit == 0 || patch_expr_is_deeper(inner, limit - 1)
    Literal(_)
    | DecimalLiteral(_)
    | Null
    | NowMs
    | OutcomePath(_)
    | HostField(_)
    | EventPath(_)
    | IncrementInt(..) => false
  }
}

///|
/// Refuses `schema` for what is nested too deep in it. It comes before all that
/// goes into conditions and expressions, so each that a schema can have is here.
fn validate_nesting(schema : Schema) -> Unit raise SchemaError {
  for entity in schema.entities {
    let owner = "Entity '\{entity.name}'"
    if entity.filtered is Some(view) {
      check_match(owner, "match_exp", Some(view.match_exp))
    }
    check_constraints(
      owner,
      entity.constraints,
      entity.check_constraints,
      entity.indexes,
    )
  }
  for relation in schema.relations {
    let owner = "Relation '\{relation.name}'"
    if relation.filtered is Some(view) {
      check_match(owner, "match_exp", Some(view.match_exp))
    }
    check_constraints(
      owner,
      relation.constraints,
      relation.check_constraints,
      relation.indexes,
    )
  }
  for interaction in schema.interactions {
    let owner = "Interaction '\{interaction.name}'"
    if interaction.conditions is Some(conds) {
      check_conditions(owner, conds)
    }
    check_locks(owner, interaction.admission_snapshot)
    if interaction.data is Some({ policy: Some(policy), .. }) {
      check_match(owner, "DataPolicy.match_exp", policy.match_exp)
    }
  }
  for binding in schema.policy_bindings {
    check_conditions(
      "PolicyBinding of '\{binding.interaction_name}'",
      binding.conditions,
    )
  }
  for binding in schema.computation_bindings {
    check_computation(
      "Computation of '\{binding.target.canonical_key()}'",
      binding.spec,
    )
  }
  for outbox in schema.outboxes {
    check_match("Outbox '\{outbox.name}'", "match_exp", outbox.match_exp)
  }
  for trigger in schema.scheduled_triggers {
    let owner = "ScheduledTrigger '\{trigger.name}'"
    check_match(owner, "match_exp", trigger.match_exp)
    check_patches(owner, trigger.on_due_patches)
  }
  for process in schema.external_processes {
    let owner = "ExternalProcess '\{process.name}'"
    check_match(owner, "trigger_match", process.trigger_match)
    check_match(owner, "settle_host_match", process.settle_host_match)
    for
      patches in [
        process.on_started,
        process.on_completed,
        process.on_failed,
        process.on_cancelled,
        process.on_expired,
      ] {
      check_patches(owner, patches)
    }
  }
}

///|
fn check_match(
  owner : String,
  part : String,
  exp : BoolExp?,
) -> Unit raise SchemaError {
  if exp is Some(exp) && bool_exp_is_deeper(exp, MAX_NESTED_CONDITIONS) {
    raise NestedTooDeep(owner~, part~, limit=MAX_NESTED_CONDITIONS)
  }
}

///|
fn check_constraints(
  owner : String,
  uniques : ReadOnlyArray[UniqueConstraint],
  checks : ReadOnlyArray[CheckConstraint],
  indexes : ReadOnlyArray[IndexSpec],
) -> Unit raise SchemaError {
  for unique in uniques {
    check_match(owner, "UniqueConstraint '\{unique.name}'", unique.where_clause)
  }
  for check in checks {
    if scalar_expr_is_deeper(check.expr, MAX_NESTED_EXPRESSIONS) {
      raise NestedTooDeep(
        owner~,
        part="CheckConstraint '\{check.name}'",
        limit=MAX_NESTED_EXPRESSIONS,
      )
    }
  }
  for index in indexes {
    check_match(owner, "IndexSpec '\{index.name}'", index.where_clause)
  }
}

///|
fn check_conditions(
  owner : String,
  conds : Conditions,
) -> Unit raise SchemaError {
  if conditions_are_deeper(conds, MAX_NESTED_CONDITIONS) {
    raise NestedTooDeep(owner~, part="conditions", limit=MAX_NESTED_CONDITIONS)
  }
  check_each_condition(owner, conds)
}

///|
fn check_each_condition(
  owner : String,
  conds : Conditions,
) -> Unit raise SchemaError {
  match conds {
    And(_, _) | Or(_, _) =>
      for term in conds.terms() {
        check_each_condition(owner, term)
      }
    Not(inner) => check_each_condition(owner, inner)
    Single(condition) => {
      check_match(owner, "Condition '\{condition.name}'", condition.predicate)
      check_locks(owner, condition.admission_snapshot)
    }
  }
}

///|
fn check_locks(
  owner : String,
  snapshot : AdmissionSnapshot?,
) -> Unit raise SchemaError {
  guard snapshot is Some(snapshot) else { return }
  for lock in snapshot.locks {
    if lock is MatchLock(record_name~, match_exp~, ..) {
      check_match(owner, "MatchLock on '\{record_name}'", Some(match_exp))
    }
  }
}

///|
fn check_patches(
  owner : String,
  patches : ReadOnlyArray[FieldPatchSpec],
) -> Unit raise SchemaError {
  for patch in patches {
    if patch_expr_is_deeper(patch.expr, MAX_NESTED_EXPRESSIONS) {
      raise NestedTooDeep(
        owner~,
        part="patch of '\{patch.property}'",
        limit=MAX_NESTED_EXPRESSIONS,
      )
    }
  }
}

///|
fn check_data_deps(
  owner : String,
  deps : ReadOnlyArray[DataDepSpec],
) -> Unit raise SchemaError {
  for dep in deps {
    if dep.dep is RecordDep(match_exp~, ..) {
      check_match(owner, "data_deps '\{dep.alias_name}'", match_exp)
    }
  }
}

///|
fn check_computation(
  owner : String,
  spec : ComputationSpec,
) -> Unit raise SchemaError {
  match spec {
    Count({ match_exp, .. })
    | Summation({ match_exp, .. })
    | WeightedSummation({ match_exp, .. })
    | Average({ match_exp, .. })
    | Every({ match_exp, .. })
    | Any({ match_exp, .. })
    | Min({ match_exp, .. })
    | Max({ match_exp, .. })
    | LatestBy({ match_exp, .. }) => check_match(owner, "match_exp", match_exp)
    Transform(_) | Lookup(_) => ()
    StateMachine(spec) =>
      for transfer in spec.transfers {
        check_match(owner, "trigger_match", transfer.trigger_match)
      }
    RecordStateMachine(spec) => {
      for rule in spec.initial_state_rules {
        check_match(owner, "initial_state_rules", Some(rule.0))
      }
      for transfer in spec.transfers {
        check_match(owner, "trigger_match", transfer.trigger_match)
        check_match(owner, "host_match", transfer.host_match)
        check_patches(owner, transfer.patch_fields)
      }
    }
    ScopedSequence(spec) => {
      check_match(owner, "match_exp", spec.match_exp)
      if spec.initialize_from is Some(from) {
        check_match(owner, "initialize_from", from.match_exp)
      }
    }
    RealTime(spec) => check_data_deps(owner, spec.data_deps)
    RealDictionary(spec) => check_data_deps(owner, spec.data_deps)
    Custom(spec) => check_data_deps(owner, spec.data_deps)
    KeyedProjection(spec) => {
      check_data_deps(owner, spec.data_deps)
      for source in spec.sources {
        check_match(owner, "source '\{source.alias_name}'", source.match_exp)
      }
    }
  }
}
