// An asynchronous computation is queued by its definition, in the transaction of the write it
// follows. So every program that writes attaches the definitions of all of them; the program that
// takes the tasks and does them is another matter, and is the only one that needs keys.
//
// Every scenario runs on SQLite and on PostgreSQL.

///|
/// The three kinds that can be asynchronous, by what they compute.
let adne_targets : Array[String] = ["Item.note", "Item.title", "Card"]

///|
fn adne_schema() -> @axiom.Schema raise {
  let asynchronous = Some(@axiom.AsyncConfig::new())
  @axiom.Schema::compile([
    @axiom.SchemaModule::new(
      "adn",
      entities=[
        @axiom.Entity::new("Item", properties=[
          @axiom.Property::string("name"),
          @axiom.Property::timestamp("due", nullable=true),
          @axiom.Property::string("note", nullable=true),
          @axiom.Property::string("title", nullable=true),
        ]),
        @axiom.Entity::new("Card", properties=[@axiom.Property::string("name")]),
        @axiom.Entity::new("Ring", properties=[@axiom.Property::string("name")]),
      ],
      interactions=["Make", "Rename"].map(name => {
        @axiom.Interaction::public(
          name~,
          action=@axiom.Action::new(
            "act",
            kind=@axiom.ActionKind::Custom("act"),
          ),
        )
      }),
      event_sources=[@axiom.EventSource::new("rang", "Ring")],
      scheduled_triggers=[
        @axiom.ScheduledTriggerSpec::new(
          name="later",
          host_entity="Item",
          due_at_property="due",
          target_interaction=Some("Rename"),
        ),
      ],
      computation_bindings=[
        @axiom.ComputationBinding::new(
          id=Some("the_note"),
          target=Property(record="Item", property="note"),
          spec=Custom(
            @axiom.CustomComputationSpec::new(
              name="note_of",
              async_config=asynchronous,
            ),
          ),
        ),
        @axiom.ComputationBinding::new(
          id=Some("the_title"),
          target=Property(record="Item", property="title"),
          spec=Transform(
            @axiom.TransformSpec::new(
              track=DataTrack(record_name="Item", attribute_query=["name"]),
              callback_name="title_of",
              async_config=asynchronous,
            ),
          ),
        ),
        @axiom.ComputationBinding::new(
          id=Some("the_cards"),
          target=Entity("Card"),
          spec=KeyedProjection(
            @axiom.KeyedProjectionSpec::new(
              sources=[
                @axiom.KeyedProjectionSourceSpec::new(
                  alias_name="item",
                  record_name="Item",
                  attribute_query=["name"],
                ),
              ],
              key_properties=["name"],
              callback_name="cards_of",
              async_config=asynchronous,
            ),
          ),
        ),
      ],
    ),
  ])
}

///|
fn adne_text(value : String) -> @axiom.SqlValue {
  @axiom.SqlValue::Text(value)
}

///|
priv struct AdneProgram {
  rt : @axiom.ManagedRuntime
  tasks : @axiom.AsyncComputationEngine
  /// Actions run, definitions asked, results taken.
  mut ran : Int32
}

///|
/// A program with the definitions of `defined`, and no worker. With `callbacks` it has what the
/// computations would compute by at once, were they not asynchronous.
fn adne_program(
  db : &@axiom.DatabaseDriver,
  defined : Array[String],
  callbacks~ : Bool = false,
) -> AdneProgram raise {
  let registered = @axiom.ComputationCallbacks::new()
  let rt = @axiom.new_managed_controller(
    adne_schema(),
    db,
    clock=@axiom.ManualClock::new(initial_ms=5000L),
    callbacks=Some(registered),
  )
  let tasks = @axiom.AsyncComputationEngine::new()
  let program : AdneProgram = { rt, tasks, ran: 0, }
  if callbacks {
    registered.register_custom_handlers(
      "note_of",
      @axiom.CustomComputationHandlers::new(
        compute_full=Some((_c, _h, _d) => {
          program.ran += 1
          Value(adne_text("at once"))
        }),
      ),
    )
    registered.register_transform_property("title_of", (_c, _r) => {
      program.ran += 1
      Some(adne_text("at once"))
    })
    registered.register_keyed_projection("cards_of", (_c, _a, _r, _d) => {
      program.ran += 1
      []
    })
  }
  for target in defined {
    program.give(target)
  }
  if !defined.is_empty() {
    tasks.attach(rt.controller)
  }
  rt.controller.register_action("Make", async fn(w, _) {
    program.ran += 1
    let _ = w.create_fact(
      "Item",
      Map([
        ("id", adne_text("i1")),
        ("name", adne_text("a")),
        ("due", @axiom.SqlValue::Int(2000L)),
      ]),
    )
  })
  rt.controller.register_action("Rename", async fn(w, _) {
    program.ran += 1
    let _ = w.update_fact(
      "Item",
      @axiom.MatchExp::All,
      Map([("name", adne_text("b"))]),
    )
  })
  program
}

///|
fn AdneProgram::give(self : AdneProgram, target : String) -> Unit raise {
  let at : @axiom.ComputationTarget = match target {
    "Item.note" => Property(entity="Item", property="note")
    "Item.title" => Property(entity="Item", property="title")
    _ => Entity("Card")
  }
  self.tasks.register(
    @axiom.AsyncComputationDef::new(
      target,
      at,
      data_dep_sources=["Item"],
      watched_properties=Map([("Item", ["name"])]),
      compute=(_ctx, _host) => {
        self.ran += 1
        Async(args=Json::null(), freshness_key=None)
      },
      async_return=(_ctx, _result, _args) => {
        self.ran += 1
        NoOp
      },
    ),
  )
}

///|
/// The rows of everything a refused program could have come to.
async fn adne_state(db : &@axiom.DatabaseDriver) -> String {
  let out : Array[String] = []
  for
    sql in [
      "SELECT id, name, note, title FROM \"Item\"", "SELECT id FROM \"Card\"", "SELECT id FROM \"Ring\"",
      "SELECT interaction_name FROM \"_InteractionEvent_\"", "SELECT status, attempts, lease_owner, lease_expires_at_ms, due_at_ms, last_error FROM \"_ScheduledTrigger_\"",
    ] {
    out.push(db.query(sql, []).map(r => @debug.to_string(r.values)).join("\n"))
  }
  out.join("\n")
}

///|
/// Every way to write, by the name an error gives it.
fn adne_entries() -> Array[(String, async (AdneProgram) -> Unit)] {
  [
    (
      "dispatch",
      async fn(p) {
        let _ = p.rt.dispatch("Rename", @axiom.InteractionContext::new())
      },
    ),
    (
      "dispatch_event_source",
      async fn(p) {
        let _ = p.rt.controller.dispatch_event_source(
          "rang",
          @axiom.InteractionContext::new(
            payload=Map([("name", adne_text("r"))]),
          ),
        )
      },
    ),
    (
      "drain_due_triggers",
      async fn(p) { let _ = @axiom.drain_due_triggers(p.rt.controller) },
    ),
    (
      "ManagedWorker::tick_once",
      async fn(p) { let _ = p.rt.new_worker().tick_once() },
    ),
    (
      "recompute_time_dependent",
      async fn(p) { let _ = p.rt.controller.recompute_time_dependent() },
    ),
    ("setup", async fn(p) { p.rt.setup() }),
  ]
}

///|
async test "async definitions: a program without them writes nothing, and is told which and how" {
  css_on_both("adne_missing", async fn(db) {
    let app = adne_program(db, adne_targets)
    app.rt.setup()
    let _ = app.rt.dispatch("Make", @axiom.InteractionContext::new())
    let before = adne_state(db)
    for entry in adne_entries() {
      let (name, act) = entry
      for lacking in [..adne_targets.map(target => [target]), adne_targets] {
        for callbacks in [false, true] {
          let program = adne_program(
            db,
            adne_targets.filter(target => !lacking.contains(target)),
            callbacks~,
          )
          let said = hn_said_later(() => act(program))
          let what = "\{name}, callbacks=\{callbacks}"
          hn_names(what, said, [name, ..lacking])
          assert_true(
            said.contains("AsyncComputationEngine::attach"),
            msg="\{what}: \{said}",
          )
          for target in adne_targets {
            if !lacking.contains(target) && said.contains("\"\{target}\"") {
              fail("\{what}: '\{target}' is defined, but named in: \{said}")
            }
          }
          assert_eq(program.ran, 0)
          assert_eq(adne_state(db), before)
        }
      }
    }
    // Who only reads needs none.
    assert_eq(adne_program(db, []).rt.find_records("Item").length(), 1)
  })
}

///|
async test "async definitions: a program that has them queues the tasks, and does none" {
  css_on_both("adne_queued", async fn(db) {
    let program = adne_program(db, adne_targets)
    program.rt.setup()
    let _ = program.rt.dispatch("Make", @axiom.InteractionContext::new())
    let _ = @axiom.drain_due_triggers(program.rt.controller)
    for target in adne_targets {
      let tasks = program.tasks.list_tasks(db, target)
      assert_true(tasks.length() > 0, msg=target)
      assert_true(tasks.all(task => task.status == Pending), msg=target)
    }
    let item = program.rt.find_records("Item")[0]
    assert_eq(item.get("name"), Some(adne_text("b")))
    assert_eq(item.get("note"), Some(Null))
    assert_eq(item.get("title"), Some(Null))
    assert_eq(program.rt.count("Card"), 0L)
  })
}

///|
/// An application that keeps the tasks itself has no definition: what its computations compute by
/// is then the factory's, and is asked for like that of any other.
async test "async definitions: who keeps the tasks itself is told of the callbacks that are not there" {
  css_on_both("adne_kept", async fn(db) {
    let lacking = adne_program(db, [])
    let _ = tasks_kept(lacking.rt.controller)
    let said = hn_said_later(() => lacking.rt.setup())
    hn_names("setup", said, ["setup", "note_of", "title_of", "cards_of"])
    assert_true(said.contains("ComputationCallback"), msg=said)
    let whole = adne_program(db, [], callbacks=true)
    let _ = tasks_kept(whole.rt.controller)
    whole.rt.setup()
    let _ = whole.rt.dispatch("Make", @axiom.InteractionContext::new())
    assert_eq(whole.rt.count("Item"), 1L)
  })
}
