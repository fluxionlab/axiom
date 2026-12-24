// The engine admits its definitions and then waits: for a driver, for a callback of the
// application. A definition that is registered meanwhile was not admitted, and no statement is
// executed on its task table by what was going on. Here that table is one the schema knows nothing
// of.
//
// Every scenario runs on SQLite and on PostgreSQL. Helpers of
// `async_task_table_late_registration_test.mbt`.

///|
/// Tells `on` what it is asked, before it does it.
priv struct ArmDriver {
  inner : &@driver.DatabaseDriver
  on : (String) -> Unit
}

///|
priv struct ArmTx {
  inner : &@driver.TransactionConn
  on : (String) -> Unit
}

///|
impl @driver.DatabaseDriver for ArmDriver with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.DatabaseDriver for ArmDriver with fn capabilities(self) {
  (self.on)("capabilities")
  self.inner.capabilities()
}

///|
impl @driver.DatabaseDriver for ArmDriver with fn query(self, sql, params) {
  (self.on)(sql)
  self.inner.query(sql, params)
}

///|
impl @driver.DatabaseDriver for ArmDriver with fn execute(self, sql, params) {
  (self.on)(sql)
  self.inner.execute(sql, params)
}

///|
impl @driver.DatabaseDriver for ArmDriver with fn begin_transaction(
  self,
  isolation,
) {
  ArmTx::{ inner: self.inner.begin_transaction(isolation), on: self.on, }
}

///|
impl @driver.DatabaseDriver for ArmDriver with fn commit(self, tx) {
  self.inner.commit(tx)
}

///|
impl @driver.DatabaseDriver for ArmDriver with fn rollback(self, tx) {
  self.inner.rollback(tx)
}

///|
impl @driver.DatabaseDriver for ArmDriver with fn close(self) {
  self.inner.close()
}

///|
impl @driver.TransactionConn for ArmTx with fn tx_id(self) {
  self.inner.tx_id()
}

///|
impl @driver.TransactionConn for ArmTx with fn isolation(self) {
  self.inner.isolation()
}

///|
impl @driver.TransactionConn for ArmTx with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.TransactionConn for ArmTx with fn query(self, sql, params) {
  (self.on)(sql)
  self.inner.query(sql, params)
}

///|
impl @driver.TransactionConn for ArmTx with fn execute(self, sql, params) {
  (self.on)(sql)
  self.inner.execute(sql, params)
}

///|
impl @driver.TransactionConn for ArmTx with fn savepoint(self, name) {
  self.inner.savepoint(name)
}

///|
impl @driver.TransactionConn for ArmTx with fn release_savepoint(self, name) {
  self.inner.release_savepoint(name)
}

///|
impl @driver.TransactionConn for ArmTx with fn rollback_to_savepoint(self, name) {
  self.inner.rollback_to_savepoint(name)
}

///|
/// When the definition is registered.
priv enum ArmWhen {
  /// The driver is asked what it can do.
  Capabilities
  /// The application is told of deleted tasks.
  TasksDeleted
  /// The table of the definition that was there is made.
  Setup
  /// The tasks of a deleted host are taken away.
  HostDeleted
}

///|
/// The engine has the definition of `Hst.summary`, with one task that has been applied. Another
/// comes `when`, on the table `TkTasks`, and is not one the schema declares. Says whether it came,
/// what became of the operation, and what is in both tables after it.
async fn arm_run(
  inner : &@driver.DatabaseDriver,
  when : ArmWhen,
) -> String raise Error {
  let engine = @async_computations.AsyncComputationEngine::new()
  let armed = Ref("")
  let came = Ref(0)
  let late = () => {
    came.val = came.val + 1
    engine.register(ltr_late_def("", "TkTasks")) catch {
      _ => ()
    }
  }
  let driver : &@driver.DatabaseDriver = ArmDriver::{
    inner,
    on: asked => {
      if armed.val != "" && asked.contains(armed.val) {
        armed.val = ""
        late()
      }
    },
  }
  let schema = ltr_schema(true)
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    registry=@computations.builtin_computation_registry(schema),
  )
  engine.register(
    ltr_def(ltr_summary_id, Property(entity="Hst", property="summary"), ""),
  )
  engine.attach(ctrl)
  let own = engine.task_table_name(ltr_summary_id)
  if when is Setup {
    armed.val = own
  }
  ctrl.setup()
  let writer = ctrl.test_writer(@test_support.TestCap::mint())
  let _ = writer.create_fact(
    "Hst",
    Map([("id", css_text("h")), ("name", css_text("h"))]),
  )
  for task in engine.list_tasks(driver, ltr_summary_id) {
    let _ = engine.complete_task_as_worker(
      driver,
      ltr_summary_id,
      task.id,
      Json::null(),
    )
    let _ = engine.handle_async_return(ctrl, ltr_summary_id, task.id)
  }
  if !(when is Setup) {
    ltr_create_own_task_table(driver)
    for status in ["applied", "pending"] {
      let _ = driver.execute(
        "INSERT INTO \"TkTasks\" (\"status\", \"args\", \"freshness_key\", \"host_record_id\") VALUES ('\{status}', '{}', '\{status}', 'h')",
        [],
      )
    }
  }
  let outcome = css_outcome(async fn() raise Error {
    match when {
      Capabilities => {
        armed.val = "capabilities"
        let _ = engine.cleanup_async_tasks(ctrl)
      }
      TasksDeleted => {
        let _ = engine.cleanup_async_tasks(
          ctrl,
          on_tasks_deleted=Some(_ => late()),
        )
      }
      Setup => ()
      HostDeleted => {
        armed.val = own
        let _ = writer.delete_fact("Hst", Eq("id", css_text("h")))
      }
    }
  })
  let theirs = try ltr_own_rows(inner).join(" ") catch {
    _ => "no table"
  } noraise {
    rows => rows
  }
  let left = inner
    .query("SELECT 1 FROM \{inner.dialect().quote_identifier(own)}", [])
    .length()
  "came \{came.val}, \{outcome}; own \{left}, the other \{theirs}"
}

///|
async test "a definition registered while the engine waits is not acted on by what was going on" {
  let cells : Array[(String, String, String)] = []
  for
    case in [
      (
        "capabilities",
        ArmWhen::Capabilities,
        "own 0, the other applied pending",
      ),
      ("deleted tasks", TasksDeleted, "own 0, the other applied pending"),
      ("setup", Setup, "own 1, the other no table"),
      ("host deleted", HostDeleted, "own 1, the other applied pending"),
    ] {
    let (name, when, expected) = case
    css_on_both("arm", async fn(driver) {
      let on = if driver.dialect() is Sqlite { "sqlite, " } else { "pg, " }
      cells.push(
        (on + name, arm_run(driver, when), "came 1, accepted; " + expected),
      )
    })
  }
  assert_eq(htc_differing(cells), "")
}
