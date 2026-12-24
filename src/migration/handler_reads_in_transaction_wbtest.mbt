// A handler of a migration runs inside a transaction of the migration. The controller it is given
// reads what that transaction has written, on both databases, and does nothing else: before, it
// read on the driver, which on PostgreSQL is another connection.

///|
let hrt_numbers : @core.ScopedSequenceSpec = @core.ScopedSequenceSpec::new(
  name="numbers",
  scope=[ScalarScope(name="note", scalar_type=String, path="note")],
)

///|
fn hrt_schema(
  version : String,
  checked~ : Bool,
) -> @core.Schema raise @core.SchemaError {
  @core.Schema::compile([
    @core.SchemaModule::new(
      "hrt",
      entities=[
        @core.Entity::new(
          "Case",
          properties=[
            @core.Property::string("name"),
            @core.Property::int("n", nullable=true),
            @core.Property::string("stage", nullable=true),
          ],
          check_constraints=if checked {
            [
              @core.CheckConstraint::new(
                "n_small",
                Compare(
                  op=Lte,
                  lhs=@core.ScalarExpr::col("n"),
                  rhs=@core.ScalarExpr::int(100),
                ),
              ),
            ]
          } else {
            []
          },
        ),
        @core.Entity::new("Q", properties=[@core.Property::string("host")]),
        @core.Entity::new("Log", properties=[
          @core.Property::string("note"),
          @core.Property::int("no", nullable=true),
        ]),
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
      event_sources=[@core.EventSource::new("Came", "Log")],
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
      interactions=[
        @core.Interaction::public(
          name="Put",
          action=@core.Action::new("Put", kind=Create),
        ),
        @core.Interaction::internal(
          name="PutWithin",
          action=@core.Action::new("PutWithin", kind=Create),
        ),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("Log.no"),
          target=Property(record="Log", property="no"),
          spec=ScopedSequence(hrt_numbers),
        ),
        @core.ComputationBinding::new(
          id=Some("Case.stage"),
          target=Property(record="Case", property="stage"),
          version=Some(version),
          spec=StateMachine(
            @core.StateMachineSpec::new(
              states=[
                @core.StateNodeSpec::new("open"),
                @core.StateNodeSpec::new("over"),
              ],
              initial_state="open",
              transfers=[
                @core.StateTransferSpec::new(
                  current="open",
                  next="over",
                  trigger_record="Q",
                  trigger_mutation=Create,
                  target_id_path="record.host",
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  ])
}

///|
fn hrt_controller(
  db : &@driver.DatabaseDriver,
  schema : @core.Schema,
) -> @runtime.Controller raise {
  let ctrl = make_controller_with_builtins(db, schema)
  for name in ["Put", "PutWithin"] {
    ctrl.register_action(name, async fn(w, _ctx) {
      let _ = w.create_fact("Log", Map([("note", Text("put"))]))
    })
  }
  ctrl.register_post_commit("Put", _ctx => {
    abort("what follows a commit runs before it")
  })
  ctrl
}

///|
/// Whether `err` is the refusal of the driver, whichever layer it came through.
fn hrt_refused(err : Error) -> Bool {
  match err {
    @driver.DriverError::TransactionCapability(_) => true
    @storage.StorageError::Driver(err) => hrt_refused(err)
    @runtime.RuntimeError::Driver(err) => hrt_refused(err)
    @runtime.RuntimeError::Storage(err) => hrt_refused(err)
    @async_computations.AsyncError::Driver(err) => hrt_refused(err)
    @async_computations.AsyncError::Storage(err) => hrt_refused(err)
    @async_computations.AsyncError::Runtime(err) => hrt_refused(err)
    MigrationError::Driver(err) => hrt_refused(err)
    MigrationError::Storage(err) => hrt_refused(err)
    MigrationError::Runtime(err) => hrt_refused(err)
    _ => false
  }
}

///|
/// What `f` came to. No answer within two seconds is one too: nothing here takes long, and a
/// refusal does not wait.
async fn hrt_outcome(f : async () -> String) -> String {
  @async.with_timeout_opt(2_000, f).unwrap_or("no answer") catch {
    err if hrt_refused(err) => "refused"
    err => "other: \{@debug.to_string(err)}"
  }
}

///|
/// The stages of the rows, in the order of their names.
async fn hrt_stages(ctrl : @runtime.Controller) -> String {
  let rows = ctrl.find_records("Case")
  rows.sort_by_key(row => row.get("id").bind(@driver.SqlValue::as_text))
  rows
  .map(row => row.get("stage").bind(@driver.SqlValue::as_text).unwrap_or("-"))
  .join(" ")
}

///|
/// Migrates three rows by `handler`; gives back a controller of the later schema.
async fn hrt_migrate(
  db : &@driver.DatabaseDriver,
  batch_size : Int32?,
  handler : async (@runtime.Controller) -> Unit,
  check_goes~ : Bool,
) -> @runtime.Controller {
  let engine = MigrationEngine::new()
  let before = hrt_controller(db, hrt_schema("1", checked=check_goes))
  let _ = engine.setup(before, options=SetupMigrationOptions::install())
  for name in ["a", "b", "c"] {
    let _ = before
      .test_writer(@test_support.TestCap::mint())
      .create_fact("Case", Map([("name", Text(name)), ("n", Int(1L))]))
  }
  let after = hrt_controller(db, hrt_schema("2", checked=false))
  let handlers = MigrationHandlers::new(
    event_rebuild=Map([
      (
        "default_event_handler",
        async fn(
          ctx : MigrationHandlerContext,
        ) -> @driver.SqlValue? raise MigrationError {
          handler(ctx.controller) catch {
            err =>
              raise MigrationError::InvalidApprovedDiff(
                message=@debug.to_string(err),
              )
          }
          Some(Text("over"))
        },
      ),
    ]),
  )
  let diff = engine.generate_migration_diff(after, handlers~)
  let _ = engine.migrate(
    after,
    options=MigrationOptions::new(
      approved_diff=Some(
        approve_migration_diff(diff, exec_test_build_decisions(diff)),
      ),
      batch_size~,
      handlers~,
    ),
  )
  after
}

///|
/// On both databases, in one transaction and in one for each row.
async fn hrt_each(
  run : async (&@driver.DatabaseDriver, Int32?, String) -> Unit,
) -> Unit {
  for batch_size in [None, Some(1)] {
    let how = if batch_size is None { "one transaction" } else { "batches" }
    let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
    run(db, batch_size, "SQLite, \{how}")
    db.close()
    @driver.with_isolated_pg_db("handler_reads", async fn(pg) {
      run(pg, batch_size, "PostgreSQL, \{how}")
    })
  }
}

///|
async test "a handler reads what its migration has written, also in a table the migration has locked" {
  hrt_each(async fn(db, batch_size, on) {
    let seen : Array[String] = []
    let after = hrt_migrate(
      db,
      batch_size,
      // The transaction that takes the constraint away keeps the table to itself on PostgreSQL.
      check_goes=true,
      ctrl => seen.push(hrt_outcome(() => hrt_stages(ctrl))),
    )
    assert_eq(
      seen,
      ["open open open", "over open open", "over over open"],
      msg=on,
    )
    assert_eq(hrt_stages(after), "over over over", msg=on)
  })
}

///|
/// Whatever an application can call that writes or opens a transaction of its own: the methods of
/// a controller, and the functions of the other packages that are given one.
fn hrt_ways(ctrl : @runtime.Controller) -> Array[(String, async () -> Unit)] {
  let ctx = @runtime.InteractionContext::new()
  let writer = ctrl.test_writer(@test_support.TestCap::mint())
  let engine = MigrationEngine::new()
  [
    ("dispatch", () => ignore(ctrl.dispatch("Put", ctx))),
    (
      "dispatch_internal",
      () => ignore(ctrl.dispatch_internal("PutWithin", ctx)),
    ),
    (
      "dispatch_event_source",
      () => ignore(ctrl.dispatch_event_source("Came", ctx)),
    ),
    (
      "run_in_business_transaction",
      () => {
        let _ = ctrl.run_in_business_transaction(
          @runtime.BusinessTransactionOptions::new(),
          bt => ignore(bt.dispatch("Put", ctx)),
        )
      },
    ),
    ("erase_subject", () => ignore(ctrl.erase_subject("Log", "none", Erase))),
    (
      "maintain_entity_retention",
      () => ignore(ctrl.maintain_entity_retention()),
    ),
    ("recompute_time_dependent", () => ignore(ctrl.recompute_time_dependent())),
    ("setup", () => ctrl.setup()),
    ("setup_with_mode Install", () => ctrl.setup_with_mode(Install)),
    ("setup_with_mode Attach", () => ctrl.setup_with_mode(Attach)),
    ("rerun_post_commit", () => ignore(ctrl.rerun_post_commit("Put", ctx))),
    (
      "rerun_create_mutation_side_effects",
      () => ignore(ctrl.rerun_create_mutation_side_effects("Case", "none")),
    ),
    (
      "notify_after_commit",
      () => {
        ignore(
          ctrl.notify_after_commit("none", @kept_events.KeptEvents::new([])),
        )
      },
    ),
    (
      "write",
      () => {
        let _ = writer.create_fact("Log", Map([("note", Text("written"))]))
      },
    ),
    (
      "reserve_sequence_range",
      () => {
        let _ = @computations.reserve_sequence_range(
          ctrl, hrt_numbers, "put", 1,
        )
      },
    ),
    (
      "settle_external_process",
      () => {
        let _ = @async_computations.settle_external_process(
          ctrl,
          "job",
          "none",
          1L,
          Started,
        )
      },
    ),
    (
      "drain_due_triggers",
      () => ignore(@async_computations.drain_due_triggers(ctrl)),
    ),
    (
      "MigrationEngine::create_migration_baseline",
      () => ignore(engine.create_migration_baseline(ctrl)),
    ),
    ("MigrationEngine::migrate", () => ignore(engine.migrate(ctrl))),
  ]
}

///|
async test "what would write or open a transaction of its own in a handler is refused at once" {
  hrt_each(async fn(db, batch_size, on) {
    let said : Array[String] = []
    let after = hrt_migrate(db, batch_size, check_goes=false, ctrl => {
      if said.is_empty() {
        for way in hrt_ways(ctrl) {
          let outcome = hrt_outcome(() => {
            (way.1)()
            "ran"
          })
          said.push("\{way.0}: \{outcome}")
        }
      }
    })
    assert_eq(said, hrt_ways(after).map(way => "\{way.0}: refused"), msg=on)
    // The migration went on, and nothing was written beside it.
    assert_eq(hrt_stages(after), "over over over", msg=on)
    assert_eq(after.count("Log"), 0L, msg=on)
  })
}

///|
async test "the controller of a handler is of no use once the transaction has ended" {
  hrt_each(async fn(db, batch_size, on) {
    let kept : Array[@runtime.Controller] = []
    let _ = hrt_migrate(db, batch_size, check_goes=false, ctrl => {
      // In batches, the transaction the previous controller was of has ended; in one, it has not.
      if kept.last() is Some(earlier) {
        assert_eq(
          hrt_outcome(() => hrt_stages(earlier)) == "refused",
          batch_size is Some(_),
          msg=on,
        )
      }
      kept.push(ctrl)
    })
    assert_eq(kept.length(), 3, msg=on)
    // Neither on its own, nor while another transaction is open.
    assert_eq(hrt_outcome(() => hrt_stages(kept[2])), "refused", msg=on)
    @driver.with_transaction(@kernel.Cap::mint(), db, _tx => {
      for ctrl in kept {
        assert_eq(hrt_outcome(() => hrt_stages(ctrl)), "refused", msg=on)
      }
    })
  })
}
