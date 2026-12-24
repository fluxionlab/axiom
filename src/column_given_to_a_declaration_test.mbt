// A column the application wrote is given to a declaration by a new version of the schema.
// Actions may not write it from then on, so rows are made without a value for it, and the
// table a migration leaves takes them as the table of a new database does.
//
// Runs on SQLite and on PostgreSQL.

///|
/// `Job.fence` is never null as declared. `owner` says what writes it: `actions`, the attempts of
/// a process, or the patch of a trigger.
fn cgd_schema(owner : String) -> @core.Schema raise @core.SchemaError {
  @core.Schema::compile([
    @core.SchemaModule::new(
      "cgd",
      entities=[
        @core.Entity::new("Job", properties=[
          @core.Property::string("name"),
          @core.Property::timestamp("due", nullable=true),
          @core.Property::int("fence", nullable=false),
        ]),
      ],
      external_processes=if owner == "process" {
        [
          @core.ExternalProcessSpec::new(
            name="attempts",
            host_entity="Job",
            attempt_fence_property="fence",
            outbox_topic="attempts",
          ),
        ]
      } else {
        []
      },
      scheduled_triggers=if owner == "trigger" {
        [
          @core.ScheduledTriggerSpec::new(
            name="renews",
            host_entity="Job",
            due_at_property="due",
            on_due_patches=[
              @core.FieldPatchSpec::new(
                property="fence",
                expr=@core.FieldPatchExpr::IncrementInt(field="fence", delta=1L),
              ),
            ],
          ),
        ]
      } else {
        []
      },
    ),
  ])
}

///|
fn cgd_controller(
  driver : &@driver.DatabaseDriver,
  owner : String,
) -> @runtime.Controller raise Error {
  @runtime.Controller::new(cgd_schema(owner), driver)
}

///|
/// Makes a Job without a fence: `made`, or that the column refused it.
async fn cgd_make(ctrl : @runtime.Controller) -> String {
  try {
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact("Job", Map([("name", @driver.SqlValue::Text("later"))]))
    "made"
  } catch {
    @runtime.RuntimeError::Storage(
      @storage.StorageError::Driver(NotNullViolation(..)),
    ) => "refused: null"
    err => @debug.to_string(err)
  }
}

///|
/// What becomes of a Job without a fence where `Job` was made for `before` and migrated to
/// `after`, or made for `after` where there is no `before`.
async fn cgd_after(
  driver : &@driver.DatabaseDriver,
  before : String?,
  after : String,
) -> String raise Error {
  let engine = @migration.MigrationEngine::new()
  let install = @migration.SetupMigrationOptions::install()
  guard before is Some(before) else {
    let ctrl = cgd_controller(driver, after)
    let _ = engine.setup(ctrl, options=install)
    return cgd_make(ctrl)
  }
  let old = cgd_controller(driver, before)
  let _ = engine.setup(old, options=install)
  let new = cgd_controller(driver, after)
  let diff = engine.generate_migration_diff(new)
  // Code of the version before takes the column to be as null as it was.
  let told = diff.compatibility.reasons
    .iter()
    .any(reason => {
      reason.contains("nullability changed") && reason.contains("\"fence\"")
    })
  let _ = engine.migrate(
    new,
    options=@migration.MigrationOptions::new(
      approved_diff=Some(@migration.approve_migration_diff(diff, [])),
    ),
  )
  let made = cgd_make(new)
  if told == ((before == "actions") != (after == "actions")) {
    made
  } else {
    "\{made}; the change of nullability is told: \{told}"
  }
}

///|
let cgd_cases : Array[(String?, String, String)] = [
  (None, "actions", "refused: null"),
  (None, "process", "made"),
  (None, "trigger", "made"),
  (Some("actions"), "process", "made"),
  (Some("actions"), "trigger", "made"),
  (Some("process"), "trigger", "made"),
  (Some("process"), "actions", "refused: null"),
  (Some("trigger"), "actions", "refused: null"),
]

///|
async test "a column given to a declaration, or taken back, is as null as in a new database (sqlite)" {
  let wrong = []
  for item in cgd_cases {
    let (before, after, wanted) = item
    let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
    let got = cgd_after(driver, before, after)
    if got != wanted {
      wrong.push("\{before.unwrap_or("new")} to \{after}: \{got}")
    }
    driver.close()
  }
  assert_true(wrong.is_empty(), msg="\n" + wrong.join("\n"))
}

///|
async test "a column given to a declaration, or taken back, is as null as in a new database (pg)" {
  let wrong = []
  for item in cgd_cases {
    let (before, after, wanted) = item
    let _ : Unit = @driver.with_isolated_pg_db("cgd", max_connections=4, async fn(
      driver,
    ) {
      let got = cgd_after(driver, before, after)
      if got != wanted {
        wrong.push("\{before.unwrap_or("new")} to \{after}: \{got}")
      }
    })
  }
  assert_true(wrong.is_empty(), msg="\n" + wrong.join("\n"))
}
