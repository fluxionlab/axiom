// On SQLite a statement that waits too long for another transaction is given up with
// `ConnectionBusy`: it was not run, and can be run again. Whatever the statement was a part of, the
// caller is told so by the kind of the error, at once after the one wait, and can do the whole
// again.

///|
fn cbk_schema() -> @core.Schema raise {
  @core.Schema::compile([
    @core.SchemaModule::new(
      "cbk",
      entities=[
        @core.Entity::new("Note", properties=[@core.Property::string("text")]),
        @core.Entity::new("Job", properties=[
          @core.Property::string("state", nullable=true),
          @core.Property::int(
            "fence",
            default_value=Some(
              @core.DefaultValueSpec::literal(Json::number(0.0)),
            ),
          ),
        ]),
      ],
      interactions=[
        @core.Interaction::public(
          name="Put",
          action=@core.Action::new("Put", kind=Create),
        ),
        @core.Interaction::public(
          name="Outside",
          action=@core.Action::new("Outside", kind=Create),
        ),
      ],
      outboxes=[
        @core.OutboxSpec::new(name="notes", topic="notes", source_record="Note"),
      ],
      external_processes=[
        @core.ExternalProcessSpec::new(
          name="job",
          host_entity="Job",
          attempt_fence_property="fence",
          outbox_topic="jobs",
          state_property=Some("state"),
          trigger_state=Some("queued"),
        ),
      ],
    ),
  ])
}

///|
/// The kind of `err`, through whatever it is wrapped in.
fn cbk_kind(err : Error) -> String {
  match err {
    @driver.DriverError::ConnectionBusy(_) => "busy"
    @storage.StorageError::Driver(err) => cbk_kind(err)
    @runtime.RuntimeError::Driver(err) => cbk_kind(err)
    @runtime.RuntimeError::Storage(err) => cbk_kind(err)
    @axiom.AsyncError::Driver(err) => cbk_kind(err)
    @axiom.AsyncError::Storage(err) => cbk_kind(err)
    @axiom.AsyncError::Runtime(err) => cbk_kind(err)
    err => @debug.to_string(err)
  }
}

///|
/// Does `run` while another transaction has the connection, or, with `beside=false`, on its own:
/// for what waits for its own transaction. Then `again`, with nothing in the way.
async fn cbk_given_up(
  on : String,
  beside~ : Bool = true,
  run : async (@runtime.Controller, &@driver.DatabaseDriver) -> Unit,
  again : async (@runtime.Controller, &@driver.DatabaseDriver) -> Unit,
) -> Unit {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let ctrl = @computations.new_controller(cbk_schema(), db)
  @axiom.OutboxEngine::new(ctrl.schema).attach(ctrl)
  @axiom.ExternalProcessEngine::new(ctrl.schema).attach(ctrl)
  @axiom.ScheduledTriggerEngine::new(ctrl.schema).attach(ctrl)
  ctrl.register_action("Put", async fn(w, _ctx) {
    let _ = w.create_fact("Note", Map([("text", Text("put"))]))
  })
  ctrl.register_action("Outside", async fn(w, _ctx) {
    let _ = w.create_fact("Note", Map([("text", Text("outside"))]))
    let _ = ctrl.count("Note")
  })
  ctrl.setup()
  let other = if beside {
    Some(db.begin_transaction(ReadCommitted))
  } else {
    None
  }
  let start = @driver.current_time_ms()
  let kind = try {
    run(ctrl, db)
    "ran"
  } catch {
    err => cbk_kind(err)
  }
  let took = @driver.current_time_ms() - start
  if other is Some(other) {
    db.rollback(other)
  }
  assert_eq(kind, "busy", msg=on)
  // One wait of five seconds: the framework does not begin anew.
  assert_true(took < 9_000L, msg="\{on}: \{took} ms")
  assert_eq(ctrl.count("Note"), 0L, msg=on)
  again(ctrl, db)
  db.close()
}

///|
async test "a statement given up for another transaction is told by its kind at every level" {
  let ctx = @runtime.InteractionContext::new()
  let put = async fn(
    ctrl : @runtime.Controller,
    _db : &@driver.DatabaseDriver,
  ) {
    ignore(ctrl.dispatch("Put", ctx))
  }
  let business = async fn(ctrl : @runtime.Controller, name : String) {
    let _ = ctrl.run_in_business_transaction(
      @runtime.BusinessTransactionOptions::new(),
      bt => ignore(bt.dispatch(name, ctx)),
    )
  }
  let worker = @axiom.OutboxEngine::new(cbk_schema())
  @async.with_task_group(group => {
    group.spawn_bg(() => cbk_given_up("a dispatch", put, put))
    group.spawn_bg(() => {
      cbk_given_up(
        "a read",
        (ctrl, _db) => ignore(ctrl.find_records("Note")),
        put,
      )
    })
    group.spawn_bg(() => {
      cbk_given_up(
        "in an action",
        beside=false,
        (ctrl, _db) => ignore(ctrl.dispatch("Outside", ctx)),
        put,
      )
    })
    group.spawn_bg(() => {
      cbk_given_up(
        "a business transaction",
        (ctrl, _db) => business(ctrl, "Put"),
        (ctrl, _db) => business(ctrl, "Put"),
      )
    })
    group.spawn_bg(() => {
      cbk_given_up(
        "in an action of a business transaction",
        beside=false,
        (ctrl, _db) => business(ctrl, "Outside"),
        (ctrl, _db) => business(ctrl, "Put"),
      )
    })
    group.spawn_bg(() => {
      cbk_given_up(
        "the claim of an outbox",
        (_ctrl, db) => ignore(worker.claim_outbox_batch(db, "w")),
        (_ctrl, db) => ignore(worker.claim_outbox_batch(db, "w")),
      )
    })
    group.spawn_bg(() => {
      cbk_given_up(
        "the claim of timers",
        (ctrl, _db) => ignore(@axiom.drain_due_triggers(ctrl)),
        (ctrl, _db) => ignore(@axiom.drain_due_triggers(ctrl)),
      )
    })
    group.spawn_bg(() => {
      let settle = async fn(
        ctrl : @runtime.Controller,
        _db : &@driver.DatabaseDriver,
      ) {
        let _ = @axiom.settle_external_process(ctrl, "job", "none", 1L, Started)
      }
      cbk_given_up("a settlement", settle, settle)
    })
  })
}
