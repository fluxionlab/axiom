// A row that was claimed by a program that cannot carry it out is given back as it was. The
// entries ask before they claim (`Controller::require_ready`), so what is tested here is what
// they do after it, called without having asked: `fire_due_triggers`, `deliver_outbox`.
//
// Every scenario runs on SQLite and on PostgreSQL.

///|
fn prw_schema() -> @core.Schema raise {
  @core.Schema::compile([
    @core.SchemaModule::new(
      "prw",
      entities=[
        @core.Entity::new("Order", properties=[
          @core.Property::timestamp("due", nullable=true),
        ]),
        @core.Entity::new("Job", properties=[
          @core.Property::int("fence", nullable=true),
          @core.Property::string("state", nullable=true),
          @core.Property::string("note", nullable=true),
        ]),
        @core.Entity::new("Ring", properties=[
          @core.Property::string("payload_json", nullable=true),
        ]),
      ],
      interactions=[
        @core.Interaction::new(
          name="Expire",
          action=@core.Action::new("Expire", kind=Update),
          visibility=Public,
        ),
      ],
      event_sources=[@core.EventSource::new("rang", "Ring")],
      side_effects=[
        @core.RecordMutationSideEffect::new(
          name="told",
          record_name="Ring",
          handler_name="tell",
          mutation_types=[Create],
        ),
      ],
      scheduled_triggers=[
        @core.ScheduledTriggerSpec::new(
          name="exp",
          host_entity="Order",
          due_at_property="due",
          target_interaction=Some("Expire"),
          target_event_source=Some("rang"),
        ),
      ],
      external_processes=[
        @core.ExternalProcessSpec::new(
          name="ship",
          host_entity="Job",
          attempt_fence_property="fence",
          outbox_topic="jobs",
          on_completed=[
            @core.FieldPatchSpec::new(
              property="state",
              expr=@core.FieldPatchExpr::literal(Json::string("done")),
            ),
          ],
        ),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("note"),
          target=Property(record="Job", property="note"),
          spec=Custom(
            @core.CustomComputationSpec::new(
              name="note",
              async_config=Some(@core.AsyncConfig::new()),
            ),
          ),
        ),
      ],
    ),
  ])
}

///|
/// A controller on `db` with the engines of the schema. It lacks the side effect `tell`, and the
/// definition of `note`.
fn prw_controller(
  db : &@driver.DatabaseDriver,
  schema : @core.Schema,
) -> @runtime.Controller {
  let ctrl = @runtime.Controller::new(
    schema,
    db,
    @kernel.Cap::mint(),
    clock=@runtime.ManualClock::new(initial_ms=5000L),
  )
  OutboxEngine::new(schema).attach(ctrl)
  ScheduledTriggerEngine::new(schema).attach(ctrl)
  ExternalProcessEngine::new(schema).attach(ctrl)
  ctrl
}

///|
fn prw_complete(ctrl : @runtime.Controller) -> Unit raise {
  ctrl.register_side_effect_handler("tell", (_c, _e) => None)
  let tasks = AsyncComputationEngine::new()
  tasks.register(
    AsyncComputationDef::new(
      "note",
      Property(entity="Job", property="note"),
      data_dep_sources=["Job"],
      watched_properties=Map([("Job", ["fence"])]),
      compute=(_ctx, _host) => Async(args=Json::null(), freshness_key=None),
      async_return=(_ctx, _result, _args) => Value(Text("x")),
    ),
  )
  tasks.attach(ctrl)
}

///|
/// The rows of `table` without the time they were last written.
async fn prw_rows(
  db : &@driver.DatabaseDriver,
  table : String,
) -> Array[String] {
  let columns = if table == outbox_table_name {
    "id, status, attempts, lease_owner, lease_expires_at_ms, last_error, available_at_ms"
  } else {
    "id, status, attempts, lease_owner, lease_expires_at_ms, last_error, due_at_ms, dispatch_progress_json"
  }
  db
  .query("SELECT \{columns} FROM \"\{table}\" ORDER BY id", [])
  .map(row => @debug.to_string(row.values))
}

///|
async fn prw_said(act : async () -> Unit) -> String {
  try {
    act()
    "accepted"
  } catch {
    err => @debug.to_string(err)
  }
}

///|
/// Runs `body` on both databases with two rows in each table and a controller that lacks things.
async fn prw_on_both(
  label : String,
  body : async (&@driver.DatabaseDriver, @runtime.Controller) -> Unit,
) -> Unit raise Error {
  let run = async fn(db : &@driver.DatabaseDriver) {
    let schema = prw_schema()
    let app = prw_controller(db, schema)
    prw_complete(app)
    app.setup()
    let writer = app.test_writer(@test_support.TestCap::mint())
    for id in ["1", "2"] {
      let _ = writer.create_fact(
        "Order",
        Map([("id", Text(id)), ("due", Int(2000L))]),
      )
      let _ = writer.create_fact("Job", Map([("id", Text(id))]))
    }
    body(db, prw_controller(db, schema))
  }
  let sqlite : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  run(sqlite)
  sqlite.close()
  @driver.with_isolated_pg_db("prw_" + label, async fn(pg) { run(pg) })
}

///|
async test "timers claimed by a program that cannot fire them are given back, with their progress" {
  prw_on_both("timers", async fn(db, ctrl) {
    // The first target of the first one is done.
    let _ = db.execute(
      "UPDATE \"\{scheduled_trigger_table_name}\" SET dispatch_progress_json = '{\"inter_done\":true,\"es_done\":false,\"host_fence\":null}' WHERE record_id = '1'",
      [],
    )
    let mut calls = 0
    ctrl.register_action("Expire", (_w, _c) => calls += 1)
    let engine = ScheduledTriggerEngine::new(ctrl.schema)
    let fire = () => {
      engine.fire_due_triggers(
        ctrl,
        None,
        50,
        "me",
        None,
        @runtime.DispatchOptions::default(),
        8,
      )
    }
    let before = prw_rows(db, scheduled_trigger_table_name)
    assert_eq(before.length(), 2)
    for _ in 0..<8 {
      let said = prw_said(async fn() { let _ = fire() })
      assert_true(
        said.contains("HandlersMissing") && said.contains("\"tell\""),
        msg=said,
      )
      assert_eq(prw_rows(db, scheduled_trigger_table_name), before)
    }
    assert_eq(calls, 0)
    prw_complete(ctrl)
    let outcomes = fire()
    assert_true(outcomes.iter().all(it => it is Fired(..)))
    // What was done before is not done again.
    assert_eq((outcomes.length(), calls, ctrl.count("Ring")), (2, 1, 2L))
  })
}

///|
async test "entries claimed by a program that cannot settle them are given back" {
  prw_on_both("entries", async fn(db, ctrl) {
    let worker = ManagedWorker::new(ctrl)
    let mut calls = 0
    worker.register_external_process_handler("ship", _c => {
      calls += 1
      Completed(Map([]))
    })
    let deliver = () => {
      worker.deliver_outbox(None, @runtime.DispatchOptions::default())
    }
    let before = prw_rows(db, outbox_table_name)
    assert_eq(before.length(), 2)
    for i in 1..<=8 {
      let said = prw_said(async fn() { let _ = deliver() })
      assert_true(
        said.contains("HandlersMissing") && said.contains("\"note\""),
        msg=said,
      )
      assert_eq(prw_rows(db, outbox_table_name), before)
      // The poll ends at the first: nothing is called for the second.
      assert_eq(calls, i)
    }
    prw_complete(ctrl)
    let report = deliver()
    assert_eq((report.outbox_acked, report.outbox_failed), (2, 0))
  })
}

///|
async test "a lease that is another's by now is not given back" {
  prw_on_both("others", async fn(db, _ctrl) {
    let engine = OutboxEngine::new(prw_schema())
    let mine = engine.claim_outbox_batch(db, "me", now_ms=Some(6000L))
    let _ = db.execute(
      "UPDATE \"\{outbox_table_name}\" SET lease_expires_at_ms = lease_expires_at_ms + 1 WHERE id = \{mine[0].id}",
      [],
    )
    let _ = db.execute(
      "UPDATE \"\{outbox_table_name}\" SET lease_owner = 'you' WHERE id = \{mine[1].id}",
      [],
    )
    let before = prw_rows(db, outbox_table_name)
    release_leases(
      db,
      outbox_table_name,
      mine.map(it => (it.id, it.lease_expires_at_ms)),
      "me",
      6000L,
    )
    assert_eq(prw_rows(db, outbox_table_name), before)
  })
}
