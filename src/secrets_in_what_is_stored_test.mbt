// What the framework keeps of a dispatch beside the rows of the application: no column of any of
// its tables has the value of a field that is called as a secret column is, however deep it stands
// in JSON, and also where the JSON stands in a string.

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
async fn sst_app(db : &@driver.DatabaseDriver) -> @axiom.ManagedRuntime {
  let kept = [
    @core.PayloadItem::new("key", Scalar(String)),
    @core.PayloadItem::new("doc", Scalar(Json), required=false),
    @core.PayloadItem::new("text", Scalar(String), required=false),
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
          payload_fields=["doc", "text"],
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
          input_projection=["doc", "text"],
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
      ctrl.register_action("Put", async fn(writer, ctx) {
        let id = rcl_text("c\{i}")
        let _ = writer.create_fact(
          "Card",
          Map([
            ("id", id),
            ("doc", ctx.payload.get("doc").unwrap_or(Null)),
            ("text", ctx.payload.get("text").unwrap_or(Null)),
            ("due_at", Int(9_000_000_000_000L)),
          ]),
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
      let text = if value is String(text) { text } else { value.stringify() }
      let ctx = @runtime.InteractionContext::new(
        payload=Map([
          ("key", rcl_text("k\{i}")),
          ("doc", rcl_text(value.stringify())),
          ("text", rcl_text(text)),
        ]),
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
/// The key of idempotency is the text of an item that is JSON with such a field. Keys that differ
/// in it alone are still two.
async test "secrets in what is stored: the key of idempotency" {
  let actual = rcl_on_both("sst_key", async fn(db) {
    let managed = sst_app(db)
    let mut calls = 0
    managed.controller.register_action("Put", (_writer, _ctx) => calls += 1)
    let said : Array[String] = []
    for pin in [sst_secret, sst_secret, sst_secret + "-other"] {
      let _ = managed.dispatch_internal(
        "Put",
        @runtime.InteractionContext::new(
          payload=Map([("key", rcl_text("{\"order\":7,\"pin\":\"\{pin}\"}"))]),
        ),
      )
      said.push(calls.to_string())
    }
    let order = db.query(
      "SELECT 1 AS n FROM \"_DispatchIdempotency_\" WHERE \"idempotency_key\" LIKE '{\"order\":7}%'",
      [],
    )
    "calls \{said.join(" ")}, stored in '\{sst_found(db, sst_secret).join(" ")}', \{order.length()} keys"
  })
  assert_eq(actual, "calls 1 1 2, stored in '', 2 keys")
}
