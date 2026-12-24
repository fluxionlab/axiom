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

///|
/// What fails of the database of a worker.
priv struct AtcAway {
  mut acks : Bool
  mut next_transaction : Bool
  mut lock : Bool
  mut unlock : Bool
}

///|
priv struct AtcDriver {
  inner : &@driver.DatabaseDriver
  away : AtcAway
}

///|
fn atc_check(away : Bool) -> Unit raise @driver.DriverError {
  if away {
    raise ConnectionFailed("the database is away")
  }
}

///|
impl @driver.DatabaseDriver for AtcDriver with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.DatabaseDriver for AtcDriver with fn capabilities(self) {
  self.inner.capabilities()
}

///|
impl @driver.DatabaseDriver for AtcDriver with fn query(self, sql, params) {
  self.inner.query(sql, params)
}

///|
impl @driver.DatabaseDriver for AtcDriver with fn execute(self, sql, params) {
  atc_check(self.away.acks && sql.contains("\"acked_at_ms\" ="))
  self.inner.execute(sql, params)
}

///|
impl @driver.DatabaseDriver for AtcDriver with fn begin_transaction(
  self,
  isolation,
) {
  let away = self.away.next_transaction
  self.away.next_transaction = false
  atc_check(away)
  self.inner.begin_transaction(isolation)
}

///|
impl @driver.DatabaseDriver for AtcDriver with fn commit(self, tx) {
  self.inner.commit(tx)
}

///|
impl @driver.DatabaseDriver for AtcDriver with fn rollback(self, tx) {
  self.inner.rollback(tx)
}

///|
impl @driver.DatabaseDriver for AtcDriver with fn close(self) {
  self.inner.close()
}

///|
impl @driver.DatabaseDriver for AtcDriver with fn try_acquire_advisory_lock(
  self,
  key,
) {
  atc_check(self.away.lock)
  match self.inner.try_acquire_advisory_lock(key) {
    Some(held) => Some(AtcLock::{ held, away: self.away, })
    None => None
  }
}

///|
priv struct AtcLock {
  held : &@driver.AdvisoryLockHandle
  away : AtcAway
}

///|
impl @driver.AdvisoryLockHandle for AtcLock with fn lock_key(self) {
  self.held.lock_key()
}

///|
impl @driver.AdvisoryLockHandle for AtcLock with fn is_held(self) {
  self.held.is_held()
}

///|
impl @driver.AdvisoryLockHandle for AtcLock with fn release(self) {
  self.held.release()
  atc_check(self.away.unlock)
}

///|
priv struct AtcWorker {
  ctrl : @runtime.Controller
  worker : @axiom.ManagedWorker
  away : AtcAway
  mut note_fails : Bool
}

///|
/// A worker with something of each kind to do: a `Job` whose external process is to be run, a
/// `Note` in the outbox after it, and a due trigger on the `Job` that writes its `mark`.
async fn atc_worker(db : &@driver.DatabaseDriver) -> AtcWorker raise Error {
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "atc_worker",
      entities=[
        @core.Entity::new("Job", properties=[
          @core.Property::string("status", nullable=true),
          @core.Property::int(
            "fence",
            default_value=Some(@core.DefaultValueSpec::literal(Json::number(0))),
          ),
          @core.Property::int("due_at", nullable=true),
          @core.Property::string("mark", nullable=true),
        ]),
        @core.Entity::new("Note", properties=[@core.Property::string("text")]),
      ],
      interactions=[
        @core.Interaction::internal(
          name="Queue",
          action=@core.Action::new("Queue", kind=Custom("Queue")),
        ),
      ],
      external_processes=[
        @core.ExternalProcessSpec::new(
          name="render",
          host_entity="Job",
          attempt_fence_property="fence",
          outbox_topic="render",
          state_property=Some("status"),
          trigger_state=Some("queued"),
          co_owned_properties=["status"],
          on_completed=[
            @core.FieldPatchSpec::new(
              property="status",
              expr=OutcomePath("status"),
            ),
          ],
        ),
      ],
      outboxes=[
        @core.OutboxSpec::new(
          name="notes",
          topic="notes",
          source_record="Note",
          mutation_types=[Create],
        ),
      ],
      scheduled_triggers=[
        @core.ScheduledTriggerSpec::new(
          name="due",
          host_entity="Job",
          due_at_property="due_at",
          fence_property=None,
          on_due_patches=[
            @core.FieldPatchSpec::new(
              property="mark",
              expr=Literal(@core.JsonLiteral::new(Json::string("patched"))),
            ),
          ],
        ),
      ],
    ),
  ])
  let away : AtcAway = {
    acks: false,
    next_transaction: false,
    lock: false,
    unlock: false,
  }
  let managed = @axiom.new_managed_controller(
    schema,
    AtcDriver::{ inner: db, away, },
    clock=@runtime.ManualClock::new(initial_ms=1000L),
  )
  managed.setup()
  managed.controller.register_action("Queue", async fn(writer, _ctx) {
    let _ = writer.create_fact(
      "Job",
      Map([("id", rcl_text("j")), ("due_at", Int(500L))]),
    )
    let _ = writer.update_fact(
      "Job",
      And(Eq("id", rcl_text("j")), Eq("fence", Int(0L))),
      Map([("status", rcl_text("queued"))]),
    )
    let _ = writer.create_fact("Note", Map([("text", rcl_text("n"))]))
  })
  let _ = managed.dispatch_internal("Queue", @runtime.InteractionContext::new())
  let app : AtcWorker = {
    ctrl: managed.controller,
    worker: managed.new_worker(
      config=@async_computations.ManagedWorkerConfig::new(worker_id="w"),
    ),
    away,
    note_fails: false,
  }
  app.worker.register_external_process_handler("render", _command => {
    Completed(Map([("status", Json::string("done"))]))
  })
  app.worker.register_outbox_handler("notes", _entry => {
    if app.note_fails {
      away.next_transaction = true
      fail("no")
    }
  })
  app
}

///|
/// What one round of the worker reports, and the `Job` after it.
async fn AtcWorker::round(
  self : AtcWorker,
  run : async () -> @axiom.ManagedWorkerTickReport raise Error,
) -> String raise Error {
  let said = try run() catch {
    err => "RAISED " + @debug.to_string(err)
  } noraise {
    report =>
      "settled \{report.external_process_outcomes.length()}, acked \{report.outbox_acked}, failed \{report.outbox_failed}, fired \{report.trigger_outcomes.length()}, errors \{report.outbox_errors.length()} \{report.trigger_errors.length()}"
  }
  self.away.acks = false
  self.away.next_transaction = false
  self.away.lock = false
  self.away.unlock = false
  let job = self.ctrl.find_records("Job")[0]
  let shown = name => {
    job.get(name).bind(@driver.SqlValue::as_text).unwrap_or("-")
  }
  "\{said}; job \{shown("status")} \{shown("mark")}"
}

///|
/// Before, each was counted as a failed attempt of the entry.
async test "after the commit: an entry that is done and cannot be acknowledged has not failed" {
  let actual = rcl_on_both("atc_acks", async fn(db) {
    let app = atc_worker(db)
    app.away.acks = true
    let first = app.round(() => app.worker.poll_outbox_once())
    let entries = db
      .query("SELECT \"attempts\" FROM \"_Outbox_\" WHERE \"attempts\" > 0", [])
      .length()
    // Long after the lease has expired
    let again = app.round(() => {
      app.worker.poll_outbox_once(now_ms=Some(864000000L))
    })
    "\{first}, \{entries} with a failed attempt\n\{again}"
  })
  assert_eq(
    actual,
    (
      #|settled 1, acked 0, failed 0, fired 0, errors 2 0; job done -, 0 with a failed attempt
      #|settled 1, acked 2, failed 0, fired 0, errors 0 0; job done -
    ),
  )
}

///|
/// Before, the whole report was lost.
async test "after the commit: a worker reports what it has done, whatever fails after it" {
  let actual = rcl_on_both("atc_report", async fn(db) {
    let app = atc_worker(db)
    // The handler of `Note` fails, and that cannot be written down.
    app.note_fails = true
    let unwritten = app.round(() => app.worker.poll_outbox_once())
    app.away.unlock = true
    let kept_lock = app.round(() => app.worker.poll_triggers_once())
    app.note_fails = false
    app.away.lock = true
    let no_lock = app.round(() => app.worker.tick_once(now_ms=Some(864000000L)))
    "\{unwritten}\n\{kept_lock}\n\{no_lock}"
  })
  assert_eq(
    actual,
    (
      #|settled 1, acked 1, failed 0, fired 0, errors 2 0; job done -
      #|settled 0, acked 0, failed 0, fired 1, errors 0 1; job done patched
      #|settled 0, acked 1, failed 0, fired 0, errors 0 1; job done patched
    ),
  )
}
