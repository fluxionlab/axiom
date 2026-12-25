///|
/// `B` has a column of its own if `more`. The dictionary's value is written by the initialization,
/// which fails if `fails`.
fn ins_controller(
  driver : &@driver.DatabaseDriver,
  more~ : Bool = false,
  fails~ : Bool = false,
) -> @runtime.Controller raise Error {
  let text = (name : String) => @core.Property::string(name, nullable=true)
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "ins",
      entities=[
        @core.Entity::new("Item", properties=[text("label")], constraints=[
          @core.UniqueConstraint::new("by_label", ["label"]),
        ]),
        @core.Entity::new(
          "B",
          properties=if more {
            [text("label"), text("more")]
          } else {
            [text("label")]
          },
        ),
      ],
      relations=[
        @core.Relation::new(
          name=Some("Pair"),
          source="Item",
          source_property="bs",
          target="B",
          target_property="items",
          cardinality=ManyToMany,
        ),
      ],
      dictionaries=[@core.RealDictionary::new("started", Int)],
    ),
  ])
  let ctrl = @computations.new_controller(schema, driver)
  let handle : FailingInitHandle = {
    comp_id: "global:started",
    global_key: "started",
    should_fail: fails,
  }
  ctrl.register_computation(@kernel.Cap::mint(), handle)
  ctrl
}

///|
/// Installs by the engine, or by the controller with the engine's hook on it.
async fn ins_install(
  ctrl : @runtime.Controller,
  by_controller : Bool,
) -> String {
  try {
    if by_controller {
      ctrl.register_setup_hook(MigrationEngine::new().as_setup_hook())
      ctrl.setup_with_mode(Install)
    } else {
      let _ = MigrationEngine::new().setup(
        ctrl,
        options=SetupMigrationOptions::install(),
      )
    }
    "installed"
  } catch {
    err => @debug.to_string(err)
  }
}

///|
/// What the database is made of, and the rows of `Item` if there is one.
async fn ins_all(driver : &@driver.DatabaseDriver) -> Array[String] raise Error {
  let kinds = live_object_kinds(driver.dialect(), (sql, params) => {
    driver.query(sql, params)
  })
  let out = kinds.values().map(kind => "\{kind.1} \{kind.0}").to_array()
  out.sort()
  if kinds.get("item") is Some((name, "table")) {
    for row in driver.query("SELECT * FROM \"\{name}\"", []) {
      out.push(@debug.to_string(row))
    }
  }
  out
}

///|
async test "an installation does not take a table that somebody else has made" {
  let taken : Array[(String, Array[String])] = [
    (
      "table 'Item'",
      [
        "CREATE TABLE \"Item\" (\"id\" TEXT PRIMARY KEY, \"label\" TEXT)", "INSERT INTO \"Item\" (\"id\", \"label\") VALUES ('theirs', 'x')",
      ],
    ),
    ("table 'item'", ["CREATE TABLE \"item\" (\"id\" TEXT PRIMARY KEY)"]),
    (
      "view 'Item'",
      [
        "CREATE TABLE \"other\" (\"id\" TEXT PRIMARY KEY)", "CREATE VIEW \"Item\" AS SELECT * FROM \"other\"",
      ],
    ),
    (
      "index 'Item'",
      [
        "CREATE TABLE \"other\" (\"id\" TEXT PRIMARY KEY)", "CREATE INDEX \"Item\" ON \"other\" (\"id\")",
      ],
    ),
    (
      "table 'rel_Pair'",
      ["CREATE TABLE \"rel_Pair\" (\"id\" TEXT PRIMARY KEY)"],
    ),
    (
      "table '_RealDictionary_'",
      ["CREATE TABLE \"_RealDictionary_\" (\"key\" TEXT PRIMARY KEY)"],
    ),
  ]
  for i, each in taken {
    for by_controller in [false, true] {
      let (what, statements) = each
      iskm_on_both("ins_taken\{i}", async fn(driver) {
        for statement in statements {
          let _ = driver.execute(statement, [])
        }
        let before = ins_all(driver)
        let refused = ins_install(ins_controller(driver), by_controller)
        assert_true(
          refused.contains("already has the \{what}"),
          msg="\{what}: \{refused}",
        )
        assert_true(refused.contains("create_migration_baseline"), msg=refused)
        assert_eq((what, ins_all(driver)), (what, before))
      })
    }
  }
}

///|
async test "an installation beside tables of other names is made" {
  iskm_on_both("ins_beside", async fn(driver) {
    let _ = driver.execute("CREATE TABLE \"other\" (\"id\" TEXT PRIMARY KEY)", [])
    assert_eq(ins_install(ins_controller(driver), false), "installed")
  })
}

///|
async test "an index of somebody else's with the name of a constraint is told, not taken for it" {
  for by_controller in [false, true] {
    iskm_on_both("ins_index", async fn(driver) {
      let name = @storage.managed_unique_index_name("Item", "by_label", [
        "label",
      ])
      let _ = driver.execute(
        "CREATE TABLE \"other\" (\"id\" TEXT PRIMARY KEY)",
        [],
      )
      let _ = driver.execute("CREATE INDEX \"\{name}\" ON \"other\" (\"id\")", [])
      let refused = ins_install(ins_controller(driver), by_controller)
      assert_true(refused.contains(name), msg=refused)
      assert_true(load_migration_manifest(driver) is None)
      let _ = driver.execute("DROP INDEX \"\{name}\"", [])
      assert_eq(ins_install(ins_controller(driver), by_controller), "installed")
    })
  }
}

///|
/// Stops an installation after each of its statements, and installs again.
async fn ins_interrupted(
  name : String,
  by_controller~ : Bool,
) -> Unit raise Error {
  iskm_on_both(name, async fn(inner) {
    let faulty = FaultInjectingDriver::wrap(
      inner,
      fail_on_call=0,
      fail_after_execute=true,
      hard_kill_after_trigger=true,
    )
    let mut call = 1
    let mut whole : Array[String]? = None
    while true {
      reset_driver_tables(inner)
      faulty.arm(call)
      let stopped = ins_install(ins_controller(faulty), by_controller)
      let done = faulty.triggered_at() is None
      faulty.disarm()
      assert_eq((call, stopped == "installed"), (call, done))
      assert_eq(
        (call, ins_install(ins_controller(inner), by_controller)),
        (call, "installed"),
      )
      let made = ins_all(inner)
      match whole {
        None => whole = Some(made)
        Some(whole) => assert_eq((call, made), (call, whole))
      }
      assert_eq(
        ins_controller(inner).get_global_value("started"),
        Some(Int(42L)),
      )
      assert_eq(
        inner.query("SELECT * FROM \"_MigrationOpLog_\"", []).length(),
        0,
      )
      if done {
        break
      }
      call += 1
    }
  })
}

///|
async test "an installation interrupted anywhere is gone on with (engine)" {
  ins_interrupted("ins_stop_e", by_controller=false)
}

///|
async test "an installation interrupted anywhere is gone on with (controller)" {
  ins_interrupted("ins_stop_c", by_controller=true)
}

///|
async test "an installation that failed is gone on with by the model it began for" {
  for by_controller in [false, true] {
    iskm_on_both("ins_failed", async fn(driver) {
      let failed = ins_install(
        ins_controller(driver, fails=true),
        by_controller,
      )
      assert_true(failed != "installed")
      let half = ins_all(driver)
      let other = ins_install(ins_controller(driver, more=true), by_controller)
      assert_true(
        other.contains("An installation of a model with other tables"),
        msg=other,
      )
      // The tables are all there, the value the dictionary begins with is not.
      let baseline = try {
        let _ = MigrationEngine::new().create_migration_baseline(
          ins_controller(driver),
        )
        "recorded"
      } catch {
        err => @debug.to_string(err)
      }
      assert_true(baseline.contains("InstallFailed"), msg=baseline)
      assert_eq(ins_all(driver), half)
      assert_eq(ins_install(ins_controller(driver), by_controller), "installed")
    })
  }
}

///|
async test "an installation that finds the manifest of another begins nothing" {
  iskm_on_both("ins_meanwhile", async fn(driver) {
    let ctrl = ins_controller(driver)
    assert_eq(ins_install(ctrl, false), "installed")
    let there = ins_all(driver)
    assert_false(
      begin_installation(
        ctrl.storage(@kernel.Cap::mint()),
        driver,
        MigrationEngine::new().build_manifest(ctrl.schema),
        1L,
      ),
    )
    assert_eq(ins_all(driver), there)
    assert_eq(ins_install(ins_controller(driver), false), "installed")
  })
}
