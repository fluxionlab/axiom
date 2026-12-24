///|
/// A database refuses text with half a surrogate pair, and PostgreSQL a NUL.
/// Why a run failed is told by an application's error, which may have either: a
/// run whose failure is not recorded stays `Running`, and is resumed.
async test "a migration's failure told with half a surrogate pair or a NUL is recorded" {
  let half = StringBuilder()
  half.write_string("no such row\u{0} ")
  half.write_char((0xD83D).unsafe_to_char())
  let check = async fn(driver : &@driver.DatabaseDriver) {
    let run = begin_or_resume_migration_run(driver, "target", "diff", 1L)
    finish_migration_run(
      driver,
      run.id,
      Failed,
      2L,
      error_message=Some(half.to_string()),
    )
    let recorded = load_latest_migration_run(driver).unwrap()
    assert_eq(recorded.status, Failed)
    assert_eq(recorded.error_message, Some("no such row\u{FFFD} \u{FFFD}"))
  }
  check(@driver.SqliteDriver::open_memory())
  @driver.with_isolated_pg_db("migration_half_pair", async fn(pg) { check(pg) })
}

///|
/// A default generator raises what it likes, also an error of a lower layer.
async test "an error a migration ends with has no half of a surrogate pair" {
  let half = StringBuilder()
  half.write_string("no such row \"")
  half.write_char((0xDE00).unsafe_to_char())
  let told = half.to_string()
  let schema = fn(later : Bool) raise {
    let properties = [@core.Property::string("name")]
    if later {
      properties.push(
        @core.Property::string(
          "code",
          default_value=Some(@core.DefaultValueSpec::NamedGenerator("code")),
        ),
      )
    }
    @core.Schema::compile([
      @core.SchemaModule::new("m", entities=[
        @core.Entity::new("Job", properties~),
      ]),
    ])
  }
  let errors : Array[MigrationError] = [
    InvalidSetupOptions(message=told),
    InvalidPersistedState(
      data_context=told,
      host_id=told,
      persisted_state=told,
      allowed_states=[told],
      message=told,
    ),
    Storage(InvalidQuery(told)),
    Storage(Driver(QueryFailed(sqlstate=None, message=told))),
    Runtime(ActionFailed(interaction=told, message=told)),
    Driver(ConnectionFailed(told)),
  ]
  for error in errors {
    iskm_on_both("migration_half_error", async fn(driver) {
      let earlier = @runtime.Controller::new(schema(false), driver)
      let engine = MigrationEngine::new()
      ignore(engine.setup(earlier, options=SetupMigrationOptions::install()))
      ignore(
        driver.execute(
          "INSERT INTO \"Job\" (\"id\", \"name\") VALUES ('x', 'a')",
          [],
        ),
      )
      let later = @runtime.Controller::new(schema(true), driver)
      let diff = engine.generate_migration_diff(later)
      let approved = approve_migration_diff(
        diff,
        exec_test_build_decisions(diff),
      )
      let raises : DefaultGeneratorFn = (_, _, _, _) => raise error
      let options = MigrationOptions::new(
        approved_diff=Some(approved),
        handlers=MigrationHandlers::new(
          default_generators=Map([("code", raises)]),
        ),
      )
      let raised = try {
        ignore(engine.migrate(later, options~))
        "done"
      } catch {
        err => @debug.to_string(err)
      }
      assert_true(raised.contains("no such row"))
      // Without the text: on native a line written with a half is lost.
      assert_false(@text.has_half_pair(raised))
      let run = load_latest_migration_run(driver).unwrap()
      assert_eq(run.status, Failed)
      assert_true(run.error_message.unwrap().contains("no such row"))
    })
  }
}
