// A patch stores the number its expression comes to in an `Int` column, or it is refused: a
// number the column cannot hold never becomes another one.
//
// Every scenario runs on SQLite and on PostgreSQL.

///|
let pik_max : Int64 = 9223372036854775807L

///|
let pik_min : Int64 = -9223372036854775808L

///|
/// What `expr` comes to on a row with `n`, `f` and `held`; `None` for what no `Int` column holds.
priv struct PikCase {
  n : Int64
  f : Double
  expr : @core.FieldPatchExpr
  gives : Int64?
}

///|
fn pik_cases() -> Array[PikCase] raise Error {
  let scalar = (n : Int64, expr : @core.ScalarExpr, gives : Int64?) => {
    n,
    f: 0.0,
    expr: Scalar(expr),
    gives,
  }
  let decimal = (text : String, gives : Int64?) => {
    scalar(0L, DecimalLit(@core.DecimalValue::from_string(text)), gives)
  }
  let from_float = (f : Double, gives : Int64?) => {
    n: 0L,
    f,
    expr: Scalar(Column("f")),
    gives,
  }
  let binary = (
    n : Int64,
    op : @core.ScalarBinaryOp,
    by : Int64,
    gives : Int64?,
  ) => scalar(n, Binary(op~, lhs=Column("n"), rhs=IntLit(by)), gives)
  let mixed = (n : Int64, op : @core.ScalarBinaryOp, f : Double, gives : Int64?) => {
    n,
    f,
    expr: Scalar(Binary(op~, lhs=Column("n"), rhs=Column("f"))),
    gives,
  }
  let written = (text : String) => {
    @core.FieldPatchExpr::literal(@json.parse(text, preserve_number_repr=true))
  }
  let whole = (n : Int64, expr : @core.FieldPatchExpr, gives : Int64?) => {
    n,
    f: 0.0,
    expr,
    gives,
  }
  [
    // From a decimal.
    scalar(
      0L,
      Binary(
        op=Mul,
        lhs=Column("held"),
        rhs=DecimalLit(@core.DecimalValue::from_string("10000000000000000")),
      ),
      None,
    ),
    decimal("1.5", None),
    decimal("9223372036854775807", Some(pik_max)),
    decimal("-9223372036854775808", Some(pik_min)),
    decimal("9223372036854775808", None),
    decimal("-9223372036854775809", None),
    // From a float.
    from_float(9007199254740992.0, Some(9007199254740992L)),
    from_float(-9223372036854775808.0, Some(pik_min)),
    from_float(9223372036854775808.0, None),
    from_float(1.0e300, None),
    from_float(1.5, None),
    // From a literal.
    whole(0L, @core.FieldPatchExpr::literal(Json::number(1.5)), None),
    whole(
      0L,
      @core.FieldPatchExpr::literal(
        Json::number(9007199254740992.0, repr="9007199254740993"),
      ),
      Some(9007199254740993L),
    ),
    whole(
      0L,
      @core.FieldPatchExpr::literal(Json::number(9223372036854775808.0)),
      None,
    ),
    whole(
      0L,
      @core.FieldPatchExpr::literal(Json::string("9223372036854775808")),
      None,
    ),
    whole(0L, written("9007199254740993.0"), Some(9007199254740993L)),
    whole(0L, written("9007199254740992.5"), None),
    whole(0L, written("1234567890123456789.0"), Some(1234567890123456789L)),
    whole(0L, written("9223372036854775807.0"), Some(pik_max)),
    whole(0L, written("9223372036854775807e0"), Some(pik_max)),
    whole(0L, written("-9223372036854775809"), None),
    whole(0L, written("1e-400"), None),
    // The text of the number is gone, and with it what the number was.
    whole(0L, @core.FieldPatchExpr::literal(Json::number(1.0e18)), None),
    // From an integer and a float.
    mixed(pik_max, Add, 0.0, Some(pik_max)),
    mixed(pik_max, Add, -2.0, Some(9223372036854775805L)),
    mixed(pik_min, Add, -2.0, None),
    mixed(5L, Add, 9007199254740992.0, Some(9007199254740997L)),
    mixed(9007199254740993L, Div, 1.0, None),
    mixed(6L, Div, 4.0, None),
    mixed(6L, Div, 2.0, Some(3L)),
    // From integers.
    binary(pik_max, Add, 0L, Some(pik_max)),
    binary(pik_max, Add, 1L, None),
    binary(pik_min, Add, -1L, None),
    binary(pik_min, Sub, 1L, None),
    binary(0L, Sub, pik_min, None),
    binary(4611686018427387904L, Mul, 2L, None),
    binary(4611686018427387904L, Mul, -2L, Some(pik_min)),
    binary(pik_min, Mul, -1L, None),
    binary(pik_min, Div, -1L, None),
    binary(pik_min, Mod, -1L, Some(0L)),
    scalar(pik_min, Neg(Column("n")), None),
    scalar(pik_min, Abs(Column("n")), None),
    // Added to a field.
    whole(pik_max, IncrementInt(field="n", delta=1L), None),
    whole(pik_max, AddInt(field="n", delta_expr=Scalar(IntLit(1L))), None),
    whole(pik_min, SubInt(field="n", delta_expr=Scalar(IntLit(1L))), None),
    whole(
      pik_min,
      AddInt(field="n", delta_expr=Scalar(IntLit(1L))),
      Some(-9223372036854775807L),
    ),
    // What is added may be beyond the range, the sum may not.
    whole(
      -5L,
      AddInt(field="n", delta_expr=written("9223372036854775808")),
      Some(9223372036854775803L),
    ),
    whole(
      -5L,
      AddInt(
        field="n",
        delta_expr=@core.FieldPatchExpr::literal(
          Json::string("9223372036854775808"),
        ),
      ),
      Some(9223372036854775803L),
    ),
    whole(
      -5L,
      SubInt(field="n", delta_expr=written("-9223372036854775808")),
      Some(9223372036854775803L),
    ),
    whole(
      0L,
      AddInt(field="n", delta_expr=written("9223372036854775808")),
      None,
    ),
    whole(
      0L,
      AddInt(field="n", delta_expr=written("9007199254740993.0")),
      Some(9007199254740993L),
    ),
    whole(0L, AddInt(field="n", delta_expr=written("9007199254740992.5")), None),
  ]
}

///|
fn pik_host(name : String, more : Array[@core.Property]) -> @core.Entity {
  @core.Entity::new(
    name,
    properties=[
      @core.Property::int("n"),
      @core.Property::float("f"),
      @core.Property::decimal("held", precision=6, scale=2),
      @core.Property::int("made", nullable=true),
      ..more,
    ],
  )
}

///|
fn pik_row(
  case : PikCase,
  more : Array[(String, @driver.SqlValue)],
) -> Map[String, @driver.SqlValue] raise Error {
  Map(
    [
      ("id", css_text("h")),
      ("n", css_int(case.n)),
      ("f", Float(case.f)),
      ("held", Decimal(@core.DecimalValue::from_string("9876.54"))),
      ..more,
    ],
  )
}

///|
/// What a case came to: the number stored, or that nothing was.
fn pik_said(
  at : Int32,
  outcome : String,
  rows : Array[@storage.Record],
) -> String {
  let stored = match rows[0].get("made") {
    Some(Int(n)) => n.to_string()
    None | Some(Null) => "nothing"
    Some(other) => @debug.to_string(other)
  }
  "\{at}: \{outcome}, \{stored}"
}

///|
fn pik_expected(at : Int32, case : PikCase) -> String {
  match case.gives {
    Some(n) => "\{at}: accepted, \{n}"
    None => "\{at}: refused, nothing"
  }
}

///|
async test "a transfer stores the integer its patch comes to or is refused" {
  let cases = pik_cases()
  css_on_both("pik_sync", async fn(db) {
    let schema = @core.Schema::compile([
      @core.SchemaModule::new(
        "pik",
        entities=[
          @core.Entity::new("Go", properties=[@core.Property::string("host")]),
          ..cases.mapi((i, _) => {
            pik_host("Host\{i}", [@core.Property::string("state")])
          }),
          ..cases.mapi((i, _) => {
            @core.Entity::new("Go\{i}", properties=[
              @core.Property::string("host"),
            ])
          }),
        ],
        computation_bindings=cases.mapi((i, case) => {
          @core.ComputationBinding::new(
            id=Some("machine\{i}"),
            target=Properties(record="Host\{i}", properties=["state", "made"]),
            spec=RecordStateMachine(
              @core.RecordStateMachineSpec::new(
                state_property="state",
                owned_properties=["made"],
                states=[
                  @core.StateNodeSpec::new("open"),
                  @core.StateNodeSpec::new("done"),
                ],
                initial_state="open",
                transfers=[
                  @core.RecordStateTransferSpec::new(
                    current="open",
                    next="done",
                    trigger_record="Go\{i}",
                    target_id_path="host",
                    patch_fields=[
                      @core.FieldPatchSpec::new(property="made", expr=case.expr),
                    ],
                  ),
                ],
              ),
            ),
          )
        }),
      ),
    ])
    let ctrl = @runtime.Controller::new(
      schema,
      db,
      registry=@computations.builtin_computation_registry(schema),
    )
    ctrl.setup()
    let writer = ctrl.test_writer(@test_support.TestCap::mint())
    let said = []
    for i, case in cases {
      let _ = writer.create_fact("Host\{i}", pik_row(case, []))
      let outcome = css_outcome(async fn() raise Error {
        let _ = writer.create_fact("Go\{i}", Map([("host", css_text("h"))]))
      })
      said.push(
        pik_said(
          i,
          if outcome == "accepted" {
            outcome
          } else {
            "refused"
          },
          ctrl.find_records("Host\{i}"),
        ),
      )
    }
    assert_eq(said, cases.mapi(pik_expected))
  })
}

///|
async test "a trigger stores the integer its patch comes to or is refused" {
  let cases = pik_cases()
  css_on_both("pik_due", async fn(db) {
    let schema = @core.Schema::compile([
      @core.SchemaModule::new(
        "pik",
        entities=cases.mapi((i, _) => {
          pik_host("Host\{i}", [@core.Property::int("due_at")])
        }),
        scheduled_triggers=cases.mapi((i, case) => {
          @core.ScheduledTriggerSpec::new(
            name="due\{i}",
            host_entity="Host\{i}",
            due_at_property="due_at",
            on_due_patches=[
              @core.FieldPatchSpec::new(property="made", expr=case.expr),
            ],
          )
        }),
      ),
    ])
    let clock = @runtime.ManualClock::new(initial_ms=1000L)
    let ctrl = @runtime.Controller::new(schema, db, clock~)
    let engine = @async_computations.ScheduledTriggerEngine::new(schema, clock~)
    engine.attach(ctrl)
    ctrl.setup()
    let writer = ctrl.test_writer(@test_support.TestCap::mint())
    let said = []
    for i, case in cases {
      let _ = writer.create_fact(
        "Host\{i}",
        pik_row(case, [("due_at", css_int(500L))]),
      )
      let _ = css_outcome(async fn() raise Error {
        let _ = engine.drain_due_triggers(ctrl)
      })
      let trigger = engine
        .list_triggers(db)
        .filter(t => t.host_entity == "Host\{i}")
      said.push(
        pik_said(
          i,
          if trigger[0].status is Fired {
            "accepted"
          } else {
            "refused"
          },
          ctrl.find_records("Host\{i}"),
        ),
      )
    }
    assert_eq(said, cases.mapi(pik_expected))
  })
}

///|
async test "a transfer stores the number an event has in its JSON or is refused" {
  let cases : Array[(String, String)] = [
    ("42", "42"),
    ("9007199254740993", "9007199254740993"),
    ("9007199254740993.0", "9007199254740993"),
    ("9007199254740992.5", "nothing"),
    ("9223372036854775807.0", "9223372036854775807"),
    ("-9223372036854775809", "nothing"),
    ("1e2", "100"),
  ]
  for path in ["meta.n", "record.meta.n"] {
    css_on_both("pik_event", async fn(db) {
      let schema = @core.Schema::compile([
        @core.SchemaModule::new(
          "pik",
          entities=[
            @core.Entity::new("Host", properties=[
              @core.Property::string("state"),
              @core.Property::int("made", nullable=true),
              @core.Property::decimal(
                "exact",
                precision=18,
                scale=2,
                nullable=true,
              ),
            ]),
            @core.Entity::new("Go", properties=[
              @core.Property::string("host"),
              @core.Property::json("meta"),
            ]),
          ],
          computation_bindings=[
            @core.ComputationBinding::new(
              id=Some("machine"),
              target=Properties(record="Host", properties=[
                "state", "made", "exact",
              ]),
              spec=RecordStateMachine(
                @core.RecordStateMachineSpec::new(
                  state_property="state",
                  owned_properties=["made", "exact"],
                  states=[
                    @core.StateNodeSpec::new("open"),
                    @core.StateNodeSpec::new("done"),
                  ],
                  initial_state="open",
                  transfers=[
                    @core.RecordStateTransferSpec::new(
                      current="open",
                      next="done",
                      trigger_record="Go",
                      target_id_path="host",
                      patch_fields=[
                        @core.FieldPatchSpec::new(
                          property="made",
                          expr=EventPath(path),
                        ),
                        @core.FieldPatchSpec::new(
                          property="exact",
                          expr=EventPath("meta.d"),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ])
      let ctrl = @runtime.Controller::new(
        schema,
        db,
        registry=@computations.builtin_computation_registry(schema),
      )
      ctrl.setup()
      let writer = ctrl.test_writer(@test_support.TestCap::mint())
      let said = []
      for i, case in cases {
        let id = css_text("h\{i}")
        let _ = writer.create_fact("Host", Map([("id", id)]))
        let _ = css_outcome(async fn() raise Error {
          let _ = writer.create_fact(
            "Go",
            Map([
              ("host", id),
              (
                "meta",
                css_text("{\"n\":" + case.0 + ",\"d\":9999999999999999.99}"),
              ),
            ]),
          )
        })
        guard ctrl.find_one("Host", Eq("id", id)) is Some(row) else {
          fail("no host")
        }
        let made = match row.get("made") {
          Some(Int(n)) => n.to_string()
          _ => "nothing"
        }
        if made != "nothing" {
          guard row.get("exact") is Some(Decimal(exact)) else {
            fail("no decimal")
          }
          assert_eq(exact.to_string(), "9999999999999999.99")
        }
        said.push((case.0, made))
      }
      assert_eq(said, cases)
    })
  }
}

///|
async test "an erasure touches the rows of its own subject only" {
  css_on_both("pik_erase", async fn(db) {
    let schema = @core.Schema::compile([
      @core.SchemaModule::new("pik", entities=[
        @core.Entity::new("Person", properties=[@core.Property::string("name")]),
        @core.Entity::new("Mail", properties=[
          @core.Property::int("person"),
          @core.Property::new(
            "address",
            Scalar(String),
            nullable=true,
            sensitivity=Pii(subject_kind="Person", subject_key_path="person"),
          ),
        ]),
      ]),
    ])
    let ctrl = @runtime.Controller::new(schema, db)
    ctrl.setup()
    let writer = ctrl.test_writer(@test_support.TestCap::mint())
    let _ = writer.create_fact(
      "Mail",
      Map([("person", css_int(1L)), ("address", css_text("a"))]),
    )
    // 2^64 + 1: no `Int` column holds it, so no row is of this subject.
    let _ = css_outcome(async fn() raise Error {
      let _ = ctrl.erase_subject("Person", "18446744073709551617", Erase)
    })
    assert_eq(ctrl.find_records("Mail").map(row => row.get("address")), [
      Some(css_text("a")),
    ])
    let _ = ctrl.erase_subject("Person", "1", Erase)
    assert_true(
      ctrl
      .find_records("Mail")
      .all(row => row.get("address") != Some(css_text("a"))),
    )
  })
}

///|
async test "an id with a number none can follow leaves the ids given out as they were" {
  css_on_both("pik_ids", async fn(db) {
    let schema = @core.Schema::compile([
      @core.SchemaModule::new("pik_ids", entities=[
        @core.Entity::new("Row", properties=[@core.Property::string("text")]),
      ]),
    ])
    let ctrl = @runtime.Controller::new(schema, db)
    ctrl.setup()
    let writer = ctrl.test_writer(@test_support.TestCap::mint())
    let made : Array[String] = []
    for id in ["rec_9223372036854775807", "rec_18446744073709551000"] {
      let _ = writer.create_fact(
        "Row",
        Map([("id", css_text(id)), ("text", css_text("given"))]),
      )
      let row = writer.create_fact("Row", Map([("text", css_text("made"))]))
      made.push(row.id().unwrap_or("none"))
    }
    assert_eq(made, ["rec_1", "rec_2"])
  })
}

///|
async test "automatic ids end where no number is left, before a restart and after it" {
  css_on_both("pik_id_end", async fn(db) {
    let schema = @core.Schema::compile([
      @core.SchemaModule::new("pik_ids", entities=[
        @core.Entity::new("Row", properties=[@core.Property::string("text")]),
      ]),
    ])
    let open = async fn() raise Error {
      let ctrl = @runtime.Controller::new(schema, db)
      ctrl.setup()
      ctrl
    }
    let make = async fn(ctrl : @runtime.Controller, count : Int32) {
      let made : Array[String] = []
      let said = css_outcome(async fn() raise Error {
        let writer = ctrl.test_writer(@test_support.TestCap::mint())
        for _ in 0..<count {
          let row = writer.create_fact("Row", Map([("text", css_text("made"))]))
          made.push(row.id().unwrap_or("none"))
        }
      })
      if said != "accepted" {
        assert_true(said.contains("no automatic id is left"))
        made.push("refused")
      }
      made
    }
    let ctrl = open()
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "Row",
        Map([
          ("id", css_text("rec_9223372036854775804")),
          ("text", css_text("given")),
        ]),
      )
    assert_eq(make(ctrl, 3), [
      "rec_9223372036854775805", "rec_9223372036854775806", "refused",
    ])
    assert_eq(make(ctrl, 1), ["refused"])
    let again = open()
    assert_eq(make(again, 1), ["refused"])
    assert_eq(make(again, 1), ["refused"])
    assert_eq(ctrl.find_records("Row").length(), 3)
  })
}

///|
async test "a batch gets an automatic id for every row or makes none" {
  css_on_both("pik_id_batch", async fn(db) {
    let schema = @core.Schema::compile([
      @core.SchemaModule::new("pik_ids", entities=[
        @core.Entity::new("Row", properties=[@core.Property::string("text")]),
      ]),
    ])
    let ctrl = @runtime.Controller::new(schema, db)
    ctrl.setup()
    let writer = ctrl.test_writer(@test_support.TestCap::mint())
    let last = "rec_9223372036854775806"
    let _ = writer.create_fact(
      "Row",
      Map([
        ("id", css_text("rec_9223372036854775804")),
        ("text", css_text("given")),
      ]),
    )
    let batch = async fn(count : Int32) {
      css_outcome(async fn() raise Error {
        let _ = writer.create_facts_batch(
          "Row",
          Array::makei(count, _ => Map([("text", css_text("made"))])),
        )
      })
    }
    assert_true(batch(3).contains("no automatic id is left"))
    assert_eq(ctrl.find_records("Row").length(), 1)
    // PostgreSQL has counted for the batch that was refused; SQLite counts all of one or none.
    if db.dialect() is Sqlite {
      assert_eq(batch(2), "accepted")
      assert_true(ctrl.find_one("Row", Eq("id", css_text(last))) is Some(_))
      assert_true(batch(1).contains("no automatic id is left"))
      // An id is not given twice, also when its row is gone.
      let _ = writer.delete_fact("Row", Eq("id", css_text(last)))
      assert_true(batch(1).contains("no automatic id is left"))
    } else {
      assert_true(batch(1).contains("no automatic id is left"))
    }
  })
}
