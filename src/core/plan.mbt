///|
/// Statically inferred execution mode for an `Interaction` (Pass 1).
#derive(Eq, Debug)
pub(all) enum ExecutionMode {
  ReadOnlyQuery
  TransactionalRead
  TransactionalWrite
}

///|
/// Statically inferred transaction isolation level (Pass 6).
#derive(Eq, Debug)
pub(all) enum ExecutionIsolation {
  ReadOnly
  ReadCommitted
  Serializable
}

///|
/// Per-interaction static compilation plan produced by Passes 1, 2, 4, and 6.
#derive(Eq, Debug)
pub(all) struct InteractionExecutionPlan {
  interaction_name : String
  action_kind : ActionKind
  visibility : InteractionVisibility
  persistence : EventPersistence
  read_consistency : ReadConsistency
  execution_mode : ExecutionMode
  persist_interaction_event : Bool
  emit_telemetry : Bool
  capture_result_ids : Bool
  audit_retention_ttl_ms : Int64?
  run_retention_hook : Bool
  skip_scheduler_wakeup : Bool
  isolation : ExecutionIsolation
  route_to_read_replica : Bool
  direct_subscriber_ids : ReadOnlyArray[String]
  reachable_computation_ids : ReadOnlyArray[String]
  redacted_payload_items : ReadOnlyArray[String]
  payload_secrets : PayloadSecrets
  external_blob_payload_items : ReadOnlyArray[String]
  retain_payload_after_commit : Bool
}

///|
/// Per-event-source static compilation plan produced by Passes 1, 2, and 6.
#derive(Eq, Debug)
pub(all) struct EventSourceExecutionPlan {
  event_source_name : String
  entity_name : String
  persistence : EventPersistence
  persist_event : Bool
  emit_telemetry : Bool
  skip_scheduler_wakeup : Bool
  isolation : ExecutionIsolation
  reachable_computation_ids : ReadOnlyArray[String]
  payload_secrets : PayloadSecrets
}

///|
/// Single record-level mutation subscription descriptor extracted by Pass 2.
/// Empty `watched_fields` means any field change on `(record_name, mutation_kind)`.
#derive(Eq, Debug)
pub(all) struct RecordMutationWatch {
  record_name : String
  mutation_kind : MutationEventKind
  watched_fields : ReadOnlyArray[String]
}

///|
/// Four-dimensional routing descriptor for a single normalized `ComputationBinding` (Pass 2).
#derive(Eq, Debug)
pub(all) struct ComputationRoutingPlan {
  binding_id : String
  target : BindingTarget
  interaction_names : ReadOnlyArray[String]
  wildcard_interaction : Bool
  record_watches : ReadOnlyArray[RecordMutationWatch]
}

///|
/// Extracted `@pii` subject ownership entry for a record column (Pass 4).
#derive(Eq, Debug)
pub(all) struct PiiFieldBinding {
  column : String
  subject_kind : String
  subject_key_path : String
}

///|
/// Extracted `@storageMode(ExternalBlobRef)` descriptor for a record column (Pass 4).
#derive(Eq, Debug)
pub(all) struct ExternalBlobColumn {
  column : String
  max_inline_bytes : Int32
}

///|
/// Per-entity/relation static analysis plan produced by Passes 3 and 4.
#derive(Eq, Debug)
pub(all) struct RecordAnalysisPlan {
  record_name : String
  is_relation : Bool
  live_old_columns : ReadOnlyArray[String]
  requires_full_old_record_snapshot : Bool
  redacted_secret_columns : ReadOnlyArray[String]
  pii_bindings : ReadOnlyArray[PiiFieldBinding]
  external_blob_columns : ReadOnlyArray[ExternalBlobColumn]
}

///|
/// Automatically synthesized secondary index with human-readable provenance reason (Pass 5).
#derive(Eq, Debug)
pub(all) struct InferredIndexSpec {
  owner_record : String
  is_relation : Bool
  index : IndexSpec
  reason : String
}

///|
/// Strictly acyclic static compilation output of `Schema::compile`.
/// Holds zero back-references to `Schema`, `Entity`, or `Relation` (Perceus cycle-free).
/// The kernel goes by the value in the schema, not a copy. Nothing in it can be changed.
#derive(Eq, Debug)
pub(all) struct CompiledSchemaPlan {
  interaction_plans : ReadOnlyArray[InteractionExecutionPlan]
  event_source_plans : ReadOnlyArray[EventSourceExecutionPlan]
  computation_routes : ReadOnlyArray[ComputationRoutingPlan]
  record_plans : ReadOnlyArray[RecordAnalysisPlan]
  /// The records that have secrets in their JSON, by the numbers `PayloadItemSecrets` and
  /// `RelationToSecret` have of them.
  secret_records : ReadOnlyArray[SecretRecord]
  inferred_indexes : ReadOnlyArray[InferredIndexSpec]
  topological_order : ReadOnlyArray[String]
  /// The computations that have to run at `Serializable`: those that declare
  /// `requires_serializable`, and every data-track `Transform`. A transaction that comes to run
  /// one of them at less is run again at `Serializable`. A registered action handler may write
  /// any record, so a dispatch with one is begun at `Serializable` when there is any here.
  /// They are named as everywhere in the plan, by `ComputationBinding::id`.
  serializable_computation_ids : ReadOnlyArray[String]
}

///|
pub fn CompiledSchemaPlan::empty() -> CompiledSchemaPlan {
  {
    interaction_plans: [],
    event_source_plans: [],
    computation_routes: [],
    record_plans: [],
    secret_records: [],
    inferred_indexes: [],
    topological_order: [],
    serializable_computation_ids: [],
  }
}

///|
/// Those of `reachable` that have to run at `Serializable`.
fn CompiledSchemaPlan::raised_by(
  self : CompiledSchemaPlan,
  reachable : ReadOnlyArray[String],
) -> Array[String] {
  let out : Array[String] = []
  for id in reachable {
    if self.serializable_computation_ids.contains(id) {
      out.push(id)
    }
  }
  out
}

///|
pub fn CompiledSchemaPlan::find_interaction_plan(
  self : CompiledSchemaPlan,
  interaction_name : String,
) -> InteractionExecutionPlan? {
  for p in self.interaction_plans {
    if p.interaction_name == interaction_name {
      return Some(p)
    }
  }
  None
}

///|
pub fn CompiledSchemaPlan::find_event_source_plan(
  self : CompiledSchemaPlan,
  event_source_name : String,
) -> EventSourceExecutionPlan? {
  for p in self.event_source_plans {
    if p.event_source_name == event_source_name {
      return Some(p)
    }
  }
  None
}

///|
pub fn CompiledSchemaPlan::find_record_plan(
  self : CompiledSchemaPlan,
  record_name : String,
) -> RecordAnalysisPlan? {
  for p in self.record_plans {
    if p.record_name == record_name {
      return Some(p)
    }
  }
  None
}

///|
pub fn CompiledSchemaPlan::find_computation_route(
  self : CompiledSchemaPlan,
  binding_id : String,
) -> ComputationRoutingPlan? {
  for r in self.computation_routes {
    if r.binding_id == binding_id {
      return Some(r)
    }
  }
  None
}

///|
pub fn CompiledSchemaPlan::subscribers_for_interaction(
  self : CompiledSchemaPlan,
  interaction_name : String,
) -> Array[String] {
  match self.find_interaction_plan(interaction_name) {
    Some(p) => [..p.direct_subscriber_ids]
    None => []
  }
}

///|
pub fn CompiledSchemaPlan::live_old_columns_for(
  self : CompiledSchemaPlan,
  record_name : String,
) -> Array[String] {
  match self.find_record_plan(record_name) {
    Some(r) => [..r.live_old_columns]
    None => []
  }
}

///|
pub fn CompiledSchemaPlan::pii_bindings_for_subject(
  self : CompiledSchemaPlan,
  subject_kind : String,
) -> Array[(String, PiiFieldBinding)] {
  let out : Array[(String, PiiFieldBinding)] = []
  for r in self.record_plans {
    for pii in r.pii_bindings {
      if pii.subject_kind == subject_kind {
        out.push((r.record_name, pii))
      }
    }
  }
  out
}

///|
pub fn CompiledSchemaPlan::inferred_indexes_for(
  self : CompiledSchemaPlan,
  record_name : String,
) -> Array[InferredIndexSpec] {
  let out : Array[InferredIndexSpec] = []
  for idx in self.inferred_indexes {
    if idx.owner_record == record_name {
      out.push(idx)
    }
  }
  out
}

///|
/// Returns the sorted binding IDs of computations registered as wildcard
/// `_InteractionEvent_` listeners. Any non-empty list forces all `Auto`
/// interactions sharing `_InteractionEvent_` to persist events instead of
/// taking the zero-write `ReadOnlyQuery` fast path.
pub fn CompiledSchemaPlan::wildcard_interaction_listeners(
  self : CompiledSchemaPlan,
) -> Array[String] {
  let out : Array[String] = []
  for cr in self.computation_routes {
    if cr.wildcard_interaction {
      out.push(cr.binding_id)
    }
  }
  out.sort_by(fn(a, b) { a.lexical_compare(b) })
  out
}

///|
/// Renders a deterministic, human-readable diagnostic summary of this compiled schema plan
/// covering all 6 backward-inference passes.
pub fn CompiledSchemaPlan::explain(self : CompiledSchemaPlan) -> String {
  let buf = StringBuilder()
  buf.write_string("CompiledSchemaPlan(\n")
  buf.write_string("  interactions: ")
  buf.write_string(self.interaction_plans.length().to_string())
  buf.write_string("\n")
  for p in self.interaction_plans {
    buf.write_string("    - ")
    buf.write_string(p.interaction_name)
    buf.write_string(" mode=")
    match p.execution_mode {
      ReadOnlyQuery => buf.write_string("ReadOnlyQuery")
      TransactionalRead => buf.write_string("TransactionalRead")
      TransactionalWrite => buf.write_string("TransactionalWrite")
    }
    buf.write_string(" persist=")
    buf.write_string(p.persist_interaction_event.to_string())
    buf.write_string(" telemetry=")
    buf.write_string(p.emit_telemetry.to_string())
    buf.write_string(" isolation=")
    match p.isolation {
      ReadOnly => buf.write_string("ReadOnly")
      ReadCommitted => buf.write_string("ReadCommitted")
      Serializable => buf.write_string("Serializable")
    }
    buf.write_string(" raised_by=[")
    buf.write_string(self.raised_by(p.reachable_computation_ids).join(", "))
    buf.write_string("]")
    buf.write_string(" replica=")
    buf.write_string(p.route_to_read_replica.to_string())
    buf.write_string(" skip_scheduler=")
    buf.write_string(p.skip_scheduler_wakeup.to_string())
    buf.write_string(" subscribers=[")
    buf.write_string(p.direct_subscriber_ids.join(", "))
    buf.write_string("] reachable=[")
    buf.write_string(p.reachable_computation_ids.join(", "))
    buf.write_string("] retain_payload=")
    buf.write_string(p.retain_payload_after_commit.to_string())
    buf.write_string("\n")
  }
  buf.write_string("  event_sources: ")
  buf.write_string(self.event_source_plans.length().to_string())
  buf.write_string("\n")
  for es in self.event_source_plans {
    buf.write_string("    - ")
    buf.write_string(es.event_source_name)
    buf.write_string(" entity=")
    buf.write_string(es.entity_name)
    buf.write_string(" persist=")
    buf.write_string(es.persist_event.to_string())
    buf.write_string(" telemetry=")
    buf.write_string(es.emit_telemetry.to_string())
    buf.write_string(" isolation=")
    match es.isolation {
      ReadOnly => buf.write_string("ReadOnly")
      ReadCommitted => buf.write_string("ReadCommitted")
      Serializable => buf.write_string("Serializable")
    }
    buf.write_string(" raised_by=[")
    buf.write_string(self.raised_by(es.reachable_computation_ids).join(", "))
    buf.write_string("]")
    buf.write_string(" skip_scheduler=")
    buf.write_string(es.skip_scheduler_wakeup.to_string())
    buf.write_string(" reachable=[")
    buf.write_string(es.reachable_computation_ids.join(", "))
    buf.write_string("]\n")
  }
  buf.write_string("  computation_routes: ")
  buf.write_string(self.computation_routes.length().to_string())
  buf.write_string("\n")
  for cr in self.computation_routes {
    buf.write_string("    - ")
    buf.write_string(cr.binding_id)
    buf.write_string(" interactions=[")
    buf.write_string(cr.interaction_names.join(", "))
    buf.write_string("] wildcard=")
    buf.write_string(cr.wildcard_interaction.to_string())
    buf.write_string(" watches=")
    buf.write_string(cr.record_watches.length().to_string())
    buf.write_string("\n")
  }
  let wildcard_listeners = self.wildcard_interaction_listeners()
  buf.write_string("  wildcard_interaction_listeners: [")
  buf.write_string(wildcard_listeners.join(", "))
  buf.write_string("]\n")
  buf.write_string("  records: ")
  buf.write_string(self.record_plans.length().to_string())
  buf.write_string("\n")
  for r in self.record_plans {
    buf.write_string("    - ")
    buf.write_string(r.record_name)
    buf.write_string(" live_old=[")
    buf.write_string(r.live_old_columns.join(", "))
    buf.write_string("] full_old=")
    buf.write_string(r.requires_full_old_record_snapshot.to_string())
    buf.write_string(" secrets=[")
    buf.write_string(r.redacted_secret_columns.join(", "))
    buf.write_string("] pii=")
    buf.write_string(r.pii_bindings.length().to_string())
    buf.write_string(" blobs=")
    buf.write_string(r.external_blob_columns.length().to_string())
    buf.write_string("\n")
  }
  buf.write_string("  inferred_indexes: ")
  buf.write_string(self.inferred_indexes.length().to_string())
  buf.write_string("\n")
  for idx in self.inferred_indexes {
    buf.write_string("    - ")
    buf.write_string(idx.owner_record)
    buf.write_string("(")
    buf.write_string(idx.index.columns.join(", "))
    buf.write_string(") [")
    buf.write_string(idx.reason)
    buf.write_string("]\n")
  }
  buf.write_string("  topological_order: [")
  buf.write_string(self.topological_order.join(", "))
  buf.write_string("]\n")
  buf.write_string("  serializable_computations: [")
  buf.write_string(self.serializable_computation_ids.join(", "))
  buf.write_string("]")
  buf.write_string("\n")
  buf.write_string(")")
  buf.to_string()
}
