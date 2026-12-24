// What the framework keeps of a dispatch beside the rows of the application. The context after a
// dispatch and the parameters of a refusal have nowhere in their JSON a field that is called as a
// secret column is, also where the JSON stands in a string. What is worked with, the payload of an
// event, an entry of the outbox or of a timer, the key of idempotency and what a replay gives back of
// the rows, is without what is declared secret, and otherwise as it was sent or written. Only an
// error is also without the values of the secrets: elsewhere the same value may be nobody's secret.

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
/// The application gives back a secret as the name of a field, and refuses with it. What it gives
/// back is as it gave it; what is told of the refusal is without the secret.
async test "secrets in what is stored: a secret that the application puts elsewhere" {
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
    actual,
    "{\"more\":{\"a \{sst_secret}\":1,\"a [REDACTED]\":2,\"in\":{\"\{sst_secret}\":3},\"text\":\"{\\\"\{sst_secret}\\\":4}\"}}, again true, stored in '_DispatchIdempotency_.context_json', refusal tells false",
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
    let rows = db.query(
      "SELECT \"idempotency_key\" FROM \"_DispatchIdempotency_\"",
      [],
    )
    let whole = match rows[0].get("idempotency_key") {
      Some(Text(kept)) =>
        @json.parse(kept) is { "key": String(key), .. } && key == text
      _ => false
    }
    "\{places}; the key is whole \{whole}"
  })
  assert_eq(
    actual, "_Outbox_.payload_json _InteractionEvent_.payload_json _ScheduledTrigger_.payload_json _DispatchIdempotency_.result_json _DispatchIdempotency_.idempotency_key; the key is whole true",
  )
}

///|
/// What is sent and stored of a `Card` whose JSON has a field called as the secret column is, and
/// the value of that column in another: the application has put both there.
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
    sent.join("\n")
  })
}

///|
/// The secret column itself is not sent.
async test "sent as it is: the JSON of a row, without the secrets of the row" {
  let actual = sst_sent("sst_sent", ["doc", "text"])
  assert_eq(
    actual,
    [
      "cards: {\"note\":\"a \{sst_secret}\",\"pin\":\"front door\"} - false",
      "cards: {\"note\":\"a \{sst_secret}\",\"pin\":\"front door\"} - false",
      "cards: {\"note\":\"a \{sst_secret}\",\"pin\":\"front door\"} - false",
      "timer: {\"note\":\"a \{sst_secret}\",\"pin\":\"front door\"} - false",
      "render: {\"pin\":\"front door\",\"note\":\"a \{sst_secret}\"} - false",
    ].join("\n"),
  )
}

///|
async test "sent as it is: what a path leads to in the JSON of a row" {
  let actual = sst_sent("sst_path", ["doc", "doc.pin"])
  assert_eq(
    actual,
    [
      "cards: {\"note\":\"a \{sst_secret}\",\"pin\":\"front door\"} - false",
      "cards: {\"note\":\"a \{sst_secret}\",\"pin\":\"front door\"} - false",
      "cards: {\"note\":\"a \{sst_secret}\",\"pin\":\"front door\"} - false",
      "timer: {\"note\":\"a \{sst_secret}\",\"pin\":\"front door\"} \"front door\" false",
      "render: {\"pin\":\"front door\",\"note\":\"a \{sst_secret}\"} \"front door\" false",
    ].join("\n"),
  )
}

///|
/// The number, the word and the words in JSON that the secret columns hold are also in the others,
/// where they are nobody's secret.
async test "sent as it is: a column that holds the same as a secret one" {
  let columns = ["doc", "text", "kind", "n", "amount"]
  let row : Map[String, Json] = {
    "doc": {
      "year": 2026,
      "via": "stripe",
      "stripe": true,
      "title": "Report 2026",
      "pin": [2026, "eu"],
    },
    "text": "Report 2026 for eu",
    "kind": "stripe",
    "n": 2026,
    "amount": "20.26",
  }
  let secret = @core.FieldSensitivity::Secret
  let internal = (name : String) => {
    @core.Interaction::internal(
      name~,
      action=@core.Action::new(name, kind=Custom(name)),
    )
  }
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "sst_same",
      entities=[
        @core.Entity::new("Card", properties=[
          @core.Property::int("pin", nullable=true, sensitivity=secret),
          @core.Property::json("conf", nullable=true, sensitivity=secret),
          @core.Property::decimal(
            "limit",
            precision=10,
            scale=2,
            nullable=true,
            sensitivity=secret,
          ),
          @core.Property::json("doc", nullable=true),
          @core.Property::string("text", nullable=true),
          @core.Property::string("kind", nullable=true),
          @core.Property::int("n", nullable=true),
          @core.Property::decimal(
            "amount",
            precision=10,
            scale=2,
            nullable=true,
          ),
          @core.Property::int("due_at", nullable=true),
          @core.Property::string("status", nullable=true),
          @core.Property::int(
            "fence",
            default_value=Some(@core.DefaultValueSpec::literal(Json::number(0))),
          ),
        ]),
      ],
      interactions=[internal("Put"), internal("Ring")],
      outboxes=[
        @core.OutboxSpec::new(
          name="all",
          topic="all",
          source_record="Card",
          mutation_types=[Create, Update],
          include_old_record=true,
        ),
        @core.OutboxSpec::new(
          name="some",
          topic="some",
          source_record="Card",
          mutation_types=[Create, Update],
          payload_fields=columns,
          include_old_record=true,
        ),
      ],
      scheduled_triggers=[
        @core.ScheduledTriggerSpec::new(
          name="due",
          host_entity="Card",
          due_at_property="due_at",
          fence_property=None,
          payload_fields=columns,
          target_interaction=Some("Ring"),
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
          input_projection=columns,
        ),
      ],
    ),
  ])
  let actual = rcl_on_both("sst_same", async fn(db) {
    let clock = @runtime.ManualClock::new(initial_ms=1000L)
    let managed = @axiom.new_managed_controller(schema, db, clock~)
    managed.setup()
    managed.controller.register_action("Put", async fn(writer, _ctx) {
      let id = rcl_text("c")
      let _ = writer.create_fact(
        "Card",
        Map([
          ("id", id),
          ("pin", Int(2026L)),
          ("conf", rcl_text("{\"provider\":\"stripe\",\"region\":\"eu\"}")),
          ("limit", Decimal(@core.DecimalValue::from_string("20.26"))),
          ("doc", rcl_text(row["doc"].stringify())),
          ("text", rcl_text("Report 2026 for eu")),
          ("kind", rcl_text("stripe")),
          ("n", Int(2026L)),
          ("amount", Decimal(@core.DecimalValue::from_string("20.26"))),
          ("due_at", Int(1500L)),
        ]),
      )
      let _ = writer.update_fact(
        "Card",
        And(Eq("id", id), Eq("fence", Int(0L))),
        Map([("status", rcl_text("queued"))]),
      )
    })
    let mut rung = ""
    managed.controller.register_action("Ring", (_writer, ctx) => {
      rung = columns
        .map(name => @debug.to_string(ctx.payload.get(name)))
        .join(" ")
    })
    let _ = managed.dispatch_internal("Put", @runtime.InteractionContext::new())
    let sent : Array[(String, String)] = []
    let note = async fn(what : String, sql : String) {
      for i, kept in db.query(sql, []) {
        if kept.get("p") is Some(Text(text)) {
          sent.push(("\{what} \{i + 1}", text))
        }
      }
    }
    note(
      "outbox", "SELECT \"payload_json\" AS p FROM \"_Outbox_\" WHERE \"topic\" <> 'render'",
    )
    note(
      "old row", "SELECT \"old_record_json\" AS p FROM \"_Outbox_\" WHERE \"old_record_json\" IS NOT NULL",
    )
    note(
      "command", "SELECT \"payload_json\" AS p FROM \"_Outbox_\" WHERE \"topic\" = 'render'",
    )
    note("timer", "SELECT \"payload_json\" AS p FROM \"_ScheduledTrigger_\"")
    clock.set(2000L)
    let _ = managed.triggers
      .unwrap()
      .drain_due_triggers(managed.controller, lease_owner="t")
    note(
      "event", "SELECT \"payload_json\" AS p FROM \"_InteractionEvent_\" WHERE \"interaction_name\" = 'Ring'",
    )
    let told = sent.map(one => {
      let (what, text) = one
      let json = @json.parse(text) catch { _ => return "\{what}: no JSON" }
      let of = match json {
        { "input": input, .. } => input
        other => other
      }
      guard of is Object(fields) else { return "\{what}: no object" }
      let changed = columns.filter(name => {
        let kept = match fields.get(name) {
          Some(String(text)) if name == "doc" =>
            Some(@json.parse(text)) catch {
              _ => None
            }
          other => other
        }
        kept != row.get(name)
      })
      let secrets = ["pin", "conf", "limit"].filter(name => {
        fields.contains(name)
      })
      "\{what}: changed \{changed.join(" ")}, secrets \{secrets.join(" ")}"
    })
    "\{told.join("\n")}\nrung with \{rung.contains("REDACTED")} \{rung.contains("Report 2026 for eu")}"
  })
  let names = [
    "outbox 1", "outbox 2", "outbox 3", "outbox 4", "outbox 5", "outbox 6", "old row 1",
    "old row 2", "old row 3", "old row 4", "command 1", "timer 1", "event 1",
  ]
  assert_eq(
    actual,
    names.map(name => "\{name}: changed , secrets ").join("\n") +
    "\nrung with false true",
  )
}

///|
/// The number, the words and the name of a field that a secret column holds are also in the ids, the
/// columns and the context of the dispatch, where they are nobody's secret.
async test "a replay gives back what the first dispatch did" {
  let secret = @core.FieldSensitivity::Secret
  let idempotency = Some(@core.IdempotencySpec::new("payload.key"))
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "sst_replay",
      entities=[
        @core.Entity::new("Card", properties=[
          @core.Property::int("pin", nullable=true, sensitivity=secret),
          @core.Property::json("conf", nullable=true, sensitivity=secret),
        ]),
        @core.Entity::new("Order", properties=[
          @core.Property::string("kind", nullable=true),
          @core.Property::int("year", nullable=true),
          @core.Property::float("rate", nullable=true),
          @core.Property::decimal(
            "amount",
            precision=10,
            scale=2,
            nullable=true,
          ),
          @core.Property::json("doc", nullable=true),
          @core.Property::string("note", nullable=true),
        ]),
      ],
      relations=[
        @core.Relation::new(
          name=Some("Pays"),
          source="Order",
          source_property="card",
          target="Card",
          target_property="orders",
          cardinality=ManyToOne,
        ),
      ],
      interactions=[
        @core.Interaction::internal(
          name="Buy",
          action=@core.Action::new("Buy", kind=Custom("Buy")),
          payload=Some(
            @core.Payload::new([
              @core.PayloadItem::new("key", Scalar(String)),
              @core.PayloadItem::new("doc", Scalar(Json), required=false),
            ]),
          ),
          idempotency~,
        ),
      ],
      event_sources=[
        @core.EventSource::new(
          "bought",
          @core.interaction_event_entity_name,
          idempotency~,
        ),
      ],
    ),
  ])
  let doc = "{\"pin\":[2026,{\"pin\":\"stripe\"}],\"stripe\":{\"conf\":2026},\"text\":\"{\\\"pin\\\":2026}\"}"
  let given : Map[String, Json] = {
    "order": "order-2026",
    "year": 2026,
    "via": { "stripe": "stripe" },
    "text": "{ \"year\" : 2026 }",
  }
  let actual = rcl_on_both("sst_replay", async fn(db) {
    let ctrl = @axiom.new_managed_controller(schema, db).controller
    ctrl.setup()
    ctrl.register_action("Buy", async fn(writer, _ctx) {
      let _ = writer.delete_fact("Order", All)
      let _ = writer.delete_fact("Card", All)
      let _ = writer.create_fact(
        "Card",
        Map([
          ("id", rcl_text("card-2026")),
          ("pin", Int(2026L)),
          ("conf", rcl_text("{\"provider\":\"stripe\"}")),
        ]),
      )
      let order = rcl_text("order-2026")
      let _ = writer.create_fact(
        "Order",
        Map([
          ("id", order),
          ("kind", rcl_text("stripe")),
          ("year", Int(2026L)),
          ("rate", Float(2026.5)),
          ("amount", Decimal(@core.DecimalValue::from_string("20.26"))),
          ("doc", rcl_text(doc)),
          ("note", rcl_text(doc)),
        ]),
      )
      let _ = writer.create_relation("Pays", "order-2026", "card-2026")
      let _ = writer.update_fact(
        "Order",
        Eq("id", order),
        Map([("year", Int(2027L))]),
      )
    })
    let handed : Array[Map[String, Json]] = []
    for name in ["Buy", "bought"] {
      ctrl.register_after_dispatch(name, _ctx => {
        let more = given.copy()
        more.set("pin", 2026)
        more.set("deep", [{ "conf": 1 }])
        more
      })
      ctrl.register_post_commit(name, ctx => {
        handed.push(ctx.after_dispatch_context)
        Some(Json::object(ctx.after_dispatch_context))
      })
    }
    let with_key = (key : String) => {
      @runtime.InteractionContext::new(
        payload=Map([("key", rcl_text(key)), ("doc", rcl_text(doc))]),
      )
    }
    let options = @runtime.DispatchOptions::new(
      internal_credential=Some(
        @runtime.InternalDispatchCredential::system("sst"),
      ),
    )
    let ways : Array[(String, async () -> @runtime.DispatchResult)] = [
      ("alone", () => ctrl.dispatch("Buy", with_key("a"), options~)),
      (
        "in a transaction",
        async fn() {
          ctrl.run_in_business_transaction(
            @runtime.BusinessTransactionOptions::new(name="buy"),
            async fn(scope) {
              scope.dispatch(
                "Buy",
                with_key("b"),
                internal_credential=options.internal_credential,
              )
            },
          ).value
        },
      ),
      (
        "event source",
        () => ctrl.dispatch_event_source("bought", with_key("c")),
      ),
    ]
    let expected = given.copy()
    expected.set("deep", [{}])
    let told : Array[String] = []
    for way in ways {
      let (name, dispatch) = way
      let first = dispatch()
      let again = dispatch()
      let orders = again.mutations.filter(event => event.record_name == "Order")
      let whole = orders.iter().all(event => event.record_id == "order-2026") &&
        (
          orders.is_empty() ||
          (
            orders[orders.length() - 1].record
            is Some(
              { fields: { "kind": Text("stripe"), "note": Text(note), .. }, .. },
            ) &&
            note == doc
          )
        )
      let without = !@debug.to_string(again.mutations).contains("provider")
      told.push(
        "\{name}: \{again.outcome is Some(Replayed)} mutations \{again.mutations == first.mutations} \{whole} \{without}, context \{first.after_dispatch_context == expected} \{again.after_dispatch_context == expected}, id \{again.event_id == first.event_id}",
      )
    }
    told.push(
      "handed \{handed.length()} \{handed.iter().all(one => one == expected)}",
    )
    let kept = db.query(
      "SELECT \"context_json\" FROM \"_DispatchIdempotency_\"",
      [],
    )
    let same = kept
      .iter()
      .all(row => {
        guard row.get_at(0) is Some(Text(text)) else { return false }
        let context = @json.parse(text) catch { _ => return false }
        context == Json::object(expected)
      })
    told.push("kept \{kept.length()} \{same}")
    told.join("\n")
  })
  let same = "true mutations true true true, context true true, id true"
  assert_eq(
    actual,
    [
      "alone: \{same}",
      "in a transaction: \{same}",
      "event source: \{same}",
      "handed 3 true",
      "kept 3 true",
    ].join("\n"),
  )
}
