// Invalidating the tasks of an asynchronous computation deletes those in the
// given scope and no other: the tasks of one row leave the undelivered results
// of every other row alone, and a scope of one row is refused for a computation
// whose tasks belong to no row.
//
// Every case runs on SQLite and on PostgreSQL.

///|
fn ais_target(kind : String) -> @core.BindingTarget {
  match kind {
    "property" => @core.BindingTarget::Property(record="Item", property="one")
    "properties, one" =>
      @core.BindingTarget::Properties(record="Item", properties=["one"])
    "properties, two" =>
      @core.BindingTarget::Properties(record="Item", properties=["one", "two"])
    "relation properties" =>
      @core.BindingTarget::Properties(record="Lk", properties=["one", "two"])
    "global" => @core.BindingTarget::Global("total")
    "entity" => @core.BindingTarget::Entity("Out")
    _ => @core.BindingTarget::Relation("OutLk")
  }
}

///|
fn ais_target_of(kind : String) -> @runtime.ComputationTarget {
  match ais_target(kind) {
    Global(name) => Global(name)
    Entity(name) => Entity(name)
    Relation(name) => Relation(name)
    Property(record~, property~) => Property(entity=record, property~)
    Properties(record~, properties~) => Properties(record~, properties~)
  }
}

///|
/// A schema whose only computation `calc` is asynchronous and has the target
/// `kind`, set up with the items or links `a` and `b`, a pending task for each
/// row (or two pending tasks of `calc` when it has none). `calc` computes at
/// once for a row whose `base` is 2.
async fn ais_run(
  driver : &@driver.DatabaseDriver,
  kind : String,
  act : async (
    @runtime.Controller,
    @async_computations.AsyncComputationEngine,
    String,
  ) -> String raise Error,
) -> String raise Error {
  let on_links = kind == "relation properties"
  let source = if on_links { "Lk" } else { "Item" }
  let config = @core.AsyncConfig::new()
  let columns = fn() {
    [
      @core.Property::int("base", nullable=true),
      @core.Property::int("one", nullable=true),
      @core.Property::int("two", nullable=true),
    ]
  }
  let link = fn(name : String, property : String) {
    @core.Relation::new(
      name=Some(name),
      source="Item",
      source_property=property,
      target="Item",
      target_property=property + "_of",
      cardinality=@core.Cardinality::ManyToMany,
      properties=columns(),
    )
  }
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "ais",
      entities=[
        @core.Entity::new("Item", properties=columns()),
        @core.Entity::new("Out", properties=columns()),
      ],
      relations=[link("Lk", "links"), link("OutLk", "out_links")],
      dictionaries=[@core.RealDictionary::new("total", @core.ScalarType::Int)],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("calc"),
          target=ais_target(kind),
          spec=@core.ComputationSpec::Custom(
            @core.CustomComputationSpec::new(
              name="calc",
              data_deps=[
                @core.DataDepSpec::new(
                  "source",
                  @core.DataDepKind::RecordDep(
                    record_name=source,
                    attribute_query=["base"],
                    match_exp=None,
                  ),
                ),
              ],
              async_config=Some(config),
            ),
          ),
        ),
      ],
    ),
  ])
  let ctrl = @computations.new_controller(schema, driver)
  let engine = @async_computations.AsyncComputationEngine::new()
  engine.register(
    @async_computations.AsyncComputationDef::new(
      "calc",
      ais_target_of(kind),
      data_dep_sources=[source],
      watched_properties=Map([(source, ["base"])]),
      config~,
      skip_setup_init=Some(true),
      resolve_target_ids=Some(fn(_ctx, event) { [event.record_id] }),
      compute=async fn(ctx, host_id) {
        let id = host_id.unwrap_or("")
        let row = if on_links {
          ctx.find_relation_by_id("Lk", id)
        } else {
          ctx.find_one(
            "Item",
            @storage.MatchExp::Eq("id", @driver.SqlValue::Text(id)),
          )
        }
        match row.bind(fn(r) { r.get("base") }) {
          Some(Int(2L)) =>
            @async_computations.AsyncComputeOutcome::SyncMutations
          _ =>
            @async_computations.AsyncComputeOutcome::Async(
              args=Json::string(id),
              freshness_key=None,
            )
        }
      },
      async_return=fn(_rctx, _result, _args) {
        @async_computations.AsyncReturnApplyResult::NoOp
      },
    ),
  )
  engine.attach(ctrl)
  ctrl.setup()
  let tw = ctrl.test_writer(@test_support.TestCap::mint())
  let base = Map([("base", @driver.SqlValue::Int(1L))])
  let ids = if on_links {
    let made : Array[String] = []
    for _ in 0..<2 {
      let s = tw.create_fact("Item", Map([])).id().unwrap_or("")
      let t = tw.create_fact("Item", Map([])).id().unwrap_or("")
      made.push(
        tw.create_relation("Lk", s, t, properties=base).id().unwrap_or(""),
      )
    }
    made
  } else {
    let a = tw.create_fact("Item", base).id().unwrap_or("")
    let b = tw.create_fact("Item", base).id().unwrap_or("")
    [a, b]
  }
  let tasks = async fn() raise Error {
    let shown = engine
      .list_tasks(driver, "calc")
      .map(fn(task) {
        let host = if task.host_record_id == Some(ids[0]) {
          "a"
        } else if task.host_record_id == Some(ids[1]) {
          "b"
        } else {
          "-"
        }
        host + ":" + task.status.to_db_string()
      })
    shown.sort()
    shown.join(" ")
  }
  let before = tasks()
  let outcome = act(ctrl, engine, ids[0]) catch {
    @async_computations.AsyncError::Runtime(
      @runtime.RuntimeError::Unsupported(message),
    ) => "refused: " + message
    err => "error: " + @debug.to_string(err)
  }
  before + " | " + outcome + " | " + tasks()
}

///|
async fn ais_check(
  label : String,
  cases : Array[(String, String)],
  act : async (
    @runtime.Controller,
    @async_computations.AsyncComputationEngine,
    String,
  ) -> String raise Error,
) -> Unit raise Error {
  let actual : Array[String] = []
  let expected : Array[String] = []
  for c in cases {
    let (kind, outcome) = c
    let sqlite : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
    actual.push("sqlite, " + kind + ": " + ais_run(sqlite, kind, act))
    sqlite.close()
    expected.push("sqlite, " + kind + ": " + outcome)
  }
  assert_eq(actual.join("\n"), expected.join("\n"))
  for i, c in cases {
    let (kind, outcome) = c
    actual.push(
      "postgres, " +
      kind +
      ": " +
      @driver.with_isolated_pg_db("ais_\{label}_\{i}", async fn(pg) {
        let db : &@driver.DatabaseDriver = pg
        ais_run(db, kind, act)
      }),
    )
    expected.push("postgres, " + kind + ": " + outcome)
  }
  assert_eq(actual.join("\n"), expected.join("\n"))
}

///|
async test "async invalidation scope: a result computed at once for one row leaves the tasks of the others" {
  let kept = "a:pending b:pending | written | b:pending"
  ais_check(
    "sync",
    [
      ("property", kept),
      ("properties, one", kept),
      ("properties, two", kept),
      ("relation properties", kept),
    ],
    async fn(ctrl, _engine, a) {
      let tw = ctrl.test_writer(@test_support.TestCap::mint())
      let two = Map([("base", @driver.SqlValue::Int(2L))])
      let this = @storage.MatchExp::Eq("id", @driver.SqlValue::Text(a))
      if ctrl.find_records("Item", match_exp=this).length() > 0 {
        let _ = tw.update_fact("Item", this, two)
      } else {
        let _ = tw.update_relation("Lk", a, two)
      }
      "written"
    },
  )
}

///|
async test "async invalidation scope: invalidating one row deletes its tasks only, and is refused where tasks belong to no row" {
  let one = "a:pending b:pending | 1 | b:pending"
  let refused = "-:pending -:pending | refused: AsyncInvalidationScope::PropertyHost is only valid for Property and Properties targets | -:pending -:pending"
  ais_check(
    "host",
    [
      ("property", one),
      ("properties, one", one),
      ("properties, two", one),
      ("relation properties", one),
      ("global", refused),
      ("entity", refused),
      ("relation", refused),
    ],
    async fn(ctrl, engine, a) {
      engine
      .invalidate_unapplied_tasks(
        ctrl,
        "calc",
        @async_computations.AsyncInvalidationScope::PropertyHost(a),
      )
      .to_string()
    },
  )
}

///|
async test "async invalidation scope: invalidating all deletes the tasks of every row" {
  let rows = "a:pending b:pending | 2 | "
  let none = "-:pending -:pending | 2 | "
  ais_check(
    "all",
    [
      ("property", rows),
      ("properties, two", rows),
      ("global", none),
      ("entity", none),
      ("relation", none),
    ],
    async fn(ctrl, engine, _a) {
      engine
      .invalidate_unapplied_tasks(
        ctrl,
        "calc",
        @async_computations.AsyncInvalidationScope::All,
      )
      .to_string()
    },
  )
}
