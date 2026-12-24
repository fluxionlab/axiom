// The steps of the upgrade notes (section 7.1) that take a column back from a declaration and have
// it NOT NULL again, where rows have no value in it.

///|
fn nna_schema(owned : Bool, nullable : Bool) -> @core.Schema raise Error {
  @core.Schema::compile([
    @core.SchemaModule::new(
      "nna",
      entities=[
        @core.Entity::new("Job", properties=[
          @core.Property::string("name"),
          @core.Property::int("fence", nullable~),
        ]),
      ],
      external_processes=if owned {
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
    ),
  ])
}

///|
async fn nna_migrate(
  db : &@driver.DatabaseDriver,
  owned~ : Bool,
  nullable~ : Bool,
) -> MigrationError? raise Error {
  let engine = MigrationEngine::new()
  let ctrl = @computations.new_controller(nna_schema(owned, nullable), db)
  try {
    let diff = engine.generate_migration_diff(ctrl)
    let approved = approve_migration_diff(diff, [])
    let _ = engine.migrate(
      ctrl,
      options=MigrationOptions::new(approved_diff=Some(approved)),
    )
    None
  } catch {
    MigrationError::Runtime(_) as err => raise err
    err => Some(err)
  }
}

///|
async test "NOT NULL again: a column goes back to actions by the steps of the upgrade notes" {
  iskm_on_both("nna", async fn(db) {
    let make = async fn(owned : Bool, nullable : Bool, name : String) {
      let ctrl = @computations.new_controller(nna_schema(owned, nullable), db)
      let _ = ctrl
        .test_writer(@test_support.TestCap::mint())
        .create_fact("Job", Map([("name", Text(name))]))
    }
    let first = @computations.new_controller(nna_schema(true, false), db)
    let _ = MigrationEngine::new().setup(
      first,
      options=SetupMigrationOptions::install(),
    )
    // A row of another program, which has no attempt yet.
    make(true, false, "a")
    let _ = db.execute("UPDATE \"Job\" SET \"fence\" = NULL", [])
    let refused = nna_migrate(db, owned=false, nullable=false)
    assert_true(
      @debug.to_string(refused).contains("NotNullViolation"),
      msg=@debug.to_string(refused),
    )
    // The migration that was refused is still under way, and is given up first.
    guard nna_migrate(db, owned=false, nullable=true)
      is Some(MigrationRunConflict(active_run_id~, ..)) else {
      fail("no MigrationRunConflict")
    }
    assert_true(discard_unfinished_migration_run(db, active_run_id))
    assert_eq(
      @debug.to_string(nna_migrate(db, owned=false, nullable=true)),
      "None",
    )
    let ctrl = @computations.new_controller(nna_schema(false, true), db)
    let filled = ctrl
      .test_writer(@test_support.TestCap::mint())
      .update_fact("Job", IsNull("fence"), Map([("fence", Int(0L))]))
    assert_eq(filled.length(), 1)
    assert_eq(
      @debug.to_string(nna_migrate(db, owned=false, nullable=false)),
      "None",
    )
    let said = try {
      make(false, false, "b")
      "taken"
    } catch {
      err => @debug.to_string(err)
    }
    assert_true(said.contains("NotNull"), msg=said)
    let rows = db.query("SELECT \"fence\" FROM \"Job\"", [])
    assert_eq(rows.map(r => r.get("fence")), [Some(Int(0L))])
  })
}
