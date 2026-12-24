// What a transaction has committed is not told as an error of the operation: what fails after the
// commit is told beside the result, and what was still to run after the commit runs.
//
// Every case runs on SQLite and on PostgreSQL (`rcl_on_both`).

///|
/// A store of external texts that is away when it is asked to delete one.
priv struct AtcBlobs {
  kept : @storage.InMemoryBlobStore
  mut away : Bool
  /// The connection of the store is busy: of such an error the kernel says "try again" elsewhere.
  busy : Bool
  put : Array[String]
  asked : Array[String]
}

///|
impl @storage.ExternalBlobStore for AtcBlobs with fn put(self, bytes) {
  let blob = (self.kept : &@storage.ExternalBlobStore).put(bytes)
  self.put.push(blob.uri)
  blob
}

///|
impl @storage.ExternalBlobStore for AtcBlobs with fn get(self, uri) {
  (self.kept : &@storage.ExternalBlobStore).get(uri)
}

///|
impl @storage.ExternalBlobStore for AtcBlobs with fn delete(self, uri) {
  self.asked.push(uri)
  if self.away {
    if self.busy {
      raise @storage.StorageError::Driver(ConnectionBusy("the store is busy"))
    }
    raise @storage.StorageError::Unsupported("the store is away")
  }
  (self.kept : &@storage.ExternalBlobStore).delete(uri)
}

///|
/// Which operations have hooks that refuse, before the commit and after it.
priv struct AtcRefusing {
  before : (Array[@storage.RecordMutationEvent]) -> Bool
  after : (String) -> Bool
}

///|
impl @runtime.RuntimeHook for AtcRefusing with fn on_setup(_self, _s, _d) {
  ()
}

///|
impl @runtime.RuntimeHook for AtcRefusing with fn before_commit(
  self,
  _tx,
  events,
) {
  if (self.before)(events) {
    raise @runtime.RuntimeError::Unsupported("not to be removed")
  }
}

///|
impl @runtime.RuntimeHook for AtcRefusing with fn after_commit(
  self,
  op,
  _events,
) {
  if (self.after)(op) {
    raise @runtime.RuntimeError::Unsupported("no place for it")
  }
}

///|
impl @runtime.RuntimeHook for AtcRefusing with fn on_async_scheduled(
  _self,
  _ctx,
  _comp_id,
  _target,
  _host_id,
  _payload,
) {
  ()
}

///|
/// `Forget` writes a row of `Note` and erases a `Person`, two of whose texts are in the store. The
/// trigger of a `Job` dispatches it, and where `patched` then writes to the `Job`.
fn atc_schema(patched : Bool) -> @core.Schema raise Error {
  let kept_outside = fn(name : String) {
    @core.Property::new(
      name,
      @core.PropertyKind::Scalar(@core.ScalarType::String),
      nullable=true,
      storage_mode=@core.StorageMode::ExternalBlobRef(max_inline_bytes=8),
      sensitivity=Pii(subject_kind="Person", subject_key_path="id"),
    )
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "atc",
      entities=[
        @core.Entity::new("Person", properties=[
          kept_outside("letter"),
          kept_outside("story"),
        ]),
        @core.Entity::new("Note", properties=[@core.Property::string("text")]),
        @core.Entity::new("Job", properties=[
          @core.Property::int("due_at", nullable=true),
          @core.Property::int("fence"),
          @core.Property::string("mark", nullable=true),
        ]),
      ],
      interactions=[
        @core.Interaction::public(
          name="Forget",
          action=@core.Action::new("forget"),
          payload=Some(
            @core.Payload::new([
              @core.PayloadItem::new("record_id", Scalar(String), required=true),
            ]),
          ),
          auto_erase_subject=Some(
            @core.AutoEraseSubjectSpec::new(
              subject_kind="Person",
              subject_id_path="payload.record_id",
            ),
          ),
        ),
      ],
      scheduled_triggers=[
        @core.ScheduledTriggerSpec::new(
          name="due",
          host_entity="Job",
          due_at_property="due_at",
          fence_property=Some("fence"),
          target_interaction=Some("Forget"),
          on_due_patches=if patched {
            [
              @core.FieldPatchSpec::new(
                property="mark",
                expr=Literal(@core.JsonLiteral::new(Json::string("patched"))),
              ),
            ]
          } else {
            []
          },
        ),
      ],
    ),
  ])
}

///|
/// How the erasure of a person is begun.
#derive(Debug)
priv enum AtcWay {
  Dispatched
  InBusinessTransaction
  Erased
  ByTimer(patched~ : Bool)
}

///|
fn atc_told(
  outcome : @axiom.DrainTriggerOutcome,
) -> Array[@runtime.PostCommitPhaseFailure] {
  match outcome {
    Fired(post_commit_failures~, ..)
    | StaleFenceSkipped(post_commit_failures~, ..)
    | FailedRetry(post_commit_failures~, ..)
    | MovedToDeadLetter(post_commit_failures~, ..)
    | Rescheduled(post_commit_failures~, ..) => post_commit_failures
  }
}

///|
async fn atc_store_away(
  db : &@driver.DatabaseDriver,
  way : AtcWay,
  busy : Bool,
) -> String raise Error {
  let blobs : AtcBlobs = {
    kept: @storage.InMemoryBlobStore::new(),
    away: false,
    busy,
    put: [],
    asked: [],
  }
  let clock = @runtime.ManualClock::new(initial_ms=1000L)
  let schema = atc_schema(way is ByTimer(patched=true))
  let ctrl = @runtime.Controller::new(
    schema,
    db,
    clock~,
    blob_store=Some(blobs),
  )
  let engine = @axiom.ScheduledTriggerEngine::new(schema, clock~)
  engine.attach(ctrl)
  let ran : Array[String] = []
  ctrl.register_action("Forget", async fn(w, _c) {
    let _ = w.create_fact("Note", Map([("text", rcl_text("n"))]))
  })
  ctrl.register_post_commit("Forget", _c => {
    ran.push("handler")
    None
  })
  ctrl.setup()
  let writer = ctrl.test_writer(@test_support.TestCap::mint())
  let _ = writer.create_fact(
    "Person",
    Map([
      ("id", rcl_text("p")),
      ("letter", rcl_text("a long text that goes to the store")),
      ("story", rcl_text("another long text that goes to the store")),
    ]),
  )
  if way is ByTimer(..) {
    let _ = writer.create_fact(
      "Job",
      Map([("id", rcl_text("p")), ("due_at", Int(500L)), ("fence", Int(1L))]),
    )
  }
  ctrl.register_hook(
    GtaHook::new(after_commit=(op, _events) => {
      if op == "erase_subject" || !op.contains(":") {
        ran.push("hook")
      }
    }),
  )
  blobs.away = true
  let ctx = @runtime.InteractionContext::new(
    payload=Map([("record_id", rcl_text("p"))]),
  )
  let (said, failures) : (String, Array[@runtime.PostCommitPhaseFailure]) = try {
    match way {
      Dispatched =>
        ("done", ctrl.dispatch("Forget", ctx).post_commit_phase.failures)
      InBusinessTransaction => {
        let ended = ctrl.run_in_business_transaction(
          @runtime.BusinessTransactionOptions::default(),
          bt => ignore(bt.dispatch("Forget", ctx)),
        )
        ("done", ended.dispatch_results[0].post_commit_phase.failures)
      }
      Erased =>
        ("done", ctrl.erase_subject("Person", "p", Erase).post_commit_failures)
      ByTimer(..) => {
        let failures : Array[@runtime.PostCommitPhaseFailure] = []
        let mut fired = 0
        for outcome in engine.drain_due_triggers(ctrl) {
          if outcome is Fired(..) {
            fired += 1
          }
          failures.append(atc_told(outcome))
        }
        // Nothing is left to do again.
        fired += engine
          .drain_due_triggers(ctrl, now_ms=Some(864000000L))
          .length()
        ("fired \{fired}", failures)
      }
    }
  } catch {
    err => ("RAISED " + @debug.to_string(err), [])
  }
  let named = blobs.put.filter(uri => {
    failures.iter().any(failure => failure.message.contains(uri))
  })
  let rows = async fn(table : String) {
    db.query("SELECT 1 AS \"one\" FROM \"\{table}\"", []).length()
  }
  "\{said}; asked for \{blobs.asked.length()} of \{blobs.put.length()}, named \{named.length()}; notes \{rows("Note")}; ran \{ran.join(" ")}"
}

///|
async test "after the commit: a text the store does not delete is named, and the rest of it runs" {
  let actual : Array[String] = []
  let wanted : Array[String] = []
  for
    way in [
      Dispatched,
      InBusinessTransaction,
      Erased,
      ByTimer(patched=false),
      ByTimer(patched=true),
    ] {
    for busy in [false, true] {
      let name = "\{@debug.to_string(way)}, busy \{busy}: "
      actual.push(
        name + rcl_on_both("atc_store", db => atc_store_away(db, way, busy)),
      )
      let (said, notes, ran) = match way {
        Dispatched | InBusinessTransaction => ("done", 1, "handler hook")
        Erased => ("done", 0, "hook")
        ByTimer(..) => ("fired 1", 1, "handler hook")
      }
      wanted.push(
        name + "\{said}; asked for 2 of 2, named 2; notes \{notes}; ran \{ran}",
      )
    }
  }
  assert_eq(actual, wanted)
}

///|
/// Rows of `Early` and of `Late` that are to be removed after any dispatch, and a `Job` whose
/// trigger dispatches an interaction, or an event source.
async fn atc_retention_app(
  db : &@driver.DatabaseDriver,
  by_event_source : Bool,
  after_dispatch : Bool,
) -> (@runtime.Controller, @axiom.ScheduledTriggerEngine) raise Error {
  let short = fn(name : String) {
    @core.Entity::new(
      name,
      properties=[@core.Property::int("at")],
      retention=Some(
        Ttl(
          partition_by=[],
          ttl=@core.RetentionTtl::new(timestamp_property="at", max_age_ms=10L),
        ),
      ),
    )
  }
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "atc_retention",
      entities=[
        short("Early"),
        short("Late"),
        @core.Entity::new("Job", properties=[
          @core.Property::int("due_at", nullable=true),
          @core.Property::int("fence"),
        ]),
        @core.Entity::new("Ring", properties=[
          @core.Property::string("event_source_name", nullable=true),
        ]),
      ],
      interactions=[
        @core.Interaction::internal(
          name="expire",
          action=@core.Action::new("expire"),
        ),
      ],
      event_sources=[@core.EventSource::new("rang", "Ring")],
      scheduled_triggers=[
        @core.ScheduledTriggerSpec::new(
          name="due",
          host_entity="Job",
          due_at_property="due_at",
          fence_property=Some("fence"),
          target_interaction=if by_event_source { None } else { Some("expire") },
          target_event_source=if by_event_source { Some("rang") } else { None },
        ),
      ],
    ),
  ])
  let clock = @runtime.ManualClock::new(initial_ms=1000L)
  let ctrl = @runtime.Controller::new(
    schema,
    db,
    clock~,
    config=@runtime.ControllerConfig::new(
      run_retention_after_dispatch=after_dispatch,
    ),
  )
  let engine = @axiom.ScheduledTriggerEngine::new(schema, clock~)
  engine.attach(ctrl)
  ctrl.register_action("expire", (_w, _c) => ())
  ctrl.setup()
  let writer = ctrl.test_writer(@test_support.TestCap::mint())
  for name in ["Early", "Late"] {
    let _ = writer.create_fact(name, Map([("at", Int(1L))]))
  }
  let _ = writer.create_fact(
    "Job",
    Map([("id", rcl_text("j")), ("due_at", Int(500L)), ("fence", Int(1L))]),
  )
  (ctrl, engine)
}

///|
fn atc_removes_late(events : Array[@storage.RecordMutationEvent]) -> Bool {
  events.iter().any(event => event.record_name == "Late")
}

///|
/// Only what the removal commits is refused, so nothing else is in the failures.
async test "after the commit: a timer tells what fails in the removal that follows its dispatch" {
  let actual : Array[String] = []
  let wanted : Array[String] = []
  for by_event_source in [false, true] {
    for removal_fails in [false, true] {
      let name = "event source \{by_event_source}, removal fails \{removal_fails}: "
      let said = rcl_on_both("atc_removal", async fn(db) {
        let (ctrl, engine) = atc_retention_app(db, by_event_source, true)
        ctrl.register_hook(AtcRefusing::{
          before: events => removal_fails && atc_removes_late(events),
          after: op => op.has_prefix("maintain_entity_retention:"),
        })
        let outcomes = engine.drain_due_triggers(ctrl)
        let failures = atc_told(outcomes[0])
        let refused = failures.filter(f => f.message == "no place for it")
        "\{gte_outcome(outcomes)}, \{refused.length()} of \{failures.length()} by the hook, left \{ctrl.count("Early")} and \{ctrl.count("Late")}"
      })
      actual.push(name + said)
      wanted.push(
        name +
        (if removal_fails {
          "Fired and an error, 1 of 2 by the hook, left 0 and 1"
        } else {
          "Fired and an error, 2 of 2 by the hook, left 0 and 0"
        }),
      )
    }
  }
  assert_eq(actual, wanted)
}

///|
/// The rows of `Early` are removed in a transaction of their own, before those of `Late`.
async test "after the commit: a removal that fails later says what it has removed" {
  let actual = rcl_on_both("atc_partly", async fn(db) {
    let (ctrl, _) = atc_retention_app(db, false, false)
    ctrl.register_hook(AtcRefusing::{
      before: atc_removes_late,
      after: _ => true,
    })
    let said = try ctrl.maintain_entity_retention() catch {
      err => @debug.to_string(err)
    } noraise {
      report => "NOT RAISED " + @debug.to_string(report)
    }
    let told = [
      "entity_name: \"Early\"", "no place for it", "not to be removed",
    ].map(text => said.contains(text).to_string())
    "\{told.join(" ")}, left \{ctrl.count("Early")} and \{ctrl.count("Late")}"
  })
  assert_eq(actual, "true true true, left 0 and 1")
}

///|
/// The handler of the second timer fails, and from then on no transaction begins: that it has
/// failed cannot be written down either.
async test "after the commit: a timer that has fired is told where the next cannot be written down" {
  let actual = rcl_on_both("atc_batch", async fn(db) {
    let app = tro_app(db, { interaction: true, event_source: false, })
    app.add_job("j2", 600L)
    app.expire.also = Some(_writer => {
      if app.expire.calls == 2 {
        app.meanwhile.at_begin = Some(() => fail("the database is away"))
        fail("no")
      }
    })
    let first = try app.engine.drain_due_triggers(app.ctrl) catch {
      err => "RAISED " + @debug.to_string(err)
    } noraise {
      outcomes => gte_outcome(outcomes)
    }
    app.meanwhile.at_begin = None
    app.expire.also = None
    let again = app.engine.drain_due_triggers(app.ctrl, now_ms=Some(864000000L))
    "\{first}, notes \{app.rows("Note")}, then \{again.length()}"
  })
  assert_eq(actual, "Fired,FailedRetry, notes 2, then 1")
}
