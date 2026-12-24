// What a computation asks for while a migration makes its output anew is done
// as in a dispatch: a timer it sets is stored in the transaction of the
// migration, and fires when it is due.
//
// Every scenario runs on SQLite and on PostgreSQL.

///|
/// `Host` and the relation `Link` have a `due` in every row; the RealTime
/// computations of `timed` tick when it has come, and the one named "own", of
/// an application, sets a timer for it by itself, as do the callbacks of the
/// Transforms "column" and "rows".
fn tsm_schema(
  timed : Array[(String, @core.BindingTarget)],
  version? : String,
) -> @core.Schema raise @core.SchemaError {
  let columns = () => {
    [
      @core.Property::int("due", nullable=true),
      @core.Property::int("n", nullable=true),
      @core.Property::int("m", nullable=true),
      @core.Property::boolean(@core.hard_deletion_property_name, nullable=true),
    ]
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "tsm",
      entities=[
        @core.Entity::new("Host", properties=columns()),
        @core.Entity::new("End"),
        @core.Entity::new("Made", properties=[@core.Property::int("a")]),
      ],
      relations=[
        @core.Relation::new(
          name=Some("Link"),
          source="Host",
          source_property="ends",
          target="End",
          target_property="hosts",
          cardinality=ManyToMany,
          properties=columns(),
        ),
      ],
      dictionaries=[@core.RealDictionary::new("g", @core.ScalarType::Int)],
      computation_bindings=timed.map(c => {
        let (id, target) = c
        @core.ComputationBinding::new(
          id=Some(id),
          target~,
          spec=match id {
            "own" | "gone" => Custom(@core.CustomComputationSpec::new(name=id))
            "column" | "rows" =>
              Transform(
                @core.TransformSpec::new(
                  track=DataTrack(record_name="Host", attribute_query=["due"]),
                  callback_name=id,
                ),
              )
            _ =>
              RealTime(
                @core.RealTimeSpec::new(
                  callback_name="now",
                  next_recompute_name=Some(
                    if target is Global(_) {
                      "at_3000"
                    } else {
                      "due"
                    },
                  ),
                  attribute_query=if target is Global(_) { [] } else { ["due"] },
                ),
              )
          },
          version~,
        )
      }),
    ),
  ])
}

///|
fn tsm_controller(
  driver : &@driver.DatabaseDriver,
  schema : @core.Schema,
) -> @runtime.Controller {
  let callbacks = @computations.ComputationCallbacks::new()
  callbacks.register_realtime_value("now", fn(_ctx, now, _deps) { css_int(now) })
  callbacks.register_realtime_next("due", fn(_ctx, now, deps) {
    match deps.host_record() {
      Some(host) if host.get("due") is Some(Int(due)) && now < due => Some(due)
      _ => None
    }
  })
  callbacks.register_realtime_next("at_3000", fn(_ctx, now, _deps) {
    if now < 3_000L {
      Some(3_000L)
    } else {
      None
    }
  })
  callbacks.register_custom_handlers(
    "own",
    @computations.CustomComputationHandlers::new(
      compute_full=Some((ctx, host_id, _deps) => {
        ctx.schedule_timer(
          host_id~,
          due_at_ms=4_000L,
          name=Some("mine"),
          payload_json=Some("{\"k\":1}"),
        )
        // In a dispatch the hooks are asked about such a write.
        ctx.update_owned_property("Host", host_id.unwrap(), "m", css_int(7L), [])
        @runtime.ComputationOutput::Mutations
      }),
    ),
  )
  callbacks.register_transform_property("column", (ctx, row) => {
    ctx.schedule_timer(host_id=row.bind(@storage.Record::id), due_at_ms=4_000L)
    Some(css_int(7L))
  })
  callbacks.register_transform_data("rows", (ctx, row) => {
    ctx.schedule_timer(host_id=row.id(), due_at_ms=4_000L)
    []
  })
  // Says of no row that it is deleted.
  callbacks.register_custom_handlers(
    "gone",
    @computations.CustomComputationHandlers::new(
      compute_full=Some(fn(_ctx, _host_id, _deps) {
        @runtime.ComputationOutput::Value(Bool(false))
      }),
    ),
  )
  @runtime.Controller::new(
    schema,
    driver,
    clock=@runtime.ManualClock::new(initial_ms=100L),
    registry=@computations.builtin_computation_registry(
      schema,
      callbacks=Some(callbacks),
    ),
  )
}

///|
fn tsm_engine(ctrl : @runtime.Controller) -> @axiom.ScheduledTriggerEngine {
  let engine = @axiom.ScheduledTriggerEngine::new(
    ctrl.schema,
    clock=@runtime.ManualClock::new(initial_ms=100L),
  )
  engine.attach(ctrl)
  engine
}

///|
/// A version with `timed` and the rows `r1` and `r2`, due at 3000 and 3500, and
/// a link due at 3000.
async fn tsm_installed(
  driver : &@driver.DatabaseDriver,
  timed : Array[(String, @core.BindingTarget)],
  engine~ : Bool = true,
) -> @runtime.Controller raise Error {
  let ctrl = tsm_controller(driver, tsm_schema(timed))
  if engine {
    let _ = tsm_engine(ctrl)
  }
  let _ = @migration.MigrationEngine::new().setup(
    ctrl,
    options=@migration.SetupMigrationOptions::install(),
  )
  let writer = ctrl.test_writer(@test_support.TestCap::mint())
  for row in [("r1", 3_000L), ("r2", 3_500L)] {
    let _ = writer.create_fact(
      "Host",
      Map([("id", css_text(row.0)), ("due", css_int(row.1))]),
    )
  }
  let _ = writer.create_fact("End", Map([("id", css_text("e"))]))
  let _ = writer.create_relation(
    "Link",
    "r1",
    "e",
    properties=Map([("due", css_int(3_000L))]),
  )
  ctrl
}

///|
/// `ctm_waiting`, in the order of the texts, and each with its fence. Says so
/// if there is no table to store a timer in.
async fn tsm_waiting(
  driver : &@driver.DatabaseDriver,
) -> Array[String] raise Error {
  if !css_outcome(async fn() raise Error {
      let _ = driver.query("SELECT 1 FROM \"_ScheduledTrigger_\"", [])
    }).contains("accepted") {
    return ["no table"]
  }
  let out = driver
    .query(
      "SELECT \"trigger_key\", \"due_at_ms\", \"generation_fence\", \"payload_json\", \"host_entity\" FROM \"_ScheduledTrigger_\" WHERE \"status\" = 'pending'",
      [],
    )
    .map(row => {
      let int = (name : String) => {
        match row.get(name) {
          Some(Int(n)) => n.to_string()
          _ => "?"
        }
      }
      let text = (name : String) => {
        row.get(name).bind(@driver.SqlValue::as_text).unwrap_or("?")
      }
      let timer = @storage.ComputationTimer::from_key(text("trigger_key")).unwrap()
      let record = text("host_entity")
      // The id of a link is made up when it is created.
      let host = if record == "Link" {
        "l"
      } else {
        timer.host_id.unwrap_or("-")
      }
      "\{timer.computation_id} \{timer.name.unwrap_or("-")} \{record} \{host} due \{int("due_at_ms")} fence \{int("generation_fence")} \{text("payload_json")}"
    })
  out.sort()
  out
}

///|
async test "a RealTime computation that a migration makes anew ticks when it is due" {
  let on = ctm_column
  let rt : (String, @core.BindingTarget) = ("rt", on("Host", "n"))
  // Earlier and later computations, the version later, and where `Host` has the
  // values of the later one.
  let cases : Array[
    (
      String,
      Array[(String, @core.BindingTarget)],
      (String, @core.BindingTarget),
      String?,
    ),
  ] = [
    ("another version", [rt], rt, Some("2")),
    ("another id", [rt], ("rt2", on("Host", "n")), None),
    ("another column", [rt], ("rt", on("Host", "m")), None),
    ("new", [], rt, None),
    ("new, on links", [], ("rt", on("Link", "n")), None),
    ("new, an entry", [], ("rt", Global("g")), None),
  ]
  let wrong : Array[String] = []
  for case in cases {
    let (name, earlier, later, version) = case
    for batch_size in ctm_batch_sizes {
      css_on_both("tsm_rt", async fn(driver) {
        let what = "\{name}, batches \{batch_size is Some(_)}, \{if driver.dialect() is Sqlite { "sqlite" } else { "pg" }}"
        // Without a computation that has timers there was no engine either.
        let v1 = tsm_installed(driver, earlier, engine=!earlier.is_empty())
        if !earlier.is_empty() {
          // The timer has been moved, so its fence is not the first one.
          let _ = v1
            .test_writer(@test_support.TestCap::mint())
            .update_fact(
              "Host",
              Eq("id", css_text("r1")),
              Map([("due", css_int(3_200L))]),
            )
        }
        let v2 = tsm_controller(driver, tsm_schema([later], version?))
        let engine = tsm_engine(v2)
        ctm_migrate(v2, batch_size)
        let line = (record : String, host : String, due : Int64) => {
          "\{later.0} - \{record} \{host} due \{due} fence 1 {}"
        }
        let r1_due = if earlier.is_empty() { 3_000L } else { 3_200L }
        let expected = match later.1 {
          Global(_) => [line("g", "-", 3_000L)]
          Property(record="Link", ..) => [line("Link", "l", 3_000L)]
          _ => [line("Host", "r1", r1_due), line("Host", "r2", 3_500L)]
        }
        let waiting = tsm_waiting(driver)
        if waiting != ctm_sorted(expected) {
          wrong.push("\{what}: waiting \{Debug::to_repr(waiting)}")
        }
        if waiting == ["no table"] {
          return
        }
        let _ = engine.drain_due_triggers(v2, now_ms=Some(5_000L))
        let values = match later.1 {
          Global(key) => [v2.get_global_value(key)]
          Property(record="Link", property~) =>
            v2.find_relations("Link").map(link => link.get(property))
          Property(record~, property~) =>
            v2.find_records(record).map(row => row.get(property))
          _ => []
        }
        if values.is_empty() ||
          !values.iter().all(v => v == Some(css_int(5_000L))) {
          wrong.push("\{what}: did not tick \{Debug::to_repr(values)}")
        }
      })
    }
  }
  assert_eq(wrong, [])
}

///|
/// Writes down every call; refuses a timer if `refuses`.
priv struct TsmHook {
  calls : Array[String]
  refuses : Bool
}

///|
impl @runtime.RuntimeHook for TsmHook with fn on_setup(self, _storage, _driver) {
  self.calls.push("on_setup")
}

///|
impl @runtime.RuntimeHook for TsmHook with fn after_propagation_before_finalize(
  self,
  _ctx,
  _events,
) {
  self.calls.push("after_propagation_before_finalize")
  []
}

///|
impl @runtime.RuntimeHook for TsmHook with fn before_commit(self, _tx, _events) {
  self.calls.push("before_commit")
}

///|
impl @runtime.RuntimeHook for TsmHook with fn after_commit(self, _id, _events) {
  self.calls.push("after_commit")
}

///|
impl @runtime.RuntimeHook for TsmHook with fn on_async_scheduled(
  self,
  _ctx,
  _id,
  _target,
  _host,
  _args,
) {
  self.calls.push("on_async_scheduled")
}

///|
impl @runtime.RuntimeHook for TsmHook with fn keeps_timers(_self) {
  true
}

///|
impl @runtime.RuntimeHook for TsmHook with fn on_schedule_timer(
  self,
  _tx,
  _ctx,
  request,
) {
  self.calls.push("timer \{request.record_id} \{request.due_at_ms}")
  if self.refuses {
    raise @runtime.RuntimeError::Unsupported("no timer today")
  }
}

///|
impl @runtime.RuntimeHook for TsmHook with fn on_rollback(self, _tx_id) {
  self.calls.push("on_rollback")
}

///|
impl @runtime.RuntimeHook for TsmHook with fn requires_full_old_record(
  self,
  _record,
) {
  self.calls.push("requires_full_old_record")
  false
}

///|
async test "a migration tells the hooks of the timers its computations set, once each, and of nothing else" {
  let own : (String, @core.BindingTarget) = ("own", ctm_column("Host", "m"))
  // Which rows this one deletes is found out beforehand, in a simulation.
  let gone : (String, @core.BindingTarget) = (
    "gone",
    ctm_column("Host", @core.hard_deletion_property_name),
  )
  for batch_size in ctm_batch_sizes {
    css_on_both("tsm_own", async fn(driver) {
      let _ = tsm_installed(driver, [], engine=false)
      let v2 = tsm_controller(driver, tsm_schema([own, gone]))
      let refusing = TsmHook::{ calls: [], refuses: true, }
      v2.register_hook(refusing)
      // What cannot be stored is not passed over: the migration fails.
      let failed = css_outcome(async fn() raise Error {
        ctm_migrate(v2, batch_size)
      })
      assert_true(failed.contains("no timer today"), msg=failed)
      assert_eq(refusing.calls, ["timer r1 4000"])
      assert_eq(tsm_waiting(driver), [])
      // The next attempt goes on from there.
      let v2 = tsm_controller(driver, tsm_schema([own, gone]))
      let hook = TsmHook::{ calls: [], refuses: false, }
      v2.register_hook(hook)
      let _ = tsm_engine(v2)
      ctm_migrate(v2, batch_size)
      assert_eq(hook.calls, ["timer r1 4000", "timer r2 4000"])
      assert_eq(v2.find_records("Host").map(row => row.get("m")), [
        Some(css_int(7L)),
        Some(css_int(7L)),
      ])
      assert_eq(tsm_waiting(driver), [
        "own mine Host r1 due 4000 fence 0 {\"k\":1}", "own mine Host r2 due 4000 fence 0 {\"k\":1}",
      ])
    })
    // Without a hook there is nobody to store it, and the migration fails, as a dispatch does.
    css_on_both("tsm_none", async fn(driver) {
      let _ = tsm_installed(driver, [], engine=false)
      let v2 = tsm_controller(driver, tsm_schema([own]))
      let failed = css_outcome(async fn() raise Error {
        ctm_migrate(v2, batch_size)
      })
      assert_true(failed.contains("KeeperMissing"), msg=failed)
      assert_eq(tsm_waiting(driver), [])
    })
  }
}

///|
async test "a timer set in a migration that fails is gone with the row it is for, and set once when the migration goes on" {
  let rt : (String, @core.BindingTarget) = ("rt", ctm_column("Host", "n"))
  let r1 = "rt - Host r1 due 3000 fence 1 {}"
  let r2 = "rt - Host r2 due 3500 fence 1 {}"
  let faults : Array[
    (Int32?, () -> @migration.MigrationFaultInjector, Array[String]),
  ] = [
    (
      None,
      () => {
        @migration.MigrationFaultInjector::at_point(BeforeComputationApplied)
      },
      [],
    ),
    (
      None,
      () => {
        @migration.MigrationFaultInjector::at_point(AfterManifestWrittenInTx)
      },
      [],
    ),
    // One batch has been committed, with its row.
    (
      Some(1),
      () => @migration.MigrationFaultInjector::at_recompute_batch(batch_index=1),
      [r1],
    ),
    (
      Some(1),
      () => {
        @migration.MigrationFaultInjector::at_point(AfterManifestWrittenInTx)
      },
      [r1, r2],
    ),
  ]
  for i, case in faults {
    let (batch_size, fault, left) = case
    css_on_both("tsm_fault", async fn(driver) {
      let _ = tsm_installed(driver, [], engine=false)
      let v2 = tsm_controller(driver, tsm_schema([rt]))
      let engine = tsm_engine(v2)
      let computed = async fn() raise Error {
        driver
        .query("SELECT \"id\" FROM \"Host\" WHERE \"n\" IS NOT NULL", [])
        .length()
      }
      let failed = try {
        ctm_migrate(v2, batch_size, fault_injector=fault())
        false
      } catch {
        _ => true
      }
      assert_eq(
        (i, failed, tsm_waiting(driver), computed()),
        (i, true, left, left.length()),
      )
      ctm_migrate(v2, batch_size)
      assert_eq((i, tsm_waiting(driver)), (i, [r1, r2]))
      let _ = engine.drain_due_triggers(v2, now_ms=Some(5_000L))
      assert_eq(v2.find_records("Host").map(row => row.get("n")), [
        Some(css_int(5_000L)),
        Some(css_int(5_000L)),
      ])
    })
  }
}

///|
async test "a callback of a built-in computation sets a timer in a migration as in a dispatch, though there was no table for one" {
  let cases : Array[(String, @core.BindingTarget)] = [
    ("column", ctm_column("Host", "n")),
    ("rows", Entity("Made")),
  ]
  for computation in cases {
    for batch_size in ctm_batch_sizes {
      css_on_both("tsm_builtin", async fn(driver) {
        let _ = tsm_installed(driver, [], engine=false)
        assert_eq(tsm_waiting(driver), ["no table"])
        let v2 = tsm_controller(driver, tsm_schema([computation]))
        let _ = tsm_engine(v2)
        let migrated = css_outcome(async fn() raise Error {
          ctm_migrate(v2, batch_size)
        })
        assert_eq((computation.0, migrated), (computation.0, "accepted"))
        let made_anew = tsm_waiting(driver)
        assert_eq(made_anew.length(), 2)
        // The same rows, created where the computation is there already.
        css_on_both("tsm_dispatch", async fn(driver) {
          let _ = tsm_installed(driver, [computation])
          assert_eq(made_anew, tsm_waiting(driver))
        })
      })
    }
  }
}
