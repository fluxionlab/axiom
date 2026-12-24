// The target of a computation of several columns lists them. A hook is given
// that list to read: what it does to a copy of it decides neither which queue a task
// goes to, nor where an output is written, nor what the other hooks are given.
// The engine that keeps the tasks is such a hook itself.

///|
/// What an application does with the target each method of its hook is given.
priv struct HtcHook {
  given : (String, @runtime.ComputationTarget) -> Unit
  /// Whether it keeps the tasks that `RuntimeHook::on_async_scheduled` gives it.
  keeper : Bool
}

///|
impl @runtime.RuntimeHook for HtcHook with fn on_setup(_self, _s, _d) {
  ()
}

///|
impl @runtime.RuntimeHook for HtcHook with fn before_commit(_self, _tx, _evs) {
  ()
}

///|
impl @runtime.RuntimeHook for HtcHook with fn after_commit(_self, _id, _evs) {
  ()
}

///|
impl @runtime.RuntimeHook for HtcHook with fn keeps_tasks_of(self, target) {
  (self.given)("runtime keeps", target)
  self.keeper
}

///|
impl @runtime.RuntimeHook for HtcHook with fn on_async_scheduled(
  self,
  _ctx,
  _comp_id,
  target,
  _host_id,
  _payload,
) {
  (self.given)("runtime scheduled", target)
}

///|
impl @runtime.AsyncTaskLifecycleHook for HtcHook with fn on_setup(_self, _s, _d) {
  ()
}

///|
impl @runtime.AsyncTaskLifecycleHook for HtcHook with fn should_skip_setup_init(
  self,
  _comp_id,
  target,
) {
  (self.given)("skip", target)
  false
}

///|
impl @runtime.AsyncTaskLifecycleHook for HtcHook with fn on_sync_output_produced(
  self,
  _tx,
  _comp_id,
  target,
  _host_id,
) {
  (self.given)("output", target)
}

///|
impl @runtime.AsyncTaskLifecycleHook for HtcHook with fn on_async_scheduled(
  self,
  _tx,
  _comp_id,
  target,
  _host_id,
  _payload,
) {
  (self.given)("scheduled", target)
}

///|
impl @runtime.AsyncTaskLifecycleHook for HtcHook with fn on_mutations_propagated(
  _self,
  _tx,
  _events,
) {
  ()
}

///|
impl @runtime.AsyncTaskLifecycleHook for HtcHook with fn keeps_tasks_of(
  self,
  target,
) {
  (self.given)("keeps", target)
  false
}

///|
/// Every change made in one of `methods`, with its name, after none at all.
fn htc_changes(
  methods : Array[String],
  others : Array[String],
) -> Array[(String, HtcHook)] {
  let changes = [("nothing changed", htc_changing("none", []))]
  for method_ in methods {
    changes.push((method_ + " empties", htc_changing(method_, [])))
    changes.push((method_ + " replaces", htc_changing(method_, others)))
  }
  changes
}

///|
/// The cells whose result is another than expected.
fn htc_differing(cells : Array[(String, String, String)]) -> String {
  cells
  .filter(cell => cell.1 != cell.2)
  .map(cell => cell.0 + ": " + cell.1)
  .join("\n")
}

///|
/// A hook that, in `place`, makes of the columns of `One` a list without any, or
/// the columns of `Two`.
fn htc_changing(place : String, columns : Array[String]) -> HtcHook {
  {
    given: (method_, target) => {
      if method_ == place &&
        target is Properties(properties~, ..) &&
        properties.contains("one") {
        let own = [..properties]
        own.clear()
        own.append(columns)
      }
    },
    keeper: false,
  }
}

///|
fn htc_custom(
  id : String,
  columns : Array[String],
  async_config : @core.AsyncConfig?,
) -> @core.ComputationBinding {
  @core.ComputationBinding::new(
    id=Some(id),
    target=Properties(
      record="Host",
      properties=ReadOnlyArray::from_array(columns),
    ),
    spec=Custom(
      @core.CustomComputationSpec::new(
        name=id,
        attribute_query=["how"],
        data_deps=[
          @core.DataDepSpec::new(
            "src",
            RecordDep(record_name="Src", attribute_query=[], match_exp=None),
          ),
        ],
        async_config~,
      ),
    ),
  )
}

///|
fn htc_schema(
  one : Array[String],
  two : Array[String],
  async_config : @core.AsyncConfig?,
) -> @core.Schema raise Error {
  @core.Schema::compile([
    @core.SchemaModule::new(
      "htc",
      entities=[
        @core.Entity::new(
          "Host",
          properties=["how", ..one, ..two].map(p => {
            @core.Property::string(p, nullable=true)
          }),
        ),
        @core.Entity::new("Src", properties=[@core.Property::string("name")]),
      ],
      computation_bindings=[
        htc_custom("One", one, async_config),
        htc_custom("Two", two, async_config),
      ],
    ),
  ])
}

///|
/// Two asynchronous computations of one engine, each of one column of `Host`.
/// First each schedules a task, then `h1` is updated and each puts out a value
/// on the spot, which removes its own pending task, then `h2` is
/// made and its tasks are delivered.
async fn htc_with_engine(
  db : &@driver.DatabaseDriver,
  hook : HtcHook,
  engine_first~ : Bool,
) -> String raise Error {
  let config = @core.AsyncConfig::new()
  let ctrl = @runtime.Controller::new(
    htc_schema(["one"], ["two"], Some(config)),
    db,
  )
  let engine = @async_computations.AsyncComputationEngine::new()
  for given in [("One", "one"), ("Two", "two")] {
    let (id, column) = given
    engine.register(
      @async_computations.AsyncComputationDef::new(
        id,
        Properties(record="Host", properties=[column]),
        config~,
        data_dep_sources=["Host.how"],
        watched_properties=Map([("Host", ["how"])]),
        resolve_target_ids=Some((_ctx, event) => [event.record_id]),
        compute=async fn(ctx, host_id) {
          let row = ctx.find_one(
            "Host",
            @storage.MatchExp::Eq("id", rcl_text(host_id.unwrap_or("-"))),
          )
          if row.bind(r => r.get("how")) == Some(rcl_text("now")) {
            SyncValue(rcl_text(id + " on the spot"))
          } else {
            Async(args=Json::string("for " + id), freshness_key=None)
          }
        },
        async_return=async fn(rctx, _result, _args) {
          rctx.comp_ctx.update_owned_property(
            "Host",
            rctx.host_id.unwrap_or("-"),
            column,
            rcl_text(id + " delivered"),
            [],
          )
          Mutations
        },
      ),
    )
  }
  if engine_first {
    engine.attach(ctrl)
  }
  ctrl.register_hook(hook)
  ctrl.register_async_hook(hook)
  if !engine_first {
    engine.attach(ctrl)
  }
  ctrl.setup()
  let writer = ctrl.test_writer(@test_support.TestCap::mint())
  let said : Array[String] = []
  let tasks = async fn(when : String) {
    for id in ["One", "Two"] {
      let kept = engine
        .list_tasks(db, id)
        .map(t => {
          [
            t.host_record_id.unwrap_or("-"),
            t.args.stringify(),
            @debug.to_string(t.status),
          ].join(" ")
        })
      said.push(
        "\{when} \{id} " +
        (if kept.is_empty() { "no task" } else { kept.join(" ") }),
      )
    }
  }
  let rows = async fn() {
    for row in ctrl.find_records("Host") {
      said.push(
        ["id", "one", "two"]
        .map(p => {
          row.get(p).bind(@driver.SqlValue::as_text).unwrap_or("nothing")
        })
        .join(", "),
      )
    }
  }
  ignore(writer.create_fact("Host", Map([("id", rcl_text("h1"))])))
  tasks("made")
  ignore(
    writer.update_fact(
      "Host",
      @storage.MatchExp::Eq("id", rcl_text("h1")),
      Map([("how", rcl_text("now"))]),
    ),
  )
  tasks("updated")
  ignore(writer.create_fact("Host", Map([("id", rcl_text("h2"))])))
  for id in ["One", "Two"] {
    for task in engine.list_tasks(db, id) {
      if task.status is Pending {
        ignore(
          engine.complete_task_as_worker(db, id, task.id, Json::string("r")),
        )
        ignore(engine.handle_async_return(ctrl, id, task.id))
      }
    }
  }
  rows()
  said.join("; ")
}

///|
async test "what a hook does to the target it was given decides neither the queue of a task nor where an output is written" {
  let cells : Array[(String, String, String)] = []
  for engine_first in [false, true] {
    for
      change in htc_changes(
        ["runtime scheduled", "keeps", "scheduled", "output"],
        ["two"],
      ) {
      let (name, hook) = change
      cells.push(
        (
          (if engine_first { "engine first, " } else { "hook first, " }) + name,
          rcl_on_both("htc_queue", db => {
            htc_with_engine(db, hook, engine_first~)
          }),
          "made One h1 \"for One\" Pending; made Two h1 \"for Two\" Pending; " +
          "updated One no task; updated Two no task; " +
          "h1, One on the spot, Two on the spot; h2, One delivered, Two delivered",
        ),
      )
    }
  }
  assert_eq(htc_differing(cells), "")
}

///|
/// Runs for both hosts at every new row of `Src`. It schedules, on its plan or
/// after computing, or puts out a patch.
priv struct HtcHandle {
  handle_id : String
  columns : Array[String]
  way : String
}

///|
impl @runtime.ComputationHandle for HtcHandle with fn id(self) {
  self.handle_id
}

///|
impl @runtime.ComputationHandle for HtcHandle with fn target(self) {
  Properties(record="Host", properties=ReadOnlyArray::from_array(self.columns))
}

///|
impl @runtime.ComputationHandle for HtcHandle with fn kind(_self) {
  DataBased
}

///|
impl @runtime.ComputationHandle for HtcHandle with fn data_dep_sources(_self) {
  ["Src"]
}

///|
impl @runtime.ComputationHandle for HtcHandle with fn event_dep_sources(_self) {
  []
}

///|
impl @runtime.ComputationHandle for HtcHandle with fn plan_incremental(
  self,
  _ev,
) {
  if self.way == "plan" {
    Async(Json::string(self.handle_id))
  } else {
    Incremental([], false)
  }
}

///|
impl @runtime.ComputationHandle for HtcHandle with fn resolve_target_ids(
  _self,
  _ctx,
  _ev,
) {
  ["h1", "h2"]
}

///|
impl @runtime.ComputationHandle for HtcHandle with fn compute_full(
  _self,
  _ctx,
  _id,
) {
  Skip
}

///|
impl @runtime.ComputationHandle for HtcHandle with fn compute_incremental(
  self,
  _ctx,
  _ev,
  _id,
  _last,
) {
  if self.way == "schedule" {
    AsyncScheduled(Json::string(self.handle_id))
  } else {
    RecordPatch(Map([(self.columns[0], rcl_text("by " + self.handle_id))]))
  }
}

///|
impl @runtime.ComputationHandle for HtcHandle with fn apply_event(
  _self,
  _ctx,
  _ev,
  _id,
  _last,
) {
  Skip
}

///|
/// Shows how often each method of two hooks is given which target. The first
/// hook is the one that changes it.
async fn htc_two_hooks(
  db : &@driver.DatabaseDriver,
  way : String,
  changing : HtcHook,
) -> String raise Error {
  let schema = htc_schema(["one", "un"], ["two", "deux"], None)
  let registry = @computations.builtin_computation_registry(schema)
  for given in [("One", ["one", "un"]), ("Two", ["two", "deux"])] {
    let (handle_id, columns) = given
    registry.register_custom_factory(handle_id, (_id, _target, _spec) => {
      let handle : &@runtime.ComputationHandle = HtcHandle::{
        handle_id,
        columns,
        way,
      }
      handle
    })
  }
  let ctrl = @runtime.Controller::new(schema, db, registry~)
  let seen : Array[String] = []
  let see = (who, method_, target) => {
    if target is @runtime.ComputationTarget::Properties(properties~, ..) {
      seen.push(who + " " + method_ + " " + properties.join("+"))
    }
  }
  let first : HtcHook = {
    given: (method_, target) => {
      see("first", method_, target)
      (changing.given)(method_, target)
    },
    keeper: true,
  }
  let second : HtcHook = {
    given: (method_, target) => see("second", method_, target),
    keeper: false,
  }
  for hook in [first, second] {
    ctrl.register_hook(hook)
    ctrl.register_async_hook(hook)
  }
  ctrl.setup()
  let writer = ctrl.test_writer(@test_support.TestCap::mint())
  for id in ["h1", "h2"] {
    ignore(writer.create_fact("Host", Map([("id", rcl_text(id))])))
  }
  seen.clear()
  ignore(writer.create_fact("Src", Map([("name", rcl_text("n"))])))
  seen.sort()
  seen.join(", ")
}

///|
async test "what a hook does to the target it was given is not seen by another hook, nor by itself the next time" {
  let cells : Array[(String, String, String)] = []
  for
    given in [
      ("plan", ["runtime keeps", "keeps", "runtime scheduled", "scheduled"]),
      ("schedule", ["runtime keeps", "keeps", "runtime scheduled", "scheduled"]),
      ("patch", ["runtime keeps", "keeps", "output"]),
    ] {
    let (way, methods) = given
    let expected : Array[String] = []
    for who in ["first", "second"] {
      for method_ in methods {
        for target in ["one+un", "two+deux"] {
          let line = "\{who} \{method_} \{target}"
          expected.push(line)
          expected.push(line)
        }
      }
    }
    expected.sort()
    for change in htc_changes(methods, ["two", "deux"]) {
      let (name, hook) = change
      cells.push(
        (
          way + ", " + name,
          rcl_on_both("htc_next", db => htc_two_hooks(db, way, hook)),
          expected.join(", "),
        ),
      )
    }
  }
  assert_eq(htc_differing(cells), "")
}
