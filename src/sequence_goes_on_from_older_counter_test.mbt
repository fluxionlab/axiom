// Earlier versions wrote the numbers of a scope as floats, and the counters are stored under that
// text. A scope whose text is another one now has no counter at first: it goes on from the one it
// had, which several scopes may have shared. Numbers may be left out; none is given twice.

///|
fn sgo_schema() -> @core.Schema raise @core.SchemaError {
  let numbered = (name : String, scalar_type : @core.ScalarType) => {
    @core.Entity::new(name, properties=[
      @core.Property::new("of", Scalar(scalar_type)),
      @core.Property::int(
        "no",
        nullable=true,
        computation=Some(
          ScopedSequence(
            @core.ScopedSequenceSpec::new(name="no_\{name}", scope=[
              ScalarScope(name="of", scalar_type~, path="of"),
            ]),
          ),
        ),
      ),
    ])
  }
  @core.Schema::compile([
    @core.SchemaModule::new("sgo", entities=[
      numbered("InJson", Json),
      numbered("InFloat", Float),
    ]),
  ])
}

///|
/// The number a new row of `record` in the scope `of` is given.
async fn sgo_next(
  ctrl : @runtime.Controller,
  record : String,
  of : @driver.SqlValue,
) -> Int64 {
  let made = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(record, { "of": of })
  let row = ctrl.find_one(record, scn_id(made.id().unwrap())).unwrap()
  scn_int(row.get("no"))
}

///|
/// Gives the counters the keys an earlier version gave them.
async fn sgo_write_as_before(
  db : &@driver.DatabaseDriver,
  now : String,
  before : String,
) -> Unit {
  let tx = db.begin_transaction(ReadCommitted)
  let _ = tx.execute(
    "UPDATE \"_RealDictionary_\" SET \"key\" = replace(\"key\", '\{now}', '\{before}') WHERE \"key\" LIKE '%:seq:%'",
    [],
  )
  db.commit(tx)
}

///|
async test "a scope whose text is another one now goes on from the counter it had" {
  css_on_both("sgo_older", async fn(db) {
    let ctrl = @computations.new_controller(sgo_schema(), db)
    ctrl.setup()
    let given = []
    let next = async fn(record : String, of : @driver.SqlValue) {
      given.push(sgo_next(ctrl, record, of))
    }
    let json = (n : String) => @driver.SqlValue::Text("{\"n\":[\{n}]}")
    // Three numbers were given out, whichever of the scopes that were one they were for.
    for _ in 0..<3 {
      next("InJson", json("9007199254740992"))
    }
    // Each goes on by itself.
    next("InJson", json("9007199254740993"))
    next("InJson", json("9007199254740992"))
    next("InJson", json("9007199254740993.0"))
    next("InJson", json("9007199254740992.5"))
    assert_eq(given, [1, 2, 3, 4, 4, 5, 5])
    given.clear()
    // The integer a float is was once written in the shortest text of the float.
    let large = 1152921504606846976L
    for _ in 0..<2 {
      next("InJson", json("\{large}"))
      next("InFloat", Float(large.to_double()))
    }
    sgo_write_as_before(db, "\{large}", "1152921504606847000")
    next("InJson", json("\{large}"))
    next("InJson", json("1152921504606846977"))
    next("InFloat", Float(large.to_double()))
    next("InFloat", Float(large.to_double()))
    assert_eq(given, [1, 1, 2, 2, 3, 4, 3, 4])
    given.clear()
    // One beyond every float.
    next("InJson", json("5"))
    next("InJson", json("5"))
    sgo_write_as_before(db, "[5]", "[\"Infinity\"]")
    next("InJson", json("1e400"))
    next("InJson", json("1e401"))
    // This one has the same text as before, and no counter: it begins.
    next("InJson", json("5"))
    assert_eq(given, [1, 2, 3, 3, 1])
  })
}

///|
/// No row tells of numbers that were only reserved: the counter alone does.
async test "a scope whose text is another one now goes on after the numbers reserved from its older counter" {
  css_on_both("sgo_reserved", async fn(db) {
    let schema = sgo_schema()
    let ctrl = @computations.new_controller(schema, db)
    ctrl.setup()
    guard! schema.entities.search_by(entity => entity.name == "InJson")
      is Some(at)
    guard! schema.entities[at].properties.search_by(p => p.name == "no")
      is Some(no)
    guard! schema.entities[at].properties[no].computation
      is Some(ScopedSequence(spec))
    let handle = @computations.ScopedSequenceHandle::new(
      "InJson.no",
      Property(entity="InJson", property="no"),
      spec,
      schema=Some(schema),
    )
    let storage = @storage.ERStorage::new(schema, db.dialect())
    let reserve = async fn(n : String, count : Int32) {
      let scope = handle.encode_scope_key({ "of": Text(n) })
      handle.reserve_sequence_range(storage, db, scope, count).values()
    }
    assert_eq(reserve("9007199254740992", 5), [1, 2, 3, 4, 5])
    assert_eq(reserve("9007199254740993", 2), [6, 7])
    assert_eq(sgo_next(ctrl, "InJson", Text("9007199254740993")), 8)
    assert_eq(sgo_next(ctrl, "InJson", Text("9007199254740992.5")), 6)
    assert_eq(reserve("9007199254740992", 1), [6])
  })
}

///|
async test "two that come first to a scope with an older counter are given two numbers (PostgreSQL)" {
  @driver.with_isolated_pg_db("sgo_two", max_connections=4, async fn(pg) {
    let db : &@driver.DatabaseDriver = pg
    let schema = sgo_schema()
    let hook : ScnHook = { at_commit: None, skip: 0, committed: [], }
    let driver : ScnDriver = { inner: db, hook, }
    let first = @computations.new_controller(schema, driver)
    let second = @computations.new_controller(schema, db)
    first.setup()
    second.setup_with_mode(@runtime.SetupMode::Attach)
    for _ in 0..<3 {
      let _ = sgo_next(first, "InJson", Text("9007199254740992"))
    }
    let waited = Ref(false)
    let given = []
    @async.with_task_group(async fn(group) {
      // The first is held right before it commits until the second waits for it.
      hook.at_commit = Some(async fn() {
        group.spawn_bg(async fn() {
          given.push(sgo_next(second, "InJson", Text("9007199254740993")))
        })
        for _ in 0..<1000 {
          if scn_waits(db) {
            waited.val = true
            return
          }
          @async.sleep(5)
        }
        fail("the second did not wait for the first")
      })
      given.push(sgo_next(first, "InJson", Text("9007199254740993")))
    })
    given.sort()
    assert_eq((waited.val, given), (true, [4, 5]))
  })
}
