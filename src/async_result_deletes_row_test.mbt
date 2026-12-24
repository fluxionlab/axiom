// A computation that owns `_isDeleted_` deletes the row by giving a true value, whichever way
// the value comes: at once, by a task, or through its context.
//
// Every scenario runs on SQLite and on PostgreSQL.

///|
priv enum AdrWay {
  AtOnce
  ByTask
  ByTaskThroughContext
}

///|
async fn adr_run(
  db : &@driver.DatabaseDriver,
  way : AdrWay,
  gives : @driver.SqlValue,
) -> String raise Error {
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "adr",
      entities=[
        @core.Entity::new("Host", properties=[
          @core.Property::string("text"),
          @core.Property::boolean(
            @core.hard_deletion_property_name,
            nullable=true,
          ),
        ]),
      ],
      dictionaries=[@core.RealDictionary::new("hosts", @core.ScalarType::Int)],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("gone"),
          target=Property(
            record="Host",
            property=@core.hard_deletion_property_name,
          ),
          spec=Custom(
            @core.CustomComputationSpec::new(
              name="gone",
              async_config=Some(@core.AsyncConfig::new()),
            ),
          ),
        ),
        @core.ComputationBinding::new(
          id=Some("hosts"),
          target=Global("hosts"),
          spec=Count(@core.CountSpec::new(record_name="Host")),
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
  engine.register(
    @async_computations.AsyncComputationDef::new(
      "gone",
      Property(entity="Host", property=@core.hard_deletion_property_name),
      data_dep_sources=["Host"],
      watched_properties=Map([("Host", ["text"])]),
      compute=(_ctx, _host) => {
        if way is AtOnce {
          Resolved(result=Json::null(), args=Json::null())
        } else {
          Async(args=Json::null(), freshness_key=None)
        }
      },
      async_return=async fn(rctx, _result, _args) {
        if way is ByTaskThroughContext {
          rctx.comp_ctx.update_owned_property(
            "Host",
            rctx.host_id.unwrap(),
            @core.hard_deletion_property_name,
            gives,
            [],
          )
          Mutations
        } else {
          Value(gives)
        }
      },
    ),
  )
  engine.attach(ctrl)
  ctrl.setup()
  let writer = ctrl.test_writer(@test_support.TestCap::mint())
  let _ = writer.create_fact(
    "Host",
    Map([("id", css_text("h")), ("text", css_text("a"))]),
  )
  let delivered = if way is AtOnce {
    "Applied"
  } else {
    let _ = engine.complete_task_as_worker(db, "gone", 1L, Json::null())
    @debug.to_string(engine.handle_async_return(ctrl, "gone", 1L))
  }
  let again = if way is AtOnce {
    0L
  } else {
    engine.complete_task_as_worker(db, "gone", 1L, Json::null())
  }
  let rows = ctrl.find_records("Host").length()
  let counted = @debug.to_string(ctrl.get_global_value("hosts"))
  "\{delivered}, taken again \{again}, \{rows} rows, counted \{counted}"
}

///|
async test "a true value for _isDeleted_ deletes the row whichever way it comes" {
  let ways : Array[AdrWay] = [AtOnce, ByTask, ByTaskThroughContext]
  for way in ways {
    css_on_both("adr_true", async fn(db) {
      assert_eq(
        adr_run(db, way, Bool(true)),
        "Applied, taken again 0, 0 rows, counted Some(Int(0))",
      )
    })
    css_on_both("adr_false", async fn(db) {
      assert_eq(
        adr_run(db, way, Bool(false)),
        "Applied, taken again 0, 1 rows, counted Some(Int(1))",
      )
    })
  }
}
