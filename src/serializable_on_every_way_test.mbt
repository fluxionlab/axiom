// A computation that has to run at Serializable is run at that on every way to it: a dispatch, the
// result of an asynchronous task, a timer, the setup, what is removed for its age, a tick, a write
// of a test. In a business transaction, which cannot be begun anew, it is refused.
//
// Two transactions at once: the first is held right before it commits until the second has ended
// or waits for it, so whether the second counts what the first wrote does not depend on time.

///|
/// Stops the first transaction that commits right before it does, once.
priv struct ScnHook {
  mut at_commit : (async () -> Unit raise Error)?
  /// commits to let by first
  mut skip : Int32
  /// the isolation of the transactions that committed
  committed : Array[@driver.IsolationLevel]
}

///|
priv struct ScnDriver {
  inner : &@driver.DatabaseDriver
  hook : ScnHook
}

///|
impl @driver.DatabaseDriver for ScnDriver with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.DatabaseDriver for ScnDriver with fn capabilities(self) {
  self.inner.capabilities()
}

///|
impl @driver.DatabaseDriver for ScnDriver with fn query(self, sql, params) {
  self.inner.query(sql, params)
}

///|
impl @driver.DatabaseDriver for ScnDriver with fn execute(self, sql, params) {
  self.inner.execute(sql, params)
}

///|
impl @driver.DatabaseDriver for ScnDriver with fn begin_transaction(
  self,
  isolation,
) {
  self.inner.begin_transaction(isolation)
}

///|
impl @driver.DatabaseDriver for ScnDriver with fn commit(self, tx) {
  if self.hook.at_commit is Some(_) && self.hook.skip > 0 {
    self.hook.skip -= 1
  } else if self.hook.at_commit is Some(act) {
    self.hook.at_commit = None
    act() catch {
      err => raise @driver.DriverError::Unsupported("hook: \{err}")
    }
  }
  let isolation = scn_isolation(tx)
  self.inner.commit(tx)
  self.hook.committed.push(isolation)
}

///|
impl @driver.DatabaseDriver for ScnDriver with fn rollback(self, tx) {
  self.inner.rollback(tx)
}

///|
impl @driver.DatabaseDriver for ScnDriver with fn close(self) {
  self.inner.close()
}

///|
/// What the database says, not the connection.
async fn scn_isolation(
  tx : &@driver.TransactionConn,
) -> @driver.IsolationLevel raise @driver.DriverError {
  if tx.dialect() is Sqlite {
    return Serializable
  }
  let rows = tx.query(
    "SELECT current_setting('transaction_isolation') AS \"l\"",
    [],
  )
  if rows[0].get("l") is Some(Text("serializable")) {
    Serializable
  } else {
    ReadCommitted
  }
}

///|
fn scn_int(v : @driver.SqlValue?) -> Int64 {
  match v {
    Some(Int(n)) => n
    Some(Float(f)) => f.to_int64()
    _ => 0L
  }
}

///|
fn scn_id(id : String) -> @storage.MatchExp {
  @storage.MatchExp::Eq("id", @driver.SqlValue::Text(id))
}

///|
/// What gives `total`, the sum of `Acc.out`, and has to run at Serializable.
priv enum ScnKind {
  Declared
  DataTrack
}

///|
fn scn_total(kind : ScnKind) -> @core.ComputationBinding {
  match kind {
    Declared =>
      @core.ComputationBinding::new(
        id=Some("total"),
        target=Global("total"),
        spec=Summation(
          @core.SummationSpec::new(record_name="Acc", value_field="out"),
        ),
        requires_serializable=true,
      )
    DataTrack =>
      @core.ComputationBinding::new(
        id=Some("total"),
        target=Global("total"),
        spec=Transform(
          @core.TransformSpec::new(
            track=DataTrack(record_name="Acc", attribute_query=["out"]),
            callback_name="total",
          ),
        ),
      )
  }
}

///|
fn scn_schema(
  kind : ScnKind,
  timers : Bool,
) -> @core.Schema raise @core.SchemaError {
  let bindings = [scn_total(kind)]
  if !timers {
    bindings.push(
      @core.ComputationBinding::new(
        id=Some("later"),
        target=Property(record="Acc", property="out"),
        spec=Custom(
          @core.CustomComputationSpec::new(
            name="later",
            attribute_query=["base"],
            async_config=Some(@core.AsyncConfig::new()),
          ),
        ),
      ),
    )
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "scn",
      entities=[
        @core.Entity::new("Acc", properties=[
          @core.Property::int("base"),
          @core.Property::int("out"),
        ]),
      ],
      dictionaries=[@core.RealDictionary::new("total", @core.ScalarType::Int)],
      interactions=[
        @core.Interaction::public(name="add", action=@core.Action::new("add")),
        @core.Interaction::public(
          name="remove",
          action=@core.Action::new("remove"),
        ),
      ],
      computation_bindings=bindings,
      scheduled_triggers=if timers {
        [
          @core.ScheduledTriggerSpec::new(
            name="due",
            host_entity="Acc",
            due_at_property="base",
            on_due_patches=[
              @core.FieldPatchSpec::new(
                property="out",
                expr=Literal(@core.JsonLiteral::new(Json::number(10.0))),
              ),
            ],
          ),
        ]
      } else {
        []
      },
    ),
  ])
}

///|
/// One of two processes of an application on the same database.
priv struct ScnApp {
  ctrl : @runtime.Controller
  hook : ScnHook
  tasks : @axiom.AsyncComputationEngine
  timers : @axiom.ScheduledTriggerEngine
}

///|
fn scn_app(
  schema : @core.Schema,
  db : &@driver.DatabaseDriver,
  timers : Bool,
) -> ScnApp raise Error {
  let hook : ScnHook = { at_commit: None, skip: 0, committed: [], }
  let clock = @runtime.ManualClock::new(initial_ms=1000L)
  let driver : ScnDriver = { inner: db, hook, }
  let ctrl = @runtime.Controller::new(schema, driver, clock~)
  let callbacks = @computations.ComputationCallbacks::new()
  callbacks.register_transform_property("total", (ctx, _r) => {
    let mut sum = 0L
    for r in ctx.find_records("Acc") {
      sum += scn_int(r.get("out"))
    }
    Some(@driver.SqlValue::Int(sum))
  })
  @computations.register_builtin_computations_on_controller(
    ctrl,
    callbacks=Some(callbacks),
  )
  ctrl.register_action("add", async fn(writer, ctx) {
    let _ = writer.create_fact("Acc", ctx.payload.to_map())
  })
  ctrl.register_action("remove", async fn(writer, ctx) {
    let id = ctx.payload.get("id").bind(@driver.SqlValue::as_text).unwrap()
    let _ = writer.delete_fact("Acc", scn_id(id))
  })
  let tasks = @axiom.AsyncComputationEngine::new()
  let timer_engine = @axiom.ScheduledTriggerEngine::new(schema, clock~)
  if timers {
    timer_engine.attach(ctrl)
  } else {
    tasks.register(
      @axiom.AsyncComputationDef::new(
        "later",
        Property(entity="Acc", property="out"),
        data_dep_sources=["Acc.base"],
        compute=(_ctx, _host) => Async(args=Json::null(), freshness_key=None),
        async_return=(_r, _result, _args) => Value(Int(10L)),
      ),
    )
    tasks.attach(ctrl)
  }
  { ctrl, hook, tasks, timers: timer_engine, }
}

///|
async fn ScnApp::add(self : ScnApp, id : String, base : Int64) -> Unit {
  let _ = self.ctrl.dispatch(
    "add",
    @runtime.InteractionContext::new(
      payload=Map([("id", Text(id)), ("base", Int(base))]),
    ),
  )
}

///|
#derive(Debug)
priv enum ScnStep {
  Result
  Timer
  Dispatch
}

///|
/// a1 and a2 wait for their result, or for the timer; a3 and a4 have it, and are removed.
async fn ScnApp::step(self : ScnApp, step : ScnStep, i : Int32) -> Unit {
  match step {
    Result => {
      let done = self.tasks.handle_async_return(
        self.ctrl,
        "later",
        i.to_int64() + 1L,
      )
      assert_true(done is Applied(..))
    }
    Timer => {
      let fired = self.timers.drain_due_triggers(
        self.ctrl,
        now_ms=Some(1000L),
        limit=1,
      )
      assert_true(fired is [Fired(..)])
    }
    Dispatch => {
      let _ = self.ctrl.dispatch(
        "remove",
        @runtime.InteractionContext::new(
          payload=Map([("id", Text("a\{4 - i}"))]),
        ),
      )
    }
  }
}

///|
/// What is wrong, if anything.
async fn scn_two_at_once(
  kind : ScnKind,
  one : ScnStep,
  other : ScnStep,
) -> String? {
  let mut wrong : String? = None
  let timers = one is Timer || other is Timer
  @driver.with_isolated_pg_db("scn", max_connections=4, async fn(pg) {
    let db : &@driver.DatabaseDriver = pg
    let schema = scn_schema(kind, timers)
    let first = scn_app(schema, db, timers)
    let second = scn_app(schema, db, timers)
    first.ctrl.setup()
    second.ctrl.setup_with_mode(@runtime.SetupMode::Attach)
    if timers {
      first.add("a3", 1L)
      first.add("a4", 1L)
      let _ = first.timers.drain_due_triggers(first.ctrl, now_ms=Some(100L))
      first.add("a1", 500L)
      first.add("a2", 500L)
    } else {
      for id in ["a1", "a2", "a3", "a4"] {
        first.add(id, 1L)
      }
      for id in 1L..<=4L {
        let _ = first.tasks.complete_task_as_worker(
          db,
          "later",
          id,
          Json::null(),
        )
      }
      for id in 3L..<=4L {
        let _ = first.tasks.handle_async_return(first.ctrl, "later", id)
      }
    }
    // The first transaction of a drain takes the trigger, the second fires it.
    first.hook.skip = if one is Timer { 1 } else { 0 }
    let done = Ref(false)
    @async.with_task_group(async fn(group) {
      first.hook.at_commit = Some(async fn() {
        group.spawn_bg(async fn() {
          second.step(other, 1)
          done.val = true
        })
        for _ in 0..<1000 {
          if done.val || scn_waits(db) {
            return
          }
          @async.sleep(5)
        }
        fail("the second transaction neither ended nor waited")
      })
      first.step(one, 0)
    })
    let mut want = 0L
    for r in first.ctrl.find_records("Acc") {
      want += scn_int(r.get("out"))
    }
    let got = scn_int(first.ctrl.get_global_value("total"))
    if got != want {
      wrong = Some(
        "\{@debug.to_string(one)}, \{@debug.to_string(other)}: total is \{got}, the rows give \{want}",
      )
    }
  })
  wrong
}

///|
async fn scn_waits(db : &@driver.DatabaseDriver) -> Bool raise Error {
  db
  .query(
    "SELECT 1 AS \"b\" FROM pg_stat_activity WHERE datname = current_database() AND wait_event_type = 'Lock'",
    [],
  )
  .length() >
  0
}

///|
async fn scn_all_pairs(kind : ScnKind) -> Unit {
  let wrong : Array[String] = []
  for pair in scn_pairs {
    if scn_two_at_once(kind, pair.0, pair.1) is Some(what) {
      wrong.push(what)
    }
  }
  assert_eq(wrong, [])
}

///|
let scn_pairs : Array[(ScnStep, ScnStep)] = [
  (Result, Result),
  (Result, Dispatch),
  (Dispatch, Result),
  (Timer, Timer),
  (Timer, Dispatch),
  (Dispatch, Timer),
  (Dispatch, Dispatch),
]

///|
async test "a computation declared Serializable counts what another transaction wrote, whichever way both come (PostgreSQL)" {
  scn_all_pairs(Declared)
}

///|
async test "a data-track Transform counts what another transaction wrote, whichever way both come (PostgreSQL)" {
  scn_all_pairs(DataTrack)
}

///|
/// Gives the propagation of a dispatch another change of `Acc`, which its plan does not foresee.
priv struct ScnAnotherWave {
  mut left : Int32
}

///|
impl @runtime.RuntimeHook for ScnAnotherWave with fn on_setup(
  _self,
  _storage,
  _driver,
) {

}

///|
impl @runtime.RuntimeHook for ScnAnotherWave with fn after_propagation_before_finalize(
  self,
  _ctx,
  _events,
) {
  if self.left == 0 {
    return []
  }
  self.left -= 1
  [
    @storage.RecordMutationEvent::new(
      kind=Create,
      record_name="Acc",
      record_id="none",
      record=Some(@storage.Record::new(fields=Map([("out", Int(0L))]))),
    ),
  ]
}

///|
impl @runtime.RuntimeHook for ScnAnotherWave with fn before_commit(
  _self,
  _tx,
  _events,
) {

}

///|
impl @runtime.RuntimeHook for ScnAnotherWave with fn after_commit(
  _self,
  _id,
  _events,
) {

}

///|
impl @runtime.RuntimeHook for ScnAnotherWave with fn on_async_scheduled(
  _self,
  _ctx,
  _id,
  _target,
  _host,
  _args,
) {

}

///|
/// `clock` runs at every tick; `out_total` counts what is there.
fn scn_ways_schema() -> @core.Schema raise @core.SchemaError {
  @core.Schema::compile([
    @core.SchemaModule::new(
      "scn_ways",
      entities=[
        @core.Entity::new(
          "Acc",
          properties=[@core.Property::int("at"), @core.Property::int("out")],
          retention=Some(
            @core.EntityRetention::Cap(
              partition_by=[],
              retain_latest=1,
              order_by=["at"],
              ttl=None,
            ),
          ),
        ),
        @core.Entity::new("Note", properties=[@core.Property::string("text")]),
      ],
      dictionaries=[
        @core.RealDictionary::new("total", @core.ScalarType::Int),
        @core.RealDictionary::new("clock", @core.ScalarType::Int),
      ],
      interactions=[
        @core.Interaction::public(
          name="note",
          action=@core.Action::new("note", kind=Create),
          data=Some(@core.Data::new("Note")),
        ),
      ],
      computation_bindings=[
        scn_total(Declared),
        @core.ComputationBinding::new(
          id=Some("clock"),
          target=Global("clock"),
          spec=RealTime(@core.RealTimeSpec::new(callback_name="clock")),
          requires_serializable=true,
        ),
      ],
    ),
  ])
}

///|
async fn scn_every_way(db : &@driver.DatabaseDriver) -> Unit {
  let schema = scn_ways_schema()
  let hook : ScnHook = { at_commit: None, skip: 0, committed: [], }
  let driver : ScnDriver = { inner: db, hook, }
  let ctrl = @runtime.Controller::new(schema, driver)
  let callbacks = @computations.ComputationCallbacks::new()
  callbacks.register_realtime_value("clock", (_ctx, now, _host) => Int(now))
  @computations.register_builtin_computations_on_controller(
    ctrl,
    callbacks=Some(callbacks),
  )
  let wave : ScnAnotherWave = { left: 0, }
  ctrl.register_hook(wave)
  let seen : Array[String] = []
  let see = async fn(way : String, run : async () -> Unit) {
    hook.committed.clear()
    run()
    let at = hook.committed.map(l => if l is Serializable { "S" } else { "RC" })
    seen.push("\{way} \{at.join(",")}")
  }
  see("setup", () => ctrl.setup())
  let w = ctrl.test_writer(@test_support.TestCap::mint())
  see("create", async fn() {
    let _ = w.create_fact("Acc", Map([("at", Int(1L)), ("out", Int(1L))]))
  })
  see("create", async fn() {
    let _ = w.create_fact("Acc", Map([("at", Int(2L)), ("out", Int(2L))]))
  })
  see("retention", async fn() { let _ = ctrl.maintain_entity_retention() })
  see("tick", async fn() { let _ = ctrl.recompute_time_dependent() })
  let note = async fn() {
    let _ = ctrl.dispatch(
      "note",
      @runtime.InteractionContext::new(payload=Map([("text", Text("t"))])),
    )
  }
  let none_of_both = async fn() {
    let _ = w.create_fact("Note", Map([("text", Text("t"))]))
  }
  if db.dialect() is Postgres {
    see("neither", none_of_both)
  }
  // The hook runs again with the attempt that is made at Serializable.
  wave.left = 2
  see("dispatch", note)
  wave.left = 0
  assert_eq(scn_int(ctrl.get_global_value("total")), 2L)
  let mut want = [
    "setup S", "create S", "create S", "retention S", "tick S", "dispatch S",
  ]
  if db.dialect() is Postgres {
    want = [
      "setup S", "create S", "create S", "retention S", "tick S", "neither RC", "dispatch S",
    ]
  }
  assert_eq(seen, want)
  // A business transaction is the application's: it is not run a second time.
  let runs = Ref(0)
  wave.left = 1
  let refused = try {
    let _ = ctrl.run_in_business_transaction(
      @runtime.BusinessTransactionOptions::new(name="bt"),
      async fn(bt) {
        runs.val += 1
        let _ = bt.dispatch(
          "note",
          @runtime.InteractionContext::new(payload=Map([("text", Text("t"))])),
        )
      },
    )
    false
  } catch {
    @runtime.RuntimeError::InsufficientIsolation(
      interaction="note",
      required=Serializable,
      actual=ReadCommitted,
      ..
    ) => true
    err => raise err
  }
  wave.left = 0
  assert_eq(refused, db.dialect() is Postgres)
  assert_eq(runs.val, 1)
}

///|
async test "every way to a computation that needs Serializable commits at it (SQLite)" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  scn_every_way(db)
  db.close()
}

///|
async test "every way to a computation that needs Serializable commits at it (PostgreSQL)" {
  @driver.with_isolated_pg_db("scnw", max_connections=4, async fn(pg) {
    scn_every_way(pg)
  })
}

///|
/// The result of an asynchronous computation is written without a propagation of its own.
async fn scn_own_result(db : &@driver.DatabaseDriver) -> Unit {
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "scn_own",
      entities=[
        @core.Entity::new("Acc", properties=[
          @core.Property::int("base"),
          @core.Property::int("out"),
        ]),
      ],
      interactions=[
        @core.Interaction::public(name="add", action=@core.Action::new("add")),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("later"),
          target=Property(record="Acc", property="out"),
          spec=Custom(
            @core.CustomComputationSpec::new(
              name="later",
              attribute_query=["base"],
              async_config=Some(@core.AsyncConfig::new()),
            ),
          ),
          requires_serializable=true,
        ),
      ],
    ),
  ])
  let app = scn_app(schema, db, false)
  app.ctrl.setup()
  app.add("a1", 1L)
  let _ = app.tasks.complete_task_as_worker(db, "later", 1L, Json::null())
  app.hook.committed.clear()
  assert_true(
    app.tasks.handle_async_return(app.ctrl, "later", 1L) is Applied(..),
  )
  assert_eq(app.hook.committed.map(l => l is Serializable), [true])
  assert_eq(app.ctrl.find_records("Acc").map(r => scn_int(r.get("out"))), [10L])
}

///|
async test "the result of an asynchronous computation that needs Serializable is written at it (SQLite)" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  scn_own_result(db)
  db.close()
}

///|
async test "the result of an asynchronous computation that needs Serializable is written at it (PostgreSQL)" {
  @driver.with_isolated_pg_db("scno", max_connections=4, async fn(pg) {
    scn_own_result(pg)
  })
}

///|
/// `heard` reads the event rows of `hear` only, and computes anew whatever wakes it. The plan
/// begins `note` at ReadCommitted for that.
async fn scn_event_of_another(db : &@driver.DatabaseDriver) -> Unit {
  let act = fn(name) {
    @core.Interaction::public(
      name~,
      action=@core.Action::new(name, kind=Create),
      data=Some(@core.Data::new("Note")),
      persistence=TransactionalAudit(
        capture_result_ids=false,
        retention_ttl_ms=None,
      ),
    )
  }
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "scn_heard",
      entities=[
        @core.Entity::new("Note", properties=[@core.Property::string("text")]),
      ],
      dictionaries=[@core.RealDictionary::new("heard", @core.ScalarType::Int)],
      interactions=[act("hear"), act("note")],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("heard"),
          target=Global("heard"),
          spec=Custom(
            @core.CustomComputationSpec::new(name="heard", data_deps=[
              @core.DataDepSpec::new(
                "events",
                RecordDep(
                  record_name=@core.interaction_event_entity_name,
                  attribute_query=["interaction_name"],
                  match_exp=Some(
                    @core.BoolExp::atom(
                      "interaction_name",
                      @core.MatchOp::eq(Json::string("hear")),
                    ),
                  ),
                ),
              ),
            ]),
          ),
          requires_serializable=true,
        ),
      ],
    ),
  ])
  let ctrl = @runtime.Controller::new(schema, db)
  let runs = Ref(0)
  let callbacks = @computations.ComputationCallbacks::new()
  callbacks.register_custom_handlers(
    "heard",
    @computations.CustomComputationHandlers::new(
      compute_full=Some((ctx, _host, _deps) => {
        runs.val += 1
        let rows = ctx.find_records(
          @core.interaction_event_entity_name,
          match_exp=@storage.MatchExp::Eq("interaction_name", Text("hear")),
        )
        Value(Int(rows.length().to_int64()))
      }),
    ),
  )
  @computations.register_builtin_computations_on_controller(
    ctrl,
    callbacks=Some(callbacks),
  )
  ctrl.setup()
  runs.val = 0
  let seen : Array[String] = []
  for name in ["note", "hear", "note"] {
    let r = ctrl.dispatch(
      name,
      @runtime.InteractionContext::new(payload=Map([("text", Text("t"))])),
    )
    seen.push(
      "\{name} \{@debug.to_string(r.isolation)} \{r.attempts}, run \{runs.val}, heard \{scn_int(ctrl.get_global_value("heard"))}",
    )
  }
  assert_eq(seen, [
    "note ReadCommitted 1, run 0, heard 0", "hear Serializable 1, run 1, heard 1",
    "note ReadCommitted 1, run 1, heard 1",
  ])
}

///|
async test "a computation that needs Serializable is not run for the event of an interaction it does not read (SQLite)" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  scn_event_of_another(db)
  db.close()
}

///|
async test "a computation that needs Serializable is not run for the event of an interaction it does not read (PostgreSQL)" {
  @driver.with_isolated_pg_db("scne", max_connections=4, async fn(pg) {
    scn_event_of_another(pg)
  })
}
