// Of two external processes that start from the same state of one row, one must not move the state
// while the other is to run. `processes_over_together_test.mbt` has the cases.

///|
/// An attempt is over once the row has left the state it started from (or one that its own
/// `on_started` sets), and the handler of an attempt that is over is not called. So where one process
/// moves the state as it starts or completes, another that started from that state does nothing.
///
/// Refused where the declarations show a row that starts both; `trigger_interaction_names` do not
/// keep them apart, as entering the state starts a process whatever the interaction. Accepted is what
/// they do not show: a condition over a relation, on a column that a declaration writes or on one
/// that a constraint of the host speaks of, or a state that a handler answers. So is a process that
/// moves the state only when it fails, expires or is cancelled: as long as all goes well both are
/// done.
fn validate_processes_of_one_state(
  schema : Schema,
  idx : SchemaIndex,
) -> Unit raise SchemaError {
  for over in schema.external_processes {
    guard (over.state_property, over.trigger_state)
      is (Some(column), Some(state)) else {
      continue
    }
    let in_flight = [state]
    for patch in over.on_started {
      if patch.property == column &&
        patch.expr
        is (Literal({ value: String(started), }) | Scalar(StringLit(started))) {
        in_flight.push(started)
      }
    }
    for mover in schema.external_processes {
      if mover.name == over.name {
        continue
      }
      guard mover.moves_state(column, in_flight) is Some((result, to)) else {
        continue
      }
      let records = concrete_records(schema, over.host_entity)
      for record in concrete_records(schema, mover.host_entity) {
        if !records.contains(record) {
          continue
        }
        let column_of = name => {
          if name == column {
            column_declarations(record, name, idx).get(0)
          } else {
            column_with_free_values(schema, record, name, idx)
          }
        }
        let started = mover.starts_when(schema, record)
        if started.pins(column, state) &&
          show_a_row_of_all(
            [started, over.starts_when(schema, record)],
            column_of,
          ) {
          raise SchemaError::InvalidExternalProcess(
            process=over.name,
            detail="'\{mover.name}' starts from the same state '\{state}' of '\{record}.\{column}', and its \{result} sets the state to \{to}: '\{over.name}' then counts as over, its handler is not called and what it answers is not written. Give each a state_property of its own, or start '\{over.name}' from the state '\{mover.name}' leaves behind, or keep them apart by trigger_match, with conditions that no row meets both of",
          )
        }
      }
    }
  }
}

///|
/// The column of the record, if a row may have any value in it beside any in the others. Not so where
/// a declaration writes the column (a computation, a process, a timer), as with the result of one
/// process that another waits for, or where a `CheckConstraint` speaks of it: which values it has is
/// then not looked into. The state itself is not asked for here, as a process starts from it.
fn column_with_free_values(
  schema : Schema,
  record : String,
  name : String,
  idx : SchemaIndex,
) -> Property? {
  guard schema.find_entity(record) is Some(host) else { return None }
  if schema.is_derived_field(record, name) {
    return None
  }
  if host.check_constraints
    .iter()
    .any(check => check.expr.referenced_columns().contains(name)) {
    return None
  }
  match column_declarations(record, name, idx) {
    [declared, ..] => {
      let required = host.non_null_constraints
        .iter()
        .any(it => it.property == name)
      Some({ ..declared, nullable: declared.nullable && !required, })
    }
    [] if name == "id" => Some(Property::id("id", nullable=false))
    _ => None
  }
}

///|
/// Whether the process sets the state to a text that is not one of `but`, or to none, when it starts
/// or completes: which of the two, and what it sets it to.
fn ExternalProcessSpec::moves_state(
  self : ExternalProcessSpec,
  column : String,
  but : Array[String],
) -> (String, String)? {
  for
    result in [
      ("on_started", self.on_started),
      ("on_completed", self.on_completed),
    ] {
    for patch in result.1 {
      if patch.property == column {
        for state in states_set(patch.expr) {
          match state {
            Some(state) =>
              if !but.contains(state) {
                return Some((result.0, "'\{state}'"))
              }
            None => return Some((result.0, "none"))
          }
        }
      }
    }
  }
  None
}

///|
/// The states the expression can give as it is written, `None` for no state.
fn states_set(expr : FieldPatchExpr) -> Array[String?] {
  match expr {
    Literal({ value: String(state), }) => [Some(state)]
    Literal({ value: Null, }) | Null => [None]
    If(then_expr~, else_expr~, ..) =>
      [..states_set(then_expr), ..states_set(else_expr)]
    Scalar(expr) => scalar_states_set(expr)
    _ => []
  }
}

///|
fn scalar_states_set(expr : ScalarExpr) -> Array[String?] {
  match expr {
    StringLit(state) => [Some(state)]
    NullLit => [None]
    If(then_expr~, else_expr~, ..) =>
      [..scalar_states_set(then_expr), ..scalar_states_set(else_expr)]
    _ => []
  }
}

///|
/// What is true of a row of `record` when it starts the process.
fn ExternalProcessSpec::starts_when(
  self : ExternalProcessSpec,
  schema : Schema,
  record : String,
) -> BoolExp {
  let in_state = match (self.state_property, self.trigger_state) {
    (Some(column), Some(state)) =>
      BoolExp::atom(column, MatchOp::eq(Json::string(state)))
    _ => True
  }
  And(
    rows_among(schema, self.host_entity, record),
    And(in_state, self.trigger_match.unwrap_or(True)),
  )
}

///|
/// What is true of the rows of `record` that are also rows of the entity `name`: `record` itself, a
/// view that comes down to it, or an entity that merges it.
fn rows_among(schema : Schema, name : String, record : String) -> BoolExp {
  if name == record {
    return True
  }
  guard schema.find_entity(name) is Some(entity) else { return False }
  match (entity.filtered, entity.merged) {
    (Some(view), _) =>
      And(rows_among(schema, view.base_entity, record), view.match_exp)
    (_, Some(merged)) =>
      merged.input_entities
      .iter()
      .fold(init=False, (rows, input) => {
        Or(rows, rows_among(schema, input, record))
      })
    _ => False
  }
}

///|
/// Whether the condition says itself that the column has the state.
fn BoolExp::pins(self : BoolExp, column : String, state : String) -> Bool {
  match self {
    Atom({ key, op: Eq({ value: String(only), }), }) =>
      key == column && only == state
    Atom({ key, op: In(only), }) =>
      key == column &&
      only.iter().all(it => it.value is String(one) && one == state)
    And(_, _) => self.terms().any(term => term.pins(column, state))
    Or(_, _) => self.terms().iter().all(term => term.pins(column, state))
    False => true
    _ => false
  }
}
