// The durable timers a computation sets through its context. Each is told apart
// by its name and by the row it is for; it fires only while that row is there,
// and only for the computation that set it. Timers stored under the older key
// format are neither passed over nor fired.
//
// Every scenario runs on SQLite and on PostgreSQL.

///|
/// What a computation of an application does on a command (a created `CtCmd`,
/// whose `mode` and `host` it gets) and on a clock tick that is for a timer of
/// its own.
priv struct CtHandle {
  target : @runtime.ComputationTarget
  on_command : async (@runtime.ComputationContext, String, String) -> Unit raise @runtime.RuntimeError
  /// Gives the output for the host of the timer.
  on_timer : async (
    @runtime.ComputationContext,
    @storage.ComputationTimer,
    @driver.SqlValue?,
  ) -> @runtime.ComputationOutput raise @runtime.RuntimeError
  /// Ticks for no timer of its own.
  other_ticks : Ref[Int32]
}

///|
fn CtHandle::timer(
  self : CtHandle,
  ctx : @runtime.ComputationContext,
  event : @storage.RecordMutationEvent,
) -> @storage.ComputationTimer? {
  if event.record_name != @runtime.clock_tick_event_record_name {
    return None
  }
  let own = ctx.own_timer(css_event_text(event, "trigger_key"))
  if own is None {
    self.other_ticks.val = self.other_ticks.val + 1
  }
  own
}

///|
impl @runtime.ComputationHandle for CtHandle with fn id(_self) {
  "reported"
}

///|
impl @runtime.ComputationHandle for CtHandle with fn target(self) {
  self.target
}

///|
impl @runtime.ComputationHandle for CtHandle with fn kind(_self) {
  @runtime.ComputationKind::EventBased
}

///|
impl @runtime.ComputationHandle for CtHandle with fn data_dep_sources(_self) {
  []
}

///|
impl @runtime.ComputationHandle for CtHandle with fn event_dep_sources(_self) {
  ["CtCmd", @runtime.clock_tick_event_record_name]
}

///|
impl @runtime.ComputationHandle for CtHandle with fn plan_incremental(
  _self,
  _event,
) {
  @runtime.IncrementalPlan::Skip("event based")
}

///|
impl @runtime.ComputationHandle for CtHandle with fn resolve_target_ids(
  self,
  ctx,
  event,
) {
  match self.timer(ctx, event) {
    Some({ host_id: Some(host), .. }) => [host]
    // A command has no host. It is given one that need not exist, so that the
    // computation is asked.
    _ => ["-"]
  }
}

///|
impl @runtime.ComputationHandle for CtHandle with fn compute_full(
  _self,
  _ctx,
  _host_id,
) {
  @runtime.ComputationOutput::Skip
}

///|
impl @runtime.ComputationHandle for CtHandle with fn compute_incremental(
  _self,
  _ctx,
  _event,
  _host_id,
  _last_value,
) {
  @runtime.ComputationOutput::Skip
}

///|
impl @runtime.ComputationHandle for CtHandle with fn apply_event(
  self,
  ctx,
  event,
  _host_id,
  current,
) {
  if event.record_name == "CtCmd" {
    (self.on_command)(
      ctx,
      css_event_text(event, "mode"),
      css_event_text(event, "host"),
    )
    return @runtime.ComputationOutput::Skip
  }
  match self.timer(ctx, event) {
    Some(timer) => (self.on_timer)(ctx, timer, current)
    None => @runtime.ComputationOutput::Skip
  }
}

///|
/// Records `CtA` and `CtB` with the relation `CtLink` between them, and
/// `CtRow` and `CtTie`, which computations may write. The computation under
/// test, `timed`, is on `target`.
fn ct_schema(
  target : @core.BindingTarget,
) -> @core.Schema raise @core.SchemaError {
  let a = @core.Entity::new("CtA", properties=[
    @core.Property::string("p", nullable=true),
    @core.Property::string("q", nullable=true),
  ])
  let b = @core.Entity::new("CtB", properties=[
    @core.Property::string("p", nullable=true),
  ])
  let relation = fn(name : String, source : String, target : String) {
    @core.Relation::new(
      name=Some(name),
      source="CtA",
      source_property=source,
      target="CtB",
      target_property=target,
      cardinality=@core.Cardinality::ManyToMany,
      properties=[@core.Property::string("p", nullable=true)],
    )
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "ct",
      entities=[
        a,
        b,
        @core.Entity::new("CtRow", properties=[
          @core.Property::string("p", nullable=true),
        ]),
        @core.Entity::new("CtCmd", properties=[
          @core.Property::string("mode"),
          @core.Property::string("host"),
        ]),
      ],
      relations=[
        relation("CtLink", "links", "linked"),
        relation("CtTie", "ties", "tied"),
      ],
      dictionaries=[
        @core.RealDictionary::new("ct_log", @core.ScalarType::String),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("timed"),
          target~,
          spec=@core.ComputationSpec::Custom(
            @core.CustomComputationSpec::new(name="ct_cb", event_deps=[
              @core.EventDepSpec::new("cmd", "CtCmd"),
            ]),
          ),
        ),
      ],
    ),
  ])
}

///|
async fn ct_controller(
  driver : &@driver.DatabaseDriver,
  schema : @core.Schema,
  handle : (@runtime.ComputationTarget) -> CtHandle,
) -> (@runtime.Controller, @axiom.ScheduledTriggerEngine) raise Error {
  let clock = @runtime.ManualClock::new(initial_ms=100L)
  let ctrl = @runtime.Controller::new(schema, driver, clock~)
  ctrl.register_custom_computation_binding_factory("ct_cb", fn(
    _id,
    target,
    _binding,
  ) {
    handle(target)
  })
  let engine = @axiom.ScheduledTriggerEngine::new(
    schema,
    clock~,
    max_retries=2,
    retry_backoff_ms=10L,
  )
  engine.attach(ctrl)
  ctrl.setup()
  (ctrl, engine)
}

///|
async fn ct_command(
  ctrl : @runtime.Controller,
  mode : String,
  host : String,
) -> Unit raise Error {
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "CtCmd",
      Map([("mode", css_text(mode)), ("host", css_text(host))]),
    )
}

///|
/// Name, payload and due time of the waiting timers.
async fn ct_waiting(
  engine : @axiom.ScheduledTriggerEngine,
  driver : &@driver.DatabaseDriver,
) -> Array[(String?, String, Int64)] raise Error {
  let out = engine
    .list_triggers(driver, status=Some(@axiom.ScheduledTriggerStatus::Pending))
    .map(t => {
      (
        @storage.ComputationTimer::from_key(t.trigger_key).unwrap().name,
        t.payload.stringify(),
        t.due_at_ms,
      )
    })
  out.sort_by_key(t => t.2)
  out
}

///|
async test "a computation on the database as a whole keeps several timers, and each fires for itself" {
  css_on_both("ct_global", async fn(driver) {
    let other_ticks = Ref(0)
    let (ctrl, engine) = ct_controller(
      driver,
      ct_schema(@core.BindingTarget::Global("ct_log")),
      target => {
        target,
        other_ticks,
        on_command: async fn(
          ctx,
          mode,
          name,
        ) -> Unit raise @runtime.RuntimeError {
          for timer in [("early", 1_000L), ("late", 2_000L)] {
            if mode == "set" || name == timer.0 {
              ctx.schedule_timer(
                host_id=None,
                name=Some(timer.0),
                due_at_ms=timer.1,
                payload_json=Some("{\"for\":\"" + timer.0 + "\"}"),
                cancel=mode == "cancel",
              )
            }
          }
        },
        on_timer: fn(ctx, timer, current) {
          let log = current.bind(@driver.SqlValue::as_text).unwrap_or("")
          @runtime.ComputationOutput::Value(
            css_text(
              log +
              timer.name.unwrap_or("?") +
              "@" +
              ctx.now_ms.to_string() +
              ";",
            ),
          )
        },
      },
    )
    let log = async fn() raise Error { ctrl.get_global_value("ct_log") }
    ct_command(ctrl, "set", "")
    assert_eq(ct_waiting(engine, driver), [
      (Some("early"), "{\"for\":\"early\"}", 1_000L),
      (Some("late"), "{\"for\":\"late\"}", 2_000L),
    ])
    // Both fire, each when it is due.
    let _ = engine.drain_due_triggers(ctrl, now_ms=Some(1_500L))
    assert_eq(log(), Some(css_text("early@1500;")))
    let _ = engine.drain_due_triggers(ctrl, now_ms=Some(2_500L))
    assert_eq(log(), Some(css_text("early@1500;late@2500;")))
    // With one cancelled the other fires as before, whichever it is.
    for
      cancelled in [
        ("early", "early@1500;late@2500;late@2500;"),
        ("late", "early@1500;late@2500;late@2500;early@2500;"),
      ] {
      ct_command(ctrl, "set", "")
      ct_command(ctrl, "cancel", cancelled.0)
      assert_eq(ct_waiting(engine, driver).length(), 1)
      let _ = engine.drain_due_triggers(ctrl, now_ms=Some(2_500L))
      assert_eq(
        (cancelled.0, log()),
        (cancelled.0, Some(css_text(cancelled.1))),
      )
      assert_eq(ct_waiting(engine, driver), [])
    }
    // A tick for no timer is none of its own.
    assert_eq(other_ticks.val, 0)
    let _ = ctrl.recompute_time_dependent()
    assert_true(other_ticks.val > 0)
    assert_eq(
      log(),
      Some(css_text("early@1500;late@2500;late@2500;early@2500;")),
    )
  })
}

///|
let ct_records : Array[String] = ["CtA", "CtB", "CtRow", "CtLink", "CtTie"]

///|
/// The rows of a record, an entity or a relation.
async fn ct_rows_of(
  ctrl : @runtime.Controller,
  record : String,
) -> Array[@storage.Record] raise Error {
  if record is ("CtLink" | "CtTie") {
    ctrl.find_relations(record)
  } else {
    ctrl.find_records(record)
  }
}

///|
/// All rows of the records of `ct_schema`, in one comparable text.
async fn ct_rows(ctrl : @runtime.Controller) -> String raise Error {
  let out = StringBuilder()
  for record in ct_records {
    for row in ct_rows_of(ctrl, record) {
      out.write_string(record + Debug::to_repr(row.fields).to_string() + "\n")
    }
  }
  out.to_string()
}

///|
/// What came of each timer a drain took, by the host it was for.
fn ct_outcomes(
  outcomes : Array[@axiom.DrainTriggerOutcome],
) -> Array[(String, String)] {
  let out = outcomes.map(outcome => {
    match outcome {
      Fired(record_id~, ..) => (record_id, "fired")
      StaleFenceSkipped(record_id~, ..) => (record_id, "skipped")
      FailedRetry(..) => ("?", "failed")
      MovedToDeadLetter(..) => ("?", "dead letter")
      Rescheduled(..) => ("?", "rescheduled")
    }
  })
  out.sort()
  out
}

///|
async test "a timer for a row that is not there, or is of another record, is skipped and changes nothing" {
  let targets : Array[(String, @core.BindingTarget)] = [
    ("CtA", @core.BindingTarget::Property(record="CtA", property="p")),
    (
      "CtA",
      @core.BindingTarget::Properties(record="CtA", properties=["p", "q"]),
    ),
    ("CtLink", @core.BindingTarget::Property(record="CtLink", property="p")),
    ("CtRow", @core.BindingTarget::Entity("CtRow")),
    ("CtTie", @core.BindingTarget::Relation("CtTie")),
  ]
  for i, case in targets {
    let (record, target) = case
    css_on_both("ct_host_" + i.to_string(), async fn(driver) {
      let fired : Array[String] = []
      let (ctrl, engine) = ct_controller(driver, ct_schema(target), target => {
        target,
        other_ticks: Ref(0),
        on_command: async fn(
          ctx,
          mode,
          host,
        ) -> Unit raise @runtime.RuntimeError {
          let emitted : Array[@storage.RecordMutationEvent] = []
          match mode {
            "make row" => {
              let _ = ctx.create_owned_entity(
                "CtRow",
                Map([("id", css_text(host))]),
                emitted,
              )
            }
            "make tie" => {
              let _ = ctx.create_owned_relation("CtTie", "a", "b", emitted)
            }
            _ => ctx.schedule_timer(host_id=Some(host), due_at_ms=1_000L)
          }
        },
        on_timer: async fn(
          ctx,
          timer,
          _current,
        ) -> @runtime.ComputationOutput raise @runtime.RuntimeError {
          let host = timer.host_id.unwrap()
          fired.push(host)
          let ticked = css_text("ticked")
          let emitted : Array[@storage.RecordMutationEvent] = []
          match ctx.schema().resolved_bindings()[0].target {
            Entity(entity) => {
              let _ = ctx.update_owned_entity(
                entity,
                @storage.MatchExp::Eq("id", css_text(host)),
                Map([("p", ticked)]),
                emitted,
              )
              @runtime.ComputationOutput::Mutations
            }
            Relation(relation) => {
              let _ = ctx.update_owned_relation_by_id(
                relation,
                host,
                Map([("p", ticked)]),
                emitted,
              )
              @runtime.ComputationOutput::Mutations
            }
            _ => @runtime.ComputationOutput::RecordPatch(Map([("p", ticked)]))
          }
        },
      })
      let tw = ctrl.test_writer(@test_support.TestCap::mint())
      let _ = tw.create_fact("CtA", Map([("id", css_text("a"))]))
      let _ = tw.create_fact("CtB", Map([("id", css_text("b"))]))
      let _ = tw.create_relation("CtLink", "a", "b")
      if record == "CtRow" {
        ct_command(ctrl, "make row", "r")
      }
      if record == "CtTie" {
        ct_command(ctrl, "make tie", "")
      }
      let id_in = async fn(record : String) raise Error {
        ct_rows_of(ctrl, record).get(0).bind(row => row.id())
      }
      let own = id_in(record).unwrap()
      // No row anywhere, and the row of every other record.
      let strangers = ["nope"]
      for other in ct_records {
        if other != record && id_in(other) is Some(id) {
          strangers.push(id)
        }
      }
      assert_true(strangers.length() >= 3)
      for host in strangers {
        ct_command(ctrl, "set", host)
      }
      let before = ct_rows(ctrl)
      let skipped = strangers.map(host => (host, "skipped"))
      skipped.sort()
      assert_eq(
        (
          target,
          ct_outcomes(engine.drain_due_triggers(ctrl, now_ms=Some(1_500L))),
          fired,
        ),
        (target, skipped, []),
      )
      assert_eq(ct_rows(ctrl), before)
      // The row it is for: fires, and changes that row.
      ct_command(ctrl, "set", own)
      assert_eq(
        (
          target,
          ct_outcomes(engine.drain_due_triggers(ctrl, now_ms=Some(1_500L))),
          fired,
        ),
        (target, [(own, "fired")], [own]),
      )
      let after = ct_rows(ctrl)
      assert_true(after != before)
      assert_eq(after.replace(old="Text(\"ticked\")", new="Null"), before)
    })
  }
}

///|
/// The links of a relation stored as a foreign key are values in a column of an entity. A timer
/// for one of them would never find its row, so it is refused when it is set; one on no row, told
/// apart by its name, fires.
async test "a timer for a link that is stored as a foreign key is refused when it is set" {
  for cardinality in [@core.Cardinality::ManyToOne, OneToMany, OneToOne] {
    css_on_both("ct_fk", async fn(driver) {
      let schema = @core.Schema::compile([
        @core.SchemaModule::new(
          "ct_fk",
          entities=[
            @core.Entity::new("CtA", properties=[]),
            @core.Entity::new("CtB", properties=[]),
            @core.Entity::new("CtCmd", properties=[
              @core.Property::string("mode"),
              @core.Property::string("host"),
            ]),
          ],
          relations=[
            @core.Relation::new(
              name=Some("CtFk"),
              source="CtA",
              source_property="to",
              target="CtB",
              target_property="from",
              cardinality~,
            ),
          ],
          computation_bindings=[
            @core.ComputationBinding::new(
              id=Some("timed"),
              target=@core.BindingTarget::Relation("CtFk"),
              spec=@core.ComputationSpec::Custom(
                @core.CustomComputationSpec::new(name="ct_cb", event_deps=[
                  @core.EventDepSpec::new("cmd", "CtCmd"),
                ]),
              ),
            ),
          ],
        ),
      ])
      let fired : Array[String?] = []
      let (ctrl, engine) = ct_controller(driver, schema, target => {
        target,
        other_ticks: Ref(0),
        on_command: async fn(
          ctx,
          mode,
          host,
        ) -> Unit raise @runtime.RuntimeError {
          let _ = ctx.create_owned_relation("CtFk", "a", "b", [])
          if mode == "named" {
            ctx.schedule_timer(host_id=None, name=Some(host), due_at_ms=1_000L)
          } else {
            ctx.schedule_timer(
              host_id=Some(host),
              due_at_ms=1_000L,
              cancel=mode == "cancel",
            )
          }
        },
        on_timer: fn(_ctx, timer, _current) {
          fired.push(timer.name)
          @runtime.ComputationOutput::Skip
        },
      })
      let tw = ctrl.test_writer(@test_support.TestCap::mint())
      let _ = tw.create_fact("CtA", Map([("id", css_text("a"))]))
      let _ = tw.create_fact("CtB", Map([("id", css_text("b"))]))
      for mode in ["set", "cancel"] {
        for host in ["a", "b", "a->b"] {
          let outcome = css_outcome(async fn() raise Error {
            ct_command(ctrl, mode, host)
          })
          assert_true(outcome.contains("has no rows of its own"))
        }
      }
      // Refused whole: neither the link nor a timer is there.
      assert_eq(ctrl.find_relations("CtFk").length(), 0)
      assert_eq(engine.list_triggers(driver).length(), 0)
      ct_command(ctrl, "named", "a")
      assert_eq(
        ct_outcomes(engine.drain_due_triggers(ctrl, now_ms=Some(1_500L))),
        [("__global__", "fired")],
      )
      assert_eq(fired, [Some("a")])
    })
  }
}

///|
/// Stores a timer as the older version did: under a key that names the
/// computation and the host with a colon between them.
async fn ct_store_older_timer(
  driver : &@driver.DatabaseDriver,
  key : String,
  record : String,
  host : String,
) -> Unit raise Error {
  let d = driver.dialect()
  let _ = driver.execute(
    "UPDATE \"_ScheduledTrigger_\" SET \"trigger_key\" = " +
    d.placeholder(1) +
    " WHERE \"host_entity\" = " +
    d.placeholder(2) +
    " AND \"record_id\" = " +
    d.placeholder(3),
    [css_text(key), css_text(record), css_text(host)],
  )
}

///|
async fn ct_triggers(driver : &@driver.DatabaseDriver) -> String raise Error {
  Debug::to_repr(
    driver
    .query(
      "SELECT \"trigger_key\", \"host_entity\", \"record_id\", \"status\", \"due_at_ms\" FROM \"_ScheduledTrigger_\" ORDER BY \"trigger_key\"",
      [],
    )
    .map(row => row.values),
  ).to_string()
}

///|
async test "a timer under the older key format stops the next one on its row, and is never fired" {
  css_on_both("ct_older", async fn(driver) {
    let fired : Array[String] = []
    let (ctrl, engine) = ct_controller(
      driver,
      ct_schema(@core.BindingTarget::Property(record="CtA", property="p")),
      target => {
        target,
        other_ticks: Ref(0),
        on_command: async fn(
          ctx,
          mode,
          host,
        ) -> Unit raise @runtime.RuntimeError {
          ctx.schedule_timer(
            host_id=Some(host),
            due_at_ms=1_000L,
            cancel=mode == "cancel",
          )
        },
        on_timer: fn(_ctx, timer, _current) {
          fired.push(timer.host_id.unwrap())
          @runtime.ComputationOutput::Skip
        },
      },
    )
    let tw = ctrl.test_writer(@test_support.TestCap::mint())
    for id in ["a1", "a2"] {
      let _ = tw.create_fact("CtA", Map([("id", css_text(id))]))
      ct_command(ctrl, "set", id)
    }
    ct_store_older_timer(driver, "realtime:timed:a1", "CtA", "a1")
    let before = ct_triggers(driver)
    for mode in ["set", "cancel"] {
      let outcome = css_outcome(async fn() raise Error {
        ct_command(ctrl, mode, "a1")
      })
      assert_true(outcome.contains("OlderInternalState"))
      assert_true(outcome.contains("realtime:timed:a1"))
      assert_true(outcome.contains("upgrade"))
      assert_eq((mode, ct_triggers(driver)), (mode, before))
    }
    // Also while a process has claimed it.
    let mark = async fn(status : String) raise Error {
      let n = driver.execute(
        "UPDATE \"_ScheduledTrigger_\" SET \"status\" = '" +
        status +
        "' WHERE \"trigger_key\" = 'realtime:timed:a1'",
        [],
      )
      assert_eq(n.rows_affected, 1L)
    }
    mark(@async_computations.ScheduledTriggerStatus::Leased.to_db_string())
    let leased = ct_triggers(driver)
    assert_true(leased != before)
    for mode in ["set", "cancel"] {
      let outcome = css_outcome(async fn() raise Error {
        ct_command(ctrl, mode, "a1")
      })
      assert_eq((mode, outcome.contains("OlderInternalState")), (mode, true))
      assert_eq((mode, ct_triggers(driver)), (mode, leased))
    }
    mark(@async_computations.ScheduledTriggerStatus::Pending.to_db_string())
    // The timers of other rows go on.
    ct_command(ctrl, "cancel", "a2")
    ct_command(ctrl, "set", "a2")
    // When it is due it fails, and says why, until nobody tries any more.
    let first = engine.drain_due_triggers(ctrl, now_ms=Some(1_500L))
    assert_eq(ct_outcomes(first), [("?", "failed"), ("a2", "fired")])
    for outcome in first {
      if outcome is FailedRetry(error~, ..) {
        assert_true(error.contains("upgrade"))
      }
    }
    let mut last = []
    for i in 1..<4 {
      let now = 1_500L + i.to_int64() * 100_000L
      let next = engine.drain_due_triggers(ctrl, now_ms=Some(now))
      if !next.is_empty() {
        last = ct_outcomes(next)
      }
    }
    assert_eq(last, [("?", "dead letter")])
    assert_eq(fired, ["a2"])
    // It is no longer waiting: its row can have a timer again.
    ct_command(ctrl, "set", "a1")
    let _ = engine.drain_due_triggers(ctrl, now_ms=Some(1_000_000L))
    assert_eq(fired, ["a2", "a1"])
  })
}

///|
async test "the timer engine takes a request only from the computation it is for" {
  css_on_both("ct_forged", async fn(driver) {
    let schema = ct_schema(
      @core.BindingTarget::Property(record="CtA", property="p"),
    )
    let (ctrl, engine) = ct_controller(driver, schema, target => {
      target,
      other_ticks: Ref(0),
      on_command: (_ctx, _mode, _host) => (),
      on_timer: (_ctx, _timer, _current) => @runtime.ComputationOutput::Skip,
    })
    let ask = async fn(
      owner : @runtime.ComputationOwner?,
      computation_id : String,
      key_of : String,
      record_name : String,
      record_id : String,
    ) raise Error {
      let outcome = css_outcome(async fn() raise Error {
        @driver.with_transaction(@kernel.Cap::mint(), driver, async fn(
          tx,
        ) raise Error {
          let ctx = @runtime.ComputationContext::new(
            @kernel.Cap::mint(),
            storage=ctrl.storage(@kernel.Cap::mint()),
            tx~,
            now_ms=100L,
            active_owner=owner,
          )
          @runtime.RuntimeHook::on_schedule_timer(
            engine,
            tx,
            ctx,
            @runtime.TimerScheduleRequest::new(
              computation_id~,
              trigger_key=@storage.ComputationTimer::{
                computation_id: key_of,
                name: None,
                host_id: Some("h"),
              }.key(),
              record_name~,
              record_id~,
              due_at_ms=1_000L,
            ),
          )
        })
      })
      if outcome.contains("DerivedFieldWriteForbidden") {
        "refused"
      } else {
        outcome
      }
    }
    let timed = Some(
      @runtime.ComputationOwner::of_binding(schema.resolved_bindings()[0]),
    )
    assert_eq(
      [
        ask(None, "timed", "timed", "CtA", "h"),
        ask(timed, "other", "other", "CtA", "h"),
        ask(timed, "other", "timed", "CtA", "h"),
        ask(timed, "timed", "other", "CtA", "h"),
        ask(timed, "timed", "timed", "CtB", "h"),
        ask(timed, "timed", "timed", "CtA", "elsewhere"),
      ],
      Array::make(6, "refused"),
    )
    assert_eq(ct_waiting(engine, driver), [])
    assert_eq(ask(timed, "timed", "timed", "CtA", "h"), "accepted")
    assert_eq(ct_waiting(engine, driver), [(None, "{}", 1_000L)])
  })
}
