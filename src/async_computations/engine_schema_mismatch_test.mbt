///|
/// An engine writes and scrubs by declarations. They must be the ones of the
/// controller it works for: an engine built from another schema is refused, by
/// name, before anything is written. Each test first says what must hold of the
/// rows, then that the refusal names the engine, and reports everything that is
/// wrong at once.

///|
fn em_t(s : String) -> @driver.SqlValue {
  @driver.SqlValue::Text(s)
}

///|
fn em_i(n : Int64) -> @driver.SqlValue {
  @driver.SqlValue::Int(n)
}

///|
fn[T : Debug] em_dbg(x : T) -> String {
  Debug::to_repr(x)
  .to_string()
  .split("\n")
  .map(l => l.trim().to_owned())
  .to_array()
  .join(" ")
}

///|
/// What went wrong in one test.
priv struct EmWrong {
  lines : Array[String]
}

///|
fn EmWrong::new() -> EmWrong {
  { lines: [], }
}

///|
fn EmWrong::unless(self : EmWrong, holds : Bool, otherwise : String) -> Unit {
  if !holds {
    self.lines.push(otherwise)
  }
}

///|
/// `call` must raise, and the error must name each of `engines`.
async fn EmWrong::refused(
  self : EmWrong,
  what : String,
  engines : Array[String],
  call : async () -> Unit,
) -> Unit {
  let text = try call() catch {
    err => err.to_string() + " " + em_dbg(err)
  } noraise {
    _ => {
      self.lines.push("\{what}: not refused")
      return
    }
  }
  for engine in engines {
    if !text.contains(engine) || !text.contains("schema") {
      self.lines.push("\{what}: the error does not name \{engine}: \{text}")
    }
  }
}

///|
fn EmWrong::none(self : EmWrong) -> Unit raise {
  if !self.lines.is_empty() {
    fail("\n  " + self.lines.join("\n  "))
  }
}

///|
/// Runs `body` on SQLite and on PostgreSQL, and keeps what was wrong.
async fn EmWrong::both(
  self : EmWrong,
  label : String,
  body : async (&@driver.DatabaseDriver, EmWrong) -> Unit,
) -> Unit {
  let one = async fn(name : String, db : &@driver.DatabaseDriver) {
    let wrong = EmWrong::new()
    body(db, wrong) catch {
      err => wrong.lines.push("raised " + em_dbg(err))
    }
    for line in wrong.lines {
      self.lines.push(name + label + ": " + line)
    }
  }
  let lite = @driver.SqliteDriver::open_memory()
  one("sqlite", lite)
  @driver.DatabaseDriver::close(lite)
  @driver.with_isolated_pg_db("engine_schema", async fn(pg) { one("pg", pg) })
}

///|
async fn em_both(
  body : async (&@driver.DatabaseDriver, EmWrong) -> Unit,
) -> Unit {
  let all = EmWrong::new()
  all.both("", body)
  all.none()
}

///|
fn em_set(property : String, value : String) -> @core.FieldPatchSpec {
  @core.FieldPatchSpec::new(
    property~,
    expr=@core.FieldPatchExpr::literal(Json::string(value)),
  )
}

///|
fn em_zero_int(name : String) -> @core.Property {
  @core.Property::int(
    name,
    default_value=Some(@core.DefaultValueSpec::literal(Json::number(0.0))),
  )
}

///|
/// `Job` and `Peer` are the same in every schema; only the ports differ.
fn em_schema(
  outboxes~ : Array[@core.OutboxSpec] = [],
  triggers~ : Array[@core.ScheduledTriggerSpec] = [],
  processes~ : Array[@core.ExternalProcessSpec] = [],
) -> @core.Schema raise {
  let job = @core.Entity::new("Job", properties=[
    @core.Property::string("status"),
    @core.Property::int("due_at"),
    @core.Property::int("other_due"),
    em_zero_int("attempt_fence"),
    em_zero_int("other_count"),
    @core.Property::string("result"),
  ])
  let peer = @core.Entity::new("Peer", properties=[
    @core.Property::string("status"),
    em_zero_int("attempt_fence"),
    @core.Property::string("result"),
  ])
  let it = fn(n : String) {
    @core.Interaction::public(name=n, action=@core.Action::new(n))
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "em",
      entities=[job, peer],
      interactions=[it("make_job"), it("change_job"), it("make_peer")],
      outboxes~,
      scheduled_triggers=triggers,
      external_processes=processes,
    ),
  ])
}

///|
fn em_process(
  host~ : String = "Job",
  fence~ : String = "attempt_fence",
) -> @core.ExternalProcessSpec {
  @core.ExternalProcessSpec::new(
    name="proc",
    host_entity=host,
    attempt_fence_property=fence,
    outbox_topic="proc.topic",
    trigger_match=Some(
      @core.BoolExp::atom("status", @core.MatchOp::eq(Json::string("queued"))),
    ),
    timeout_ms=Some(5000L),
    on_completed=[
      @core.FieldPatchSpec::new(
        property="result",
        expr=@core.FieldPatchExpr::OutcomePath("url"),
      ),
    ],
  )
}

///|
fn em_due(name : String, column : String) -> @core.ScheduledTriggerSpec {
  @core.ScheduledTriggerSpec::new(
    name~,
    host_entity="Job",
    due_at_property=column,
    on_due_patches=[em_set("result", "by " + name)],
  )
}

///|
fn em_job_out(name : String) -> @core.OutboxSpec {
  @core.OutboxSpec::new(name~, topic=name + ".topic", source_record="Job", payload_fields=[
    "status",
  ])
}

///|
/// `marked`: the columns carry their sensitivity.
fn em_card_schema(
  marked : Bool,
  fields~ : Array[String] = [],
  more~ : Array[@core.OutboxSpec] = [],
) -> @core.Schema raise {
  let person = @core.Entity::new("Person", properties=[
    @core.Property::string("name"),
  ])
  let card = @core.Entity::new("Card", properties=[
    @core.Property::string("owner_id"),
    @core.Property::string(
      "holder",
      sensitivity=if marked {
        @core.FieldSensitivity::Pii(
          subject_kind="Person",
          subject_key_path="owner_id",
        )
      } else {
        @core.FieldSensitivity::Public
      },
    ),
    @core.Property::string(
      "token",
      sensitivity=if marked {
        @core.FieldSensitivity::Secret
      } else {
        @core.FieldSensitivity::Public
      },
    ),
  ])
  @core.Schema::compile([
    @core.SchemaModule::new(
      "em_card",
      entities=[person, card],
      interactions=[
        @core.Interaction::public(
          name="make_card",
          action=@core.Action::new("make_card"),
        ),
      ],
      outboxes=[
        @core.OutboxSpec::new(
          name="card_out",
          topic="card.topic",
          source_record="Card",
          payload_fields=fields,
        ),
        ..more,
      ],
    ),
  ])
}

///|
priv struct EmRig {
  db : &@driver.DatabaseDriver
  ctrl : @runtime.Controller
  outbox : @async_computations.OutboxEngine
  triggers : @async_computations.ScheduledTriggerEngine
  processes : @async_computations.ExternalProcessEngine
}

///|
/// A controller of schema `a`, not set up yet, with the three engines, each of
/// the schema named for it. `direct`: registered as hooks without `attach`.
fn em_rig(
  db : &@driver.DatabaseDriver,
  a : @core.Schema,
  outbox~ : @core.Schema = a,
  triggers~ : @core.Schema = a,
  processes~ : @core.Schema = a,
  direct~ : Bool = false,
) -> EmRig raise {
  let clock = @runtime.ManualClock::new(initial_ms=1000L)
  let r = {
    db,
    ctrl: @runtime.Controller::new(a, db, @kernel.Cap::mint(), clock~),
    outbox: @async_computations.OutboxEngine::new(outbox, clock~),
    triggers: @async_computations.ScheduledTriggerEngine::new(triggers, clock~),
    processes: @async_computations.ExternalProcessEngine::new(processes, clock~),
  }
  if direct {
    r.ctrl.register_hook(r.outbox)
    r.ctrl.register_pii_erasure_hook(r.outbox)
    r.ctrl.register_hook(r.triggers)
    r.ctrl.register_hook(r.processes)
  } else {
    r.outbox.attach(r.ctrl)
    r.triggers.attach(r.ctrl)
    r.processes.attach(r.ctrl)
  }
  em_actions(r.ctrl)
  r
}

///|
fn em_actions(ctrl : @runtime.Controller) -> Unit raise {
  let has = fn(name : String) {
    ctrl.schema.interactions.iter().any(i => i.name == name)
  }
  if has("make_job") {
    ctrl.register_action("make_job", async fn(w, ctx) {
      let _ = w.create_fact("Job", ctx.payload.to_map())
    })
    ctrl.register_action("make_peer", async fn(w, ctx) {
      let _ = w.create_fact("Peer", ctx.payload.to_map())
    })
    ctrl.register_action("change_job", async fn(w, ctx) {
      let patch = ctx.payload.to_map()
      let id = patch.get("id").unwrap()
      patch.remove("id")
      let _ = w.update_fact("Job", @storage.MatchExp::Eq("id", id), patch)
    })
  }
  if has("make_card") {
    ctrl.register_action("make_card", async fn(w, ctx) {
      let _ = w.create_fact("Card", ctx.payload.to_map())
    })
  }
}

///|
/// The database as a controller of schema `a` left it, and that controller.
async fn em_installed(db : &@driver.DatabaseDriver, a : @core.Schema) -> EmRig {
  let r = em_rig(db, a)
  r.ctrl.setup()
  r
}

///|
/// Another controller on a database that is there already: `Attach` runs no
/// `on_setup`.
async fn EmRig::joins(self : EmRig) -> EmRig {
  self.ctrl.setup_with_mode(@runtime.SetupMode::Attach)
  self
}

///|
async fn EmRig::send(
  self : EmRig,
  name : String,
  payload : Array[(String, @driver.SqlValue)],
) -> Unit {
  let _ = self.ctrl.dispatch(
    name,
    @runtime.InteractionContext::new(payload=Map(payload)),
  )
}

///|
/// The rows of a table, one text each, straight from the database.
async fn EmRig::rows(
  self : EmRig,
  table : String,
  columns : Array[String],
) -> Array[String] {
  let d = self.db.dialect()
  let rows = self.db.query(
    "SELECT " +
    columns.map(c => d.quote_identifier(c)).join(", ") +
    " FROM " +
    d.quote_identifier(table) +
    " ORDER BY " +
    d.quote_identifier("id"),
    [],
  )
  rows.map(row => {
    columns
    .map(c => {
      match row.get(c) {
        Some(Text(s)) => s
        Some(Int(n)) => n.to_string()
        None | Some(Null) => "-"
        Some(other) => em_dbg(other)
      }
    })
    .join(" ")
  })
}

///|
/// `table` holds exactly `expected`.
async fn EmWrong::rows(
  self : EmWrong,
  r : EmRig,
  table : String,
  columns : Array[String],
  expected : Array[String],
) -> Unit {
  let got = r.rows(table, columns)
  if got != expected {
    self.lines.push(
      "\{table} holds [" +
      got.join("; ") +
      "], not [" +
      expected.join("; ") +
      "]",
    )
  }
}

///|
async fn EmRig::settle(
  self : EmRig,
  fence : Int64,
  url : String,
) -> @async_computations.SettleOutcome {
  @async_computations.settle_external_process(
    self.ctrl,
    "proc",
    "j1",
    fence,
    @async_computations.ExternalProcessOutcome::Completed(
      Map([("url", Json::string(url))]),
    ),
  )
}

///|
/// `j1` in its third attempt, idle again.
async fn EmRig::three_attempts(self : EmRig) -> Unit {
  self.send("make_job", [("id", em_t("j1")), ("status", em_t("queued"))])
  for status in ["idle", "queued", "idle", "queued", "idle"] {
    self.send("change_job", [("id", em_t("j1")), ("status", em_t(status))])
  }
}

///|
async test "engine schema: another fence column takes the fence back and lets an old result in" {
  let a = em_schema(processes=[em_process()])
  let b = em_schema(processes=[em_process(fence="other_count")])
  em_both(async fn(db, wrong) {
    em_installed(db, a).three_attempts()
    let r = em_rig(db, a, processes=b).joins()
    wrong.refused("a fourth attempt", ["ExternalProcessEngine"], async fn() {
      r.send("change_job", [("id", em_t("j1")), ("status", em_t("queued"))])
    })
    wrong.rows(r, "Job", ["id", "status", "attempt_fence"], ["j1 idle 3"])
    // The first attempt reports at last.
    match r.settle(1L, "of the first attempt") {
      StaleAttemptIgnored(..) => ()
      other => wrong.unless(false, "the result of attempt 1: " + em_dbg(other))
    }
    wrong.rows(r, "Job", ["id", "result"], ["j1 -"])
  })
}

///|
async test "engine schema: another host entity moves the fence of an unrelated row" {
  let a = em_schema(processes=[em_process()])
  let b = em_schema(processes=[em_process(host="Peer")])
  em_both(async fn(db, wrong) {
    em_installed(db, a).three_attempts()
    let r = em_rig(db, a, processes=b).joins()
    // A row of another entity that happens to have the id of the job.
    wrong.refused("a Peer named j1", ["ExternalProcessEngine"], async fn() {
      r.send("make_peer", [("id", em_t("j1")), ("status", em_t("queued"))])
    })
    wrong.rows(r, "Job", ["id", "attempt_fence"], ["j1 3"])
    wrong.rows(r, "Peer", ["id"], [])
  })
}

///|
async test "engine schema: an outbox entry nobody declared, with a secret in it" {
  let a = em_card_schema(true)
  let b = em_card_schema(false, more=[
    @core.OutboxSpec::new(
      name="only_b_out",
      topic="only_b.topic",
      source_record="Card",
    ),
  ])
  em_both(async fn(db, wrong) {
    let _ = em_installed(db, a)
    let r = em_rig(db, a, outbox=b).joins()
    wrong.refused("a card", ["OutboxEngine"], async fn() {
      r.send("make_card", [("id", em_t("c1")), ("token", em_t("PLAIN-TOKEN"))])
    })
    wrong.rows(r, "_Outbox_", ["spec_name", "payload_json"], [])
    wrong.rows(r, "Card", ["id"], [])
  })
}

///|
async test "engine schema: a trigger nobody declared, and one set by another column" {
  let a = em_schema(triggers=[em_due("due", "due_at")])
  let b = em_schema(triggers=[
    em_due("due", "other_due"),
    em_due("only_b", "due_at"),
  ])
  em_both(async fn(db, wrong) {
    let _ = em_installed(db, a)
    let r = em_rig(db, a, triggers=b).joins()
    wrong.refused("a job", ["ScheduledTriggerEngine"], async fn() {
      r.send("make_job", [
        ("id", em_t("j1")),
        ("due_at", em_i(9000L)),
        ("other_due", em_i(2000L)),
      ])
    })
    wrong.rows(r, "_ScheduledTrigger_", ["trigger_key", "due_at_ms"], [])
    wrong.rows(r, "Job", ["id"], [])
  })
}

///|
async test "engine schema: an erasure reported as done leaves the holder in the outbox" {
  let all = EmWrong::new()
  let a = em_card_schema(true, fields=["holder"])
  let b = em_card_schema(false, fields=["holder"])
  for
    mode in [
      @runtime.PiiErasureMode::Erase,
      @runtime.PiiErasureMode::Pseudonymize("tok"),
    ] {
    all.both("", async fn(db, wrong) {
      let first = em_installed(db, a)
      first.send("make_card", [
        ("id", em_t("c1")),
        ("owner_id", em_t("p-1")),
        ("holder", em_t("PLAIN-HOLDER")),
      ])
      let holds = async fn() {
        first
        .rows("_Outbox_", ["payload_json"])
        .iter()
        .any(p => p.contains("PLAIN-HOLDER"))
      }
      guard holds() else { fail("the outbox never held the holder") }
      let r = em_rig(db, a, outbox=b).joins()
      let how = em_dbg(mode)
      let reported = try r.ctrl.erase_subject("Person", "p-1", mode) catch {
        err => {
          let text = em_dbg(err)
          wrong.unless(
            text.contains("OutboxEngine") && text.contains("schema"),
            "\{how}: the error does not name the engine: \{text}",
          )
          false
        }
      } noraise {
        _ => true
      }
      wrong.unless(
        !(reported && holds()),
        "\{how}: reported as done, and the outbox still holds the holder",
      )
      wrong.unless(!reported, "\{how}: not refused")
      // Refused as a whole: the row of facts is as it was, and an engine of
      // the controller's schema can still erase both.
      wrong.rows(r, "Card", ["id", "holder"], ["c1 PLAIN-HOLDER"])
      let _ = first.ctrl.erase_subject("Person", "p-1", mode)
      wrong.unless(!holds(), "\{how}: the right engine left the holder")
    })
  }
  all.none()
}

///|
/// Which engine gets the schema that is not the controller's.
fn em_with_other(
  db : &@driver.DatabaseDriver,
  engine : String,
  a : @core.Schema,
  other : @core.Schema,
) -> EmRig raise {
  match engine {
    "OutboxEngine" => em_rig(db, a, outbox=other)
    "ScheduledTriggerEngine" => em_rig(db, a, triggers=other)
    _ => em_rig(db, a, processes=other)
  }
}

///|
let em_engines : Array[String] = [
  "OutboxEngine", "ScheduledTriggerEngine", "ExternalProcessEngine",
]

///|
/// One of each port, so that each engine has something to do for a queued job.
fn em_all_ports(name : String) -> @core.Schema raise {
  em_schema(outboxes=[em_job_out(name)], triggers=[em_due(name, "due_at")], processes=[
    em_process(),
  ])
}

///|
let em_queued_job : Array[(String, @driver.SqlValue)] = [
  ("id", @driver.SqlValue::Text("j1")),
  ("status", @driver.SqlValue::Text("queued")),
  ("due_at", @driver.SqlValue::Int(9000L)),
]

///|
/// Nothing in the three tables the engines and the action write.
async fn EmWrong::nothing_written(
  self : EmWrong,
  what : String,
  r : EmRig,
) -> Unit {
  for table in ["Job", "_Outbox_", "_ScheduledTrigger_"] {
    let n = r.rows(table, ["id"]).length()
    self.unless(n == 0, "\{what}: \{n} rows in \{table}")
  }
}

///|
/// What the engines of the controller's schema leave after `em_queued_job`.
async fn EmWrong::all_written(self : EmWrong, name : String, r : EmRig) -> Unit {
  self.rows(r, "Job", ["id", "status", "attempt_fence"], ["j1 queued 1"])
  let topics = r.rows("_Outbox_", ["topic"])
  topics.sort_by((a, b) => a.lexical_compare(b))
  self.unless(
    topics == [name + ".topic", "proc.topic"],
    "_Outbox_ holds " + em_dbg(topics),
  )
  let keys = r.rows("_ScheduledTrigger_", ["trigger_key"])
  keys.sort_by((a, b) => a.lexical_compare(b))
  self.unless(
    keys == ["extproc:proc:j1:1", "spec:" + name + ":j1"],
    "_ScheduledTrigger_ holds " + em_dbg(keys),
  )
}

///|
async test "engine schema: setup with an engine of another schema is refused before its table is made" {
  let a = em_all_ports("own")
  let b = em_all_ports("other")
  let clock = @runtime.ManualClock::new(initial_ms=1000L)
  let all = EmWrong::new()
  for attached in [true, false] {
    for engine in em_engines {
      all.both("", async fn(db, wrong) {
        let ctrl = @runtime.Controller::new(a, db, @kernel.Cap::mint(), clock~)
        let how = if attached { "attached" } else { "registered" }
        match engine {
          "OutboxEngine" if attached =>
            @async_computations.OutboxEngine::new(b, clock~).attach(ctrl)
          "ScheduledTriggerEngine" if attached =>
            @async_computations.ScheduledTriggerEngine::new(b, clock~).attach(
              ctrl,
            )
          _ if attached =>
            @async_computations.ExternalProcessEngine::new(b, clock~).attach(
              ctrl,
            )
          _ => ctrl.register_hook(em_hook(engine, b, clock))
        }
        wrong.refused("setup, \{engine} \{how}", [engine], async fn() {
          ctrl.setup()
        })
        let r = { ..em_rig(db, a), ctrl, }
        for table in ["_Outbox_", "_ScheduledTrigger_"] {
          let made = try r.rows(table, ["id"]) catch {
            _ => false
          } noraise {
            _ => true
          }
          wrong.unless(!made, "\{engine} \{how}: \{table} is there")
        }
      })
    }
  }
  all.none()
}

///|
async test "engine schema: every commit is refused, also one no phase 1 comes before" {
  let all = EmWrong::new()
  let a = em_all_ports("own")
  let b = em_all_ports("other")
  for engine in em_engines {
    all.both("", async fn(db, wrong) {
      let _ = em_installed(db, a)
      let r = em_with_other(db, engine, a, b).joins()
      wrong.refused("a job, \{engine}", [engine], async fn() {
        r.send("make_job", em_queued_job)
      })
      wrong.nothing_written(engine, r)
      wrong.refused("a clock tick, \{engine}", [engine], async fn() {
        let _ = r.ctrl.recompute_time_dependent()
      })
    })
  }
  all.none()
}

///|
fn em_hook(
  engine : String,
  schema : @core.Schema,
  clock : @runtime.ManualClock,
) -> &@runtime.RuntimeHook {
  if engine == "OutboxEngine" {
    return @async_computations.OutboxEngine::new(schema, clock~)
  }
  if engine == "ScheduledTriggerEngine" {
    return @async_computations.ScheduledTriggerEngine::new(schema, clock~)
  }
  @async_computations.ExternalProcessEngine::new(schema, clock~)
}

///|
async test "engine schema: an engine only registered, of the controller's schema, writes what it declares" {
  let a = em_all_ports("own")
  let all = EmWrong::new()
  for engine in em_engines {
    // The fence of the job, and the topics and trigger keys this engine leaves.
    let (fence, topics, keys) = match engine {
      "OutboxEngine" => ("0", ["own.topic"], [])
      "ScheduledTriggerEngine" => ("0", [], ["spec:own:j1"])
      _ => ("1", ["proc.topic"], ["extproc:proc:j1:1"])
    }
    all.both("", async fn(db, wrong) {
      let _ = em_installed(db, a)
      let clock = @runtime.ManualClock::new(initial_ms=1000L)
      let ctrl = @runtime.Controller::new(a, db, @kernel.Cap::mint(), clock~)
      // Of the controller's own schema, but neither `attach` nor `on_setup`
      // has said so.
      ctrl.register_hook(em_hook(engine, a, clock))
      em_actions(ctrl)
      let r = { ..em_rig(db, a), ctrl, }.joins()
      r.send("make_job", em_queued_job)
      wrong.rows(r, "Job", ["id", "status", "attempt_fence"], [
        "j1 queued " + fence,
      ])
      wrong.rows(r, "_Outbox_", ["topic"], topics)
      wrong.rows(r, "_ScheduledTrigger_", ["trigger_key"], keys)
      let _ = r.ctrl.recompute_time_dependent()
      wrong.rows(r, "_Outbox_", ["topic"], topics)
      wrong.rows(r, "_ScheduledTrigger_", ["trigger_key"], keys)
    })
  }
  all.none()
}

///|
async test "engine schema: an erasure hook only registered, of the controller's schema, erases what it declares" {
  let a = em_card_schema(true)
  em_both(async fn(db, wrong) {
    let first = em_installed(db, a)
    first.send("make_card", [
      ("id", em_t("c1")),
      ("owner_id", em_t("p-1")),
      ("holder", em_t("PLAIN-HOLDER")),
    ])
    let payloads = first.rows("_Outbox_", ["topic", "payload_json"])
    wrong.unless(
      payloads.length() == 1 && payloads[0].contains("PLAIN-HOLDER"),
      "before: _Outbox_ holds " + em_dbg(payloads),
    )
    // Only the erasure hook, so that no other hook of the engine speaks first.
    let ctrl = @runtime.Controller::new(a, db, @kernel.Cap::mint())
    ctrl.register_pii_erasure_hook(@async_computations.OutboxEngine::new(a))
    let r = { ..first, ctrl, }.joins()
    let report = r.ctrl.erase_subject(
      "Person",
      "p-1",
      @runtime.PiiErasureMode::Erase,
    )
    wrong.rows(r, "Card", ["id", "holder"], [])
    // The entry with the holder in it goes with the card.
    wrong.rows(r, "_Outbox_", ["topic", "payload_json"], [])
    wrong.unless(
      report.fact_rows_erased == 1 && report.hook_rows_erased == 1,
      "the report: " + em_dbg(report),
    )
  })
}

///|
async test "engine schema: an engine of the controller's schema works, attached or set up" {
  let all = EmWrong::new()
  // The same value, and the same declarations compiled a second time.
  let a = em_all_ports("own")
  let again = em_all_ports("own")
  for direct in [false, true] {
    for engines in [a, again] {
      all.both(", direct=\{direct}", async fn(db, wrong) {
        let r = em_rig(
          db,
          a,
          outbox=engines,
          triggers=engines,
          processes=engines,
          direct~,
        )
        r.ctrl.setup()
        r.send("make_job", em_queued_job)
        wrong.all_written("own", r)
        let _ = r.ctrl.recompute_time_dependent()
        match r.settle(1L, "done") {
          Applied(..) => ()
          other => wrong.unless(false, "the result: " + em_dbg(other))
        }
        let fired = r.triggers.drain_due_triggers(r.ctrl, now_ms=Some(9500L))
        wrong.unless(
          fired is [Fired(spec_name="own", ..)],
          "drained: " + em_dbg(fired),
        )
        wrong.rows(r, "Job", ["id", "result"], ["j1 by own"])
      })
    }
  }
  all.none()
}

///|
/// The arrays an application declared its engines' schema from stay the application's.
async test "engine schema: the arrays of the engines' schema changed after it was compared" {
  let a = em_all_ports("own")
  em_both(async fn(db, wrong) {
    let outboxes = [em_job_out("own")]
    let scheduled_triggers = [em_due("own", "due_at")]
    let external_processes = [em_process()]
    let again = em_schema(
      outboxes~,
      triggers=scheduled_triggers,
      processes=external_processes,
    )
    let r = em_rig(db, a, outbox=again, triggers=again, processes=again)
    outboxes.clear()
    scheduled_triggers.clear()
    external_processes.clear()
    r.ctrl.setup()
    r.send("make_job", em_queued_job)
    wrong.all_written("own", r)
  })
}

///|
/// The two schemas differ in one place only.
async test "engine schema: a difference that does not show at first sight" {
  let all = EmWrong::new()
  let rate = fn(n : Json) -> @core.Schema raise {
    let out = em_job_out("own")
    em_schema(outboxes=[
      {
        ..out,
        match_exp: Some(@core.BoolExp::atom("status", @core.MatchOp::eq(n))),
      },
    ])
  }
  let deep = fn(digits : String) -> @core.Schema raise {
    let mut exp = @core.BoolExp::atom(
      "status",
      @core.MatchOp::eq(Json::number(0.1, repr=digits)),
    )
    for k = 0; k < 30; k = k + 1 {
      exp = @core.BoolExp::Not(exp)
    }
    em_schema(outboxes=[{ ..em_job_out("own"), match_exp: Some(exp), }])
  }
  let pairs : Array[(String, @core.Schema, @core.Schema)] = [
    // `==` on Json does not compare how a number was written.
    (
      "the digits of a number",
      rate(Json::number(0.1, repr="0.1")),
      rate(Json::number(0.1, repr="0.10000000000000000001")),
    ),
    (
      "the digits of a number 30 levels down",
      deep("0.1"),
      deep("0.10000000000000000001"),
    ),
    (
      "the order of two ports",
      em_schema(outboxes=[em_job_out("own"), em_job_out("two")]),
      em_schema(outboxes=[em_job_out("two"), em_job_out("own")]),
    ),
  ]
  for pair in pairs {
    all.both("", async fn(db, wrong) {
      let _ = em_installed(db, pair.1)
      let r = em_rig(db, pair.1, outbox=pair.2).joins()
      wrong.refused(pair.0, ["OutboxEngine"], async fn() {
        r.send("make_job", em_queued_job)
      })
      wrong.nothing_written(pair.0, r)
    })
  }
  all.none()
}

///|
fn em_failing_worker(
  r : EmRig,
  outbox~ : @async_computations.OutboxEngine? = None,
  triggers~ : @async_computations.ScheduledTriggerEngine? = None,
  external_processes~ : @async_computations.ExternalProcessEngine? = None,
) -> @async_computations.ManagedWorker raise {
  let worker = @async_computations.ManagedWorker::new(
    r.ctrl,
    outbox~,
    triggers~,
    external_processes~,
  )
  worker.register_outbox_handler("card.topic", _entry => {
    fail("the service said PLAIN-TOKEN")
  })
  worker
}

///|
async test "engine schema: a worker with an engine of another schema claims nothing" {
  let all = EmWrong::new()
  let a = em_card_schema(true)
  let b = em_card_schema(false)
  let clock = @runtime.ManualClock::new(initial_ms=1000L)
  for engine in em_engines {
    // Not attached to anything, and attached to a controller it goes with: the
    // worker is the one to compare it with its own controller.
    for attached in [false, true] {
      all.both(", attached=\{attached}", async fn(db, wrong) {
        let r = em_installed(db, a)
        r.send("make_card", [("id", em_t("c1")), ("token", em_t("PLAIN-TOKEN"))])
        let elsewhere = @runtime.Controller::new(
          b,
          db,
          @kernel.Cap::mint(),
          clock~,
        )
        let worker = match engine {
          "OutboxEngine" => {
            let other = @async_computations.OutboxEngine::new(b, clock~)
            if attached {
              other.attach(elsewhere)
            }
            em_failing_worker(r, outbox=Some(other))
          }
          "ScheduledTriggerEngine" => {
            let other = @async_computations.ScheduledTriggerEngine::new(
              b,
              clock~,
            )
            if attached {
              other.attach(elsewhere)
            }
            em_failing_worker(r, triggers=Some(other))
          }
          _ => {
            let other = @async_computations.ExternalProcessEngine::new(
              b,
              clock~,
            )
            if attached {
              other.attach(elsewhere)
            }
            em_failing_worker(r, external_processes=Some(other))
          }
        }
        wrong.refused("the outbox, \{engine}", [engine], async fn() {
          let _ = worker.poll_outbox_once(now_ms=Some(2000L))
        })
        wrong.refused("the triggers, \{engine}", [engine], async fn() {
          let _ = worker.poll_triggers_once(now_ms=Some(2000L))
        })
        wrong.rows(r, "_Outbox_", ["status", "attempts", "last_error"], [
          "pending 0 -",
        ])
      })
    }
  }
  all.none()
}

///|
async test "engine schema: a worker with the controller's engines scrubs by its schema" {
  let a = em_card_schema(true)
  em_both(async fn(db, wrong) {
    let r = em_installed(db, a)
    r.send("make_card", [("id", em_t("c1")), ("token", em_t("PLAIN-TOKEN"))])
    let worker = em_failing_worker(
      r,
      outbox=Some(r.outbox),
      triggers=Some(r.triggers),
      external_processes=Some(r.processes),
    )
    let report = worker.tick_once(now_ms=Some(2000L))
    wrong.unless(report.outbox_failed == 1, "the tick: " + em_dbg(report))
    let errors = r.rows("_Outbox_", ["last_error"])
    wrong.unless(
      errors.length() == 1 &&
      errors[0].contains("ApplicationError") &&
      !errors[0].contains("the service said") &&
      !errors[0].contains("PLAIN-TOKEN"),
      "last_error: " + em_dbg(errors),
    )
  })
}

///|
async test "engine schema: an engine refused by a controller scrubs no error text either" {
  let a = em_card_schema(true)
  let b = em_card_schema(false)
  em_both(async fn(db, wrong) {
    let r = em_installed(db, a)
    r.send("make_card", [("id", em_t("c1")), ("token", em_t("PLAIN-TOKEN"))])
    let refused = em_rig(db, a, outbox=b)
    let claimed = refused.outbox.claim_outbox_batch(db, "w", now_ms=Some(2000L))
    guard claimed is [entry] else { fail("claimed " + em_dbg(claimed)) }
    // Whose entry it is does not show, so attaching the engine to a controller
    // of its own schema afterwards does not lift the refusal.
    for since in [false, true] {
      if since {
        refused.outbox.attach(
          @runtime.Controller::new(b, db, @kernel.Cap::mint()),
        )
      }
      let name = "fail_outbox, attached to its own since=\{since}"
      wrong.refused(name, ["OutboxEngine"], async fn() {
        let _ = refused.outbox.fail_outbox(
          db,
          entry.id,
          "w",
          Failure::Failure("the service said PLAIN-TOKEN"),
          now_ms=Some(2000L),
        )
      })
      wrong.rows(r, "_Outbox_", ["attempts", "last_error"], ["0 -"])
    }
    // The engine of the controller's schema takes it from there.
    let _ = r.outbox.fail_outbox(
      db,
      entry.id,
      "w",
      Failure::Failure("the service said PLAIN-TOKEN"),
      now_ms=Some(2000L),
    )
    let errors = r.rows("_Outbox_", ["last_error"])
    wrong.unless(
      errors.length() == 1 && !errors[0].contains("PLAIN-TOKEN"),
      "last_error: " + em_dbg(errors),
    )
  })
}

///|
async test "engine schema: the methods that take a controller refuse another schema" {
  let all = EmWrong::new()
  let a = em_all_ports("own")
  let b = em_all_ports("other")
  let clock = @runtime.ManualClock::new(initial_ms=1000L)
  // Also where the engine goes with another controller it was attached to.
  for attached in [false, true] {
    all.both(", attached=\{attached}", async fn(db, wrong) {
      let r = em_installed(db, a)
      r.send("make_job", em_queued_job)
      let elsewhere = @runtime.Controller::new(
        b,
        db,
        @kernel.Cap::mint(),
        clock~,
      )
      let triggers = @async_computations.ScheduledTriggerEngine::new(b, clock~)
      let processes = @async_computations.ExternalProcessEngine::new(b, clock~)
      if attached {
        triggers.attach(elsewhere)
        processes.attach(elsewhere)
      }
      wrong.refused("drain", ["ScheduledTriggerEngine"], async fn() {
        let _ = triggers.drain_due_triggers(r.ctrl, now_ms=Some(9500L))
      })
      wrong.rows(r, "_ScheduledTrigger_", ["status", "attempts"], [
        "pending 0", "pending 0",
      ])
      wrong.refused("settle", ["ExternalProcessEngine"], async fn() {
        let _ = processes.settle_external_process(
          r.ctrl,
          "proc",
          "j1",
          1L,
          @async_computations.ExternalProcessOutcome::Completed(
            Map([("url", Json::string("done"))]),
          ),
        )
      })
      wrong.rows(r, "Job", ["id", "result"], ["j1 -"])
    })
  }
  all.none()
}

///|
/// `both` with a second database of the same kind.
async fn EmWrong::two_databases(
  self : EmWrong,
  label : String,
  body : async (&@driver.DatabaseDriver, &@driver.DatabaseDriver, EmWrong) -> Unit,
) -> Unit {
  self.both(label, async fn(db, wrong) {
    if db.dialect() == @driver.Dialect::Sqlite {
      let second = @driver.SqliteDriver::open_memory()
      body(db, second, wrong)
      @driver.DatabaseDriver::close(second)
    } else {
      @driver.with_isolated_pg_db("engine_schema_two", async fn(second) {
        body(db, second, wrong)
      })
    }
  })
}

///|
/// `engines` attached to a second controller, of schema `schema`.
fn EmRig::also_on(
  self : EmRig,
  db : &@driver.DatabaseDriver,
  schema : @core.Schema,
) -> EmRig raise {
  let clock = @runtime.ManualClock::new(initial_ms=1000L)
  let ctrl = @runtime.Controller::new(schema, db, @kernel.Cap::mint(), clock~)
  self.outbox.attach(ctrl)
  self.triggers.attach(ctrl)
  self.processes.attach(ctrl)
  em_actions(ctrl)
  { ..self, db, ctrl, }
}

///|
async test "engine schema: engines attached to two controllers work for the one of their schema" {
  let all = EmWrong::new()
  let a = em_all_ports("own")
  let b = em_all_ports("other")
  // Both of the engines' schema.
  all.two_databases(", one schema", async fn(db1, db2, wrong) {
    let r1 = em_rig(db1, a)
    let r2 = r1.also_on(db2, a)
    for r in [r1, r2] {
      r.ctrl.setup()
      r.send("make_job", em_queued_job)
      wrong.all_written("own", r)
    }
  })
  // One of another schema, attached second or first.
  for other_first in [false, true] {
    all.two_databases(", other first=\{other_first}", async fn(
      db1,
      db2,
      wrong,
    ) {
      let _ = em_installed(db2, b)
      let engines = em_rig(db1, a)
      let (own, other) = if other_first {
        let other = engines.also_on(db2, b)
        (engines.also_on(db1, a), other)
      } else {
        (engines, engines.also_on(db2, b))
      }
      own.ctrl.setup()
      let other = other.joins()
      for _ in [1, 2] {
        wrong.refused("the other controller", ["Engine"], async fn() {
          other.send("make_job", em_queued_job)
        })
      }
      wrong.nothing_written("the other database", other)
      own.send("make_job", em_queued_job)
      wrong.all_written("own", own)
      // The worker of the right controller goes on with the same engines,
      // also where a handler fails.
      let worker = @async_computations.ManagedWorker::new(
        own.ctrl,
        outbox=Some(own.outbox),
        triggers=Some(own.triggers),
        external_processes=Some(own.processes),
      )
      worker.register_outbox_handler("own.topic", _entry => fail("not now"))
      worker.ignore_topic("proc.topic")
      let report = worker.poll_outbox_once(now_ms=Some(2000L))
      wrong.unless(report.outbox_failed == 1, "the worker: " + em_dbg(report))
    })
  }
  all.none()
}

///|
/// Without `attach` an engine is one object for all its controllers, and cannot
/// tell them apart: once one of them has another schema, it is refused on all.
async test "engine schema: an engine registered on two controllers is refused on both" {
  let all = EmWrong::new()
  let a = em_all_ports("own")
  let b = em_all_ports("other")
  let clock = @runtime.ManualClock::new(initial_ms=1000L)
  for engine in em_engines {
    all.two_databases("", async fn(db1, db2, wrong) {
      let _ = em_installed(db1, a)
      let _ = em_installed(db2, b)
      let hook = em_hook(engine, a, clock)
      let on = fn(
        db : &@driver.DatabaseDriver,
        s : @core.Schema,
      ) -> EmRig raise {
        let ctrl = @runtime.Controller::new(s, db, @kernel.Cap::mint(), clock~)
        ctrl.register_hook(hook)
        em_actions(ctrl)
        { ..em_rig(db, s), ctrl, }
      }
      let own = on(db1, a)
      own.ctrl.setup()
      own.send("make_job", em_queued_job)
      wrong.rows(own, "Job", ["id"], ["j1"])
      // Never set up, so only what a commit brings with it can tell.
      let other = on(db2, b).joins()
      wrong.refused("the other controller, \{engine}", [engine], async fn() {
        other.send("make_job", em_queued_job)
      })
      wrong.nothing_written(engine, other)
      wrong.refused("the first from then on, \{engine}", [engine], async fn() {
        own.send("make_job", [("id", em_t("j2"))])
      })
      wrong.rows(own, "Job", ["id"], ["j1"])
    })
  }
  all.none()
}

///|
/// `fail_outbox` gets a driver and no controller. Which of the entry's columns
/// are secret is in the engine's schema, so an engine nobody has compared with
/// a controller is refused before it touches the entry: the claim stands, and
/// whoever holds it can report the failure once the engine is attached.
async test "engine schema: an engine that was never attached stores no error text" {
  let a = em_card_schema(true)
  let b = em_card_schema(false)
  em_both(async fn(db, wrong) {
    let r = em_installed(db, a)
    r.send("make_card", [("id", em_t("c1")), ("token", em_t("PLAIN-TOKEN"))])
    let columns = [
      "status", "attempts", "lease_owner", "lease_expires_at_ms", "available_at_ms",
      "last_error",
    ]
    let other = @async_computations.OutboxEngine::new(b)
    let own = @async_computations.OutboxEngine::new(a)
    guard own.claim_outbox_batch(db, "w", now_ms=Some(2000L)) is [entry] else {
      fail("nothing claimed")
    }
    let claimed = r.rows("_Outbox_", columns)
    let report = async fn(engine : @async_computations.OutboxEngine) {
      engine.fail_outbox(
        db,
        entry.id,
        "w",
        Failure::Failure("the service said PLAIN-TOKEN"),
        now_ms=Some(3000L),
      )
    }
    for pair in [("of another schema", other), ("of the right one", own)] {
      wrong.refused(pair.0, ["OutboxEngine", "attach"], async fn() {
        let _ = report(pair.1)
      })
      wrong.rows(r, "_Outbox_", columns, claimed)
    }
    // The same holder, with the same claim.
    own.attach(@runtime.Controller::new(a, db, @kernel.Cap::mint()))
    let told = report(own)
    wrong.unless(told is ScheduledRetry(..), "attached: " + em_dbg(told))
    let errors = r.rows("_Outbox_", ["last_error"])
    wrong.unless(
      errors.length() == 1 &&
      errors[0].contains("ApplicationError") &&
      !errors[0].contains("the service said") &&
      !errors[0].contains("PLAIN-TOKEN"),
      "last_error: " + em_dbg(errors),
    )
  })
}

///|
async test "engine schema: a computation's timer is not stored by an engine of another schema" {
  let timed = fn(due_name : String) -> @core.Schema raise {
    @core.Schema::compile([
      @core.SchemaModule::new(
        "em_timer",
        entities=[
          @core.Entity::new("Clock", properties=[
            @core.Property::string("p", nullable=true),
            @core.Property::int("due_at"),
          ]),
        ],
        computation_bindings=[
          @core.ComputationBinding::new(
            id=Some("timed"),
            target=@core.BindingTarget::Property(record="Clock", property="p"),
            spec=@core.ComputationSpec::Custom(
              @core.CustomComputationSpec::new(name="timed"),
            ),
          ),
        ],
        scheduled_triggers=[
          @core.ScheduledTriggerSpec::new(
            name=due_name,
            host_entity="Clock",
            due_at_property="due_at",
          ),
        ],
      ),
    ])
  }
  let a = timed("own")
  let b = timed("other")
  em_both(async fn(db, wrong) {
    let _ = em_installed(db, em_schema())
    let storage = @storage.ERStorage::new(a, db.dialect())
    let ask = async fn(engine : @async_computations.ScheduledTriggerEngine) {
      @driver.with_transaction(@kernel.Cap::mint(), db, async fn(tx) {
        let ctx = @runtime.ComputationContext::new(
          @kernel.Cap::mint(),
          storage~,
          tx~,
          now_ms=100L,
          active_owner=Some(
            @runtime.ComputationOwner::of_binding(a.resolved_bindings()[0]),
          ),
        )
        @runtime.RuntimeHook::on_schedule_timer(
          engine,
          tx,
          ctx,
          @runtime.TimerScheduleRequest::new(
            computation_id="timed",
            trigger_key=@storage.ComputationTimer::{
              computation_id: "timed",
              name: None,
              host_id: Some("h"),
            }.key(),
            record_name="Clock",
            record_id="h",
            due_at_ms=1000L,
          ),
        )
      })
    }
    let r = em_rig(db, em_schema())
    let never = @async_computations.ScheduledTriggerEngine::new(a)
    wrong.refused("never compared", ["ScheduledTriggerEngine"], async fn() {
      ask(never)
    })
    // Compared, with a controller of its own schema and not of this one.
    let elsewhere = @async_computations.ScheduledTriggerEngine::new(b)
    elsewhere.attach(@runtime.Controller::new(b, db, @kernel.Cap::mint()))
    wrong.refused("of another schema", ["ScheduledTriggerEngine"], async fn() {
      ask(elsewhere)
    })
    wrong.rows(r, "_ScheduledTrigger_", ["trigger_key"], [])
    let own = @async_computations.ScheduledTriggerEngine::new(a)
    own.attach(@runtime.Controller::new(a, db, @kernel.Cap::mint()))
    ask(own)
    wrong.unless(
      r.rows("_ScheduledTrigger_", ["id"]).length() == 1,
      "the right engine stored no timer",
    )
  })
}
