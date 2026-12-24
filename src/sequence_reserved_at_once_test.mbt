// A block of numbers is reserved in a transaction of its own, at ReadCommitted, also for a
// sequence that is declared to need Serializable, and nobody checks that. It need not be: a
// number is given out by one statement that adds to the counter of the scope, whose row it holds
// until the end. What is read before only tells where the first counter of a scope starts, and
// the first to write that counter is right about it: all others go on from what it wrote.
//
// Here every two ways to a number come at once: the first is held right before it commits until
// the second waits for it. The numbers have to be those of one after the other.

///|
fn sro_sequence(
  from~ : String = "Old",
  by_hand~ : Bool = false,
) -> @core.ScopedSequenceSpec {
  let scope = [
    @core.ScopedSequenceScopeItem::ScalarScope(
      name="shop",
      scalar_type=String,
      path="shop",
    ),
  ]
  @core.ScopedSequenceSpec::new(
    name="row_no",
    scope~,
    allow_manual_value=by_hand,
    initialize_from=Some(
      @core.ScopedSequenceInitializer::new(record_name=from, value_path="no", scope_paths=[
        ("shop", "shop"),
      ]),
    ),
  )
}

///|
/// The rows of a shop are numbered on from its rows in `Old`.
fn sro_schema() -> @core.Schema raise @core.SchemaError {
  @core.Schema::compile([
    @core.SchemaModule::new(
      "sro",
      entities=["Old", "Row"].map(name => {
        @core.Entity::new(name, properties=[
          @core.Property::string("shop"),
          @core.Property::int("no", nullable=true),
        ])
      }),
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("row_no"),
          target=Property(record="Row", property="no"),
          spec=ScopedSequence(sro_sequence()),
          requires_serializable=true,
        ),
      ],
    ),
  ])
}

///|
#derive(Debug)
priv enum SroStep {
  /// a block of three
  Reserve
  /// a row that is numbered
  Make
}

///|
priv struct SroApp {
  ctrl : @runtime.Controller
  hook : ScnHook
  reserve : async () -> Array[Int64]
}

///|
fn sro_app(
  schema : @core.Schema,
  db : &@driver.DatabaseDriver,
  spec : @core.ScopedSequenceSpec,
) -> SroApp raise Error {
  let hook : ScnHook = { at_commit: None, skip: 0, committed: [], }
  let driver : ScnDriver = { inner: db, hook, }
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    registry=@computations.builtin_computation_registry(schema),
  )
  let handle = @computations.ScopedSequenceHandle::new(
    "row_no",
    Property(entity="Row", property="no"),
    spec,
    schema=Some(schema),
  )
  let storage = @storage.ERStorage::new(schema, db.dialect())
  let scope = handle.encode_scope_key(Map([("shop", Text("a"))]))
  {
    ctrl,
    hook,
    reserve: async fn() {
      handle.reserve_sequence_range(storage, driver, scope, 3).values()
    },
  }
}

///|
/// The numbers this step is given.
async fn SroApp::step(self : SroApp, step : SroStep) -> Array[Int64] {
  match step {
    Reserve => (self.reserve)()
    Make => {
      let made = self.ctrl
        .test_writer(@test_support.TestCap::mint())
        .create_fact("Row", Map([("shop", Text("a"))]))
      let row = self.ctrl.find_one("Row", scn_id(made.id().unwrap())).unwrap()
      [scn_int(row.get("no"))]
    }
  }
}

///|
/// What `one` and `other` are given when `other` comes while `one` has not committed. With
/// `used`, the shop has its counter before.
async fn sro_two_at_once(
  one : SroStep,
  other : SroStep,
  used : Bool,
) -> (Array[Int64], Array[Int64]) {
  let given : Ref[(Array[Int64], Array[Int64])] = Ref(([], []))
  @driver.with_isolated_pg_db("sro", max_connections=4, async fn(pg) {
    let db : &@driver.DatabaseDriver = pg
    let schema = sro_schema()
    let first = sro_app(schema, db, sro_sequence())
    let second = sro_app(schema, db, sro_sequence())
    first.ctrl.setup()
    second.ctrl.setup_with_mode(@runtime.SetupMode::Attach)
    let _ = first.ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact("Old", Map([("shop", Text("a")), ("no", Int(100L))]))
    if used {
      assert_eq(first.step(Make), [101L])
    }
    first.hook.committed.clear()
    let waited = Ref(false)
    let of_other : Ref[Array[Int64]] = Ref([])
    let of_one : Ref[Array[Int64]] = Ref([])
    @async.with_task_group(async fn(group) {
      first.hook.at_commit = Some(async fn() {
        group.spawn_bg(async fn() { of_other.val = second.step(other) })
        for _ in 0..<1000 {
          if scn_waits(db) {
            waited.val = true
            return
          }
          @async.sleep(5)
        }
        fail("the second did not wait for the first")
      })
      of_one.val = first.step(one)
    })
    assert_true(waited.val)
    if one is Reserve {
      assert_true(first.hook.committed is [ReadCommitted])
    }
    given.val = (of_one.val, of_other.val)
  })
  given.val
}

///|
async test "numbers reserved while others are given out are given out once, without a gap (PostgreSQL)" {
  for used in [false, true] {
    let from = if used { 102L } else { 101L }
    let ways : Array[(SroStep, SroStep)] = [
      (Reserve, Reserve),
      (Reserve, Make),
      (Make, Reserve),
    ]
    for way in ways {
      let (one, other) = sro_two_at_once(way.0, way.1, used)
      let count = one.length() + other.length()
      assert_eq(
        (@debug.to_string(way), used, [..one, ..other]),
        (
          @debug.to_string(way),
          used,
          Array::makei(count, i => from + i.to_int64()),
        ),
      )
    }
  }
}

///|
/// Numbers the rows of a shop on from those written by hand among them.
fn sro_by_hand_schema() -> @core.Schema raise @core.SchemaError {
  @core.Schema::compile([
    @core.SchemaModule::new(
      "sro",
      entities=[
        @core.Entity::new("Row", properties=[
          @core.Property::string("shop"),
          @core.Property::int("no", nullable=true),
        ]),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("row_no"),
          target=Property(record="Row", property="no"),
          spec=ScopedSequence(sro_sequence(from="Row", by_hand=true)),
          requires_serializable=true,
        ),
      ],
    ),
  ])
}

///|
async test "a number written by hand and not committed is not seen by who gives out the first, at whatever isolation (PostgreSQL)" {
  let given : Array[Array[Int64]] = []
  for step in [SroStep::Reserve, Make] {
    @driver.with_isolated_pg_db("sro_hand", max_connections=4, async fn(pg) {
      let db : &@driver.DatabaseDriver = pg
      let schema = sro_by_hand_schema()
      let spec = sro_sequence(from="Row", by_hand=true)
      let first = sro_app(schema, db, spec)
      let second = sro_app(schema, db, spec)
      first.ctrl.setup()
      second.ctrl.setup_with_mode(@runtime.SetupMode::Attach)
      let by_hand = async fn(no : Int64) {
        let _ = first.ctrl
          .test_writer(@test_support.TestCap::mint())
          .create_fact("Row", Map([("shop", Text("a")), ("no", Int(no))]))
      }
      by_hand(100L)
      let numbers : Array[Int64] = []
      // The first counter of the shop is made while 200 is written and not committed.
      first.hook.at_commit = Some(async fn() {
        numbers.append(second.step(step))
      })
      by_hand(200L)
      numbers.append(second.step(Make))
      given.push(numbers)
    })
  }
  // As if 200 had been written after: it is no matter of the isolation.
  assert_eq(given, [[101L, 102L, 103L, 104L], [101L, 102L]])
}
