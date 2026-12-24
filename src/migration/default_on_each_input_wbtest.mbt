// A property with a default that a migration adds to a merged entity gives the rows that are there
// its default when it is on each input. On `common_properties` alone it does not (OOS-156).

///|
fn dei_schema(
  added : Bool,
  nullable~ : Bool,
  common~ : Bool,
) -> @core.Schema raise Error {
  let text = @core.Property::string("a", nullable=true)
  let level = @core.Property::string(
    "level",
    nullable~,
    default_value=Some(@core.DefaultValueSpec::literal("low")),
  )
  let own = if added { [text, level] } else { [text] }
  let shared = if added && common { [text, level] } else { [text] }
  @core.Schema::compile([
    @core.SchemaModule::new("dei", entities=[
      @core.Entity::new("One", properties=own),
      @core.Entity::new("Two", properties=own),
      @core.Entity::merged(
        "Any",
        input_entities=["One", "Two"],
        common_properties=shared,
      ),
    ]),
  ])
}

///|
async fn dei_check(
  run : async (async (&@driver.DatabaseDriver) -> Unit) -> Unit,
) -> Unit {
  for nullable in [true, false] {
    for common in [true, false] {
      run(async fn(driver) {
        let controller = (added : Bool) => {
          @computations.new_controller(
            dei_schema(added, nullable~, common~),
            driver,
          )
        }
        let create = async fn(ctrl : @runtime.Controller) {
          for name in ["One", "Two"] {
            let _ = ctrl
              .test_writer(@test_support.TestCap::mint())
              .create_fact(name, Map([("a", Text("x"))]))
          }
        }
        let old = controller(false)
        let _ = MigrationEngine::new().setup(
          old,
          options=SetupMigrationOptions::install(),
        )
        create(old)
        let next = controller(true)
        upk_migrate(next)
        create(next)
        for name in ["One", "Two", "Any"] {
          let levels = next.find_records(name).map(row => row.get("level"))
          let low : @driver.SqlValue? = Some(Text("low"))
          assert_eq(
            (name, nullable, common, levels),
            (
              name,
              nullable,
              common,
              Array::make(if name == "Any" { 4 } else { 2 }, low),
            ),
          )
        }
      })
    }
  }
}

///|
async test "a default on each input of a merged entity is for the rows that are there (SQLite)" {
  dei_check(async fn(run) {
    let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
    run(driver)
    driver.close()
  })
}

///|
async test "a default on each input of a merged entity is for the rows that are there (PostgreSQL)" {
  dei_check(async fn(run) {
    @driver.with_isolated_pg_db("default_on_inputs", async fn(driver) {
      run(driver)
    })
  })
}
