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
        // Declared on a business record: fires only when NwsDedicated mutates a
        // NwsWorker row, so it must not count as an event-row subscriber.
        @core.OutboxSpec::new(
          name="nws_worker_update_outbox",
          topic="nws.worker",
          source_record="NwsWorker",
          mutation_types=[@core.MutationEventKind::Update],
          interaction_names=["NwsDedicated"],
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

  // Dedicated event entity: an unconstrained subscriber of that entity counts,
  // a business-record outbox naming the interaction does not.
  assert_true(
    plan
    .subscribers_for_interaction("NwsDedicated")
    .contains("outbox:nws_worker_update_outbox"),
  )
  assert_eq(schema.non_wildcard_subscribers_for_interaction("NwsDedicated"), [
    "nws_worker_rsm",
  ])

  // Unknown names yield [].
  assert_eq(schema.non_wildcard_subscribers_for_interaction("NwsNope"), [])
}

///|
fn nws_rsm_on(
  property : String,
  trigger_match : @core.BoolExp,
) -> @core.RecordStateMachineSpec {
  @core.RecordStateMachineSpec::new(
    state_property=property,
    states=[@core.StateNodeSpec::new("a"), @core.StateNodeSpec::new("b")],
    initial_state="a",
    transfers=[
      @core.RecordStateTransferSpec::new(
        current="a",
        next="b",
        trigger_record=@core.interaction_event_entity_name,
        target_id_path="payload.doc_id",
        trigger_match=Some(trigger_match),
      ),
    ],
  )
}

///|
fn nws_rsm_binding(
  id : String,
  property : String,
  trigger_match : @core.BoolExp,
) -> @core.ComputationBinding {
  @core.ComputationBinding::new(
    id=Some(id),
    target=@core.BindingTarget::Property(record="NwbDoc", property~),
    spec=@core.ComputationSpec::RecordStateMachine(
      nws_rsm_on(property, trigger_match),
    ),
  )
}

///|
/// Issue #19 review: ports declared on business records only fire when the
/// interaction mutates those records, so they never count as event-row
/// subscribers; Transform `interaction_names` and OR-of-names count; an OR with a
/// non-name condition and a NOT do not constrain the name and stay wildcards.
test "non_wildcard_subscribers_for_interaction ignores business-record ports and handles OR / NOT" {
  let doc = @core.Entity::new("NwbDoc", properties=[
    @core.Property::string("status"),
    @core.Property::string("or_state"),
    @core.Property::string("mixed_state"),
    @core.Property::string("not_state"),
    @core.Property::int("attempt_fence"),
  ])
  let log = @core.Entity::new("NwbLog", properties=[
    @core.Property::string("summary"),
  ])
  let name_is = nws_interaction_name_is
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "nwb_mod",
      entities=[doc, log],
      interactions=[
        nws_custom("NwbEditDoc"),
        nws_custom("NwbStartJob"),
        nws_custom("NwbTransformed"),
        nws_custom("NwbOrA"),
        nws_custom("NwbOrB"),
        nws_custom("NwbOrMixed"),
        nws_custom("NwbNot"),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("nwb_tf_log"),
          target=@core.BindingTarget::Entity("NwbLog"),
          spec=@core.ComputationSpec::Transform(
            @core.TransformSpec::new(
              track=@core.TransformTrack::EventTrack(event_deps=[
                @core.EventDepSpec::for_interactions("tf_ev", ["NwbTransformed"]),
              ]),
              callback_name="nwb_emit_log",
            ),
          ),
        ),
        nws_rsm_binding(
          "nwb_or_rsm",
          "or_state",
          name_is("NwbOrA").or_(name_is("NwbOrB")),
        ),
        nws_rsm_binding(
          "nwb_mixed_rsm",
          "mixed_state",
          name_is("NwbOrMixed").or_(
            @core.BoolExp::atom("status", @core.MatchOp::Eq(Json::string("x"))),
          ),
        ),
        nws_rsm_binding("nwb_not_rsm", "not_state", name_is("NwbNot").not_()),
      ],
      outboxes=[
        @core.OutboxSpec::new(
          name="nwb_doc_update",
          topic="nwb.doc",
          source_record="NwbDoc",
          mutation_types=[@core.MutationEventKind::Update],
          interaction_names=["NwbEditDoc"],
        ),
      ],
      external_processes=[
        @core.ExternalProcessSpec::new(
          name="nwb_job",
          host_entity="NwbDoc",
          attempt_fence_property="attempt_fence",
          outbox_topic="nwb.job",
          state_property=Some("status"),
          trigger_state=Some("queued"),
          trigger_interaction_names=["NwbStartJob"],
        ),
      ],
    ),
  ])
  let plan = schema.plan

  // Business-record ports remain direct subscribers (persistence inference is
  // unchanged) but are not event-row subscribers.
  assert_true(
    plan
    .subscribers_for_interaction("NwbEditDoc")
    .contains("outbox:nwb_doc_update"),
  )
  assert_eq(schema.non_wildcard_subscribers_for_interaction("NwbEditDoc"), [])
  assert_true(
    plan
    .subscribers_for_interaction("NwbStartJob")
    .contains("external_process:nwb_job"),
  )
  assert_eq(schema.non_wildcard_subscribers_for_interaction("NwbStartJob"), [])

  // Transform EventTrack `interaction_names`.
  assert_eq(schema.non_wildcard_subscribers_for_interaction("NwbTransformed"), [
    "nwb_tf_log",
  ])

  // OR of two name atoms constrains both names.
  assert_eq(schema.non_wildcard_subscribers_for_interaction("NwbOrA"), [
    "nwb_or_rsm",
  ])
  assert_eq(schema.non_wildcard_subscribers_for_interaction("NwbOrB"), [
    "nwb_or_rsm",
  ])

  // `name == X OR <other>` and `NOT(name == X)` do not constrain the name: they
  // are wildcard subscribers (conservative, may over-report).
  assert_true(
    plan.subscribers_for_interaction("NwbOrMixed").contains("nwb_mixed_rsm"),
  )
  assert_eq(schema.non_wildcard_subscribers_for_interaction("NwbOrMixed"), [])
  assert_true(
    plan.subscribers_for_interaction("NwbNot").contains("nwb_not_rsm"),
  )
  assert_eq(schema.non_wildcard_subscribers_for_interaction("NwbNot"), [])
}
