///|
/// Where the schema can tell that a value is copied as it is.
priv struct CopiedFrom {
  record : String
  path : String
  /// Where the record is an event: what it has to meet to be copied from.
  condition : BoolExp?
}

///|
/// Whether an event of the interaction `name` meets `condition`; `None` where its name alone does not
/// tell.
fn met_by_interaction(condition : BoolExp, name : String) -> Bool? {
  let same = (literal : JsonLiteral) => literal.value == Json::string(name)
  let known = (literal : JsonLiteral) => !(literal.value is Null)
  match condition {
    True => Some(true)
    False => Some(false)
    Atom({ key: "interaction_name" | "record.interaction_name", op, }) =>
      match op {
        Eq(literal) if known(literal) => Some(same(literal))
        Ne(literal) if known(literal) => Some(!same(literal))
        In(literals) if literals.iter().all(known) =>
          Some(literals.iter().any(same))
        NotIn(literals) if literals.iter().all(known) =>
          Some(!literals.iter().any(same))
        _ => None
      }
    And(_, _) =>
      condition.fold_terms(one => met_by_interaction(one, name), (l, r) => {
        match (l, r) {
          (Some(false), _) | (_, Some(false)) => Some(false)
          (Some(true), Some(true)) => Some(true)
          _ => None
        }
      })
    Or(_, _) =>
      condition.fold_terms(one => met_by_interaction(one, name), (l, r) => {
        match (l, r) {
          (Some(true), _) | (_, Some(true)) => Some(true)
          (Some(false), Some(false)) => Some(false)
          _ => None
        }
      })
    Not(one) => met_by_interaction(one, name).map(met => !met)
    Atom(_) | FieldRef(..) | HierarchyMatch(..) | Exists(..) | NotExists(..) =>
      None
  }
}

///|
/// The columns that `expr` may give as they are.
fn columns_given_by(expr : ScalarExpr, out : Array[String]) -> Unit {
  match expr {
    Column(name) => out.push(name)
    Coalesce(all) =>
      for one in all {
        columns_given_by(one, out)
      }
    If(then_expr~, else_expr~, ..) => {
      columns_given_by(then_expr, out)
      columns_given_by(else_expr, out)
    }
    IntLit(_)
    | FloatLit(_)
    | DecimalLit(_)
    | StringLit(_)
    | BoolLit(_)
    | NullLit
    | Neg(_)
    | Abs(_)
    | Binary(..)
    | Compare(..)
    | And(_, _)
    | Or(_, _)
    | Not(_)
    | IsNull(_)
    | IsNotNull(_) => ()
  }
}

///|
/// What `expr` may give as it is: columns of the `host`, and what `of_event` finds at a path of the
/// event.
fn copied_by_patch(
  host : String,
  expr : FieldPatchExpr,
  of_event : (String) -> CopiedFrom?,
  out : Array[CopiedFrom],
) -> Unit {
  let of_host = (path : String) => {
    out.push({ record: host, path, condition: None, })
  }
  match expr {
    HostField(field) => of_host(field)
    EventPath(path) => if of_event(path) is Some(from) { out.push(from) }
    Scalar(scalar) => {
      let columns = []
      columns_given_by(scalar, columns)
      columns.each(of_host)
    }
    If(then_expr~, else_expr~, ..) => {
      copied_by_patch(host, then_expr, of_event, out)
      copied_by_patch(host, else_expr, of_event, out)
    }
    Literal(_)
    | DecimalLiteral(_)
    | Null
    | NowMs
    | OutcomePath(_)
    | IncrementInt(..)
    | AddInt(..)
    | SubInt(..)
    | AddDecimal(..)
    | SubDecimal(..) => ()
  }
}

///|
/// Refuses the declarations that copy what is declared `ExternalBlobRef` into a place that is not.
/// What is copied is the reference, and only where one is declared is it looked for before the
/// content is deleted. What a callback copies is not known here: that is refused when it is written.
fn validate_external_content_copies(
  schema : Schema,
  idx : SchemaIndex,
) -> Unit raise SchemaError {
  // A view has what is declared for the records it is made of.
  let declared : Map[String, Array[String]] = Map([])
  let kept_outside = (record : String, column : String) => {
    declared
    .get_or_init(record, () => {
      let (_, _, columns) = collect_pass4_annotations_for_record(
        record,
        idx.relation_map.contains(record),
        idx,
      )
      columns.map(one => one.column)
    })
    .contains(column)
  }
  // Who declares it, if what is copied is a reference.
  let declared_by = (from : CopiedFrom) => {
    let steps = split_dotted_segments(strip_event_record_prefix(from.path))
    if steps is ["payload" | "payload_json", item] {
      let records = [from.record]
      collect_concrete_entity_roots(
        from.record,
        idx.entity_map,
        Map([]),
        records,
      )
      return schema.interactions
        .iter()
        .find_first(interaction => {
          records.contains(interaction.event_entity_name) &&
          from.condition.bind(condition => {
            met_by_interaction(condition, interaction.name)
          }) !=
          Some(false) &&
          interaction.payload is Some(payload) &&
          payload.items
          .iter()
          .any(one => one.name == item && one.storage_mode is ExternalBlobRef(_))
        })
        .map(interaction => Some(interaction.name))
    }
    let of_column = match idx.relation_map.get(from.record) {
      None =>
        match steps {
          // A row may be named as an end of the links it is found by.
          [column] | ["source" | "target", column] =>
            kept_outside(from.record, column)
          _ => false
        }
      Some(relation) =>
        match steps {
          ["source", column] => kept_outside(relation.source, column)
          ["target", column] => kept_outside(relation.target, column)
          [column] | ["link" | "&", column] => kept_outside(from.record, column)
          _ => false
        }
    }
    if of_column {
      Some(None)
    } else {
      None
    }
  }
  // Why one of `copied` must not be written to `property` of `record`, or to the dictionary where
  // there is no record.
  let refused = (
    what : String,
    copied : ArrayView[CopiedFrom],
    record : String?,
    property : String,
  ) => {
    guard copied
      .iter()
      .filter_map(from => declared_by(from).map(by => (from, by)))
      .head()
      is Some((from, by)) else {
      return None
    }
    if record is Some(record) && kept_outside(record, property) {
      return None
    }
    let target = match record {
      Some(record) => "\{record}.\{property}"
      None => property
    }
    let (by, remedy) = match by {
      Some(interaction) =>
        (
          " by the interaction '\{interaction}'",
          ": if it is not to be copied from that one, say so of \"interaction_name\" in the condition",
        )
      None => ("", "")
    }
    Some(
      "\{what} copies '\{from.record}.\{from.path}', which is declared ExternalBlobRef\{by}, into '\{target}', which is not\{remedy}",
    )
  }
  for binding in schema.computation_bindings {
    let check = (
      what : String,
      copied : ArrayView[CopiedFrom],
      record : String?,
      property : String,
    ) => {
      if refused(what, copied, record, property) is Some(detail) {
        raise SchemaError::InvalidComputation(
          owner=binding_owner_display(binding.target),
          detail~,
        )
      }
    }
    let check_value = (
      what : String,
      record : String,
      path : String,
      match_exp : BoolExp?,
    ) => {
      let copied : Array[CopiedFrom] = [{ record, path, condition: match_exp, }]
      match binding.target {
        Global(name) => check(what, copied, None, name)
        Property(record~, property~) =>
          check(what, copied, Some(record), property)
        Entity(_) | Relation(_) | Properties(..) => ()
      }
    }
    match binding.spec {
      Lookup(l) =>
        if binding_owner_record(binding.target) is Some(host) {
          for one in l.projections {
            check(
              "Lookup",
              [
                {
                  record: l.target_entity,
                  path: one.target_property,
                  condition: None,
                },
              ],
              Some(host),
              one.host_property,
            )
          }
        }
      Min(m) => check_value("Min", m.record_name, m.value_field, m.match_exp)
      Max(m) => check_value("Max", m.record_name, m.value_field, m.match_exp)
      LatestBy(l) =>
        check_value("LatestBy", l.record_name, l.value_field, l.match_exp)
      RecordStateMachine(s) =>
        if binding_owner_record(binding.target) is Some(host) {
          for transfer in s.transfers {
            let of_event = (path : String) => {
              Some(CopiedFrom::{
                record: transfer.trigger_record,
                path: strip_event_record_prefix(path),
                condition: transfer.trigger_match,
              })
            }
            for patch in transfer.patch_fields {
              let copied = []
              copied_by_patch(host, patch.expr, of_event, copied)
              check("RecordStateMachine", copied, Some(host), patch.property)
            }
          }
        }
      Count(_)
      | Summation(_)
      | WeightedSummation(_)
      | Average(_)
      | Every(_)
      | Any(_)
      | Transform(_)
      | StateMachine(_)
      | RealTime(_)
      | ScopedSequence(_)
      | RealDictionary(_)
      | Custom(_)
      | KeyedProjection(_) => ()
    }
  }
  for trigger in schema.scheduled_triggers {
    let host = trigger.host_entity
    for patch in trigger.on_due_patches {
      let copied = []
      copied_by_patch(
        host,
        patch.expr,
        path => {
          // The event of a timer has the fields of the host that the timer was told to keep.
          if trigger.payload_fields.contains(path) {
            Some({ record: host, path, condition: None, })
          } else {
            None
          }
        },
        copied,
      )
      if refused("on_due_patches", copied, Some(host), patch.property)
        is Some(detail) {
        raise SchemaError::InvalidScheduledTrigger(
          trigger=trigger.name,
          detail~,
        )
      }
    }
  }
  for process in schema.external_processes {
    let host = process.host_entity
    for
      hook in [
        ("on_started", process.on_started),
        ("on_completed", process.on_completed),
        ("on_failed", process.on_failed),
        ("on_cancelled", process.on_cancelled),
        ("on_expired", process.on_expired),
      ] {
      let (name, patches) = hook
      for patch in patches {
        let copied = []
        copied_by_patch(host, patch.expr, _ => None, copied)
        if refused(name, copied, Some(host), patch.property) is Some(detail) {
          raise SchemaError::InvalidExternalProcess(
            process=process.name,
            detail~,
          )
        }
      }
    }
  }
}
