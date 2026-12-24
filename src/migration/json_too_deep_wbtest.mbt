// JSON a database has from before there was a limit, in rows a migration makes
// others of. What is made of it is a new row, which cannot be looked up: the
// error has to tell the one that is there.

///|
/// `Copy` has the document of each `Src`, made by the one kind of computation or
/// the other; another `version` has it made again.
fn jdm_controller(
  driver : &@driver.DatabaseDriver,
  keyed : Bool,
  version : String,
) -> @runtime.Controller raise Error {
  let properties = () => {
    [
      @core.Property::string("name", nullable=true),
      @core.Property::json("doc", nullable=true),
    ]
  }
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "jdm",
      entities=[
        @core.Entity::new("Src", properties=properties()),
        @core.Entity::new("Copy", properties=properties()),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("copy"),
          target=Entity("Copy"),
          version=Some(version),
          spec=if keyed {
            KeyedProjection(
              @core.KeyedProjectionSpec::single_source(
                record_name="Src",
                key_properties=["name"],
                callback_name="copy",
              ),
            )
          } else {
            Transform(
              @core.TransformSpec::new(
                track=DataTrack(record_name="Src", attribute_query=[
                  "name", "doc",
                ]),
                callback_name="copy",
              ),
            )
          },
        ),
      ],
    ),
  ])
  let copy = fn(src : @storage.Record) {
    let fields : Map[String, @driver.SqlValue] = Map([])
    for name in ["name", "doc"] {
      if src.get(name) is Some(value) && !value.is_null() {
        fields[name] = value
      }
    }
    [@computations.TransformRowOutput::entity(fields)]
  }
  let callbacks = @computations.ComputationCallbacks::new()
  callbacks.register_transform_data("copy", (_ctx, src) => copy(src))
  callbacks.register_keyed_projection("copy", (_ctx, _alias, src, _deps) => {
    copy(src)
  })
  @runtime.Controller::new(
    schema,
    driver,
    registry=@computations.builtin_computation_registry(
      schema,
      callbacks=Some(callbacks),
    ),
  )
}

///|
async test "too deep: a migration that makes rows of it again tells which row it is in" {
  for keyed in [false, true] {
    for batch_size in [None, Some(2)] {
      iskm_on_both("jdm_again", async fn(driver) {
        let before = jdm_controller(driver, keyed, "1")
        let engine = MigrationEngine::new()
        let _ = engine.setup(before, options=SetupMigrationOptions::install())
        let w = before.test_writer(@test_support.TestCap::mint())
        for id in ["s1", "s2", "s3"] {
          ignore(
            w.create_fact("Src", Map([("id", Text(id)), ("name", Text(id))])),
          )
        }
        let plant = async fn(depth : Int32) raise Error {
          let doc = "[".repeat(depth) + "]".repeat(depth)
          ignore(
            driver.execute(
              "UPDATE \"Src\" SET \"doc\" = '\{doc}' WHERE \"id\" = 's2'",
              [],
            ),
          )
        }
        let copies = async fn() raise Error {
          let rows = before
            .find_records("Copy")
            .map(row => {
              let id = row.id().unwrap_or("")
              let has = row.get("doc") is Some(Text(_))
              "\{id} \{has}"
            })
          rows.sort()
          rows
        }
        let there = copies()
        assert_eq(there.length(), 3)
        plant(257)
        let after = jdm_controller(driver, keyed, "2")
        let told = crp_migrate(engine, after, batch_size?)
        let what = "keyed \{keyed}, batches \{batch_size is Some(_)}: \{told}"
        assert_true(
          told.contains("it is made of the row 's2' of 'Src'"),
          msg=what,
        )
        if batch_size is None {
          assert_eq(copies(), there)
        }
        plant(256)
        let told = crp_migrate(engine, after, batch_size?)
        let what = "keyed \{keyed}, batches \{batch_size is Some(_)}: \{told}"
        assert_eq(told, "ok", msg=what)
        let now = copies()
        assert_eq(now.length(), 3)
        assert_eq(now.filter(row => row.has_suffix("true")).length(), 1)
      })
    }
  }
}
