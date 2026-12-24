///|
/// Where the schema can tell that a value is copied as it is.
priv struct CopiedFrom {
  record : String
  path : String
  /// The operations whose events it is copied from; those of the record where it is not said.
  operations : Array[String]?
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
    out.push({ record: host, path, operations: None, })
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
  let copies_reference = (from : CopiedFrom) => {
    let steps = split_dotted_segments(from.path)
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
        .any(interaction => {
          records.contains(interaction.event_entity_name) &&
          interaction_filter_matches(from.operations, interaction.name) &&
          interaction.payload is Some(payload) &&
          payload.items
          .iter()
          .any(one => one.name == item && one.storage_mode is ExternalBlobRef(_))
        })
    }
    let mut record = from.record
    for i, step in steps {
      if i == steps.length() - 1 {
        return kept_outside(record, step)
      }
      guard idx.entity_rel_props.get(record) is Some(relations) &&
        relations.get(step) is Some(name) &&
        idx.relation_map.get(name) is Some(relation) else {
        return false
      }
      record = if relation.source == record && relation.source_property == step {
        relation.target
      } else {
        relation.source
      }
    }
    false
  }
  // Why one of `copied` must not be written to `property` of `record`, or to the dictionary where
  // there is no record.
  let refused = (
    what : String,
    copied : ArrayView[CopiedFrom],
    record : String?,
    property : String,
  ) => {
    guard copied.iter().find_first(copies_reference) is Some(from) else {
      return None
    }
    if record is Some(record) && kept_outside(record, property) {
      return None
    }
    let target = match record {
      Some(record) => "\{record}.\{property}"
      None => property
    }
    Some(
      "\{what} copies '\{from.record}.\{from.path}', which is declared ExternalBlobRef, into '\{target}', which is not",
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
      let copied : Array[CopiedFrom] = [
        {
          record,
          path,
          operations: extract_constrained_interaction_names(match_exp),
        },
      ]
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
                  operations: None,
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
                operations: extract_constrained_interaction_names(
                  transfer.trigger_match,
                ),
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
            Some({ record: host, path, operations: None, })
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
