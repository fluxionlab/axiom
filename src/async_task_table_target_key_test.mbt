// A definition's target is written by the application, with any strings. The
// single column "name,note" is not the declared columns `name` and `note`, but
// the two lists joined with commas read the same. A definition written so is
// not the computation the schema declares: it must be refused before anything
// touches a task table, and must not get a task table of its own, which no
// declaration and no migration would know. (`Properties(Acct, ..)` definitions
// come from `tid_def` in `async_task_table_target_identity_test.mbt`.)

///|
/// Forwards to `inner` and keeps the text of every statement, in and out of a
/// transaction.
priv struct TtkRecordingDriver {
  inner : &@driver.DatabaseDriver
  statements : Array[String]
  transactions : Map[Int64, &@driver.TransactionConn]
}

///|
priv struct TtkRecordingTx {
  inner : &@driver.TransactionConn
  statements : Array[String]
}

///|
impl @driver.TransactionConn for TtkRecordingTx with fn tx_id(self) {
  self.inner.tx_id()
}

///|
impl @driver.TransactionConn for TtkRecordingTx with fn isolation(self) {
  self.inner.isolation()
}

///|
impl @driver.TransactionConn for TtkRecordingTx with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.TransactionConn for TtkRecordingTx with fn query(self, sql, params) {
  self.statements.push(sql)
  self.inner.query(sql, params)
}

///|
impl @driver.TransactionConn for TtkRecordingTx with fn execute(
  self,
  sql,
  params,
) {
  self.statements.push(sql)
  self.inner.execute(sql, params)
}

///|
impl @driver.TransactionConn for TtkRecordingTx with fn savepoint(self, name) {
  self.inner.savepoint(name)
}

///|
impl @driver.TransactionConn for TtkRecordingTx with fn release_savepoint(
  self,
  name,
) {
  self.inner.release_savepoint(name)
}

///|
impl @driver.TransactionConn for TtkRecordingTx with fn rollback_to_savepoint(
  self,
  name,
) {
  self.inner.rollback_to_savepoint(name)
}

///|
impl @driver.DatabaseDriver for TtkRecordingDriver with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.DatabaseDriver for TtkRecordingDriver with fn capabilities(self) {
  self.inner.capabilities()
}

///|
impl @driver.DatabaseDriver for TtkRecordingDriver with fn query(
  self,
  sql,
  params,
) {
  self.statements.push(sql)
  self.inner.query(sql, params)
}

///|
impl @driver.DatabaseDriver for TtkRecordingDriver with fn execute(
  self,
  sql,
  params,
) {
  self.statements.push(sql)
  self.inner.execute(sql, params)
}

///|
impl @driver.DatabaseDriver for TtkRecordingDriver with fn begin_transaction(
  self,
  isolation,
) {
  let tx = self.inner.begin_transaction(isolation)
  self.transactions.set(tx.tx_id(), tx)
  ({ inner: tx, statements: self.statements, } : TtkRecordingTx)
}

///|
impl @driver.DatabaseDriver for TtkRecordingDriver with fn commit(self, tx) {
  self.inner.commit(self.transactions.get(tx.tx_id()).unwrap_or(tx))
}

///|
impl @driver.DatabaseDriver for TtkRecordingDriver with fn rollback(self, tx) {
  self.inner.rollback(self.transactions.get(tx.tx_id()).unwrap_or(tx))
}

///|
impl @driver.DatabaseDriver for TtkRecordingDriver with fn close(self) {
  self.inner.close()
}

///|
impl @driver.DatabaseDriver for TtkRecordingDriver with fn try_acquire_advisory_lock(
  self,
  key,
) {
  self.inner.try_acquire_advisory_lock(key)
}

///|
/// `Acct` (name, note, a, b, c) with the asynchronous Custom computation
/// `pp_async` declared on `Properties(Acct, declared)` with `config`.
fn ttk_schema(
  declared : Array[String],
  config : @core.AsyncConfig,
) -> @core.Schema raise Error {
  @core.Schema::compile([
    @core.SchemaModule::new(
      "async_task_table_target_key",
      entities=[
        @core.Entity::new(
          "Acct",
          properties=["name", "note", "a", "b", "c"].map(name => {
            @core.Property::string(name, nullable=true)
          }),
        ),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("pp_async"),
          target=@core.BindingTarget::Properties(
            record="Acct",
            properties=ReadOnlyArray::from_array(declared),
          ),
          spec=@core.ComputationSpec::Custom(
            @core.CustomComputationSpec::new(
              name="pp_async",
              async_config=Some(config),
            ),
          ),
        ),
      ],
    ),
  ])
}

///|
/// What one run left behind.
#derive(Eq, Debug)
struct TtkRun {
  /// "accepted", or the first step that was refused and why.
  outcome : String
  /// Whether any statement named a task table (`_AsyncTask_..`, `PpTasks`).
  touched_a_task_table : Bool
  /// The task tables that exist, each with its rows (`tid_rows`).
  task_tables : Array[(String, Array[String])]
}

///|
/// On `driver`: a controller for the schema that declares `pp_async` on
/// `declared`, and an engine that defines it on `defined`; `attach`, `setup`,
/// and the creation of the host `h1`, which computes `pp_async` once.
async fn ttk_run(
  driver : &@driver.DatabaseDriver,
  declared : Array[String],
  defined : Array[String],
  config : @core.AsyncConfig,
) -> TtkRun raise Error {
  let recording : TtkRecordingDriver = {
    inner: driver,
    statements: [],
    transactions: Map([]),
  }
  let ctrl = @computations.new_controller(
    ttk_schema(declared, config),
    recording,
  )
  let engine = @async_computations.AsyncComputationEngine::new()
  engine.register(tid_def("pp_async", defined, config))
  let mut step = "attach"
  let outcome = try {
    engine.attach(ctrl)
    step = "setup"
    ctrl.setup()
    step = "create host"
    let writer = ctrl.test_writer(@test_support.TestCap::mint())
    let _ = writer.create_fact(
      "Acct",
      Map([("id", @driver.SqlValue::Text("h1"))]),
    )
    "accepted"
  } catch {
    err => {
      let text = @debug.to_string(err)
      step +
      ": " +
      (if text.contains("declares no asynchronous computation binding on") {
        "not declared"
      } else if text.contains(
          "is also the task table of the asynchronous computation the schema declares on",
        ) {
        "another computation's task table"
      } else {
        "other error: " + text
      })
    }
  }
  let is_task_table = fn(name : String) {
    name.contains("_AsyncTask_") || name.contains("PpTasks")
  }
  let touched_a_task_table = recording.statements.iter().any(is_task_table)
  let catalog = if driver.dialect() == @driver.Dialect::Sqlite {
    "SELECT name AS \"t\" FROM sqlite_master WHERE type = 'table'"
  } else {
    "SELECT tablename AS \"t\" FROM pg_tables WHERE schemaname = current_schema()"
  }
  let task_tables : Array[(String, Array[String])] = []
  for row in driver.query(catalog, []) {
    let name = row
      .get("t")
      .bind(@driver.SqlValue::as_text)
      .unwrap_or("unreadable name")
    if is_task_table(name) {
      task_tables.push((name, tid_rows(driver, name)))
    }
  }
  { outcome, touched_a_task_table, task_tables, }
}

///|
/// `ttk_run` on a fresh SQLite database and on a fresh PostgreSQL database.
async fn ttk_run_on_both(
  suite : String,
  declared : Array[String],
  defined : Array[String],
  config~ : @core.AsyncConfig = @core.AsyncConfig::new(),
) -> (TtkRun, TtkRun) raise Error {
  let sqlite : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let on_sqlite = ttk_run(sqlite, declared, defined, config)
  sqlite.close()
  let on_postgres = @driver.with_isolated_pg_db(suite, async fn(pg) {
    let driver : &@driver.DatabaseDriver = pg
    ttk_run(driver, declared, defined, config)
  })
  (on_sqlite, on_postgres)
}

///|
async test "async task table target key: a definition whose single column joins the two declared ones is refused at setup and no task table is touched, on SQLite and PostgreSQL" {
  let refused : TtkRun = {
    outcome: "setup: not declared",
    touched_a_task_table: false,
    task_tables: [],
  }
  assert_eq(
    ttk_run_on_both("ttk_two", ["name", "note"], ["name,note"]),
    (refused, refused),
  )
}

///|
async test "async task table target key: a definition that joins two of three declared columns is refused at setup and no task table is touched, on SQLite and PostgreSQL" {
  let refused : TtkRun = {
    outcome: "setup: not declared",
    touched_a_task_table: false,
    task_tables: [],
  }
  for defined in [["a,b", "c"], ["a", "b,c"], ["a,b,c"]] {
    assert_eq(
      (defined, ttk_run_on_both("ttk_three", ["a", "b", "c"], defined)),
      (defined, (refused, refused)),
    )
  }
}

///|
/// With an explicit task table name the definition names the declared table.
/// It is another target's, so already `attach` refuses it.
async test "async task table target key: a definition whose single column joins the declared ones does not get the task table declared for them, on SQLite and PostgreSQL" {
  let refused : TtkRun = {
    outcome: "attach: another computation's task table",
    touched_a_task_table: false,
    task_tables: [],
  }
  assert_eq(
    ttk_run_on_both(
      "ttk_named",
      ["name", "note"],
      ["name,note"],
      config=@core.AsyncConfig::new(task_record_name="PpTasks"),
    ),
    (refused, refused),
  )
}

///|
/// The definition lists the declared columns: the declared task table and no
/// other, with one pending task for the host.
async test "async task table target key control: a definition that lists the declared columns uses the declared task table, on SQLite and PostgreSQL" {
  let used = fn(table : String) -> TtkRun {
    {
      outcome: "accepted",
      touched_a_task_table: true,
      task_tables: [(table, ["pending/h1"])],
    }
  }
  let two = used("_AsyncTask_Acct_name_note")
  assert_eq(
    ttk_run_on_both("ttk_ctl_two", ["name", "note"], ["name", "note"]),
    (two, two),
  )
  let three = used("_AsyncTask_Acct_a_b_c")
  assert_eq(
    ttk_run_on_both("ttk_ctl_three", ["a", "b", "c"], ["a", "b", "c"]),
    (three, three),
  )
}

///|
/// The schema declares `pp_async` on `Properties(Acct, [note, name])`, not in
/// lexical order, and `x_async` on `Property(Acct_name, note)`; both name
/// `_AsyncTask_Acct_name_note` by default. An engine that holds only the
/// definition of `x_async` is refused, so the declared side takes its name
/// from the set of columns too, not from the list as it was written.
async test "async task table target key control: a definition is refused the default task table of a Properties declaration not in lexical order, on SQLite and PostgreSQL" {
  let attempt = fn(driver : &@driver.DatabaseDriver) -> String raise Error {
    let ctrl = @computations.new_controller(
      tid_schema(
        ["note", "name"],
        @core.AsyncConfig::new(),
        with_acct_name=true,
      ),
      driver,
    )
    let engine = @async_computations.AsyncComputationEngine::new()
    engine.register(
      @async_computations.AsyncComputationDef::new(
        "x_async",
        @runtime.ComputationTarget::Property(
          entity="Acct_name",
          property="note",
        ),
        skip_setup_init=Some(true),
        compute=fn(_ctx, _id) { @async_computations.AsyncComputeOutcome::Skip },
        async_return=fn(_rc, _args, _result) {
          @async_computations.AsyncReturnApplyResult::NoOp
        },
      ),
    )
    try {
      engine.attach(ctrl)
      "accepted"
    } catch {
      @async_computations.AsyncError::InvalidConfiguration(why) => why
      err => "other error: " + @debug.to_string(err)
    }
  }
  let refused = "async task table '_AsyncTask_Acct_name_note' of computation 'x_async' is also the task table of the asynchronous computation the schema declares on 'properties:Acct.[name,note]'"
  let sqlite : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let on_sqlite = attempt(sqlite)
  sqlite.close()
  let on_postgres = @driver.with_isolated_pg_db("ttk_decl_order", pg => {
    let driver : &@driver.DatabaseDriver = pg
    attempt(driver)
  })
  assert_eq((on_sqlite, on_postgres), (refused, refused))
}
