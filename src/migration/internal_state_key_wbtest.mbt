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
) -> String {
  try {
    let diff = engine.generate_migration_diff(ctrl)
    let approved = approve_migration_diff(
      diff,
      exec_test_build_decisions(
        diff,
        seq_seed_mode_override=seq_seed_mode,
        comp_overrides~,
      ),
    )
    let _ = engine.migrate(
      ctrl,
      options=MigrationOptions::new(approved_diff=Some(approved)),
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
                  @core.MatchOp::Eq(Json::boolean(true)),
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
