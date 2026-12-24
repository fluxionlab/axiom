///|
/// Pure immutable expression AST for deterministic multi-column field patches
/// in `ExternalProcessSpec`, `ScheduledTriggerSpec`, and `RecordStateMachineSpec`.
#derive(Eq, Debug)
pub(all) enum FieldPatchExpr {
  Literal(JsonLiteral)
  DecimalLiteral(DecimalValue)
  Null
  NowMs
  OutcomePath(String)
  HostField(String)
  EventPath(String)
  IncrementInt(field~ : String, delta~ : Int64)
  AddInt(field~ : String, delta_expr~ : FieldPatchExpr)
  SubInt(field~ : String, delta_expr~ : FieldPatchExpr)
  AddDecimal(field~ : String, delta_expr~ : FieldPatchExpr)
  SubDecimal(field~ : String, delta_expr~ : FieldPatchExpr)
  If(
    cond~ : ScalarExpr,
    then_expr~ : FieldPatchExpr,
    else_expr~ : FieldPatchExpr,
  )
  Scalar(ScalarExpr)
}

///|
pub fn FieldPatchExpr::literal(value : Json) -> FieldPatchExpr {
  FieldPatchExpr::Literal(JsonLiteral::new(value))
}

///|
/// Declarative single-property assignment inside a patch list.
#derive(Eq, Debug)
pub(all) struct FieldPatchSpec {
  property : String
  expr : FieldPatchExpr
}

///|
pub fn FieldPatchSpec::new(
  property~ : String,
  expr~ : FieldPatchExpr,
) -> FieldPatchSpec {
  { property, expr, }
}

///|
/// Declarative transactional `_Outbox_` subscription specification.
/// Committed atomically in the same SQL transaction as business mutations.
#derive(Eq, Debug)
pub(all) struct OutboxSpec {
  name : String
  topic : String
  source_record : String
  mutation_types : ReadOnlyArray[MutationEventKind]
  interaction_names : ReadOnlyArray[String]
  match_exp : BoolExp?
  payload_fields : ReadOnlyArray[String]
  include_old_record : Bool
  max_retries : Int32
  retry_backoff_ms : Int64
  lease_timeout_ms : Int64
  trigger_on_enter_match : Bool
}

///|
pub fn OutboxSpec::new(
  name~ : String,
  topic~ : String,
  source_record~ : String,
  mutation_types~ : ArrayView[MutationEventKind] = [MutationEventKind::Create],
  interaction_names~ : ArrayView[String] = [],
  match_exp~ : BoolExp? = None,
  payload_fields~ : ArrayView[String] = [],
  include_old_record~ : Bool = false,
  max_retries~ : Int32 = 5,
  retry_backoff_ms~ : Int64 = 1000L,
  lease_timeout_ms~ : Int64 = 30000L,
  trigger_on_enter_match~ : Bool = false,
) -> OutboxSpec {
  {
    name,
    topic,
    source_record,
    mutation_types: ReadOnlyArray::from_array(mutation_types),
    interaction_names: ReadOnlyArray::from_array(interaction_names),
    match_exp,
    payload_fields: ReadOnlyArray::from_array(payload_fields),
    include_old_record,
    max_retries,
    retry_backoff_ms,
    lease_timeout_ms,
    trigger_on_enter_match,
  }
}

///|
/// Declarative persistent deadline trigger specification (`_ScheduledTrigger_`).
#derive(Eq, Debug)
pub(all) struct ScheduledTriggerSpec {
  name : String
  host_entity : String
  due_at_property : String
  fence_property : String?
  match_exp : BoolExp?
  target_interaction : String?
  target_event_source : String?
  on_due_patches : ReadOnlyArray[FieldPatchSpec]
  payload_fields : ReadOnlyArray[String]
}

///|
pub fn ScheduledTriggerSpec::new(
  name~ : String,
  host_entity~ : String,
  due_at_property~ : String,
  fence_property~ : String? = None,
  match_exp~ : BoolExp? = None,
  target_interaction~ : String? = None,
  target_event_source~ : String? = None,
  on_due_patches~ : ArrayView[FieldPatchSpec] = [],
  payload_fields~ : ArrayView[String] = [],
) -> ScheduledTriggerSpec {
  {
    name,
    host_entity,
    due_at_property,
    fence_property,
    match_exp,
    target_interaction,
    target_event_source,
    on_due_patches: ReadOnlyArray::from_array(on_due_patches),
    payload_fields: ReadOnlyArray::from_array(payload_fields),
  }
}

///|
/// Declarative external asynchronous job port (`ExternalProcess`) attached to a host entity.
/// Exclusively owns `attempt_fence_property` and may co-own `state_property` with a host
/// `RecordStateMachineSpec` when all referenced states belong to that state machine.
#derive(Eq, Debug)
pub(all) struct ExternalProcessSpec {
  name : String
  host_entity : String
  state_property : String?
  trigger_state : String?
  trigger_match : BoolExp?
  trigger_interaction_names : ReadOnlyArray[String]
  attempt_fence_property : String
  outbox_topic : String
  input_projection : ReadOnlyArray[String]
  timeout_ms : Int64?
  on_started : ReadOnlyArray[FieldPatchSpec]
  on_completed : ReadOnlyArray[FieldPatchSpec]
  on_failed : ReadOnlyArray[FieldPatchSpec]
  on_cancelled : ReadOnlyArray[FieldPatchSpec]
  on_expired : ReadOnlyArray[FieldPatchSpec]
  co_owned_properties : ReadOnlyArray[String]
  settle_host_match : BoolExp?
}

///|
pub fn ExternalProcessSpec::new(
  name~ : String,
  host_entity~ : String,
  attempt_fence_property~ : String,
  outbox_topic~ : String,
  state_property~ : String? = None,
  trigger_state~ : String? = None,
  trigger_match~ : BoolExp? = None,
  trigger_interaction_names~ : ArrayView[String] = [],
  input_projection~ : ArrayView[String] = [],
  timeout_ms~ : Int64? = None,
  on_started~ : ArrayView[FieldPatchSpec] = [],
  on_completed~ : ArrayView[FieldPatchSpec] = [],
  on_failed~ : ArrayView[FieldPatchSpec] = [],
  on_cancelled~ : ArrayView[FieldPatchSpec] = [],
  on_expired~ : ArrayView[FieldPatchSpec] = [],
  co_owned_properties~ : ArrayView[String] = [],
  settle_host_match~ : BoolExp? = None,
) -> ExternalProcessSpec {
  {
    name,
    host_entity,
    state_property,
    trigger_state,
    trigger_match,
    trigger_interaction_names: ReadOnlyArray::from_array(
      trigger_interaction_names,
    ),
    attempt_fence_property,
    outbox_topic,
    input_projection: ReadOnlyArray::from_array(input_projection),
    timeout_ms,
    on_started: ReadOnlyArray::from_array(on_started),
    on_completed: ReadOnlyArray::from_array(on_completed),
    on_failed: ReadOnlyArray::from_array(on_failed),
    on_cancelled: ReadOnlyArray::from_array(on_cancelled),
    on_expired: ReadOnlyArray::from_array(on_expired),
    co_owned_properties: ReadOnlyArray::from_array(co_owned_properties),
    settle_host_match,
  }
}
