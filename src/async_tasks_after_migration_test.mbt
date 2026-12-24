// A task of an asynchronous computation asks for a value of that computation
// on its target. After a migration no other computation gets the answer.
//
// Every scenario runs on SQLite and on PostgreSQL.

///|
fn atm_config() -> @core.AsyncConfig {
  @core.AsyncConfig::new(
    orphan_policy=@core.OrphanTaskPolicy::DeleteOnHostDelete,
  )
}

///|
/// Each of `asynchronous` is an id and the column of `Host` it computes, or the
/// entry `g`.
fn atm_schema(
  asynchronous : Array[(String, String)],
  version? : String,
) -> @core.Schema raise @core.SchemaError {
  @core.Schema::compile([
    @core.SchemaModule::new(
      "atm",
      entities=[
        @core.Entity::new("Host", properties=[
          @core.Property::string("x", nullable=true),
          @core.Property::string("a", nullable=true),
          @core.Property::string("b", nullable=true),
        ]),
      ],
      dictionaries=[@core.RealDictionary::new("g", @core.ScalarType::String)],
      computation_bindings=asynchronous.map(c => {
        @core.ComputationBinding::new(
          id=Some(c.0),
          target=if c.1 == "g" { Global("g") } else { ctm_column("Host", c.1) },
          spec=Custom(
            @core.CustomComputationSpec::new(
              name="atm",
              data_deps=[
                @core.DataDepSpec::new("x", PropertyDep(property_path="Host.x")),
              ],
              attribute_query=["x"],
              async_config=Some(atm_config()),
            ),
          ),
          version~,
        )
      }),
    ),
  ])
}

///|
/// The computations of `asynchronous`; each gives as value the answer of the
/// task and, after it, its own id.
fn atm_controller(
  driver : &@driver.DatabaseDriver,
  asynchronous : Array[(String, String)],
  version? : String,
) -> (@runtime.Controller, @axiom.AsyncComputationEngine) raise Error {
  let schema = atm_schema(asynchronous, version?)
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    registry=@computations.builtin_computation_registry(schema),
  )
  let engine = @axiom.AsyncComputationEngine::new()
  for c in asynchronous {
    let (id, column) = c
    engine.register(
      @axiom.AsyncComputationDef::new(
        id,
        if column == "g" {
          Global("g")
        } else {
          Property(entity="Host", property=column)
        },
        config=atm_config(),
        data_dep_sources=["Host.x"],
        watched_properties=Map([("Host", ["x"])]),
        skip_setup_init=Some(true),
        compute=fn(_ctx, _host) {
          @axiom.AsyncComputeOutcome::Async(
            args=Json::object(Map([])),
            freshness_key=None,
          )
        },
        async_return=fn(_ctx, result, _args) {
          let answer = match result {
            Some(String(text)) => text
            _ => "?"
          }
          @axiom.AsyncReturnApplyResult::Value(
            css_text("\{answer}, given to \{id}"),
          )
        },
      ),
    )
  }
  engine.attach(ctrl)
  (ctrl, engine)
}

///|
async test "after a migration an answer goes to the computation that asked for it, or to none" {
  // The computations before and after, the version after, and whose tasks
  // stay. The operator says of every change that the values there are stay.
  let cases : Array[
    (
      String,
      Array[(String, String)],
      Array[(String, String)],
      String?,
      Array[String],
    ),
  ] = [
    ("another id", [("t", "a")], [("w", "a")], None, []),
    ("another id, an entry", [("t", "g")], [("w", "g")], None, []),
    (
      "two that change places",
      [("t", "a"), ("w", "b")],
      [("w", "a"), ("t", "b")],
      None,
      [],
    ),
    // Whichever of them comes first.
    (
      "another id for the first of two",
      [("t", "a"), ("u", "b")],
      [("w", "a"), ("u", "b")],
      None,
      ["u"],
    ),
    (
      "another id for the second of two",
      [("t", "a"), ("u", "b")],
      [("t", "a"), ("w", "b")],
      None,
      ["t"],
    ),
    ("another version", [("t", "a")], [("t", "a")], Some("2"), ["t"]),
    ("another version, an entry", [("t", "g")], [("t", "g")], Some("2"), ["t"]),
    ("nothing", [("t", "a")], [("t", "a")], None, ["t"]),
  ]
  let wrong : Array[String] = []
  for case in cases {
    let (name, earlier, later, version, staying) = case
    for batch_size in ctm_batch_sizes {
      css_on_both("atm", async fn(driver) {
        let what = "\{name}, batches \{batch_size is Some(_)}, \{if driver.dialect() is Sqlite { "sqlite" } else { "pg" }}"
        let (v1, engine) = atm_controller(driver, earlier)
        let _ = @migration.MigrationEngine::new().setup(
          v1,
          options=@migration.SetupMigrationOptions::install(),
        )
        let writer = v1.test_writer(@test_support.TestCap::mint())
        for row in ["r1", "r2"] {
          let _ = writer.create_fact(
            "Host",
            Map([("id", css_text(row)), ("x", css_text("1"))]),
          )
        }
        // One of the tasks has been worked on, but not applied.
        let asked = []
        for c in earlier {
          asked.push((c, engine.list_tasks(driver, c.0)))
        }
        for entry in asked {
          assert_true(!entry.1.is_empty())
          let _ = engine.complete_task_as_worker(
            driver,
            entry.0.0,
            entry.1[0].id,
            Json::string("asked by \{entry.0.0}"),
          )
        }
        let (v2, engine) = atm_controller(driver, later, version?)
        ctm_migrate(v2, batch_size, decided=StateOnly)
        // A worker answers what is left, and the engine applies it.
        for c in later {
          let by = asked.filter(entry => entry.0.1 == c.1)[0].0.0
          for task in engine.list_tasks(driver, c.0) {
            if task.status.to_db_string() == "pending" {
              let _ = engine.complete_task_as_worker(
                driver,
                c.0,
                task.id,
                Json::string("asked by \{by}"),
              )
            }
            let _ = engine.handle_async_return(v2, c.0, task.id)
          }
        }
        for c in later {
          let stay = staying.contains(c.0)
          let values = if c.1 == "g" {
            [v2.get_global_value("g")]
          } else {
            v2.find_records("Host").map(row => row.get(c.1))
          }
          let expected : @driver.SqlValue? = if stay {
            Some(css_text("asked by \{c.0}, given to \{c.0}"))
          } else {
            None
          }
          if !values
            .iter()
            .all(v => v == expected || (expected is None && v is Some(Null))) {
            wrong.push("\{what}: \{c.0} has \{Debug::to_repr(values)}")
          }
          let left = engine
            .list_tasks(driver, c.0)
            .map(task => task.status.to_db_string())
          if stay != !left.is_empty() {
            wrong.push("\{what}: tasks \{Debug::to_repr(left)}")
          }
        }
      })
    }
  }
  assert_eq(wrong, [])
}
