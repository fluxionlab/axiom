///|
/// An engine can be given to a controller in three ways, to several controllers
/// and in any order. Whatever the history, an operation of a controller has two
/// possible ends: it leaves what an engine built from that controller's schema
/// alone leaves, or it is refused and leaves nothing.
///
/// Here the histories are made, not chosen: every sequence of one or two steps,
/// a step being one way (`attach`, `register_hook`, and for the outbox
/// `register_pii_erasure_hook`) at one of two controllers. `own` has the schema
/// the engine is built from. `other` declares the same tables and other ports.
/// Each is followed by every operation that reaches a hook, on a database the
/// controller set up and on one it joined.
///
/// Longer histories are not made. Whether an engine goes by the declarations of
/// a controller depends on how it was given to it and on where else the same
/// object is, so that two steps say everything a longer history could.

///|
fn er_t(s : String) -> @driver.SqlValue {
  @driver.SqlValue::Text(s)
}

///|
fn er_i(n : Int64) -> @driver.SqlValue {
  @driver.SqlValue::Int(n)
}

///|
fn[T : Debug] er_dbg(x : T) -> String {
  Debug::to_repr(x)
  .to_string()
  .split("\n")
  .map(l => l.trim().to_owned())
  .to_array()
  .join(" ")
}

///|
fn er_cut(s : String, n : Int32) -> String {
  if s.length() <= n {
    s
  } else {
    s.unsafe_substring(start=0, end=n) + "..."
  }
}

///|
/// The two schemas. The entities, their columns and the computation are the
/// same. The ports are not, and `other` marks two columns more as sensitive.
fn er_schema(other : Bool) -> @core.Schema raise {
  let zero = (name : String) => {
    @core.Property::int(
      name,
      default_value=Some(@core.DefaultValueSpec::literal(Json::number(0.0))),
    )
  }
  let pii = @core.FieldSensitivity::Pii(
    subject_kind="Person",
    subject_key_path="owner_id",
  )
  let only_other = (s : @core.FieldSensitivity) => {
    if other {
      s
    } else {
      @core.FieldSensitivity::Public
    }
  }
  let queued = @core.BoolExp::atom(
    "status",
    @core.MatchOp::eq(Json::string("queued")),
  )
  let olds = (n : Double) => {
    @core.BoolExp::atom("olds", @core.MatchOp::eq(Json::number(n)))
  }
  let it = (name : String) => {
    @core.Interaction::public(name~, action=@core.Action::new(name))
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "er",
      entities=[
        @core.Entity::new("Person", properties=[@core.Property::string("name")]),
        @core.Entity::new(
          "Old",
          properties=[@core.Property::int("at"), @core.Property::string("code")],
          retention=Some(
            @core.EntityRetention::Ttl(
              partition_by=[],
              ttl=@core.RetentionTtl::new(
                timestamp_property="at",
                max_age_ms=100L,
              ),
            ),
          ),
        ),
        @core.Entity::new("Twin", properties=[
          @core.Property::string("status"),
          @core.Property::int("due_at"),
          @core.Property::string("taken"),
        ]),
        @core.Entity::new("Host", properties=[
          @core.Property::string("status"),
          @core.Property::int("due_at"),
          zero("attempt_fence"),
          zero("other_count"),
          @core.Property::string("result"),
          @core.Property::string("owner_id"),
          @core.Property::string("holder", sensitivity=pii),
          @core.Property::string("alias", sensitivity=only_other(pii)),
          @core.Property::string(
            "token",
            sensitivity=only_other(@core.FieldSensitivity::Secret),
          ),
          @core.Property::string("code"),
          @core.Property::int("olds"),
        ]),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("olds"),
          target=@core.BindingTarget::Property(record="Host", property="olds"),
          join_key=Some(
            @core.JoinKeySpec::KeyEquiJoin(pairs=[
              @core.KeyEquiJoinPair::new(
                host_property="code",
                source_property="code",
              ),
            ]),
          ),
          spec=@core.ComputationSpec::Count(
            @core.CountSpec::new(record_name="Old"),
          ),
        ),
      ],
      interactions=[it("make_old"), it("make_twin"), it("make_host")],
      outboxes=[
        @core.OutboxSpec::new(
          name="host_out",
          topic=if other { "other.topic" } else { "own.topic" },
          source_record="Host",
          payload_fields=if other {
            ["owner_id", "holder", "alias", "status"]
          } else {
            ["owner_id", "holder", "token", "status"]
          },
        ),
      ],
      scheduled_triggers=[
        // The same name, on another entity: `j1` is in both.
        @core.ScheduledTriggerSpec::new(
          name="due",
          host_entity=if other { "Twin" } else { "Host" },
          due_at_property="due_at",
          match_exp=if other { None } else { Some(olds(0.0)) },
          payload_fields=["status"],
          on_due_patches=[
            @core.FieldPatchSpec::new(
              property=if other { "taken" } else { "result" },
              expr=@core.FieldPatchExpr::EventPath("status"),
            ),
          ],
        ),
      ],
      external_processes=[
        @core.ExternalProcessSpec::new(
          name="proc",
          host_entity="Host",
          attempt_fence_property=if other {
            "attempt_fence"
          } else {
            "other_count"
          },
          outbox_topic="proc.topic",
          trigger_match=Some(
            if other {
              queued
            } else {
              @core.BoolExp::And(queued, olds(1.0))
            },
          ),
          timeout_ms=Some(5000L),
        ),
      ],
    ),
  ])
}

///|
fn er_controller(
  db : &@driver.DatabaseDriver,
  schema : @core.Schema,
  now~ : Int64 = 1000L,
) -> @runtime.Controller raise {
  let ctrl = @computations.new_controller(
    schema,
    db,
    clock=@runtime.ManualClock::new(initial_ms=now),
  )
  for p in [("make_old", "Old"), ("make_twin", "Twin"), ("make_host", "Host")] {
    ctrl.register_action(p.0, async fn(w, ctx) {
      let _ = w.create_fact(
        p.1,
        Map([ for name, value in ctx.payload => (name, value) ]),
      )
    })
  }
  ctrl
}

///|
/// A controller with the three engines of its own schema and no history.
fn er_sound(
  db : &@driver.DatabaseDriver,
  schema : @core.Schema,
  now~ : Int64 = 1000L,
) -> @runtime.Controller raise {
  let ctrl = er_controller(db, schema, now~)
  for name in er_engines {
    ErEngine::new(name, schema).given_to(ctrl, "attach")
  }
  ctrl
}

///|
async fn er_send(
  ctrl : @runtime.Controller,
  name : String,
  payload : Array[(String, @driver.SqlValue)],
) -> Unit {
  let _ = ctrl.dispatch(
    name,
    @runtime.InteractionContext::new(payload=Map(payload)),
  )
}

///|
async fn er_make_host(ctrl : @runtime.Controller, id : String) -> Unit {
  er_send(ctrl, "make_host", [
    ("id", er_t(id)),
    ("status", er_t("queued")),
    ("due_at", er_i(9000L)),
    ("owner_id", er_t("p-1")),
    ("holder", er_t("PLAIN-HOLDER")),
    ("alias", er_t("PLAIN-ALIAS")),
    ("token", er_t("PLAIN-TOKEN")),
    ("code", er_t("c")),
  ])
}

///|
let er_engines : Array[String] = [
  "OutboxEngine", "ScheduledTriggerEngine", "ExternalProcessEngine",
]

///|
priv enum ErEngine {
  Outbox(@async_computations.OutboxEngine)
  Triggers(@async_computations.ScheduledTriggerEngine)
  Processes(@async_computations.ExternalProcessEngine)
}

///|
fn ErEngine::new(name : String, schema : @core.Schema) -> ErEngine {
  let clock = @runtime.ManualClock::new(initial_ms=1000L)
  match name {
    "OutboxEngine" =>
      Outbox(@async_computations.OutboxEngine::new(schema, clock~))
    "ScheduledTriggerEngine" =>
      Triggers(@async_computations.ScheduledTriggerEngine::new(schema, clock~))
    _ =>
      Processes(@async_computations.ExternalProcessEngine::new(schema, clock~))
  }
}

///|
fn ErEngine::hook(self : ErEngine) -> &@runtime.RuntimeHook {
  match self {
    Outbox(e) => e as &@runtime.RuntimeHook
    Triggers(e) => e as &@runtime.RuntimeHook
    Processes(e) => e as &@runtime.RuntimeHook
  }
}

///|
fn ErEngine::given_to(
  self : ErEngine,
  ctrl : @runtime.Controller,
  way : String,
) -> Unit {
  match (self, way) {
    (Outbox(e), "attach") => e.attach(ctrl)
    (Triggers(e), "attach") => e.attach(ctrl)
    (Processes(e), "attach") => e.attach(ctrl)
    (Outbox(e), "erasure") => ctrl.register_pii_erasure_hook(e)
    _ => ctrl.register_hook(self.hook())
  }
}

///|
/// One step of an engine's history.
priv struct ErStep {
  other : Bool
  way : String
}

///|
fn er_side(other : Bool) -> String {
  if other {
    "other"
  } else {
    "own"
  }
}

///|
fn er_show(steps : ArrayView[ErStep]) -> String {
  steps.iter().map(s => s.way + " " + er_side(s.other)).collect().join(", ")
}

///|
/// Every history of one to `longest` steps.
fn er_histories(engine : String, longest : Int32) -> Array[Array[ErStep]] {
  let ways = if engine == "OutboxEngine" {
    ["attach", "hook", "erasure"]
  } else {
    ["attach", "hook"]
  }
  let steps : Array[ErStep] = []
  for other in [false, true] {
    for way in ways {
      steps.push({ other, way, })
    }
  }
  let out : Array[Array[ErStep]] = []
  let mut last : Array[Array[ErStep]] = [[]]
  for _ in 0..<longest {
    let next : Array[Array[ErStep]] = []
    for history in last {
      for step in steps {
        next.push([..history, step])
      }
    }
    out.append(next)
    last = next
  }
  out
}

///|
/// Whether the engine speaks for that controller with a declaration that is not
/// known to be the controller's. `attach` gives each controller an engine of
/// its own. Otherwise it is one object everywhere, and cannot tell its
/// controllers apart: all of them must declare the same.
fn er_wrong_at(
  steps : ArrayView[ErStep],
  other : Bool,
  ways : Array[String],
) -> Bool {
  let direct_at_other = steps.iter().any(s => s.other && s.way != "attach")
  steps
  .iter()
  .any(s => {
    s.other == other &&
    ways.contains(s.way) &&
    (other || (s.way != "attach" && direct_at_other))
  })
}

///|
priv struct ErDb {
  name : String
  db : &@driver.DatabaseDriver
  tables : Array[String]
  own : @core.Schema
  other : @core.Schema
  /// What an engine without a history leaves, by operation.
  sound : Map[String, Array[String]]
  wrong : Array[String]
}

///|
async fn ErDb::on(name : String, db : &@driver.DatabaseDriver) -> ErDb {
  let own = er_schema(false)
  er_sound(db, own).setup()
  let sql = if db.dialect() == @driver.Dialect::Sqlite {
    "SELECT name AS t FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%' ORDER BY name"
  } else {
    "SELECT table_name::text AS t FROM information_schema.tables WHERE table_schema = current_schema() ORDER BY table_name"
  }
  let tables : Array[String] = []
  for row in db.query(sql, []) {
    if row.get("t") is Some(Text(t)) && t != @storage.postgres_id_sequence_name {
      tables.push(t)
    }
  }
  { name, db, tables, own, other: er_schema(true), sound: Map([]), wrong: [], }
}

///|
fn ErDb::schema(self : ErDb, other : Bool) -> @core.Schema {
  if other {
    self.other
  } else {
    self.own
  }
}

///|
async fn ErDb::exec(self : ErDb, sql : String) -> Unit {
  let _ = self.db.execute(sql, [])
}

///|
async fn ErDb::empty(self : ErDb) -> Unit {
  for t in self.tables {
    self.exec("DELETE FROM " + self.db.dialect().quote_identifier(t))
  }
}

///|
/// Every row of every table. The numbers the database gives the rows of the
/// framework's tables are left out: a refused transaction may use some up. So is
/// the table SQLite counts record ids in, which is a sequence on PostgreSQL.
async fn ErDb::rows(self : ErDb) -> Array[String] {
  let out : Array[String] = []
  for t in self.tables {
    let rows = self.db.query(
      "SELECT * FROM " + self.db.dialect().quote_identifier(t),
      [],
    )
    for row in rows {
      let cells : Array[String] = []
      for i, column in row.columns {
        if column != "id" || !t.has_prefix("_") {
          cells.push(column + "=" + er_dbg(row.values[i]))
        }
      }
      cells.sort_by((a, b) => a.lexical_compare(b))
      out.push(t + " " + cells.join(" "))
    }
  }
  out.sort_by((a, b) => a.lexical_compare(b))
  out
}

///|
fn er_changed(before : Array[String], after : Array[String]) -> String {
  let less = (a : Array[String], b : Array[String]) => {
    let left = b.copy()
    let out : Array[String] = []
    for x in a {
      match left.search(x) {
        Some(i) => {
          let _ = left.remove(i)
        }
        None => out.push(er_cut(x, 420))
      }
    }
    out
  }
  "-[" +
  less(before, after).join(" // ") +
  "] +[" +
  less(after, before).join(" // ") +
  "]"
}

///|
/// Operations that differ in which hooks they reach, and with what: a commit
/// brings the context of a computation with it, the others only a transaction.
let er_operations : Array[String] = [
  "a commit", "a commit without phase 1", "an erasure", "an erasure of a row that is gone",
]

///|
/// The database as sound engines of the controller's schema leave it, right
/// before `operation`.
async fn ErDb::ready(self : ErDb, other : Bool, operation : String) -> Unit {
  self.empty()
  let ctrl = er_sound(self.db, self.schema(other))
  er_send(ctrl, "make_old", [
    ("id", er_t("o1")),
    ("at", er_i(1L)),
    ("code", er_t("c")),
  ])
  er_make_host(ctrl, "j1")
  if operation == "an erasure of a row that is gone" {
    self.exec("DELETE FROM \"Host\"")
  }
  // On SQLite a controller numbers these rows by itself, from where the table
  // was when it first looked.
  self.exec("DELETE FROM \"_InteractionEvent_\"")
}

///|
async fn er_operate(ctrl : @runtime.Controller, operation : String) -> Unit {
  match operation {
    "a commit" => er_make_host(ctrl, "j2")
    "a commit without phase 1" => {
      let _ = ctrl.maintain_entity_retention(entity_names=Some(["Old"]))
    }
    _ => {
      let _ = ctrl.erase_subject(
        "Person",
        "p-1",
        @runtime.PiiErasureMode::Erase,
      )
    }
  }
}

///|
/// What `operation` leaves with an engine built from the controller's schema,
/// given to that controller alone and in the same ways.
async fn ErDb::soundly(
  self : ErDb,
  engine : String,
  other : Bool,
  ways : Array[String],
  operation : String,
) -> Array[String] {
  let key = [engine, er_side(other), ways.join("+"), operation].join(" | ")
  if self.sound.get(key) is Some(rows) {
    return rows
  }
  let ctrl = er_controller(self.db, self.schema(other))
  let e = ErEngine::new(engine, self.schema(other))
  for way in ways {
    e.given_to(ctrl, way)
  }
  let error = er_error(async fn() {
    // It would not set up beside what the engines of the other schema have left.
    self.empty()
    ctrl.setup()
    self.ready(other, operation)
    er_operate(ctrl, operation)
  })
  if error is Some(text) {
    self.wrong.push("\{key}: a sound engine is refused: \{er_cut(text, 300)}")
  }
  let rows = self.rows()
  self.sound.set(key, rows)
  rows
}

///|
/// What the setup of a controller leaves in an empty database, where an engine
/// built from its schema is given to it alone and in the same ways.
async fn ErDb::soundly_set_up(
  self : ErDb,
  engine : String,
  other : Bool,
  ways : Array[String],
) -> Array[String] {
  let key = [engine, er_side(other), ways.join("+"), "setup"].join(" | ")
  if self.sound.get(key) is Some(rows) {
    return rows
  }
  self.empty()
  let ctrl = er_controller(self.db, self.schema(other))
  let e = ErEngine::new(engine, self.schema(other))
  for way in ways {
    e.given_to(ctrl, way)
  }
  ctrl.setup()
  let rows = self.rows()
  self.sound.set(key, rows)
  rows
}

///|
fn er_ways_at(steps : ArrayView[ErStep], other : Bool) -> Array[String] {
  steps.iter().filter(s => s.other == other).map(s => s.way).collect()
}

///|
async fn er_error(call : async () -> Unit) -> String? {
  try call() catch {
    err => Some(err.to_string() + " " + er_dbg(err))
  } noraise {
    _ => None
  }
}

///|
/// One of the two ends: refused, by name, and nothing is there that was not
/// before. Or as `sound`.
fn ErDb::judge(
  self : ErDb,
  what : String,
  engine : String,
  must_refuse : Bool,
  error : String?,
  before : Array[String],
  after : Array[String],
  sound : Array[String],
) -> Unit {
  match error {
    Some(text) => {
      if !must_refuse {
        self.wrong.push("\{what}: refused: \{er_cut(text, 300)}")
      } else if !text.contains(engine) || !text.contains("schema") {
        self.wrong.push(
          "\{what}: the error does not name \{engine}: \{er_cut(text, 300)}",
        )
      }
      if before != after {
        self.wrong.push(
          "\{what}: refused, and changed \{er_changed(before, after)}",
        )
      }
    }
    None =>
      if must_refuse {
        self.wrong.push(
          "\{what}: not refused, changed \{er_changed(before, after)}",
        )
      } else if after != sound {
        self.wrong.push(
          "\{what}: not what a sound engine leaves: \{er_changed(sound, after)}",
        )
      }
  }
}

///|
/// When the controllers are set up: never (they join a database that is there),
/// each as soon as the engine is given to it, or all at the end.
let er_setups : Array[String] = ["never", "at once", "at the end"]

///|
/// An engine that has just gone through `steps`, and its two controllers.
priv struct ErRig {
  name : String
  engine : ErEngine
  own : @runtime.Controller
  other : @runtime.Controller
}

///|
fn ErRig::at(self : ErRig, other : Bool) -> @runtime.Controller {
  if other {
    self.other
  } else {
    self.own
  }
}

///|
/// Goes through `steps` anew. What the setups leave is judged if `judged`.
async fn ErDb::rig(
  self : ErDb,
  engine : String,
  steps : Array[ErStep],
  setup : String,
  judged~ : Bool = false,
) -> ErRig {
  let rig = {
    name: "\{engine}: \{er_show(steps)}; set up \{setup}",
    engine: ErEngine::new(engine, self.own),
    own: er_controller(self.db, self.own),
    other: er_controller(self.db, self.other),
  }
  if judged {
    // They empty the database: before the history, not in it
    for i in 0..<steps.length() {
      for at_other in [false, true] {
        let ways = er_ways_at(steps[:i + 1], at_other)
        ignore(self.soundly_set_up(engine, at_other, ways))
      }
    }
  }
  self.empty()
  let set_up = async fn(at_other : Bool, so_far : ArrayView[ErStep]) {
    let before = self.rows()
    let error = er_error(async fn() { rig.at(at_other).setup() })
    let after = self.rows()
    if judged {
      // What is there already is not written again.
      let sound = before.copy()
      let ways = er_ways_at(so_far, at_other)
      for row in self.soundly_set_up(engine, at_other, ways) {
        if !sound.contains(row) {
          sound.push(row)
        }
      }
      sound.sort_by((a, b) => a.lexical_compare(b))
      self.judge(
        "\{rig.name}: setup of \{er_side(at_other)}",
        engine,
        er_wrong_at(so_far, at_other, ["attach", "hook"]),
        error,
        before,
        after,
        sound,
      )
    }
  }
  for i, step in steps {
    rig.engine.given_to(rig.at(step.other), step.way)
    if setup == "at once" {
      set_up(step.other, steps[:i + 1])
    }
  }
  for at_other in [false, true] {
    if steps.iter().any(s => s.other == at_other) {
      if setup == "at the end" {
        set_up(at_other, steps[:])
      }
      if setup == "never" {
        rig.at(at_other).setup_with_mode(@runtime.SetupMode::Attach)
      }
    }
  }
  rig
}

///|
/// Every operation of every controller, each right after the history: an engine
/// that was refused once stays refused, so that one operation hides the next.
async fn ErDb::history(
  self : ErDb,
  engine : String,
  steps : Array[ErStep],
  setup : String,
) -> Unit {
  let _ = self.rig(engine, steps, setup, judged=true)
  for at_other in [false, true] {
    let ways = er_ways_at(steps, at_other)
    if ways.is_empty() {
      continue
    }
    for operation in er_operations {
      let erases = operation.has_prefix("an erasure")
      if erases && engine != "OutboxEngine" {
        continue
      }
      let sound = self.soundly(engine, at_other, ways, operation)
      let rig = self.rig(engine, steps, setup)
      self.ready(at_other, operation)
      let before = self.rows()
      let error = er_error(async fn() {
        er_operate(rig.at(at_other), operation)
      })
      let after = self.rows()
      self.judge(
        "\{rig.name}: \{operation} of \{er_side(at_other)}",
        engine,
        er_wrong_at(
          steps,
          at_other,
          if erases {
            ["attach", "hook", "erasure"]
          } else {
            ["attach", "hook"]
          },
        ),
        error,
        before,
        after,
        sound,
      )
    }
  }
  if engine == "OutboxEngine" {
    self.failure(self.rig(engine, steps, setup), steps)
  }
}

///|
/// `fail_outbox` gets a driver and not a controller, so that every controller
/// the engine was given to counts.
async fn ErDb::failure(self : ErDb, rig : ErRig, steps : Array[ErStep]) -> Unit {
  guard rig.engine is Outbox(engine) else { fail(rig.name) }
  let at_other = steps.iter().any(s => s.other)
  self.ready(at_other, "")
  guard engine.claim_outbox_batch(self.db, "w", limit=1, now_ms=Some(1000L))
    is [entry] else {
    fail("nothing claimed")
  }
  let before = self.rows()
  let error = er_error(async fn() {
    let _ = engine.fail_outbox(
      self.db,
      entry.id,
      "w",
      Failure::Failure("the service said PLAIN-TOKEN"),
      now_ms=Some(2000L),
    )
  })
  let after = self.rows()
  self.judge(
    "\{rig.name}: fail_outbox",
    "OutboxEngine",
    at_other,
    error,
    before,
    after,
    after,
  )
  if !at_other && !after.iter().any(l => l.contains("ApplicationError")) {
    self.wrong.push("\{rig.name}: fail_outbox stored no error")
  }
}

///|
fn ErDb::report(self : ErDb, all : Array[String], cases : Int32) -> Unit {
  if !self.wrong.is_empty() {
    all.push("\{self.name}: \{self.wrong.length()} wrong in \{cases} histories")
    for line in self.wrong {
      all.push("  " + line)
    }
  }
}

///|
/// Runs `body` on a database of each kind, and fails with all that was wrong.
async fn er_on_both(body : async (ErDb) -> Int32) -> Unit {
  let all : Array[String] = []
  let one = async fn(name : String, db : &@driver.DatabaseDriver) {
    let d = ErDb::on(name, db)
    let cases = body(d)
    d.report(all, cases)
  }
  let lite = @driver.SqliteDriver::open_memory()
  one("sqlite", lite)
  @driver.DatabaseDriver::close(lite)
  // Told before PostgreSQL is asked, which need not be there.
  if !all.is_empty() {
    fail("\n" + all.join("\n"))
  }
  @driver.with_isolated_pg_db("engine_reg", async fn(pg) { one("pg", pg) })
  if !all.is_empty() {
    fail("\n" + all.join("\n"))
  }
}

///|
async fn er_histories_of(engine : String) -> Unit {
  er_on_both(async fn(d) {
    let mut cases = 0
    for steps in er_histories(engine, 2) {
      for setup in er_setups {
        // Which declarations an engine goes by does not depend on the database.
        // What it writes does, so PostgreSQL gets every history once.
        if d.name == "pg" && setup != "never" {
          continue
        }
        d.history(engine, steps, setup)
        cases += 1
      }
    }
    cases
  })
}

///|
async test "engine registration: the outbox, given to two controllers in every way and order" {
  er_histories_of("OutboxEngine")
}

///|
async test "engine registration: the triggers, given to two controllers in every way and order" {
  er_histories_of("ScheduledTriggerEngine")
}

///|
async test "engine registration: the processes, given to two controllers in every way and order" {
  er_histories_of("ExternalProcessEngine")
}

///|
/// The tests above compare with what an engine without a history leaves. This
/// is what that is, by the declarations of each schema.
async test "engine registration: what an engine without a history leaves" {
  er_on_both(async fn(d) {
    let cases : Array[(String, Bool, String, Array[String], Array[String])] = [
      // engine, at `other`, operation, there, not there
      (
        "OutboxEngine",
        false,
        "a commit",
        ["\"own.topic\"", "\"j2\"", "PLAIN-HOLDER"],
        [],
      ),
      (
        "OutboxEngine",
        true,
        "a commit",
        ["\"other.topic\"", "\"j2\"", "PLAIN-HOLDER"],
        ["\"own.topic\""],
      ),
      (
        "OutboxEngine",
        false,
        "an erasure of a row that is gone",
        [],
        ["PLAIN-HOLDER"],
      ),
      (
        "OutboxEngine",
        true,
        "an erasure of a row that is gone",
        [],
        ["PLAIN-HOLDER", "PLAIN-ALIAS"],
      ),
      (
        "ScheduledTriggerEngine",
        false,
        "a commit without phase 1",
        ["\"spec:due:j1\"", "Int(9000)"],
        [],
      ),
      (
        "ScheduledTriggerEngine",
        true,
        "a commit without phase 1",
        [],
        ["\"spec:due:j1\""],
      ),
      (
        "ExternalProcessEngine",
        false,
        "a commit",
        ["\"extproc:proc:j2:1\"", "other_count=Int(1)"],
        ["attempt_fence=Int(1) code"],
      ),
      (
        "ExternalProcessEngine",
        false,
        "a commit without phase 1",
        ["\"cancelled\""],
        ["\"pending\" trigger_key=Text(\"extproc"],
      ),
      (
        "ExternalProcessEngine",
        true,
        "a commit without phase 1",
        ["\"extproc:proc:j1:1\""],
        ["\"cancelled\""],
      ),
    ]
    for c in cases {
      let text = d.soundly(c.0, c.1, ["attach"], c.2).join("\n")
      let what = "\{c.0}, \{er_side(c.1)}, \{c.2}"
      for there in c.3 {
        if !text.contains(there) {
          d.wrong.push("\{what}: no \{there} in\n\{text}")
        }
      }
      for gone in c.4 {
        if text.contains(gone) {
          d.wrong.push("\{what}: \{gone} in\n\{text}")
        }
      }
    }
    // A setup notes the queues that the engine writes to, whatever the ports are.
    let queues = [
      ("OutboxEngine", ["_Outbox_"]),
      ("ScheduledTriggerEngine", ["_ScheduledTrigger_"]),
      ("ExternalProcessEngine", ["_Outbox_", "_ScheduledTrigger_"]),
    ]
    for queue in queues {
      let (engine, tables) = queue
      let wanted : Array[String] = []
      for table in tables {
        for column in @storage.queue_reference_columns(table) {
          wanted.push("\{table} \{column}")
        }
      }
      wanted.sort_by((a, b) => a.lexical_compare(b))
      for other in [false, true] {
        for way in ["attach", "hook"] {
          let rows = d.soundly_set_up(engine, other, [way])
          let noted = wanted.filter(place => {
            guard place.split(" ").collect() is [table, column] else {
              return false
            }
            rows
            .iter()
            .any(row => {
              row.has_prefix("_ExternalBlobPlace_ ") &&
              row.contains("column_name=Text(\"\{column}\")") &&
              row.contains("table_name=Text(\"\{table}\")")
            })
          })
          if noted != wanted || rows.length() != wanted.length() {
            d.wrong.push(
              "\{engine}, \{er_side(other)}, \{way}: the setup leaves\n\{rows.join("\n")}",
            )
          }
        }
      }
    }
    cases.length()
  })
}

///|
/// The engine's trigger has the name of the controller's and is on another
/// entity. Rearmed by it, the controller's trigger fires again with what the
/// other row said, and a sound engine writes that into a row nobody touched.
async test "engine registration: a trigger of the same name does not reach the row of another entity" {
  er_on_both(async fn(d) {
    let histories : Array[Array[ErStep]] = [
      [{ other: false, way: "attach", }, { other: true, way: "hook", }],
      [{ other: false, way: "hook", }, { other: true, way: "hook", }],
    ]
    for steps in histories {
      let name = er_show(steps)
      d.ready(true, "")
      let first = er_sound(d.db, d.other)
      er_send(first, "make_twin", [
        ("id", er_t("j1")),
        ("status", er_t("of the twin")),
        ("due_at", er_i(1500L)),
      ])
      let fired = @async_computations.drain_due_triggers(
        first,
        now_ms=Some(1600L),
      ).length()
      let twin = async fn() {
        d.rows().filter(l => l.has_prefix("Twin ")).join("\n")
      }
      let before = twin()
      if fired != 1 || !before.contains("taken=Text(\"of the twin\")") {
        d.wrong.push("\{name}: the twin's own trigger, \{fired}: \{before}")
      }
      // The own model has no outbox of this topic, and would not set up beside its entry.
      d.exec("DELETE FROM \"_Outbox_\" WHERE \"topic\" = 'other.topic'")
      let e = ErEngine::new("ScheduledTriggerEngine", d.own)
      let own = er_controller(d.db, d.own)
      let other = er_controller(d.db, d.other)
      for s in steps {
        e.given_to(if s.other { other } else { own }, s.way)
        if !s.other {
          own.setup()
        }
      }
      let error = er_error(async fn() {
        er_operate(other, "a commit without phase 1")
      })
      if error is None {
        d.wrong.push("\{name}: not refused")
      }
      let again = @async_computations.drain_due_triggers(
        er_sound(d.db, d.other, now=9500L),
        now_ms=Some(9500L),
      )
      let after = twin()
      if before != after {
        d.wrong.push("\{name}: a drain (\{er_dbg(again)}) made\n    \{after}")
      }
    }
    histories.length()
  })
}

///|
/// A hook of the application that asks an engine it holds in phase 1.
priv struct ErAsks {
  engine : &@runtime.RuntimeHook
}

///|
impl @runtime.RuntimeHook for ErAsks with fn on_setup(_self, _storage, _db) {
  ()
}

///|
impl @runtime.RuntimeHook for ErAsks with fn after_propagation_before_finalize(
  self,
  ctx,
  events,
) {
  self.engine.after_propagation_before_finalize(ctx, events)
}

///|
impl @runtime.RuntimeHook for ErAsks with fn before_commit(_self, _tx, _events) {
  ()
}

///|
impl @runtime.RuntimeHook for ErAsks with fn after_commit(_self, _id, _events) {
  ()
}

///|
impl @runtime.RuntimeHook for ErAsks with fn on_async_scheduled(
  _self,
  _ctx,
  _computation_id,
  _target,
  _record_id,
  _args,
) {
  ()
}

///|
/// Whoever holds an engine can call its hook methods, for a controller it was
/// not given to. Those that can see that controller's schema look at it.
async test "engine registration: called for another controller, an engine looks at the schema it can see" {
  er_on_both(async fn(d) {
    let mut cases = 0
    for name in er_engines {
      for way in ["attach", "hook"] {
        for at_other in [false, true] {
          cases += 1
          let what = "\{name}, \{way} own, called for \{er_side(at_other)}"
          let engine = ErEngine::new(name, d.own)
          engine.given_to(er_controller(d.db, d.own), way)
          let hook = engine.hook()
          d.empty()
          let judge = async fn(call : String, body : async () -> Unit) {
            let before = d.rows()
            let error = er_error(body)
            let after = d.rows()
            d.judge(
              "\{what}: \{call}",
              name,
              at_other,
              error,
              before,
              after,
              after,
            )
          }
          judge("on_setup", async fn() {
            hook.on_setup(
              @storage.ERStorage::new(d.schema(at_other), d.db.dialect()),
              d.db,
            )
          })
          let ctrl = er_controller(d.db, d.schema(at_other))
          ctrl.register_hook(ErAsks::{ engine: hook, })
          ctrl.setup_with_mode(@runtime.SetupMode::Attach)
          judge("phase 1", async fn() { er_make_host(ctrl, "j1") })
        }
      }
    }
    cases
  })
}

///|
/// A hook of the application that hands the transactions it is given to an
/// engine, and does not tell the engine whose they are (`on_registered`).
priv struct ErHandsOn {
  engine : ErEngine
}

///|
impl @runtime.RuntimeHook for ErHandsOn with fn on_setup(_self, _storage, _db) {
  ()
}

///|
impl @runtime.RuntimeHook for ErHandsOn with fn after_propagation_before_finalize(
  _self,
  _ctx,
  _events,
) {
  []
}

///|
impl @runtime.RuntimeHook for ErHandsOn with fn before_commit(self, tx, events) {
  self.engine.hook().before_commit(tx, events)
}

///|
impl @runtime.RuntimeHook for ErHandsOn with fn after_commit(
  _self,
  _id,
  _events,
) {
  ()
}

///|
impl @runtime.RuntimeHook for ErHandsOn with fn on_async_scheduled(
  _self,
  _ctx,
  _computation_id,
  _target,
  _record_id,
  _args,
) {
  ()
}

///|
impl @runtime.PiiErasureHook for ErHandsOn with fn on_erase_subject(
  self,
  tx,
  kind,
  id,
  mode,
) {
  guard self.engine is Outbox(engine) else { 0 }
  @runtime.PiiErasureHook::on_erase_subject(engine, tx, kind, id, mode)
}

///|
/// With a transaction alone an engine cannot see whose it is. If it has not been
/// told either, it writes nothing, also when it was attached elsewhere, and when
/// the application has called its `on_setup` with its own schema: that looks at a
/// schema, and does not say that the engine is registered there.
async test "engine registration: handed a transaction and not told whose, an engine refuses" {
  er_on_both(async fn(d) {
    let mut cases = 0
    for name in er_engines {
      for attached in [false, true] {
        for asked in [false, true] {
          for
            operation in [
              "a commit without phase 1", "an erasure of a row that is gone",
            ] {
            let erases = operation.has_prefix("an erasure")
            if erases && name != "OutboxEngine" {
              continue
            }
            cases += 1
            let engine = ErEngine::new(name, d.own)
            if attached {
              engine.given_to(er_controller(d.db, d.own), "attach")
            }
            if asked {
              // Refused itself while the engine is known nowhere
              let refused = er_error(async fn() {
                engine
                .hook()
                .on_setup(@storage.ERStorage::new(d.own, d.db.dialect()), d.db)
              })
              if (refused is None) != attached {
                d.wrong.push(
                  "\{name}, attached elsewhere \{attached}: on_setup called: \{er_dbg(refused)}",
                )
              }
            }
            let ctrl = er_controller(d.db, d.other)
            let hook : ErHandsOn = { engine, }
            if erases {
              ctrl.register_pii_erasure_hook(hook)
            } else {
              ctrl.register_hook(hook)
            }
            d.ready(true, operation)
            ctrl.setup_with_mode(@runtime.SetupMode::Attach)
            let before = d.rows()
            let error = er_error(async fn() { er_operate(ctrl, operation) })
            let after = d.rows()
            d.judge(
              "\{name}, attached elsewhere \{attached}, on_setup called \{asked}: \{operation}",
              name,
              true,
              error,
              before,
              after,
              before,
            )
          }
        }
      }
    }
    cases
  })
}
