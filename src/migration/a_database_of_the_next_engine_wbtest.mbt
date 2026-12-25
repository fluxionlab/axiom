// A database is worked on by one engine. The one that comes after this one makes `_Engine_` first, and
// where that is there, this one writes nothing. On PostgreSQL that goes for the own schema.

///|
/// All tables and other things with a name that `driver` has in its own schema, and the rows.
async fn dne_all(driver : &@driver.DatabaseDriver) -> Array[String] raise Error {
  if driver.dialect() is Postgres {
    return ais_catalog(driver, "public", rows=true)
  }
  let lines = []
  for
    row in driver.query(
      "SELECT type, name, sql FROM sqlite_master ORDER BY name",
      [],
    ) {
    lines.push(@debug.to_string(row))
    if (row.get_at(0), row.get_at(1)) is (Some(Text("table")), Some(Text(name))) {
      for row in driver.query("SELECT * FROM \"\{name}\"", []) {
        lines.push("row of \{name} \{@debug.to_string(row)}")
      }
    }
  }
  lines
}

///|
/// What each way to begin on the database of `app` says.
async fn dne_ways(app : AisApp) -> Array[(String, String)] raise Error {
  let said = []
  for
    how in [
      "attach", "install", "attach by the engine", "install by the engine", "attach by the hook",
    ] {
    said.push((how, tmo_set_up(tmo_controller(app, full=true), how)))
  }
  let next = () => tmo_controller(app, full=true, tag=true)
  let told = async fn(body : async () -> Unit raise Error) -> String {
    try {
      body()
      "done"
    } catch {
      MigrationError::Storage(Unsupported(message)) => message
      err => @debug.to_string(err)
    }
  }
  said.push(
    (
      "setup",
      told(async fn() {
        next().setup() catch {
          @runtime.RuntimeError::Storage(err) =>
            raise MigrationError::Storage(err)
          err => raise err
        }
      }),
    ),
  )
  said.push(
    (
      "baseline",
      told(async fn() {
        ignore(MigrationEngine::new().create_migration_baseline(next()))
      }),
    ),
  )
  said.push(
    (
      "migrate",
      told(async fn() { ignore(MigrationEngine::new().migrate(next())) }),
    ),
  )
  said.push(
    (
      "migrate, to look only",
      told(async fn() {
        ignore(
          MigrationEngine::new().migrate(
            next(),
            options=MigrationOptions::new(dry_run=true),
          ),
        )
      }),
    ),
  )
  said.push(
    (
      "compare",
      told(async fn() {
        ignore(MigrationEngine::new().generate_migration_diff(next()))
      }),
    ),
  )
  said.push(
    (
      "validate",
      told(async fn() {
        ignore(MigrationEngine::new().validate_approved_diff(next(), None))
      }),
    ),
  )
  said
}

///|
async test "a database of the next engine: nothing is written, whichever way this one begins" {
  for own in [false, true] {
    iskm_on_both("dne_ways", async fn(driver) {
      let app = AisApp::{
        driver,
        schema: "public",
        store: @storage.InMemoryBlobStore::new(),
      }
      if own {
        tmo_neighbour(app)
      }
      let run = async fn(sql : String) { ignore(driver.execute(sql, [])) }
      run("CREATE TABLE \"_Engine_\" (\"name\" TEXT)")
      run("INSERT INTO \"_Engine_\" VALUES ('next')")
      let was = dne_all(driver)
      for way in dne_ways(app) {
        let (how, said) = way
        assert_true(
          said.contains("is of the engine that comes after this one"),
          msg="tables of this one \{own}, \{how}: \{said}",
        )
        assert_eq(
          "\{how}: \{frt_difference(was, dne_all(driver))}",
          "\{how}: the same",
        )
      }
      // Without it the database is as good as before.
      run("DROP TABLE \"_Engine_\"")
      let how = if own {
        "attach by the engine"
      } else {
        "install by the engine"
      }
      assert_eq(tmo_set_up(tmo_controller(app, full=true), how), "done")
      // Another thing of that name is not the table.
      for
        made in [
          ("VIEW", "CREATE VIEW \"_Engine_\" AS SELECT 1 AS \"one\""),
          ("INDEX", "CREATE INDEX \"_Engine_\" ON \"Doc\" (\"name\")"),
        ] {
        run(made.1)
        assert_eq(
          (
            made.0,
            tmo_set_up(tmo_controller(app, full=true), "attach by the engine"),
          ),
          (made.0, "done"),
        )
        run("DROP \{made.0} \"_Engine_\"")
      }
    })
  }
}

///|
async test "a database of the next engine: in another schema it is no matter (PostgreSQL)" {
  ais_applications(
    "dne_beside",
    [("app", "app,public"), ("public", "public")],
    async fn(admin, apps) {
      ignore(admin.execute("CREATE TABLE \"_Engine_\" (\"name\" TEXT)", []))
      let app = apps[0]
      let was = ais_catalog(admin, "public", rows=true)
      for how in ["install by the engine", "attach by the engine", "attach"] {
        assert_eq(tmo_set_up(tmo_controller(app, full=true), how), "done")
      }
      assert_eq(
        between_migrate(tmo_controller(app, full=true, tag=true)),
        "accepted",
      )
      assert_eq(
        frt_difference(was, ais_catalog(admin, "public", rows=true)),
        "the same",
      )
    },
  )
}
