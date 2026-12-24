// On SQLite a migration runs beside the other tasks of the application, and any two of its
// statements can have another task's transaction between them. What has to be one whole is not
// divided by it, and a statement given up for it leaves nothing behind that has not been told.

///|
/// `Memo` changes with `after` in what `kind` says, which rebuilds its table.
fn mbo_schema(kind : String, after : Bool) -> @core.Schema raise {
  let event_version = if after { "2" } else { "1" }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "mbo",
      entities=[
        @core.Entity::new("Cust", properties=[@core.Property::string("name")]),
        @core.Entity::new("Ord", properties=[@core.Property::string("code")]),
        @core.Entity::new("Memo", properties=[
          @core.Property::string("name", nullable=after && kind != "decimal"),
          if after && kind == "decimal" {
            @core.Property::decimal("n", precision=5, scale=2, nullable=true)
          } else {
            @core.Property::int("n", nullable=true)
          },
          @core.Property::string("stage", nullable=true),
        ]),
        @core.Entity::new("Q", properties=[@core.Property::string("host")]),
        // What can delete rows is run once for the diff, and taken back.
        ..if kind == "deletes" {
          [
            @core.Entity::new(
              "Out",
              properties=[@core.Property::string("label")],
              computation=Some(
                Transform({
                  track: DataTrack(record_name="Memo", attribute_query=[]),
                  callback_name: "identity_tx",
                  async_config: None,
                }),
              ),
            ),
          ]
        } else {
          []
        },
      ],
      relations=[
        @core.Relation::new(
          name=Some("OrdCust"),
          source="Ord",
          source_property="customer",
          target="Cust",
          target_property="ords",
          cardinality=ManyToOne,
        ),
      ],
      interactions=[
        @core.Interaction::public(
          name="Link",
          action=@core.Action::new("Link", kind=Create),
        ),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("Memo.stage"),
          target=Property(record="Memo", property="stage"),
          version=Some(event_version),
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
let mbo_handlers : MigrationHandlers = {
  let over : async (MigrationHandlerContext) -> @driver.SqlValue? raise MigrationError = _ctx => {
    Some(Text("over"))
  }
  // Under the first the trial run for the diff looks for it, under the second the migration.
  MigrationHandlers::new(
    event_rebuild=Map([("Memo.stage", over), ("default_event_handler", over)]),
  )
}

///|
fn mbo_controller(
  db : &@driver.DatabaseDriver,
  kind : String,
  after : Bool,
) -> @runtime.Controller raise {
  let ctrl = make_controller_with_builtins(db, mbo_schema(kind, after))
  ctrl.register_action("Link", async fn(w, _ctx) {
    let ord = w.create_fact("Ord", Map([("code", Text("d"))]))
    let _ = w.create_relation("OrdCust", ord.id().unwrap(), "nobody")
  })
  ctrl
}

///|
/// A database with three rows of `Memo`, and the controller of the schema it has.
async fn mbo_installed(
  db : &@driver.DatabaseDriver,
  kind : String,
) -> @runtime.Controller {
  let before = mbo_controller(db, kind, false)
  let _ = MigrationEngine::new().setup(
    before,
    options=SetupMigrationOptions::install(),
  )
  let writer = before.test_writer(@test_support.TestCap::mint())
  for name in ["a", "b", "c"] {
    let _ = writer.create_fact(
      "Memo",
      Map([("name", Text(name)), ("n", Int(7L))]),
    )
  }
  before
}

///|
async fn mbo_diff(
  after : @runtime.Controller,
  handlers~ : MigrationHandlers = mbo_handlers,
) -> MigrationDiff {
  MigrationEngine::new().generate_migration_diff(after, handlers~)
}

///|
fn mbo_options(diff : MigrationDiff, batch_size : Int32?) -> MigrationOptions {
  MigrationOptions::new(
    approved_diff=Some(
      approve_migration_diff(diff, exec_test_build_decisions(diff)),
    ),
    batch_size~,
    handlers=mbo_handlers,
  )
}

///|
/// Whether `err` is `ConnectionBusy`, through whatever it is wrapped in.
fn mbo_busy(err : Error) -> Bool {
  match err {
    @driver.DriverError::ConnectionBusy(_) => true
    @storage.StorageError::Driver(err) => mbo_busy(err)
    @runtime.RuntimeError::Driver(err) => mbo_busy(err)
    @runtime.RuntimeError::Storage(err) => mbo_busy(err)
    MigrationError::Driver(err) => mbo_busy(err)
    MigrationError::Storage(err) => mbo_busy(err)
    MigrationError::Runtime(err) => mbo_busy(err)
    _ => false
  }
}

///|
async fn mbo_keys_are_on(db : &@driver.DatabaseDriver) -> Bool {
  db.query("PRAGMA foreign_keys", [])[0].get_at(0) == Some(Int(1L))
}

///|
/// Migrates `after`, again when it did not get the connection, while each of `beside` is run over and
/// over by a task of its own.
async fn mbo_migrate_beside(
  after : @runtime.Controller,
  options : MigrationOptions,
  beside : Array[async () -> Unit],
) -> Unit {
  let over = Ref(false)
  @async.with_task_group(group => {
    for f in beside {
      group.spawn_bg(() => {
        while !over.val {
          f() catch {
            _ => ()
          }
          @async.sleep(1)
        }
      })
    }
    @async.sleep(5)
    // Beside all the other tests of the package a turn of the connection can take
    // longer than a statement waits. The migration is then run again as it is.
    for left = 10 {
      try {
        let _ = MigrationEngine::new().migrate(after, options~)
        break
      } catch {
        err => if left == 0 || !mbo_busy(err) { raise err }
      }
      continue left - 1
    }
    over.val = true
  })
}

///|
async test "no other task writes while the foreign keys are off to rebuild a table" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let before = mbo_installed(db, "plain")
  let _ = db.execute("CREATE TABLE par (id INTEGER PRIMARY KEY)", [])
  let _ = db.execute(
    "CREATE TABLE chi (p INTEGER NOT NULL REFERENCES par (id))",
    [],
  )
  let after = mbo_controller(db, "plain", true)
  let options = mbo_options(mbo_diff(after), None)
  let taken : Array[String] = []
  let in_a_transaction = () => {
    @driver.with_transaction(@kernel.Cap::mint(), db, _ => @async.sleep(1))
  }
  mbo_migrate_beside(after, options, [
    in_a_transaction,
    in_a_transaction,
    () => {
      let _ = db.execute("INSERT INTO chi VALUES (42)", [])
      taken.push("statement")
    },
    () => {
      let _ = before.dispatch("Link", @runtime.InteractionContext::new())
      taken.push("dispatch")
    },
  ])
  assert_eq(taken, [])
  assert_eq(db.query("PRAGMA foreign_key_check", []).length(), 0)
  assert_true(mbo_keys_are_on(db))
  db.close()
}

///|
async test "no value slips in between the look for what does not fit and the rebuild" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let _ = mbo_installed(db, "decimal")
  let after = mbo_controller(db, "decimal", true)
  let options = mbo_options(mbo_diff(after), None)
  let seen_off = Ref(0)
  let look = () => {
    @driver.with_transaction(@kernel.Cap::mint(), db, tx => {
      if tx.query("PRAGMA foreign_keys", [])[0].get_at(0) == Some(Int(0L)) {
        seen_off.val += 1
        let _ = tx.execute(
          "INSERT INTO \"Memo\" (\"id\", \"name\", \"n\") VALUES ('late', 'late', 5000000)",
          [],
        )
      }
      @async.sleep(1)
    })
  }
  mbo_migrate_beside(after, options, [look, look])
  assert_eq(seen_off.val, 0)
  debug_inspect(
    db
    .query("SELECT DISTINCT \"n\", typeof(\"n\") AS t FROM \"Memo\"", [])
    .map(row => (row.get("n"), row.get("t"))),
    content="[(Some(Int(700)), Some(Text(\"integer\")))]",
  )
  db.close()
}

///|
/// A driver on which another transaction has the connection when statement number `beside` comes,
/// until that is given up.
priv struct MboDriver {
  inner : &@driver.DatabaseDriver
  beside : Int32
  mut counting : Bool
  mut count : Int32
  mut sql : String
}

///|
async fn[T] MboDriver::run(
  self : MboDriver,
  sql : String,
  f : async () -> T raise @driver.DriverError,
) -> T raise @driver.DriverError {
  if !self.counting {
    return f()
  }
  let number = self.count
  self.count += 1
  if number != self.beside {
    return f()
  }
  self.sql = sql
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
impl @driver.DatabaseDriver for MboDriver with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.DatabaseDriver for MboDriver with fn capabilities(self) {
  self.inner.capabilities()
}

///|
impl @driver.DatabaseDriver for MboDriver with fn query(self, sql, params) {
  self.run(sql, () => self.inner.query(sql, params))
}

///|
impl @driver.DatabaseDriver for MboDriver with fn execute(self, sql, params) {
  self.run(sql, () => self.inner.execute(sql, params))
}

///|
impl @driver.DatabaseDriver for MboDriver with fn begin_transaction(
  self,
  isolation,
) {
  self.run("BEGIN", () => self.inner.begin_transaction(isolation))
}

///|
impl @driver.DatabaseDriver for MboDriver with fn commit(self, tx) {
  self.inner.commit(tx)
}

///|
impl @driver.DatabaseDriver for MboDriver with fn rollback(self, tx) {
  self.inner.rollback(tx)
}

///|
impl @driver.DatabaseDriver for MboDriver with fn close(self) {
  self.inner.close()
}

///|
impl @driver.DatabaseDriver for MboDriver with fn try_acquire_advisory_lock(
  self,
  key,
) {
  self.inner.try_acquire_advisory_lock(key)
}

///|
priv enum MboStep {
  Setup(by_controller~ : Bool)
  Diff(handlers~ : MigrationHandlers)
  Migrate(kind~ : String, batch_size~ : Int32?)
}

///|
/// Runs `step` with statement number `beside` given up, then once more with nothing in the way.
/// Gives the number of statements it has, and what is wrong.
async fn mbo_given_up(step : MboStep, beside : Int32) -> (Int32, Array[String]) {
  let counted = MboDriver::{
    inner: @driver.SqliteDriver::open_memory(),
    beside,
    counting: false,
    count: 0,
    sql: "",
  }
  let db : &@driver.DatabaseDriver = counted
  let run : async () -> String = match step {
    Setup(by_controller~) =>
      () => {
        mbo_install(mbo_controller(db, "deletes", false), by_controller)
        load_migration_manifest(db).unwrap().model_hash
      }
    Diff(handlers~) => {
      let _ = mbo_installed(db, "deletes")
      let after = mbo_controller(db, "deletes", true)
      () => @debug.to_string(mbo_diff(after, handlers~))
    }
    Migrate(kind~, batch_size~) => {
      let _ = mbo_installed(db, kind)
      let after = mbo_controller(db, kind, true)
      let options = mbo_options(mbo_diff(after), batch_size)
      () => {
        let _ = MigrationEngine::new().migrate(after, options~)
        "migrated"
      }
    }
  }
  let wrong : Array[String] = []
  counted.counting = true
  let first = Some(run()) catch {
    err => {
      if !mbo_busy(err) {
        wrong.push("told as " + @debug.to_string(err))
      }
      None
    }
  }
  counted.counting = false
  if !mbo_keys_are_on(db) {
    wrong.push("the foreign keys are off")
  }
  let leases = db.query(
    "SELECT COUNT(*) FROM sqlite_master WHERE name = '_MigrationLock_'",
    [],
  )
  if leases[0].get_at(0) == Some(Int(1L)) &&
    !db.query("SELECT * FROM \"_MigrationLock_\"", []).is_empty() {
    wrong.push("the lease is left")
  }
  if !(first is Some(_) && step is Migrate(..)) {
    let again = run() catch { err => "again: " + @debug.to_string(err) }
    if again.has_prefix("again: ") {
      wrong.push(again)
    }
    if first is Some(first) && first != again {
      wrong.push("another answer")
    }
  }
  db.close()
  (counted.count, wrong.map(what => "[\{counted.sql}] \{what}"))
}

///|
async test "whichever statement of a migration is given up, it is told so and can be run again" {
  let steps : Array[(String, MboStep)] = [
    ("setup", Setup(by_controller=false)),
    ("setup by the controller", Setup(by_controller=true)),
    ("diff", Diff(handlers=mbo_handlers)),
    // Its trial run fails, and the scope is guessed.
    ("diff without a handler", Diff(handlers=MigrationHandlers::empty())),
    ("migrate", Migrate(kind="plain", batch_size=None)),
    ("migrate in batches", Migrate(kind="plain", batch_size=Some(1))),
    ("migrate with a trial run", Migrate(kind="deletes", batch_size=None)),
  ]
  let wrong : Array[String] = []
  for step in steps {
    let (statements, undisturbed) = mbo_given_up(step.1, -1)
    assert_eq(undisturbed, [], msg=step.0)
    assert_true(statements > 0, msg=step.0)
    @async.with_task_group(group => {
      for number in 0..<statements {
        group.spawn_bg(() => {
          for what in mbo_given_up(step.1, number).1 {
            wrong.push("\{step.0} #\{number} \{what}")
          }
        })
      }
    })
  }
  assert_eq(wrong.join("\n"), "")
}

///|
async test "a table that is rebuilt while the catalog is read is in it with its columns" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let _ = db.execute("CREATE TABLE a (x TEXT)", [])
  let _ = db.execute("CREATE TABLE b (y TEXT)", [])
  let _ = db.execute("CREATE INDEX bi ON b (y)", [])
  let seen : Array[String] = []
  @async.with_task_group(group => {
    let first = db.begin_transaction(ReadCommitted)
    group.spawn_bg(() => {
      let catalog = introspect_database_catalog(db)
      for name, table in catalog.tables {
        seen.push(
          "\{name} (\{table.column_order.join(", ")}) \{table.indexes.keys().collect().join(", ")}",
        )
      }
    })
    @async.sleep(5)
    group.spawn_bg(() => {
      @driver.with_transaction(@kernel.Cap::mint(), db, tx => {
        let _ = tx.execute("DROP TABLE b", [])
        let _ = tx.execute("CREATE TABLE c (z TEXT)", [])
      })
    })
    @async.sleep(5)
    db.commit(first)
  })
  debug_inspect(seen, content="[\"a (x) \", \"b (y) bi\"]")
  db.close()
}

///|
/// Installs the model of `ctrl`: by the engine, or by the controller with the engine's hook.
async fn mbo_install(
  ctrl : @runtime.Controller,
  by_controller : Bool,
) -> Unit raise MigrationError {
  let engine = MigrationEngine::new()
  let options = SetupMigrationOptions::install()
  if by_controller {
    let hook = engine.as_setup_hook(options~)
    ctrl.register_setup_hook(hook)
    ctrl.setup() catch {
      err =>
        match (err, hook.last_error()) {
          // What the hook has refused reaches the caller of the controller as a text.
          (Unsupported(_), Some(ManifestMismatch(..) as refused)) =>
            raise refused
          _ => raise MigrationError::Runtime(err)
        }
    }
  } else {
    let _ = engine.setup(ctrl, options~)
  }
}

///|
/// Two models with a table of the same name: the second has a check on it, the first has more
/// tables, so that its statements go on for longer.
fn mbo_other_schema(second : Bool) -> @core.Schema raise {
  @core.Schema::compile([
    @core.SchemaModule::new(
      "mbo",
      entities=[
        @core.Entity::new(
          "Memo",
          properties=[@core.Property::string("name"), @core.Property::int("n")],
          check_constraints=if second {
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
        ..Array::makei(if second { 0 } else { 4 }, i => {
          @core.Entity::new("E\{i}", properties=[@core.Property::string("x")])
        }),
      ],
    ),
  ])
}

///|
/// All that the database has been given to make: tables, constraints and indexes.
async fn mbo_made(db : &@driver.DatabaseDriver) -> Array[String] {
  db
  .query("SELECT name, sql FROM sqlite_master ORDER BY name", [])
  .map(row => @debug.to_string((row.get_at(0), row.get_at(1))))
}

///|
async test "of two models installed at the same time one is there whole and the other not at all" {
  let pairs : Array[(String, (Bool) -> @core.Schema raise)] = [
    ("a column", after => mbo_schema("decimal", after)),
    ("a check", mbo_other_schema),
  ]
  for pair in pairs {
    for by_controller in [false, true] {
      // Which of them begins, and whether they find the connection taken.
      for order in [[false, true], [true, false]] {
        for beside in [false, true] {
          let what = "\{pair.0}, \{by_controller}, \{order[0]}, \{beside}"
          let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
          let installed : Array[Bool] = []
          let refused : Array[String] = []
          @async.with_task_group(group => {
            let first = if beside {
              Some(db.begin_transaction(ReadCommitted))
            } else {
              None
            }
            for after in order {
              group.spawn_bg(() => {
                let ctrl = make_controller_with_builtins(db, (pair.1)(after))
                try {
                  mbo_install(ctrl, by_controller)
                  installed.push(after)
                } catch {
                  MigrationError::ManifestMismatch(database_model_hash~, ..) =>
                    refused.push(database_model_hash)
                  err => refused.push("other: " + @debug.to_string(err))
                }
              })
            }
            @async.sleep(5)
            if first is Some(first) {
              db.commit(first)
            }
          })
          let stored = load_migration_manifest(db).unwrap().model_hash
          assert_eq(refused, [stored], msg=what)
          assert_eq(installed.length(), 1, msg=what)
          let alone : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
          let ctrl = make_controller_with_builtins(
            alone,
            (pair.1)(installed[0]),
          )
          mbo_install(ctrl, by_controller)
          assert_eq(
            stored,
            load_migration_manifest(alone).unwrap().model_hash,
            msg=what,
          )
          assert_eq(mbo_made(db), mbo_made(alone), msg=what)
          alone.close()
          db.close()
        }
      }
    }
  }
}

///|
async test "one model installed by two at the same time is there for both" {
  for by_controller in [false, true] {
    for beside in [false, true] {
      let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
      @async.with_task_group(group => {
        let first = if beside {
          Some(db.begin_transaction(ReadCommitted))
        } else {
          None
        }
        for _ in 0..<2 {
          group.spawn_bg(() => {
            mbo_install(mbo_controller(db, "plain", false), by_controller)
          })
        }
        @async.sleep(5)
        if first is Some(first) {
          db.commit(first)
        }
      })
      // Both have come back without an error, so nobody has waited for itself: such a wait ends with
      // `ConnectionBusy`.
      let alone : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
      mbo_install(mbo_controller(alone, "plain", false), by_controller)
      assert_eq(mbo_made(db), mbo_made(alone))
      assert_eq(
        load_migration_manifest(db).unwrap().model_hash,
        load_migration_manifest(alone).unwrap().model_hash,
      )
      alone.close()
      db.close()
    }
  }
}

///|
/// Hands on to `inner`, and calls `before` when the lease of a migration is about to be deleted.
priv struct MboLeaseDriver {
  inner : &@driver.DatabaseDriver
  mut before : async () -> Unit
}

///|
impl @driver.DatabaseDriver for MboLeaseDriver with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.DatabaseDriver for MboLeaseDriver with fn capabilities(self) {
  self.inner.capabilities()
}

///|
impl @driver.DatabaseDriver for MboLeaseDriver with fn query(self, sql, params) {
  self.inner.query(sql, params)
}

///|
impl @driver.DatabaseDriver for MboLeaseDriver with fn execute(
  self,
  sql,
  params,
) {
  if sql.has_prefix("DELETE FROM \"_MigrationLock_\"") {
    (self.before)() catch {
      _ => ()
    }
  }
  self.inner.execute(sql, params)
}

///|
impl @driver.DatabaseDriver for MboLeaseDriver with fn begin_transaction(
  self,
  isolation,
) {
  self.inner.begin_transaction(isolation)
}

///|
impl @driver.DatabaseDriver for MboLeaseDriver with fn commit(self, tx) {
  self.inner.commit(tx)
}

///|
impl @driver.DatabaseDriver for MboLeaseDriver with fn rollback(self, tx) {
  self.inner.rollback(tx)
}

///|
impl @driver.DatabaseDriver for MboLeaseDriver with fn close(self) {
  self.inner.close()
}

///|
impl @driver.DatabaseDriver for MboLeaseDriver with fn try_acquire_advisory_lock(
  self,
  key,
) {
  self.inner.try_acquire_advisory_lock(key)
}

///|
/// Migrates with another transaction in the way of the lease being deleted. It ends after the
/// migration has been cancelled, or not before the migration has come back.
async fn mbo_lease_beside(
  cancelled : Bool,
) -> (MboLeaseDriver, @runtime.Controller) {
  let db = MboLeaseDriver::{
    inner: @driver.SqliteDriver::open_memory(),
    before: () => (),
  }
  let _ = mbo_installed(db, "plain")
  let after = mbo_controller(db, "plain", true)
  let options = mbo_options(mbo_diff(after), None)
  let other : Ref[&@driver.TransactionConn?] = Ref(None)
  db.before = () => {
    if other.val is None {
      other.val = Some(db.inner.begin_transaction(ReadCommitted))
    }
  }
  @async.with_task_group(group => {
    let migration = group.spawn(
      () => ignore(MigrationEngine::new().migrate(after, options~)),
      allow_failure=true,
    )
    while other.val is None {
      @async.sleep(1)
    }
    if cancelled {
      migration.cancel()
      @async.sleep(5)
    } else {
      migration.wait()
    }
    db.inner.commit(other.val.unwrap())
  })
  db.before = () => ()
  (db, after)
}

///|
/// Migrates `db` back to the model it had.
async fn mbo_migrate_back(db : &@driver.DatabaseDriver) -> Unit {
  let back = mbo_controller(db, "plain", false)
  let options = mbo_options(mbo_diff(back), None)
  ignore(MigrationEngine::new().migrate(back, options~))
}

///|
async test "a migration cancelled while it gives its lock back has given it back" {
  let (db, after) = mbo_lease_beside(true)
  assert_eq(
    load_migration_manifest(db).unwrap().model_hash,
    MigrationEngine::new().build_manifest(after.schema).model_hash,
  )
  assert_true(
    db.inner.query("SELECT * FROM \"_MigrationLock_\"", []).is_empty(),
  )
  mbo_migrate_back(db)
  db.inner.close()
}

///|
async test "a lease that cannot be deleted is left to expire, and the next migration is told when" {
  let start = @async.now()
  let (db, _) = mbo_lease_beside(false)
  // Two waits for the connection, however long the lease is.
  assert_true(@async.now() - start < 25_000L)
  let expires_at = load_migration_lock_lease(db).unwrap().expires_at
  try {
    mbo_migrate_back(db)
    fail("the lease was there")
  } catch {
    MigrationError::MigrationLockBusy(message~, ..) =>
      assert_true(message.contains("expires at \{expires_at}"), msg=message)
    err => raise err
  }
  // Only the lease is in the way, not what the driver keeps itself.
  let _ = db.inner.execute("DELETE FROM \"_MigrationLock_\"", [])
  mbo_migrate_back(db)
  db.inner.close()
}

///|
async test "attaching to a database does not take the connection to write" {
  for by_controller in [false, true] {
    let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
    let _ = mbo_installed(db, "plain")
    // A transaction that could write is refused now, as it is while another process writes.
    let _ = db.execute("PRAGMA query_only = ON", [])
    mbo_install(mbo_controller(db, "plain", false), by_controller)
    db.close()
  }
}
