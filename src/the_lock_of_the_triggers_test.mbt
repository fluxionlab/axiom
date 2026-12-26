// A round of the worker that cannot release the lock of the triggers keeps no later round from
// firing them. The lock is one of a session of PostgreSQL, so whatever keeps the session keeps it.

///|
/// From here on, in every new session of the database, the statement that gives a lock back fails.
/// The session goes on, and still has the lock.
async fn lot_unlock_fails(db : &@driver.DatabaseDriver) -> Unit raise Error {
  guard db.query("SELECT current_database() AS n", [])[0].get("n")
    is Some(Text(name)) else {
    fail("no name")
  }
  for
    sql in [
      "CREATE FUNCTION public.pg_advisory_unlock(bigint) RETURNS boolean LANGUAGE plpgsql AS 'BEGIN RAISE EXCEPTION ''unlock refused''; END'",
      "ALTER DATABASE \"\{name}\" SET search_path = public, pg_catalog",
    ] {
    let _ = db.execute(sql, [])
  }
}

///|
/// Ends the session that has the lock.
async fn lot_end_session(db : &@driver.DatabaseDriver) -> Unit raise Error {
  let _ = db.query(
    "SELECT pg_terminate_backend(l.pid) AS done FROM pg_locks l JOIN pg_database d ON d.oid = l.database WHERE l.locktype = 'advisory' AND d.datname = current_database()",
    [],
  )
}

///|
/// Three rounds, with one more trigger due in each. `during` is run while the first has the lock.
async fn lot_rounds(
  db : &@driver.DatabaseDriver,
  during : async () -> Unit raise Error,
) -> String raise Error {
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "lot",
      entities=[
        @core.Entity::new("Job", properties=[
          @core.Property::int("due_at", nullable=true),
        ]),
      ],
      interactions=[
        @core.Interaction::internal(
          name="Plan",
          action=@core.Action::new("Plan", kind=Custom("Plan")),
        ),
        @core.Interaction::internal(
          name="Ring",
          action=@core.Action::new("Ring", kind=Custom("Ring")),
        ),
      ],
      scheduled_triggers=[
        @core.ScheduledTriggerSpec::new(
          name="due",
          host_entity="Job",
          due_at_property="due_at",
          fence_property=None,
          target_interaction=Some("Ring"),
        ),
      ],
    ),
  ])
  let clock = @runtime.ManualClock::new(initial_ms=1000L)
  let managed = @axiom.new_managed_controller(schema, db, clock~)
  managed.setup()
  managed.controller.register_action("Plan", async fn(writer, _ctx) {
    for due in [500L, 1500L, 2500L] {
      let _ = writer.create_fact("Job", Map([("due_at", Int(due))]))
    }
  })
  let mut rung = 0
  managed.controller.register_action("Ring", async fn(_writer, _ctx) {
    rung += 1
    if rung == 1 {
      during()
    }
  })
  let _ = managed.dispatch_internal("Plan", @runtime.InteractionContext::new())
  let worker = managed.new_worker(
    config=@async_computations.ManagedWorkerConfig::new(worker_id="w"),
  )
  let said : Array[String] = []
  for now in [1000L, 2000L, 3000L] {
    clock.set(now)
    let report = worker.poll_triggers_once()
    said.push(
      if report.triggers_skipped_due_to_lock {
        "skipped"
      } else {
        "\{report.trigger_outcomes.length()} fired, \{report.trigger_errors.length()} errors"
      },
    )
  }
  "\{said.join("; ")}; \{rung} rung"
}

///|
async test "the lock of the triggers: a round that cannot give it back leaves it to the next" {
  @driver.with_isolated_pg_db("lot_refused", async fn(db) {
    lot_unlock_fails(db)
    assert_eq(
      lot_rounds(db, () => ()),
      "1 fired, 0 errors; 1 fired, 0 errors; 1 fired, 0 errors; 3 rung",
    )
  })
}

///|
/// It cannot be told then whether the database has let go of the lock: that is in the report.
async test "the lock of the triggers: a round whose session is gone says so, and the next fires" {
  @driver.with_isolated_pg_db("lot_gone", async fn(db) {
    assert_eq(
      lot_rounds(db, async fn() { lot_end_session(db) }),
      "1 fired, 1 errors; 1 fired, 0 errors; 1 fired, 0 errors; 3 rung",
    )
  })
}

///|
/// While a round of an application has the lock, one of another application, which is in another
/// schema of the same database, fires its own.
async test "the lock of the triggers: another application in the database has its own" {
  @driver.with_isolated_pg_db("lot_other", async fn(db) {
    let _ = @driver.DatabaseDriver::execute(db, "CREATE SCHEMA app", [])
    let other = @driver.PostgresDriver::open(
      "\{db.url()}?options=-c%20search_path%3Dapp",
      max_connections=3,
    )
    let mut beside = ""
    let own = lot_rounds(db, async fn() { beside = lot_rounds(other, () => ()) })
    @driver.DatabaseDriver::close(other)
    let fired = "1 fired, 0 errors; 1 fired, 0 errors; 1 fired, 0 errors; 3 rung"
    assert_eq("own: \{own}; other: \{beside}", "own: \{fired}; other: \{fired}")
  })
}
