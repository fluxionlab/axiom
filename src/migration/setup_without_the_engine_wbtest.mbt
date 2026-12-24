///|
fn swe_schema(more : Bool) -> @core.Schema raise @core.SchemaError {
  let text = (name : String) => @core.Property::string(name, nullable=true)
  @core.Schema::compile([
    @core.SchemaModule::new(
      "swe",
      entities=[
        @core.Entity::new(
          "Item",
          properties=if more {
            [text("label"), text("more")]
          } else {
            [text("label")]
          },
        ),
        ..if more {
          [@core.Entity::new("New", properties=[text("label")])]
        } else {
          []
        },
      ],
      dictionaries=[
        @core.RealDictionary::new(
          "items",
          Int,
          computation=Some(Count(@core.CountSpec::new(record_name="Item"))),
        ),
      ],
    ),
  ])
}

///|
/// Lets everything be, and does not look at a manifest.
priv struct SweHook {
  skips : Bool
}

///|
impl @runtime.SetupAcceptanceHook for SweHook with fn before_setup(
  self,
  _schema,
  _storage,
  _driver,
  _mode,
) {
  if self.skips {
    SkipInit
  } else {
    Proceed
  }
}

///|
impl @runtime.SetupAcceptanceHook for SweHook with fn after_setup(
  _self,
  _schema,
  _storage,
  _driver,
  _mode,
) {

}

///|
/// How a start goes that no engine takes part in.
async fn swe_setup(
  driver : &@driver.DatabaseDriver,
  more : Bool,
  mode : @runtime.SetupMode,
  hook : SweHook?,
) -> String raise Error {
  let schema = swe_schema(more)
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    registry=@computations.builtin_computation_registry(schema),
  )
  if hook is Some(hook) {
    ctrl.register_setup_hook(hook)
  }
  try {
    ctrl.setup_with_mode(mode)
    "set up"
  } catch {
    @runtime.RuntimeError::ManifestMismatch(
      declared_model_hash~,
      database_model_hash~,
      message~,
    ) => {
      assert_eq(
        declared_model_hash,
        build_migration_manifest(schema).model_hash,
      )
      assert_eq(
        Some(database_model_hash),
        load_migration_manifest(driver).map(m => m.model_hash),
      )
      assert_true(message.contains("MigrationEngine"), msg=message)
      "another model"
    }
    err => @debug.to_string(err)
  }
}

///|
/// Everything in the database: what it is made of, and the rows of its tables.
async fn swe_all(driver : &@driver.DatabaseDriver) -> Array[String] raise Error {
  let kinds = live_object_kinds(driver.dialect(), (sql, params) => {
    driver.query(sql, params)
  })
  let out = []
  for each in kinds.values() {
    let (name, kind) = each
    out.push("\{kind} \{name}")
    if kind == "table" && !name.has_prefix("sqlite_") {
      for row in driver.query("SELECT * FROM \"\{name}\"", []) {
        out.push("\{name}: \{@debug.to_string(row)}")
      }
    }
  }
  out.sort()
  out
}

///|
async fn swe_install(
  driver : &@driver.DatabaseDriver,
  engine : MigrationEngine,
) -> @runtime.Controller raise Error {
  let schema = swe_schema(false)
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    registry=@computations.builtin_computation_registry(schema),
  )
  let _ = engine.setup(ctrl, options=SetupMigrationOptions::install())
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Item", Map([("label", Text("a"))]))
  ctrl
}

///|
let swe_modes : Array[@runtime.SetupMode] = [Default, Install, Attach]

///|
async test "a setup without the engine refuses a database of another model" {
  for mode in swe_modes {
    for hook in [None, Some({ skips: false, }), Some(SweHook::{ skips: true, })] {
      iskm_on_both("swe_other", async fn(driver) {
        let _ = swe_install(driver, MigrationEngine::new())
        // Told from a value that a computation made anew would put right.
        let _ = driver.execute(
          "UPDATE \"_RealDictionary_\" SET \"value_int\" = 7",
          [],
        )
        let there = swe_all(driver)
        assert_eq(swe_setup(driver, true, mode, hook), "another model")
        assert_eq(swe_all(driver), there)
        assert_eq(swe_setup(driver, false, mode, hook), "set up")
      })
    }
  }
}

///|
async test "a setup without the engine goes on where there is no manifest" {
  iskm_on_both("swe_none", async fn(driver) {
    assert_eq(swe_setup(driver, false, Default, None), "set up")
    assert_eq(swe_setup(driver, true, Default, None), "set up")
  })
}

///|
async test "function versions the engine has written are not the controller's" {
  iskm_on_both("swe_versions", async fn(driver) {
    let engine = MigrationEngine::new(
      function_versions=Map([("global:items", "2")]),
    )
    let ctrl = swe_install(driver, engine)
    assert_not_eq(
      engine.build_manifest(ctrl.schema).model_hash,
      build_migration_manifest(ctrl.schema).model_hash,
    )
    assert_eq(swe_setup(driver, false, Default, None), "another model")
    let hooked = @runtime.Controller::new(
      ctrl.schema,
      driver,
      registry=@computations.builtin_computation_registry(ctrl.schema),
    )
    hooked.register_setup_hook(engine.as_setup_hook())
    hooked.setup()
  })
}
