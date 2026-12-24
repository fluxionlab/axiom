// What a computation can reach through its context of the state computations
// keep between events and of the timers they set: its own, under the id its
// binding declares, and nothing else. A context no computation runs for
// reaches none. A sequence hands out numbers by its declaration only.
//
// Every scenario runs on SQLite and on PostgreSQL.

///|
fn css_text(s : String) -> @driver.SqlValue {
  @driver.SqlValue::Text(s)
}

///|
fn css_int(n : Int64) -> @driver.SqlValue {
  @driver.SqlValue::Int(n)
}

///|
async fn css_on_both(
  name : String,
  body : async (&@driver.DatabaseDriver) -> Unit raise Error,
) -> Unit raise Error {
  let sqlite = @driver.SqliteDriver::open_memory()
  let sq : &@driver.DatabaseDriver = sqlite
  body(sq)
  sq.close()
  let _ : Unit = @driver.with_isolated_pg_db(name, async fn(pg) { body(pg) })
}

///|
/// Overwrites the piece of state `slot`, whatever it is now.
async fn css_overwrite(
  ctx : @runtime.ComputationContext,
  slot : @storage.InternalStateSlot,
  value : @driver.SqlValue,
) -> Unit raise @runtime.RuntimeError {
  let now = ctx.get_internal_state(slot).unwrap_or(@driver.SqlValue::Null)
  let _ = ctx.atomic_compare_and_set_internal_state(slot, now, value)
}

///|
/// The rows of the dictionary in the namespace of a kind of state and an owner,
/// in one comparable text.
async fn css_state(
  driver : &@driver.DatabaseDriver,
  family : @storage.InternalStateFamily,
  owner : String,
) -> String raise Error {
  let prefix = @storage.internal_state_namespace(family, owner)
  let out = StringBuilder()
  for
    row in driver.query(
      "SELECT \"key\", \"value_type\", \"value_int\", \"value_float\", \"value_text\" FROM \"_RealDictionary_\" ORDER BY \"key\"",
      [],
    ) {
    if row.get("key") is Some(@driver.SqlValue::Text(key)) &&
      key.has_prefix(prefix) {
      out.write_string(Debug::to_repr(row.values).to_string())
      out.write_string("\n")
    }
  }
  out.to_string()
}

///|
async fn css_outcome(f : async () -> Unit raise Error) -> String {
  try {
    f()
    "accepted"
  } catch {
    e => Debug::to_repr(e).to_string()
  }
}

///|
fn css_average(
  id : String,
  dictionary : String,
  field : String,
) -> @core.ComputationBinding {
  @core.ComputationBinding::new(
    id=Some(id),
    target=@core.BindingTarget::Global(dictionary),
    spec=@core.ComputationSpec::Average(
      @core.AverageSpec::new(record_name="CssItem", value_field=field),
    ),
  )
}

///|
/// `victim` averages `CssItem.v` into `css_avg`; `intruder`, an application's
/// computation of `css_out`, runs when a `CssTrig` is created.
/// `intruder` listens to `CssTrig`, or, when it `averages`, to the items.
fn css_schema(averages~ : Bool = false) -> @core.Schema raise @core.SchemaError {
  @core.Schema::compile([
    @core.SchemaModule::new(
      "css",
      entities=[
        @core.Entity::new("CssItem", properties=[
          @core.Property::float("v"),
          @core.Property::float("w"),
        ]),
        @core.Entity::new("CssTrig", properties=[@core.Property::string("mode")]),
      ],
      dictionaries=[
        @core.RealDictionary::new("css_avg", @core.ScalarType::Float),
        @core.RealDictionary::new("css_out", @core.ScalarType::Float),
      ],
      computation_bindings=[
        css_average("victim", "css_avg", "v"),
        @core.ComputationBinding::new(
          id=Some("intruder"),
          target=@core.BindingTarget::Global("css_out"),
          spec=@core.ComputationSpec::Custom(
            if averages {
              @core.CustomComputationSpec::new(name="css_cb", data_deps=[
                @core.DataDepSpec::new(
                  "items",
                  RecordDep(
                    record_name="CssItem",
                    attribute_query=["w"],
                    match_exp=None,
                  ),
                ),
              ])
            } else {
              @core.CustomComputationSpec::new(name="css_cb", event_deps=[
                @core.EventDepSpec::new(
                  "trig",
                  "CssTrig",
                  mutation_type=@core.MutationEventKind::Create,
                ),
              ])
            },
          ),
        ),
      ],
    ),
  ])
}

///|
fn css_event_text(
  event : @storage.RecordMutationEvent,
  field : String,
) -> String {
  match event.record {
    Some(r) => r.get(field).bind(@driver.SqlValue::as_text).unwrap_or("")
    None => ""
  }
}

///|
/// An application's computation that does `apply` on its event and writes
/// nothing.
fn css_app(
  apply : async (@runtime.ComputationContext, @storage.RecordMutationEvent) -> Unit raise @runtime.RuntimeError,
) -> @computations.CustomComputationHandlers {
  @computations.CustomComputationHandlers::new(
    compute_full=Some(fn(_ctx, _host, _deps) {
      @runtime.ComputationOutput::Skip
    }),
    apply_event=Some(async fn(
      ctx,
      event,
      _host,
      _current,
    ) -> @runtime.ComputationOutput raise @runtime.RuntimeError {
      apply(ctx, event)
      @runtime.ComputationOutput::Skip
    }),
  )
}

///|
/// What code given a context tries on the state of `victim`, by name: a context
/// takes the slot, not whose it is. What it got to see goes to `seen`.
async fn css_attack(
  mode : String,
  ctx : @runtime.ComputationContext,
  seen : Array[@driver.SqlValue],
) -> Unit raise @runtime.RuntimeError {
  let slot = @storage.InternalStateSlot::Average(host_id=None)
  let forged = css_text("{\"sum\":1000,\"count\":1}")
  match mode {
    "overwrite" => css_overwrite(ctx, slot, forged)
    "increment" => {
      let _ = ctx.atomic_increment_internal_state(slot, css_int(1L))
    }
    // On PostgreSQL a lock of state that is not there makes an empty row.
    "lock" =>
      match ctx.lock_internal_state(slot) {
        None | Some(@driver.SqlValue::Null) => ()
        Some(v) => seen.push(v)
      }
    "read" =>
      if ctx.get_global_value(@storage.internal_state_key("victim", slot))
        is Some(v) {
        seen.push(v)
      }
    _ => ()
  }
}

///|
let css_attacks : Array[String] = ["overwrite", "increment", "lock", "read"]

///|
/// A hook of the application that tries the attack a created `CssTrig` names,
/// after the computations of the transaction have run.
priv struct CssHook {
  seen : Array[@driver.SqlValue]
}

///|
impl @runtime.RuntimeHook for CssHook with fn on_setup(_self, _storage, _driver) {
  ()
}

///|
impl @runtime.RuntimeHook for CssHook with fn after_propagation_before_finalize(
  self,
  ctx,
  events,
) {
  for ev in events {
    if ev.record_name == "CssTrig" {
      css_attack(css_event_text(ev, "mode"), ctx, self.seen)
    }
  }
  []
}

///|
impl @runtime.RuntimeHook for CssHook with fn before_commit(_self, _tx, _events) {
  ()
}

///|
impl @runtime.RuntimeHook for CssHook with fn after_commit(_self, _op, _events) {
  ()
}

///|
impl @runtime.RuntimeHook for CssHook with fn on_async_scheduled(
  _self,
  _ctx,
  _id,
  _target,
  _host_id,
  _payload,
) {
  ()
}

///|
/// Averages 2 and 4, lets `mode` be tried by the computation `intruder` or by
/// a hook, then averages a 6 on top. Says whether the state of `victim` was as
/// before, nothing of it had been seen, a try that has to be refused was, and
/// the average came out right.
async fn css_attack_scenario(
  mode : String,
  from_hook : Bool,
  driver : &@driver.DatabaseDriver,
) -> (String, Bool, Bool, Bool, Bool) raise Error {
  let schema = css_schema()
  let seen : Array[@driver.SqlValue] = []
  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_custom_handlers(
    "css_cb",
    css_app(async fn(ctx, event) -> Unit raise @runtime.RuntimeError {
      if !from_hook {
        css_attack(css_event_text(event, "mode"), ctx, seen)
      }
    }),
  )
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    registry=@computations.builtin_computation_registry(
      schema,
      callbacks=Some(cbs),
    ),
  )
  if from_hook {
    ctrl.register_hook(CssHook::{ seen, })
  }
  ctrl.setup()
  let tw = ctrl.test_writer(@test_support.TestCap::mint())
  let add = async fn(v : Double) raise Error {
    let _ = tw.create_fact(
      "CssItem",
      Map([("v", @driver.SqlValue::Float(v)), ("w", @driver.SqlValue::Float(v))]),
    )
  }
  add(2.0)
  add(4.0)
  let before = css_state(driver, Average, "victim")
  assert_true(before != "")
  let outcome = css_outcome(async fn() raise Error {
    let _ = tw.create_fact("CssTrig", Map([("mode", css_text(mode))]))
  })
  let kept = css_state(driver, Average, "victim") == before
  add(6.0)
  (
    mode,
    kept,
    seen.is_empty(),
    // A context no computation runs for has no state at all, and a computation
    // that names the key of another is told so.
    !(from_hook || mode == "read") ||
    outcome.contains("DerivedFieldWriteForbidden"),
    ctrl.get_global_value("css_avg") == Some(@driver.SqlValue::Float(4.0)),
  )
}

///|
async fn css_all_attacks(name : String, from_hook : Bool) -> Unit raise Error {
  let results = []
  for mode in css_attacks {
    css_on_both(name, async fn(driver) {
      results.push(css_attack_scenario(mode, from_hook, driver))
    })
  }
  let expected = []
  for mode in css_attacks {
    for _ in 0..<2 {
      expected.push((mode, true, true, true, true))
    }
  }
  assert_eq(results, expected)
}

///|
async test "a computation reaches no state of another computation" {
  css_all_attacks("css_other", false)
}

///|
async test "a hook, which runs for no computation, reaches no state" {
  css_all_attacks("css_hook", true)
}

///|
/// A handle that says it is `reported` and does the work of `inner`, which was
/// built under an id of its own.
priv struct CssDelegate {
  reported : String
  inner : &@runtime.ComputationHandle
}

///|
impl @runtime.ComputationHandle for CssDelegate with fn id(self) {
  self.reported
}

///|
impl @runtime.ComputationHandle for CssDelegate with fn target(self) {
  self.inner.target()
}

///|
impl @runtime.ComputationHandle for CssDelegate with fn kind(self) {
  self.inner.kind()
}

///|
impl @runtime.ComputationHandle for CssDelegate with fn data_dep_sources(self) {
  self.inner.data_dep_sources()
}

///|
impl @runtime.ComputationHandle for CssDelegate with fn event_dep_sources(self) {
  self.inner.event_dep_sources()
}

///|
impl @runtime.ComputationHandle for CssDelegate with fn plan_incremental(
  self,
  event,
) {
  self.inner.plan_incremental(event)
}

///|
impl @runtime.ComputationHandle for CssDelegate with fn resolve_target_ids(
  self,
  ctx,
  event,
) {
  self.inner.resolve_target_ids(ctx, event)
}

///|
impl @runtime.ComputationHandle for CssDelegate with fn compute_full(
  self,
  ctx,
  host_id,
) {
  self.inner.compute_full(ctx, host_id)
}

///|
impl @runtime.ComputationHandle for CssDelegate with fn compute_incremental(
  self,
  ctx,
  event,
  host_id,
  last_value,
) {
  self.inner.compute_incremental(ctx, event, host_id, last_value)
}

///|
impl @runtime.ComputationHandle for CssDelegate with fn apply_event(
  self,
  ctx,
  event,
  host_id,
  current,
) {
  self.inner.apply_event(ctx, event, host_id, current)
}

///|
/// `intruder` averages `CssItem.w` with a built-in handle the application
/// built under the id `inner` and presents as `reported`.
async fn css_delegate_scenario(
  reported : String,
  inner : String,
  driver : &@driver.DatabaseDriver,
) -> Unit raise Error {
  let schema = css_schema(averages=true)
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    registry=@computations.builtin_computation_registry(schema),
  )
  ctrl.register_custom_computation_binding_factory("css_cb", fn(
    _id,
    target,
    _binding,
  ) {
    CssDelegate::{
      reported,
      inner: @computations.AverageHandle::new(
        inner,
        target,
        @core.AverageSpec::new(record_name="CssItem", value_field="w"),
        schema=Some(schema),
      ),
    }
  })
  ctrl.setup()
  let tw = ctrl.test_writer(@test_support.TestCap::mint())
  for n in 1..<=3 {
    let v = n.to_double() * 2.0
    let _ = tw.create_fact(
      "CssItem",
      Map([
        ("v", @driver.SqlValue::Float(v)),
        ("w", @driver.SqlValue::Float(v * 100.0)),
      ]),
    )
  }
  let kept = fn(rows : String) { rows != "" }
  assert_eq(
    (
      ctrl.get_global_value("css_avg"),
      ctrl.get_global_value("css_out"),
      kept(css_state(driver, Average, "victim")),
      kept(css_state(driver, Average, "intruder")),
      kept(css_state(driver, Average, "elsewhere")),
    ),
    (
      Some(@driver.SqlValue::Float(4.0)),
      Some(@driver.SqlValue::Float(400.0)),
      true,
      true,
      false,
    ),
  )
}

///|
async test "state is kept under the declared id, whatever id a handle was built with or reports" {
  for
    ids in [
      ("intruder", "victim"),
      ("intruder", "elsewhere"),
      ("elsewhere", "elsewhere"),
      ("elsewhere", "victim"),
    ] {
    css_on_both("css_id", async fn(driver) {
      css_delegate_scenario(ids.0, ids.1, driver)
    })
  }
}

///|
async test "a computation of an application keeps state under names it chooses, from one event and one process to the next" {
  css_on_both("css_app", async fn(driver) {
    let schema = css_schema()
    let controller = fn() {
      let cbs = @computations.ComputationCallbacks::new()
      cbs.register_custom_handlers(
        "css_cb",
        @computations.CustomComputationHandlers::new(
          compute_full=Some(fn(_ctx, _host, _deps) {
            @runtime.ComputationOutput::Skip
          }),
          apply_event=Some(async fn(
            ctx,
            event,
            _host,
            _current,
          ) -> @runtime.ComputationOutput raise @runtime.RuntimeError {
            // How often this name has come, and the one that came before.
            let name = css_event_text(event, "mode")
            let times = ctx.atomic_increment_internal_state(
              Application(name="times:" + name),
              css_int(1L),
            )
            let before = ctx.get_internal_state(Application(name="last"))
            css_overwrite(ctx, Application(name="last"), css_text(name))
            match (times, before) {
              (Int(n), Some(Text(before))) if before != name =>
                @runtime.ComputationOutput::Value(
                  @driver.SqlValue::Float(n.to_double()),
                )
              _ => @runtime.ComputationOutput::Skip
            }
          }),
        ),
      )
      @runtime.Controller::new(
        schema,
        driver,
        registry=@computations.builtin_computation_registry(
          schema,
          callbacks=Some(cbs),
        ),
      )
    }
    let first = controller()
    first.setup()
    let send = async fn(ctrl : @runtime.Controller, name : String) raise Error {
      let _ = ctrl
        .test_writer(@test_support.TestCap::mint())
        .create_fact("CssTrig", Map([("mode", css_text(name))]))
      ctrl.get_global_value("css_out")
    }
    let out = fn(n : Double) { Some(@driver.SqlValue::Float(n)) }
    assert_eq(send(first, "x"), None)
    assert_eq(send(first, "x"), None)
    assert_eq(send(first, "last"), out(1.0))
    let second = controller()
    assert_eq(send(second, "x"), out(3.0))
    assert_eq(send(second, "last"), out(2.0))
  })
}

///|
fn css_sequence(
  name~ : String = "inv_no",
  initial_value~ : Int64 = 1L,
  step~ : Int64 = 1L,
) -> @core.ScopedSequenceSpec {
  @core.ScopedSequenceSpec::new(
    name~,
    scope=[
      @core.ScopedSequenceScopeItem::ScalarScope(
        name="tenant",
        scalar_type=@core.ScalarType::String,
        path="tenant",
      ),
    ],
    initial_value~,
    step~,
  )
}

///|
/// `inv_no` numbers the invoices of a tenant from 1 in steps of 1;
/// `inv_app` is an application's computation.
fn css_sequence_schema() -> @core.Schema raise @core.SchemaError {
  @core.Schema::compile([
    @core.SchemaModule::new(
      "css_seq",
      entities=[
        @core.Entity::new("CssInv", properties=[
          @core.Property::string("tenant"),
          @core.Property::int("no", nullable=true),
        ]),
        @core.Entity::new("CssTrig", properties=[@core.Property::string("mode")]),
      ],
      dictionaries=[
        @core.RealDictionary::new("css_out", @core.ScalarType::Float),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("inv_no_seq"),
          target=@core.BindingTarget::Property(record="CssInv", property="no"),
          spec=@core.ComputationSpec::ScopedSequence(css_sequence()),
        ),
        @core.ComputationBinding::new(
          id=Some("inv_app"),
          target=@core.BindingTarget::Global("css_out"),
          spec=@core.ComputationSpec::Custom(
            @core.CustomComputationSpec::new(name="css_cb", event_deps=[
              @core.EventDepSpec::new(
                "trig",
                "CssTrig",
                mutation_type=@core.MutationEventKind::Create,
              ),
            ]),
          ),
        ),
      ],
    ),
  ])
}

///|
fn css_sequence_handle(
  spec : @core.ScopedSequenceSpec,
) -> @computations.ScopedSequenceHandle raise @runtime.RuntimeError {
  @computations.ScopedSequenceHandle::new(
    "inv_no_seq",
    @runtime.ComputationTarget::Property(entity="CssInv", property="no"),
    spec,
  )
}

///|
async fn css_invoice(
  ctrl : @runtime.Controller,
  tenant : String,
) -> @driver.SqlValue? raise Error {
  let created = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("CssInv", Map([("tenant", css_text(tenant))]))
  ctrl
  .find_one(
    "CssInv",
    @storage.MatchExp::Eq("id", css_text(created.id().unwrap())),
  )
  .unwrap()
  .get("no")
}

///|
async test "numbers are reserved by the declaration of the sequence only" {
  css_on_both("css_reserve", async fn(driver) {
    let schema = css_sequence_schema()
    let scope = fn(tenant : String) raise @runtime.RuntimeError {
      css_sequence_handle(css_sequence()).encode_scope_key(
        Map([("tenant", css_text(tenant))]),
      )
    }
    let in_computation : Array[@core.ScopedSequenceSpec] = []
    let cbs = @computations.ComputationCallbacks::new()
    cbs.register_custom_handlers(
      "css_cb",
      css_app(async fn(ctx, _event) -> Unit raise @runtime.RuntimeError {
        for spec in in_computation {
          let _ = css_sequence_handle(spec).reserve_sequence_range_in_tx(
            ctx,
            scope("A"),
            1,
          )
        }
      }),
    )
    let ctrl = @runtime.Controller::new(
      schema,
      driver,
      registry=@computations.builtin_computation_registry(
        schema,
        callbacks=Some(cbs),
      ),
    )
    ctrl.setup()
    let storage = @storage.ERStorage::new(schema, driver.dialect())
    assert_eq(css_invoice(ctrl, "A"), Some(css_int(1L)))
    // With the declared spec, through each entry.
    assert_eq(
      @computations.reserve_sequence_range(ctrl, css_sequence(), scope("A"), 2).values(),
      [2L, 3L],
    )
    assert_eq(
      css_sequence_handle(css_sequence())
      .reserve_sequence_range(storage, driver, scope("A"), 1)
      .values(),
      [4L],
    )
    let before = driver.query(
      "SELECT \"key\", \"value_type\", \"value_int\" FROM \"_RealDictionary_\" ORDER BY \"key\"",
      [],
    )
    let rows = Debug::to_repr(before.map(r => r.values)).to_string()
    // With any other: another step, another first number, another name; on a
    // scope with a counter and on one without.
    for
      spec in [
        css_sequence(step=1000L),
        css_sequence(initial_value=900L),
        css_sequence(name="undeclared"),
      ] {
      for tenant in ["A", "B"] {
        let outcomes = [
          css_outcome(async fn() raise Error {
            let _ = @computations.reserve_sequence_range(
              ctrl,
              spec,
              scope(tenant),
              1,
            )
          }),
          css_outcome(async fn() raise Error {
            let _ = css_sequence_handle(spec).reserve_sequence_range(
              storage,
              driver,
              scope(tenant),
              1,
            )
          }),
        ]
        assert_eq(
          (spec, tenant, outcomes.map(o => o == "accepted")),
          (spec, tenant, [false, false]),
        )
      }
    }
    // Inside another computation not even with the declared one.
    for spec in [css_sequence(), css_sequence(step=7000L)] {
      in_computation.clear()
      in_computation.push(spec)
      let outcome = css_outcome(async fn() raise Error {
        let _ = ctrl
          .test_writer(@test_support.TestCap::mint())
          .create_fact("CssTrig", Map([("mode", css_text(""))]))
      })
      assert_true(outcome.contains("DerivedFieldWriteForbidden"))
    }
    let after = driver.query(
      "SELECT \"key\", \"value_type\", \"value_int\" FROM \"_RealDictionary_\" ORDER BY \"key\"",
      [],
    )
    assert_eq(Debug::to_repr(after.map(r => r.values)).to_string(), rows)
    assert_eq(css_invoice(ctrl, "A"), Some(css_int(5L)))
    assert_eq(css_invoice(ctrl, "B"), Some(css_int(1L)))
  })
}

///|
async test "a handle an application builds for a sequence numbers by the declaration or not at all" {
  css_on_both("css_factory", async fn(driver) {
    let schema = css_sequence_schema()
    let cbs = @computations.ComputationCallbacks::new()
    cbs.register_custom_handlers("css_cb", css_app((_ctx, _event) => ()))
    let ctrl = @runtime.Controller::new(
      schema,
      driver,
      registry=@computations.builtin_computation_registry(
        schema,
        callbacks=Some(cbs),
      ),
    )
    ctrl.register_computation_binding_factory("ScopedSequence", (
      id,
      target,
      _binding,
    ) => {
      @computations.ScopedSequenceHandle::new(
        id,
        target,
        css_sequence(step=50L),
        schema=Some(schema),
      )
    })
    ctrl.setup()
    for _ in 0..<2 {
      let outcome = css_outcome(async fn() raise Error {
        let _ = css_invoice(ctrl, "A")
      })
      assert_true(outcome.contains("DerivedFieldWriteForbidden"))
    }
    assert_eq(css_state(driver, SequenceCounter, "inv_no"), "")
    assert_eq(ctrl.find_records("CssInv").length(), 0)
  })
}

///|
/// `CssA.open` is a RealTime computation with the id `a`, `CssB.open` one with
/// the id `a:b`; each is due at the `due` of its host.
fn css_timer_schema() -> @core.Schema raise @core.SchemaError {
  let host = fn(name : String) {
    @core.Entity::new(name, properties=[
      @core.Property::int("due"),
      @core.Property::boolean("open", nullable=true),
    ])
  }
  let real_time = fn(id : String, record : String) {
    @core.ComputationBinding::new(
      id=Some(id),
      target=@core.BindingTarget::Property(record~, property="open"),
      spec=@core.ComputationSpec::RealTime(
        @core.RealTimeSpec::new(
          callback_name="css_open",
          attribute_query=["due"],
          next_recompute_name=Some("css_next"),
        ),
      ),
    )
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "css_timer",
      entities=[
        host("CssA"),
        host("CssB"),
        @core.Entity::new("CssTrig", properties=[
          @core.Property::string("mode"),
          @core.Property::string("out", nullable=true),
        ]),
      ],
      computation_bindings=[
        real_time("a", "CssA"),
        real_time("a:b", "CssB"),
        @core.ComputationBinding::new(
          id=Some("intruder"),
          target=@core.BindingTarget::Property(record="CssTrig", property="out"),
          spec=@core.ComputationSpec::Custom(
            @core.CustomComputationSpec::new(name="css_cb", event_deps=[
              @core.EventDepSpec::new(
                "trig",
                "CssTrig",
                mutation_type=@core.MutationEventKind::Create,
              ),
            ]),
          ),
        ),
      ],
    ),
  ])
}

///|
async fn css_timer_controller(
  driver : &@driver.DatabaseDriver,
) -> (@runtime.Controller, @axiom.ScheduledTriggerEngine) raise Error {
  let schema = css_timer_schema()
  let due = fn(deps : @computations.ResolvedDataDeps) {
    match deps.host_record().bind(r => r.get("due")) {
      Some(@driver.SqlValue::Int(n)) => n
      _ => 0L
    }
  }
  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_realtime_value("css_open", fn(_ctx, now_ms, deps) {
    @driver.SqlValue::Bool(now_ms < due(deps))
  })
  cbs.register_realtime_next("css_next", fn(_ctx, now_ms, deps) {
    if now_ms < due(deps) {
      Some(due(deps))
    } else {
      None
    }
  })
  cbs.register_custom_handlers(
    "css_cb",
    css_app(async fn(ctx, event) -> Unit raise @runtime.RuntimeError {
      match css_event_text(event, "mode") {
        "cancel" =>
          ctx.schedule_timer(host_id=Some("b:h"), due_at_ms=0L, cancel=true)
        "move" => ctx.schedule_timer(host_id=Some("b:h"), due_at_ms=9_000L)
        _ => ()
      }
    }),
  )
  let clock = @runtime.ManualClock::new(initial_ms=100L)
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    clock~,
    registry=@computations.builtin_computation_registry(
      schema,
      callbacks=Some(cbs),
    ),
  )
  let engine = @axiom.ScheduledTriggerEngine::new(schema, clock~)
  engine.attach(ctrl)
  ctrl.setup()
  let tw = ctrl.test_writer(@test_support.TestCap::mint())
  for host in [("CssA", "b:h", 1_000L), ("CssB", "h", 2_000L)] {
    let _ = tw.create_fact(
      host.0,
      Map([("id", css_text(host.1)), ("due", css_int(host.2))]),
    )
  }
  (ctrl, engine)
}

///|
/// Host and due time of the timers waiting to fire.
async fn css_waiting(
  engine : @axiom.ScheduledTriggerEngine,
  driver : &@driver.DatabaseDriver,
) -> Array[(String, String, Int64)] raise Error {
  let out = engine
    .list_triggers(driver, status=Some(@axiom.ScheduledTriggerStatus::Pending))
    .map(t => (t.host_entity, t.record_id, t.due_at_ms))
  out.sort()
  out
}

///|
async fn css_open(
  ctrl : @runtime.Controller,
  entity : String,
  id : String,
) -> @driver.SqlValue? raise Error {
  ctrl
  .find_one(entity, @storage.MatchExp::Eq("id", css_text(id)))
  .unwrap()
  .get("open")
}

///|
async test "timers of two computations never meet, whatever their ids and hosts are" {
  css_on_both("css_timers", async fn(driver) {
    let (ctrl, engine) = css_timer_controller(driver)
    assert_eq(css_waiting(engine, driver), [
      ("CssA", "b:h", 1_000L),
      ("CssB", "h", 2_000L),
    ])
    let _ = engine.drain_due_triggers(ctrl, now_ms=Some(1_500L))
    assert_eq(
      (css_open(ctrl, "CssA", "b:h"), css_open(ctrl, "CssB", "h")),
      (Some(@driver.SqlValue::Bool(false)), Some(@driver.SqlValue::Bool(true))),
    )
    assert_eq(css_waiting(engine, driver), [("CssB", "h", 2_000L)])
  })
}

///|
async test "a computation sets and cancels no timer of another, and none on a host of another" {
  for mode in ["cancel", "move"] {
    css_on_both("css_timer_of", async fn(driver) {
      let (ctrl, engine) = css_timer_controller(driver)
      let expected = css_waiting(engine, driver)
      let _ = ctrl
        .test_writer(@test_support.TestCap::mint())
        .create_fact(
          "CssTrig",
          Map([("id", css_text("t1")), ("mode", css_text(mode))]),
        )
      // Its own, on a row of the record it is on.
      if mode == "move" {
        expected.push(("CssTrig", "b:h", 9_000L))
      }
      assert_eq((mode, css_waiting(engine, driver)), (mode, expected))
    })
  }
}
