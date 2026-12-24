// A timer that an asynchronous computation sets in `async_return` is stored in the transaction
// that applies the result, as one set in a dispatch is, and fires when it is due.
//
// Every scenario runs on SQLite and on PostgreSQL. Helpers of `timers_set_in_migration_test.mbt`.

///|
/// `later` on `target`: a new row of `Src` has a task made or, if `at_once`, the result applied
/// in the same transaction. A tick of a timer of its own is written down in `ticks`.
priv struct TarCase {
  target : @core.BindingTarget
  at_once : Bool
  /// What `async_return` does with its context, for the host it has.
  returns : async (@runtime.ComputationContext, String?) -> Unit
  ticks : Array[String]
}

///|
fn tar_schema(target : @core.BindingTarget) -> @core.Schema raise Error {
  @core.Schema::compile([
    @core.SchemaModule::new(
      "tar",
      entities=[
        @core.Entity::new("Src", properties=[@core.Property::string("name")]),
        @core.Entity::new("Host", properties=[
          @core.Property::int("n", nullable=true),
        ]),
        @core.Entity::new("Made", properties=[@core.Property::int("a")]),
      ],
      dictionaries=[@core.RealDictionary::new("g", @core.ScalarType::Int)],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("later"),
          target~,
          spec=Custom(
            @core.CustomComputationSpec::new(
              name="later",
              data_deps=[
                @core.DataDepSpec::new(
                  "src",
                  RecordDep(
                    record_name="Src",
                    attribute_query=[],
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
}

///|
fn tar_event_timer(
  ctx : @runtime.ComputationContext,
  event : @storage.RecordMutationEvent,
) -> String? {
  if event.record_name != @runtime.clock_tick_event_record_name {
    return None
  }
  match ctx.own_timer(css_event_text(event, "trigger_key")) {
    Some(timer) => timer.host_id
    None => None
  }
}

///|
/// With the row `h` of `Host` and, after it, the row `s` of `Src`.
async fn tar_run(
  driver : &@driver.DatabaseDriver,
  case : TarCase,
  timers~ : Bool,
  hook? : TsmHook,
) -> (
  @runtime.Controller,
  @async_computations.AsyncComputationEngine,
  @axiom.ScheduledTriggerEngine?,
) raise Error {
  let schema = tar_schema(case.target)
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    clock=@runtime.ManualClock::new(initial_ms=100L),
    registry=@computations.builtin_computation_registry(schema),
  )
  let engine = @async_computations.AsyncComputationEngine::new()
  let ticking = Ref(false)
  engine.register(
    @async_computations.AsyncComputationDef::new(
      "later",
      match case.target {
        Property(record~, property~) => Property(entity=record, property~)
        Global(key) => Global(key)
        Entity(name) => Entity(name)
        other => fail(@debug.to_string(other))
      },
      data_dep_sources=["Src", @runtime.clock_tick_event_record_name],
      resolve_target_ids=Some((ctx, event) => {
        match tar_event_timer(ctx, event) {
          Some(host) => {
            ticking.val = true
            [host]
          }
          None => if event.record_name == "Src" { ["h"] } else { [] }
        }
      }),
      compute=async fn(ctx, host_id) {
        // A computation without hosts is not told what it runs for, so the test says when a tick
        // is to come.
        if ticking.val || ctx.find_records("Src").is_empty() {
          if ticking.val {
            case.ticks.push(host_id.unwrap_or("-"))
          }
          Skip
        } else if case.at_once {
          Resolved(result=Json::null(), args=Json::null())
        } else {
          Async(args=Json::null(), freshness_key=None)
        }
      },
      async_return=async fn(rctx, _result, _args) {
        (case.returns)(rctx.comp_ctx, rctx.host_id)
        Mutations
      },
    ),
  )
  let triggers = if timers { Some(tsm_engine(ctrl)) } else { None }
  if hook is Some(hook) {
    ctrl.register_hook(hook)
  }
  engine.attach(ctrl)
  ctrl.setup()
  let writer = ctrl.test_writer(@test_support.TestCap::mint())
  let _ = writer.create_fact("Host", Map([("id", css_text("h"))]))
  let _ = writer.create_fact(
    "Src",
    Map([("id", css_text("s")), ("name", css_text("s"))]),
  )
  if case.target is Property(..) {
    ()
  } else {
    ticking.val = true
  }
  (ctrl, engine, triggers)
}

///|
/// Delivers the one task; says how it stands after that.
async fn tar_deliver(
  driver : &@driver.DatabaseDriver,
  ctrl : @runtime.Controller,
  engine : @async_computations.AsyncComputationEngine,
) -> String raise Error {
  let out = []
  for task in engine.list_tasks(driver, "later") {
    if task.status is Pending {
      let _ = engine.complete_task_as_worker(
        driver,
        "later",
        task.id,
        Json::string("r"),
      )
    }
    let delivered = css_outcome(async fn() raise Error {
      let _ = engine.handle_async_return(ctrl, "later", task.id)
    })
    out.push(if delivered == "accepted" { delivered } else { "failed" })
  }
  for task in engine.list_tasks(driver, "later") {
    out.push(@debug.to_string(task.status))
  }
  out.join(" ")
}

///|
let tar_targets : Array[(@core.BindingTarget, String?, String)] = [
  (Property(record="Host", property="n"), Some("h"), "Host h"),
  (Entity("Made"), None, "Made -"),
  (Global("g"), None, "g -"),
]

///|
async test "a timer set in async_return waits and fires as one set in a dispatch" {
  for item in tar_targets {
    let (target, host_id, line) = item
    for at_once in [false, true] {
      css_on_both("tar_fires", async fn(driver) {
        let case : TarCase = {
          target,
          at_once,
          returns: async fn(ctx, host) {
            assert_eq(host, host_id)
            for name in ["early", "gone", "late"] {
              ctx.schedule_timer(
                host_id~,
                name=Some(name),
                due_at_ms=if name == "late" { 9_000L } else { 4_000L },
                payload_json=Some("{\"k\":1}"),
              )
            }
            ctx.schedule_timer(
              host_id~,
              name=Some("gone"),
              due_at_ms=4_000L,
              cancel=true,
            )
          },
          ticks: [],
        }
        let (ctrl, engine, triggers) = tar_run(driver, case, timers=true)
        let what = "\{line}, at once \{at_once}"
        if !at_once {
          assert_eq((what, tsm_waiting(driver)), (what, []))
          assert_eq(tar_deliver(driver, ctrl, engine), "accepted Applied")
        }
        assert_eq(
          (what, tsm_waiting(driver)),
          (
            what,
            ctm_sorted([
              "later early \{line} due 4000 fence 0 {\"k\":1}",
              "later late \{line} due 9000 fence 0 {\"k\":1}",
            ]),
          ),
        )
        let _ = triggers.unwrap().drain_due_triggers(ctrl, now_ms=Some(5_000L))
        assert_eq((what, case.ticks), (what, [host_id.unwrap_or("-")]))
        assert_eq(
          (what, tsm_waiting(driver)),
          (what, ["later late \{line} due 9000 fence 0 {\"k\":1}"]),
        )
      })
    }
  }
}

///|
async test "a timer set in async_return is told to the hooks once, and they hear of nothing else through it" {
  css_on_both("tar_hooks", async fn(driver) {
    let calls : Array[Array[String]] = []
    for sets in [true, false] {
      let db : &@driver.DatabaseDriver = if sets {
        driver
      } else {
        @driver.SqliteDriver::open_memory()
      }
      let hook : TsmHook = { calls: [], refuses: false, }
      let (ctrl, engine, _) = tar_run(
        db,
        {
          target: Property(record="Host", property="n"),
          at_once: false,
          returns: async fn(ctx, host_id) {
            if sets {
              ctx.schedule_timer(host_id~, due_at_ms=4_000L)
            }
            ctx.update_owned_property("Host", "h", "n", css_int(7L), [])
          },
          ticks: [],
        },
        timers=true,
        hook~,
      )
      hook.calls.clear()
      assert_eq(tar_deliver(db, ctrl, engine), "accepted Applied")
      assert_eq(ctrl.find_records("Host").map(r => r.get("n")), [
        Some(css_int(7L)),
      ])
      calls.push(hook.calls)
    }
    let told = calls[0].filter(call => call.has_prefix("timer"))
    assert_eq(told, ["timer h 4000"])
    assert_eq(calls[0].filter(call => !call.has_prefix("timer")), calls[1])
  })
}

///|
async test "a timer set in async_return is gone when the result is not applied, and without an engine the result is not applied" {
  css_on_both("tar_refused", async fn(driver) {
    let fails = Ref(true)
    let hook : TsmHook = { calls: [], refuses: false, }
    let (ctrl, engine, _) = tar_run(
      driver,
      {
        target: Property(record="Host", property="n"),
        at_once: false,
        returns: async fn(ctx, host_id) {
          ctx.schedule_timer(host_id~, due_at_ms=4_000L)
          if fails.val {
            fail("not now")
          }
        },
        ticks: [],
      },
      timers=true,
      hook~,
    )
    assert_eq(tar_deliver(driver, ctrl, engine), "failed Success")
    assert_eq(tsm_waiting(driver), [])
    fails.val = false
    assert_eq(tar_deliver(driver, ctrl, engine), "accepted Applied")
    assert_eq(tsm_waiting(driver), ["later - Host h due 4000 fence 0 {}"])
    assert_eq(hook.calls.filter(call => call.has_prefix("timer")).length(), 2)
  })
  // A hook that cannot store it makes the delivery fail, as it does a dispatch.
  css_on_both("tar_refusing", async fn(driver) {
    let (ctrl, engine, _) = tar_run(
      driver,
      {
        target: Global("g"),
        at_once: false,
        returns: async fn(ctx, _host) {
          ctx.schedule_timer(host_id=None, due_at_ms=4_000L)
        },
        ticks: [],
      },
      timers=false,
      hook={ calls: [], refuses: true, },
    )
    assert_eq(tar_deliver(driver, ctrl, engine), "failed Success")
  })
  // So does a timer that nobody stores.
  css_on_both("tar_none", async fn(driver) {
    let (ctrl, engine, _) = tar_run(
      driver,
      {
        target: Global("g"),
        at_once: false,
        returns: async fn(ctx, _host) {
          ctx.schedule_timer(host_id=None, due_at_ms=4_000L)
        },
        ticks: [],
      },
      timers=false,
    )
    assert_eq(tar_deliver(driver, ctrl, engine), "failed Success")
    assert_eq(tsm_waiting(driver).filter(line => line != "no table"), [])
  })
}
