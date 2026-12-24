// A durable timer is of a computation on its target, as the state the
// computation keeps is. After a migration one that waits fires for the
// computation that set it, if that is still there on the same target, and is
// gone otherwise, whoever has the id then.
//
// Every scenario runs on SQLite and on PostgreSQL.

///|
/// A computation of an application: its id and its target.
priv struct CtmTimed {
  id : String
  target : @core.BindingTarget
}

///|
fn ctm_column(record : String, property : String) -> @core.BindingTarget {
  Property(record~, property~)
}

///|
/// The computations of `timed`, and `rt`, which is built in and has to tick
/// when `due` of its row has come.
fn ctm_schema(
  timed : Array[CtmTimed],
  version? : String,
  triggers~ : Array[@core.ScheduledTriggerSpec] = [],
) -> @core.Schema raise @core.SchemaError {
  let text = fn(name : String) { @core.Property::string(name, nullable=true) }
  let bindings = timed.map(c => {
    @core.ComputationBinding::new(
      id=Some(c.id),
      target=c.target,
      spec=Custom(@core.CustomComputationSpec::new(name="timed")),
      version~,
    )
  })
  bindings.push(
    @core.ComputationBinding::new(
      id=Some("rt"),
      target=ctm_column("Host", "n"),
      spec=RealTime(
        @core.RealTimeSpec::new(
          callback_name="now",
          next_recompute_name=Some("due"),
          attribute_query=["due"],
        ),
      ),
    ),
  )
  @core.Schema::compile([
    @core.SchemaModule::new(
      "ctm",
      entities=[
        @core.Entity::new("Host", properties=[
          text("a"),
          text("b"),
          text("c"),
          @core.Property::int("due"),
          @core.Property::int("n", nullable=true),
        ]),
        @core.Entity::new("Other", properties=[text("a")]),
        @core.Entity::new("CtCmd", properties=[
          @core.Property::string("mode"),
          @core.Property::string("host"),
        ]),
      ],
      dictionaries=[@core.RealDictionary::new("g", @core.ScalarType::String)],
      computation_bindings=bindings,
      scheduled_triggers=triggers,
    ),
  ])
}

///|
/// On a command with its id a computation writes a piece of state and sets two
/// timers. Of each of its own timers that fires it leaves a line in `received`.
fn ctm_controller(
  driver : &@driver.DatabaseDriver,
  schema : @core.Schema,
  received : Array[String],
) -> (@runtime.Controller, @axiom.ScheduledTriggerEngine) {
  let clock = @runtime.ManualClock::new(initial_ms=100L)
  let due = fn(deps : @computations.ResolvedDataDeps) -> Int64 {
    match deps.host_record() {
      Some(host) =>
        match host.get("due") {
          Some(Int(due)) => due
          _ => 0L
        }
      None => 0L
    }
  }
  let callbacks = @computations.ComputationCallbacks::new()
  callbacks.register_realtime_value("now", fn(_ctx, now, _deps) { css_int(now) })
  callbacks.register_realtime_next("due", fn(_ctx, now, deps) {
    if now < due(deps) {
      Some(due(deps))
    } else {
      None
    }
  })
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    clock~,
    registry=@computations.builtin_computation_registry(
      schema,
      callbacks=Some(callbacks),
    ),
  )
  ctrl.register_custom_computation_binding_factory("timed", fn(
    id,
    target,
    _binding,
  ) {
    CtHandle::{
      target,
      other_ticks: Ref(0),
      on_command: async fn(
        ctx,
        mode,
        host,
      ) -> Unit raise @runtime.RuntimeError {
        if mode == id {
          css_overwrite(ctx, Application(name="set"), css_text(id))
          let host_id : String? = if target is Global(_) {
            None
          } else {
            Some(host)
          }
          ctx.schedule_timer(host_id~, due_at_ms=1_000L)
          ctx.schedule_timer(host_id~, due_at_ms=2_000L, name=Some("late"))
        }
      },
      on_timer: fn(_ctx, timer, _current) {
        received.push(
          "\{id} on \{target.source_key()} \{timer.name.unwrap_or("-")}",
        )
        @runtime.ComputationOutput::Skip
      },
    }
  })
  let engine = @axiom.ScheduledTriggerEngine::new(schema, clock~)
  engine.attach(ctrl)
  (ctrl, engine)
}

///|
/// Migrates with every decision asked for approved as it is recommended.
async fn ctm_migrate(
  ctrl : @runtime.Controller,
  batch_size : Int32?,
  fault_injector? : @migration.MigrationFaultInjector,
  decided? : @migration.ComputationDecisionKind,
) -> Unit raise Error {
  let engine = @migration.MigrationEngine::new()
  // An asynchronous computation has no value for a row until it is asked.
  let handlers = @migration.MigrationHandlers::new(
    async_completion=Map([("later", _ => None)]),
  )
  let diff = engine.generate_migration_diff(ctrl, handlers~)
  let asked = diff.required_decisions.filter(asked => {
    !(decided is Some(StateOnly) && asked is AsyncCompletionHandler(..))
  })
  let decisions = asked.map(asked => {
    match asked {
      Computation(id~, data_context~, recommended_decision~, reason~) =>
        @migration.MigrationDecision::Computation(
          id~,
          data_context~,
          decision=decided.unwrap_or(recommended_decision),
          reason~,
        )
      ComputationTakeover(
        data_context~,
        computation_id~,
        target_type~,
        old_data_strategy~,
        expected_existing_count~,
        expected_host_count~,
        destructive_scope_ref~,
        reason~,
      ) =>
        ComputationTakeover(
          data_context~,
          computation_id~,
          target_type~,
          old_data_strategy~,
          expected_existing_count~,
          expected_host_count~,
          destructive_scope_ref~,
          reason~,
        )
      DestructiveScope(data_context~, record_name~, ids~, reason~) =>
        DestructiveScope(data_context~, record_name~, ids~, reason~)
      AsyncCompletionHandler(data_context~, reason~) =>
        AsyncCompletionHandler(data_context~, handler_ref="later", reason~)
      UnclaimedComputationState(computation_id~, data_context~, reason~, ..) =>
        UnclaimedComputationState(
          computation_id~,
          data_context~,
          decision=Discard,
          reason~,
        )
      other => fail(@debug.to_string(other))
    }
  })
  let _ = engine.migrate(
    ctrl,
    options=@migration.MigrationOptions::new(
      approved_diff=Some(@migration.approve_migration_diff(diff, decisions)),
      batch_size~,
      fault_injector~,
      handlers~,
    ),
  )
}

///|
/// The timers that wait: whose, which, for what row and when.
async fn ctm_waiting(
  driver : &@driver.DatabaseDriver,
) -> Array[String] raise Error {
  let out = driver
    .query(
      "SELECT \"trigger_key\", \"due_at_ms\" FROM \"_ScheduledTrigger_\" WHERE \"status\" IN ('pending', 'leased')",
      [],
    )
    .map(row => {
      let key = row.get("trigger_key").bind(@driver.SqlValue::as_text).unwrap()
      let due = match row.get("due_at_ms") {
        Some(Int(due)) => due
        _ => -1L
      }
      match @storage.ComputationTimer::from_key(key) {
        Some(timer) =>
          "\{timer.computation_id} \{timer.name.unwrap_or("-")} \{timer.host_id.unwrap_or("-")} \{due}"
        None => "\{key} \{due}"
      }
    })
  out.sort()
  out
}

///|
/// The installed version: `t` on `Host.a` and `u` on `Host.c` have set their
/// timers, and `rt` its own, for the row `r1`.
async fn ctm_installed(
  driver : &@driver.DatabaseDriver,
) -> @runtime.Controller raise Error {
  let received = []
  let (ctrl, _) = ctm_controller(
    driver,
    ctm_schema([
      { id: "t", target: ctm_column("Host", "a"), },
      { id: "u", target: ctm_column("Host", "c"), },
    ]),
    received,
  )
  let _ = @migration.MigrationEngine::new().setup(
    ctrl,
    options=@migration.SetupMigrationOptions::install(),
  )
  let writer = ctrl.test_writer(@test_support.TestCap::mint())
  let _ = writer.create_fact(
    "Host",
    Map([("id", css_text("r1")), ("due", css_int(3_000L))]),
  )
  let _ = writer.create_fact("Other", Map([("id", css_text("r1"))]))
  ct_command(ctrl, "t", "r1")
  ct_command(ctrl, "u", "r1")
  assert_eq(
    ctm_waiting(driver),
    ctm_sorted([
      "rt - r1 3000", "t - r1 1000", "t late r1 2000", "u - r1 1000", "u late r1 2000",
    ]),
  )
  ctrl
}

///|
fn ctm_sorted(texts : Array[String]) -> Array[String] {
  let out = texts.copy()
  out.sort()
  out
}

///|
let ctm_batch_sizes : Array[Int32?] = [None, Some(1)]

///|
async test "after a migration a timer that waits fires for the computation that set it on its target or for none" {
  let on = ctm_column
  let u : CtmTimed = { id: "u", target: on("Host", "c"), }
  let t2 : CtmTimed = { id: "t2", target: on("Host", "a"), }
  let t = fn(target : @core.BindingTarget) -> CtmTimed { { id: "t", target, } }
  let later : Array[(String, Array[CtmTimed])] = [
    ("renamed, another column", [t2, t(on("Host", "b")), u]),
    ("gone, another column", [t(on("Host", "b")), u]),
    ("renamed, the same row id in another record", [t2, t(on("Other", "a")), u]),
    ("renamed, an entry", [t2, t(Global("g")), u]),
    (
      "one column more",
      [t(Properties(record="Host", properties=["a", "b"])), u],
    ),
    ("renamed, no other", [t2, u]),
    ("gone, no other", [u]),
    (
      "two trade their ids",
      [{ id: "u", target: on("Host", "a"), }, t(on("Host", "c"))],
    ),
    (
      "nothing about it changes",
      [t(on("Host", "a")), u, { id: "v", target: on("Host", "b"), }],
    ),
  ]
  let wrong : Array[String] = []
  for case in later {
    let (name, timed) = case
    for batch_size in ctm_batch_sizes {
      for gap in [false, true] {
        css_on_both("ctm_moved", async fn(driver) {
          let what = "\{name}, batches \{batch_size is Some(_)}, a version between \{gap}, \{if driver.dialect() is Sqlite { "sqlite" } else { "pg" }}"
          let _ = ctm_installed(driver)
          if gap {
            // `t` is on no target, `u` stays.
            let (between, _) = ctm_controller(driver, ctm_schema([u]), [])
            ctm_migrate(between, batch_size)
          }
          let received = []
          let (ctrl, engine) = ctm_controller(
            driver,
            ctm_schema(timed),
            received,
          )
          if !(gap && name == "gone, no other") {
            ctm_migrate(ctrl, batch_size)
          }
          let expected = ["rt - r1 3000"]
          let fires = []
          for c in timed {
            if (c.id == "u" && c.target == u.target) ||
              (!gap && c.id == "t" && c.target == on("Host", "a")) {
              expected.push("\{c.id} - r1 1000")
              expected.push("\{c.id} late r1 2000")
              for which in ["-", "late"] {
                fires.push(
                  "\{c.id} on \{@runtime.ComputationTarget::of_binding_target(c.target).source_key()} \{which}",
                )
              }
            }
          }
          expected.sort()
          let waiting = ctm_waiting(driver)
          if waiting != expected {
            wrong.push("\{what}: waiting \{Debug::to_repr(waiting)}")
          }
          let _ = engine.drain_due_triggers(ctrl, now_ms=Some(5_000L))
          received.sort()
          fires.sort()
          if received != fires {
            wrong.push("\{what}: received \{Debug::to_repr(received)}")
          }
          if ctrl.find_records("Host")[0].get("n") != Some(css_int(5_000L)) {
            wrong.push("\{what}: rt did not tick")
          }
          // A computation sets its own timers after the migration as before.
          for c in timed {
            received.clear()
            ct_command(ctrl, c.id, "r1")
            let _ = engine.drain_due_triggers(ctrl, now_ms=Some(5_000L))
            received.sort()
            let own = ["-", "late"].map(which => {
              "\{c.id} on \{@runtime.ComputationTarget::of_binding_target(c.target).source_key()} \{which}"
            })
            if received != own {
              wrong.push(
                "\{what}: \{c.id} later received \{Debug::to_repr(received)}",
              )
            }
          }
        })
      }
    }
  }
  assert_eq(wrong, [])
}

///|
async test "a computation made anew on its target keeps its timers, and so do those that only look like one that moves" {
  for batch_size in ctm_batch_sizes {
    css_on_both("ctm_kept", async fn(driver) {
      let _ = ctm_installed(driver)
      // Copies of a timer of `t`: of ids near it, of a declared trigger by its
      // name, under the older key format, and one that has fired.
      let copy = async fn(
        key : String,
        kind : String,
        id : String,
        status : String,
      ) {
        let _ = driver.execute(
          "INSERT INTO \"_ScheduledTrigger_\" (\"trigger_key\", \"trigger_kind\", \"spec_name\", \"host_entity\", \"record_id\", \"generation_fence\", \"due_at_ms\", \"payload_json\", \"status\", \"attempts\", \"created_at_ms\", \"updated_at_ms\") VALUES ('\{key}', '\{kind}', '\{id}', 'Host', 'r1', 0, 1000, '{}', '\{status}', 0, 1, 1)",
          [],
        )
      }
      for id in ["T", "t:", "undeclared"] {
        let timer = @storage.ComputationTimer::{
          computation_id: id,
          name: None,
          host_id: Some("r1"),
        }
        copy(timer.key(), "realtime", id, "pending")
      }
      copy("spec:t:r1", "spec", "t", "pending")
      copy("t:r1", "realtime", "t", "pending")
      let fired = @storage.ComputationTimer::{
        computation_id: "t",
        name: Some("fired"),
        host_id: Some("r1"),
      }.key()
      copy(fired, "realtime", "t", "fired")
      let others = [
        "T - r1 1000", "rt - r1 3000", "spec:t:r1 1000", "t: - r1 1000", "t:r1 1000",
        "u - r1 1000", "u late r1 2000", "undeclared - r1 1000",
      ]
      let of_t = ["t - r1 1000", "t late r1 2000"]
      let check = async fn(timed : Array[CtmTimed], expected : Array[String]) {
        let trigger = @core.ScheduledTriggerSpec::new(
          name="t",
          host_entity="Host",
          due_at_property="due",
        )
        let schema = ctm_schema(timed, version="2", triggers=[trigger])
        let (ctrl, _) = ctm_controller(driver, schema, [])
        ctm_migrate(ctrl, batch_size)
        expected.sort()
        assert_eq(ctm_waiting(driver), expected)
      }
      let u : CtmTimed = { id: "u", target: ctm_column("Host", "c"), }
      // The version of both is another one, so both are made anew.
      check(
        [{ id: "t", target: ctm_column("Host", "a"), }, u],
        [..others, ..of_t],
      )
      // One of them is with a worker, which has not come back.
      let _ = driver.execute(
        "UPDATE \"_ScheduledTrigger_\" SET \"status\" = 'leased', \"lease_owner\" = 'w', \"lease_expires_at_ms\" = 1 WHERE \"spec_name\" = 't' AND \"due_at_ms\" = 2000",
        [],
      )
      check([{ id: "t", target: ctm_column("Host", "b"), }, u], others)
      // An id that is new, under which a timer has been left all the same.
      check(
        [
          { id: "t", target: ctm_column("Host", "b"), },
          u,
          { id: "undeclared", target: ctm_column("Host", "a"), },
        ],
        others.filter(timer => !timer.has_prefix("undeclared")),
      )
      // What has fired is a record of the past.
      assert_eq(
        driver
        .query(
          "SELECT \"status\" FROM \"_ScheduledTrigger_\" WHERE \"trigger_key\" = '\{fired}'",
          [],
        )
        .map(row => row.get("status")),
        [Some(css_text("fired"))],
      )
    })
  }
}

///|
async test "a migration that fails leaves the timers and the state of a computation both or neither, and goes on from there" {
  let faults : Array[(Int32?, () -> @migration.MigrationFaultInjector, Bool)] = [
    // All in one transaction: nothing has happened.
    (
      None,
      () => {
        @migration.MigrationFaultInjector::at_point(BeforeComputationApplied)
      },
      true,
    ),
    (
      None,
      () => {
        @migration.MigrationFaultInjector::at_point(AfterManifestWrittenInTx)
      },
      true,
    ),
    // In batches: they go in the first transaction, before any row is made.
    (
      Some(1),
      () => @migration.MigrationFaultInjector::at_recompute_batch(batch_index=1),
      false,
    ),
    (
      Some(1),
      () => {
        @migration.MigrationFaultInjector::at_point(AfterManifestWrittenInTx)
      },
      false,
    ),
  ]
  for i, case in faults {
    let (batch_size, fault, there) = case
    css_on_both("ctm_fault", async fn(driver) {
      let _ = ctm_installed(driver)
      let state = @storage.internal_state_namespace(Application, "t")
      let seen = async fn() -> (Bool, Bool) raise Error {
        let kept = driver
          .query("SELECT \"key\" FROM \"_RealDictionary_\"", [])
          .filter(row => {
            row
            .get("key")
            .bind(@driver.SqlValue::as_text)
            .unwrap()
            .has_prefix(state)
          })
        (
          ctm_waiting(driver).any(timer => timer.has_prefix("t ")),
          !kept.is_empty(),
        )
      }
      assert_eq(seen(), (true, true))
      let (ctrl, _) = ctm_controller(
        driver,
        ctm_schema([
          { id: "t", target: ctm_column("Host", "b"), },
          { id: "u", target: ctm_column("Host", "c"), },
        ]),
        [],
      )
      let failed = try {
        ctm_migrate(ctrl, batch_size, fault_injector=fault())
        false
      } catch {
        _ => true
      }
      assert_eq((i, failed, seen()), (i, true, (there, there)))
      ctm_migrate(ctrl, batch_size)
      assert_eq((i, seen()), (i, (false, false)))
      assert_eq(
        ctm_waiting(driver),
        ctm_sorted(["rt - r1 3000", "u - r1 1000", "u late r1 2000"]),
      )
    })
  }
}
