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
  direct_subscriber_ids : Array[String]
  reachable_computation_ids : Array[String]
  redacted_payload_items : Array[String]
  external_blob_payload_items : Array[String]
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
  reachable_computation_ids : Array[String]
}

///|
/// Single record-level mutation subscription descriptor extracted by Pass 2.
/// Empty `watched_fields` means any field change on `(record_name, mutation_kind)`.
#derive(Eq, Debug)
pub(all) struct RecordMutationWatch {
  record_name : String
  mutation_kind : MutationEventKind
  watched_fields : Array[String]
}

///|
/// Four-dimensional routing descriptor for a single normalized `ComputationBinding` (Pass 2).
#derive(Eq, Debug)
pub(all) struct ComputationRoutingPlan {
  binding_id : String
  target : BindingTarget
  interaction_names : Array[String]
  wildcard_interaction : Bool
  record_watches : Array[RecordMutationWatch]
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
  live_old_columns : Array[String]
  requires_full_old_record_snapshot : Bool
  redacted_secret_columns : Array[String]
  pii_bindings : Array[PiiFieldBinding]
  external_blob_columns : Array[ExternalBlobColumn]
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
/// Immutable, strictly acyclic static compilation output of `Schema::compile`.
/// Holds zero back-references to `Schema`, `Entity`, or `Relation` (Perceus cycle-free).
#derive(Eq, Debug)
pub(all) struct CompiledSchemaPlan {
  interaction_plans : Array[InteractionExecutionPlan]
  event_source_plans : Array[EventSourceExecutionPlan]
  computation_routes : Array[ComputationRoutingPlan]
  record_plans : Array[RecordAnalysisPlan]
  inferred_indexes : Array[InferredIndexSpec]
  topological_order : Array[String]
}

///|
pub fn CompiledSchemaPlan::empty() -> CompiledSchemaPlan {
  {
    interaction_plans: [],
    event_source_plans: [],
    computation_routes: [],
    record_plans: [],
    inferred_indexes: [],
    topological_order: [],
  }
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
/// Renders a deterministic, human-readable diagnostic summary of this compiled schema plan.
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
    buf.write_string(" isolation=")
    match p.isolation {
      ReadOnly => buf.write_string("ReadOnly")
      ReadCommitted => buf.write_string("ReadCommitted")
      Serializable => buf.write_string("Serializable")
    }
    buf.write_string(" replica=")
    buf.write_string(p.route_to_read_replica.to_string())
    buf.write_string(" skip_scheduler=")
    buf.write_string(p.skip_scheduler_wakeup.to_string())
    buf.write_string("\n")
  }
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
    buf.write_string("]\n")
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
  buf.write_string(")")
  buf.to_string()
}
