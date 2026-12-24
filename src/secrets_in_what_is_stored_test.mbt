// What the framework keeps of a dispatch beside the rows of the application. What is for people to
// read, the context after a dispatch, its result and the parameters of a refusal, has nowhere in its
// JSON a field that is called as a secret column is, also where the JSON stands in a string. What is
// worked with, the payload of an event, an entry of the outbox or of a timer and the key of
// idempotency, is without what is declared secret, and otherwise as it was sent.

///|
let sst_secret = "s3cret-41c7"

///|
/// JSON with a field called `pin` in it, as each of the ways it can stand in a value.
fn sst_shapes() -> Array[(String, Json)] {
  let doc : Json = { "pin": Json::string(sst_secret), "n": 7, "keep": "kept" }
  let in_text = (value : Json) => Json::string(value.stringify())
  let mut deep = doc
  for _ in 0..<12 {
    deep = [deep]
  }
  let mut texts = doc
  for _ in 0..<10 {
    texts = in_text([texts])
  }
  [
    ("object", doc),
    ("text", in_text(doc)),
    ("text in an object", { "a": [in_text(doc)] }),
    ("text of a text", in_text(in_text(doc))),
    ("text with spaces before it", Json::string("  \n" + doc.stringify())),
    ("deep in a text", in_text(deep)),
    ("ten texts in each other", texts),
  ]
}

///|
/// The tables and columns in which `text` stands, but for those of `Card`.
async fn sst_found(
  db : &@driver.DatabaseDriver,
  text : String,
) -> Array[String] raise Error {
  let tables = match db.dialect() {
    Sqlite =>
      db.query("SELECT name AS n FROM sqlite_master WHERE type = 'table'", [])
    Postgres =>
      db.query(
        "SELECT table_name AS n FROM information_schema.tables WHERE table_schema = 'public'",
        [],
      )
  }
  let found : Array[String] = []
  for row in tables {
    guard row.get("n") is Some(Text(table)) && table != "Card" else { continue }
    for kept in db.query("SELECT * FROM \"\{table}\"", []) {
      for i, value in kept.values {
        if @debug.to_string(value).contains(text) {
          let at = "\{table}.\{kept.columns[i]}"
          if !found.contains(at) {
            found.push(at)
          }
        }
      }
    }
  }
  found.sort()
  found
}

///|
/// `fields` of a `Card` are stored with its timer and sent with its external process.
async fn sst_app(
  db : &@driver.DatabaseDriver,
  fields~ : Array[String] = ["doc", "text"],
) -> @axiom.ManagedRuntime {
  let kept = [
    @core.PayloadItem::new("key", Scalar(String)),
    @core.PayloadItem::new("doc", Scalar(Json), required=false),
    @core.PayloadItem::new("text", Scalar(String), required=false),
    @core.PayloadItem::new("card", EntityRef("Card"), required=false),
    @core.PayloadItem::new(
      "cards",
      EntityRef("Card"),
      required=false,
      is_collection=true,
    ),
  ]
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "sst",
      entities=[
        @core.Entity::new("Card", properties=[
          @core.Property::string("pin", nullable=true, sensitivity=Secret),
          @core.Property::json("doc", nullable=true),
          @core.Property::string("text", nullable=true),
          @core.Property::int("due_at", nullable=true),
          @core.Property::string("status", nullable=true),
          @core.Property::int(
            "fence",
            default_value=Some(@core.DefaultValueSpec::literal(Json::number(0))),
          ),
        ]),
      ],
      interactions=[
        @core.Interaction::internal(
          name="Put",
          action=@core.Action::new("Put", kind=Custom("Put")),
          payload=Some(@core.Payload::new(kept)),
          idempotency=Some(@core.IdempotencySpec::new("payload.key")),
        ),
      ],
      event_sources=[
        @core.EventSource::new(
          "told",
          @core.interaction_event_entity_name,
          idempotency=Some(@core.IdempotencySpec::new("payload.key")),
        ),
      ],
      outboxes=[
        @core.OutboxSpec::new(
          name="cards",
          topic="cards",
          source_record="Card",
          mutation_types=[Create, Update],
        ),
        @core.OutboxSpec::new(
          name="events",
          topic="events",
          source_record=@core.interaction_event_entity_name,
          mutation_types=[Create],
        ),
      ],
      scheduled_triggers=[
        @core.ScheduledTriggerSpec::new(
          name="due",
          host_entity="Card",
          due_at_property="due_at",
          fence_property=None,
          payload_fields=fields,
          target_interaction=Some("Put"),
        ),
      ],
      external_processes=[
        @core.ExternalProcessSpec::new(
          name="render",
          host_entity="Card",
          attempt_fence_property="fence",
          outbox_topic="render",
          state_property=Some("status"),
          trigger_state=Some("queued"),
          co_owned_properties=["status"],
          input_projection=fields,
        ),
      ],
    ),
  ])
  let managed = @axiom.new_managed_controller(schema, db)
  managed.setup()
  managed
}

///|
async test "secrets in what is stored: a field called as a secret column is, in JSON at any depth" {
  let actual = rcl_on_both("sst_shapes", async fn(db) {
    let managed = sst_app(db)
    let ctrl = managed.controller
    let told : Array[String] = []
    for i, shape in sst_shapes() {
      let (name, value) = shape
      ctrl.register_action("Put", async fn(writer, _ctx) {
        let id = rcl_text("c\{i}")
        let _ = writer.create_fact(
          "Card",
          Map([("id", id), ("due_at", Int(9_000_000_000_000L))]),
        )
        let _ = writer.update_fact(
          "Card",
          And(Eq("id", id), Eq("fence", Int(0L))),
          Map([("status", rcl_text("queued"))]),
        )
      })
      for source in ["Put", "told"] {
        ctrl.register_after_dispatch(source, _ctx => Map([("more", value)]))
      }
      let ctx = @runtime.InteractionContext::new(
        payload=Map([("key", rcl_text("k\{i}"))]),
      )
      let put = async fn() {
        managed.dispatch_internal("Put", ctx).after_dispatch_context
      }
      let tell = async fn() {
        ctrl.dispatch_event_source("told", ctx).after_dispatch_context
      }
      for dispatch in [put, tell] {
        let first = dispatch()
        let again = dispatch()
        if @debug.to_string(first).contains(sst_secret) {
          told.push("\{name}: returned")
        }
        if first != again {
          told.push("\{name}: a replay gives back another context")
        }
      }
      for at in sst_found(db, sst_secret) {
        told.push("\{name}: \{at}")
      }
      for
        table in [
          "_InteractionEvent_", "_Outbox_", "_DispatchIdempotency_", "_ScheduledTrigger_",
        ] {
        let _ = db.execute("DELETE FROM \"\{table}\"", [])
      }
    }
    told.join("\n")
  })
  assert_eq(actual, "")
}

///|
/// What is not secret stays, and stays as it was.
async test "secrets in what is stored: the rest of the JSON is kept" {
  let actual = rcl_on_both("sst_rest", async fn(db) {
    let managed = sst_app(db)
    let ctrl = managed.controller
    let clean = " { \"n\" : 1.50, \"a\":[\"{ \\\"b\\\": 2 }\"] }"
    ctrl.register_action("Put", (_writer, _ctx) => ())
    ctrl.register_after_dispatch("Put", _ctx => {
      Map([
        ("same", Json::string(clean)),
        ("less", Json::string("{\"pin\":1,\"n\":[2]}")),
        ("open", Json::string("{\"pin\":")),
      ])
    })
    let ctx = @runtime.InteractionContext::new(
      payload=Map([("key", rcl_text("k")), ("text", rcl_text(clean))]),
    )
    let result = managed.dispatch_internal("Put", ctx)
    let same = result.after_dispatch_context.get("same") ==
      Some(Json::string(clean))
    let row = db.query("SELECT \"payload_json\" FROM \"_InteractionEvent_\"", [])[0]
    let payload = match row.get("payload_json") {
      Some(Text(text)) => @json.parse(text)
      _ => Json::null()
    }
    let kept = payload is { "text": String(text), .. } && text == clean
    "\{same} \{kept} \{result.after_dispatch_context.get("less").unwrap_or("").stringify()} \{result.after_dispatch_context.get("open").unwrap_or("").stringify()}"
  })
  assert_eq(actual, "true true \"{\\\"n\\\":[2]}\" \"{\\\"pin\\\":\"")
}

///|
/// The application gives back a secret as the name of a field, twice at one place, and refuses
/// with it.
async test "secrets in what is stored: a secret that is the name of a field" {
  let actual = rcl_on_both("sst_names", async fn(db) {
    let managed = sst_app(db)
    let ctrl = managed.controller
    let value : Json = Json::object(
      Map([
        ("a \{sst_secret}", 1),
        ("a [REDACTED]", 2),
        ("in", Json::object(Map([(sst_secret, 3)]))),
        ("text", Json::string("{\"\{sst_secret}\":4}")),
      ]),
    )
    let mut refuses = false
    ctrl.register_action("Put", async fn(writer, _ctx) {
      let _ = writer.create_fact("Card", Map([("pin", rcl_text(sst_secret))]))
      if refuses {
        writer.reject(
          code="no",
          message="no",
          params=Some(Map([("why", value)])),
        )
      }
    })
    ctrl.register_after_dispatch("Put", _ctx => Map([("more", value)]))
    let put = async fn(key : String) {
      managed.dispatch_internal(
        "Put",
        @runtime.InteractionContext::new(payload=Map([("key", rcl_text(key))])),
      ).after_dispatch_context
    }
    let first = put("k")
    let same = first == put("k")
    refuses = true
    let refused = try put("l") catch {
      err => @debug.to_string(err).contains(sst_secret)
    } noraise {
      _ => true
    }
    let stored = sst_found(db, sst_secret).join(" ")
    "\{Json::object(first).stringify()}, again \{same}, stored in '\{stored}', refusal tells \{refused}"
  })
  assert_eq(
    actual, "{\"more\":{\"a [REDACTED] 2\":1,\"a [REDACTED]\":2,\"in\":{\"[REDACTED]\":3},\"text\":\"{\\\"[REDACTED]\\\":4}\"}}, again true, stored in '', refusal tells false",
  )
}

///|
/// The rows of `table`, only `column`, in order.
async fn sst_column(
  db : &@driver.DatabaseDriver,
  table : String,
  column : String,
) -> String raise Error {
  db
  .query("SELECT \"\{column}\" FROM \"\{table}\" ORDER BY \"id\"", [])
  .map(row => {
    match row.get(column) {
      Some(Text(text)) => text
      other => @debug.to_string(other)
    }
  })
  .join(" | ")
}

///|
async test "secrets in what is stored: an entity in the payload of an event" {
  let actual = rcl_on_both("sst_entity", async fn(db) {
    let managed = sst_app(db)
    managed.controller.register_action("Put", (_writer, _ctx) => ())
    let card : Json = {
      "id": "c",
      "pin": Json::string(sst_secret),
      "doc": { "pin": 7 },
    }
    let _ = managed.dispatch_internal(
      "Put",
      @runtime.InteractionContext::new(
        payload=Map([
          ("key", rcl_text("k")),
          ("card", rcl_text(card.stringify())),
          ("cards", rcl_text(Json::array([card, { "id": "d" }]).stringify())),
        ]),
      ),
    )
    let found = sst_found(db, sst_secret).join(" ")
    let stored = sst_column(db, "_InteractionEvent_", "payload_json")
    "'\{found}' \{stored}"
  })
  assert_eq(
    actual, "'' {\"key\":\"k\",\"card\":\"{\\\"id\\\":\\\"c\\\",\\\"doc\\\":{\\\"pin\\\":7}}\",\"cards\":\"[{\\\"id\\\":\\\"c\\\",\\\"doc\\\":{\\\"pin\\\":7}},{\\\"id\\\":\\\"d\\\"}]\"}",
  )
}

///|
/// A field may be called as a secret column of some entity is, and have nothing to do with it.
async test "what is worked with is stored as it was sent, whatever its fields are called" {
  let actual = rcl_on_both("sst_worked", async fn(db) {
    let managed = sst_app(db)
    let text = "{\"pin\":\"front door\"}"
    managed.controller.register_action("Put", async fn(writer, ctx) {
      let _ = writer.create_fact(
        "Card",
        Map([
          ("id", rcl_text("c")),
          ("text", ctx.payload.get("text").unwrap_or(Null)),
          ("due_at", Int(9_000_000_000_000L)),
        ]),
      )
    })
    let _ = managed.dispatch_internal(
      "Put",
      @runtime.InteractionContext::new(
        payload=Map([
          ("key", rcl_text(text)),
          ("doc", rcl_text(text)),
          ("text", rcl_text(text)),
        ]),
      ),
    )
    let places = sst_found(db, "front door").join(" ")
    let key = db.query(
      "SELECT 1 AS n FROM \"_DispatchIdempotency_\" WHERE \"idempotency_key\" = '\{text}'",
      [],
    )
    "\{places}; \{key.length()} key"
  })
  assert_eq(
    actual, "_Outbox_.payload_json _InteractionEvent_.payload_json _ScheduledTrigger_.payload_json _DispatchIdempotency_.idempotency_key; 1 key",
  )
}

///|
/// What is sent and stored of a `Card` whose JSON has a field called as the secret column is, and
/// the value of that column in another.
async fn sst_sent(label : String, fields : Array[String]) -> String {
  rcl_on_both(label, async fn(db) {
    let managed = sst_app(db, fields~)
    managed.controller.register_action("Put", async fn(writer, _ctx) {
      let id = rcl_text("c")
      let doc = "{\"pin\":\"front door\",\"note\":\"a \{sst_secret}\"}"
      let _ = writer.create_fact(
        "Card",
        Map([
          ("id", id),
          ("pin", rcl_text(sst_secret)),
          ("doc", rcl_text(doc)),
          ("due_at", Int(9_000_000_000_000L)),
        ]),
      )
      let _ = writer.update_fact(
        "Card",
        And(Eq("id", id), Eq("fence", Int(0L))),
        Map([("status", rcl_text("queued"))]),
      )
    })
    let _ = managed.dispatch_internal(
      "Put",
      @runtime.InteractionContext::new(payload=Map([("key", rcl_text("k"))])),
    )
    let sent = [
      ..db.query(
        "SELECT \"payload_json\" AS p, \"topic\" AS t FROM \"_Outbox_\" WHERE \"topic\" <> 'events'",
        [],
      ),
      ..db.query(
        "SELECT \"payload_json\" AS p, 'timer' AS t FROM \"_ScheduledTrigger_\"",
        [],
      ),
    ].map(row => {
      guard (row.get("p"), row.get("t")) is (Some(Text(p)), Some(Text(t))) else {
        return "?"
      }
      let json = @json.parse(p) catch { _ => return "no JSON" }
      let of = match json {
        { "input": input, .. } => input
        other => other
      }
      guard of is Object(fields) else { return "no object" }
      let doc = fields.get("doc").map(one => one.stringify()).unwrap_or("-")
      let inside = fields
        .get("doc.pin")
        .map(one => one.stringify())
        .unwrap_or("-")
      "\{t}: \{doc} \{inside} \{fields.contains("pin")}"
    })
    sent.sort()
    let found = sst_found(db, sst_secret).join(" ")
    "\{sent.join("\n")}\nin '\{found}'"
  })
}

///|
/// The secret column itself is not sent, and its value is taken out where another column has it.
async test "sent as it is: the JSON of a row, without the secrets of the row" {
  let actual = sst_sent("sst_sent", ["doc", "text"])
  assert_eq(
    actual,
    [
      "cards: {\"note\":\"a [REDACTED]\",\"pin\":\"front door\"} - false", "cards: {\"note\":\"a [REDACTED]\",\"pin\":\"front door\"} - false",
      "cards: {\"note\":\"a [REDACTED]\",\"pin\":\"front door\"} - false", "timer: {\"note\":\"a [REDACTED]\",\"pin\":\"front door\"} - false",
      "render: {\"pin\":\"front door\",\"note\":\"a [REDACTED]\"} - false", "in ''",
    ].join("\n"),
  )
}

///|
async test "sent as it is: what a path leads to in the JSON of a row" {
  let actual = sst_sent("sst_path", ["doc", "doc.pin"])
  assert_eq(
    actual,
    [
      "cards: {\"note\":\"a [REDACTED]\",\"pin\":\"front door\"} - false", "cards: {\"note\":\"a [REDACTED]\",\"pin\":\"front door\"} - false",
      "cards: {\"note\":\"a [REDACTED]\",\"pin\":\"front door\"} - false", "timer: {\"note\":\"a [REDACTED]\",\"pin\":\"front door\"} \"front door\" false",
      "render: {\"pin\":\"front door\",\"note\":\"a [REDACTED]\"} \"front door\" false",
      "in ''",
    ].join("\n"),
  )
}
