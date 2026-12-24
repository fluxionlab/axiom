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
  @computations.new_controller(cgd_schema(owner), driver)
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

///|
/// What a migration from `before` to `after` does with the Job there is: one with the fence 5
/// where actions write it, one without where a declaration does.
async fn cgd_row_after(
  driver : &@driver.DatabaseDriver,
  before : String,
  after : String,
) -> String raise Error {
  let engine = @migration.MigrationEngine::new()
  let old = cgd_controller(driver, before)
  let _ = engine.setup(old, options=@migration.SetupMigrationOptions::install())
  let row : Map[String, @driver.SqlValue] = Map([
    ("name", @driver.SqlValue::Text("there")),
  ])
  if before == "actions" {
    row.set("fence", @driver.SqlValue::Int(5L))
  }
  let _ = old.test_writer(@test_support.TestCap::mint()).create_fact("Job", row)
  let new = cgd_controller(driver, after)
  let diff = engine.generate_migration_diff(new)
  let answer = try {
    let _ = engine.migrate(
      new,
      options=@migration.MigrationOptions::new(
        approved_diff=Some(@migration.approve_migration_diff(diff, [])),
      ),
    )
    "migrated"
  } catch {
    @migration.MigrationError::Driver(NotNullViolation(column~, message~)) =>
      "refused for \{column.unwrap_or("no column")}: \{message}"
    err => @debug.to_string(err)
  }
  let fences = driver
    .query("SELECT fence FROM \"Job\"", [])
    .map(found => {
      match found.get("fence") {
        Some(Int(n)) => n.to_string()
        Some(Null) => "null"
        _ => "something else"
      }
    })
  "\{answer}; fence \{fences.join(", ")}"
}

///|
let cgd_null_kept_out = "refused for fence: Cannot tighten column 'Job.fence' to NOT NULL: 1 existing row(s) contain NULL; fence null"

///|
let cgd_row_cases : Array[(String, String, String)] = [
  ("actions", "process", "migrated; fence 5"),
  ("actions", "trigger", "migrated; fence 5"),
  ("process", "trigger", "migrated; fence null"),
  ("process", "actions", cgd_null_kept_out),
  ("trigger", "actions", cgd_null_kept_out),
]

///|
async test "the rows there are keep their value, and one without stops its column from being taken back (sqlite)" {
  let wrong = []
  for item in cgd_row_cases {
    let (before, after, wanted) = item
    let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
    let got = cgd_row_after(driver, before, after)
    if got != wanted {
      wrong.push("\{before} to \{after}: \{got}")
    }
    driver.close()
  }
  assert_true(wrong.is_empty(), msg="\n" + wrong.join("\n"))
}

///|
async test "the rows there are keep their value, and one without stops its column from being taken back (pg)" {
  let wrong = []
  for item in cgd_row_cases {
    let (before, after, wanted) = item
    let _ : Unit = @driver.with_isolated_pg_db("cgd", max_connections=4, async fn(
      driver,
    ) {
      let got = cgd_row_after(driver, before, after)
      if got != wanted {
        wrong.push("\{before} to \{after}: \{got}")
      }
    })
  }
  assert_true(wrong.is_empty(), msg="\n" + wrong.join("\n"))
}
