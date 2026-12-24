// A number that goes through JSON on its way to a column is the same number there: an integer of
// a row in the payload of an interaction, a trigger, an outbox message; a number of a JSON column
// or of an outcome. What a column cannot hold is refused.
//
// Every scenario runs on SQLite and on PostgreSQL.

///|
/// Integers whose shortest text as a `Double` is that of another integer, among others.
let nkj_integers : Array[Int64] = [
  7L, -7L, 9007199254740991L, 9007199254740993L, 72057594037927936L, 1000000000000000000L,
  1152921504606846976L, -1152921504606846976L, 1234567890123456789L, 9223372036854775807L,
  -9223372036854775808L,
]

///|
/// The JSON of a column, as the number `text` or in the way the database writes it.
fn nkj_json(value : @driver.SqlValue?) -> String {
  guard value is Some(Text(text)) else { return @debug.to_string(value) }
  @core.canonical_json_stringify(@core.parse_json(text)) catch {
    _ => text
  }
}

///|
async test "an integer of a row is the same after the payload of a trigger" {
  css_on_both("nkj_trigger", async fn(db) {
    let patch = (property : String) => {
      @core.FieldPatchSpec::new(property~, expr=EventPath("n"))
    }
    let schema = @core.Schema::compile([
      @core.SchemaModule::new(
        "nkj",
        entities=[
          @core.Entity::new("Host", properties=[
            @core.Property::int("due"),
            @core.Property::int("n"),
            @core.Property::int("int", nullable=true),
            @core.Property::string("text", nullable=true),
            @core.Property::json("json", nullable=true),
          ]),
          @core.Entity::new("Note", properties=[
            @core.Property::string("host"),
            @core.Property::int("n"),
          ]),
          @core.Entity::new("Rung", properties=[
            @core.Property::string("record_id", nullable=true),
            @core.Property::int("n", nullable=true),
          ]),
        ],
        interactions=[
          @core.Interaction::internal(
            name="expire",
            action=@core.Action::new("expire"),
          ),
        ],
        event_sources=[
          @core.EventSource::new(
            "rang",
            "Rung",
            persistence=TransactionalAudit(
              capture_result_ids=false,
              retention_ttl_ms=None,
            ),
          ),
        ],
        scheduled_triggers=[
          @core.ScheduledTriggerSpec::new(
            name="patched",
            host_entity="Host",
            due_at_property="due",
            payload_fields=["n"],
            on_due_patches=[patch("int"), patch("text"), patch("json")],
          ),
          @core.ScheduledTriggerSpec::new(
            name="dispatched",
            host_entity="Host",
            due_at_property="due",
            payload_fields=["n"],
            target_interaction=Some("expire"),
            target_event_source=Some("rang"),
          ),
        ],
      ),
    ])
    let clock = @runtime.ManualClock::new(initial_ms=1000L)
    let ctrl = @runtime.Controller::new(
      schema,
      db,
      clock~,
      registry=@computations.builtin_computation_registry(schema),
    )
    let engine = @async_computations.ScheduledTriggerEngine::new(schema, clock~)
    engine.attach(ctrl)
    ctrl.register_action("expire", async fn(writer, ctx) {
      let _ = writer.create_fact(
        "Note",
        Map([
          ("host", ctx.payload.get("record_id").unwrap()),
          ("n", ctx.payload.get("n").unwrap()),
        ]),
      )
    })
    ctrl.setup()
    let writer = ctrl.test_writer(@test_support.TestCap::mint())
    for n in nkj_integers {
      let id = "h\{n}"
      let _ = writer.create_fact(
        "Host",
        Map([("id", css_text(id)), ("due", Int(500L)), ("n", Int(n))]),
      )
      for outcome in engine.drain_due_triggers(ctrl, limit=100) {
        assert_true(outcome is Fired(..))
      }
      let host = ctrl.find_one("Host", Eq("id", css_text(id))).unwrap()
      assert_eq(host.get("int"), Some(Int(n)))
      assert_eq(host.get("text"), Some(css_text(n.to_string())))
      assert_eq(nkj_json(host.get("json")), n.to_string())
      let note = ctrl.find_one("Note", Eq("host", css_text(id))).unwrap()
      assert_eq(note.get("n"), Some(Int(n)))
      let rung = ctrl.find_one("Rung", Eq("record_id", css_text(id))).unwrap()
      assert_eq(rung.get("n"), Some(Int(n)))
    }
  })
}

///|
async test "an integer is the same after the payload of an interaction" {
  css_on_both("nkj_event", async fn(db) {
    let machine = @core.RecordStateMachineSpec::new(
      state_property="status",
      owned_properties=["int", "sum", "difference", "json"],
      states=[@core.StateNodeSpec::new("on")],
      initial_state="on",
      transfers=[
        @core.RecordStateTransferSpec::new(
          current="on",
          next="on",
          trigger_record=@core.interaction_event_entity_name,
          target_id_path="payload.host",
          patch_fields=[
            @core.FieldPatchSpec::new(
              property="int",
              expr=EventPath("payload.n"),
            ),
            @core.FieldPatchSpec::new(
              property="sum",
              expr=AddInt(field="sum", delta_expr=EventPath("payload.n")),
            ),
            @core.FieldPatchSpec::new(
              property="difference",
              expr=SubInt(field="difference", delta_expr=EventPath("payload.n")),
            ),
            @core.FieldPatchSpec::new(
              property="json",
              expr=EventPath("payload.n"),
            ),
          ],
        ),
      ],
    )
    let schema = @core.Schema::compile([
      @core.SchemaModule::new(
        "nkj",
        entities=[
          @core.Entity::new("Host", properties=[
            @core.Property::string("status", nullable=true),
            @core.Property::int("int", nullable=true),
            @core.Property::int("sum", nullable=true),
            @core.Property::int("difference", nullable=true),
            @core.Property::json("json", nullable=true),
          ]),
        ],
        interactions=[
          @core.Interaction::public(name="set", action=@core.Action::new("set")),
        ],
        computation_bindings=[
          @core.ComputationBinding::new(
            id=Some("machine"),
            target=Properties(
              record="Host",
              properties=ReadOnlyArray::from_array(
                machine.all_owned_properties(),
              ),
            ),
            spec=RecordStateMachine(machine),
          ),
        ],
      ),
    ])
    let ctrl = @runtime.Controller::new(
      schema,
      db,
      registry=@computations.builtin_computation_registry(schema),
    )
    ctrl.register_action("set", (_writer, _ctx) => ())
    ctrl.setup()
    let writer = ctrl.test_writer(@test_support.TestCap::mint())
    let given : Array[(@driver.SqlValue, Int64)] = nkj_integers.map(n => {
      (@driver.SqlValue::Int(n), n)
    })
    given.push((Float(1152921504606846976.0), 1152921504606846976L))
    given.push((Float(9007199254740992.0), 9007199254740992L))
    for item in given {
      let (value, n) = item
      let host = writer.create_fact("Host", Map([]))
      let id = host.id().unwrap()
      // 0 - n is no `Int64` for the least of them, and the whole dispatch is refused.
      let fits = n != -9223372036854775808L
      let outcome = css_outcome(async fn() raise Error {
        let _ = ctrl.dispatch(
          "set",
          @runtime.InteractionContext::new(
            payload=Map([("host", css_text(id)), ("n", value)]),
          ),
        )
      })
      assert_eq((n, outcome == "accepted"), (n, fits))
      if !fits {
        continue
      }
      let row = ctrl.find_one("Host", Eq("id", css_text(id))).unwrap()
      assert_eq(row.get("int"), Some(Int(n)))
      assert_eq(row.get("sum"), Some(Int(n)))
      assert_eq(row.get("difference"), Some(Int(-n)))
      assert_eq(nkj_json(row.get("json")), n.to_string())
    }
  })
}

///|
/// Numbers, with what a column of text or JSON holds of them.
let nkj_written : Array[(String, String)] = [
  ("7.0", "7"),
  ("1.50", "1.5"),
  ("9007199254740993", "9007199254740993"),
  ("9007199254740992.5", "9007199254740992.5"),
  ("12345678901234567890123", "12345678901234567890123"),
  ("1152921504606846976", "1152921504606846976"),
  ("1e400", "1e400"),
]

///|
/// Runs one patch that reads `n` of `given`, a number of JSON, on each of the three ways a patch
/// is evaluated, into a column of `kind`; tells for each what the column holds after it, `None`
/// for a patch that was refused. `patch` is given the expression that reads the number.
async fn nkj_three_ways(
  db : &@driver.DatabaseDriver,
  kind : (String) -> @core.Property,
  patch : (@core.FieldPatchExpr) -> @core.FieldPatchExpr,
  given : Array[String],
) -> Array[Array[@driver.SqlValue?]] raise Error {
  let one = (path : String) => {
    [@core.FieldPatchSpec::new(property="made", expr=patch(EventPath(path)))]
  }
  let machine = @core.RecordStateMachineSpec::new(
    state_property="state",
    owned_properties=["made"],
    states=[@core.StateNodeSpec::new("open"), @core.StateNodeSpec::new("done")],
    initial_state="open",
    transfers=[
      @core.RecordStateTransferSpec::new(
        current="open",
        next="done",
        trigger_record="Go",
        target_id_path="host",
        patch_fields=one("data.n"),
      ),
    ],
  )
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "nkj",
      entities=[
        @core.Entity::new("Machine", properties=[
          @core.Property::string("state"),
          kind("made"),
        ]),
        @core.Entity::new("Go", properties=[
          @core.Property::string("host"),
          @core.Property::json("data"),
        ]),
        @core.Entity::new("Due", properties=[
          @core.Property::int("due"),
          @core.Property::json("data"),
          kind("made"),
        ]),
        @core.Entity::new("Process", properties=[
          @core.Property::string("status"),
          @core.Property::int("fence", nullable=true),
          kind("made"),
        ]),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("machine"),
          target=Properties(record="Machine", properties=["state", "made"]),
          spec=RecordStateMachine(machine),
        ),
      ],
      scheduled_triggers=[
        @core.ScheduledTriggerSpec::new(
          name="due",
          host_entity="Due",
          due_at_property="due",
          payload_fields=["data"],
          on_due_patches=one("data.n"),
        ),
      ],
      external_processes=[
        @core.ExternalProcessSpec::new(
          name="process",
          host_entity="Process",
          attempt_fence_property="fence",
          outbox_topic="process",
          trigger_match=Some(
            @core.BoolExp::atom(
              "status",
              @core.MatchOp::eq(Json::string("queued")),
            ),
          ),
          on_completed=[
            @core.FieldPatchSpec::new(
              property="made",
              expr=patch(OutcomePath("n")),
            ),
          ],
        ),
      ],
    ),
  ])
  let clock = @runtime.ManualClock::new(initial_ms=1000L)
  let ctrl = @runtime.Controller::new(
    schema,
    db,
    clock~,
    registry=@computations.builtin_computation_registry(schema),
  )
  let triggers = @async_computations.ScheduledTriggerEngine::new(schema, clock~)
  triggers.attach(ctrl)
  let processes = @async_computations.ExternalProcessEngine::new(schema, clock~)
  processes.attach(ctrl)
  ctrl.setup()
  let writer = ctrl.test_writer(@test_support.TestCap::mint())
  let out = []
  for i, number in given {
    let id = css_text("r\{i}")
    let data = "{\"n\":\{number}}"
    let made : Array[@driver.SqlValue?] = []
    let look = async fn(record : String, outcome : String) raise Error {
      let row = ctrl.find_one(record, Eq("id", id)).unwrap()
      let held = row.get("made").unwrap_or(Null)
      if outcome != "accepted" {
        assert_eq((outcome, held), (outcome, Null))
      }
      made.push(if held is Null { None } else { Some(held) })
    }
    let _ = writer.create_fact("Machine", Map([("id", id)]))
    look(
      "Machine",
      css_outcome(async fn() raise Error {
        let _ = writer.create_fact(
          "Go",
          Map([("host", id), ("data", css_text(data))]),
        )
      }),
    )
    let _ = writer.create_fact(
      "Due",
      Map([("id", id), ("due", Int(500L)), ("data", css_text(data))]),
    )
    look(
      "Due",
      css_outcome(async fn() raise Error {
        let _ = triggers.drain_due_triggers(ctrl, limit=10)
      }),
    )
    let _ = writer.create_fact(
      "Process",
      Map([("id", id), ("status", css_text("queued"))]),
    )
    guard ctrl.find_one("Process", Eq("id", id)).unwrap().get("fence")
      is Some(Int(fence)) else {
      fail("no fence")
    }
    guard @json.parse(data, preserve_number_repr=true) is Object(fields) else {
      fail(data)
    }
    look(
      "Process",
      css_outcome(async fn() raise Error {
        let _ = processes.settle_external_process(
          ctrl,
          "process",
          "r\{i}",
          fence,
          Completed(fields),
        )
      }),
    )
    out.push(made)
  }
  out
}

///|
async test "a patch stores the number it was given in a column of text or JSON, whichever way it runs" {
  let numbers = nkj_written.map(item => item.0)
  let kept = nkj_written.map(item => item.1)
  css_on_both("nkj_text", async fn(db) {
    let made = nkj_three_ways(
      db,
      name => @core.Property::string(name, nullable=true),
      path => path,
      numbers,
    )
    // A state machine gives a column of text no number at all.
    assert_eq(
      made,
      kept.map(text => [None, Some(css_text(text)), Some(css_text(text))]),
    )
  })
  css_on_both("nkj_json", async fn(db) {
    let made = nkj_three_ways(
      db,
      name => @core.Property::json(name, nullable=true),
      path => path,
      numbers,
    )
    assert_eq(
      made.map(ways => ways.map(nkj_json)),
      // PostgreSQL writes the digits of 1e400 out.
      kept.map(text => {
        let text = if text == "1e400" && db.dialect() == Postgres {
          "1" + "0".repeat(400)
        } else {
          text
        }
        Array::make(3, nkj_json(Some(css_text(text))))
      }),
    )
  })
}

///|
async test "a patch gives a Float column no number beyond those it holds, whichever way it runs" {
  let numbers = ["1.5", "1e300", "1e400", "-1e400"]
  let zero = @core.DecimalValue::from_string("0")
  let ways : Array[(@core.FieldPatchExpr) -> @core.FieldPatchExpr] = [
    path => path,
    path => AddDecimal(field="made", delta_expr=path),
    path => SubDecimal(field="made", delta_expr=path),
    path => {
      If(cond=BoolLit(true), then_expr=path, else_expr=DecimalLiteral(zero))
    },
  ]
  for i, patch in ways {
    css_on_both("nkj_float", async fn(db) {
      let made = nkj_three_ways(
        db,
        name => @core.Property::float(name, nullable=true),
        patch,
        numbers,
      )
      let sign = if i == 2 { -1.0 } else { 1.0 }
      assert_eq(made, [
        Array::make(3, Some(Float(sign * 1.5))),
        Array::make(3, Some(Float(sign * 1.0e300))),
        Array::make(3, None),
        Array::make(3, None),
      ])
    })
  }
}

///|
async test "a number of a trigger that no Float is reaches its target with its digits" {
  css_on_both("nkj_target", async fn(db) {
    let schema = @core.Schema::compile([
      @core.SchemaModule::new(
        "nkj",
        entities=[
          @core.Entity::new("Host", properties=[
            @core.Property::int("due"),
            @core.Property::json("data"),
          ]),
          @core.Entity::new("Rung", properties=[
            @core.Property::string("record_id", nullable=true),
            @core.Property::json("data", nullable=true),
          ]),
        ],
        interactions=[
          @core.Interaction::internal(
            name="expire",
            action=@core.Action::new("expire"),
          ),
        ],
        event_sources=[
          @core.EventSource::new(
            "rang",
            "Rung",
            persistence=TransactionalAudit(
              capture_result_ids=false,
              retention_ttl_ms=None,
            ),
          ),
        ],
        scheduled_triggers=[
          @core.ScheduledTriggerSpec::new(
            name="dispatched",
            host_entity="Host",
            due_at_property="due",
            payload_fields=["data"],
            target_interaction=Some("expire"),
            target_event_source=Some("rang"),
          ),
        ],
      ),
    ])
    let clock = @runtime.ManualClock::new(initial_ms=1000L)
    let ctrl = @runtime.Controller::new(
      schema,
      db,
      clock~,
      registry=@computations.builtin_computation_registry(schema),
    )
    let engine = @async_computations.ScheduledTriggerEngine::new(schema, clock~)
    engine.attach(ctrl)
    let seen : Array[@driver.SqlValue?] = []
    ctrl.register_action("expire", (_writer, ctx) => {
      seen.push(ctx.payload.get("data"))
    })
    ctrl.setup()
    let writer = ctrl.test_writer(@test_support.TestCap::mint())
    let numbers = [
      "9007199254740993", "9007199254740992.5", "12345678901234567890123",
    ]
    for number in numbers {
      let _ = writer.create_fact(
        "Host",
        Map([
          ("id", css_text(number)),
          ("due", Int(500L)),
          ("data", css_text(number)),
        ]),
      )
      for outcome in engine.drain_due_triggers(ctrl, limit=10) {
        assert_true(outcome is Fired(..))
      }
      let rung = ctrl
        .find_one("Rung", Eq("record_id", css_text(number)))
        .unwrap()
      assert_eq(nkj_json(rung.get("data")), number)
    }
    assert_eq(seen, [
      Some(Int(9007199254740993L)),
      Some(Decimal(@core.DecimalValue::from_string("9007199254740992.5"))),
      Some(Decimal(@core.DecimalValue::from_string("12345678901234567890123"))),
    ])
  })
}

///|
async test "an integer has its digits in an outbox message, also after a subject is erased" {
  css_on_both("nkj_outbox", async fn(db) {
    let schema = @core.Schema::compile([
      @core.SchemaModule::new(
        "nkj",
        entities=[
          @core.Entity::new("User", properties=[@core.Property::string("name")]),
          @core.Entity::new("Doc", properties=[
            @core.Property::string(
              "owner",
              sensitivity=Pii(subject_kind="User", subject_key_path="owner"),
            ),
            @core.Property::int("n"),
            @core.Property::json("data"),
          ]),
        ],
        outboxes=[
          @core.OutboxSpec::new(name="docs", topic="docs", source_record="Doc"),
        ],
      ),
    ])
    let ctrl = @runtime.Controller::new(
      schema,
      db,
      registry=@computations.builtin_computation_registry(schema),
    )
    let outbox = @async_computations.OutboxEngine::new(schema)
    outbox.attach(ctrl)
    ctrl.setup()
    let writer = ctrl.test_writer(@test_support.TestCap::mint())
    let _ = writer.create_fact(
      "User",
      Map([("id", css_text("u")), ("name", css_text("u"))]),
    )
    let _ = writer.create_fact(
      "Doc",
      Map([
        ("owner", css_text("u")),
        ("n", Int(1152921504606846976L)),
        ("data", css_text("{\"m\":9007199254740992.5}")),
      ]),
    )
    let holds = async fn() raise Error {
      let rows = db.query("SELECT \"payload_json\" FROM \"_Outbox_\"", [])
      guard rows is [row] && row.get("payload_json") is Some(Text(payload)) else {
        fail("one message")
      }
      assert_true(payload.contains("\"n\":1152921504606846976"))
      assert_true(payload.contains("\"m\":9007199254740992.5"))
      payload
    }
    let before = holds()
    let _ = ctrl.erase_subject("User", "u", Pseudonymize("someone"))
    assert_not_eq(holds(), before)
  })
}
