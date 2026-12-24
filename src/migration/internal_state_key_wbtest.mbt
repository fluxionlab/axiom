// A migration clears, rebuilds and seeds the state computations keep under
// their ids. It touches only the state of the computations it rebuilds, and
// refuses to run over state stored under the older key format instead of
// rebuilding or seeding as if that state were absent.
//
// Every scenario runs on SQLite and on PostgreSQL.

///|
async fn iskm_on_both(
  name : String,
  body : async (&@driver.DatabaseDriver) -> Unit raise Error,
) -> Unit raise Error {
  let sqlite = @driver.SqliteDriver::open_memory()
  let sq : &@driver.DatabaseDriver = sqlite
  body(sq)
  sq.close()
  let _ : Unit = @driver.with_isolated_pg_db(name, async fn(pg) { body(pg) })
}

///|
/// Averages `avg`, `avg:b` and `global` next to the default id `global:dict_c`.
/// The later version changes what `avg` and `global` average, nothing else.
fn iskm_average_schema(later : Bool) -> @core.Schema raise @core.SchemaError {
  let item = @core.Entity::new("Item", properties=[
    @core.Property::float("v"),
    @core.Property::float("w"),
  ])
  let average = fn(field : String) {
    @core.ComputationSpec::Average(
      @core.AverageSpec::new(record_name="Item", value_field=field),
    )
  }
  let bind = fn(id : String, dict : String, field : String) {
    @core.ComputationBinding::new(
      id=Some(id),
      target=@core.BindingTarget::Global(dict),
      spec=average(field),
    )
  }
  let (a, d) = if later { ("w", "v") } else { ("v", "w") }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "iskm",
      entities=[item],
      dictionaries=[
        @core.RealDictionary::new("dict_a", @core.ScalarType::Float),
        @core.RealDictionary::new("dict_b", @core.ScalarType::Float),
        @core.RealDictionary::new(
          "dict_c",
          @core.ScalarType::Float,
          computation=Some(average("v")),
        ),
        @core.RealDictionary::new("dict_d", @core.ScalarType::Float),
      ],
      computation_bindings=[
        bind("avg", "dict_a", a),
        bind("avg:b", "dict_b", "w"),
        bind("global", "dict_d", d),
      ],
    ),
  ])
}

///|
async fn iskm_controller(
  engine : MigrationEngine,
  driver : &@driver.DatabaseDriver,
  schema : @core.Schema,
  install : Bool,
) -> @runtime.Controller raise Error {
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    registry=@computations.builtin_computation_registry(schema),
    clock=@runtime.ManualClock::new(initial_ms=1_700_000_000_000L),
  )
  if install {
    let _ = engine.setup(ctrl, options=SetupMigrationOptions::install())
  }
  ctrl
}

///|
async fn iskm_migrate(
  engine : MigrationEngine,
  ctrl : @runtime.Controller,
  seq_seed_mode? : ScopedSequenceSeedMode,
  comp_overrides~ : Map[String, ComputationDecisionKind] = Map([]),
  batch_size~ : Int32? = None,
) -> String {
  try {
    let diff = engine.generate_migration_diff(ctrl)
    let approved = approve_migration_diff(
      diff,
      exec_test_build_decisions(
        diff,
        seq_seed_mode_override=seq_seed_mode,
        comp_overrides~,
        unclaimed=Discard,
      ),
    )
    let _ = engine.migrate(
      ctrl,
      options=MigrationOptions::new(approved_diff=Some(approved), batch_size~),
    )
    "accepted"
  } catch {
    e => @debug.to_string(e)
  }
}

///|
fn iskm_assert_refused(outcome : String) -> Unit raise Error {
  if !outcome.contains("older key format") || !outcome.contains("upgrade") {
    fail("the migration was not refused: " + outcome)
  }
}

///|
/// The rows computations keep for themselves, whatever their key format.
async fn iskm_state_rows(
  driver : &@driver.DatabaseDriver,
) -> Array[String] raise Error {
  driver
  .query(
    "SELECT \"key\", \"value_int\", \"value_text\" FROM \"_RealDictionary_\" WHERE \"key\" LIKE '__axiom_%' ORDER BY \"key\"",
    [],
  )
  .map(fn(r) { @debug.to_string(r.values) })
}

///|
async fn iskm_store_row(
  driver : &@driver.DatabaseDriver,
  key : String,
  column : String,
  value : @driver.SqlValue,
) -> Unit raise Error {
  let d = driver.dialect()
  let _ = driver.execute(
    "INSERT INTO \"_RealDictionary_\" (\"key\", \"value_type\", \"" +
    column +
    "\") VALUES (" +
    d.placeholder(1) +
    ", " +
    d.placeholder(2) +
    ", " +
    d.placeholder(3) +
    ") ON CONFLICT (\"key\") DO UPDATE SET \"value_type\" = excluded.\"value_type\", \"" +
    column +
    "\" = excluded.\"" +
    column +
    "\"",
    [
      @driver.SqlValue::Text(key),
      @driver.SqlValue::Text(if column == "value_int" { "int" } else { "text" }),
      value,
    ],
  )
}

///|
async fn iskm_add_items(
  ctrl : @runtime.Controller,
  values : Array[Double],
) -> Unit raise Error {
  for v in values {
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "Item",
        Map([
          ("v", @driver.SqlValue::Float(v)),
          ("w", @driver.SqlValue::Float(v * 10.0)),
        ]),
      )
  }
}

///|
async test "rebuilding `avg` and `global` leaves the state of `avg:b` and `global:dict_c`" {
  iskm_on_both("iskm_prefix", async fn(driver) {
    let engine = MigrationEngine::new()
    let c1 = iskm_controller(engine, driver, iskm_average_schema(false), true)
    iskm_add_items(c1, [1.0, 3.0])
    assert_eq(iskm_state_rows(driver).length(), 4)
    let c2 = iskm_controller(engine, driver, iskm_average_schema(true), false)
    assert_eq(iskm_migrate(engine, c2), "accepted")
    // One row for each of the four computations, `avg:b` and `global:dict_c`
    // as they were.
    assert_eq(iskm_state_rows(driver).length(), 4)
    iskm_add_items(c2, [5.0])
    for
      want in [
        ("dict_a", 30.0),
        ("dict_b", 30.0),
        ("dict_c", 3.0),
        ("dict_d", 3.0),
      ] {
      assert_eq(
        (want.0, c2.get_global_value(want.0)),
        (want.0, Some(@driver.SqlValue::Float(want.1))),
      )
    }
  })
}

///|
/// State the older version left under `key`, which the rebuild of `avg` would
/// have to clear, or cannot tell from its own.
async fn iskm_rebuild_over_old_format(
  key : String,
  driver : &@driver.DatabaseDriver,
) -> Unit raise Error {
  let engine = MigrationEngine::new()
  let c1 = iskm_controller(engine, driver, iskm_average_schema(false), true)
  iskm_add_items(c1, [1.0, 3.0])
  let _ = driver.execute(
    "DELETE FROM \"_RealDictionary_\" WHERE \"key\" LIKE '__axiom_%'",
    [],
  )
  iskm_store_row(
    driver,
    key,
    "value_text",
    @driver.SqlValue::Text("{\"sum\":4,\"count\":2}"),
  )
  let before = iskm_state_rows(driver)
  let c2 = iskm_controller(engine, driver, iskm_average_schema(true), false)
  iskm_assert_refused(iskm_migrate(engine, c2))
  assert_eq(iskm_state_rows(driver), before)
}

///|
async test "a rebuild refuses state of the computation under the older key format" {
  iskm_on_both("iskm_old_own", async fn(d) {
    iskm_rebuild_over_old_format("__axiom_avg__:avg:__global__", d)
  })
}

///|
async test "a rebuild refuses state under the older key format it cannot attribute" {
  iskm_on_both("iskm_old_ambiguous", async fn(d) {
    iskm_rebuild_over_old_format("__axiom_avg__:avg:b:__global__", d)
  })
}

///|
async fn iskm_seed_over_old_format(
  mode : ScopedSequenceSeedMode,
  driver : &@driver.DatabaseDriver,
  key~ : String = "__axiom_seq__:ticket_seq:[[\"org\",\"string\",\"A\"]]",
) -> Unit raise Error {
  let engine = MigrationEngine::new()
  let c1 = iskm_controller(engine, driver, make_e2_seq_v1_schema(), true)
  let _ = c1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Ticket",
      Map([
        ("org", @driver.SqlValue::Text("A")),
        ("seq_no", @driver.SqlValue::Int(25L)),
        ("ref_seq_no", @driver.SqlValue::Int(1L)),
        (
          "org_ref",
          @driver.SqlValue::Text(
            c1
            .test_writer(@test_support.TestCap::mint())
            .create_fact("Org", Map([("name", @driver.SqlValue::Text("OrgA"))]))
            .id()
            .unwrap(),
          ),
        ),
      ]),
    )
  iskm_store_row(driver, key, "value_int", @driver.SqlValue::Int(50L))
  let before = iskm_state_rows(driver)
  let c2 = iskm_controller(
    engine,
    driver,
    make_e2_seq_v2_schema(step=1L, include_invoice_seq=true),
    false,
  )
  iskm_assert_refused(iskm_migrate(engine, c2, seq_seed_mode=mode))
  assert_eq(iskm_state_rows(driver), before)
}

///|
async test "seeding a sequence to the largest number refuses a counter under the older key format" {
  iskm_on_both("iskm_seed_max", async fn(d) {
    iskm_seed_over_old_format(ScopedSequenceSeedMode::Max, d)
  })
}

///|
async test "seeding a sequence anew refuses a counter under the older key format" {
  iskm_on_both("iskm_seed_replace", async fn(d) {
    iskm_seed_over_old_format(ScopedSequenceSeedMode::Replace, d)
  })
}

///|
/// Rows under the older key format that are of no computation of the schemas
/// here: of one that is gone, and under a key an application chose.
let iskm_orphans : Array[String] = ["__axiom_avg__:gone:h", "__axiom_custom:x"]

///|
async test "a migration refuses to rebuild or seed state while any row is under the older key format" {
  for key in iskm_orphans {
    iskm_on_both("iskm_orphan_rebuild", async fn(d) {
      iskm_rebuild_over_old_format(key, d)
    })
    iskm_on_both("iskm_orphan_seed", async fn(d) {
      iskm_seed_over_old_format(ScopedSequenceSeedMode::Max, d, key~)
    })
    iskm_on_both("iskm_orphan_every", async fn(d) {
      iskm_recount_over_old_format(key, d)
    })
  }
}

///|
/// `Box.all_ok` with its boolean counters, rebuilt by one SQL statement when
/// its declaration changes.
fn iskm_every_schema(not_empty : Bool) -> @core.Schema raise @core.SchemaError {
  @core.Schema::compile([
    @core.SchemaModule::new(
      "iskm_every",
      entities=[
        @core.Entity::new("Box", properties=[
          @core.Property::string("code"),
          @core.Property::boolean("all_ok", nullable=true),
        ]),
        @core.Entity::new("Part", properties=[
          @core.Property::string("code"),
          @core.Property::boolean("ok"),
        ]),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("box_ok"),
          target=@core.BindingTarget::Property(record="Box", property="all_ok"),
          join_key=Some(
            @core.JoinKeySpec::equi_join([
              @core.KeyEquiJoinPair::new(
                source_property="code",
                host_property="code",
              ),
            ]),
          ),
          spec=@core.ComputationSpec::Every(
            @core.EverySpec::new(
              record_name="Part",
              not_empty~,
              match_exp=Some(
                @core.BoolExp::atom(
                  "ok",
                  @core.MatchOp::eq(Json::boolean(true)),
                ),
              ),
            ),
          ),
        ),
      ],
    ),
  ])
}

///|
async fn iskm_recount_over_old_format(
  key : String,
  driver : &@driver.DatabaseDriver,
) -> Unit raise Error {
  let engine = MigrationEngine::new()
  let c1 = iskm_controller(engine, driver, iskm_every_schema(false), true)
  let _ = c1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Box",
      Map([
        ("id", @driver.SqlValue::Text("b1")),
        ("code", @driver.SqlValue::Text("x")),
      ]),
    )
  let _ = driver.execute(
    "DELETE FROM \"_RealDictionary_\" WHERE \"key\" LIKE '__axiom_%'",
    [],
  )
  iskm_store_row(
    driver,
    key,
    "value_text",
    @driver.SqlValue::Text("{\"t\":3,\"m\":3}"),
  )
  let before = iskm_state_rows(driver)
  let c2 = iskm_controller(engine, driver, iskm_every_schema(true), false)
  iskm_assert_refused(iskm_migrate(engine, c2))
  assert_eq(iskm_state_rows(driver), before)
}

///|
async test "rebuilding boolean counters by one statement refuses counters under the older key format" {
  iskm_on_both("iskm_every", async fn(d) {
    iskm_recount_over_old_format("__axiom_bool__:box_ok:b1", d)
  })
}

///|
/// Two parts that match every host in `ids`, counted anew by a migration.
async fn iskm_recount(
  ids : Array[String],
  driver : &@driver.DatabaseDriver,
) -> Unit raise Error {
  let engine = MigrationEngine::new()
  let c1 = iskm_controller(engine, driver, iskm_every_schema(false), true)
  let tw = c1.test_writer(@test_support.TestCap::mint())
  for id in ids {
    let _ = tw.create_fact(
      "Box",
      Map([
        ("id", @driver.SqlValue::Text(id)),
        ("code", @driver.SqlValue::Text("x")),
      ]),
    )
  }
  for _ in 0..<2 {
    let _ = tw.create_fact(
      "Part",
      Map([
        ("code", @driver.SqlValue::Text("x")),
        ("ok", @driver.SqlValue::Bool(true)),
      ]),
    )
  }
  let c2 = iskm_controller(engine, driver, iskm_every_schema(true), false)
  assert_eq(iskm_migrate(engine, c2), "accepted")
  for id in ids {
    let key = @storage.internal_state_key(
      "box_ok",
      BooleanCounters(host_id=Some(id)),
    )
    assert_eq(
      (id, c2.get_global_value(key)),
      (id, Some(@driver.SqlValue::Text("{\"t\":2,\"m\":2}"))),
    )
  }
  assert_eq(iskm_state_rows(driver).length(), ids.length())
}

///|
async test "the counters a migration rebuilds are under the keys computations read, whatever the ids of the hosts" {
  let ids = ["b1", "b:1", "\\", "a\\0b", "1:x:", "b%", "é😀"]
  iskm_on_both("iskm_ids", async fn(driver) { iskm_recount(ids, driver) })
  // PostgreSQL stores no NUL.
  iskm_recount([..ids, "n\u{0}l"], @driver.SqliteDriver::open_memory())
}

///|
fn iskm_states_schema(second : String) -> @core.Schema raise @core.SchemaError {
  @core.Schema::new(entities=[
    @core.Entity::new("Ticket", properties=[
      @core.Property::string("title"),
      @core.Property::string(
        "status",
        nullable=true,
        computation=Some(
          @core.ComputationSpec::StateMachine(
            @core.StateMachineSpec::new(
              states=[
                @core.StateNodeSpec::new("pending"),
                @core.StateNodeSpec::new(second),
              ],
              transfers=[],
              initial_state="pending",
            ),
          ),
        ),
      ),
    ]),
  ])
}

///|
async fn iskm_rename_state(
  older : Bool,
  driver : &@driver.DatabaseDriver,
) -> String raise Error {
  let engine = MigrationEngine::new()
  let c1 = iskm_controller(engine, driver, iskm_states_schema("approved"), true)
  let _ = c1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Ticket",
      Map([
        ("id", @driver.SqlValue::Text("t1")),
        ("title", @driver.SqlValue::Text("a")),
      ]),
    )
  if older {
    let _ = driver.execute(
      "DELETE FROM \"_RealDictionary_\" WHERE \"key\" LIKE '__axiom_%'",
      [],
    )
    iskm_store_row(
      driver,
      "__axiom_sm__:Ticket.status:t1",
      "value_text",
      @driver.SqlValue::Text("approved"),
    )
  }
  let before = iskm_state_rows(driver)
  let c2 = iskm_controller(
    engine,
    driver,
    iskm_states_schema("accepted"),
    false,
  )
  let diff = engine.generate_migration_diff(c2)
  let outcome = try {
    let _ = engine.migrate(
      c2,
      options=MigrationOptions::new(
        approved_diff=Some(
          approve_migration_diff(
            diff,
            sm_test_build_decisions(
              diff,
              event_handler_ref="as_persisted",
              state_mappings=Map([
                ("Ticket.status", Map([("approved", Some("accepted"))])),
              ]),
            ),
          ),
        ),
        handlers=MigrationHandlers::new(
          event_rebuild=Map([
            (
              "as_persisted",
              fn(hctx) {
                Some(
                  @driver.SqlValue::Text(
                    hctx.persisted_state.unwrap_or("missing"),
                  ),
                )
              },
            ),
          ]),
        ),
      ),
    )
    "accepted"
  } catch {
    e => @debug.to_string(e)
  }
  if older {
    assert_eq(iskm_state_rows(driver), before)
  }
  outcome
}

///|
async test "renaming a state refuses a state machine under the older key format" {
  iskm_on_both("iskm_sm", async fn(d) {
    assert_eq(iskm_rename_state(false, d), "accepted")
  })
  iskm_on_both("iskm_sm_old", async fn(d) {
    iskm_assert_refused(iskm_rename_state(true, d))
  })
}

///|
/// Averages of a field of `Item`: over the items of a box under `avg:b`, over
/// all under `avg`. A callback takes the field, so that a migration rebuilds
/// them host by host. The later version averages another field.
fn iskm_means_schema(later : Bool) -> @core.Schema raise @core.SchemaError {
  let field = if later { "w" } else { "v" }
  let average = @core.ComputationSpec::Average(
    @core.AverageSpec::new(
      record_name="Item",
      value_field=field,
      callback_name=Some("take_" + field),
    ),
  )
  @core.Schema::compile([
    @core.SchemaModule::new(
      "iskm_means",
      entities=[
        @core.Entity::new("Box", properties=[
          @core.Property::string("code"),
          @core.Property::float("mean", nullable=true),
        ]),
        @core.Entity::new("Item", properties=[
          @core.Property::string("code"),
          @core.Property::float("v"),
          @core.Property::float("w"),
        ]),
      ],
      dictionaries=[@core.RealDictionary::new("all", @core.ScalarType::Float)],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("avg:b"),
          target=@core.BindingTarget::Property(record="Box", property="mean"),
          join_key=Some(
            @core.JoinKeySpec::equi_join([
              @core.KeyEquiJoinPair::new(
                source_property="code",
                host_property="code",
              ),
            ]),
          ),
          spec=average,
        ),
        @core.ComputationBinding::new(
          id=Some("avg"),
          target=@core.BindingTarget::Global("all"),
          spec=average,
        ),
      ],
    ),
  ])
}

///|
fn iskm_means_controller(
  driver : &@driver.DatabaseDriver,
  later : Bool,
) -> @runtime.Controller raise Error {
  let schema = iskm_means_schema(later)
  let cbs = @computations.ComputationCallbacks::new()
  for field in ["v", "w"] {
    cbs.register_average_callback("take_" + field, fn(rec) {
      match rec.get(field) {
        Some(@driver.SqlValue::Float(x)) => x
        _ => 0.0
      }
    })
  }
  @runtime.Controller::new(
    schema,
    driver,
    registry=@computations.builtin_computation_registry(
      schema,
      callbacks=Some(cbs),
    ),
    clock=@runtime.ManualClock::new(initial_ms=1_700_000_000_000L),
  )
}

///|
async fn iskm_put_in_box(
  ctrl : @runtime.Controller,
  code : String,
  v : Double,
) -> Unit raise Error {
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Item",
      Map([
        ("code", @driver.SqlValue::Text(code)),
        ("v", @driver.SqlValue::Float(v)),
        ("w", @driver.SqlValue::Float(v * 10.0)),
      ]),
    )
}

///|
/// The keys of the state computations keep, sorted.
async fn iskm_state_keys(
  driver : &@driver.DatabaseDriver,
) -> Array[String] raise Error {
  let keys = driver
    .query(
      "SELECT \"key\" FROM \"_RealDictionary_\" WHERE \"key\" LIKE '__axiom_%'",
      [],
    )
    .map(fn(r) { r.get("key").bind(@driver.SqlValue::as_text).unwrap() })
  keys.sort()
  keys
}

///|
/// How a migration rebuilds: in one transaction, or in short ones that take so
/// many hosts at a time.
let iskm_batch_sizes : Array[Int32?] = [None, Some(1), Some(2)]

///|
async test "a rebuild host by host keeps its state under the declared ids, in one transaction and in short ones" {
  for batch_size in iskm_batch_sizes {
    iskm_on_both("iskm_means", async fn(driver) {
      let engine = MigrationEngine::new()
      let c1 = iskm_means_controller(driver, false)
      let _ = engine.setup(c1, options=SetupMigrationOptions::install())
      let boxes = ["b:1", "b2", "b3"]
      for id in boxes {
        let _ = c1
          .test_writer(@test_support.TestCap::mint())
          .create_fact(
            "Box",
            Map([
              ("id", @driver.SqlValue::Text(id)),
              ("code", @driver.SqlValue::Text(id)),
            ]),
          )
      }
      iskm_put_in_box(c1, "b:1", 1.0)
      iskm_put_in_box(c1, "b:1", 3.0)
      iskm_put_in_box(c1, "b2", 5.0)
      let c2 = iskm_means_controller(driver, true)
      assert_eq(
        (batch_size, iskm_migrate(engine, c2, batch_size~)),
        (batch_size, "accepted"),
      )
      let expected = boxes.map(fn(id) {
        @storage.internal_state_key("avg:b", Average(host_id=Some(id)))
      })
      expected.push(@storage.internal_state_key("avg", Average(host_id=None)))
      expected.sort()
      assert_eq((batch_size, iskm_state_keys(driver)), (batch_size, expected))
      // The next event goes on from the state the migration left.
      iskm_put_in_box(c2, "b:1", 5.0)
      assert_eq(
        (batch_size, c2.get_global_value("all")),
        (batch_size, Some(@driver.SqlValue::Float(35.0))),
      )
      let means = c2
        .find_records("Box")
        .map(fn(r) { (r.id().unwrap(), r.get("mean")) })
      means.sort_by_key(fn(m) { m.0 })
      assert_eq(
        (batch_size, means),
        (
          batch_size,
          [
            ("b2", Some(@driver.SqlValue::Float(50.0))),
            ("b3", Some(@driver.SqlValue::Float(0.0))),
            ("b:1", Some(@driver.SqlValue::Float(30.0))),
          ],
        ),
      )
    })
  }
}

///|
/// Stores a row under `key`, whatever is there.
async fn iskm_plant(
  driver : &@driver.DatabaseDriver,
  owner : String,
  slot : @storage.InternalStateSlot,
) -> String raise Error {
  let key = @storage.internal_state_key(owner, slot)
  iskm_store_row(driver, key, "value_text", @driver.SqlValue::Text("x"))
  key
}

///|
/// The kinds of state a rebuild makes anew, one slot of each.
let iskm_rebuilt_kinds : Array[@storage.InternalStateSlot] = [
  JoinItem(host_id="h", link_id="l"),
  Sum(host_id=Some("h")),
  Average(host_id=Some("h")),
  BooleanCounters(host_id=Some("h")),
  Extremum(host_id=Some("h")),
  RealTime(part=LastTime, host_id=Some("h")),
  RealTime(part=NextTime, host_id=None),
  RealTime(part=Generation, host_id=Some("h")),
  ProjectionKey(canonical_key="k"),
  ProjectionSource(source_alias="s", source_id="i"),
]

///|
/// The kinds a rebuild leaves: what they hold is no function of the facts, or
/// is of a Transform, whose rows a rebuild compares with what it kept.
let iskm_kept_kinds : Array[@storage.InternalStateSlot] = [
  StateMachine(host_id=Some("h")),
  TransformSource(source_id="i"),
  TransformIndex,
  SequenceCounter(scope_json="[]"),
  Application(name="n"),
]

///|
async test "a rebuild takes the state of the kinds it makes anew, of its own computations, and nothing an application keeps" {
  for batch_size in iskm_batch_sizes {
    iskm_on_both("iskm_kinds", async fn(driver) {
      let engine = MigrationEngine::new()
      let c1 = iskm_means_controller(driver, false)
      let _ = engine.setup(c1, options=SetupMigrationOptions::install())
      // What the rebuild itself leaves: there is no box and no item.
      let expected = [@storage.internal_state_key("avg", Average(host_id=None))]
      for owner in ["avg:b", "avg", "avg:", "av", "AVG", "avg:b:h", "av_"] {
        for slot in iskm_rebuilt_kinds {
          let key = iskm_plant(driver, owner, slot)
          if !(owner is ("avg:b" | "avg")) {
            expected.push(key)
          }
        }
        for slot in iskm_kept_kinds {
          expected.push(iskm_plant(driver, owner, slot))
        }
      }
      let c2 = iskm_means_controller(driver, true)
      assert_eq(
        (batch_size, iskm_migrate(engine, c2, batch_size~)),
        (batch_size, "accepted"),
      )
      expected.sort()
      assert_eq((batch_size, iskm_state_keys(driver)), (batch_size, expected))
    })
  }
}

///|
/// The rows of `Out` are of the application, and later of a Transform of
/// `Src`; the entry `n` is of a Transform, and later an average. The ids of the
/// computations are `out` and `n`.
fn iskm_changing_controller(
  driver : &@driver.DatabaseDriver,
  later : Bool,
) -> @runtime.Controller raise Error {
  let transform = fn(callback : String) {
    @core.ComputationSpec::Transform(
      @core.TransformSpec::new(
        track=@core.TransformTrack::DataTrack(record_name="Src", attribute_query=[
          "v",
        ]),
        callback_name=callback,
      ),
    )
  }
  let bindings = [
    @core.ComputationBinding::new(
      id=Some("n"),
      target=@core.BindingTarget::Global("n"),
      spec=if later {
        Average(@core.AverageSpec::new(record_name="Src", value_field="v"))
      } else {
        transform("value")
      },
    ),
  ]
  if later {
    bindings.push(
      @core.ComputationBinding::new(
        id=Some("out"),
        target=@core.BindingTarget::Entity("Out"),
        spec=transform("copy"),
      ),
    )
  }
  let float = @core.Property::float("v", nullable=true)
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "iskm_changing",
      entities=[
        @core.Entity::new("Src", properties=[float]),
        @core.Entity::new("Out", properties=[float]),
      ],
      dictionaries=[@core.RealDictionary::new("n", @core.ScalarType::Float)],
      computation_bindings=bindings,
    ),
  ])
  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_transform_property("value", fn(_ctx, _host) {
    Some(@driver.SqlValue::Float(0.0))
  })
  cbs.register_transform_data("copy", fn(_ctx, rec) {
    [
      @computations.TransformRowOutput::entity(
        Map([("v", rec.get("v").unwrap_or(Null))]),
      ),
    ]
  })
  @runtime.Controller::new(
    schema,
    driver,
    registry=@computations.builtin_computation_registry(
      schema,
      callbacks=Some(cbs),
    ),
    clock=@runtime.ManualClock::new(initial_ms=1_700_000_000_000L),
  )
}

///|
async test "a Transform that takes over the rows of a record, and what replaces a Transform, start without the state of an earlier one" {
  iskm_on_both("iskm_changing", async fn(driver) {
    let engine = MigrationEngine::new()
    let c1 = iskm_changing_controller(driver, false)
    let _ = engine.setup(c1, options=SetupMigrationOptions::install())
    let writer = c1.test_writer(@test_support.TestCap::mint())
    let v = @driver.SqlValue::Float(4.0)
    let src = writer.create_fact("Src", Map([("v", v)])).id().unwrap()
    let expected = [
      @storage.internal_state_key("out", TransformSource(source_id=src)),
      @storage.internal_state_key("out", TransformIndex),
      @storage.internal_state_key("n", Average(host_id=None)),
    ]
    for owner in ["out", "n", "out:", "out:i", "OUT", "N"] {
      for slot in iskm_kept_kinds {
        let key = iskm_plant(driver, owner, slot)
        // `n` was on its target before and `out` was not.
        let taken = match owner {
          "n" => slot is (TransformSource(..) | TransformIndex)
          "out" => !(slot is SequenceCounter(..))
          _ => false
        }
        if !taken {
          expected.push(key)
        }
      }
    }
    let c2 = iskm_changing_controller(driver, true)
    assert_eq(iskm_migrate(engine, c2), "accepted")
    expected.sort()
    assert_eq(iskm_state_keys(driver), expected)
    assert_eq(c2.get_global_value("n"), Some(v))
    assert_eq(c2.find_records("Out").map(fn(r) { r.get("v") }), [Some(v)])
  })
}
