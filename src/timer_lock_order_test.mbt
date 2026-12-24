// The worker that fires a trigger, whoever writes the row the trigger is for, and whoever cancels,
// takes back or clears away triggers do not wait for each other in a circle: the row comes before
// its trigger in every transaction that locks both. Nothing here may be tried a second time, and
// no statement of any transaction may be ended by the database: a worker that is, and then finds
// that it has lost the trigger, reports nothing.
//
// These are scenarios on PostgreSQL only: on SQLite one transaction writes at a time.

///|
let tlo_once : @runtime.DispatchOptions = @runtime.DispatchOptions::new(
  max_retries=0,
)

///|
/// Returns once a transaction of this database waits for a lock another one holds.
async fn tlo_wait_until_blocked(
  db : &@driver.DatabaseDriver,
) -> Unit raise Error {
  for _ in 0..<500 {
    let rows = db.query(
      "SELECT 1 AS \"blocked\" FROM pg_stat_activity WHERE datname = current_database() AND wait_event_type = 'Lock'",
      [],
    )
    if rows.length() > 0 {
      return
    }
    @async.sleep(10)
  }
  fail("nothing waited for a lock")
}

///|
/// What fires for the row `j1`.
priv enum TloKind {
  Dispatches
  Patches
  TimerOfAComputation
}

///|
priv struct TloApp {
  meanwhile : TroMeanwhile
  ctrl : @runtime.Controller
  engine : @axiom.ScheduledTriggerEngine
}

///|
/// `expire` writes a `Note` of the row and the fence it fires for. `rearm` moves a `Job` on to the
/// next fence and to the deadline `to`, then does `after_writing`, still in its transaction.
async fn tlo_app(
  db : &@driver.DatabaseDriver,
  kind : TloKind,
  jobs : Int32,
  after_writing : async () -> Unit raise Error,
) -> TloApp raise Error {
  let timed = kind is TimerOfAComputation
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "tlo",
      entities=[
        @core.Entity::new(
          "Job",
          properties=[
            @core.Property::int("due_at", nullable=true),
            @core.Property::string("mark", nullable=true),
            @core.Property::string("timed", nullable=true),
            ..tro_fence_columns(),
          ],
        ),
        @core.Entity::new("Move", properties=[@core.Property::string("job")]),
        @core.Entity::new("Note", properties=[@core.Property::string("text")]),
        @core.Entity::new("CtCmd", properties=[
          @core.Property::string("mode"),
          @core.Property::string("host"),
        ]),
      ],
      interactions=[
        @core.Interaction::internal(
          name="expire",
          action=@core.Action::new("expire"),
        ),
        @core.Interaction::internal(
          name="rearm",
          action=@core.Action::new("rearm"),
        ),
      ],
      computation_bindings=if timed {
        [
          tro_fence_binding(),
          @core.ComputationBinding::new(
            id=Some("timed"),
            target=@core.BindingTarget::Property(record="Job", property="timed"),
            spec=@core.ComputationSpec::Custom(
              @core.CustomComputationSpec::new(name="tlo_timed"),
            ),
          ),
        ]
      } else {
        [tro_fence_binding()]
      },
      scheduled_triggers=if timed {
        []
      } else {
        [
          @core.ScheduledTriggerSpec::new(
            name="due",
            host_entity="Job",
            due_at_property="due_at",
            fence_property=Some("fence"),
            target_interaction=if kind is Dispatches {
              Some("expire")
            } else {
              None
            },
            on_due_patches=if kind is Patches {
              [
                @core.FieldPatchSpec::new(
                  property="mark",
                  expr=Literal(@core.JsonLiteral::new(Json::string("patched"))),
                ),
              ]
            } else {
              []
            },
          ),
        ]
      },
    ),
  ])
  let meanwhile : TroMeanwhile = { at_begin: None, conflicts: [], }
  let driver : TroDriver = { inner: db, meanwhile, }
  let clock = @runtime.ManualClock::new(initial_ms=1000L)
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    clock~,
    registry=@computations.builtin_computation_registry(),
  )
  if timed {
    ctrl.register_custom_computation_binding_factory("tlo_timed", fn(
      _id,
      target,
      _binding,
    ) {
      let handle : CtHandle = {
        target,
        other_ticks: Ref(0),
        on_command: async fn(ctx, mode, host) raise @runtime.RuntimeError {
          ctx.schedule_timer(
            host_id=Some(host),
            due_at_ms=if mode == "later" { 900_000L } else { 500L },
          )
        },
        on_timer: fn(_ctx, _timer, _current) {
          @runtime.ComputationOutput::Value(css_text("ticked"))
        },
      }
      handle
    })
  }
  let engine = @axiom.ScheduledTriggerEngine::new(schema, clock~)
  engine.attach(ctrl)
  ctrl.register_action("expire", async fn(writer, ctx) {
    let text = ctx.payload
      .get("record_id")
      .bind(@driver.SqlValue::as_text)
      .unwrap_or("?") +
      "@" +
      (match ctx.payload.get("generation_fence") {
        Some(Int(fence)) => fence.to_string()
        _ => "?"
      })
    let _ = writer.create_fact("Note", Map([("text", css_text(text))]))
  })
  ctrl.register_action("rearm", async fn(writer, ctx) {
    let id = ctx.payload.get("job").unwrap()
    let to = ctx.payload.get("to").unwrap()
    let job = @storage.MatchExp::Eq("id", id)
    guard writer.find_one("Job", job, for_update=true) is Some(_) else {
      return
    }
    let _ = writer.update_fact("Job", job, Map([("due_at", to)]))
    let _ = writer.create_fact("Move", Map([("job", id)]))
    after_writing()
    if timed {
      let _ = writer.create_fact(
        "CtCmd",
        Map([("mode", css_text("later")), ("host", id)]),
      )
    }
  })
  ctrl.setup()
  let writer = ctrl.test_writer(@test_support.TestCap::mint())
  for i in 0..<jobs {
    let id = css_text("j" + (i + 1).to_string())
    let _ = writer.create_fact(
      "Job",
      Map([("id", id), ("due_at", css_int(500L))]),
    )
    if timed {
      let _ = writer.create_fact(
        "CtCmd",
        Map([("mode", css_text("now")), ("host", id)]),
      )
    }
  }
  { meanwhile, ctrl, engine, }
}

///|
async fn TloApp::rearm(
  self : TloApp,
  job : String,
  to : Int64,
) -> Unit raise Error {
  let _ = self.ctrl.dispatch(
    "rearm",
    @runtime.InteractionContext::new(
      payload=Map([("job", css_text(job)), ("to", css_int(to))]),
    ),
    options=tlo_once.with_internal_credential(
      @runtime.InternalDispatchCredential::system("test"),
    ),
  )
}

///|
/// A transaction writes the row while a worker has the trigger, and arms the trigger again only
/// once the worker is waiting: for the row it does wait, with the trigger not yet locked.
async test "a worker that fires a trigger and a transaction that arms it again do not deadlock" {
  for kind in [TloKind::Dispatches, Patches, TimerOfAComputation] {
    let _ : Unit = @driver.with_isolated_pg_db("tlo_order", max_connections=8, async fn(
      pg,
    ) {
      let db : &@driver.DatabaseDriver = pg
      let written = Ref(false)
      let app = tlo_app(db, kind, 1, async fn() raise Error {
        written.val = true
        tlo_wait_until_blocked(db)
      })
      @async.with_task_group(async fn(group) {
        app.meanwhile.at_begin = Some(async fn() raise Error {
          let rows = db.query("SELECT \"status\" FROM \"_ScheduledTrigger_\"", [])
          if rows[0].get("status") != Some(css_text("leased")) {
            return false
          }
          app.meanwhile.at_begin = None
          group.spawn_bg(async fn() { app.rearm("j1", 900_000L) })
          while !written.val {
            @async.sleep(1)
          }
          true
        })
        let outcomes = app.engine.drain_due_triggers(app.ctrl, options=tlo_once)
        assert_true(written.val)
        assert_eq(outcomes.length(), 0)
      })
      assert_eq(app.meanwhile.conflicts, [])
      let triggers = app.engine.list_triggers(db)
      assert_eq(triggers.length(), 1)
      assert_eq(triggers[0].status, Pending)
      assert_eq(triggers[0].attempts, 0)
      assert_eq(triggers[0].due_at_ms, 900_000L)
      assert_eq(db.query("SELECT 1 AS \"one\" FROM \"Note\"", []).length(), 0)
    })
  }
}

///|
/// As above, for a timer on a link of a relation: the row of the link comes before the trigger.
async test "a worker that fires a timer on a link and a transaction that sets it again do not deadlock" {
  let _ : Unit = @driver.with_isolated_pg_db("tlo_link", max_connections=8, async fn(
    pg,
  ) {
    let db : &@driver.DatabaseDriver = pg
    let meanwhile : TroMeanwhile = { at_begin: None, conflicts: [], }
    let driver : TroDriver = { inner: db, meanwhile, }
    let link = Ref("")
    let written = Ref(false)
    let ticks = Ref(0)
    let write = async fn(
      ctx : @runtime.ComputationContext,
      text : String,
    ) raise @runtime.RuntimeError {
      let _ = ctx.update_owned_relation_by_id(
        "CtTie",
        link.val,
        Map([("p", css_text(text))]),
        [],
      )
    }
    let (ctrl, engine) = ct_controller(
      driver,
      ct_schema(@core.BindingTarget::Relation("CtTie")),
      target => {
        target,
        other_ticks: Ref(0),
        on_command: async fn(
          ctx,
          mode,
          _host,
        ) -> Unit raise @runtime.RuntimeError {
          if mode == "later" {
            write(ctx, "later")
            written.val = true
            tlo_wait_until_blocked(db) catch {
              err =>
                raise @runtime.RuntimeError::Unsupported(
                  Debug::to_repr(err).to_string(),
                )
            }
          } else {
            let row = ctx.create_owned_relation("CtTie", "a", "b", [])
            link.val = row.id().unwrap_or("")
          }
          ctx.schedule_timer(
            host_id=Some(link.val),
            due_at_ms=if mode == "later" { 900_000L } else { 500L },
          )
        },
        on_timer: async fn(
          ctx,
          _timer,
          _current,
        ) -> @runtime.ComputationOutput raise @runtime.RuntimeError {
          ticks.val += 1
          write(ctx, "ticked")
          @runtime.ComputationOutput::Mutations
        },
      },
    )
    let tw = ctrl.test_writer(@test_support.TestCap::mint())
    let _ = tw.create_fact("CtA", Map([("id", css_text("a"))]))
    let _ = tw.create_fact("CtB", Map([("id", css_text("b"))]))
    ct_command(ctrl, "now", "")
    @async.with_task_group(async fn(group) {
      meanwhile.at_begin = Some(async fn() raise Error {
        let rows = db.query("SELECT \"status\" FROM \"_ScheduledTrigger_\"", [])
        if rows[0].get("status") != Some(css_text("leased")) {
          return false
        }
        meanwhile.at_begin = None
        group.spawn_bg(async fn() { ct_command(ctrl, "later", "") })
        while !written.val {
          @async.sleep(1)
        }
        true
      })
      let outcomes = engine.drain_due_triggers(
        ctrl,
        now_ms=Some(1_000L),
        options=tlo_once,
      )
      assert_true(written.val)
      assert_eq(outcomes.length(), 0)
    })
    assert_eq(meanwhile.conflicts, [])
    assert_eq(ticks.val, 0)
    let triggers = engine.list_triggers(db)
    assert_eq(triggers.length(), 1)
    assert_eq(
      (triggers[0].status, triggers[0].attempts, triggers[0].due_at_ms),
      (Pending, 0, 900_000L),
    )
    assert_eq(ctrl.find_relations("CtTie").map(row => row.get("p")), [
      Some(css_text("later")),
    ])
  })
}

///|
/// Everybody at once, with leases that run out all the time. What is to be written for one fence of
/// one row is written at most once, and nobody fails.
async test "workers, writers, cancellations and cleanups run side by side without a deadlock" {
  let _ : Unit = @driver.with_isolated_pg_db("tlo_all", max_connections=10, async fn(
    pg,
  ) {
    let db : &@driver.DatabaseDriver = pg
    let jobs = 6
    let app = tlo_app(db, Dispatches, jobs, async fn() { @async.sleep(1) })
    let failures : Array[String] = []
    let fired = Ref(0)
    let drain = async fn(owner : String, now : Int64) raise Error {
      for
        outcome in app.engine.drain_due_triggers(
          app.ctrl,
          now_ms=Some(now),
          limit=3,
          lease_owner=owner,
          lease_timeout_ms=Some(1L),
          options=tlo_once,
        ) {
        match outcome {
          Fired(..) => fired.val += 1
          FailedRetry(error~, ..) | MovedToDeadLetter(error~, ..) =>
            failures.push(error)
          _ => ()
        }
      }
    }
    let rounds = 20
    let ids = Array::makei(jobs, i => "j" + (i + 1).to_string())
    @async.with_task_group(fn(group) {
      for owner in ["w1", "w2", "w3"] {
        group.spawn_bg(async fn() {
          for round in 0..<rounds {
            drain(owner, 1000L + round.to_int64() * 10L)
          }
        })
      }
      for odd in [0, 1] {
        group.spawn_bg(async fn() {
          for _ in 0..<rounds {
            for i, id in ids {
              if i % 2 == odd {
                app.rearm(id, 500L)
              }
            }
          }
        })
      }
      group.spawn_bg(async fn() {
        for round in 0..<rounds {
          let _ = app.engine.cancel_trigger(db, "spec:due:" + ids[round % jobs])
        }
      })
      group.spawn_bg(async fn() {
        for _ in 0..<rounds {
          let _ = app.engine.reclaim_expired_leases(db, now_ms=Some(9_000_000L))
          let _ = app.engine.cleanup_terminal_triggers(db)
        }
      })
    })
    for id in ids {
      app.rearm(id, 500L)
    }
    let _ = app.engine.reclaim_expired_leases(db, now_ms=Some(9_000_000L))
    for _ in 0..<jobs {
      drain("last", 10_000_000L)
    }
    assert_eq(app.meanwhile.conflicts, [])
    assert_eq(failures, [])
    let notes = db.query("SELECT \"text\" FROM \"Note\"", [])
    let once = db.query("SELECT DISTINCT \"text\" FROM \"Note\"", [])
    assert_eq(notes.length(), once.length())
    assert_eq(notes.length(), fired.val)
    // Each row ends at its last fence, which has been fired.
    for id in ids {
      let last = db.query(
        "SELECT \"fence\" FROM \"Job\" WHERE \"id\" = '" + id + "'",
        [],
      )
      guard last[0].get("fence") is Some(Int(fence)) else { fail("no fence") }
      assert_eq(fence, (rounds + 2).to_int64())
      let text = id + "@" + fence.to_string()
      assert_true(notes.any(row => row.get("text") == Some(css_text(text))))
    }
  })
}
