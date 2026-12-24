// A declaration that names a secret as something to store or to send does not compile. Before, the
// fields were left out of what was sent, and nobody was told; an idempotency key was stored as it was.

///|
/// What is declared in one case besides the entities.
priv struct SnnCase {
  outboxes : Array[@core.OutboxSpec]
  triggers : Array[@core.ScheduledTriggerSpec]
  processes : Array[@core.ExternalProcessSpec]
  key : String?
  source_key : String?
}

///|
fn SnnCase::nothing() -> SnnCase {
  { outboxes: [], triggers: [], processes: [], key: None, source_key: None, }
}

///|
/// The error of compiling `given`, or "compiles".
fn snn_told(given : SnnCase) -> String {
  let secret = @core.FieldSensitivity::Secret
  let text = @core.PayloadItemType::Scalar(String)
  let vault = @core.Entity::new("Vault", properties=[
    @core.Property::string("label"),
    @core.Property::string("token", sensitivity=secret),
    @core.Property::json("conf", nullable=true, sensitivity=secret),
    @core.Property::json("free", nullable=true),
    @core.Property::int("due", nullable=true),
    @core.Property::int("fence"),
    @core.Property::int("secret_due", nullable=true, sensitivity=secret),
    @core.Property::int("secret_fence", sensitivity=secret),
  ])
  let open = @core.Entity::filtered(
    "OpenVault",
    base_entity="Vault",
    match_exp=@core.BoolExp::atom(
      "label",
      @core.MatchOp::eq(Json::string("open")),
    ),
  )
  let make = @core.Interaction::public(
    name="Make",
    action=@core.Action::new("Make"),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new("key", text),
        @core.PayloadItem::new("code", text, sensitivity=secret),
        @core.PayloadItem::new("data", @core.PayloadItemType::Scalar(Json)),
        @core.PayloadItem::new("vault", EntityRef("Vault")),
      ]),
    ),
    idempotency=given.key.map(key => @core.IdempotencySpec::new(key)),
  )
  try
    @core.Schema::compile([
      @core.SchemaModule::new(
        "snn",
        entities=[vault, open],
        interactions=[make],
        event_sources=match given.source_key {
          Some(key) =>
            [
              @core.EventSource::new(
                "Inbound",
                "Vault",
                idempotency=Some(@core.IdempotencySpec::new(key)),
              ),
            ]
          None => []
        },
        outboxes=given.outboxes,
        scheduled_triggers=given.triggers,
        external_processes=given.processes,
      ),
    ])
  catch {
    InvalidOutbox(detail~, ..)
    | InvalidScheduledTrigger(detail~, ..)
    | InvalidExternalProcess(detail~, ..)
    | InvalidInteraction(detail~, ..)
    | InvalidEventSource(detail~, ..) => detail
    err => "ANOTHER ERROR " + Debug::to_repr(err).to_string()
  } noraise {
    _ => "compiles"
  }
}

///|
fn snn_outbox(record : String, field : String) -> SnnCase {
  {
    ..SnnCase::nothing(),
    outboxes: [
      @core.OutboxSpec::new(name="out", topic="out", source_record=record, payload_fields=[
        field,
      ]),
    ],
  }
}

///|
fn snn_trigger(
  due~ : String = "due",
  fence? : String,
  field~ : String = "label",
) -> SnnCase {
  {
    ..SnnCase::nothing(),
    triggers: [
      @core.ScheduledTriggerSpec::new(
        name="due",
        host_entity="Vault",
        due_at_property=due,
        fence_property=fence,
        target_interaction=Some("Make"),
        payload_fields=[field],
      ),
      // A fence is a column that a declaration advances.
      ..if fence is Some(fence) {
        [
          @core.ScheduledTriggerSpec::new(
            name="advances",
            host_entity="Vault",
            due_at_property="due",
            on_due_patches=[
              @core.FieldPatchSpec::new(
                property=fence,
                expr=IncrementInt(field=fence, delta=1L),
              ),
            ],
          ),
        ]
      } else {
        []
      },
    ],
  }
}

///|
fn snn_process(fence : String, field : String) -> SnnCase {
  {
    ..SnnCase::nothing(),
    processes: [
      @core.ExternalProcessSpec::new(
        name="send",
        host_entity="Vault",
        attempt_fence_property=fence,
        outbox_topic="send",
        trigger_interaction_names=["Make"],
        input_projection=[field],
      ),
    ],
  }
}

///|
fn snn_check(cases : Array[(String, SnnCase, String)]) -> Unit raise {
  let actual = cases.map(one => one.0 + ": " + snn_told(one.1))
  let wanted = cases.map(one => one.0 + ": " + one.2)
  assert_eq(actual.join("\n"), wanted.join("\n"))
}

///|
test "a field that is sent or stored with a timer cannot be a secret one" {
  let event = @core.interaction_event_entity_name
  snn_check([
    (
      "outbox",
      snn_outbox("Vault", "token"),
      "payload field 'token' cannot be sent: 'Vault.token' is secret",
    ),
    (
      "outbox, inside a secret",
      snn_outbox("Vault", "conf.region"),
      "payload field 'conf.region' cannot be sent: 'Vault.conf' is secret",
    ),
    (
      "outbox of a view",
      snn_outbox("OpenVault", "token"),
      "payload field 'token' cannot be sent: 'OpenVault.token' is secret",
    ),
    (
      "outbox of the events",
      snn_outbox(event, "payload_json.code"),
      "'payload_json.code' is not in the event of 'Make', where it would be read: 'code' is secret, or has the name of a secret, and is not stored with it. Use an item that is not secret and does not have the name of a secret, or a column that an action writes",
    ),
    (
      "outbox of the events, inside an entity",
      snn_outbox(event, "payload_json.vault.token"),
      "'payload_json.vault.token' is not in the event of 'Make', where it would be read: 'vault.token' is secret, and is not stored with it. Use an item that is not secret and does not have the name of a secret, or a column that an action writes",
    ),
    (
      "trigger",
      snn_trigger(field="token"),
      "payload field 'token' cannot be stored with the trigger: 'Vault.token' is secret",
    ),
    (
      "trigger, when it is due",
      snn_trigger(due="secret_due"),
      "due_at_property 'secret_due' cannot be stored with the trigger: 'Vault.secret_due' is secret",
    ),
    (
      "trigger, its fence",
      snn_trigger(fence="secret_fence"),
      "fence_property 'secret_fence' cannot be stored with the trigger: 'Vault.secret_fence' is secret",
    ),
    (
      "external process",
      snn_process("fence", "token"),
      "input_projection field 'token' cannot be sent: 'Vault.token' is secret",
    ),
    (
      "external process, its fence",
      snn_process("secret_fence", "label"),
      "attempt_fence_property 'secret_fence' cannot be sent: 'Vault.secret_fence' is secret",
    ),
  ])
}

///|
test "an idempotency key cannot be a secret" {
  let stored = "cannot be the idempotency key, which is stored as it is given"
  let with_key = key => { ..SnnCase::nothing(), key: Some(key), }
  let with_source_key = key => { ..SnnCase::nothing(), source_key: Some(key), }
  snn_check([
    (
      "item",
      with_key("payload.code"),
      "'payload.code' \{stored}: the payload item 'code' is secret",
    ),
    (
      "item, without saying payload",
      with_key("code"),
      "'code' \{stored}: the payload item 'code' is secret",
    ),
    (
      "inside an entity",
      with_key("payload.vault.token"),
      "'payload.vault.token' \{stored}: 'vault.token' is secret",
    ),
    (
      "an entity with a secret",
      with_key("payload.vault"),
      "'payload.vault' \{stored}: 'vault.conf' is secret",
    ),
    (
      "metadata",
      with_key("metadata.token"),
      "'metadata.token' \{stored}: 'token' is the name of a secret",
    ),
    (
      "event source",
      with_source_key("payload.token"),
      "'payload.token' \{stored}: 'token' is the name of a secret",
    ),
  ])
}

///|
/// The control: what names no secret compiles, whatever secrets are beside it.
test "what is not secret can still be sent and be a key" {
  let compiles = "compiles"
  snn_check([
    ("outbox", snn_outbox("Vault", "label"), compiles),
    ("outbox, inside a column", snn_outbox("Vault", "free.region"), compiles),
    (
      "outbox, a field called as a secret, inside a column",
      snn_outbox("Vault", "free.token"),
      compiles,
    ),
    (
      "outbox of the events",
      snn_outbox(@core.interaction_event_entity_name, "payload_json.data.token"),
      compiles,
    ),
    ("trigger, the same", snn_trigger(field="free.token"), compiles),
    ("external process, the same", snn_process("fence", "free.token"), compiles),
    ("outbox of a view", snn_outbox("OpenVault", "label"), compiles),
    ("trigger", snn_trigger(fence="fence"), compiles),
    ("external process", snn_process("fence", "label"), compiles),
    ("key", { ..SnnCase::nothing(), key: Some("payload.key"), }, compiles),
    (
      "key, inside JSON of no shape",
      { ..SnnCase::nothing(), key: Some("payload.data.token"), },
      compiles,
    ),
    (
      "key, inside an entity",
      { ..SnnCase::nothing(), key: Some("payload.vault.label"), },
      compiles,
    ),
    ("key, user", { ..SnnCase::nothing(), key: Some("user_id"), }, compiles),
    (
      "key of an event source",
      { ..SnnCase::nothing(), source_key: Some("metadata.request"), },
      compiles,
    ),
  ])
}

///|
/// The inputs of what is merged are in one table, so a column that one record of it declares secret
/// is secret in each of them.
test "a field that another record of the table declares secret cannot be sent" {
  let told = fn(marked : String, source : String, field : String) -> String {
    let token = fn(name : String) {
      if name == marked {
        @core.Property::string("token", nullable=true, sensitivity=Secret)
      } else {
        @core.Property::string("token", nullable=true)
      }
    }
    let entity = fn(name : String) {
      @core.Entity::new(name, properties=[
        token(name),
        @core.Property::string("label", nullable=true),
      ])
    }
    try
      @core.Schema::compile([
        @core.SchemaModule::new(
          "snn",
          entities=[
            entity("Card"),
            entity("Note"),
            @core.Entity::new(
              "Item",
              merged=Some(
                @core.MergedEntitySpec::new(input_entities=["Card", "Note"], common_properties=[
                  token("Item"),
                ]),
              ),
            ),
          ],
          outboxes=[
            @core.OutboxSpec::new(
              name="tell",
              topic="t",
              source_record=source,
              payload_fields=[field],
            ),
          ],
        ),
      ])
    catch {
      @core.SchemaError::InvalidOutbox(detail~, ..) => detail
      _ => "another error"
    } noraise {
      _ => "compiles"
    }
  }
  for marked in ["Card", "Note", "Item"] {
    for source in ["Card", "Note", "Item"] {
      assert_eq(
        told(marked, source, "token"),
        "payload field 'token' cannot be sent: '\{source}.token' is secret",
      )
    }
    assert_eq(told(marked, "Card", "label"), "compiles")
  }
  assert_eq(told("", "Card", "token"), "compiles")
}
