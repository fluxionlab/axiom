// An item of a payload that is declared as an entity or a relation is a record, or a list of them. Its
// secret columns, and those of the records its relations lead to, are neither stored nor told, however
// it is sent.

///|
/// The secrets of the records that are sent, by the column. The number is one that a text has at no
/// other place.
let srp_secrets : Array[(String, String)] = [
  ("Card.pin", "CARD-SEC-1"),
  ("Card.number", "773311442"),
  ("Card.conf", "CONF-SEC-3"),
  ("Holds.phrase", "HOLD-SEC-4"),
]

///|
/// Which of them `text` has; `-` where it does not have either what is no secret beside them.
fn srp_told(text : String) -> String {
  guard text.contains("OPEN") else { return "-" }
  srp_secrets.filter(one => text.contains(one.1)).map(one => one.0).join(", ")
}

///|
/// A dispatch has a key where it is given one.
let srp_idempotency : @core.IdempotencySpec = @core.IdempotencySpec::new(
  "metadata.request",
)

///|
/// Whether the second of two dispatches with one key is taken for the first made again.
async fn srp_again(
  dispatch : async (@runtime.InteractionContext) -> @runtime.DispatchResult,
  key : String,
  first : Map[String, @driver.SqlValue],
  second : Map[String, @driver.SqlValue],
) -> String {
  let send = async fn(payload) {
    let ctx = @runtime.InteractionContext::new(
      payload~,
      metadata=Map([("request", rcl_text(key))]),
    )
    try dispatch(ctx) catch {
      @runtime.RuntimeError::Idempotency(code~, ..) => @debug.to_string(code)
      err => raise err
    } noraise {
      { outcome: Some(outcome), .. } => @debug.to_string(outcome)
      _ => "no outcome"
    }
  }
  "\{send(first)}, \{send(second)}"
}

///|
fn srp_schema() -> @core.Schema raise {
  let secret = @core.FieldSensitivity::Secret
  let items = [
    @core.PayloadItem::new("card", EntityRef("Card"), required=false),
    @core.PayloadItem::new(
      "card_id",
      EntityRef("Card"),
      required=false,
      is_ref=true,
    ),
    @core.PayloadItem::new(
      "cards",
      EntityRef("Card"),
      required=false,
      is_collection=true,
    ),
    @core.PayloadItem::new("owner", EntityRef("Owner"), required=false),
    @core.PayloadItem::new("hold", RelationRef("Holds"), required=false),
    // One has the name of a secret column, the other that of a secret item of another operation.
    @core.PayloadItem::new("pin", Scalar(String), required=false),
    @core.PayloadItem::new("token", Scalar(String), required=false),
  ]
  let idempotency = Some(srp_idempotency)
  let interaction = (name : String, persistence : @core.EventPersistence) => {
    @core.Interaction::internal(
      name~,
      action=@core.Action::new(name, kind=Custom(name)),
      payload=Some(@core.Payload::new(items)),
      persistence~,
      idempotency~,
    )
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "srp",
      entities=[
        @core.Entity::new("Card", properties=[
          @core.Property::string("pin", nullable=true, sensitivity=secret),
          @core.Property::int("number", nullable=true, sensitivity=secret),
          @core.Property::json("conf", nullable=true, sensitivity=secret),
          @core.Property::string("title", nullable=true),
          // Secret in the relation, and not here.
          @core.Property::string("code", nullable=true),
        ]),
        @core.Entity::new("Owner", properties=[
          @core.Property::string("name", nullable=true),
        ]),
      ],
      relations=[
        @core.Relation::new(
          name=Some("Holds"),
          source="Owner",
          source_property="cards",
          target="Card",
          target_property="owner",
          cardinality=OneToMany,
          properties=[
            @core.Property::string("phrase", nullable=true, sensitivity=secret),
            @core.Property::string("code", nullable=true, sensitivity=secret),
            @core.Property::string("why", nullable=true),
          ],
        ),
      ],
      interactions=[
        interaction(
          "Send",
          TransactionalAudit(capture_result_ids=false, retention_ttl_ms=None),
        ),
        interaction("Tell", TelemetryStream),
        @core.Interaction::internal(
          name="Login",
          action=@core.Action::new("Login", kind=Custom("Login")),
          payload=Some(
            @core.Payload::new([
              @core.PayloadItem::new(
                "token",
                Scalar(String),
                sensitivity=secret,
              ),
            ]),
          ),
        ),
      ],
      event_sources=[
        @core.EventSource::new(
          "Send",
          @core.interaction_event_entity_name,
          idempotency~,
        ),
        // No interaction has its name, so nobody declares what it is sent.
        @core.EventSource::new(
          "Heard",
          @core.interaction_event_entity_name,
          idempotency~,
        ),
        @core.EventSource::new(
          "Tell",
          @core.interaction_event_entity_name,
          persistence=TelemetryStream,
        ),
      ],
    ),
  ])
}

///|
/// The same card in each of the ways a record can be sent.
fn srp_payloads() -> Array[(String, String, String)] {
  let card : Json = {
    "id": "c",
    "pin": "CARD-SEC-1",
    "number": 773311442,
    "conf": "{\"key\":\"CONF-SEC-3\"}",
    "title": "OPEN",
  }
  let held : Json = {
    "id": "c",
    "pin": "CARD-SEC-1",
    "number": 773311442,
    "conf": { "key": "CONF-SEC-3" },
    "title": "OPEN",
    "phrase": "HOLD-SEC-4",
  }
  let owner : Json = { "id": "o", "name": "OPEN", "cards": [held] }
  let text = (value : Json) => value.stringify()
  let quoted = (value : Json) => Json::string(value.stringify())
  [
    ("an entity", "card", text(card)),
    ("a list", "cards", text([card, { "id": "d", "title": "OPEN" }])),
    ("a list of texts", "cards", text([quoted(card)])),
    ("a text of a text", "card", text(quoted(card))),
    ("where only the id is declared", "card_id", text(card)),
    ("along a relation", "owner", text(owner)),
    (
      "along a relation, in a text",
      "owner",
      text({ "id": "o", "name": "OPEN", "cards": quoted([held]) }),
    ),
    (
      "along a relation and back",
      "card",
      text({ "id": "d", "title": "OPEN", "owner": owner }),
    ),
    (
      "the relation by itself",
      "owner",
      text({
        "id": "o",
        "name": "OPEN",
        "cards": [{ "id": "c", "&": { "phrase": "HOLD-SEC-4" } }],
      }),
    ),
    (
      "the relation by itself, in a text",
      "owner",
      text({
        "id": "o",
        "name": "OPEN",
        "cards": [
          {
            "id": "c",
            "link": quoted({ "code": "HOLD-SEC-4", "target": card }),
          },
        ],
      }),
    ),
    (
      "a relation",
      "hold",
      text({
        "id": "h",
        "phrase": "HOLD-SEC-4",
        "source": { "id": "o", "name": "OPEN" },
        "target": card,
      }),
    ),
  ]
}

///|
priv struct SrpApp {
  ctrl : @runtime.Controller
  sink : @runtime.InMemoryTelemetrySink
  /// Which of `action`, `audit` and `handler` fails, and what it says.
  mut failing : String
  mut said : String
  /// The payloads that were handed on, by who was given it.
  handed : Array[(String, String)]
}

///|
fn srp_text(ctx : @runtime.InteractionContext) -> String {
  let parts : Array[String] = []
  for name, value in ctx.payload {
    parts.push("\{name}: \{@debug.to_string(value)}")
  }
  parts.join(", ")
}

///|
async fn SrpApp::new(
  db : &@driver.DatabaseDriver,
  schema? : @core.Schema,
) -> SrpApp {
  let schema = match schema {
    Some(schema) => schema
    None => srp_schema()
  }
  let sink = @runtime.InMemoryTelemetrySink::new()
  let ctrl = @axiom.new_managed_controller(
      schema,
      db,
      telemetry_sink=Some(sink),
    ).controller
  ctrl.setup()
  let app = { ctrl, sink, failing: "", said: "", handed: [], }
  let fail_in = (place : String) => {
    if app.failing == place {
      raise @runtime.RuntimeError::ActionFailed(
        interaction=place,
        message=app.said,
      )
    }
  }
  let names = ["Send", "Tell"]
  if schema.event_sources.iter().any(source => source.name == "Heard") {
    names.push("Heard")
  }
  for name in names {
    if name != "Heard" {
      ctrl.register_action(name, (_writer, _ctx) => fail_in("action"))
    }
    ctrl.register_post_commit(name, ctx => {
      app.handed.push(
        ("handler after the commit", srp_text(ctx.interaction_ctx)),
      )
      fail_in("handler")
      None
    })
  }
  ctrl.register_transactional_audit_callback(ctx => {
    app.handed.push(("audit", srp_text(ctx.interaction_ctx)))
    fail_in("audit")
  })
  app
}

///|
/// The ways to dispatch `name`.
fn SrpApp::ways(
  self : SrpApp,
  name : String,
) -> Array[
  (String, async (@runtime.InteractionContext) -> @runtime.DispatchResult),
] {
  let ctrl = self.ctrl
  let credential = Some(@runtime.InternalDispatchCredential::system("srp"))
  [
    (
      "interaction",
      ctx => {
        ctrl.dispatch(
          name,
          ctx,
          options=@runtime.DispatchOptions::new(internal_credential=credential),
        )
      },
    ),
    (
      "in a transaction",
      ctx => {
        let inside = []
        let done = ctrl.run_in_business_transaction(
          @runtime.BusinessTransactionOptions::new(name="srp"),
          async fn(scope) {
            inside.push(
              scope.dispatch(name, ctx, internal_credential=credential),
            )
          },
        )
        // One that was done before is not among the results.
        if done.dispatch_results is [result, ..] {
          result
        } else {
          inside[0]
        }
      },
    ),
    ("event source", ctx => ctrl.dispatch_event_source(name, ctx)),
  ]
}

///|
async test "the secrets in a record of a payload are neither stored nor told" {
  let actual = rcl_on_both("srp_told", async fn(db) {
    let app = SrpApp::new(db)
    let wrong : Array[String] = []
    for sent in srp_payloads() {
      let (shape, item, text) = sent
      let ctx = @runtime.InteractionContext::new(
        payload=Map([(item, rcl_text(text))]),
      )
      let check = (where_ : String, texts : Array[String], count : Int32) => {
        let told = texts.map(srp_told).filter(one => !one.is_empty())
        if texts.length() != count || !told.is_empty() {
          wrong.push(
            "\{shape}, \{where_}: \{texts.length()} of \{count}, \{told.join("; ")}",
          )
        }
      }
      for way in app.ways("Send") {
        let (name, dispatch) = way
        app.handed.clear()
        let _ = db.execute("DELETE FROM \"_InteractionEvent_\"", [])
        let _ = dispatch(ctx)
        let stored = db
          .query("SELECT \"payload_json\" FROM \"_InteractionEvent_\"", [])
          .map(row => if row.get_at(0) is Some(Text(text)) { text } else { "" })
        check("\{name}, stored", stored, 1)
        for by in ["handler after the commit", "audit"] {
          check(
            "\{name}, \{by}",
            app.handed.filter(one => one.0 == by).map(one => one.1),
            if by == "audit" && name == "event source" {
              0
            } else {
              1
            },
          )
        }
      }
      for way in app.ways("Tell") {
        let (name, dispatch) = way
        app.sink.clear()
        let _ = dispatch(ctx)
        check(
          "\{name}, telemetry",
          app.sink.events().map(event => event.payload_json),
          1,
        )
      }
      app.handed.clear()
      let _ = app.ctrl.rerun_post_commit("Send", ctx)
      check("run again", app.handed.map(one => one.1), 1)
    }
    wrong.join("\n")
  })
  assert_eq(actual, "")
}

///|
/// Every item is `Text`, as it is in the JSON of the row of an event.
fn srp_stored_text(payload_json : String) -> String raise {
  guard @json.parse(payload_json) is Object(fields) else {
    fail("no object: \{payload_json}")
  }
  let payload : Map[String, @driver.SqlValue] = Map([])
  for name, value in fields {
    guard value is String(text) else { fail("no text: \{payload_json}") }
    payload[name] = rcl_text(text)
  }
  srp_text(@runtime.InteractionContext::new(payload~))
}

///|
/// What only has the name of a secret elsewhere is kept, and those who are handed the payload are
/// handed what the row of the event has of it.
async test "what is no secret in a record of a payload is kept, whatever it is called" {
  let actual = rcl_on_both("srp_kept", async fn(db) {
    let app = SrpApp::new(db)
    let sent = @runtime.InteractionContext::new(
      payload=Map([
        ("pin", rcl_text("a pin on a map")),
        ("token", rcl_text("a token of thanks")),
        (
          "owner",
          rcl_text(
            "{\"cards\":[{\"id\":\"c\",\"code\":\"ordinary\",\"phrase\":\"HOLD-SEC-4\",\"&\":{\"why\":\"a gift\",\"code\":\"HOLD-SEC-4\"}}]}",
          ),
        ),
      ]),
    )
    let told = []
    let ways = app.ways("Send")
    ways.push(
      (
        "event source without an interaction",
        ctx => app.ctrl.dispatch_event_source("Heard", ctx),
      ),
    )
    for way in ways {
      let (name, dispatch) = way
      app.handed.clear()
      let _ = db.execute("DELETE FROM \"_InteractionEvent_\"", [])
      let _ = dispatch(sent)
      let stored = db
        .query("SELECT \"payload_json\" FROM \"_InteractionEvent_\"", [])
        .map(row => {
          guard row.get_at(0) is Some(Text(text)) else { fail("no payload") }
          srp_stored_text(text)
        })
      assert_eq(stored.length(), 1)
      told.push("\{name}: \{stored[0]}")
      for one in app.handed {
        told.push(
          if one.1 == stored[0] {
            "\{one.0}: the same"
          } else {
            "\{one.0}: \{one.1}"
          },
        )
      }
    }
    app.handed.clear()
    for name in ["Send", "Heard"] {
      let _ = app.ctrl.rerun_post_commit(name, sent)
    }
    for one in app.handed {
      told.push("again: \{one.1}")
    }
    told.join("\n")
  })
  let owner = "owner: Text(\"{\\\"cards\\\":[{\\\"id\\\":\\\"c\\\",\\\"code\\\":\\\"ordinary\\\",\\\"&\\\":{\\\"why\\\":\\\"a gift\\\"}}]}\")"
  let whole = "pin: Text(\"a pin on a map\"), token: Text(\"a token of thanks\"), \{owner}"
  // Where nobody declares the items, what has the name of a secret is left out, and what is in the
  // others is not known.
  let heard = "owner: Text(\"{\\\"cards\\\":[{\\\"id\\\":\\\"c\\\",\\\"code\\\":\\\"ordinary\\\",\\\"phrase\\\":\\\"HOLD-SEC-4\\\",\\\"&\\\":{\\\"why\\\":\\\"a gift\\\",\\\"code\\\":\\\"HOLD-SEC-4\\\"}}]}\")"
  assert_eq(
    actual,
    (
      $|interaction: \{whole}
      $|audit: the same
      $|handler after the commit: the same
      $|in a transaction: \{whole}
      $|audit: the same
      $|handler after the commit: the same
      $|event source: \{whole}
      $|handler after the commit: the same
      $|event source without an interaction: \{heard}
      $|handler after the commit: the same
      $|again: \{whole}
      $|again: \{heard}
    ),
  )
}

///|
/// Two reports that differ in an item declared to be no secret are two things to do, whoever sends
/// them. Were the second taken for the first, nobody would hear that it was not done.
async test "what is no secret in a payload makes it another one, whatever it is called" {
  let actual = rcl_on_both("srp_again", async fn(db) {
    let app = SrpApp::new(db)
    let ways = app.ways("Send")
    ways.push(
      (
        "event source without an interaction",
        ctx => app.ctrl.dispatch_event_source("Heard", ctx),
      ),
    )
    let told = []
    for way in ways {
      let (name, dispatch) = way
      for item in ["pin", "token", "other"] {
        let sent = (value : String) => Map([(item, rcl_text(value))])
        told.push(
          "\{name}, \{item}: \{srp_again(dispatch, "\{name} \{item}", sent("1"), sent("2"))}",
        )
      }
    }
    told.join("\n")
  })
  inspect(
    actual,
    content=(
      #|interaction, pin: Applied, PayloadMismatch
      #|interaction, token: Applied, PayloadMismatch
      #|interaction, other: Applied, PayloadMismatch
      #|in a transaction, pin: Applied, PayloadMismatch
      #|in a transaction, token: Applied, PayloadMismatch
      #|in a transaction, other: Applied, PayloadMismatch
      #|event source, pin: Applied, PayloadMismatch
      #|event source, token: Applied, PayloadMismatch
      #|event source, other: Applied, PayloadMismatch
      #|event source without an interaction, pin: Applied, Replayed
      #|event source without an interaction, token: Applied, Replayed
      #|event source without an interaction, other: Applied, PayloadMismatch
    ),
  )
}

///|
/// The error of a handler after the commit is among the failures of the dispatch.
async test "an error is without the secrets in a record of the payload" {
  let actual = rcl_on_both("srp_error", async fn(db) {
    let app = SrpApp::new(db)
    let wrong : Array[String] = []
    for sent in srp_payloads() {
      let (shape, item, text) = sent
      let ctx = @runtime.InteractionContext::new(
        payload=Map([(item, rcl_text(text))]),
      )
      for way in app.ways("Send") {
        let (name, dispatch) = way
        // An event source has no action of its own, and none of the callbacks of the audit.
        let places = if name == "event source" {
          ["handler"]
        } else {
          ["action", "audit", "handler"]
        }
        for place in places {
          app.failing = place
          app.said = srp_text(ctx)
          let told = try dispatch(ctx) catch {
            err => (true, srp_told(@debug.to_string(err)))
          } noraise {
            result => {
              let failures = result.post_commit_phase.failures
              (
                false,
                if failures.length() == 1 {
                  srp_told(@debug.to_string(failures))
                } else {
                  "\{failures.length()} failures"
                },
              )
            }
          }
          if told != (place != "handler", "") {
            wrong.push("\{shape}, \{name}, \{place}: \{told.0} \{told.1}")
          }
        }
      }
    }
    wrong.join("\n")
  })
  assert_eq(actual, "")
}

///|
/// Nobody can say what is secret in a text that begins as JSON and is none.
async test "a record of a payload that cannot be read is refused" {
  let actual = rcl_on_both("srp_unread", async fn(db) {
    let app = SrpApp::new(db)
    let wrong : Array[String] = []
    let open = "{\"id\":\"c\",\"pin\":\"CARD-SEC-1\",}"
    let deep = "[".repeat(600) + "{\"pin\":\"CARD-SEC-1\"}" + "]".repeat(600)
    for
      sent in [
        ("card", rcl_text(open)),
        ("card_id", rcl_text(open)),
        ("cards", rcl_text("[" + open + "]")),
        (
          "owner",
          rcl_text("{\"cards\":" + Json::string(open).stringify() + "}"),
        ),
        ("hold", rcl_text("{\"target\":[" + open + "]}")),
        ("card", rcl_text(deep)),
        ("card", Bytes(b"{\"pin\":\"CARD-SEC-1\"}")),
      ] {
      let (item, value) = sent
      let ctx = @runtime.InteractionContext::new(payload=Map([(item, value)]))
      for operation in ["Send", "Tell"] {
        for way in app.ways(operation) {
          let (name, dispatch) = way
          let told = try dispatch(ctx) catch {
            @runtime.RuntimeError::InvalidPayload(interaction~, detail~) =>
              "\{interaction}: \{detail}"
            err => @debug.to_string(err)
          } noraise {
            _ => "no error"
          }
          if told !=
            "\{operation}: payload item '\{item}' is neither an id nor JSON that can be read" {
            wrong.push("\{item}, \{name}: \{told}")
          }
        }
      }
      // Of what is only told again nothing is told.
      let _ = app.ctrl.rerun_post_commit("Send", ctx)
    }
    let events = app.ctrl.count(@core.interaction_event_entity_name)
    let handed = app.handed.map(one => one.1).join("")
    // An id is one, whatever it looks like.
    for id in ["c", "", "a{b", "Zoë [1]"] {
      for way in app.ways("Send") {
        let _ = (way.1)(
          @runtime.InteractionContext::new(
            payload=Map([("card_id", rcl_text(id)), ("owner", rcl_text(id))]),
          ),
        )
      }
    }
    let ids = app.ctrl.count(@core.interaction_event_entity_name)
    wrong.push(
      "\{events} events, handed '\{handed}', \{app.sink.events().length()} told, \{ids} of ids",
    )
    wrong.join("\n")
  })
  assert_eq(actual, "0 events, handed '', 0 told, 12 of ids")
}
