// The asynchronous engine creates, deletes from and updates its task table by
// name. A task table name that is also the physical table of an entity or a
// relation, or of a framework table, would point those statements at the other
// table: its rows would be deleted as if they were unapplied tasks. The engine
// must refuse such a name when it is attached to a controller (before any DDL)
// and whenever it is asked to touch its task tables for a controller, with the
// same outcome on SQLite and PostgreSQL.

///|
/// Fact entity `Tk` has a `status` column like a task table; `Shadow` carries
/// the declared asynchronous computation `shadow_async` (whose declared task
/// table name is `declared_task_table`), or none when that is `None`; `Owner`,
/// `Item` and the many-to-many relation `OwnerItem` provide a join table.
fn collision_schema(
  declared_task_table : String?,
) -> @core.Schema raise @core.SchemaError {
  let computation_bindings = declared_task_table
    .iter()
    .map(task_record_name => {
      @core.ComputationBinding::new(
        id=Some("shadow_async"),
        target=@core.BindingTarget::Entity("Shadow"),
        spec=@core.ComputationSpec::Custom(
          @core.CustomComputationSpec::new(
            name="shadow_async",
            async_config=Some(@core.AsyncConfig::new(task_record_name~)),
          ),
        ),
      )
    })
    .collect()
  @core.Schema::compile([
    @core.SchemaModule::new(
      "async_task_table_collision",
      entities=[
        @core.Entity::new("Tk", properties=[
          @core.Property::string("status"),
          @core.Property::string("label"),
        ]),
        @core.Entity::new("Shadow", properties=[@core.Property::string("name")]),
        @core.Entity::new("Owner", properties=[@core.Property::string("name")]),
        @core.Entity::new("Item", properties=[@core.Property::string("name")]),
      ],
      relations=[
        @core.Relation::new(
          name=Some("OwnerItem"),
          source="Owner",
          source_property="items",
          target="Item",
          target_property="owners",
          cardinality=@core.Cardinality::ManyToMany,
        ),
      ],
      computation_bindings~,
    ),
  ])
}

///|
/// The asynchronous definition for the declared computation, with the task
/// table name `task_table` ("" selects the engine's default name).
fn collision_def(
  task_table : String,
) -> @async_computations.AsyncComputationDef {
  @async_computations.AsyncComputationDef::new(
    "shadow_async",
    @runtime.ComputationTarget::Entity("Shadow"),
    config=@core.AsyncConfig::new(task_record_name=task_table),
    skip_setup_init=Some(true),
    compute=fn(_ctx, _id) {
      @async_computations.AsyncComputeOutcome::Async(
        args=Json::object(Map([])),
        freshness_key=None,
      )
    },
    async_return=fn(_rc, _args, _result) {
      @async_computations.AsyncReturnApplyResult::NoOp
    },
  )
}

///|
fn classify_collision_outcome(err : Error) -> String {
  match err {
    @async_computations.AsyncError::InvalidConfiguration(_) => "rejected"
    _ => "other error"
  }
}

///|
async fn collision_step(f : async () -> Unit raise Error) -> String {
  try {
    f()
    "accepted"
  } catch {
    err => classify_collision_outcome(err)
  }
}

///|
/// On `driver`: a controller of the schema without the computation sets up and seeds
/// three `Tk` rows (`pending`, `done`, `success`). A second controller over the
/// same database declares the computation and gets an engine whose definition
/// names `task_table` as its task table; the engine is attached and the controller set up, then the
/// engine is asked to invalidate unapplied tasks, to clean up terminal tasks and
/// to apply task 1's result for that controller. Returns the outcome of each of
/// the four steps and the `Tk` rows (label, status) afterwards.
async fn run_task_table_collision(
  driver : &@driver.DatabaseDriver,
  task_table : String,
) -> (String, String, String, String, Array[(String, String)]) raise Error {
  let seeding = @runtime.Controller::new(
    collision_schema(None),
    driver,
    @kernel.Cap::mint(),
  )
  seeding.setup()
  let writer = seeding.test_writer(@test_support.TestCap::mint())
  for p in [("t1", "pending"), ("t2", "done"), ("t3", "success")] {
    let _ = writer.create_fact(
      "Tk",
      Map([
        ("label", @driver.SqlValue::Text(p.0)),
        ("status", @driver.SqlValue::Text(p.1)),
      ]),
    )
  }
  let ctrl = @runtime.Controller::new(
    collision_schema(Some(task_table)),
    driver,
    @kernel.Cap::mint(),
  )
  let engine = @async_computations.AsyncComputationEngine::new()
  engine.register(collision_def(task_table))
  let attach_and_setup = collision_step(async fn() raise Error {
    engine.attach(ctrl)
    ctrl.setup()
  })
  let invalidate = collision_step(async fn() raise Error {
    let _ = engine.invalidate_unapplied_tasks(
      ctrl,
      "shadow_async",
      @async_computations.AsyncInvalidationScope::All,
    )
  })
  let cleanup = collision_step(async fn() raise Error {
    let _ = engine.cleanup_async_tasks(ctrl)
  })
  let apply = collision_step(async fn() raise Error {
    let _ = engine.handle_async_return(ctrl, "shadow_async", 1L)
  })
  let rows = seeding
    .find_records("Tk")
    .map(fn(r) {
      (
        r.get("label").bind(@driver.SqlValue::as_text).unwrap_or("?"),
        r.get("status").bind(@driver.SqlValue::as_text).unwrap_or("?"),
      )
    })
  rows.sort()
  (attach_and_setup, invalidate, cleanup, apply, rows)
}

///|
async test "async task table collision: a task table named like a fact entity's table is refused on SQLite and the entity's rows stay" {
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let outcome = run_task_table_collision(driver, "Tk")
  driver.close()
  assert_eq(
    outcome,
    (
      "rejected",
      "rejected",
      "rejected",
      "rejected",
      [("t1", "pending"), ("t2", "done"), ("t3", "success")],
    ),
  )
}

///|
async test "async task table collision: a task table named like a fact entity's table is refused on PostgreSQL and the entity's rows stay" {
  let outcome = @driver.with_isolated_pg_db("async_task_table_collision", async fn(
    pg,
  ) {
    let driver : &@driver.DatabaseDriver = pg
    run_task_table_collision(driver, "Tk")
  })
  assert_eq(
    outcome,
    (
      "rejected",
      "rejected",
      "rejected",
      "rejected",
      [("t1", "pending"), ("t2", "done"), ("t3", "success")],
    ),
  )
}

///|
async test "async task table collision control: the default task table name is accepted on SQLite and PostgreSQL and touches no entity row" {
  let sqlite : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let on_sqlite = run_task_table_collision(sqlite, "")
  sqlite.close()
  let on_postgres = @driver.with_isolated_pg_db(
    "async_task_table_collision_control",
    async fn(pg) {
      let driver : &@driver.DatabaseDriver = pg
      run_task_table_collision(driver, "")
    },
  )
  let expected = (
    "accepted",
    "accepted",
    "accepted",
    "accepted",
    [("t1", "pending"), ("t2", "done"), ("t3", "success")],
  )
  assert_eq((on_sqlite, on_postgres), (expected, expected))
}

///|
/// Attaches an engine whose definition names `task_table` to a fresh controller
/// on an in-memory SQLite database and sets it up; returns the outcome.
async fn attach_with_task_table(task_table : String) -> String raise Error {
  let schema = collision_schema(Some(task_table))
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let ctrl = @runtime.Controller::new(schema, driver, @kernel.Cap::mint())
  let engine = @async_computations.AsyncComputationEngine::new()
  engine.register(collision_def(task_table))
  let outcome = collision_step(async fn() raise Error {
    engine.attach(ctrl)
    ctrl.setup()
  })
  driver.close()
  outcome
}

///|
async test "async task table collision: names of a relation's join table, of framework tables, of the id sequence, of a migration's transient table and a case variant of an entity's table are refused" {
  let join_table = match
    @storage.EntityToTableMap::from_schema(collision_schema(Some("")))
    .get_relation("OwnerItem")
    .map(fn(r) { r.layout }) {
    Some(@storage.RelationLayout::JoinTable(table_name~, ..)) => table_name
    _ => fail("OwnerItem is expected to be stored in a join table")
  }
  let names = [
    join_table, "tk", @core.interaction_event_entity_name, @storage.real_dictionary_table_name,
    @storage.dispatch_idempotency_table_name, @async_computations.outbox_table_name,
    @async_computations.scheduled_trigger_table_name, @storage.postgres_id_sequence_name,
    "__axiom_shadow_Tk",
  ]
  let outcomes : Array[(String, String)] = []
  for name in names {
    outcomes.push((name, attach_with_task_table(name)))
  }
  assert_eq(outcomes, names.map(fn(n) { (n, "rejected") }))
}

///|
/// A definition registered after `attach` was not checked there and is not
/// offered to the controller as a handle (`attach` registers the definitions it
/// has at that time); `setup` must refuse its task table before creating any
/// task table. By then `setup` has created the entity and framework tables. The engine is attached
/// with a definition whose task table does not collide, then gets a second
/// definition on the same target whose task table is `Tk`. Returns whether
/// setup was refused for that name, and the tables present afterwards.
async fn register_after_attach_outcome() -> (Bool, Array[String]) raise Error {
  let schema = collision_schema(Some(""))
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let ctrl = @runtime.Controller::new(schema, driver, @kernel.Cap::mint())
  let engine = @async_computations.AsyncComputationEngine::new()
  engine.register(collision_def(""))
  engine.attach(ctrl)
  let late = @async_computations.AsyncComputationDef::new(
    "shadow_async_late",
    @runtime.ComputationTarget::Entity("Shadow"),
    config=@core.AsyncConfig::new(task_record_name="Tk"),
    skip_setup_init=Some(true),
    compute=fn(_ctx, _id) {
      @async_computations.AsyncComputeOutcome::Async(
        args=Json::object(Map([])),
        freshness_key=None,
      )
    },
    async_return=fn(_rc, _args, _result) {
      @async_computations.AsyncReturnApplyResult::NoOp
    },
  )
  engine.register(late)
  let refused = try {
    ctrl.setup()
    false
  } catch {
    @runtime.RuntimeError::Unsupported(message) =>
      message.contains("async task table 'Tk'")
    _ => false
  }
  let tables = driver
    .query(
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%' ORDER BY name",
      [],
    )
    .map(fn(r) { r.get("name").bind(@driver.SqlValue::as_text).unwrap_or("?") })
  driver.close()
  (refused, tables)
}

///|
async test "async task table collision: a definition registered after attach is refused by setup before any task table is created" {
  // The entity and framework tables are created before the setup hooks run;
  // no task table is.
  assert_eq(
    register_after_attach_outcome(),
    (
      true,
      [
        "Item", "Owner", "Shadow", "Tk", "_DispatchIdempotency_", "_ExternalBlobPlace_",
        "_ExternalBlob_", "_InteractionEvent_", "_RealDictionary_", "_axiom_id_seq",
        "rel_OwnerItem",
      ],
    ),
  )
}
