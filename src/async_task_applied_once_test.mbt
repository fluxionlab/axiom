// The result of an asynchronous task is applied once: a task that has been applied, or passed
// over, is not completed again.
//
// Every scenario runs on SQLite and on PostgreSQL.

///|
async test "a task that has been applied or passed over takes no other result" {
  css_on_both("ato_once", async fn(db) {
    let schema = @core.Schema::compile([
      @core.SchemaModule::new(
        "ato",
        entities=[
          @core.Entity::new("Host", properties=[
            @core.Property::string("text"),
            @core.Property::int("total", nullable=true),
          ]),
        ],
        computation_bindings=[
          @core.ComputationBinding::new(
            id=Some("total"),
            target=Property(record="Host", property="total"),
            spec=Custom(
              @core.CustomComputationSpec::new(
                name="total",
                attribute_query=["text"],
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
    // Adds what the task brings to what is there.
    engine.register(
      @async_computations.AsyncComputationDef::new(
        "total",
        Property(entity="Host", property="total"),
        data_dep_sources=["Host.text"],
        compute=(_ctx, _host) => Async(args=Json::null(), freshness_key=None),
        async_return=async fn(rctx, result, _args) {
          let host = rctx.comp_ctx
            .find_one("Host", Eq("id", css_text(rctx.host_id.unwrap())))
            .unwrap()
          let before = match host.get("total") {
            Some(Int(n)) => n
            _ => 0L
          }
          guard result is Some(Number(n, ..)) else { fail("no result") }
          Value(Int(before + n.to_int64()))
        },
      ),
    )
    engine.attach(ctrl)
    ctrl.setup()
    let writer = ctrl.test_writer(@test_support.TestCap::mint())
    let total = async fn() raise Error {
      ctrl.find_records("Host")[0].get("total")
    }
    let _ = writer.create_fact(
      "Host",
      Map([("id", css_text("h")), ("text", css_text("a"))]),
    )
    let complete = async fn(task : Int64, n : Double) raise Error {
      engine.complete_task_as_worker(db, "total", task, Json::number(n))
    }
    assert_eq(complete(1L, 5.0), 1L)
    assert_true(
      engine.handle_async_return(ctrl, "total", 1L)
      is Applied(post_commit_failures=[]),
    )
    assert_eq(total(), Some(Int(5L)))
    // Applied: whoever completes it again is told that nothing was taken.
    assert_eq(complete(1L, 5.0), 0L)
    assert_eq(
      engine.handle_async_return(ctrl, "total", 1L),
      Skipped(AlreadyHandled),
    )
    assert_eq(total(), Some(Int(5L)))
    assert_eq(engine.find_task(db, "total", 1L).unwrap().status, Applied)
    // Passed over for a newer one, and then without that one: it stays passed over.
    for text in ["b", "c"] {
      let _ = writer.update_fact(
        "Host",
        Eq("id", css_text("h")),
        Map([("text", css_text(text))]),
      )
    }
    assert_eq(complete(2L, 70.0), 1L)
    assert_eq(
      engine.handle_async_return(ctrl, "total", 2L),
      Skipped(OrphanedRecord),
    )
    assert_eq(complete(2L, 70.0), 0L)
    assert_eq(engine.find_task(db, "total", 2L).unwrap().status, Skipped)
    assert_eq(complete(3L, 100.0), 1L)
    assert_true(
      engine.handle_async_return(ctrl, "total", 3L)
      is Applied(post_commit_failures=[]),
    )
    assert_eq(total(), Some(Int(105L)))
    // No such task.
    assert_eq(complete(9L, 1.0), 0L)
  })
}

///|
async test "a result given twice before it is applied is the first one given" {
  css_on_both("ato_first", async fn(db) {
    let app = tar_run(
      db,
      {
        target: Property(record="Host", property="n"),
        at_once: false,
        returns: (_ctx, _host) => (),
        ticks: [],
      },
      timers=false,
    )
    let (_, engine, _) = app
    let give = async fn(text : String) raise Error {
      engine.complete_task_as_worker(db, "later", 1L, Json::string(text))
    }
    assert_eq(give("first"), 1L)
    assert_eq(give("second"), 0L)
    assert_eq(
      engine.find_task(db, "later", 1L).unwrap().result,
      Some(Json::string("first")),
    )
  })
}
