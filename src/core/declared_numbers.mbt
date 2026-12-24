// The numbers that a declaration compares a column with, or gives it. `Json` holds a number as a
// `Double`, and where it is no longer the integer that was written, only the text that was kept
// with it says so. A declaration whose number may be another one than its author wrote does not
// compile, nor one that no column of integers can hold or be asked for.

///|
/// Why `literal` is not a number to compare a column of `kind` with, or to give it. With
/// `held`, a column of integers holds it, or the database is asked for it there.
fn number_problem(
  kind : PropertyKind,
  literal : JsonLiteral,
  held : Bool,
) -> String? {
  guard literal.is_scalar() && literal.to_json() is Number(n, repr~) else {
    return None
  }
  let written = @text.number_text(n, repr)
  match kind {
    Scalar(Int | Timestamp | Decimal(..) | String | Id) if @text.may_be_rounded(
        n, repr,
      ) =>
      Some(
        "\{written} may be another number than the one written: beyond 2^53 a number of `Json` needs its text, `Json::number(n, repr=\"...\")`",
      )
    Scalar(Int | Timestamp) if held && !is_int64(written) =>
      Some("\{written} is no integer of 64 bits, as the column holds")
    _ => None
  }
}

///|
/// Whether a number is written that an `Int64` is.
fn is_int64(written : String) -> Bool {
  guard @text.without_exponent(written) is Some(fixed) else { return false }
  let number = DecimalValue::from_string(fixed) catch { _ => return false }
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
/// record leads to; a path that leads nowhere is refused elsewhere, or has no value.
fn BoolExp::number_problem(
  self : BoolExp,
  record_name : String,
  held : Bool,
  kind_of : (String, String) -> PropertyKind?,
) -> String? {
  let rest = [(record_name, self)]
  while rest.pop() is Some((record, exp)) {
    match exp {
      Atom(atom) => {
        let literals = match atom.op {
          Eq(literal)
          | Ne(literal)
          | Gt(literal)
          | Gte(literal)
          | Lt(literal)
          | Lte(literal) => [literal]
          In(literals) | NotIn(literals) => [..literals]
          IsNull | IsNotNull | Contains(_) | StartsWith(_) | EndsWith(_) => []
        }
        if kind_of(record, atom.key) is Some(kind) {
          for literal in literals {
            if number_problem(kind, literal, held) is Some(problem) {
              return Some("'\{atom.key}' is compared with a number: \{problem}")
            }
          }
        }
      }
      And(left, right) | Or(left, right) => {
        rest.push((record, right))
        rest.push((record, left))
      }
      Not(inner) => rest.push((record, inner))
      Exists(target_entity~, filter~, ..)
      | NotExists(target_entity~, filter~, ..) =>
        rest.push((target_entity, filter))
      // The id of a row, which is text.
      HierarchyMatch(root_id~, ..) =>
        if number_problem(Scalar(Id), root_id, held) is Some(problem) {
          return Some("the root of a hierarchy is a number: \{problem}")
        }
      True | False | FieldRef(..) => ()
    }
  }
  None
}

///|
/// Refuses the numbers of defaults and of the conditions that rows, locks and payloads are asked.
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
  let check = fn(
    record_name : String,
    exp : BoolExp?,
    refuse : (String) -> SchemaError,
  ) raise SchemaError {
    if exp is Some(exp) &&
      (
        idx.entity_map.contains(record_name) ||
        idx.relation_map.contains(record_name)
      ) &&
      exp.number_problem(record_name, true, of_record) is Some(problem) {
      raise refuse(problem)
    }
  }
  let check_record = fn(
    name : String,
    properties : ArrayView[Property],
    constraints : ReadOnlyArray[UniqueConstraint],
    indexes : ReadOnlyArray[IndexSpec],
  ) raise SchemaError {
    for property in properties {
      if property.default_value is Some(Literal(literal)) &&
        number_problem(property.kind, literal, true) is Some(problem) {
        raise InvalidPropertyType(
          property="\{name}.\{property.name}",
          type_name=if property.kind is Scalar(scalar) {
            scalar.as_str()
          } else {
            ""
          },
          detail="the default of the column is a number: \{problem}",
        )
      }
    }
    for unique in constraints {
      check(name, unique.where_clause, detail => {
        InvalidConstraint(owner=name, constraint=unique.name, detail~)
      })
    }
    for index in indexes {
      check(name, index.where_clause, detail => {
        InvalidIndex(owner=name, index=index.name, detail~)
      })
    }
  }
  for entity in schema.entities {
    check_record(
      entity.name,
      entity.declared_properties(),
      entity.constraints,
      entity.indexes,
    )
    if entity.filtered is Some(view) {
      check(entity.name, Some(view.match_exp), detail => {
        ConflictingDeclaration(kind="FilteredEntity", name=entity.name, detail~)
      })
    }
  }
  for relation in schema.relations {
    check_record(
      relation.name,
      relation.declared_properties(),
      relation.constraints,
      relation.indexes,
    )
    if relation.filtered is Some(view) {
      check(relation.name, Some(view.match_exp), detail => {
        ConflictingDeclaration(
          kind="FilteredRelation",
          name=relation.name,
          detail~,
        )
      })
    }
  }
  for timer in schema.scheduled_triggers {
    check(timer.host_entity, timer.match_exp, detail => {
      InvalidScheduledTrigger(trigger=timer.name, detail~)
    })
  }
  for process in schema.external_processes {
    for exp in [process.trigger_match, process.settle_host_match] {
      check(process.host_entity, exp, detail => {
        InvalidExternalProcess(process=process.name, detail~)
      })
    }
  }
  for interaction in schema.interactions {
    let refuse = (detail : String) => {
      SchemaError::InvalidInteraction(interaction=interaction.name, detail~)
    }
    let check_locks = fn(snapshot : AdmissionSnapshot?) raise SchemaError {
      guard snapshot is Some(snapshot) else { return }
      for lock in snapshot.locks {
        if lock is MatchLock(record_name~, match_exp~, ..) {
          check(record_name, Some(match_exp), refuse)
        }
      }
    }
    if interaction.data is Some({ record_name, policy: Some(policy), }) {
      check(record_name, policy.match_exp, refuse)
    }
    check_locks(interaction.admission_snapshot)
    let items : Map[String, PropertyKind] = Map([])
    if interaction.payload is Some(payload) {
      for item in payload.items {
        if item.item_type is Scalar(scalar) {
          items[item.name] = Scalar(scalar)
        }
      }
    }
    let of_payload = (_ : String, path : String) => {
      items.get(path.strip_prefix("payload.").unwrap_or(path).to_owned())
    }
    let rest = match schema.effective_conditions(interaction.name) {
      Some(conditions) => [conditions]
      None => []
    }
    while rest.pop() is Some(conditions) {
      match conditions {
        Single(condition) => {
          check_locks(condition.admission_snapshot)
          // It is asked in memory, where a number need not be one that a column holds.
          if condition.predicate is Some(exp) &&
            exp.number_problem("", false, of_payload) is Some(problem) {
            raise refuse("the condition '\{condition.name}': \{problem}")
          }
        }
        And(left, right) | Or(left, right) => {
          rest.push(right)
          rest.push(left)
        }
        Not(inner) => rest.push(inner)
      }
    }
  }
}
