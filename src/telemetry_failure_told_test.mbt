// What a telemetry sink fails with is told in the report of what comes after the commit. What was
// written stays, and what comes after the telemetry is done all the same.

///|
priv suberror TftDown {
  Down
  Later
}

///|
priv struct TftSink {
  asked : Array[String]
  /// The names whose telemetry fails.
  failing : Array[String]
  /// Raised in place of `Down`: an error of the kernel is told with its words.
  words : String?
}

///|
impl @runtime.TelemetrySink for TftSink with fn emit(self, event) {
  self.asked.push(event.interaction_name)
  if self.failing.contains(event.interaction_name) {
    match self.words {
      Some(words) => raise @runtime.RuntimeError::Unsupported(words)
      None => raise TftDown::Down
    }
  }
}

///|
/// Everything in it has telemetry: `Put` and `Other` write, `Look` reads, the source `Ping` leaves nothing and
/// `Once` its key. `Put` is also what the trigger of a due `Job` dispatches.
async fn tft_app(
  db : &@driver.DatabaseDriver,
  sink : TftSink,
  after : Array[String],
) -> @axiom.ManagedRuntime raise Error {
  let interaction = (name, kind : @core.ActionKind) => {
    @core.Interaction::new(
      name~,
      visibility=Public,
      action=@core.Action::new(name, kind~),
      payload=Some(
        @core.Payload::new([
          @core.PayloadItem::new(
            "pin",
            Scalar(String),
            sensitivity=Secret,
            required=false,
          ),
          @core.PayloadItem::new("key", Scalar(String), required=false),
        ]),
      ),
      persistence=TelemetryStream,
    )
  }
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "tft",
      entities=[
        @core.Entity::new("Note", properties=[@core.Property::string("text")]),
        @core.Entity::new("Job", properties=[
          @core.Property::int("due_at", nullable=true),
        ]),
      ],
      interactions=[
        interaction("Put", Custom("Put")),
        interaction("Other", Custom("Other")),
        interaction("Look", Get),
      ],
      event_sources=[
        @core.EventSource::new(
          "Ping",
          @core.interaction_event_entity_name,
          persistence=TelemetryStream,
        ),
        @core.EventSource::new(
          "Once",
          @core.interaction_event_entity_name,
          persistence=TelemetryStream,
          idempotency=Some(@core.IdempotencySpec::new("payload.key")),
        ),
      ],
      side_effects=[
        @core.RecordMutationSideEffect::new(
          name="note",
          record_name="Note",
          mutation_types=[Create],
          handler_name="note",
        ),
      ],
      scheduled_triggers=[
        @core.ScheduledTriggerSpec::new(
          name="due",
          host_entity="Job",
          due_at_property="due_at",
          target_interaction=Some("Put"),
        ),
      ],
    ),
  ])
  let managed = @axiom.new_managed_controller(
    schema,
    db,
    clock=@runtime.ManualClock::new(initial_ms=1000L),
  )
  let ctrl = managed.controller
  ctrl.set_telemetry_sink(Some(sink))
  for name in ["Put", "Other"] {
    ctrl.register_action(name, async fn(writer, _ctx) {
      let _ = writer.create_fact("Note", Map([("text", css_text("n"))]))
    })
  }
  ctrl.register_post_commit("Put", _ctx => {
    after.push("post commit")
    raise TftDown::Later
  })
  ctrl.register_side_effect_handler("note", (_ctx, _event) => {
    after.push("side effect")
    None
  })
  managed.setup()
  managed
}

///|
fn tft_failures(failures : Array[@runtime.PostCommitPhaseFailure]) -> String {
  failures.map(one => "\{one.name}: \{one.message}").join("; ")
}

///|
fn tft_of(res : @runtime.DispatchResult) -> String {
  "\{@debug.to_string(res.post_commit_phase.status)} " +
  tft_failures(res.post_commit_phase.failures)
}

///|
/// What is told of each way to have telemetry sent.
async fn tft_told(
  managed : @axiom.ManagedRuntime,
  key : String,
) -> Array[(String, String)] raise Error {
  let ctrl = managed.controller
  let ctx = @runtime.InteractionContext::new(
    payload=Map([("key", css_text(key)), ("pin", css_text("7319"))]),
  )
  let writer = ctrl.test_writer(@test_support.TestCap::mint())
  let _ = writer.delete_fact("Job", All)
  let _ = writer.create_fact("Job", Map([("due_at", css_int(500L))]))
  let told = [
    ("a write", tft_of(ctrl.dispatch("Put", ctx))),
    ("a read", tft_of(ctrl.dispatch("Look", ctx))),
    ("a source", tft_of(ctrl.dispatch_event_source("Ping", ctx))),
    ("a source with a key", tft_of(ctrl.dispatch_event_source("Once", ctx))),
    ("the same key", tft_of(ctrl.dispatch_event_source("Once", ctx))),
  ]
  let fired = match managed.drain_due_triggers() {
    [Fired(post_commit_failures~, ..)] => tft_failures(post_commit_failures)
    other => @debug.to_string(other)
  }
  told.push(("a trigger", fired))
  let done = ctrl.run_in_business_transaction(
    @runtime.BusinessTransactionOptions::new(),
    async fn(bt) {
      bt.with_savepoint(async fn(bt) {
        let _ = bt.dispatch("Put", ctx)
        raise @runtime.RuntimeError::Unsupported("undone")
      }) catch {
        _ => ()
      }
      let _ = bt.dispatch("Look", ctx)
      let _ = bt.dispatch("Other", ctx)
      let _ = bt.dispatch("Put", ctx)
    },
  )
  for res in done.dispatch_results {
    told.push(("a business transaction, \{res.interaction_name}", tft_of(res)))
  }
  told
}

///|
async test "telemetry: what a sink fails with is told, and changes nothing else" {
  css_on_both("tft_told", async fn(db) {
    let sink : TftSink = { asked: [], failing: [], words: None, }
    let after : Array[String] = []
    let managed = tft_app(db, sink, after)
    let later = "__postCommit: " + (TftDown::Later : Error).to_string()
    assert_eq(tft_told(managed, "k1"), [
      ("a write", "Failed " + later),
      ("a read", "NotRun "),
      ("a source", "NotRun "),
      ("a source with a key", "Complete "),
      ("the same key", "NotRun "),
      ("a trigger", later),
      ("a business transaction, Other", "Complete "),
      ("a business transaction, Put", "Failed " + later),
    ])
    // Neither the same key again nor what a savepoint has undone has telemetry. The last three are
    // of the business transaction.
    let asked = ["Put", "Look", "Ping", "Once", "Put", "Look", "Other", "Put"]
    assert_eq(sink.asked, asked)
    let done = after.copy()
    let notes = managed.controller.count("Note")
    sink.asked.clear()
    after.clear()
    sink.failing.append(["Put", "Look", "Ping", "Once"])
    let down = "telemetry: " + (TftDown::Down : Error).to_string()
    let told = tft_told(managed, "k2")
    assert_eq(sink.asked, asked)
    assert_eq(after, done)
    assert_eq(managed.controller.count("Note"), notes * 2L)
    assert_eq(told, [
      ("a write", "Failed \{down}; \{later}"),
      ("a read", "Failed " + down),
      ("a source", "Failed " + down),
      ("a source with a key", "Failed " + down),
      ("the same key", "NotRun "),
      ("a trigger", "\{down}; \{later}"),
      ("a business transaction, Other", "Complete "),
      ("a business transaction, Put", "Failed \{down}; \{later}"),
    ])
  })
}

///|
async test "telemetry: what a sink fails with is told without the secrets of the dispatch" {
  css_on_both("tft_secret", async fn(db) {
    let sink : TftSink = {
      asked: [],
      failing: ["Put", "Look"],
      words: Some("no 7319"),
    }
    let managed = tft_app(db, sink, [])
    // The trigger dispatches without the secret: there it is a word like any other.
    let told = Map::from_array(tft_told(managed, "k"))
    for place in ["a write", "a read", "a business transaction, Put"] {
      let one = told.get(place).unwrap()
      assert_true(
        one.contains("telemetry: no [REDACTED]"),
        msg="\{place}: \{one}",
      )
    }
  })
}

///|
async test "telemetry: a dispatch that fails has none, and fails with its own error" {
  css_on_both("tft_failed", async fn(db) {
    let sink : TftSink = { asked: [], failing: ["Put"], words: None, }
    let managed = tft_app(db, sink, [])
    let ctrl = managed.controller
    ctrl.register_action("Put", (_writer, _ctx) => raise TftDown::Later)
    let own = "TftDown.Later"
    let alone = try
      ctrl.dispatch("Put", @runtime.InteractionContext::new())
    catch {
      err => @debug.to_string(err)
    } noraise {
      _ => "done"
    }
    assert_true(alone.contains(own), msg=alone)
    let within = try
      ctrl.run_in_business_transaction(
        @runtime.BusinessTransactionOptions::new(),
        async fn(bt) {
          let _ = bt.dispatch("Look", @runtime.InteractionContext::new())
          let _ = bt.dispatch("Put", @runtime.InteractionContext::new())
        },
      )
    catch {
      err => @debug.to_string(err)
    } noraise {
      _ => "done"
    }
    assert_true(within.contains(own), msg=within)
    assert_eq(sink.asked, [])
  })
}
