// Half a surrogate pair in what the kernel writes as JSON: a payload, the
// answer of an external process, a patch. `Json::stringify` ends the process,
// on native and on js, where the second half of a pair stands without the first
// next to a character that JSON escapes. Each case is a test of its own, as each
// used to end the process.

///|
fn hsj_units(units : Array[Int32]) -> String {
  let out = StringBuilder()
  for unit in units {
    out.write_char(unit.unsafe_to_char())
  }
  out.to_string()
}

///|
/// Text with a half where writing it as JSON goes wrong, and where it does not:
/// either half, first or last, on either side of what is escaped, twice, and the
/// two in the wrong order.
fn hsj_broken() -> Array[String] {
  let high = hsj_units([0xD83D])
  let low = hsj_units([0xDE00])
  [
    "a" + high,
    low,
    low + " said \"hi\"",
    "\"" + low,
    "\\" + low,
    "line\n" + low,
    "\u{1}" + low + "\u{1}",
    high + "\"",
    high + high + "\n",
    low + low + "\n",
    low + high + "\"",
    "😀\n" + low + "😀",
  ]
}

///|
/// A job has a document, and is rated by an external process, whose answer or
/// failure it keeps. `Read` and `Act` are told to telemetry alone. Their `pin`
/// has the name of a secret, but is itself declared to be personal data.
fn hsj_schema() -> @core.Schema raise Error {
  let text = @core.PayloadItem::new("note", Scalar(String), required=false)
  let payload = @core.Payload::new([
    text,
    @core.PayloadItem::new(
      "pin",
      Scalar(String),
      required=false,
      sensitivity=Pii(subject_kind="User", subject_key_path="name"),
    ),
    @core.PayloadItem::new(
      "body",
      Scalar(String),
      required=false,
      storage_mode=ExternalBlobRef(max_inline_bytes=8),
    ),
  ])
  let told = fn(name : String, kind : @core.ActionKind, data : @core.Data?) {
    @core.Interaction::public(
      name~,
      action=@core.Action::new(name, kind~),
      payload=Some(payload),
      data~,
      persistence=TelemetryStream,
    )
  }
  let zero = @core.DefaultValueSpec::literal(Json::number(0))
  @core.Schema::compile([
    @core.SchemaModule::new(
      "hsj",
      entities=[
        @core.Entity::new("Job", properties=[
          @core.Property::string("name", nullable=true),
          @core.Property::string("status", nullable=true),
          @core.Property::string("pin", nullable=true, sensitivity=Secret),
          @core.Property::json("doc", nullable=true),
          @core.Property::json("answer", nullable=true),
          @core.Property::int("fence", default_value=Some(zero)),
        ]),
      ],
      interactions=[
        @core.Interaction::internal(
          name="Queue",
          action=@core.Action::new("Queue", kind=Custom("Queue")),
        ),
        @core.Interaction::public(
          name="Kept",
          action=@core.Action::new("Kept", kind=Custom("Kept")),
          payload=Some(@core.Payload::new([text])),
        ),
        told("Read", Get, Some(@core.Data::new("Job"))),
        told("Act", Custom("Act"), None),
      ],
      event_sources=[
        @core.EventSource::new("ping", @core.interaction_event_entity_name),
        @core.EventSource::new(
          "told",
          @core.interaction_event_entity_name,
          persistence=TelemetryStream,
        ),
      ],
      external_processes=[
        @core.ExternalProcessSpec::new(
          name="rate",
          host_entity="Job",
          attempt_fence_property="fence",
          outbox_topic="rate",
          state_property=Some("status"),
          trigger_state=Some("queued"),
          co_owned_properties=["status"],
          on_completed=[
            @core.FieldPatchSpec::new(
              property="answer",
              expr=OutcomePath("answer"),
            ),
          ],
          on_failed=[
            @core.FieldPatchSpec::new(
              property="answer",
              expr=OutcomePath("reason"),
            ),
          ],
        ),
      ],
    ),
  ])
}

///|
/// A runtime on `db`, with one job `j` that waits to be rated.
async fn hsj_runtime(
  db : &@driver.DatabaseDriver,
  sink : @runtime.InMemoryTelemetrySink,
  blobs : &@storage.ExternalBlobStore,
) -> @axiom.ManagedRuntime {
  let rt = @axiom.new_managed_controller(
    hsj_schema(),
    db,
    clock=@runtime.ManualClock::new(initial_ms=1000L),
    telemetry_sink=Some(sink),
    blob_store=Some(blobs),
  )
  rt.setup()
  for name in ["Kept", "Act"] {
    rt.controller.register_action(name, fn(_w, _ctx) { () })
  }
  rt.controller.register_action("Queue", async fn(w, _ctx) {
    ignore(w.create_fact("Job", Map([("id", rcl_text("j"))])))
    let row = @storage.MatchExp::And(
      Eq("id", rcl_text("j")),
      Eq("fence", Int(0L)),
    )
    ignore(w.update_fact("Job", row, Map([("status", rcl_text("queued"))])))
  })
  ignore(rt.dispatch_internal("Queue", @runtime.InteractionContext::new()))
  rt
}

///|
async fn hsj_on_both(
  name : String,
  body : async (String, @axiom.ManagedRuntime, &@driver.DatabaseDriver) -> Unit,
) -> Unit {
  wtw_on_both(name, async fn(db, on) {
    let sink = @runtime.InMemoryTelemetrySink::new()
    body(on, hsj_runtime(db, sink, @storage.InMemoryBlobStore::new()), db)
  })
}

///|
async fn hsj_state(rt : @axiom.ManagedRuntime) -> String {
  let jobs = @debug.to_string(rt.controller.find_records("Job"))
  let events = rt.controller.count(@core.interaction_event_entity_name)
  "\{jobs} \{events}"
}

///|
fn hsj_note(note : String) -> @runtime.InteractionContext {
  @runtime.InteractionContext::new(payload=Map([("note", rcl_text(note))]))
}

///|
/// Each of `hsj_broken` in a value and in a key, below the top.
fn hsj_documents() -> Array[Json] {
  let documents : Array[Json] = []
  for text in hsj_broken() {
    let value = Json::string(text)
    let key = Json::object(Map([(text, Json::number(1))]))
    documents.push(Json::object(Map([("a", Json::array([value]))])))
    documents.push(Json::object(Map([("a", Json::array([key]))])))
  }
  documents
}

///|
/// That each `run` is refused by an error that can be written out, and changes
/// nothing.
async fn hsj_all_refused(
  on : String,
  rt : @axiom.ManagedRuntime,
  runs : Array[async () -> Unit raise Error],
) -> Unit {
  let before = hsj_state(rt)
  for i, run in runs {
    assert_eq((on, i, hsp_told(run)), (on, i, "refused, whole: true"))
    assert_eq((on, i, hsj_state(rt)), (on, i, before))
  }
}

///|
async test "json: a payload with half a surrogate pair anywhere is refused" {
  hsj_on_both("hsj_payload", async fn(on, rt, _db) {
    hsj_all_refused(
      on,
      rt,
      hsj_broken().map(text => {
        async fn() { ignore(rt.dispatch("Kept", hsj_note(text))) }
      }),
    )
    let text = "line\n😀 said \"hi\" \\ \u{1}"
    ignore(rt.dispatch("Kept", hsj_note(text)))
    let events = rt.controller.find_records(
      @core.interaction_event_entity_name,
      match_exp=Eq("interaction_name", rcl_text("Kept")),
    )
    guard events is [event] &&
      event.get("payload_json") is Some(Text(json)) &&
      @json.parse(json) is Object({ "note": String(kept), .. }) else {
      fail("\{on}: no event is kept")
    }
    assert_eq((on, kept), (on, text))
  })
}

///|
async test "json: an event with half a surrogate pair anywhere is refused" {
  hsj_on_both("hsj_event", async fn(on, rt, _db) {
    hsj_all_refused(
      on,
      rt,
      hsj_broken().map(text => {
        async fn() {
          ignore(rt.controller.dispatch_event_source("ping", hsj_note(text)))
        }
      }),
    )
  })
}

///|
async test "json: a column with half a surrogate pair anywhere is refused" {
  hsj_on_both("hsj_column", async fn(on, rt, _db) {
    let runs : Array[async () -> Unit raise Error] = []
    for text in hsj_broken() {
      for property in ["name", "doc"] {
        runs.push(async fn() {
          rt.controller.register_action("Act", async fn(w, _ctx) {
            let patch = Map([(property, rcl_text(text))])
            ignore(w.update_fact("Job", Eq("id", rcl_text("j")), patch))
          })
          ignore(rt.dispatch("Act", @runtime.InteractionContext::new()))
        })
      }
    }
    hsj_all_refused(on, rt, runs)
  })
}

///|
async test "json: a document with half a surrogate pair anywhere is not decoded" {
  hsj_on_both("hsj_decode", async fn(on, rt, _db) {
    hsj_all_refused(
      on,
      rt,
      hsj_documents().map(document => {
        fn() raise {
          let patch = Json::object(Map([("doc", document)]))
          ignore(rt.controller.decode_entity_patch_json("Job", patch))
        }
      }),
    )
  })
}

///|
async test "json: an answer with half a surrogate pair anywhere is refused" {
  hsj_on_both("hsj_answer", async fn(on, rt, _db) {
    let runs : Array[async () -> Unit raise Error] = []
    for document in hsj_documents() {
      // Also where no declared patch reads it.
      for name in ["answer", "more"] {
        runs.push(async fn() {
          let answer = Map([(name, document)])
          ignore(rt.settle_external_process("rate", "j", 1L, Completed(answer)))
        })
      }
    }
    hsj_all_refused(on, rt, runs)
    let whole = Map([("answer", Json::object(Map([("\"😀\n", "\\😀")])))])
    ignore(rt.settle_external_process("rate", "j", 1L, Completed(whole)))
    let job = rt.controller.find_one("Job", Eq("id", rcl_text("j"))).unwrap()
    guard job.get("answer") is Some(Text(kept)) else {
      fail("\{on}: no answer is kept")
    }
    assert_eq((on, Some(@json.parse(kept))), (on, whole.get("answer")))
  })
}

///|
/// Why a process failed is told like any error: refused, the failure would be
/// settled never.
async test "json: a failure told with half a surrogate pair is settled" {
  hsj_on_both("hsj_failed", async fn(on, rt, _db) {
    let reason = Json::object(
      Map([("text", Json::string("line\n" + hsj_units([0xDE00])))]),
    )
    let told = hsp_told(async fn() {
      let failed = Map([("reason", reason)])
      ignore(rt.settle_external_process("rate", "j", 1L, Failed(failed)))
    })
    assert_eq((on, told), (on, "done"))
    let job = rt.controller.find_one("Job", Eq("id", rcl_text("j"))).unwrap()
    guard job.get("answer") is Some(Text(kept)) else {
      fail("\{on}: no reason is kept")
    }
    let whole = Json::object(Map([("text", Json::string("line\n\u{FFFD}"))]))
    assert_eq((on, @json.parse(kept)), (on, whole))
  })
}

///|
/// The process ended after the answer and before the failure was counted, so the
/// entry was handed out again without end.
async test "json: a handler that answers with half a surrogate pair fails, and its entry ends as a dead letter" {
  hsj_on_both("hsj_worker", async fn(on, rt, db) {
    let worker = rt.new_worker(
      config=@async_computations.ManagedWorkerConfig::new(worker_id="w"),
    )
    let mut asked = 0
    worker.register_external_process_handler("rate", _command => {
      asked += 1
      let text = Json::string(hsj_units([0xDE00]) + " said \"hi\"")
      Completed(Map([("answer", Json::object(Map([("text", text)])))]))
    })
    let entries = rt.outbox.unwrap()
    let retries = entries.list_entries(db)[0].max_retries
    for round in 1..<=(retries + 1) {
      let report = worker.poll_outbox_once(
        now_ms=Some(1000L + round.to_int64() * 86400000L),
      )
      assert_eq((on, round, report.outbox_failed), (on, round, 1))
      assert_true(report.outbox_errors.iter().all(hsp_is_whole))
      let entry = entries.list_entries(db)[0]
      assert_eq((on, asked, entry.attempts), (on, round, round))
      let reason = entry.last_error.unwrap()
      assert_eq(
        (on, reason, reason.contains("half a surrogate pair")),
        (on, reason, true),
      )
      assert_eq(
        (on, round, entry.status is DeadLetter),
        (on, round, round > retries),
      )
    }
    let report = worker.poll_outbox_once(now_ms=Some(100L * 86400000L))
    assert_eq((on, report.outbox_claimed, asked), (on, 0, retries + 1))
  })
}

///|
/// Keeps nothing.
struct HsjNoBlobs {}

///|
impl @storage.ExternalBlobStore for HsjNoBlobs with fn put(_self, _bytes) {
  raise @storage.StorageError::Unsupported("the store is away")
}

///|
impl @storage.ExternalBlobStore for HsjNoBlobs with fn get(_self, _uri) {
  None
}

///|
impl @storage.ExternalBlobStore for HsjNoBlobs with fn delete(_self, _uri) {
  false
}

///|
/// The payloads told of when each of the interactions, on its own and within a
/// transaction, and the event source is given `payload`.
async fn hsj_telemetry(
  blobs : &@storage.ExternalBlobStore,
  payload : Map[String, @driver.SqlValue],
) -> Array[(String, String)] {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let sink = @runtime.InMemoryTelemetrySink::new()
  let rt = hsj_runtime(db, sink, blobs)
  sink.clear()
  let ctx = @runtime.InteractionContext::new(payload~)
  for name in ["Read", "Act"] {
    ignore(rt.dispatch(name, ctx))
    let options = @runtime.BusinessTransactionOptions::new(name="both")
    ignore(
      rt.controller.run_in_business_transaction(options, async fn(tx) {
        ignore(tx.dispatch(name, ctx))
      }),
    )
  }
  ignore(rt.controller.dispatch_event_source("told", ctx))
  db.close()
  sink.events().map(event => (event.interaction_name, event.payload_json))
}

///|
/// Telemetry is told of what has happened, so it refuses nothing; an item that
/// it cannot tell as it would be stored it leaves out, and only that. It used to
/// tell the whole payload another way, with the secret and the large text in it.
async test "json: telemetry leaves out what it cannot write, and tells no secret with the rest" {
  let large = "a text of more than eight bytes "
  let kept = () => {
    let store : &@storage.ExternalBlobStore = @storage.InMemoryBlobStore::new()
    store
  }
  let omitted : Json = { "__axiom_payload_omitted__": true }
  // The event source declares no item, and so none that is kept elsewhere.
  let cases : Array[(String, &@storage.ExternalBlobStore, String, Json?, Json)] = [
    ("whole", kept(), large, None, Json::string(large)),
    ("half", kept(), large + hsj_units([0xD83D]), Some(omitted), omitted),
    ("no store", HsjNoBlobs::{ }, large, Some(omitted), Json::string(large)),
    (
      "half, escaped",
      kept(),
      "line\n" + hsj_units([0xDE00]),
      Some(omitted),
      omitted,
    ),
  ]
  for case in cases {
    let (why, store, body, by_interaction, by_event_source) = case
    let events = hsj_telemetry(
      store,
      Map([
        ("pin", rcl_text("the-pin")),
        ("note", rcl_text("a note")),
        ("body", rcl_text(body)),
      ]),
    )
    assert_eq(
      (why, events.map(event => event.0)),
      (why, ["Read", "Read", "Act", "Act", "told"]),
    )
    for event in events {
      let (name, json) = event
      guard @json.parse(json) is Object(payload) else {
        fail("\{why}, \{name}: not an object")
      }
      let keys = payload.keys().collect()
      assert_eq((why, name, keys), (why, name, ["note", "body"]))
      assert_eq(payload.get("note"), Some(Json::string("a note")))
      let told = payload.get("body")
      if name == "told" {
        assert_eq((why, told), (why, Some(by_event_source)))
      } else if by_interaction is Some(_) {
        assert_eq((why, name, told), (why, name, by_interaction))
      } else {
        assert_true(told is Some(Object({ "__axiom_blob_ref__": True, .. })))
      }
    }
  }
}
