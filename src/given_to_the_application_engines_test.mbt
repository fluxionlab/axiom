// What the engines give to the application, and what they take from it: a function that is given
// something decides nothing by changing it, a commit that has been made is reported as made
// whatever a hook says to it, and a list is what it was when the engine was called.
//
// Every case runs on SQLite and on PostgreSQL. `GtaHook` and the row texts are those of
// `given_to_the_application_test.mbt`, the timer is that of `timer_target_runs_once_test.mbt`.
// New fields are looked at through their text, so that the file also compiles before they existed.

///|
/// Refuses every commit it is told of.
priv struct GteRefusing {
  busy : Bool
}

///|
impl @runtime.RuntimeHook for GteRefusing with fn on_setup(_self, _s, _d) {
  ()
}

///|
impl @runtime.RuntimeHook for GteRefusing with fn before_commit(
  _self,
  _tx,
  _events,
) {
  ()
}

///|
impl @runtime.RuntimeHook for GteRefusing with fn after_commit(
  self,
  _op,
  _events,
) {
  if self.busy {
    raise @runtime.RuntimeError::Driver(ConnectionBusy("no place for it"))
  }
  raise @runtime.RuntimeError::ActionFailed(
    interaction="-",
    message="no place for it",
  )
}

///|
impl @runtime.RuntimeHook for GteRefusing with fn on_async_scheduled(
  _self,
  _ctx,
  _comp_id,
  _target,
  _host_id,
  _payload,
) {
  ()
}

///|
fn gte_outcome(outcomes : Array[@axiom.DrainTriggerOutcome]) -> String {
  let names = outcomes.map(outcome => {
    match outcome {
      Fired(..) => "Fired"
      StaleFenceSkipped(..) => "StaleFenceSkipped"
      FailedRetry(..) => "FailedRetry"
      MovedToDeadLetter(..) => "MovedToDeadLetter"
      Rescheduled(..) => "Rescheduled"
    }
  })
  // Of a busy connection, as of any error of the framework, only the name of the error is told
  let told = @debug.to_string(outcomes).contains("after_commit")
  names.join(",") + (if told { " and an error" } else { "" })
}

///|
async test "given: a timer that has fired is told as fired, with the errors of what ran after the commit" {
  let actual : Array[String] = []
  let wanted : Array[String] = []
  for way in [(false, false), (false, true), (true, false), (true, true)] {
    let (patched, busy) = way
    let name = "patched \{patched}, busy \{busy}: "
    let said = rcl_on_both("gte_fired", async fn(db) {
      let app = tro_app(
        db,
        { interaction: true, event_source: false, },
        patched~,
      )
      app.ctrl.register_hook(GteRefusing::{ busy, })
      let first = gte_outcome(app.engine.drain_due_triggers(app.ctrl))
      let row = app.trigger().0
      let next = gte_outcome(app.engine.drain_due_triggers(app.ctrl))
      "\{first}, row \{row}, notes \{app.rows("Note")}, then [\{next}]"
    })
    actual.push(name + said)
    wanted.push(name + "Fired and an error, row fired, notes 1, then []")
  }
  assert_eq(actual, wanted)
}

///|
/// Before, the deferral was handed over in `after_dispatch_context`, under a name of its own that
/// any of these functions could write or take away.
async test "given: only the action defers a timer" {
  let reserved = "__axiom_scheduled_trigger_defer_due_at_ms"
  for way in ["after_dispatch", "post_commit", "taken away"] {
    let actual = rcl_on_both("gte_defer", async fn(db) {
      let app = tro_app(db, { interaction: true, event_source: false, })
      match way {
        "after_dispatch" =>
          app.ctrl.register_after_dispatch("expire", _c => {
            Map([(reserved, Json::string("9000"))])
          })
        "post_commit" =>
          app.ctrl.register_post_commit("expire", c => {
            c.after_dispatch_context.set(reserved, Json::string("9000"))
            None
          })
        _ => {
          app.expire.also = Some(writer => writer.defer_scheduled_trigger(9000L))
          app.ctrl.register_post_commit("expire", c => {
            c.after_dispatch_context.clear()
            None
          })
        }
      }
      let outcome = gte_outcome(app.engine.drain_due_triggers(app.ctrl))
      "\{outcome}, row \{app.trigger().0}"
    })
    assert_eq(
      (way, actual),
      (
        way,
        if way == "taken away" {
          "Rescheduled, row pending"
        } else {
          "Fired, row fired"
        },
      ),
    )
  }
}

///|
/// `Doc.token`, which is secret, is computed by a task.
async fn gte_docs(
  db : &@driver.DatabaseDriver,
) -> (@runtime.Controller, @async_computations.AsyncComputationEngine) raise Error {
  let config = @core.AsyncConfig::new()
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "gte",
      entities=[
        @core.Entity::new("Doc", properties=[
          @core.Property::string("title"),
          @core.Property::string("token", nullable=true, sensitivity=Secret),
        ]),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("tokens"),
          target=Property(record="Doc", property="token"),
          spec=Custom(
            @core.CustomComputationSpec::new(
              name="tokens",
              data_deps=[
                @core.DataDepSpec::new(
                  "read",
                  RecordDep(
                    record_name="Doc",
                    attribute_query=["title"],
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
  let ctrl = @runtime.Controller::new(
    schema,
    db,
    registry=@runtime.ComputationRegistry::new(),
  )
  let engine = @async_computations.AsyncComputationEngine::new()
  engine.register(
    @async_computations.AsyncComputationDef::new(
      "tokens",
      Property(entity="Doc", property="token"),
      config~,
      data_dep_sources=["Doc.title"],
      watched_properties=Map([("Doc", ["title"])]),
      resolve_target_ids=Some((_ctx, event) => [event.record_id]),
      compute=(_ctx, _host_id) => Async(args=Json::null(), freshness_key=None),
      async_return=async fn(rctx, _result, _args) {
        rctx.comp_ctx.update_owned_property(
          "Doc",
          rctx.host_id.unwrap(),
          "token",
          rcl_text("hidden"),
          [],
        )
        Mutations
      },
    ),
  )
  engine.attach(ctrl)
  ctrl.setup()
  let writer = ctrl.test_writer(@test_support.TestCap::mint())
  for id in ["a", "b"] {
    let _ = writer.create_fact(
      "Doc",
      Map([("id", rcl_text(id)), ("title", rcl_text(id))]),
    )
  }
  (ctrl, engine)
}

///|
async fn gte_deliver(
  db : &@driver.DatabaseDriver,
  ctrl : @runtime.Controller,
  engine : @async_computations.AsyncComputationEngine,
) -> String raise Error {
  let said : Array[String] = []
  for task in engine.list_tasks(db, "tokens") {
    let _ = engine.complete_task_as_worker(
      db,
      "tokens",
      task.id,
      Json::string("r"),
    )
    try engine.handle_async_return(ctrl, "tokens", task.id) catch {
      _ => said.push("raised")
    } noraise {
      outcome => {
        if @debug.to_string(outcome).contains("no place for it") {
          said.push("told")
        }
        said.push(if outcome is Applied(..) { "Applied" } else { "Skipped" })
      }
    }
  }
  for task in engine.list_tasks(db, "tokens") {
    said.push(@debug.to_string(task.status))
  }
  said.join(" ")
}

///|
async test "given: each hook is given its own of what an async result wrote, without the secret columns" {
  let actual = rcl_on_both("gte_async", async fn(db) {
    let (ctrl, engine) = gte_docs(db)
    let seen : Array[String] = []
    for n in 1..<=2 {
      ctrl.register_hook(
        GtaHook::new(after_commit=(_op, events) => {
          seen.push("\{n} \{gta_rows(events)}")
          gta_spoil(events)
        }),
      )
    }
    gte_deliver(db, ctrl, engine) + "\n" + seen.join("\n")
  })
  assert_eq(
    actual,
    (
      #|Applied Applied Applied Applied
      #|1 Doc/2 changed
      #|2 Doc/2 changed
      #|1 Doc/2 changed
      #|2 Doc/2 changed
    ),
  )
}

///|
async test "given: an async result that has been applied is told as applied where a hook refuses the commit" {
  let actual = rcl_on_both("gte_applied", async fn(db) {
    let (ctrl, engine) = gte_docs(db)
    ctrl.register_hook(GteRefusing::{ busy: false, })
    gte_deliver(db, ctrl, engine)
  })
  assert_eq(actual, "told Applied told Applied Applied Applied")
}

///|
/// Before, the worker counted a failed attempt, and called the process again later.
async test "given: a worker is done with an external process where a hook refuses the commit" {
  let actual = rcl_on_both("gte_worker", async fn(db) {
    let schema = @core.Schema::compile([
      @core.SchemaModule::new(
        "gte_worker",
        entities=[
          @core.Entity::new("Job", properties=[
            @core.Property::string("status", nullable=true),
            @core.Property::int(
              "fence",
              default_value=Some(
                @core.DefaultValueSpec::literal(Json::number(0)),
              ),
            ),
          ]),
        ],
        interactions=[
          @core.Interaction::internal(
            name="Queue",
            action=@core.Action::new("Queue", kind=Custom("Queue")),
          ),
        ],
        external_processes=[
          @core.ExternalProcessSpec::new(
            name="render",
            host_entity="Job",
            attempt_fence_property="fence",
            outbox_topic="render",
            state_property=Some("status"),
            trigger_state=Some("queued"),
            co_owned_properties=["status"],
            on_completed=[
              @core.FieldPatchSpec::new(
                property="status",
                expr=OutcomePath("status"),
              ),
            ],
          ),
        ],
      ),
    ])
    let managed = @axiom.new_managed_controller(schema, db)
    managed.setup()
    let ctrl = managed.controller
    ctrl.register_action("Queue", async fn(writer, _ctx) {
      let _ = writer.create_fact("Job", Map([("id", rcl_text("j"))]))
      let _ = writer.update_fact(
        "Job",
        And(Eq("id", rcl_text("j")), Eq("fence", Int(0L))),
        Map([("status", rcl_text("queued"))]),
      )
    })
    let _ = managed.dispatch_internal(
      "Queue",
      @runtime.InteractionContext::new(),
    )
    ctrl.register_hook(GteRefusing::{ busy: false, })
    let worker = managed.new_worker(
      config=@async_computations.ManagedWorkerConfig::new(worker_id="w"),
    )
    let mut calls = 0
    worker.register_external_process_handler("render", _command => {
      calls += 1
      Completed(Map([("status", Json::string("done"))]))
    })
    let report = worker.poll_outbox_once()
    let told = @debug.to_string(report.external_process_outcomes).contains(
      "no place for it",
    )
    // Long after any time to wait before the next attempt
    let _ = worker.poll_outbox_once(now_ms=Some(ctrl.now_ms() + 864000000L))
    let status = @debug.to_string(ctrl.find_records("Job")[0].get("status"))
    "acked \{report.outbox_acked}, failed \{report.outbox_failed}, told \{told}, calls \{calls}, \{status}"
  })
  assert_eq(
    actual, "acked 1, failed 0, told true, calls 1, Some(Text(\"done\"))",
  )
}

///|
/// The callback of the cleanup empties the list it is given; a hook refuses the commit.
async test "given: the report of a cleanup counts what was removed" {
  let actual = rcl_on_both("gte_cleanup", async fn(db) {
    let (ctrl, engine) = gte_docs(db)
    let _ = gte_deliver(db, ctrl, engine)
    ctrl.register_hook(GteRefusing::{ busy: false, })
    let reports = engine.cleanup_async_tasks(
      ctrl,
      on_tasks_deleted=Some(c => c.deleted_tasks.clear()),
    )
    let told = @debug.to_string(reports).contains("no place for it")
    let left = engine.list_tasks(db, "tokens").length()
    let removed = reports.map(report => report.removed.to_string()).join(",")
    "removed \{removed}, told \{told}, left \{left}"
  })
  assert_eq(actual, "removed 2, told true, left 0")
}

///|
/// A cleanup of two tables. The callback of the first changes how long to wait before a second try,
/// and the first try of the second has a conflict.
async test "given: a cleanup waits as long as it was told when it was called" {
  let actual = rcl_on_both("gte_waits", async fn(db) {
    let names = ["first", "second"]
    let config = @core.AsyncConfig::new()
    let schema = @core.Schema::compile([
      @core.SchemaModule::new(
        "gte_waits",
        entities=[
          @core.Entity::new(
            "Doc",
            properties=[
              @core.Property::string("title"),
              ..names.map(name => @core.Property::string(name, nullable=true)),
            ],
          ),
        ],
        computation_bindings=names.map(name => {
          @core.ComputationBinding::new(
            id=Some(name),
            target=Property(record="Doc", property=name),
            spec=Custom(
              @core.CustomComputationSpec::new(
                name~,
                data_deps=[
                  @core.DataDepSpec::new(
                    "read",
                    RecordDep(
                      record_name="Doc",
                      attribute_query=["title"],
                      match_exp=None,
                    ),
                  ),
                ],
                async_config=Some(config),
              ),
            ),
          )
        }),
      ),
    ])
    let ctrl = @runtime.Controller::new(
      schema,
      db,
      registry=@runtime.ComputationRegistry::new(),
    )
    let engine = @async_computations.AsyncComputationEngine::new()
    for name in names {
      engine.register(
        @async_computations.AsyncComputationDef::new(
          name,
          Property(entity="Doc", property=name),
          config~,
          data_dep_sources=["Doc.title"],
          watched_properties=Map([("Doc", ["title"])]),
          resolve_target_ids=Some((_ctx, event) => [event.record_id]),
          compute=(_ctx, _host_id) => {
            Async(args=Json::null(), freshness_key=None)
          },
          async_return=(_ctx, _result, _args) => Value(rcl_text("r")),
        ),
      )
    }
    engine.attach(ctrl)
    ctrl.setup()
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact("Doc", Map([("title", rcl_text("a"))]))
    for name in names {
      for task in engine.list_tasks(db, name) {
        let _ = engine.complete_task_as_worker(
          db,
          name,
          task.id,
          Json::string("r"),
        )
        let _ = engine.handle_async_return(ctrl, name, task.id)
      }
    }
    let waits = [0]
    let mut calls = 0
    let removed = @async.with_timeout_opt(20000, async fn() {
      engine
      .cleanup_async_tasks(
        ctrl,
        options=@runtime.DispatchOptions::new(retry_backoff_ms=waits),
        on_tasks_deleted=Some(_ctx => {
          calls += 1
          waits[0] = 3600000
          if calls == 2 {
            raise @runtime.RuntimeError::RetryableWriteConflict(reason="again")
          }
        }),
      )
      .map(report => report.removed.to_string())
      .join(",")
    })
    "removed \{removed.unwrap_or("nothing in time")}, calls \{calls}"
  })
  assert_eq(actual, "removed 1,1, calls 3")
}

///|
/// Items of two persons, in batches of one row, and the row of the event of a dispatch.
async test "given: a retention run and an erasure are done to the end where a hook refuses each commit" {
  let actual = rcl_on_both("gte_retention", async fn(db) {
    let app = gta_app(db)
    let _ = app.ctrl.dispatch(
      "Retitle",
      @runtime.InteractionContext::new(payload=gta_payload()),
    )
    app.ctrl.register_hook(GteRefusing::{ busy: false, })
    let told = async fn(
      name : String,
      run : async () -> String raise Error,
    ) -> String {
      let text = run() catch { err => "raised " + @debug.to_string(err) }
      if text.has_prefix("raised ") {
        "\{name} raised"
      } else if text.contains("no place for it") {
        "\{name} told"
      } else {
        "\{name} silent"
      }
    }
    let erasure = told("erasure", async fn() {
      @debug.to_string(app.ctrl.erase_subject("Person", "bob", Erase))
    })
    app.clock.set(1000000L)
    let retention = told("retention", async fn() {
      @debug.to_string(app.ctrl.maintain_entity_retention(batch_size=Some(1)))
    })
    let counts : Array[String] = []
    for table in ["Person", "Item", "_InteractionEvent_"] {
      let rows = db.query("SELECT 1 AS \"one\" FROM \"\{table}\"", [])
      counts.push(rows.length().to_string())
    }
    "\{erasure}, \{retention}, left \{counts.join(" ")}"
  })
  assert_eq(actual, "erasure told, retention told, left 1 0 0")
}

///|
/// The list is changed when the driver of the application begins the transaction of the claim.
async test "given: a claim is of the topics it was asked for" {
  let actual = rcl_on_both("gte_topics", async fn(db) {
    let app = tro_app(
      db,
      { interaction: true, event_source: true, },
      keyed=true,
    )
    let _ = app.engine.drain_due_triggers(app.ctrl)
    let topics = ["expired"]
    app.meanwhile.at_begin = Some(() => {
      topics[0] = "rung"
      true
    })
    let outbox = @axiom.OutboxEngine::new(
      app.ctrl.schema,
      clock=@runtime.ManualClock::new(initial_ms=1000L),
    )
    let claimed = outbox.claim_outbox_batch(
      TroDriver::{ inner: db, meanwhile: app.meanwhile, },
      "worker",
      topics=Some(topics),
    )
    "\{claimed.map(entry => entry.topic).join(",")}, by then \{topics[0]}"
  })
  assert_eq(actual, "expired, by then rung")
}

///|
/// A driver that changes what it was asked with when it is asked for its dialect.
priv struct GteDriver {
  inner : &@driver.DatabaseDriver
  mut at_dialect : () -> Unit
  at_query : () -> Unit
}

///|
impl @driver.DatabaseDriver for GteDriver with fn dialect(self) {
  (self.at_dialect)()
  self.inner.dialect()
}

///|
impl @driver.DatabaseDriver for GteDriver with fn capabilities(self) {
  self.inner.capabilities()
}

///|
impl @driver.DatabaseDriver for GteDriver with fn query(self, sql, params) {
  let rows = self.inner.query(sql, params)
  (self.at_query)()
  rows
}

///|
impl @driver.DatabaseDriver for GteDriver with fn execute(self, sql, params) {
  self.inner.execute(sql, params)
}

///|
impl @driver.DatabaseDriver for GteDriver with fn begin_transaction(
  self,
  isolation,
) {
  self.inner.begin_transaction(isolation)
}

///|
impl @driver.DatabaseDriver for GteDriver with fn commit(self, tx) {
  self.inner.commit(tx)
}

///|
impl @driver.DatabaseDriver for GteDriver with fn rollback(self, tx) {
  self.inner.rollback(tx)
}

///|
impl @driver.DatabaseDriver for GteDriver with fn close(self) {
  self.inner.close()
}

///|
impl @driver.DatabaseDriver for GteDriver with fn try_acquire_advisory_lock(
  self,
  key,
) {
  self.inner.try_acquire_advisory_lock(key)
}

///|
async test "given: a cleanup removes only entries with the statuses that were looked at" {
  let actual = rcl_on_both("gte_statuses", async fn(db) {
    let app = tro_app(
      db,
      { interaction: true, event_source: false, },
      keyed=true,
    )
    let _ = app.engine.drain_due_triggers(app.ctrl)
    app.add_job("j2", 9_000_000L)
    let asking : GteDriver = {
      inner: db,
      at_dialect: () => (),
      at_query: () => (),
    }
    let outbox = @axiom.OutboxEngine::new(app.ctrl.schema)
    let entries : Array[@axiom.OutboxStatus] = [Acked]
    asking.at_dialect = () => entries[0] = Pending
    let from_outbox = outbox.cleanup_terminal_entries(asking, statuses=entries)
    let timers : Array[@axiom.ScheduledTriggerStatus] = [DeadLetter]
    asking.at_dialect = () => timers[0] = Pending
    let from_timers = app.engine.cleanup_terminal_triggers(
      asking,
      statuses=timers,
    )
    "\{from_outbox} entries, \{from_timers} timers"
  })
  assert_eq(actual, "0 entries, 0 timers")
}

///|
/// The tree of the query is changed after the first statement of the read: the relation that is
/// asked for loses its field and its order, and the condition on it lets nothing through.
async test "given: a read answers what it was asked, whatever becomes of the arrays it was asked with" {
  for paged in [false, true] {
    let actual = rcl_on_both("gte_read", async fn(db) {
      let schema = @core.Schema::compile([
        @core.SchemaModule::new(
          "gtr",
          entities=[
            @core.Entity::new("Team", properties=[@core.Property::string("n")]),
            @core.Entity::new("Member", properties=[@core.Property::string("n")]),
          ],
          relations=[
            @core.Relation::new(
              name=Some("Belongs"),
              source="Member",
              source_property="team",
              target="Team",
              target_property="members",
              cardinality=ManyToOne,
            ),
          ],
        ),
      ])
      let ctrl = @runtime.Controller::new(schema, db)
      ctrl.setup()
      let writer = ctrl.test_writer(@test_support.TestCap::mint())
      let _ = writer.create_fact(
        "Team",
        Map([("id", rcl_text("t")), ("n", rcl_text("t"))]),
      )
      for id in ["x", "y"] {
        let _ = writer.create_fact(
          "Member",
          Map([("id", rcl_text(id)), ("n", rcl_text(id))]),
        )
        let _ = writer.create_relation("Belongs", id, "t")
      }
      let ids = [rcl_text("x"), rcl_text("y")]
      let order = [@storage.OrderBy::desc("n")]
      let relations = [
        @storage.RelationQuery::new(
          "members",
          fields=["n"],
          match_exp=In("id", ids),
          modifier=Some(@storage.Modifier::new(order_by=order)),
        ),
      ]
      let asking : GteDriver = {
        inner: db,
        at_dialect: () => (),
        at_query: () => {
          ids.clear()
          order.clear()
        },
      }
      let query : @storage.AttributeQuery = Tree(fields=["n"], relations~)
      let storage = @storage.ERStorage::new(schema, db.dialect())
      let rows = if paged {
        storage.find_page(
          asking,
          "Team",
          query~,
          page=Offset(limit=5, offset=0),
        ).items
      } else {
        storage.find(asking, "Team", query~)
      }
      rows
      .map(row => {
        match row.relations.get("members") {
          Some(Many(members)) =>
            members
            .map(one => {
              one.get("n").bind(@driver.SqlValue::as_text).unwrap_or("-")
            })
            .join(",")
          other => @debug.to_string(other)
        }
      })
      .join(" ")
    })
    assert_eq((paged, actual), (paged, "y,x"))
  }
}
