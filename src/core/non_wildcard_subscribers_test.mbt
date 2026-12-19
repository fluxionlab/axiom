///|
fn nws_custom(name : String, event_entity_name? : String) -> @core.Interaction {
  match event_entity_name {
    Some(e) =>
      @core.Interaction::public(
        name~,
        action=@core.Action::new(name, kind=@core.ActionKind::Custom(name)),
        event_entity_name=e,
      )
    None =>
      @core.Interaction::public(
        name~,
        action=@core.Action::new(name, kind=@core.ActionKind::Custom(name)),
      )
  }
}

///|
fn nws_interaction_name_is(name : String) -> @core.BoolExp {
  @core.BoolExp::atom("interaction_name", @core.MatchOp::Eq(Json::string(name)))
}

///|
/// Issue #19: `Schema::non_wildcard_subscribers_for_interaction` keeps only the
/// subscribers that name the interaction (or listen on its dedicated event entity),
/// and drops unconstrained wildcard subscribers over the default event entity.
test "non_wildcard_subscribers_for_interaction separates named from wildcard subscribers" {
  let ticket = @core.Entity::new("NwsTicket", properties=[
    @core.Property::string("status"),
  ])
  // Dedicated event entity carrying the interaction event columns.
  let dedicated_event = @core.Entity::new("NwsDedicatedEvent", properties=[
    @core.Property::string("interaction_name"),
    @core.Property::string("user_id"),
    @core.Property::string("payload_json"),
    @core.Property::int("created_at"),
  ])
  let rsm = @core.RecordStateMachineSpec::new(
    state_property="status",
    states=[
      @core.StateNodeSpec::new("open"),
      @core.StateNodeSpec::new("closed"),
      @core.StateNodeSpec::new("archived"),
    ],
    initial_state="open",
    transfers=[
      // Named transfer: subscribes to `NwsRsmNamed` only.
      @core.RecordStateTransferSpec::new(
        current="open",
        next="closed",
        trigger_record=@core.interaction_event_entity_name,
        target_id_path="payload.ticket_id",
        trigger_match=Some(nws_interaction_name_is("NwsRsmNamed")),
      ),
      // Unconstrained transfer: wildcard over every default-entity interaction event.
      @core.RecordStateTransferSpec::new(
        current="closed",
        next="archived",
        trigger_record=@core.interaction_event_entity_name,
        target_id_path="payload.ticket_id",
      ),
    ],
  )
  let dedicated_rsm = @core.RecordStateMachineSpec::new(
    state_property="status",
    states=[@core.StateNodeSpec::new("idle"), @core.StateNodeSpec::new("busy")],
    initial_state="idle",
    transfers=[
      @core.RecordStateTransferSpec::new(
        current="idle",
        next="busy",
        trigger_record="NwsDedicatedEvent",
        target_id_path="payload.ticket_id",
      ),
    ],
  )
  let worker = @core.Entity::new("NwsWorker", properties=[
    @core.Property::string("status"),
  ])
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "nws_mod",
      entities=[ticket, worker, dedicated_event],
      interactions=[
        nws_custom("NwsRsmNamed"),
        nws_custom("NwsWildcardOnly"),
        nws_custom("NwsOutboxNamed"),
        nws_custom("NwsOutboxMatched"),
        nws_custom("NwsDedicated", event_entity_name="NwsDedicatedEvent"),
      ],
      side_effects=[
        @core.RecordMutationSideEffect::new(
          name="nws_every_event",
          record_name=@core.interaction_event_entity_name,
          handler_name="nws_every_event",
          mutation_types=[@core.MutationEventKind::Create],
        ),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("nws_ticket_rsm"),
          target=@core.BindingTarget::Property(
            record="NwsTicket",
            property="status",
          ),
          spec=@core.ComputationSpec::RecordStateMachine(rsm),
        ),
        @core.ComputationBinding::new(
          id=Some("nws_worker_rsm"),
          target=@core.BindingTarget::Property(
            record="NwsWorker",
            property="status",
          ),
          spec=@core.ComputationSpec::RecordStateMachine(dedicated_rsm),
        ),
      ],
      outboxes=[
        @core.OutboxSpec::new(
          name="nws_outbox",
          topic="nws.topic",
          source_record=@core.interaction_event_entity_name,
          interaction_names=["NwsOutboxNamed"],
        ),
        @core.OutboxSpec::new(
          name="nws_outbox_matched",
          topic="nws.matched",
          source_record=@core.interaction_event_entity_name,
          match_exp=Some(nws_interaction_name_is("NwsOutboxMatched")),
        ),
      ],
    ),
  ])
  let plan = schema.plan

  // RSM transfer constrained on `interaction_name` is a named subscriber; the
  // wildcard side effect is a direct subscriber but not a named one.
  assert_eq(schema.non_wildcard_subscribers_for_interaction("NwsRsmNamed"), [
    "nws_ticket_rsm",
  ])
  assert_true(
    plan
    .subscribers_for_interaction("NwsRsmNamed")
    .contains("side_effect:nws_every_event"),
  )

  // Only wildcard subscribers (unconstrained RSM transfer + side effect).
  let wildcard_direct = plan.subscribers_for_interaction("NwsWildcardOnly")
  assert_true(wildcard_direct.contains("nws_ticket_rsm"))
  assert_true(wildcard_direct.contains("side_effect:nws_every_event"))
  assert_eq(
    schema.non_wildcard_subscribers_for_interaction("NwsWildcardOnly"),
    [],
  )

  // Outbox naming the interaction explicitly, or via a constrained `match_exp`.
  assert_eq(schema.non_wildcard_subscribers_for_interaction("NwsOutboxNamed"), [
    "outbox:nws_outbox",
  ])
  assert_eq(
    schema.non_wildcard_subscribers_for_interaction("NwsOutboxMatched"),
    ["outbox:nws_outbox_matched"],
  )

  // Dedicated event entity: an unconstrained subscriber of that entity counts.
  assert_eq(schema.non_wildcard_subscribers_for_interaction("NwsDedicated"), [
    "nws_worker_rsm",
  ])

  // Unknown names yield [].
  assert_eq(schema.non_wildcard_subscribers_for_interaction("NwsNope"), [])
}
