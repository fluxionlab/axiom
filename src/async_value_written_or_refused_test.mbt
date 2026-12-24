// The value an asynchronous computation returns is written, or the computation
// fails, on every kind of target; and the same whether it is there at once or a
// task brings it.
//
// Every scenario runs on SQLite and on PostgreSQL.

///|
async fn avw_outcome(
  db : &@driver.DatabaseDriver,
  target : @core.BindingTarget,
  runs_on : @runtime.ComputationTarget,
  by_task : Bool,
) -> String raise Error {
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "avw",
      entities=[
        @core.Entity::new("Host", properties=[
          @core.Property::string("a", nullable=true),
          @core.Property::string("b", nullable=true),
        ]),
        @core.Entity::new("Made", properties=[]),
      ],
      relations=[
        @core.Relation::new(
          name=Some("Links"),
          source="Host",
          source_property="made",
          target="Made",
          target_property="hosts",
          cardinality=ManyToMany,
        ),
      ],
      dictionaries=[@core.RealDictionary::new("g", @core.ScalarType::String)],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("w"),
          target~,
          spec=Custom(
            @core.CustomComputationSpec::new(
              name="w",
              data_deps=[
                @core.DataDepSpec::new(
                  "h",
                  RecordDep(
                    record_name="Host",
                    attribute_query=["id"],
                    match_exp=None,
                  ),
                ),
              ],
              async_config=Some(@core.AsyncConfig::new()),
            ),
          ),
        ),
      ],
    ),
  ])
  let ctrl = @runtime.Controller::new(
    schema,
    db,
    registry=@computations.builtin_computation_registry(schema),
  )
  let engine = @async_computations.AsyncComputationEngine::new()
  // Nothing before there is a host: `setup` runs a computation of a dictionary
  // entry, an entity or a relation once.
  engine.register(
    @async_computations.AsyncComputationDef::new(
      "w",
      runs_on,
      data_dep_sources=["Host"],
      compute=(ctx, _host) => {
        if ctx.find_one("Host", All) is None {
          Skip
        } else if by_task {
          Async(args=Json::null(), freshness_key=None)
        } else {
          Resolved(result=Json::null(), args=Json::null())
        }
      },
      async_return=(_, _, _) => Value(Text("new")),
    ),
  )
  engine.attach(ctrl)
  ctrl.setup()
  let writer = ctrl.test_writer(@test_support.TestCap::mint())
  try {
    let _ = writer.create_fact("Host", Map([("id", css_text("h"))]))
    if by_task {
      assert_eq(engine.complete_task_as_worker(db, "w", 1L, Json::null()), 1L)
      let _ = engine.handle_async_return(ctrl, "w", 1L)
    }
    let host = ctrl.find_records("Host")[0]
    let text = fn(value : @driver.SqlValue?) {
      value.bind(@driver.SqlValue::as_text).unwrap_or("-")
    }
    "a \{text(host.get("a"))}, b \{text(host.get("b"))}, g \{text(ctrl.get_global_value("g"))}"
  } catch {
    err =>
      if @debug.to_string(err).contains("ComputationFailed") {
        "w failed"
      } else {
        @debug.to_string(err)
      }
  }
}

///|
async test "the value of an asynchronous computation is written or refused, at once as by a task" {
  let cases : Array[(@core.BindingTarget, @runtime.ComputationTarget, String)] = [
    (Global("g"), Global("g"), "a -, b -, g new"),
    (
      Property(record="Host", property="a"),
      Property(entity="Host", property="a"),
      "a new, b -, g -",
    ),
    (
      Properties(record="Host", properties=["a"]),
      Properties(record="Host", properties=["a"]),
      "a new, b -, g -",
    ),
    (
      Properties(record="Host", properties=["a", "b"]),
      Properties(record="Host", properties=["a", "b"]),
      "w failed",
    ),
    (Entity("Made"), Entity("Made"), "w failed"),
    (Relation("Links"), Relation("Links"), "w failed"),
  ]
  for case in cases {
    let (target, runs_on, expected) = case
    for by_task in [false, true] {
      let label = "\{@debug.to_string(runs_on)}, by a task \{by_task}"
      css_on_both("avw", async fn(db) {
        assert_eq(
          (label, avw_outcome(db, target, runs_on, by_task)),
          (label, expected),
        )
      })
    }
  }
}
