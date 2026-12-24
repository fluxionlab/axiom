// On SQLite a statement waits for a transaction it is not a part of, and is given up when that
// takes too long. For a worker this is nothing its entry did wrong: whichever statement of a round
// it happens to, the round comes to its end, no attempt is counted against the entry, and a later
// round finishes it.

///|
fn wlt_schema() -> @core.Schema raise {
  let set = fn(property : String, value : String) {
    @core.FieldPatchSpec::new(
      property~,
      expr=@core.FieldPatchExpr::literal(Json::string(value)),
    )
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "wlt",
      entities=[
        @core.Entity::new("Msg", properties=[@core.Property::string("body")]),
        @core.Entity::new("Job", properties=[
          @core.Property::string("state"),
          @core.Property::int(
            "fence",
            default_value=Some(
              @core.DefaultValueSpec::literal(Json::number(0.0)),
            ),
          ),
        ]),
        @core.Entity::new("Due", properties=[
          @core.Property::int("at"),
          @core.Property::string("state"),
        ]),
        @core.Entity::new("Call", properties=[
          @core.Property::int("at"),
          @core.Property::string("state"),
        ]),
        @core.Entity::new("Ran", properties=[@core.Property::string("of")]),
      ],
      interactions=[
        @core.Interaction::internal(
          name="Fire",
          action=@core.Action::new("Fire", kind=Custom("Fire")),
        ),
        @core.Interaction::internal(
          name="Add",
          action=@core.Action::new("Add", kind=Custom("Add")),
        ),
      ],
      outboxes=[
        @core.OutboxSpec::new(name="msgs", topic="msgs", source_record="Msg", mutation_types=[
          Create,
        ]),
      ],
      external_processes=[
        @core.ExternalProcessSpec::new(
          name="job",
          host_entity="Job",
          attempt_fence_property="fence",
          outbox_topic="jobs",
          state_property=Some("state"),
          trigger_state=Some("queued"),
          co_owned_properties=["state"],
          timeout_ms=Some(1_000L),
          on_completed=[set("state", "done")],
          on_expired=[set("state", "done")],
        ),
      ],
      scheduled_triggers=[
        @core.ScheduledTriggerSpec::new(
          name="due",
          host_entity="Due",
          due_at_property="at",
          on_due_patches=[set("state", "done")],
        ),
        @core.ScheduledTriggerSpec::new(
          name="call",
          host_entity="Call",
          due_at_property="at",
          target_interaction=Some("Fire"),
        ),
      ],
    ),
  ])
}

///|
/// Counts what is run on the driver itself, and lets another transaction have the connection for
/// the whole of the wait when it comes to the one of number `beside`.
priv struct WltDriver {
  inner : &@driver.DatabaseDriver
  mut counting : Bool
  mut count : Int32
  beside : Int32?
}

///|
async fn[T] WltDriver::run(
  self : WltDriver,
  f : async () -> T raise @driver.DriverError,
) -> T raise @driver.DriverError {
  if !self.counting {
    return f()
  }
  let number = self.count
  self.count += 1
  if self.beside != Some(number) {
    return f()
  }
  let other = self.inner.begin_transaction(ReadCommitted)
  let result : Result[T, @driver.DriverError] = Ok(f()) catch {
    err => Err(err)
  }
  self.inner.rollback(other)
  match result {
    Ok(value) => value
    Err(err) => raise err
  }
}

///|
impl @driver.DatabaseDriver for WltDriver with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.DatabaseDriver for WltDriver with fn capabilities(self) {
  self.inner.capabilities()
}

///|
impl @driver.DatabaseDriver for WltDriver with fn query(self, sql, params) {
  self.run(() => self.inner.query(sql, params))
}

///|
impl @driver.DatabaseDriver for WltDriver with fn execute(self, sql, params) {
  self.run(() => self.inner.execute(sql, params))
}

///|
impl @driver.DatabaseDriver for WltDriver with fn begin_transaction(
  self,
  isolation,
) {
  self.run(() => self.inner.begin_transaction(isolation))
}

///|
impl @driver.DatabaseDriver for WltDriver with fn commit(self, tx) {
  self.inner.commit(tx)
}

///|
impl @driver.DatabaseDriver for WltDriver with fn rollback(self, tx) {
  self.inner.rollback(tx)
}

///|
impl @driver.DatabaseDriver for WltDriver with fn close(self) {
  self.inner.close()
}

///|
impl @driver.DatabaseDriver for WltDriver with fn try_acquire_advisory_lock(
  self,
  key,
) {
  self.inner.try_acquire_advisory_lock(key)
}

///|
priv struct WltRun {
  /// How many statements the round ran on the driver.
  statements : Int32
  /// The attempts counted against the entry after the round, and at the end.
  attempts : Array[Int32]
  /// How often the callback of the application has run.
  called : Int32
  finished : Bool
  /// Whether the report of the first round tells of a statement that was not run.
  reported : Bool
}

///|
/// One row of `entity` with a round of the worker in which the statement `beside` waits in vain,
/// then two more, each once the lease of the one before is over. `failing`: the handler fails the first time.
async fn wlt_run(
  entity : String,
  fields : Map[String, @driver.SqlValue],
  triggers~ : Bool,
  failing~ : Bool = false,
  beside : Int32?,
) -> WltRun {
  let held = WltDriver::{
    inner: @driver.SqliteDriver::open_memory(),
    counting: false,
    count: 0,
    beside,
  }
  let db : &@driver.DatabaseDriver = held
  let schema = wlt_schema()
  let clock = @runtime.ManualClock::new(initial_ms=0L)
  let ctrl = @runtime.Controller::new(schema, db, @kernel.Cap::mint(), clock~)
  let outbox = @async_computations.OutboxEngine::new(schema, clock~)
  let timers = @async_computations.ScheduledTriggerEngine::new(schema, clock~)
  let processes = @async_computations.ExternalProcessEngine::new(schema, clock~)
  outbox.attach(ctrl)
  timers.attach(ctrl)
  processes.attach(ctrl)
  let called = Ref(0)
  let fail_once = () => {
    called.val += 1
    if failing && called.val == 1 {
      fail("the handler fails")
    }
  }
  ctrl.register_action("Fire", async fn(w, _ctx) {
    called.val += 1
    let _ = w.create_fact("Ran", Map([("of", Text("Call"))]))
  })
  ctrl.setup()
  let worker = @async_computations.ManagedWorker::new(
    ctrl,
    outbox=Some(outbox),
    triggers=Some(timers),
    external_processes=Some(processes),
  )
  worker.register_outbox_handler("msgs", _entry => fail_once())
  worker.register_external_process_handler("job", _cmd => {
    fail_once()
    Completed(Map([]))
  })
  // Only an interaction may write the state of an external process.
  ctrl.register_action("Add", async fn(w, _ctx) {
    let _ = w.create_fact(entity, fields)
  })
  let _ = ctrl.dispatch_internal("Add", @runtime.InteractionContext::new())
  clock.advance(2_000L)
  let round = async fn() {
    let report = if triggers {
      worker.poll_triggers_once()
    } else {
      worker.poll_outbox_once()
    }
    @debug.to_string(report).contains("was not run")
  }
  let entry : async () -> (Int32, Bool) = async fn() {
    if triggers {
      let entry = timers.list_triggers(db)[0]
      (entry.attempts, entry.status is Fired)
    } else {
      let entry = outbox.list_entries(db)[0]
      (entry.attempts, entry.status is Acked)
    }
  }
  held.counting = true
  let reported = round()
  held.counting = false
  let first = entry()
  for _ in 0..<2 {
    clock.advance(600_000L)
    let _ = round()
  }
  let second = entry()
  db.close()
  {
    statements: held.count,
    attempts: [first.0, second.0],
    called: called.val,
    finished: second.1,
    reported,
  }
}

///|
/// Every statement of a round, each in a database of its own and all at the same time.
async fn wlt_each_statement(
  entity : String,
  fields : Map[String, @driver.SqlValue],
  triggers~ : Bool,
  failing~ : Bool = false,
  check : (WltRun, String) -> Unit raise,
) -> Unit {
  let undisturbed = wlt_run(entity, fields, triggers~, failing~, None)
  assert_true(undisturbed.finished, msg=entity)
  // The claim, and at least one statement for the entry.
  assert_true(undisturbed.statements > 1, msg=entity)
  @async.with_task_group(group => {
    for number in 0..<undisturbed.statements {
      group.spawn_bg(() => {
        let on = "\{entity}, statement \{number} of \{undisturbed.statements}"
        let run = wlt_run(entity, fields, triggers~, failing~, Some(number)) catch {
          err => fail("\{on}: the round ended with \{@debug.to_string(err)}")
        }
        assert_true(run.finished, msg=on)
        assert_true(run.reported, msg=on)
        check(run, on)
      })
    }
  })
}

///|
async test "no statement of a round of the outbox given up for a long transaction counts against the entry" {
  @async.with_task_group(group => {
    for
      row in [
        ("Msg", Map([("body", @driver.SqlValue::Text("a"))])),
        ("Job", Map([("state", @driver.SqlValue::Text("queued"))])),
      ] {
      group.spawn_bg(() => {
        wlt_each_statement(row.0, row.1, triggers=false, (run, on) => {
          assert_eq(run.attempts, [0, 0], msg=on)
        })
      })
      // A failure of the handler still counts, unless that could not be written.
      group.spawn_bg(() => {
        wlt_each_statement(row.0, row.1, triggers=false, failing=true, (run, on) => {
          assert_true(run.attempts[1] <= 1, msg=on)
          assert_eq(run.called, 2, msg=on)
        })
      })
    }
  })
}

///|
async test "no statement of a round of the timers given up for a long transaction counts against the timer" {
  @async.with_task_group(group => {
    for
      row in [
        ("Due", Map([("at", @driver.SqlValue::Int(1L))])),
        ("Call", Map([("at", Int(1L))])),
        ("Job", Map([("state", Text("queued"))])),
      ] {
      group.spawn_bg(() => {
        wlt_each_statement(row.0, row.1, triggers=true, (run, on) => {
          assert_eq(run.attempts, [0, 0], msg=on)
          // What the timer calls has committed before the timer is put down as done. Where it is
          // the latter that is given up, it is called again.
          if row.0 == "Call" {
            assert_true(run.called is (1 | 2), msg=on)
          } else {
            assert_eq(run.called, 0, msg=on)
          }
        })
      })
    }
  })
}
