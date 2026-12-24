// The context of a computation is lent to each callback of the application that is given one:
// those of the built-in computations, the methods of a handle, the hooks, and the functions of
// an asynchronous definition. Code that kept it can do nothing with it once that callback has
// returned, failed or been cancelled, although the transaction goes on. A callback that ends
// while a task it started is still using the context leaves nothing to commit.
//
// Every case runs on SQLite and on PostgreSQL. What has to happen before something else is waited
// for, not given a time: where it does not happen, the test fails.

///|
/// Goes on once `reached`, however long that takes. Where it never is, this fails after a
/// minute: no test here goes on without it.
#callsite(autofill(loc))
async fn cck_until(reached : () -> Bool, loc~ : SourceLoc) -> Unit {
  let never = @runtime.RuntimeError::Unsupported("never reached: \{loc}")
  @async.with_timeout(60000, error=never, async fn() {
    while !reached() {
      @async.sleep(1)
    }
  })
}

///|
/// Cancels `f` as `@async.with_timeout_opt` does, not after a time but once `reached`. `None`
/// where `f` was cancelled. Nothing else ends `f`: it would look like a failure of its own.
async fn[X] cck_cancelled_once(reached : () -> Bool, f : async () -> X) -> X? {
  let mut result : X? = None
  @async.with_task_group(async fn(group) {
    group.spawn_bg(no_wait=true, async fn() {
      while !reached() {
        @async.sleep(1)
      }
      group.return_immediately()
    })
    result = Some(f())
  })
  result
}

///|
/// Once `armed`, holds back the next statement on the row named `late` until `go`.
priv struct CckGate {
  mut armed : Bool
  mut waiting : Bool
  mut go : Bool
  /// The task whose statement it is has ended.
  mut done : Bool
  /// The callback that started the task waits for its cancellation.
  mut cancel : Bool
  /// It was not let through, or not cancelled, in a minute: what became of the case says nothing.
  mut overdue : Bool
}

///|
fn CckGate::new() -> CckGate {
  {
    armed: false,
    waiting: false,
    go: false,
    done: false,
    cancel: false,
    overdue: false,
  }
}

///|
async fn CckGate::pass(
  self : CckGate,
  params : Array[@driver.SqlValue],
) -> Unit raise @driver.DriverError {
  if self.armed && params.contains(akc_text("late")) {
    self.armed = false
    self.waiting = true
    cck_until(() => self.go) catch {
      err => {
        self.overdue = true
        raise @driver.DriverError::QueryFailed(
          sqlstate=None,
          message=err.to_string(),
        )
      }
    }
  }
}

///|
/// What is held back comes through, and has ended when this returns.
async fn CckGate::let_through(self : CckGate) -> Unit {
  self.go = true
  cck_until(() => self.done)
}

///|
/// Starts `late`, whose statement is held back, in `group`, and ends the callback in the way of
/// `end` while it is.
async fn CckGate::leaves_running(
  self : CckGate,
  group : @async.TaskGroup,
  end : AkcEnd,
  late : async () -> Unit,
) -> Unit {
  self.armed = true
  group.spawn_bg(async fn() {
    defer {
      self.done = true
    }
    late() catch {
      _ => ()
    }
  })
  cck_until(() => self.waiting)
  match end {
    Returns => ()
    Fails => fail("the callback fails")
    Cancelled => {
      self.cancel = true
      errdefer (if !@async.is_being_cancelled() { self.overdue = true })
      cck_until(() => false)
    }
  }
}

///|
priv struct CckTx {
  inner : &@driver.TransactionConn
  gate : CckGate
}

///|
impl @driver.TransactionConn for CckTx with fn tx_id(self) {
  self.inner.tx_id()
}

///|
impl @driver.TransactionConn for CckTx with fn isolation(self) {
  self.inner.isolation()
}

///|
impl @driver.TransactionConn for CckTx with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.TransactionConn for CckTx with fn query(self, sql, params) {
  self.gate.pass(params)
  self.inner.query(sql, params)
}

///|
impl @driver.TransactionConn for CckTx with fn execute(self, sql, params) {
  self.gate.pass(params)
  self.inner.execute(sql, params)
}

///|
impl @driver.TransactionConn for CckTx with fn savepoint(self, name) {
  self.inner.savepoint(name)
}

///|
impl @driver.TransactionConn for CckTx with fn release_savepoint(self, name) {
  self.inner.release_savepoint(name)
}

///|
impl @driver.TransactionConn for CckTx with fn rollback_to_savepoint(self, name) {
  self.inner.rollback_to_savepoint(name)
}

///|
/// Runs `at_end` before a transaction is committed or rolled back.
priv struct CckDriver {
  inner : &@driver.DatabaseDriver
  gate : CckGate
  mut at_end : async () -> Unit noraise
}

///|
fn CckDriver::new(inner : &@driver.DatabaseDriver) -> CckDriver {
  { inner, gate: CckGate::new(), at_end: () => (), }
}

///|
impl @driver.DatabaseDriver for CckDriver with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.DatabaseDriver for CckDriver with fn capabilities(self) {
  self.inner.capabilities()
}

///|
impl @driver.DatabaseDriver for CckDriver with fn query(self, sql, params) {
  self.inner.query(sql, params)
}

///|
impl @driver.DatabaseDriver for CckDriver with fn execute(self, sql, params) {
  self.inner.execute(sql, params)
}

///|
impl @driver.DatabaseDriver for CckDriver with fn begin_transaction(
  self,
  isolation,
) {
  let tx : CckTx = {
    inner: self.inner.begin_transaction(isolation),
    gate: self.gate,
  }
  tx
}

///|
impl @driver.DatabaseDriver for CckDriver with fn commit(self, tx) {
  (self.at_end)()
  self.inner.commit(tx)
}

///|
impl @driver.DatabaseDriver for CckDriver with fn rollback(self, tx) {
  (self.at_end)()
  self.inner.rollback(tx)
}

///|
impl @driver.DatabaseDriver for CckDriver with fn try_acquire_advisory_lock(
  self,
  key,
) {
  self.inner.try_acquire_advisory_lock(key)
}

///|
impl @driver.DatabaseDriver for CckDriver with fn close(self) {
  self.inner.close()
}

///|
priv struct CckKept {
  place : String
  ctx : @runtime.ComputationContext
  mut ended : Bool
}

///|
/// Keeps every context a callback is given, and uses it after the callback has ended: when the
/// next one begins, and when the transaction ends. `got` says for each callback whether it was
/// closed every time.
priv struct CckNotes {
  kept : Array[CckKept]
  got : Map[String, String]
  use_ : async (@runtime.ComputationContext) -> Unit
  /// How often a place is passed over before `acts` is asked.
  mut skips : Int32
  /// What a callback does before it ends, by its place.
  mut acts : (String, async (@runtime.ComputationContext) -> Unit)?
  /// The callback ends once it has done what `acts` says. An operation is left running then, and
  /// another one on the same context may have to wait for that.
  mut ends_there : Bool
}

///|
fn CckNotes::new(
  use_~ : async (@runtime.ComputationContext) -> Unit = async fn(ctx) {
    let _ = ctx.find_records("Item")
  },
) -> CckNotes {
  { kept: [], got: Map([]), use_, skips: 0, acts: None, ends_there: false, }
}

///|
/// `closed to` whom, when `use_` finds the context closed: the kind of the callback it was lent to.
async fn cck_use(
  use_ : async (@runtime.ComputationContext) -> Unit,
  ctx : @runtime.ComputationContext,
) -> String noraise {
  try {
    use_(ctx)
    "used"
  } catch {
    @runtime.RuntimeError::Driver(
      @driver.DriverError::TransactionCapability(message),
    ) as err => {
      for kind in ["callback", "computation", "hook"] {
        if message.has_prefix("the context of \{kind} '") &&
          message.has_suffix("' is closed: the \{kind} has ended") {
          return "closed to \{kind}"
        }
      }
      @debug.to_string(err)
    }
    err => err.to_string()
  }
}

///|
/// What `cck_use` says of the context a callback at `place` was given.
fn cck_closed(place : String) -> String {
  if place.has_prefix("handle ") {
    "closed to computation"
  } else if place.has_prefix("hook ") {
    "closed to hook"
  } else {
    "closed to callback"
  }
}

///|
async fn CckNotes::use_kept(self : CckNotes) -> Unit noraise {
  for kept in self.kept.copy() {
    let closed = cck_closed(kept.place)
    if kept.ended && self.got.get(kept.place).unwrap_or(closed) == closed {
      self.got[kept.place] = cck_use(self.use_, kept.ctx)
    }
  }
}

///|
/// `place` is given `ctx`, does what `acts` says of it, and goes on with `work`.
async fn CckNotes::given(
  self : CckNotes,
  place : String,
  ctx : @runtime.ComputationContext,
  work~ : async () -> Unit raise @runtime.RuntimeError = () => (),
) -> Unit raise @runtime.RuntimeError {
  self.use_kept()
  let kept : CckKept = { place, ctx, ended: false, }
  self.kept.push(kept)
  defer {
    kept.ended = true
  }
  let _ = ctx.find_records("Item")
  if self.acts is Some((at, act)) && at == place {
    if self.skips > 0 {
      self.skips -= 1
      return work()
    }
    act(ctx) catch {
      @runtime.RuntimeError::Driver(_) as err => raise err
      err => raise @runtime.RuntimeError::Unsupported(err.to_string())
    }
    if self.ends_there {
      return
    }
  }
  work()
}

///|
/// The transaction ends.
async fn CckNotes::at_end(self : CckNotes) -> Unit noraise {
  self.use_kept()
  self.kept.clear()
}

///|
fn CckNotes::lines(self : CckNotes) -> Array[String] {
  let lines = self.got.iter().map(p => p.0 + ": " + p.1).collect()
  lines.sort()
  lines
}

///|
fn cck_all_closed(places : Array[String]) -> Array[String] {
  let lines = places.map(place => place + ": " + cck_closed(place))
  lines.sort()
  lines
}

///|
priv struct CckHook {
  notes : CckNotes
}

///|
/// The others are of the engine.
impl @runtime.RuntimeHook for CckHook with fn keeps_tasks_of(_self, target) {
  target is Property(property="planned", ..)
}

///|
impl @runtime.RuntimeHook for CckHook with fn keeps_timers(_self) {
  true
}

///|
impl @runtime.RuntimeHook for CckHook with fn on_setup(_self, _storage, _driver) {
  ()
}

///|
impl @runtime.RuntimeHook for CckHook with fn after_propagation_before_finalize(
  self,
  ctx,
  _events,
) {
  self.notes.given("hook after propagation", ctx)
  []
}

///|
impl @runtime.RuntimeHook for CckHook with fn before_commit(_self, _tx, _events) {
  ()
}

///|
impl @runtime.RuntimeHook for CckHook with fn after_commit(_self, _id, _events) {
  ()
}

///|
impl @runtime.RuntimeHook for CckHook with fn on_async_scheduled(
  self,
  ctx,
  id,
  _target,
  _host_id,
  _payload,
) {
  self.notes.given("hook scheduled " + id, ctx)
}

///|
impl @runtime.RuntimeHook for CckHook with fn on_schedule_timer(
  self,
  _tx,
  ctx,
  _request,
) {
  self.notes.given("hook timer", ctx)
}

///|
/// A computation of an application on a column of `Item`, for every new row of `Trig`.
priv struct CckHandle {
  name : String
  target : @runtime.ComputationTarget
  notes : CckNotes
}

///|
impl @runtime.ComputationHandle for CckHandle with fn id(self) {
  self.name
}

///|
impl @runtime.ComputationHandle for CckHandle with fn target(self) {
  self.target
}

///|
impl @runtime.ComputationHandle for CckHandle with fn kind(self) {
  if self.name == "folded" {
    EventBased
  } else {
    DataBased
  }
}

///|
impl @runtime.ComputationHandle for CckHandle with fn data_dep_sources(self) {
  if self.name == "folded" {
    []
  } else {
    ["Trig"]
  }
}

///|
impl @runtime.ComputationHandle for CckHandle with fn event_dep_sources(self) {
  if self.name == "folded" {
    ["Trig"]
  } else {
    []
  }
}

///|
impl @runtime.ComputationHandle for CckHandle with fn plan_incremental(
  self,
  _event,
) {
  if self.name == "planned" {
    Async(Json::string("task"))
  } else {
    Incremental([], false)
  }
}

///|
impl @runtime.ComputationHandle for CckHandle with fn resolve_target_ids(
  self,
  ctx,
  _event,
) {
  self.notes.given("handle resolve", ctx)
  cwe_item_ids(ctx)
}

///|
impl @runtime.ComputationHandle for CckHandle with fn compute_full(
  self,
  ctx,
  _host_id,
) {
  self.notes.given("handle full", ctx)
  Skip
}

///|
impl @runtime.ComputationHandle for CckHandle with fn compute_incremental(
  self,
  ctx,
  _event,
  _host_id,
  _last,
) {
  self.notes.given("handle incremental", ctx)
  Value(akc_text("done"))
}

///|
impl @runtime.ComputationHandle for CckHandle with fn compute_batch_incremental(
  self,
  ctx,
  _events,
  _skip,
) {
  self.notes.given("handle batch", ctx)
  false
}

///|
impl @runtime.ComputationHandle for CckHandle with fn apply_event(
  self,
  ctx,
  _event,
  _host_id,
  _current,
) {
  self.notes.given("handle apply", ctx)
  Value(akc_text("done"))
}

///|
fn cck_custom(
  id : String,
  version : String?,
  data_deps~ : Array[@core.DataDepSpec] = [],
  event_deps~ : Array[@core.EventDepSpec] = [],
  async_config? : @core.AsyncConfig,
) -> @core.ComputationBinding {
  @core.ComputationBinding::new(
    id=Some(id),
    target=Property(record="Item", property=id),
    spec=Custom(
      @core.CustomComputationSpec::new(
        name=id,
        data_deps~,
        event_deps~,
        async_config~,
      ),
    ),
    version~,
  )
}

///|
/// A computation of every kind that has a callback with a context: on a column of `Item` or, for
/// the kinds that make rows, on an entity of their own. With `whole` false there are only those
/// a migration can make anew.
fn cck_schema(
  whole~ : Bool,
  version? : String,
) -> @core.Schema raise @core.SchemaError {
  let made = (name : String) => {
    @core.Entity::new(name, properties=[
      @core.Property::string("mode", nullable=true),
    ])
  }
  let binding = (
    id : String,
    target : @core.BindingTarget,
    spec : @core.ComputationSpec,
  ) => @core.ComputationBinding::new(id=Some(id), target~, spec~, version~)
  let column = (name : String) => {
    @core.BindingTarget::Property(record="Item", property=name)
  }
  let folded = @core.TransformTrack::EventTrack(
    event_deps=ReadOnlyArray::from_array(cwe_trig_created()),
  )
  let rebuilt = [
    cck_custom("custom", version, data_deps=cwe_trig_data()),
    cck_custom("app", version, data_deps=cwe_trig_data()),
    binding(
      "total",
      Global("total"),
      RealDictionary(
        @core.DictionaryComputationSpec::new(
          dictionary_name="total",
          callback_name="total",
          data_deps=cwe_trig_data(),
        ),
      ),
    ),
    binding(
      "column",
      column("column"),
      Transform(
        @core.TransformSpec::new(
          track=DataTrack(record_name="Item", attribute_query=["name"]),
          callback_name="column",
        ),
      ),
    ),
    binding(
      "rows",
      Entity("Row"),
      Transform(
        @core.TransformSpec::new(
          track=DataTrack(record_name="Trig", attribute_query=["mode"]),
          callback_name="rows",
        ),
      ),
    ),
    binding(
      "rt",
      column("rt"),
      RealTime(
        @core.RealTimeSpec::new(
          callback_name="rt",
          next_recompute_name=Some("rt"),
          attribute_query=["name"],
        ),
      ),
    ),
  ]
  let others = [
    cck_custom("applied", None, event_deps=cwe_trig_created()),
    cck_custom("folded", None, event_deps=cwe_trig_created()),
    cck_custom("planned", None, data_deps=cwe_trig_data()),
    cck_custom(
      "later",
      None,
      data_deps=cwe_trig_data(),
      async_config=@core.AsyncConfig::new(),
    ),
    cck_custom(
      "spot",
      None,
      data_deps=cwe_trig_data(),
      async_config=@core.AsyncConfig::new(),
    ),
    binding(
      "machine",
      column("machine"),
      StateMachine(
        @core.StateMachineSpec::new(
          states=[
            @core.StateNodeSpec::new("new"),
            @core.StateNodeSpec::new("done"),
          ],
          initial_state="new",
          transfers=[
            @core.StateTransferSpec::new(
              current="new",
              next="done",
              trigger_record="Trig",
              target_id_path="mode",
              compute_target_name=Some("machine"),
            ),
          ],
        ),
      ),
    ),
    binding(
      "whole",
      Entity("Whole"),
      StateMachine(
        @core.StateMachineSpec::new(
          states=[
            @core.StateNodeSpec::new("open", compute_value_name=Some("whole")),
          ],
          initial_state="open",
          transfers=[
            @core.StateTransferSpec::new(
              current="open",
              next="open",
              trigger_record="Trig",
              target_id_path="id",
            ),
          ],
        ),
      ),
    ),
    binding(
      "record",
      Properties(record="Item", properties=["phase", "remark"]),
      RecordStateMachine(
        @core.RecordStateMachineSpec::new(
          state_property="phase",
          owned_properties=["remark"],
          states=[
            @core.StateNodeSpec::new("new"),
            @core.StateNodeSpec::new("done"),
          ],
          initial_state="new",
          transfers=["new", "done"].map(current => {
            @core.RecordStateTransferSpec::new(
              current~,
              next="done",
              trigger_record="Trig",
              target_id_path="mode",
              compute_target_name=Some("record"),
              compute_patch_name=Some("record"),
            )
          }),
        ),
      ),
    ),
    binding(
      "keyed",
      Entity("Keyed"),
      KeyedProjection(
        @core.KeyedProjectionSpec::new(
          sources=[
            @core.KeyedProjectionSourceSpec::new(
              alias_name="trigs",
              record_name="Trig",
              attribute_query=["mode"],
            ),
          ],
          key_properties=["mode"],
          callback_name="keyed",
        ),
      ),
    ),
    binding(
      "event_column",
      column("event_column"),
      Transform(
        @core.TransformSpec::new(track=folded, callback_name="event_column"),
      ),
    ),
    binding(
      "event_rows",
      Entity("EventRow"),
      Transform(
        @core.TransformSpec::new(track=folded, callback_name="event_rows"),
      ),
    ),
  ]
  let text_columns = [
    "custom", "app", "column", "applied", "folded", "planned", "later", "spot", "machine",
    "phase", "remark", "event_column",
  ]
  @core.Schema::compile([
    @core.SchemaModule::new(
      "cck",
      entities=[
        @core.Entity::new("Trig", properties=[
          @core.Property::string("mode"),
          @core.Property::string("note", nullable=true),
          @core.Property::string(
            "mail",
            nullable=true,
            sensitivity=Pii(subject_kind="Item", subject_key_path="note"),
          ),
        ]),
        @core.Entity::new(
          "Item",
          properties=[
            @core.Property::string("name"),
            @core.Property::int("rt", nullable=true),
            ..text_columns.map(c => @core.Property::string(c, nullable=true)),
          ],
        ),
        ..["Row", "Keyed", "Whole", "EventRow"].map(made),
      ],
      dictionaries=[@core.RealDictionary::new("total", @core.ScalarType::Int)],
      computation_bindings=if whole { [..rebuilt, ..others] } else { rebuilt },
      interactions=["PutItem", "PutTrig", "PutTwoTrigs", "Forget"].map(name => {
        @core.Interaction::public(
          name~,
          action=@core.Action::new(name, kind=@core.ActionKind::Create),
        )
      }),
    ),
  ])
}

///|
fn cck_callbacks(notes : CckNotes) -> @computations.ComputationCallbacks {
  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_custom_handlers(
    "custom",
    @computations.CustomComputationHandlers::new(
      plan_incremental=Some(_ => {
        @runtime.IncrementalPlan::Incremental([], false)
      }),
      resolve_target_ids=Some((ctx, _event) => {
        notes.given("custom resolve", ctx)
        cwe_item_ids(ctx)
      }),
      compute_full=Some((ctx, _host_id, _deps) => {
        notes.given("custom full", ctx)
        @runtime.ComputationOutput::Skip
      }),
      compute_incremental=Some((ctx, _event, host_id, _last, _deps) => {
        notes.given("custom incremental", ctx, work=() => {
          ctx.schedule_timer(host_id~, due_at_ms=4_000L)
        })
        @runtime.ComputationOutput::Value(akc_text("done"))
      }),
    ),
  )
  cbs.register_custom_handlers(
    "applied",
    @computations.CustomComputationHandlers::new(
      resolve_target_ids=Some((ctx, _event) => {
        notes.given("custom resolve", ctx)
        cwe_item_ids(ctx)
      }),
      apply_event=Some((ctx, _event, _host_id, _current) => {
        notes.given("custom apply", ctx)
        @runtime.ComputationOutput::Value(akc_text("done"))
      }),
    ),
  )
  cbs.register_dictionary_compute("total", (ctx, _deps) => {
    notes.given("dictionary compute", ctx)
    css_int(ctx.count("Trig"))
  })
  cbs.register_dictionary_incremental(
    "total",
    (ctx, _event, _last, _deps) => {
      notes.given("dictionary incremental", ctx)
      @runtime.ComputationOutput::Value(css_int(ctx.count("Trig")))
    },
    plan_fn=Some(_ => @runtime.IncrementalPlan::Incremental([], false)),
  )
  cbs.register_state_target("machine", (ctx, _event) => {
    notes.given("state target", ctx)
    cwe_item_ids(ctx)
  })
  cbs.register_state_target("record", (ctx, _event) => {
    notes.given("record state target", ctx)
    cwe_item_ids(ctx)
  })
  cbs.register_record_state_patch("record", (ctx, _host, _event) => {
    notes.given("record state patch", ctx)
    Map([("remark", akc_text("done"))])
  })
  cbs.register_state_mutation("whole", (ctx, _from, _to, _event) => {
    notes.given("state mutation", ctx)
  })
  cbs.register_transform_data("rows", (ctx, row) => {
    notes.given("transform data", ctx)
    [
      @computations.TransformRowOutput::entity(
        Map([("mode", row.get("mode").unwrap_or(Null))]),
      ),
    ]
  })
  cbs.register_transform_property("column", (ctx, _row) => {
    notes.given("transform property", ctx)
    Some(akc_text("done"))
  })
  cbs.register_transform_event("event_rows", (ctx, _event) => {
    notes.given("transform event", ctx)
    []
  })
  cbs.register_transform_event_property("event_column", (
    ctx,
    _event,
    _host_id,
    _current,
  ) => {
    notes.given("transform event property", ctx)
    Some(akc_text("done"))
  })
  cbs.register_transform_event_target("event_column", (ctx, _event) => {
    notes.given("transform event target", ctx)
    cwe_item_ids(ctx)
  })
  cbs.register_keyed_projection("keyed", (ctx, _alias, row, _deps) => {
    notes.given("keyed projection", ctx)
    [
      @computations.TransformRowOutput::entity(
        Map([("mode", row.get("mode").unwrap_or(Null))]),
      ),
    ]
  })
  cbs.register_realtime_value("rt", (ctx, now, _deps) => {
    notes.given("realtime value", ctx)
    css_int(now)
  })
  cbs.register_realtime_next("rt", (ctx, _now, _deps) => {
    notes.given("realtime next", ctx)
    Some(3_000L)
  })
  cbs
}

///|
/// The asynchronous computations: `later` has a task made, `spot` has its result at once.
fn cck_async(
  notes : CckNotes,
) -> @async_computations.AsyncComputationEngine raise Error {
  let engine = @async_computations.AsyncComputationEngine::new()
  for id in ["later", "spot"] {
    engine.register(
      @async_computations.AsyncComputationDef::new(
        id,
        Property(entity="Item", property=id),
        data_dep_sources=["Trig"],
        resolve_target_ids=Some((ctx, _event) => {
          notes.given("async resolve", ctx)
          cwe_item_ids(ctx)
        }),
        compute=async fn(ctx, _host_id) {
          notes.given("async compute", ctx)
          if id == "spot" {
            Resolved(result=Json::string("done"), args=Json::null())
          } else {
            Async(args=Json::null(), freshness_key=None)
          }
        },
        async_return=async fn(rctx, _result, _args) {
          notes.given("async return " + id, rctx.comp_ctx)
          Value(akc_text("done"))
        },
      ),
    )
  }
  engine
}

///|
fn cck_controller(
  driver : &@driver.DatabaseDriver,
  schema : @core.Schema,
  notes : CckNotes,
) -> @runtime.Controller raise Error {
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    clock=@runtime.ManualClock::new(initial_ms=100L),
    registry=@computations.builtin_computation_registry(
      schema,
      callbacks=Some(cck_callbacks(notes)),
    ),
  )
  for name in ["app", "folded", "planned"] {
    ctrl.register_custom_computation_binding_factory(name, (_id, target, _b) => CckHandle::{
      name,
      target,
      notes,
    })
  }
  ctrl.register_hook(CckHook::{ notes, })
  ctrl.register_action("PutItem", async fn(write, _ctx) {
    let _ = write.create_fact("Item", Map([("name", akc_text("item"))]))
  })
  ctrl.register_action("PutTrig", async fn(write, _ctx) {
    let _ = write.create_fact(
      "Trig",
      Map([
        ("mode", akc_text("one")),
        ("note", akc_text("s")),
        ("mail", akc_text("m")),
      ]),
    )
  })
  // The row of `PutTrig` is deleted after the propagation of the action, which writes nothing.
  ctrl.register_action("Forget", (write, _ctx) => {
    write.schedule_erase_subject("Item", "s", @runtime.PiiErasureMode::Erase)
  })
  ctrl.register_action("PutTwoTrigs", async fn(write, _ctx) {
    let _ = write.create_facts_batch("Trig", [
      Map([("mode", akc_text("two"))]),
      Map([("mode", akc_text("three"))]),
    ])
  })
  ctrl
}

///|
async fn cck_dispatch(ctrl : @runtime.Controller, name : String) -> Unit {
  let _ = ctrl.dispatch(name, @runtime.InteractionContext::new())
}

///|
/// Set up, with a row of `Item`; what has been noted by then is forgotten.
async fn cck_installed(
  driver : &@driver.DatabaseDriver,
  notes : CckNotes,
) -> (@runtime.Controller, @async_computations.AsyncComputationEngine) {
  let ctrl = cck_controller(driver, cck_schema(whole=true), notes)
  let engine = cck_async(notes)
  engine.attach(ctrl)
  ctrl.setup()
  cck_dispatch(ctrl, "PutItem")
  (ctrl, engine)
}

///|
/// The columns of `Item` that are not `done`, and how many rows of `Trig` there are, as counted
/// and as derived.
async fn cck_state(ctrl : @runtime.Controller) -> String {
  let undone = []
  for row in ctrl.find_records("Item") {
    for
      column in [
        "custom", "app", "applied", "folded", "later", "spot", "remark", "event_column",
      ] {
      match row.get(column) {
        Some(Text("done")) => ()
        Some(Text(other)) => undone.push(column + "=" + other)
        _ => undone.push(column)
      }
    }
  }
  let total = ctrl.get_global_value("total").unwrap_or(Null)
  "without: \{undone.join(" ")}; trigs \{ctrl.find_records("Trig").length()}, derived \{total.as_text().unwrap_or(@debug.to_string(total))}"
}

///|
/// Delivers the pending tasks of `later`.
async fn cck_deliver(
  db : &@driver.DatabaseDriver,
  ctrl : @runtime.Controller,
  engine : @async_computations.AsyncComputationEngine,
) -> Unit {
  for task in engine.list_tasks(db, "later") {
    if task.status is Pending {
      let _ = engine.complete_task_as_worker(
        db,
        "later",
        task.id,
        Json::string("r"),
      )
      let _ = engine.handle_async_return(ctrl, "later", task.id)
    }
  }
}

///|
async test "kept computation context: closed after every callback that is given one" {
  akc_on_both("cck_places", async fn(inner, on) {
    let notes = CckNotes::new()
    let db = CckDriver::new(inner)
    db.at_end = () => notes.at_end()
    let (ctrl, engine) = cck_installed(db, notes)
    cck_dispatch(ctrl, "PutTrig")
    cck_dispatch(ctrl, "PutTwoTrigs")
    cck_deliver(db, ctrl, engine)
    cck_dispatch(ctrl, "Forget")
    assert_eq(
      (on, notes.lines()),
      (
        on,
        cck_all_closed([
          "custom resolve", "custom full", "custom incremental", "custom apply",
          "dictionary compute", "dictionary incremental", "state target", "state mutation",
          "record state target", "record state patch", "transform data", "transform property",
          "transform event", "transform event property", "transform event target",
          "keyed projection", "realtime value", "realtime next", "handle resolve",
          "handle full", "handle incremental", "handle batch", "handle apply", "async resolve",
          "async compute", "async return later", "async return spot", "hook after propagation",
          "hook scheduled later", "hook scheduled planned", "hook timer",
        ]),
      ),
    )
    // Nothing is lost by it: every computation has its output, though each kept its contexts.
    // Of the three rows of `Trig` the erasure has deleted one.
    assert_eq((on, cck_state(ctrl)), (on, "without: ; trigs 2, derived Int(2)"))
    // The settlement of a timer or an external process propagates by a path of its own.
    notes.got.clear()
    let tx = (db : &@driver.DatabaseDriver).begin_transaction(ReadCommitted)
    ctrl.propagate_mutations_with_phase1_in_tx(@kernel.Cap::mint(), tx, [
      @storage.RecordMutationEvent::new(
        kind=Create,
        record_name="Elsewhere",
        record_id="e",
        record=None,
        old_record=None,
        changed_keys=[],
      ),
    ])
    (db : &@driver.DatabaseDriver).commit(tx)
    assert_eq(
      (on, notes.lines()),
      (on, cck_all_closed(["hook after propagation"])),
    )
  })
}

///|
async test "kept computation context: closed after every callback of a migration" {
  for batch_size in ctm_batch_sizes {
    akc_on_both("cck_migration", async fn(inner, on) {
      let first = cck_controller(
        inner,
        cck_schema(whole=false),
        CckNotes::new(),
      )
      let _ = @migration.MigrationEngine::new().setup(
        first,
        options=@migration.SetupMigrationOptions::install(),
      )
      let writer = first.test_writer(@test_support.TestCap::mint())
      for name in ["a", "b"] {
        let _ = writer.create_fact("Item", Map([("name", akc_text(name))]))
        let _ = writer.create_fact("Trig", Map([("mode", akc_text(name))]))
      }
      let notes = CckNotes::new()
      let db = CckDriver::new(inner)
      db.at_end = () => notes.at_end()
      let next = cck_controller(db, cck_schema(whole=false, version="2"), notes)
      ctm_migrate(next, batch_size)
      assert_eq(
        (on, batch_size, notes.lines()),
        (
          on,
          batch_size,
          cck_all_closed([
            "custom full", "dictionary compute", "transform data", "transform property",
            "realtime value", "realtime next", "handle full", "hook timer",
          ]),
        ),
      )
    })
  }
}

///|
/// Every method of the context that reaches the transaction.
fn cck_uses() -> Array[(String, async (@runtime.ComputationContext) -> Unit)] {
  let cap = @kernel.Cap::mint()
  let one = @storage.MatchExp::Eq("name", akc_text("item"))
  let slot = @storage.InternalStateSlot::Application(name="slot")
  let zero = css_int(0L)
  let given : Map[String, @driver.SqlValue] = Map([("custom", akc_text("late"))])
  [
    (
      "schedule_timer",
      async fn(c) { c.schedule_timer(host_id=Some("x"), due_at_ms=9L) },
    ),
    ("get_global_value", async fn(c) { let _ = c.get_global_value("total") }),
    ("find_records", async fn(c) { let _ = c.find_records("Item") }),
    ("find_one", async fn(c) { let _ = c.find_one("Item", one) }),
    ("find_relations", async fn(c) { let _ = c.find_relations("R") }),
    (
      "find_relation_by_id",
      async fn(c) { let _ = c.find_relation_by_id("R", "x") },
    ),
    (
      "find_first_relation_by_fields_for_update",
      async fn(c) {
        let _ = c.find_first_relation_by_fields_for_update("R", [])
      },
    ),
    ("get_internal_state", async fn(c) { let _ = c.get_internal_state(slot) }),
    ("lock_internal_state", async fn(c) { let _ = c.lock_internal_state(slot) }),
    (
      "set_internal_state",
      async fn(c) { c.set_internal_state(cap, slot, zero) },
    ),
    (
      "atomic_compare_and_set_internal_state",
      async fn(c) {
        let _ = c.atomic_compare_and_set_internal_state(slot, zero, zero)
      },
    ),
    (
      "atomic_increment_internal_state",
      async fn(c) { let _ = c.atomic_increment_internal_state(slot, zero) },
    ),
    (
      "set_owned_global_value",
      async fn(c) { c.set_owned_global_value("total", zero) },
    ),
    (
      "create_owned_entity",
      async fn(c) { let _ = c.create_owned_entity("Item", given, []) },
    ),
    (
      "update_owned_entity",
      async fn(c) { let _ = c.update_owned_entity("Item", one, given, []) },
    ),
    (
      "upsert_owned_entity_by_key",
      async fn(c) {
        let _ = c.upsert_owned_entity_by_key("Item", ["name"], given, [])
      },
    ),
    (
      "delete_owned_entity",
      async fn(c) { let _ = c.delete_owned_entity("Item", one, []) },
    ),
    (
      "create_owned_relation",
      async fn(c) { let _ = c.create_owned_relation("R", "x", "y", []) },
    ),
    (
      "update_owned_relation_by_id",
      async fn(c) { let _ = c.update_owned_relation_by_id("R", "x", given, []) },
    ),
    (
      "delete_owned_relation",
      async fn(c) { let _ = c.delete_owned_relation("R", "x", "y", []) },
    ),
    (
      "ensure_group_host_by_key",
      async fn(c) {
        let _ = c.ensure_group_host_by_key(cap, "Item", ["name"], given)
      },
    ),
    (
      "update_owned_property",
      async fn(c) {
        let id = "x"
        c.update_owned_property("Item", id, "custom", akc_text("late"), [])
      },
    ),
    (
      "atomic_delta_owned",
      async fn(c) { let _ = c.atomic_delta_owned("Item", "x", given, []) },
    ),
    (
      "compare_and_set_owned",
      async fn(c) { let _ = c.compare_and_set_owned("Item", "x", given, []) },
    ),
    (
      "compare_and_set_relation_owned",
      async fn(c) {
        let _ = c.compare_and_set_relation_owned("R", "x", given, [])
      },
    ),
    (
      "advance_external_process_fence",
      async fn(c) {
        let _ = c.advance_external_process_fence(cap, "p", "x", 1L, [])
      },
    ),
    ("count", async fn(c) { let _ = c.count("Item") }),
    (
      "aggregate",
      async fn(c) {
        let _ = c.aggregate("Item", @storage.AggregateRequest::new(metrics=[]))
      },
    ),
    (
      "find_page",
      async fn(c) {
        let _ = c.find_page("Item", page=Offset(limit=1, offset=0))
      },
    ),
  ]
}

///|
async test "kept computation context: every method is closed" {
  akc_on_both("cck_methods", async fn(inner, on) {
    let got : Array[String] = []
    let notes = CckNotes::new()
    let db = CckDriver::new(inner)
    let (ctrl, _) = cck_installed(db, notes)
    db.at_end = async fn() noraise {
      for kept in notes.kept {
        if kept.place == "custom incremental" {
          for item in cck_uses() {
            let outcome = cck_use(item.1, kept.ctx)
            if outcome != "closed to callback" {
              got.push(item.0 + ": " + outcome)
            }
          }
        }
      }
      notes.kept.clear()
      got.push("asked")
    }
    cck_dispatch(ctrl, "PutTrig")
    assert_eq((on, got), (on, ["asked"]))
  })
}

///|
/// The callbacks one dispatch of `PutTrig` reaches, one for every way a context is lent.
let cck_lent_to : Array[String] = [
  "custom incremental", "handle incremental", "hook after propagation", "hook scheduled planned",
  "hook timer", "async compute",
]

///|
async test "kept computation context: closed when the callback failed or was cancelled" {
  for end in [AkcEnd::Fails, Cancelled] {
    for place in cck_lent_to {
      akc_on_both("cck_ended", async fn(db, on) {
        let notes = CckNotes::new()
        let (ctrl, _) = cck_installed(db, notes)
        notes.kept.clear()
        notes.got.clear()
        let waits = Ref(false)
        notes.acts = Some(
          (
            place,
            async fn(_ctx) {
              match end {
                Cancelled => {
                  waits.val = true
                  cck_until(() => false)
                }
                _ => fail("the callback fails")
              }
            },
          ),
        )
        let none = @runtime.InteractionContext::new()
        let _ = ctrl.run_in_business_transaction(akc_options(Continue), async fn(
          bt,
        ) {
          // Cancelled in the callback and nowhere before.
          let done = cck_cancelled_once(() => waits.val, async fn() {
            bt.dispatch("PutTrig", none)
          })
          assert_eq(done is None, end is Cancelled)
          // The dispatch is rolled back and the transaction goes on.
          notes.use_kept()
        })
        let cell = "\{on}, \{place} \{end.text()}: "
        assert_eq(
          cell + notes.got.get(place).unwrap_or("not reached"),
          cell + cck_closed(place),
        )
        assert_eq(ctrl.find_records("Trig").length(), 0)
      })
    }
  }
}

///|
/// What a task started by the callback at `place` does with its context: a write where the
/// callback may make one, else a read.
async fn cck_late(
  place : String,
  ctx : @runtime.ComputationContext,
) -> Unit raise Error {
  let column = match place {
    "custom incremental" => "custom"
    "handle incremental" => "app"
    "async return later" => "later"
    _ => {
      let _ = ctx.find_one("Item", Eq("name", akc_text("late")))
      return
    }
  }
  for id in cwe_item_ids(ctx) {
    ctx.update_owned_property("Item", id, column, akc_text("late"), [])
  }
}

///|
/// Starts `cck_late`, which `db` holds back, and ends the callback in the way of `end`.
fn cck_leaves_running(
  db : CckDriver,
  group : @async.TaskGroup,
  place : String,
  end : AkcEnd,
) -> async (@runtime.ComputationContext) -> Unit {
  async fn(ctx) {
    db.gate.leaves_running(group, end, async fn() { cck_late(place, ctx) })
  }
}

///|
async test "kept computation context: an operation is running when the callback ends" {
  for end in [AkcEnd::Returns, Fails, Cancelled] {
    for
      case in [
        ..cck_lent_to.map(place => ("PutTrig", place, 0)),
        // The propagation of an erasure, and the hooks asked after it.
        ("Forget", "handle incremental", 0),
        ("Forget", "hook after propagation", 1),
      ] {
      let (name, place, skips) = case
      for in_business in [false, true] {
        akc_on_both("cck_running", async fn(inner, on) {
          let notes = CckNotes::new()
          let db = CckDriver::new(inner)
          let (ctrl, _) = cck_installed(db, notes)
          if name == "Forget" {
            cck_dispatch(ctrl, "PutTrig")
          }
          let before = cck_state(ctrl)
          notes.skips = skips
          notes.ends_there = true
          let none = @runtime.InteractionContext::new()
          let ended = Ref("")
          @async.with_task_group(async fn(group) {
            notes.acts = Some(
              (place, cck_leaves_running(db, group, place, end)),
            )
            let gate = db.gate
            ended.val = try {
              let committed = if in_business {
                // Under `Continue` too: the write lands wherever the transaction is by then
                let _ = ctrl.run_in_business_transaction(
                  akc_options(Continue),
                  async fn(bt) {
                    let _ = cck_cancelled_once(() => gate.cancel, async fn() {
                      bt.dispatch(name, none)
                    })
                    gate.let_through()
                  },
                )
                true
              } else {
                cck_cancelled_once(() => gate.cancel, async fn() {
                  ctrl.dispatch(name, none)
                })
                is Some(_)
              }
              if committed {
                "committed"
              } else {
                "failed"
              }
            } catch {
              _ => "failed"
            }
            gate.let_through()
            // An operation was running when the callback ended.
            assert_eq(
              (gate.waiting, gate.cancel, gate.overdue),
              (true, end is Cancelled, false),
            )
          })
          let cell = "\{on}, \{name}, \{place} \{end.text()}, in a business transaction \{in_business}: "
          assert_eq(
            cell + ended.val + "; " + cck_state(ctrl),
            cell + "failed; " + before,
          )
        })
      }
    }
  }
}

///|
async test "kept computation context: a result is delivered, and an operation is running when async_return ends" {
  for end in [AkcEnd::Returns, Fails, Cancelled] {
    akc_on_both("cck_return", async fn(inner, on) {
      let notes = CckNotes::new()
      let db = CckDriver::new(inner)
      let (ctrl, engine) = cck_installed(db, notes)
      let before = cck_state(ctrl)
      let tasks = () => {
        engine.list_tasks(db, "later").map(t => @debug.to_string(t.status))
      }
      let ended = Ref("")
      let place = "async return later"
      @async.with_task_group(async fn(group) {
        notes.acts = Some((place, cck_leaves_running(db, group, place, end)))
        let gate = db.gate
        ended.val = try {
          let delivered = cck_cancelled_once(() => gate.cancel, async fn() {
            cck_deliver(db, ctrl, engine)
          })
          if delivered is Some(_) {
            "committed"
          } else {
            "failed"
          }
        } catch {
          _ => "failed"
        }
        gate.let_through()
        // An operation was running when the callback ended.
        assert_eq(
          (gate.waiting, gate.cancel, gate.overdue),
          (true, end is Cancelled, false),
        )
      })
      let cell = "\{on}, async_return \{end.text()}: "
      assert_eq(
        cell + ended.val + "; " + cck_state(ctrl) + "; " + tasks().join(" "),
        cell + "failed; " + before + "; Success",
      )
      // The next delivery finds the task as it was.
      notes.acts = None
      for task in engine.list_tasks(db, "later") {
        let _ = engine.handle_async_return(ctrl, "later", task.id)
      }
      assert_eq(tasks(), ["Applied"])
    })
  }
}

///|
/// Hands its context on to a built-in handle, in a task that outlives the call.
priv struct CckHandsOn {
  inner : &@runtime.ComputationHandle
  group : Ref[@async.TaskGroup?]
  /// The callback of the built-in handle has come to where the call is to end.
  there : () -> Bool
  /// What became of the task.
  got : Ref[String]
}

///|
impl @runtime.ComputationHandle for CckHandsOn with fn id(self) {
  self.inner.id()
}

///|
impl @runtime.ComputationHandle for CckHandsOn with fn target(self) {
  self.inner.target()
}

///|
impl @runtime.ComputationHandle for CckHandsOn with fn kind(self) {
  self.inner.kind()
}

///|
impl @runtime.ComputationHandle for CckHandsOn with fn data_dep_sources(self) {
  self.inner.data_dep_sources()
}

///|
impl @runtime.ComputationHandle for CckHandsOn with fn event_dep_sources(self) {
  self.inner.event_dep_sources()
}

///|
impl @runtime.ComputationHandle for CckHandsOn with fn plan_incremental(
  self,
  event,
) {
  self.inner.plan_incremental(event)
}

///|
impl @runtime.ComputationHandle for CckHandsOn with fn resolve_target_ids(
  self,
  ctx,
  event,
) {
  self.inner.resolve_target_ids(ctx, event)
}

///|
impl @runtime.ComputationHandle for CckHandsOn with fn compute_full(
  self,
  ctx,
  host_id,
) {
  self.inner.compute_full(ctx, host_id)
}

///|
impl @runtime.ComputationHandle for CckHandsOn with fn compute_incremental(
  self,
  ctx,
  event,
  host_id,
  last,
) {
  guard self.group.val is Some(group) else { return Skip }
  group.spawn_bg(async fn() {
    self.got.val = cck_use(
      async fn(ctx) {
        let _ = self.inner.compute_incremental(ctx, event, host_id, last)
      },
      ctx,
    )
  })
  cck_until(self.there) catch {
    err => raise @runtime.RuntimeError::Unsupported(err.to_string())
  }
  Skip
}

///|
impl @runtime.ComputationHandle for CckHandsOn with fn apply_event(
  self,
  ctx,
  event,
  host_id,
  current,
) {
  self.inner.apply_event(ctx, event, host_id, current)
}

///|
/// A controller with an `Item`, whose computation `custom` hands its context on in a task of
/// `group`, and is over once `there`.
async fn cck_hands_on(
  db : CckDriver,
  notes : CckNotes,
  group : Ref[@async.TaskGroup?],
  there : () -> Bool,
  got : Ref[String],
) -> @runtime.Controller {
  let schema = cck_schema(whole=true)
  let ctrl = cck_controller(db, schema, notes)
  ctrl.register_custom_computation_binding_factory("custom", (
    id,
    target,
    binding,
  ) => {
    let registry = @computations.builtin_computation_registry(
      schema,
      callbacks=Some(cck_callbacks(notes)),
    )
    CckHandsOn::{
      inner: registry.build_handle_from_binding(id, target, binding),
      group,
      there,
      got,
    }
  })
  cck_async(notes).attach(ctrl)
  ctrl.setup()
  cck_dispatch(ctrl, "PutItem")
  ctrl
}

///|
async test "kept computation context: closed for the callback of another computation it was handed on to" {
  akc_on_both("cck_handed_on", async fn(inner, on) {
    let notes = CckNotes::new()
    let db = CckDriver::new(inner)
    let group : Ref[@async.TaskGroup?] = Ref(None)
    let got = Ref("")
    let waits = Ref(false)
    let go = Ref(false)
    // The callback is between two uses of its context when the handle returns.
    notes.acts = Some(
      (
        "custom incremental",
        async fn(_ctx) {
          waits.val = true
          cck_until(() => go.val)
        },
      ),
    )
    let ctrl = cck_hands_on(db, notes, group, () => waits.val, got)
    // The transaction is still there when the callback goes on, and until it has ended.
    let in_time = Ref(false)
    db.at_end = async fn() noraise {
      go.val = true
      cck_until(() => got.val != "") catch {
        _ => return
      }
      in_time.val = true
    }
    @async.with_task_group(async fn(tasks) {
      group.val = Some(tasks)
      cck_dispatch(ctrl, "PutTrig")
    })
    let timers = notes.kept.filter(k => k.place == "hook timer").length()
    assert_eq(
      (on, in_time.val, got.val, timers),
      (on, true, "closed to computation", 1),
    )
  })
}

///|
/// An operation of the callback is one of the handle it got its context from.
async test "kept computation context: an operation of the callback it was handed on to is running when the call ends" {
  akc_on_both("cck_handed_on_running", async fn(inner, on) {
    let notes = CckNotes::new()
    let db = CckDriver::new(inner)
    let gate = db.gate
    let group : Ref[@async.TaskGroup?] = Ref(None)
    let got = Ref("")
    let ctrl = cck_hands_on(db, notes, group, () => gate.waiting, got)
    let before = cck_state(ctrl)
    notes.acts = Some(
      (
        "custom incremental",
        async fn(ctx) {
          gate.armed = true
          cck_late("custom incremental", ctx)
        },
      ),
    )
    let ended = Ref("")
    @async.with_task_group(async fn(tasks) {
      group.val = Some(tasks)
      ended.val = try {
        cck_dispatch(ctrl, "PutTrig")
        "committed"
      } catch {
        _ => "failed"
      }
      gate.go = true
    })
    assert_eq(
      (on, gate.waiting, gate.overdue, ended.val, cck_state(ctrl)),
      (on, true, false, "failed", before),
    )
  })
}
