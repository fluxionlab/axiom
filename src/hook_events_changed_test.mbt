// A hook is given events, or the arguments of a task, of its own. What it does
// to them, a hook that masks a secret before it logs an event for one, reaches
// neither what the framework goes on to read and to store nor the next hook.
// The engines for the outbox, the timers and the tasks are hooks themselves.

///|
/// What an application does with what its hook is given.
priv struct HecHook {
  before_commit : (Array[@storage.RecordMutationEvent]) -> Unit
  propagated : (Array[@storage.RecordMutationEvent]) -> Unit
  scheduled : (Json) -> Unit
}

///|
fn HecHook::new(
  before_commit~ : (Array[@storage.RecordMutationEvent]) -> Unit = _ => (),
  propagated~ : (Array[@storage.RecordMutationEvent]) -> Unit = _ => (),
  scheduled~ : (Json) -> Unit = _ => (),
) -> HecHook {
  { before_commit, propagated, scheduled, }
}

///|
impl @runtime.RuntimeHook for HecHook with fn on_setup(_self, _s, _d) {
  ()
}

///|
impl @runtime.RuntimeHook for HecHook with fn before_commit(self, _tx, events) {
  (self.before_commit)(events)
}

///|
impl @runtime.RuntimeHook for HecHook with fn after_commit(_self, _id, _evs) {
  ()
}

///|
/// The computations of these tests are polled.
impl @runtime.RuntimeHook for HecHook with fn keeps_timers(_self) {
  true
}

///|
impl @runtime.RuntimeHook for HecHook with fn on_async_scheduled(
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
impl @runtime.AsyncTaskLifecycleHook for HecHook with fn on_setup(_self, _s, _d) {
  ()
}

///|
impl @runtime.AsyncTaskLifecycleHook for HecHook with fn should_skip_setup_init(
  _self,
  _comp_id,
  _target,
) {
  false
}

///|
impl @runtime.AsyncTaskLifecycleHook for HecHook with fn on_sync_output_produced(
  _self,
  _tx,
  _comp_id,
  _target,
  _host_id,
) {
  ()
}

///|
impl @runtime.AsyncTaskLifecycleHook for HecHook with fn on_async_scheduled(
  self,
  _tx,
  _comp_id,
  _target,
  _host_id,
  payload,
) {
  (self.scheduled)(payload)
}

///|
impl @runtime.AsyncTaskLifecycleHook for HecHook with fn on_mutations_propagated(
  self,
  _tx,
  events,
) {
  (self.propagated)(events)
}

///|
/// `Vault.token` is secret; `Vault.note` is not, and an application may write
/// the text of the secret there too.
fn hec_schema() -> @core.Schema raise Error {
  @core.Schema::compile([
    @core.SchemaModule::new(
      "hec",
      entities=[
        @core.Entity::new("Vault", properties=[
          @core.Property::string("note"),
          @core.Property::int("due_at", nullable=true),
          @core.Property::string("state", nullable=true),
          @core.Property::string(
            "token",
            sensitivity=@core.FieldSensitivity::Secret,
          ),
        ]),
      ],
      interactions=[
        @core.Interaction::public(
          name="Act",
          action=@core.Action::new("Act", kind=Custom("Act")),
          idempotency=Some(@core.IdempotencySpec::new("key")),
        ),
      ],
      outboxes=[
        @core.OutboxSpec::new(
          name="vault_changed",
          topic="vault.changed",
          source_record="Vault",
          mutation_types=[Update],
          payload_fields=["note"],
          include_old_record=true,
        ),
      ],
      scheduled_triggers=[
        @core.ScheduledTriggerSpec::new(
          name="vault_due",
          host_entity="Vault",
          due_at_property="due_at",
          payload_fields=["note"],
          on_due_patches=[
            @core.FieldPatchSpec::new(
              property="state",
              expr=@core.FieldPatchExpr::literal(Json::string("due")),
            ),
          ],
        ),
      ],
    ),
  ])
}

///|
fn hec_mask(events : Array[@storage.RecordMutationEvent]) -> Unit {
  for event in events {
    for record in [event.record, event.old_record] {
      if record is Some(row) && row.fields.contains("token") {
        row.fields["token"] = rcl_text("masked")
      }
    }
  }
}

///|
/// An action gives a row a new token and writes the text of the token into
/// `note`, as the row had it before. The framework takes the text of the secret
/// out of what it stores, by the value of `token` in the events.
async test "a secret a hook masks in the events it was given is still taken out of what is stored" {
  let hooks : Array[(String, () -> HecHook)] = [
    ("none", () => HecHook::new()),
    ("before_commit", () => HecHook::new(before_commit=hec_mask)),
    ("on_mutations_propagated", () => HecHook::new(propagated=hec_mask)),
  ]
  let actual : Array[String] = []
  for given in hooks {
    let (name, hook) = given
    actual.push(
      name +
      ": " +
      rcl_on_both("hec_mask", async fn(db) {
        let schema = hec_schema()
        let ctrl = @runtime.Controller::new(schema, db)
        let hook = hook()
        ctrl.register_hook(hook)
        ctrl.register_async_hook(hook)
        let outbox = @async_computations.OutboxEngine::new(schema)
        outbox.attach(ctrl)
        let timers = @async_computations.ScheduledTriggerEngine::new(schema)
        timers.attach(ctrl)
        ctrl.setup()
        let _ = ctrl
          .test_writer(@test_support.TestCap::mint())
          .create_fact(
            "Vault",
            Map([
              ("id", rcl_text("v1")),
              ("note", rcl_text("was TOKEN-0")),
              ("token", rcl_text("TOKEN-0")),
            ]),
          )
        ctrl.register_action("Act", async fn(w, _ctx) {
          let _ = w.update_fact(
            "Vault",
            @storage.MatchExp::Eq("id", rcl_text("v1")),
            Map([
              ("note", rcl_text("is TOKEN-1")),
              ("due_at", @driver.SqlValue::Int(5000L)),
              ("token", rcl_text("TOKEN-1")),
            ]),
          )
        })
        let _ = ctrl.dispatch(
          "Act",
          @runtime.InteractionContext::new(
            payload=Map([("key", rcl_text("k"))]),
          ),
        )
        let stored : Array[String] = []
        for entry in outbox.list_entries(db) {
          stored.push(entry.payload.stringify())
          stored.push(
            entry.old_record.map(j => j.stringify()).unwrap_or("no old record"),
          )
        }
        for timer in timers.list_triggers(db) {
          stored.push(timer.payload.stringify())
        }
        let kept = db
          .query(
            "SELECT \"result_json\" FROM \"" +
            @storage.dispatch_idempotency_table_name +
            "\"",
            [],
          )
          .map(r => {
            r.get("result_json").bind(@driver.SqlValue::as_text).unwrap_or("-")
          })
          .join(" ")
        for note in ["was ", "is "] {
          stored.push(
            if kept.contains(note + "TOKEN-") {
              note + "in clear"
            } else if kept.contains(note + "[REDACTED]") {
              note + "[REDACTED]"
            } else {
              kept
            },
          )
        }
        stored.join(", ")
      }),
    )
  }
  let stored = "{\"note\":\"is [REDACTED]\"}, {\"note\":\"was [REDACTED]\"}, {\"note\":\"is [REDACTED]\"}, was [REDACTED], is [REDACTED]"
  assert_eq(
    actual.join("\n"),
    hooks.map(given => given.0 + ": " + stored).join("\n"),
  )
}

///|
/// What the events of `Src` rows say.
fn hec_describe(events : Array[@storage.RecordMutationEvent]) -> String {
  events
  .filter(event => event.record_name == "Src")
  .map(event => {
    let peer = event.record
      .bind(row => row.fields.get("peer"))
      .bind(@driver.SqlValue::as_text)
      .unwrap_or("-")
    if event.changed_keys.contains("changed") {
      peer + " with one more changed key"
    } else {
      peer
    }
  })
  .join(" ")
}

///|
/// Changes the rows and the changed keys of the events, and empties the array.
fn hec_change(events : Array[@storage.RecordMutationEvent]) -> Unit {
  for event in events {
    if event.record is Some(row) {
      row.fields["peer"] = rcl_text("changed")
    }
    event.changed_keys.push("changed")
  }
  events.clear()
}

///|
/// The first of two hooks changes the events; shown is what the second is given
/// by each method, for every way events reach the hooks.
async test "what a hook does to the events it was given is not seen by the next hook" {
  let ways : Array[
    (
      String,
      async (@runtime.Controller, &@driver.DatabaseDriver) -> Unit raise Error,
    ),
  ] = [
    (
      "action",
      async fn(ctrl, _db) {
        ignore(ctrl.dispatch("AddSrc", @runtime.InteractionContext::new()))
      },
    ),
    (
      "event source",
      async fn(ctrl, _db) {
        ignore(
          ctrl.dispatch_event_source(
            "src_added",
            @runtime.InteractionContext::new(
              payload=Map([("peer", rcl_text("given"))]),
            ),
          ),
        )
      },
    ),
    (
      "business transaction",
      async fn(ctrl, _db) {
        ignore(
          ctrl.run_in_business_transaction(
            @runtime.BusinessTransactionOptions::new(),
            async fn(bt) {
              bt.dispatch("AddSrc", @runtime.InteractionContext::new())
            },
          ),
        )
      },
    ),
    (
      "writer",
      async fn(ctrl, _db) {
        ignore(
          ctrl
          .test_writer(@test_support.TestCap::mint())
          .create_fact("Src", Map([("peer", rcl_text("given"))])),
        )
      },
    ),
    (
      "settlement",
      async fn(ctrl, db) { rcl_settle(ctrl, db, rcl_added("given")) },
    ),
    (
      "delivery",
      async fn(ctrl, db) {
        let tx = db.begin_transaction(ReadCommitted)
        ctrl.propagate_mutations_in_tx(@kernel.Cap::mint(), tx, [
          rcl_added("given"),
        ])
        db.commit(tx)
      },
    ),
  ]
  let actual : Array[String] = []
  for way in ways {
    let (name, run) = way
    actual.push(
      name +
      ": " +
      rcl_on_both("hec_next", async fn(db) {
        let schema = rcl_schema(Patch, false, @core.AsyncConfig::new())
        let callbacks = rcl_callbacks()
        callbacks.register_custom_handlers(
          "w",
          @computations.CustomComputationHandlers::new(
            compute_full=Some((_ctx, _hid, _deps) => Skip),
          ),
        )
        let ctrl = @runtime.Controller::new(
          schema,
          db,
          registry=@computations.builtin_computation_registry(
            callbacks=Some(callbacks),
          ),
        )
        ctrl.register_action("AddSrc", async fn(writer, _ctx) {
          let _ = writer.create_fact("Src", Map([("peer", rcl_text("given"))]))
        })
        let seen : Array[String] = []
        let first = HecHook::new(
          before_commit=hec_change,
          propagated=hec_change,
        )
        let second = HecHook::new(
          before_commit=events => {
            seen.push("before_commit " + hec_describe(events))
          },
          propagated=events => seen.push("propagated " + hec_describe(events)),
        )
        for hook in [first, second] {
          ctrl.register_hook(hook)
          ctrl.register_async_hook(hook)
        }
        ctrl.setup()
        seen.clear()
        run(ctrl, db)
        seen.join(", ")
      }),
    )
  }
  assert_eq(
    actual.join("\n"),
    ways
    .map(way => way.0 + ": propagated given, before_commit given")
    .join("\n"),
  )
}

///|
/// `Old` keeps its rows for a second, `Few` keeps one row, an audited `Ask` is
/// kept for a second, `Person.name` is erased with its subject, and `Due.past`
/// is computed from the clock.
fn hec_upkeep_schema() -> @core.Schema raise Error {
  @core.Schema::compile([
    @core.SchemaModule::new(
      "hec_upkeep",
      entities=[
        @core.Entity::new(
          "Old",
          properties=[@core.Property::timestamp("at", nullable=true)],
          retention=Some(
            Ttl(
              partition_by=[],
              ttl=@core.RetentionTtl::new(
                timestamp_property="at",
                max_age_ms=1000L,
              ),
            ),
          ),
        ),
        @core.Entity::new(
          "Few",
          properties=[@core.Property::int("seq")],
          retention=Some(
            Cap(partition_by=[], retain_latest=1, order_by=["seq"], ttl=None),
          ),
        ),
        @core.Entity::new("Person", properties=[
          @core.Property::string(
            "name",
            nullable=true,
            sensitivity=Pii(subject_kind="Person", subject_key_path="id"),
          ),
        ]),
        @core.Entity::new("Due", properties=[
          @core.Property::int("at"),
          @core.Property::boolean(
            "past",
            computation=Some(
              RealTime(
                @core.RealTimeSpec::new(
                  callback_name="past",
                  next_recompute_name=Some("at"),
                  attribute_query=["at"],
                ),
              ),
            ),
          ),
        ]),
      ],
      interactions=[
        @core.Interaction::new(
          name="Ask",
          action=@core.Action::new("Ask", kind=Get),
          data=Some(@core.Data::new("Old")),
          visibility=Public,
          persistence=TransactionalAudit(
            capture_result_ids=true,
            retention_ttl_ms=Some(1000L),
          ),
        ),
      ],
    ),
  ])
}

///|
/// The same for what the framework writes or deletes on its own account.
async test "what a hook does to the events of upkeep is not seen by the next hook" {
  let upkeep = async fn(
    ctrl : @runtime.Controller,
    entity : String,
  ) -> Unit raise Error {
    ignore(ctrl.maintain_entity_retention(entity_names=Some([entity])))
  }
  let ways : Array[
    (String, async (@runtime.Controller) -> Unit raise Error, String),
  ] = [
    ("too old", ctrl => upkeep(ctrl, "Old"), "Old"),
    ("too many", ctrl => upkeep(ctrl, "Few"), "Few"),
    (
      "old audit",
      ctrl => upkeep(ctrl, @core.interaction_event_entity_name),
      @core.interaction_event_entity_name,
    ),
    (
      "erasure",
      async fn(ctrl) { ignore(ctrl.erase_subject("Person", "p", Erase)) },
      "Person",
    ),
    ("clock", async fn(ctrl) { ignore(ctrl.recompute_time_dependent()) }, "Due"),
  ]
  let actual : Array[String] = []
  for way in ways {
    let (name, run, _) = way
    actual.push(
      name +
      ": " +
      rcl_on_both("hec_upkeep", async fn(db) {
        let schema = hec_upkeep_schema()
        let cbs = @computations.ComputationCallbacks::new()
        cbs.register_realtime_value("past", (_ctx, now_ms, deps) => {
          let at = deps.host_record().bind(row => row.get("at"))
          Bool(at is Some(Int(at)) && at <= now_ms)
        })
        cbs.register_realtime_next("at", (_ctx, now_ms, deps) => {
          let at = deps.host_record().bind(row => row.get("at"))
          if at is Some(Int(at)) && at > now_ms {
            Some(at)
          } else {
            None
          }
        })
        let clock = @runtime.ManualClock::new(initial_ms=1000L)
        let ctrl = @runtime.Controller::new(
          schema,
          db,
          clock=(clock : &@runtime.Clock),
          registry=@computations.builtin_computation_registry(
            callbacks=Some(cbs),
          ),
        )
        let seen : Array[String] = []
        // The names of the records with an event, and whether it was changed.
        let show = fn(events : Array[@storage.RecordMutationEvent]) {
          events
          .filter(event => !event.record_name.has_prefix("_Clock"))
          .map(event => {
            if event.changed_keys.contains("changed") {
              event.record_name + " changed"
            } else {
              event.record_name
            }
          })
          .join(" ")
        }
        let first = HecHook::new(
          before_commit=hec_change,
          propagated=hec_change,
        )
        let second = HecHook::new(
          before_commit=events => seen.push("before_commit " + show(events)),
          propagated=events => seen.push("propagated " + show(events)),
        )
        for hook in [first, second] {
          ctrl.register_hook(hook)
          ctrl.register_async_hook(hook)
        }
        ctrl.setup()
        let tw = ctrl.test_writer(@test_support.TestCap::mint())
        let _ = tw.create_fact("Old", Map([("at", Int(1000L))]))
        for seq in [1L, 2L] {
          let _ = tw.create_fact("Few", Map([("seq", Int(seq))]))
        }
        let _ = tw.create_fact(
          "Person",
          Map([("id", rcl_text("p")), ("name", rcl_text("n"))]),
        )
        let _ = tw.create_fact("Due", Map([("at", Int(5000L))]))
        let _ = ctrl.dispatch("Ask", @runtime.InteractionContext::new())
        clock.advance(9000L)
        seen.clear()
        run(ctrl)
        seen.join(", ")
      }),
    )
  }
  assert_eq(
    actual.join("\n"),
    ways
    .map(way => "\{way.0}: propagated \{way.2}, before_commit \{way.2}")
    .join("\n"),
  )
}

///|
/// The engine that keeps the tasks is a hook, registered after the one of the
/// application.
async test "arguments of a task a hook changes are stored as the computation gave them" {
  let actual = rcl_on_both("hec_task", async fn(db) {
    let config = @core.AsyncConfig::new()
    let schema = rcl_schema(AsyncDelivered, false, config)
    let ctrl = @runtime.Controller::new(
      schema,
      db,
      registry=@computations.builtin_computation_registry(
        callbacks=Some(rcl_callbacks()),
      ),
    )
    let told : Array[String] = []
    ctrl.register_async_hook(
      HecHook::new(scheduled=payload => {
        if payload is Object(envelope) &&
          envelope.get("args") is Some(Object(args)) &&
          args.get("list") is Some(Array(list)) {
          told.push(Json::object(args).stringify())
          list.push(Json::string("changed"))
          args["value"] = Json::string("changed")
        }
      }),
    )
    let engine = @async_computations.AsyncComputationEngine::new()
    engine.register(
      @async_computations.AsyncComputationDef::new(
        "w",
        @runtime.ComputationTarget::Entity("Out"),
        data_dep_sources=["Src"],
        config~,
        skip_setup_init=Some(true),
        compute=fn(_ctx, _hid) {
          @async_computations.AsyncComputeOutcome::Async(
            args=Json::object(
              Map([("list", Json::array([Json::string("given")]))]),
            ),
            freshness_key=Some("one"),
          )
        },
        async_return=fn(_rctx, _result, _args) {
          @async_computations.AsyncReturnApplyResult::NoOp
        },
      ),
    )
    engine.attach(ctrl)
    ctrl.setup()
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact("Src", Map([("peer", rcl_text("given"))]))
    "told " +
    told.join(" ") +
    ", stored " +
    engine.list_tasks(db, "w").map(t => t.args.stringify()).join(" ")
  })
  assert_eq(
    actual, "told {\"list\":[\"given\"]}, stored {\"list\":[\"given\"]}",
  )
}
