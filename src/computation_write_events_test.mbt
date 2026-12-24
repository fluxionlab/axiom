// What a computation writes through the context the kernel gives it is
// propagated exactly as the storage layer reported it: every write once, in
// write order, whatever output the computation returns and whatever it does
// afterwards to the objects it was handed (the events its write methods
// appended, the records they returned, the event it was called with).
//
// Every scenario runs on SQLite and on PostgreSQL. A `CweSpy` runtime hook
// records the events the transaction propagated (`before_commit`); the
// computations record the events the storage layer reported to them before
// they change anything. Downstream effects are read from a derived aggregate,
// the `_Outbox_` rows and the `_ScheduledTrigger_` rows.

///|
fn cwe_text(s : String) -> @driver.SqlValue {
  @driver.SqlValue::Text(s)
}

///|
fn cwe_int(n : Int64) -> @driver.SqlValue {
  @driver.SqlValue::Int(n)
}

///|
fn cwe_record_text(rec : @storage.Record?) -> String {
  match rec {
    None => "-"
    Some(r) => {
      let keys = r.fields.keys().collect()
      keys.sort()
      let parts = keys.map(fn(k) {
        k +
        "=" +
        @debug.to_string(r.fields.get(k).unwrap_or(@driver.SqlValue::Null))
      })
      "{" + parts.join(",") + "}+" + r.relations.length().to_string() + "rel"
    }
  }
}

///|
fn cwe_describe(ev : @storage.RecordMutationEvent) -> String {
  @debug.to_string(ev.kind) +
  " " +
  ev.record_name +
  "/" +
  ev.record_id +
  " new=" +
  cwe_record_text(ev.record) +
  " old=" +
  cwe_record_text(ev.old_record) +
  " keys=" +
  ev.changed_keys.join(",")
}

///|
fn cwe_field(ev : @storage.RecordMutationEvent, key : String) -> String {
  match ev.record {
    Some(r) => r.get(key).bind(@driver.SqlValue::as_text).unwrap_or("")
    None => ""
  }
}

///|
/// Changes every reachable mutable part of a record: replaces its fields, adds
/// one, and puts a relation with its own nested record on it.
fn cwe_tamper_record(rec : @storage.Record?) -> Unit {
  match rec {
    Some(r) => {
      for k in r.fields.keys().collect() {
        if k != "id" {
          r.fields.set(k, cwe_text("tampered"))
        }
      }
      r.fields.set("added", cwe_text("tampered"))
      r.relations.set(
        "added",
        @storage.HydratedRelation::Many([
          @storage.RelatedRecord::new(
            fields=Map([("id", cwe_text("tampered"))]),
          ),
        ]),
      )
    }
    None => ()
  }
}

///|
fn cwe_tamper_event(ev : @storage.RecordMutationEvent) -> Unit {
  cwe_tamper_record(ev.record)
  cwe_tamper_record(ev.old_record)
  ev.changed_keys.push("tampered")
}

///|
/// Records what the transaction propagated. With `write_out_on_schedule`, its
/// `on_async_scheduled` creates one `Out` row through the context it is given.
priv struct CweSpy {
  events : Array[String]
  reported : Array[String]
  write_out_on_schedule : Bool
}

///|
fn CweSpy::new(
  reported : Array[String],
  write_out_on_schedule~ : Bool = false,
) -> CweSpy {
  { events: [], reported, write_out_on_schedule, }
}

///|
/// `Doc` is of the engine.
impl @runtime.RuntimeHook for CweSpy with fn keeps_tasks_of(_self, target) {
  !(target is Entity("Doc"))
}

///|
impl @runtime.RuntimeHook for CweSpy with fn on_setup(_self, _s, _d) {
  ()
}

///|
impl @runtime.RuntimeHook for CweSpy with fn before_commit(self, _tx, events) {
  for ev in events {
    self.events.push(cwe_describe(ev))
  }
}

///|
impl @runtime.RuntimeHook for CweSpy with fn after_commit(_self, _id, _evs) {
  ()
}

///|
impl @runtime.RuntimeHook for CweSpy with fn on_async_scheduled(
  self,
  ctx,
  _comp_id,
  _target,
  _host_id,
  _payload,
) {
  if self.write_out_on_schedule {
    let emitted : Array[@storage.RecordMutationEvent] = []
    let _ = ctx.create_owned_entity(
      "Out",
      Map([("code", cwe_text("by-hook"))]),
      emitted,
    )
    for ev in emitted {
      self.reported.push(cwe_describe(ev))
    }
  }
}

///|
/// The propagated events of `written` (the record the computation writes),
/// compared with what the storage layer reported to it.
fn cwe_same_as_reported(spy : CweSpy, written : String) -> String {
  let derived = spy.events.filter(fn(d) { d.contains(" " + written + "/") })
  if derived == spy.reported {
    "propagated=reported(" + derived.length().to_string() + ")"
  } else {
    "propagated=[" +
    derived.join(" | ") +
    "] reported=[" +
    spy.reported.join(" | ") +
    "]"
  }
}

///|
async fn cwe_outbox(
  outbox : @async_computations.OutboxEngine,
  driver : &@driver.DatabaseDriver,
  topic : String,
) -> String raise Error {
  let entries = outbox.list_entries(driver, topic=Some(topic))
  entries.map(fn(e) { e.mutation_kind + e.payload.stringify() }).join(" ")
}

///|
async fn cwe_on_both(
  label : String,
  expected : String,
  run : async (&@driver.DatabaseDriver) -> String raise Error,
) -> Unit raise Error {
  let sqlite : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let on_sqlite = run(sqlite)
  sqlite.close()
  let on_postgres = @driver.with_isolated_pg_db("cwe_" + label, async fn(pg) {
    let db : &@driver.DatabaseDriver = pg
    run(db)
  })
  assert_eq(
    "sqlite: " + on_sqlite + "\npostgres: " + on_postgres,
    "sqlite: " + expected + "\npostgres: " + expected,
  )
}

///|
/// Facts `Trig(mode, note)`; the derived entity `Out(code)` is the target of the
/// custom computation `out_writer`, `out_count` counts its rows. Creating an
/// `Out` or a `Trig` row writes one outbox entry.
fn cwe_entity_schema(event_based : Bool) -> @core.Schema raise Error {
  let deps : @core.CustomComputationSpec = if event_based {
    @core.CustomComputationSpec::new(name="out_writer", event_deps=[
      @core.EventDepSpec::new(
        "trig_create",
        "Trig",
        mutation_type=@core.MutationEventKind::Create,
      ),
    ])
  } else {
    @core.CustomComputationSpec::new(name="out_writer", data_deps=[
      @core.DataDepSpec::new(
        "trig",
        @core.DataDepKind::RecordDep(
          record_name="Trig",
          attribute_query=["mode"],
          match_exp=None,
        ),
      ),
    ])
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "cwe_entity",
      entities=[
        @core.Entity::new("Trig", properties=[
          @core.Property::string("mode"),
          @core.Property::string("note", nullable=true),
        ]),
        @core.Entity::new("Out", properties=[@core.Property::string("code")], constraints=[
          @core.UniqueConstraint::new("out_code", ["code"]),
        ]),
      ],
      dictionaries=[
        @core.RealDictionary::new("out_count", @core.ScalarType::Int),
      ],
      interactions=[
        @core.Interaction::public(
          name="Fire",
          action=@core.Action::new(
            "Fire",
            kind=@core.ActionKind::Custom("Fire"),
          ),
          persistence=@core.EventPersistence::TransactionalAudit(
            capture_result_ids=true,
            retention_ttl_ms=None,
          ),
        ),
      ],
      outboxes=[
        @core.OutboxSpec::new(
          name="out_created",
          topic="out.created",
          source_record="Out",
          payload_fields=["code"],
        ),
        @core.OutboxSpec::new(
          name="trig_created",
          topic="trig.created",
          source_record="Trig",
          payload_fields=["note"],
        ),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("out_writer"),
          target=@core.BindingTarget::Entity("Out"),
          spec=@core.ComputationSpec::Custom(deps),
        ),
        @core.ComputationBinding::new(
          id=Some("out_count"),
          target=@core.BindingTarget::Global("out_count"),
          spec=@core.ComputationSpec::Count(
            @core.CountSpec::new(record_name="Out"),
          ),
        ),
      ],
    ),
  ])
}

///|
/// One `Trig` row is created; `handlers` decide what `out_writer` does. Returns
/// the rows of `Out`, its count, its outbox entries, the outbox entry of `Trig`
/// and whether the propagated events are the reported ones.
async fn cwe_entity_run(
  driver : &@driver.DatabaseDriver,
  handlers : (Array[String]) -> @computations.CustomComputationHandlers,
  event_based~ : Bool = true,
  write_out_on_schedule~ : Bool = false,
) -> String raise Error {
  let schema = cwe_entity_schema(event_based)
  let reported : Array[String] = []
  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_custom_handlers("out_writer", handlers(reported))
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    registry=@computations.builtin_computation_registry(
      schema,
      callbacks=Some(cbs),
    ),
  )
  let outbox = @async_computations.OutboxEngine::new(schema)
  outbox.attach(ctrl)
  let spy = CweSpy::new(reported, write_out_on_schedule~)
  ctrl.register_hook(spy)
  ctrl.setup()
  spy.events.clear()
  reported.clear()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Trig",
      Map([("mode", cwe_text("go")), ("note", cwe_text("real"))]),
    )
  let codes = ctrl
    .find_records("Out")
    .map(fn(r) { r.get("code").bind(@driver.SqlValue::as_text).unwrap_or("?") })
  "rows=[" +
  codes.join(",") +
  "] count=" +
  @debug.to_string(ctrl.get_global_value("out_count")) +
  " out=" +
  cwe_outbox(outbox, driver, "out.created") +
  " trig=" +
  cwe_outbox(outbox, driver, "trig.created") +
  " " +
  cwe_same_as_reported(spy, "Out")
}

///|
/// Creates one `Out` row through the context and records what the storage layer
/// reported.
async fn cwe_write_out(
  ctx : @runtime.ComputationContext,
  code : String,
  reported : Array[String],
) -> (@storage.Record, Array[@storage.RecordMutationEvent]) raise @runtime.RuntimeError {
  let emitted : Array[@storage.RecordMutationEvent] = []
  let rec = ctx.create_owned_entity(
    "Out",
    Map([("code", cwe_text(code))]),
    emitted,
  )
  for ev in emitted {
    reported.push(cwe_describe(ev))
  }
  (rec, emitted)
}

///|
let cwe_one_row : String = "rows=[written] count=Some(Int(1)) out=create{\"code\":\"written\"} trig=create{\"note\":\"real\"} propagated=reported(1)"

///|
/// `apply_event` runs `write` and returns `output`; `compute_full` does nothing.
fn cwe_event_handlers(
  output : @runtime.ComputationOutput,
  write : async (
    @runtime.ComputationContext,
    @storage.RecordMutationEvent,
    Array[String],
  ) -> Unit raise @runtime.RuntimeError,
) -> (Array[String]) -> @computations.CustomComputationHandlers {
  fn(reported) {
    @computations.CustomComputationHandlers::new(
      compute_full=Some(fn(_ctx, _hid, _deps) {
        @runtime.ComputationOutput::Skip
      }),
      apply_event=Some(async fn(
        ctx,
        ev,
        _hid,
        _cur,
      ) -> @runtime.ComputationOutput raise @runtime.RuntimeError {
        write(ctx, ev, reported)
        output
      }),
    )
  }
}

///|
async fn cwe_write_one(
  ctx : @runtime.ComputationContext,
  _ev : @storage.RecordMutationEvent,
  reported : Array[String],
) -> Unit raise @runtime.RuntimeError {
  let _ = cwe_write_out(ctx, "written", reported)
}

///|
async test "computation write events: a write followed by Skip is propagated" {
  cwe_on_both("skip", cwe_one_row, async fn(driver) {
    cwe_entity_run(
      driver,
      cwe_event_handlers(@runtime.ComputationOutput::Skip, cwe_write_one),
    )
  })
}

///|
async test "computation write events: a write followed by an output the target has no place for leaves nothing" {
  cwe_on_both("value", "ComputationFailed, Out 0, Trig 0, _Outbox_ 0", async fn(
    driver,
  ) {
    let handlers = cwe_event_handlers(
      @runtime.ComputationOutput::Value(cwe_int(1L)),
      cwe_write_one,
    )
    let outcome = cwe_entity_run(driver, handlers) catch {
      @runtime.RuntimeError::ComputationFailed(computation="out_writer", ..) =>
        "ComputationFailed"
      err => raise err
    }
    let found = [outcome]
    for table in ["Out", "Trig", "_Outbox_"] {
      let rows = driver.query("SELECT * FROM \"\{table}\"", [])
      found.push("\{table} \{rows.length()}")
    }
    found.join(", ")
  })
}

///|
async test "computation write events: a write followed by AsyncScheduled is propagated" {
  cwe_on_both("scheduled", cwe_one_row, async fn(driver) {
    cwe_entity_run(
      driver,
      cwe_event_handlers(
        @runtime.ComputationOutput::AsyncScheduled(Json::null()),
        cwe_write_one,
      ),
    )
  })
}

///|
async test "computation write events: writes before and after a full recompute fallback are propagated in order" {
  cwe_on_both(
    "fallback",
    "rows=[first,second] count=Some(Int(2)) out=create{\"code\":\"first\"} create{\"code\":\"second\"} trig=create{\"note\":\"real\"} propagated=reported(2)",
    async fn(driver) {
      let fell_back : Ref[Bool] = Ref(false)
      cwe_entity_run(driver, fn(reported) {
        @computations.CustomComputationHandlers::new(
          compute_full=Some(async fn(
            ctx,
            _hid,
            _deps,
          ) -> @runtime.ComputationOutput raise @runtime.RuntimeError {
            if fell_back.val {
              let _ = cwe_write_out(ctx, "second", reported)
            }
            @runtime.ComputationOutput::Skip
          }),
          apply_event=Some(async fn(
            ctx,
            _ev,
            _hid,
            _cur,
          ) -> @runtime.ComputationOutput raise @runtime.RuntimeError {
            fell_back.val = true
            let _ = cwe_write_out(ctx, "first", reported)
            @runtime.ComputationOutput::FullRecomputeFallback("again")
          }),
        )
      })
    },
  )
}

///|
async test "computation write events: a data-based full recompute that writes and returns Skip is propagated" {
  cwe_on_both("full", cwe_one_row, async fn(driver) {
    let armed : Ref[Bool] = Ref(false)
    cwe_entity_run(driver, event_based=false, fn(reported) {
      @computations.CustomComputationHandlers::new(
        // The computation of an entity runs once at setup; it writes only when
        // the `Trig` row is created.
        plan_incremental=Some(fn(_ev) {
          armed.val = true
          @runtime.IncrementalPlan::FullRecompute("trig")
        }),
        compute_full=Some(async fn(
          ctx,
          _hid,
          _deps,
        ) -> @runtime.ComputationOutput raise @runtime.RuntimeError {
          if armed.val {
            let _ = cwe_write_out(ctx, "written", reported)
          }
          @runtime.ComputationOutput::Skip
        }),
      )
    })
  })
}

///|
async test "computation write events: a write by the hook that receives an AsyncScheduled output is propagated" {
  cwe_on_both(
    "hook",
    "rows=[written,by-hook] count=Some(Int(2)) out=create{\"code\":\"written\"} create{\"code\":\"by-hook\"} trig=create{\"note\":\"real\"} propagated=reported(2)",
    async fn(driver) {
      cwe_entity_run(
        driver,
        cwe_event_handlers(
          @runtime.ComputationOutput::AsyncScheduled(Json::null()),
          cwe_write_one,
        ),
        write_out_on_schedule=true,
      )
    },
  )
}

///|
async test "computation write events: a write by the hook that receives an Async plan is propagated" {
  cwe_on_both(
    "hook_plan",
    "rows=[by-hook] count=Some(Int(1)) out=create{\"code\":\"by-hook\"} trig=create{\"note\":\"real\"} propagated=reported(1)",
    async fn(driver) {
      cwe_entity_run(
        driver,
        fn(_reported) {
          @computations.CustomComputationHandlers::new(
            plan_incremental=Some(fn(_ev) {
              @runtime.IncrementalPlan::Async(Json::null())
            }),
            compute_full=Some(fn(_ctx, _hid, _deps) {
              @runtime.ComputationOutput::Skip
            }),
          )
        },
        event_based=false,
        write_out_on_schedule=true,
      )
    },
  )
}

///|
async test "computation write events: changing the reported events and the returned record changes nothing that is propagated" {
  cwe_on_both("tamper", cwe_one_row, async fn(driver) {
    cwe_entity_run(
      driver,
      cwe_event_handlers(@runtime.ComputationOutput::Skip, async fn(
        ctx,
        _ev,
        reported,
      ) -> Unit raise @runtime.RuntimeError {
        let (rec, emitted) = cwe_write_out(ctx, "written", reported)
        cwe_tamper_record(Some(rec))
        for ev in emitted {
          cwe_tamper_event(ev)
        }
        // Neither adding to, repeating, reordering nor emptying the list the
        // storage layer reported into has an effect.
        emitted.push(emitted[0])
        emitted.push(
          @storage.RecordMutationEvent::new(
            kind=@core.MutationEventKind::Create,
            record_name="Out",
            record_id="made-up",
            record=Some(
              @storage.Record::new(
                fields=Map([
                  ("id", cwe_text("made-up")),
                  ("code", cwe_text("made-up")),
                ]),
              ),
            ),
          ),
        )
        emitted.rev_in_place()
        emitted.clear()
      }),
    )
  })
}

///|
async test "computation write events: updates and deletes keep their old and new records when the computation changes its copies" {
  cwe_on_both(
    "tamper_update",
    "rows=[b2] count=Some(Int(1)) out=create{\"code\":\"a\"} create{\"code\":\"b\"} trig=create{\"note\":\"real\"} propagated=reported(4)",
    async fn(driver) {
      cwe_entity_run(
        driver,
        cwe_event_handlers(@runtime.ComputationOutput::Skip, async fn(
          ctx,
          _ev,
          reported,
        ) -> Unit raise @runtime.RuntimeError {
          let (a, a_events) = cwe_write_out(ctx, "a", reported)
          let (b, b_events) = cwe_write_out(ctx, "b", reported)
          let emitted : Array[@storage.RecordMutationEvent] = []
          let updated = ctx.update_owned_entity(
            "Out",
            @storage.MatchExp::Eq("id", cwe_text(b.id().unwrap_or(""))),
            Map([("code", cwe_text("b2"))]),
            emitted,
            old_record_policy=@storage.UpdateOldRecordPolicy::FullSnapshot,
          )
          let deleted = ctx.delete_owned_entity(
            "Out",
            @storage.MatchExp::Eq("id", cwe_text(a.id().unwrap_or(""))),
            emitted,
          )
          for ev in emitted {
            reported.push(cwe_describe(ev))
          }
          for ev in emitted {
            cwe_tamper_event(ev)
          }
          for ev in a_events {
            cwe_tamper_event(ev)
          }
          for ev in b_events {
            cwe_tamper_event(ev)
          }
          for rec in updated {
            cwe_tamper_record(Some(rec))
          }
          for rec in deleted {
            cwe_tamper_record(Some(rec))
          }
        }),
      )
    },
  )
}

///|
let cwe_no_row : String = "rows=[] count=Some(Int(0)) out= trig=create{\"note\":\"real\"} propagated=reported(0)"

///|
async test "computation write events: an event handler cannot change the event other readers get" {
  cwe_on_both("input_event", cwe_no_row, async fn(driver) {
    cwe_entity_run(
      driver,
      cwe_event_handlers(@runtime.ComputationOutput::Skip, fn(
        _ctx,
        ev,
        _reported,
      ) {
        cwe_tamper_event(ev)
      }),
    )
  })
}

///|
async test "computation write events: a plan callback cannot change the event other readers get" {
  cwe_on_both("input_plan", cwe_no_row, async fn(driver) {
    cwe_entity_run(
      driver,
      fn(_reported) {
        @computations.CustomComputationHandlers::new(
          plan_incremental=Some(fn(ev) {
            cwe_tamper_event(ev)
            @runtime.IncrementalPlan::Skip("nothing to do")
          }),
          compute_full=Some(fn(_ctx, _hid, _deps) {
            @runtime.ComputationOutput::Skip
          }),
        )
      },
      event_based=false,
    )
  })
}

///|
async test "computation write events: an incremental callback cannot change the event other readers get" {
  cwe_on_both("input_inc", cwe_no_row, async fn(driver) {
    cwe_entity_run(
      driver,
      fn(_reported) {
        @computations.CustomComputationHandlers::new(
          compute_full=Some(fn(_ctx, _hid, _deps) {
            @runtime.ComputationOutput::Skip
          }),
          compute_incremental=Some(fn(_ctx, ev, _hid, _last, _deps) {
            cwe_tamper_event(ev)
            @runtime.ComputationOutput::Skip
          }),
        )
      },
      event_based=false,
    )
  })
}

///|
async test "computation write events: the audit row of an interaction lists the row a computation wrote before Skip" {
  cwe_on_both("result_ids", "listed=true", async fn(driver) {
    let schema = cwe_entity_schema(true)
    let cbs = @computations.ComputationCallbacks::new()
    cbs.register_custom_handlers(
      "out_writer",
      cwe_event_handlers(@runtime.ComputationOutput::Skip, cwe_write_one)([]),
    )
    let ctrl = @runtime.Controller::new(
      schema,
      driver,
      registry=@computations.builtin_computation_registry(
        schema,
        callbacks=Some(cbs),
      ),
    )
    ctrl.register_action("Fire", async fn(wctx, _ictx) {
      let _ = wctx.create_fact("Trig", Map([("mode", cwe_text("go"))]))
    })
    ctrl.setup()
    let _ = ctrl.dispatch(
      "Fire",
      @runtime.InteractionContext::new(user_id=Some("u1")),
    )
    let out_id = ctrl.find_records("Out")[0].id().unwrap_or("?")
    let audited = ctrl.find_records(@core.interaction_event_entity_name)[0]
    let ids = audited
      .get("result_ids_json")
      .bind(@driver.SqlValue::as_text)
      .unwrap_or("")
    if ids.contains("\"" + out_id + "\"") {
      "listed=true"
    } else {
      "listed=false (" + ids + ", row " + out_id + ")"
    }
  })
}

///|
/// Facts `Item(base)`; the custom computation `item_derived` owns
/// `Item.derived` (and, with `two_columns`, `Item.second`) and depends on
/// `Item.base`; `derived_sum` is the sum of `Item.derived`.
fn cwe_item_schema(
  two_columns : Bool,
  async_config : @core.AsyncConfig?,
  event_based~ : Bool = false,
) -> @core.Schema raise Error {
  let target = if two_columns {
    @core.BindingTarget::Properties(record="Item", properties=[
      "derived", "second",
    ])
  } else {
    @core.BindingTarget::Property(record="Item", property="derived")
  }
  let custom = if event_based {
    @core.CustomComputationSpec::new(name="item_derived", event_deps=[
      @core.EventDepSpec::new(
        "item_update",
        "Item",
        mutation_type=@core.MutationEventKind::Update,
      ),
    ])
  } else {
    @core.CustomComputationSpec::new(
      name="item_derived",
      data_deps=[
        @core.DataDepSpec::new(
          "item",
          @core.DataDepKind::RecordDep(
            record_name="Item",
            attribute_query=["base"],
            match_exp=None,
          ),
        ),
      ],
      async_config~,
    )
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "cwe_item",
      entities=[
        @core.Entity::new("Item", properties=[
          @core.Property::int("base"),
          @core.Property::int("derived", nullable=true),
          @core.Property::int("second", nullable=true),
        ]),
      ],
      dictionaries=[
        @core.RealDictionary::new("derived_sum", @core.ScalarType::Int),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("item_derived"),
          target~,
          spec=@core.ComputationSpec::Custom(custom),
        ),
        @core.ComputationBinding::new(
          id=Some("derived_sum"),
          target=@core.BindingTarget::Global("derived_sum"),
          spec=@core.ComputationSpec::Summation(
            @core.SummationSpec::new(record_name="Item", value_field="derived"),
          ),
        ),
      ],
    ),
  ])
}

///|
async fn cwe_read_base(
  ctx : @runtime.ComputationContext,
  id : String,
) -> Int64 raise @runtime.RuntimeError {
  match ctx.find_one("Item", @storage.MatchExp::Eq("id", cwe_text(id))) {
    Some(r) =>
      match r.get("base") {
        Some(@driver.SqlValue::Int(n)) => n
        _ => 0L
      }
    None => 0L
  }
}

///|
/// Writes `Item.derived` of row `id` through the context.
async fn cwe_write_derived(
  ctx : @runtime.ComputationContext,
  id : String,
  value : Int64,
) -> Unit raise @runtime.RuntimeError {
  let emitted : Array[@storage.RecordMutationEvent] = []
  ctx.update_owned_property("Item", id, "derived", cwe_int(value), emitted)
}

///|
async fn cwe_item_state(ctrl : @runtime.Controller) -> String raise Error {
  let rows = ctrl.find_records("Item")
  rows
  .map(fn(r) {
    @debug.to_string(r.get("derived")) + "/" + @debug.to_string(r.get("second"))
  })
  .join(",") +
  " sum=" +
  @debug.to_string(ctrl.get_global_value("derived_sum"))
}

///|
/// Creates one `Item` with base 1, then (with `update`) sets base to 2. Returns the derived
/// columns and their sum after each step.
async fn cwe_item_run(
  driver : &@driver.DatabaseDriver,
  two_columns : Bool,
  handlers : @computations.CustomComputationHandlers,
  event_based~ : Bool = false,
  update~ : Bool = true,
) -> String raise Error {
  let schema = cwe_item_schema(two_columns, None, event_based~)
  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_custom_handlers("item_derived", handlers)
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    registry=@computations.builtin_computation_registry(
      schema,
      callbacks=Some(cbs),
    ),
  )
  ctrl.setup()
  let tw = ctrl.test_writer(@test_support.TestCap::mint())
  let item = tw.create_fact("Item", Map([("base", cwe_int(1L))]))
  let created = cwe_item_state(ctrl)
  if !update {
    return created
  }
  let _ = tw.update_fact(
    "Item",
    @storage.MatchExp::Eq("id", cwe_text(item.id().unwrap_or(""))),
    Map([("base", cwe_int(2L))]),
  )
  created + " -> " + cwe_item_state(ctrl)
}

///|
async test "computation write events: a property written through the context before Skip reaches the downstream sum" {
  cwe_on_both(
    "prop_skip",
    "Some(Int(10))/Some(Null) sum=Some(Float(10)) -> Some(Int(20))/Some(Null) sum=Some(Float(20))",
    async fn(driver) {
      cwe_item_run(
        driver,
        false,
        @computations.CustomComputationHandlers::new(
          compute_full=Some(async fn(
            ctx,
            hid,
            _deps,
          ) -> @runtime.ComputationOutput raise @runtime.RuntimeError {
            let id = hid.unwrap_or("")
            cwe_write_derived(ctx, id, cwe_read_base(ctx, id) * 10L)
            @runtime.ComputationOutput::Skip
          }),
        ),
      )
    },
  )
}

///|
async test "computation write events: a property written through the context and returned as the same Value is propagated once" {
  cwe_on_both(
    "prop_same",
    "Some(Int(10))/Some(Null) sum=Some(Float(10)) -> Some(Int(20))/Some(Null) sum=Some(Float(20))",
    async fn(driver) {
      cwe_item_run(
        driver,
        false,
        @computations.CustomComputationHandlers::new(
          compute_full=Some(async fn(
            ctx,
            hid,
            _deps,
          ) -> @runtime.ComputationOutput raise @runtime.RuntimeError {
            let id = hid.unwrap_or("")
            let value = cwe_read_base(ctx, id) * 10L
            cwe_write_derived(ctx, id, value)
            @runtime.ComputationOutput::Value(cwe_int(value))
          }),
        ),
      )
    },
  )
}

///|
async test "computation write events: a value that is there already is not written again and has no event" {
  let events : Ref[Array[Int32]] = Ref([])
  cwe_on_both(
    "prop_there",
    "Some(Int(10))/Some(Null) sum=Some(Float(10)) -> Some(Int(20))/Some(Null) sum=Some(Float(20))",
    async fn(driver) {
      events.val = []
      let states = cwe_item_run(
        driver,
        false,
        @computations.CustomComputationHandlers::new(
          compute_full=Some(async fn(
            ctx,
            hid,
            _deps,
          ) -> @runtime.ComputationOutput raise @runtime.RuntimeError {
            let id = hid.unwrap_or("")
            let value = cwe_read_base(ctx, id) * 10L
            for _ in 0..<2 {
              let emitted : Array[@storage.RecordMutationEvent] = []
              ctx.update_owned_property(
                "Item",
                id,
                "derived",
                cwe_int(value),
                emitted,
              )
              events.val.push(emitted.length())
            }
            @runtime.ComputationOutput::Skip
          }),
        ),
      )
      assert_eq(events.val, [1, 0, 1, 0])
      states
    },
  )
}

///|
async test "computation write events: a property written through the context and then returned as another Value is propagated for both writes" {
  cwe_on_both(
    "prop_other",
    "Some(Int(11))/Some(Null) sum=Some(Float(11)) -> Some(Int(21))/Some(Null) sum=Some(Float(21))",
    async fn(driver) {
      cwe_item_run(
        driver,
        false,
        @computations.CustomComputationHandlers::new(
          compute_full=Some(async fn(
            ctx,
            hid,
            _deps,
          ) -> @runtime.ComputationOutput raise @runtime.RuntimeError {
            let id = hid.unwrap_or("")
            let value = cwe_read_base(ctx, id) * 10L
            cwe_write_derived(ctx, id, value)
            @runtime.ComputationOutput::Value(cwe_int(value + 1L))
          }),
        ),
      )
    },
  )
}

///|
async test "computation write events: one column written through the context and the other returned in a RecordPatch are both propagated" {
  cwe_on_both("prop_patch", "Some(Int(10))/Some(Int(11)) sum=Some(Float(10))", async fn(
    driver,
  ) {
    cwe_item_run(
      driver,
      true,
      @computations.CustomComputationHandlers::new(
        compute_full=Some(async fn(
          ctx,
          hid,
          _deps,
        ) -> @runtime.ComputationOutput raise @runtime.RuntimeError {
          let id = hid.unwrap_or("")
          let value = cwe_read_base(ctx, id) * 10L
          cwe_write_derived(ctx, id, value)
          @runtime.ComputationOutput::RecordPatch(
            Map([("second", cwe_int(value + 1L))]),
          )
        }),
      ),
      update=false,
    )
  })
}

///|
async test "computation write events: a write made while resolving target rows is propagated even when no row is returned" {
  cwe_on_both(
    "prop_resolve",
    "Some(Int(10))/Some(Null) sum=Some(Float(10)) -> Some(Int(20))/Some(Null) sum=Some(Float(20))",
    async fn(driver) {
      cwe_item_run(
        driver,
        false,
        @computations.CustomComputationHandlers::new(
          plan_incremental=Some(fn(ev) {
            if ev.changed_keys.contains("base") {
              @runtime.IncrementalPlan::FullRecompute("base")
            } else {
              @runtime.IncrementalPlan::Skip("own column")
            }
          }),
          compute_full=Some(fn(_ctx, _hid, _deps) {
            @runtime.ComputationOutput::Skip
          }),
          resolve_target_ids=Some(async fn(
            ctx,
            ev,
          ) -> Array[String] raise @runtime.RuntimeError {
            cwe_write_derived(
              ctx,
              ev.record_id,
              cwe_read_base(ctx, ev.record_id) * 10L,
            )
            []
          }),
        ),
      )
    },
  )
}

///|
async test "computation write events: a write made while an event-based computation resolves its target rows is propagated even when no row is returned" {
  cwe_on_both(
    "event_resolve",
    "Some(Null)/Some(Null) sum=Some(Float(0)) -> Some(Int(20))/Some(Null) sum=Some(Float(20))",
    async fn(driver) {
      cwe_item_run(
        driver,
        false,
        @computations.CustomComputationHandlers::new(
          compute_full=Some(fn(_ctx, _hid, _deps) {
            @runtime.ComputationOutput::Skip
          }),
          apply_event=Some(fn(_ctx, _ev, _hid, _cur) {
            @runtime.ComputationOutput::Skip
          }),
          resolve_target_ids=Some(async fn(
            ctx,
            ev,
          ) -> Array[String] raise @runtime.RuntimeError {
            cwe_write_derived(
              ctx,
              ev.record_id,
              cwe_read_base(ctx, ev.record_id) * 10L,
            )
            []
          }),
        ),
        event_based=true,
      )
    },
  )
}

///|
async test "computation write events: a property written by an incremental step that falls back to a full recompute is propagated" {
  cwe_on_both(
    "prop_fallback",
    "Some(Null)/Some(Null) sum=Some(Float(0)) -> Some(Int(20))/Some(Null) sum=Some(Float(20))",
    async fn(driver) {
      cwe_item_run(
        driver,
        false,
        @computations.CustomComputationHandlers::new(
          compute_full=Some(fn(_ctx, _hid, _deps) {
            @runtime.ComputationOutput::Skip
          }),
          compute_incremental=Some(async fn(
            ctx,
            _ev,
            hid,
            _last,
            _deps,
          ) -> @runtime.ComputationOutput raise @runtime.RuntimeError {
            let id = hid.unwrap_or("")
            cwe_write_derived(ctx, id, cwe_read_base(ctx, id) * 10L)
            @runtime.ComputationOutput::FullRecomputeFallback("again")
          }),
        ),
      )
    },
  )
}

///|
/// `Item.phase` is a state machine: `new` becomes `done` when a `Trig` row with
/// `mode = "go"` is created, for the rows the callback `phase_target` names, and
/// the callback `phase_done` gives the value of `done`. Both callbacks change
/// the event they are given. Returns the phase and the propagated `Trig` event's
/// note.
async fn cwe_state_run(driver : &@driver.DatabaseDriver) -> String raise Error {
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "cwe_state",
      entities=[
        @core.Entity::new("Trig", properties=[
          @core.Property::string("mode"),
          @core.Property::string("note", nullable=true),
        ]),
        @core.Entity::new("Item", properties=[
          @core.Property::string("phase", nullable=true),
        ]),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("item_phase"),
          target=@core.BindingTarget::Property(record="Item", property="phase"),
          spec=@core.ComputationSpec::StateMachine(
            @core.StateMachineSpec::new(
              states=[
                @core.StateNodeSpec::new("new"),
                @core.StateNodeSpec::new(
                  "done",
                  compute_value_name=Some("phase_done"),
                ),
              ],
              initial_state="new",
              transfers=[
                @core.StateTransferSpec::new(
                  current="new",
                  next="done",
                  trigger_record="Trig",
                  target_id_path="mode",
                  trigger_match=Some(
                    @core.BoolExp::atom(
                      "mode",
                      @core.MatchOp::eq(Json::string("go")),
                    ),
                  ),
                  compute_target_name=Some("phase_target"),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  ])
  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_state_target("phase_target", async fn(
    ctx,
    ev,
  ) -> Array[String] raise @runtime.RuntimeError {
    let ids = ctx.find_records("Item").map(fn(r) { r.id().unwrap_or("") })
    cwe_tamper_event(ev)
    ids
  })
  cbs.register_state_value("phase_done", fn(_prev, ev) {
    let note = match ev {
      Some(e) => {
        let note = cwe_field(e, "note")
        cwe_tamper_event(e)
        note
      }
      None => "none"
    }
    cwe_text("done:" + note)
  })
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    registry=@computations.builtin_computation_registry(
      schema,
      callbacks=Some(cbs),
    ),
  )
  let spy = CweSpy::new([])
  ctrl.register_hook(spy)
  ctrl.setup()
  let tw = ctrl.test_writer(@test_support.TestCap::mint())
  let _ = tw.create_fact("Item", Map([]))
  spy.events.clear()
  let _ = tw.create_fact(
    "Trig",
    Map([("mode", cwe_text("go")), ("note", cwe_text("real"))]),
  )
  let trig = spy.events.filter(fn(d) { d.contains(" Trig/") })
  "phase=" +
  @debug.to_string(ctrl.find_records("Item")[0].get("phase")) +
  " trig=" +
  trig
  .map(fn(d) { if d.contains("tampered") { "tampered" } else { "real" } })
  .join(",")
}

///|
async test "computation write events: state machine callbacks cannot change the event the state machine and other readers get" {
  cwe_on_both(
    "state", "phase=Some(Text(\"done:real\")) trig=real", cwe_state_run,
  )
}

///|
/// The target resolver of `Item.derived` changes the event of the `Item` row it
/// is asked about. Returns the propagated events of `Item`.
async test "computation write events: a target resolver cannot change the event other readers get" {
  cwe_on_both("input_resolve", "Create:real,Update:real", async fn(driver) {
    let schema = cwe_item_schema(false, None)
    let cbs = @computations.ComputationCallbacks::new()
    cbs.register_custom_handlers(
      "item_derived",
      @computations.CustomComputationHandlers::new(
        compute_full=Some(fn(_ctx, _hid, _deps) {
          @runtime.ComputationOutput::Skip
        }),
        resolve_target_ids=Some(fn(_ctx, ev) {
          cwe_tamper_event(ev)
          []
        }),
      ),
    )
    let ctrl = @runtime.Controller::new(
      schema,
      driver,
      registry=@computations.builtin_computation_registry(
        schema,
        callbacks=Some(cbs),
      ),
    )
    let spy = CweSpy::new([])
    ctrl.register_hook(spy)
    ctrl.setup()
    let tw = ctrl.test_writer(@test_support.TestCap::mint())
    let item = tw.create_fact("Item", Map([("base", cwe_int(1L))]))
    let _ = tw.update_fact(
      "Item",
      @storage.MatchExp::Eq("id", cwe_text(item.id().unwrap_or(""))),
      Map([("base", cwe_int(2L))]),
    )
    spy.events
    .filter(fn(d) { d.contains(" Item/") })
    .map(fn(d) {
      (if d.has_prefix("Create ") { "Create" } else { "Update" }) +
      (if d.contains("tampered") { ":tampered" } else { ":real" })
    })
    .join(",")
  })
}

///|
/// A statement of a computation that fails half-way: `a` is renamed, then `b`
/// violates the unique constraint. The computation handles the error and goes
/// on: nothing of the statement is left, and nothing of it is propagated.
async test "computation write events: nothing is left of a failed write whose error was handled, and nothing propagated" {
  cwe_on_both(
    "failed_write",
    "failed=true rows=[a,b] count=Some(Int(2)) out=create{\"code\":\"a\"} create{\"code\":\"b\"} trig=create{\"note\":\"real\"} propagated=reported(2)",
    async fn(driver) {
      let mut failed = false
      let shown = cwe_entity_run(
        driver,
        cwe_event_handlers(@runtime.ComputationOutput::Skip, async fn(
          ctx,
          _ev,
          reported,
        ) -> Unit raise @runtime.RuntimeError {
          let _ = cwe_write_out(ctx, "a", reported)
          let _ = cwe_write_out(ctx, "b", reported)
          let emitted : Array[@storage.RecordMutationEvent] = []
          let _ = ctx.update_owned_entity(
            "Out",
            @storage.MatchExp::All,
            Map([("code", cwe_text("same"))]),
            emitted,
            old_record_policy=@storage.UpdateOldRecordPolicy::FullSnapshot,
          ) catch {
            _ => {
              failed = true
              []
            }
          }
          for ev in emitted {
            reported.push(cwe_describe(ev))
          }
        }),
      )
      "failed=" + failed.to_string() + " " + shown
    },
  )
}

///|
/// The asynchronous computation of `Item.derived` with `compute` and
/// `async_return`; every task it leaves is completed by a worker and delivered.
async fn cwe_async_run(
  driver : &@driver.DatabaseDriver,
  compute : async (@runtime.ComputationContext, String?) -> @async_computations.AsyncComputeOutcome,
  async_return : async (@async_computations.AsyncReturnContext, Json?, Json) -> @async_computations.AsyncReturnApplyResult,
) -> String raise Error {
  let config = @core.AsyncConfig::new()
  let schema = cwe_item_schema(false, Some(config))
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    registry=@computations.builtin_computation_registry(schema),
  )
  let eng = @async_computations.AsyncComputationEngine::new()
  eng.register(
    @async_computations.AsyncComputationDef::new(
      "item_derived",
      @runtime.ComputationTarget::Property(entity="Item", property="derived"),
      data_dep_sources=["Item"],
      watched_properties=Map([("Item", ["base"])]),
      config~,
      compute~,
      async_return~,
    ),
  )
  eng.attach(ctrl)
  ctrl.setup()
  let tw = ctrl.test_writer(@test_support.TestCap::mint())
  let _ = tw.create_fact("Item", Map([("base", cwe_int(1L))]))
  for task in eng.list_tasks(driver, "item_derived") {
    let _ = eng.complete_task_as_worker(
      driver,
      "item_derived",
      task.id,
      Json::string("done"),
    )
    let _ = eng.handle_async_return(ctrl, "item_derived", task.id)
  }
  cwe_item_state(ctrl)
}

///|
let cwe_async_ten : String = "Some(Int(10))/Some(Null) sum=Some(Float(10))"

///|
async test "computation write events: an asynchronous compute that writes and skips is propagated" {
  cwe_on_both("async_skip", cwe_async_ten, async fn(driver) {
    cwe_async_run(
      driver,
      async fn(ctx, hid) {
        cwe_write_derived(ctx, hid.unwrap_or(""), 10L)
        @async_computations.AsyncComputeOutcome::Skip
      },
      fn(_rctx, _result, _args) {
        @async_computations.AsyncReturnApplyResult::NoOp
      },
    )
  })
}

///|
async test "computation write events: an asynchronous compute that writes and returns the same value is propagated once" {
  cwe_on_both("async_value", cwe_async_ten, async fn(driver) {
    cwe_async_run(
      driver,
      async fn(ctx, hid) {
        cwe_write_derived(ctx, hid.unwrap_or(""), 10L)
        @async_computations.AsyncComputeOutcome::SyncValue(cwe_int(10L))
      },
      fn(_rctx, _result, _args) {
        @async_computations.AsyncReturnApplyResult::NoOp
      },
    )
  })
}

///|
async test "computation write events: a resolved asynchronous result whose callback writes and returns NoOp is propagated" {
  cwe_on_both("async_resolved", cwe_async_ten, async fn(driver) {
    cwe_async_run(
      driver,
      fn(_ctx, _hid) {
        @async_computations.AsyncComputeOutcome::Resolved(
          result=Json::null(),
          args=Json::null(),
        )
      },
      async fn(rctx, _result, _args) {
        cwe_write_derived(rctx.comp_ctx, rctx.host_id.unwrap_or(""), 10L)
        @async_computations.AsyncReturnApplyResult::NoOp
      },
    )
  })
}

///|
async test "computation write events: a delivered asynchronous result whose callback writes and returns NoOp is propagated" {
  cwe_on_both("async_noop", cwe_async_ten, async fn(driver) {
    cwe_async_run(
      driver,
      fn(_ctx, _hid) {
        @async_computations.AsyncComputeOutcome::Async(
          args=Json::null(),
          freshness_key=None,
        )
      },
      async fn(rctx, _result, _args) {
        cwe_write_derived(rctx.comp_ctx, rctx.host_id.unwrap_or(""), 10L)
        @async_computations.AsyncReturnApplyResult::NoOp
      },
    )
  })
}

///|
async test "computation write events: a delivered asynchronous result whose callback writes and returns another value is propagated for both writes" {
  cwe_on_both("async_other", "Some(Int(11))/Some(Null) sum=Some(Float(11))", async fn(
    driver,
  ) {
    cwe_async_run(
      driver,
      fn(_ctx, _hid) {
        @async_computations.AsyncComputeOutcome::Async(
          args=Json::null(),
          freshness_key=None,
        )
      },
      async fn(rctx, _result, _args) {
        cwe_write_derived(rctx.comp_ctx, rctx.host_id.unwrap_or(""), 10L)
        @async_computations.AsyncReturnApplyResult::Value(cwe_int(11L))
      },
    )
  })
}

///|
/// `Doc(code)` is the target of the asynchronous computation `doc_feed`, which
/// runs for every `Src` row; `doc_count` counts its rows. The computation writes
/// one `Doc` row through the context, in `compute` or (with `deliver`) in
/// `async_return`, and its result replaces all rows by one other row.
async fn cwe_async_entity_run(
  driver : &@driver.DatabaseDriver,
  deliver : Bool,
) -> String raise Error {
  let config = @core.AsyncConfig::new()
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "cwe_doc",
      entities=[
        @core.Entity::new("Src", properties=[@core.Property::string("code")]),
        @core.Entity::new("Doc", properties=[@core.Property::string("code")]),
      ],
      dictionaries=[
        @core.RealDictionary::new("doc_count", @core.ScalarType::Int),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("doc_feed"),
          target=@core.BindingTarget::Entity("Doc"),
          spec=@core.ComputationSpec::Custom(
            @core.CustomComputationSpec::new(
              name="doc_feed",
              async_config=Some(config),
            ),
          ),
        ),
        @core.ComputationBinding::new(
          id=Some("doc_count"),
          target=@core.BindingTarget::Global("doc_count"),
          spec=@core.ComputationSpec::Count(
            @core.CountSpec::new(record_name="Doc"),
          ),
        ),
      ],
    ),
  ])
  let reported : Array[String] = []
  let write = async fn(
    ctx : @runtime.ComputationContext,
  ) -> Unit raise @runtime.RuntimeError {
    let emitted : Array[@storage.RecordMutationEvent] = []
    let _ = ctx.create_owned_entity(
      "Doc",
      Map([("code", cwe_text("written"))]),
      emitted,
    )
    for ev in emitted {
      reported.push(cwe_describe(ev))
    }
  }
  let replacement : Array[Map[String, @driver.SqlValue]] = [
    Map([("code", cwe_text("replaced"))]),
  ]
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    registry=@computations.builtin_computation_registry(schema),
  )
  let eng = @async_computations.AsyncComputationEngine::new()
  eng.register(
    @async_computations.AsyncComputationDef::new(
      "doc_feed",
      @runtime.ComputationTarget::Entity("Doc"),
      data_dep_sources=["Src"],
      config~,
      skip_setup_init=Some(true),
      compute=async fn(ctx, _hid) {
        if deliver {
          @async_computations.AsyncComputeOutcome::Async(
            args=Json::null(),
            freshness_key=None,
          )
        } else {
          write(ctx)
          @async_computations.AsyncComputeOutcome::SyncEntityRecords(
            replacement,
          )
        }
      },
      async_return=async fn(rctx, _result, _args) {
        write(rctx.comp_ctx)
        @async_computations.AsyncReturnApplyResult::EntityRecords(replacement)
      },
    ),
  )
  eng.attach(ctrl)
  let spy = CweSpy::new(reported)
  ctrl.register_hook(spy)
  ctrl.setup()
  let tw = ctrl.test_writer(@test_support.TestCap::mint())
  let _ = tw.create_fact("Src", Map([("code", cwe_text("s"))]))
  for task in eng.list_tasks(driver, "doc_feed") {
    let _ = eng.complete_task_as_worker(
      driver,
      "doc_feed",
      task.id,
      Json::string("done"),
    )
    let _ = eng.handle_async_return(ctrl, "doc_feed", task.id)
  }
  let kinds = spy.events
    .filter(fn(d) { d.contains(" Doc/") })
    .map(fn(d) {
      let kind = if d.has_prefix("Create ") {
        "Create"
      } else if d.has_prefix("Delete ") {
        "Delete"
      } else {
        "Update"
      }
      let code = if d.contains("written") {
        "written"
      } else if d.contains("replaced") {
        "replaced"
      } else {
        "?"
      }
      kind + ":" + code
    })
  "rows=" +
  ctrl.find_records("Doc").length().to_string() +
  " count=" +
  @debug.to_string(ctrl.get_global_value("doc_count")) +
  " propagated=" +
  kinds.join(",")
}

///|
let cwe_replaced : String = "rows=1 count=Some(Int(1)) propagated=Create:written,Delete:written,Create:replaced"

///|
async test "computation write events: a compute that writes before replacing the rows of its entity is propagated in write order" {
  cwe_on_both("async_replace", cwe_replaced, async fn(driver) {
    cwe_async_entity_run(driver, false)
  })
}

///|
async test "computation write events: a delivered result whose callback writes before the rows are replaced is propagated in write order" {
  cwe_on_both("async_deliver", cwe_replaced, async fn(driver) {
    cwe_async_entity_run(driver, true)
  })
}

///|
/// The derived entity `Job(label, due_at, note, attempt_fence)` has a scheduled
/// trigger `job_due` and an external process `job_ep` with a timeout. The
/// custom computation `job_writer` does what the created `Trig.mode` says and
/// always returns Skip. Returns, after each step, the kind, status and payload
/// of every trigger row.
async fn cwe_trigger_run(
  driver : &@driver.DatabaseDriver,
) -> String raise Error {
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "cwe_trigger",
      entities=[
        @core.Entity::new("Trig", properties=[@core.Property::string("mode")]),
        @core.Entity::new("Job", properties=[
          @core.Property::string("label"),
          @core.Property::int("due_at", nullable=true),
          @core.Property::string("note", nullable=true),
          @core.Property::int("attempt_fence", nullable=true),
          @core.Property::string("state", nullable=true),
        ]),
      ],
      scheduled_triggers=[
        @core.ScheduledTriggerSpec::new(
          name="job_due",
          host_entity="Job",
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
      external_processes=[
        @core.ExternalProcessSpec::new(
          name="job_ep",
          host_entity="Job",
          attempt_fence_property="attempt_fence",
          outbox_topic="job.ep",
          timeout_ms=Some(3600000L),
        ),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("job_writer"),
          target=@core.BindingTarget::Entity("Job"),
          spec=@core.ComputationSpec::Custom(
            @core.CustomComputationSpec::new(name="job_writer", event_deps=[
              @core.EventDepSpec::new(
                "trig_create",
                "Trig",
                mutation_type=@core.MutationEventKind::Create,
              ),
            ]),
          ),
        ),
      ],
    ),
  ])
  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_custom_handlers(
    "job_writer",
    @computations.CustomComputationHandlers::new(
      compute_full=Some(fn(_ctx, _hid, _deps) {
        @runtime.ComputationOutput::Skip
      }),
      apply_event=Some(async fn(
        ctx,
        ev,
        _hid,
        _cur,
      ) -> @runtime.ComputationOutput raise @runtime.RuntimeError {
        let emitted : Array[@storage.RecordMutationEvent] = []
        match cwe_field(ev, "mode") {
          "create" => {
            let _ = ctx.create_owned_entity(
              "Job",
              Map([
                ("label", cwe_text("j")),
                ("due_at", cwe_int(4102444800000L)),
                ("note", cwe_text("first")),
              ]),
              emitted,
            )
          }
          "update" => {
            let _ = ctx.update_owned_entity(
              "Job",
              @storage.MatchExp::All,
              Map([("note", cwe_text("second"))]),
              emitted,
            )
          }
          _ => {
            let _ = ctx.delete_owned_entity(
              "Job",
              @storage.MatchExp::All,
              emitted,
            )
          }
        }
        @runtime.ComputationOutput::Skip
      }),
    ),
  )
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    registry=@computations.builtin_computation_registry(
      schema,
      callbacks=Some(cbs),
    ),
  )
  let triggers = @async_computations.ScheduledTriggerEngine::new(schema)
  @async_computations.OutboxEngine::new(schema).attach(ctrl)
  triggers.attach(ctrl)
  @async_computations.ExternalProcessEngine::new(schema).attach(ctrl)
  ctrl.setup()
  let tw = ctrl.test_writer(@test_support.TestCap::mint())
  let steps : Array[String] = []
  for mode in ["create", "update", "delete"] {
    let _ = tw.create_fact("Trig", Map([("mode", cwe_text(mode))]))
    let spec : Array[String] = []
    let timeout : Array[String] = []
    for t in triggers.list_triggers(driver) {
      let status = @debug.to_string(t.status)
      if t.trigger_kind == @async_computations.ScheduledTriggerKind::Spec {
        spec.push("due " + status + " " + t.payload.stringify())
      } else {
        timeout.push("timeout " + status)
      }
    }
    steps.push(mode + "[" + [..spec, ..timeout].join("; ") + "]")
  }
  steps.join(" ")
}

///|
async test "computation write events: scheduled triggers and external process timeouts follow rows a computation writes before Skip" {
  cwe_on_both(
    "triggers", "create[due Pending {\"note\":\"first\"}; timeout Pending] update[due Pending {\"note\":\"second\"}; timeout Pending] delete[due Cancelled {\"note\":\"second\"}; timeout Cancelled]",
    cwe_trigger_run,
  )
}
