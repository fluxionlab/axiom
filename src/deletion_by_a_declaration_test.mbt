/// A declaration that owns `_isDeleted_` and gives it the value `true` deletes the row. A
/// computation that returned the value always did, and so does a rebuild by the migration. A
/// state machine did when a row was made with it, but its transitions, the patches of a
/// scheduled trigger and those of an external process only wrote the column and left the row
/// (docs/escaped-defects).
///
/// `Kept` counts the rows, so a deletion is also seen by the computations that follow the record.

///|
fn dbd_text(value : String) -> @axiom.SqlValue {
  @axiom.SqlValue::Text(value)
}

///|
fn dbd_deleted(value : Bool) -> @axiom.FieldPatchSpec {
  @axiom.FieldPatchSpec::new(
    property="_isDeleted_",
    expr=@axiom.FieldPatchExpr::literal(Json::boolean(value)),
  )
}

///|
fn dbd_on(name : String) -> @axiom.BoolExp? {
  Some(
    @axiom.BoolExp::atom(
      "interaction_name",
      @axiom.MatchOp::eq(Json::string(name)),
    ),
  )
}

///|
fn dbd_columns() -> Array[@axiom.Property] {
  [
    @axiom.Property::string("status", nullable=true),
    @axiom.Property::string("asked", nullable=true),
    @axiom.Property::timestamp("due", nullable=true),
    @axiom.Property::int("fence", nullable=true),
    @axiom.Property::boolean("_isDeleted_", nullable=true),
  ]
}

///|
/// Goes from `open` to `gone`, which gives `_isDeleted_`, or to `kept`, which gives it `false`.
fn dbd_machine() -> @axiom.ComputationSpec {
  let to = fn(next : String, on : String, deleted : Bool) {
    @axiom.RecordStateTransferSpec::new(
      current="open",
      next~,
      trigger_record=@axiom.interaction_event_entity_name,
      target_id_path="payload.id",
      trigger_match=dbd_on(on),
      patch_fields=[dbd_deleted(deleted)],
    )
  }
  RecordStateMachine(
    @axiom.RecordStateMachineSpec::new(
      state_property="status",
      states=["open", "gone", "kept"].map(name => {
        @axiom.StateNodeSpec::new(name)
      }),
      initial_state="open",
      owned_properties=["_isDeleted_"],
      transfers=[to("gone", "End", true), to("kept", "Keep", false)],
    ),
  )
}

///|
/// The state itself is `_isDeleted_`.
fn dbd_state_machine() -> @axiom.ComputationSpec {
  RecordStateMachine(
    @axiom.RecordStateMachineSpec::new(
      state_property="_isDeleted_",
      states=[
        @axiom.StateNodeSpec::new("live", compute_value_name=Some("live")),
        @axiom.StateNodeSpec::new("gone", compute_value_name=Some("gone")),
      ],
      initial_state="live",
      transfers=[
        @axiom.RecordStateTransferSpec::new(
          current="live",
          next="gone",
          trigger_record=@axiom.interaction_event_entity_name,
          target_id_path="payload.id",
          trigger_match=dbd_on("End"),
        ),
      ],
    ),
  )
}

///|
/// The entities whose rows a declaration deletes: `Patched` and `Stated` by a state machine,
/// `Timed` by a trigger, `Told` by one that also calls an interaction, the others by a process at the step they are named after.
let dbd_hosts : Array[String] = [
  "Patched", "Stated", "Timed", "Told", "Started", "Completed", "Failed", "Cancelled",
  "Expired",
]

///|
fn dbd_schema() -> @axiom.Schema raise {
  let process = fn(host : String) {
    let when = fn(step : String) {
      if step == host {
        [dbd_deleted(true)]
      } else {
        []
      }
    }
    @axiom.ExternalProcessSpec::new(
      name="process_\{host}",
      host_entity=host,
      attempt_fence_property="fence",
      outbox_topic="topic",
      trigger_match=Some(
        @axiom.BoolExp::atom("asked", @axiom.MatchOp::eq(Json::string("yes"))),
      ),
      timeout_ms=Some(1000L),
      on_started=when("Started"),
      on_completed=when("Completed"),
      on_failed=when("Failed"),
      on_cancelled=when("Cancelled"),
      on_expired=when("Expired"),
    )
  }
  let action = fn(name : String) {
    @axiom.Interaction::public(
      name~,
      action=@axiom.Action::new("act", kind=@axiom.ActionKind::Custom("act")),
    )
  }
  let owned : ReadOnlyArray[String] = ["status", "_isDeleted_"]
  @axiom.Schema::compile([
    @axiom.SchemaModule::new(
      "deletions",
      entities=[
        ..dbd_hosts.map(name => {
          @axiom.Entity::new(name, properties=dbd_columns())
        }),
        @axiom.Entity::new("End1"),
        @axiom.Entity::new("End2"),
        @axiom.Entity::new("Heard", properties=[@axiom.Property::string("of")]),
      ],
      relations=[
        @axiom.Relation::new(
          name=Some("Link"),
          source="End1",
          source_property="twos",
          target="End2",
          target_property="ones",
          cardinality=@axiom.Cardinality::ManyToMany,
          properties=dbd_columns(),
        ),
      ],
      interactions=["Make", "End", "Keep", "Hear"].map(action),
      dictionaries=[..dbd_hosts, "Link"].map(name => {
        @axiom.RealDictionary::new("rows_\{name}", @axiom.ScalarType::Int)
      }),
      computation_bindings=[
        ..[..dbd_hosts, "Link"].map(name => {
          @axiom.ComputationBinding::new(
            target=Global("rows_\{name}"),
            spec=Count(@axiom.CountSpec::new(record_name=name)),
          )
        }),
        @axiom.ComputationBinding::new(
          target=Properties(record="Patched", properties=owned),
          spec=dbd_machine(),
        ),
        @axiom.ComputationBinding::new(
          target=Properties(record="Link", properties=owned),
          spec=dbd_machine(),
        ),
        @axiom.ComputationBinding::new(
          target=Property(record="Stated", property="_isDeleted_"),
          spec=dbd_state_machine(),
        ),
      ],
      scheduled_triggers=[
        @axiom.ScheduledTriggerSpec::new(
          name="end_of_timed",
          host_entity="Timed",
          due_at_property="due",
          on_due_patches=[dbd_deleted(true)],
        ),
        @axiom.ScheduledTriggerSpec::new(
          name="end_of_told",
          host_entity="Told",
          due_at_property="due",
          on_due_patches=[dbd_deleted(true)],
          target_interaction=Some("Hear"),
        ),
      ],
      external_processes=[
        "Started", "Completed", "Failed", "Cancelled", "Expired",
      ].map(process),
    ),
  ])
}

///|
priv struct DbdApp {
  rt : @axiom.ManagedRuntime
  clock : @axiom.ManualClock
  wrong : Array[String]
}

///|
async fn DbdApp::rows(self : DbdApp, record : String) -> Array[String] {
  let rows = if record == "Link" {
    self.rt.find_relations("Link")
  } else {
    self.rt.find_records(record)
  }
  let ids = rows.map(r => r.id().unwrap_or("?"))
  ids.sort()
  ids
}

///|
/// Notes what is wrong unless the rows of the record are `ids` and their count says the same.
async fn DbdApp::has(
  self : DbdApp,
  label : String,
  record : String,
  ids : Array[String],
) -> Unit {
  let rows = self.rows(record)
  if rows != ids {
    self.wrong.push("\{record}, \{label}: rows \{rows.join(" ")}")
  }
  let count = self.rt.get_global_value("rows_\{record}")
  if count != Some(Int(ids.length().to_int64())) {
    self.wrong.push("\{record}, \{label}: count \{@debug.to_string(count)}")
  }
}

///|
fn DbdApp::done(self : DbdApp) -> Unit raise {
  assert_true(self.wrong.is_empty(), msg="\n" + self.wrong.join("\n"))
}

///|
async fn DbdApp::send(self : DbdApp, name : String, id : String) -> Unit {
  let _ = self.rt.dispatch(
    name,
    @axiom.InteractionContext::new(payload=Map([("id", dbd_text(id))])),
  )
}

///|
/// A runtime with the rows `<host>1` and `<host>2` of every host and two links.
async fn dbd_app(driver : &@axiom.DatabaseDriver) -> DbdApp {
  let clock = @axiom.ManualClock::new(initial_ms=1_000L)
  let callbacks = @axiom.ComputationCallbacks::new()
  callbacks.register_state_value("live", (_, _) => @axiom.SqlValue::Bool(false))
  callbacks.register_state_value("gone", (_, _) => @axiom.SqlValue::Bool(true))
  let rt = @axiom.new_managed_controller(
    dbd_schema(),
    driver,
    clock~,
    callbacks=Some(callbacks),
  )
  rt.controller.register_action("Make", async fn(w, _) {
    for host in dbd_hosts {
      for n in ["1", "2"] {
        let row = Map([("id", dbd_text(host + n))])
        match host {
          "Timed" | "Told" =>
            row["due"] = @axiom.SqlValue::Int(
              if n == "1" {
                2_000L
              } else {
                900_000L
              },
            )
          "Patched" | "Stated" => ()
          _ => row["asked"] = dbd_text(if n == "1" { "yes" } else { "no" })
        }
        let _ = w.create_fact(host, row)
      }
    }
    for n in ["1", "2"] {
      let _ = w.create_fact("End1", Map([("id", dbd_text("a" + n))]))
      let _ = w.create_fact("End2", Map([("id", dbd_text("b" + n))]))
      let _ = w.create_relation("Link", "a" + n, "b" + n)
    }
  })
  for name in ["End", "Keep"] {
    rt.controller.register_action(name, fn(_, _) { () })
  }
  rt.controller.register_action("Hear", async fn(w, ctx) {
    let of = ctx.payload.get("record_id").unwrap_or(Null)
    let _ = w.create_fact("Heard", Map([("of", of)]))
  })
  rt.setup()
  let _ = rt.dispatch("Make", @axiom.InteractionContext::new())
  { rt, clock, wrong: [], }
}

///|
async fn dbd_machines(driver : &@axiom.DatabaseDriver) -> Unit {
  let app = dbd_app(driver)
  let links = app.rows("Link")
  assert_eq(links.length(), 2)
  for host in ["Patched", "Stated"] {
    app.has("made", host, [host + "1", host + "2"])
    app.send("End", host + "1")
    app.has("ended", host, [host + "2"])
  }
  app.send("Keep", "Patched2")
  app.has("kept", "Patched", ["Patched2"])
  app.send("End", links[0])
  app.has("ended", "Link", [links[1]])
  app.send("Keep", links[1])
  app.has("kept", "Link", [links[1]])
  app.done()
}

///|
async fn dbd_ports(driver : &@axiom.DatabaseDriver) -> Unit {
  let app = dbd_app(driver)
  let settle = async fn(
    host : String,
    outcome : @axiom.ExternalProcessOutcome,
  ) {
    app.has("made", host, [host + "1", host + "2"])
    let out = app.rt.settle_external_process(
      "process_\{host}",
      host + "1",
      1L,
      outcome,
    )
    assert_true(
      out is @axiom.SettleOutcome::Applied(..),
      msg="\{host}: \{@debug.to_string(out)}",
    )
    app.has("settled", host, [host + "2"])
  }
  settle("Started", Started)
  settle("Completed", Completed(Map([])))
  settle("Failed", Failed(Map([])))
  settle("Cancelled", Cancelled)
  for host in ["Timed", "Told", "Expired"] {
    app.has("made", host, [host + "1", host + "2"])
  }
  app.clock.set(10_000L)
  let _ = app.rt.drain_due_triggers(now_ms=Some(10_000L))
  for host in ["Timed", "Told", "Expired"] {
    app.has("due", host, [host + "2"])
  }
  let heard = app.rt.find_records("Heard").map(r => r.get("of"))
  if heard != [Some(dbd_text("Told1"))] {
    app.wrong.push("Told, due: heard \{@debug.to_string(heard)}")
  }
  app.done()
}

///|
async fn dbd_on_sqlite(body : async (&@axiom.DatabaseDriver) -> Unit) -> Unit {
  let driver : &@axiom.DatabaseDriver = @axiom.SqliteDriver::open_memory()
  body(driver)
  driver.close()
}

///|
async fn dbd_on_pg(
  label : String,
  body : async (&@axiom.DatabaseDriver) -> Unit,
) -> Unit {
  let _ : Unit = @driver.with_isolated_pg_db(label, async fn(pg) { body(pg) })
}

///|
async test "a transition that gives _isDeleted_ deletes the row (sqlite)" {
  dbd_on_sqlite(dbd_machines)
}

///|
async test "a transition that gives _isDeleted_ deletes the row (pg)" {
  dbd_on_pg("dbd_machines", dbd_machines)
}

///|
async test "a trigger and a process that give _isDeleted_ delete the row (sqlite)" {
  dbd_on_sqlite(dbd_ports)
}

///|
async test "a trigger and a process that give _isDeleted_ delete the row (pg)" {
  dbd_on_pg("dbd_ports", dbd_ports)
}
