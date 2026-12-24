// The state a computation keeps between events is stored under a key made of a
// kind of state, the computation's id and a sub-key. Two computations never
// share a key, whatever characters their ids and the ids of their hosts
// contain, and state stored under the older key format is never read as absent.
//
// Every scenario runs on SQLite and on PostgreSQL.

///|
fn isk_text(s : String) -> @driver.SqlValue {
  @driver.SqlValue::Text(s)
}

///|
fn isk_int(n : Int64) -> @driver.SqlValue {
  @driver.SqlValue::Int(n)
}

///|
fn isk_float(f : Double) -> @driver.SqlValue {
  @driver.SqlValue::Float(f)
}

///|
async fn isk_on_both(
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
async fn isk_property(
  ctrl : @runtime.Controller,
  entity : String,
  id : String,
  property : String,
) -> @driver.SqlValue? raise Error {
  ctrl
  .find_one(entity, @storage.MatchExp::Eq("id", isk_text(id)))
  .unwrap()
  .get(property)
}

///|
fn isk_average(
  id : String,
  target : @core.BindingTarget,
  field : String,
  relation? : String,
) -> @core.ComputationBinding {
  @core.ComputationBinding::new(
    id=Some(id),
    target~,
    spec=@core.ComputationSpec::Average(
      @core.AverageSpec::new(
        record_name="Score",
        value_field=field,
        property_name=relation,
      ),
    ),
  )
}

///|
/// `avg` on the host `b:h` and `avg:b` on the host `h`; `global` on the host
/// `dict_c:__global__` and the default id `global:dict_c`, which has no host.
fn isk_shared_key_schema() -> @core.Schema raise @core.SchemaError {
  let course = @core.Entity::new("Course", properties=[
    @core.Property::string("title"),
    @core.Property::float("avg_v", nullable=true),
    @core.Property::float("avg_w", nullable=true),
    @core.Property::float("avg_g", nullable=true),
  ])
  let score = @core.Entity::new("Score", properties=[
    @core.Property::float("v"),
    @core.Property::float("w"),
  ])
  let rel = @core.Relation::new(
    name=Some("CourseScores"),
    source="Score",
    source_property="course",
    target="Course",
    target_property="scores",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let on = fn(p : String) {
    @core.BindingTarget::Property(record="Course", property=p)
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "isk",
      entities=[course, score],
      relations=[rel],
      dictionaries=[
        @core.RealDictionary::new(
          "dict_c",
          @core.ScalarType::Float,
          computation=Some(
            @core.ComputationSpec::Average(
              @core.AverageSpec::new(record_name="Score", value_field="v"),
            ),
          ),
        ),
      ],
      computation_bindings=[
        isk_average("avg", on("avg_v"), "v", relation="scores"),
        isk_average("avg:b", on("avg_w"), "w", relation="scores"),
        isk_average("global", on("avg_g"), "w", relation="scores"),
      ],
    ),
  ])
}

///|
async fn isk_shared_key_scenario(
  hosts : Array[String],
  driver : &@driver.DatabaseDriver,
) -> Unit raise Error {
  let schema = isk_shared_key_schema()
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    registry=@computations.builtin_computation_registry(schema),
  )
  ctrl.setup()
  let tw = ctrl.test_writer(@test_support.TestCap::mint())
  for h in hosts {
    let _ = tw.create_fact(
      "Course",
      Map([("id", isk_text(h)), ("title", isk_text(h))]),
    )
  }
  // The average of each host is the average of its own scores, after each round.
  // Round r adds v = r to the first host and v = 100 r to the second, w = 10 v.
  for round in 1..<=3 {
    for at, h in hosts {
      let v = round.to_double() * (if at == 0 { 1.0 } else { 100.0 })
      let _ = tw.create_fact(
        "Score",
        Map([
          ("course", isk_text(h)),
          ("v", isk_float(v)),
          ("w", isk_float(v * 10.0)),
        ]),
      )
    }
    let mean = (round + 1).to_double() / 2.0
    for at, h in hosts {
      let v = mean * (if at == 0 { 1.0 } else { 100.0 })
      assert_eq(
        (
          round,
          isk_property(ctrl, "Course", h, "avg_v"),
          isk_property(ctrl, "Course", h, "avg_w"),
          isk_property(ctrl, "Course", h, "avg_g"),
        ),
        (
          round,
          Some(isk_float(v)),
          Some(isk_float(v * 10.0)),
          Some(isk_float(v * 10.0)),
        ),
      )
    }
    assert_eq(
      (round, ctrl.get_global_value("dict_c")),
      (round, Some(isk_float(mean * 101.0 / 2.0))),
    )
  }
}

///|
async test "computations `avg` and `avg:b` keep separate state on hosts whose ids contain the separator" {
  isk_on_both("isk_avg", async fn(d) {
    isk_shared_key_scenario(["b:h", "h"], d)
  })
}

///|
async test "computations `global` and `global:dict_c` keep separate state" {
  isk_on_both("isk_global", async fn(d) {
    isk_shared_key_scenario(["dict_c:__global__", "h"], d)
  })
}

///|
async test "computations keep separate state on hosts with ordinary ids" {
  isk_on_both("isk_plain", async fn(d) {
    isk_shared_key_scenario(["h1", "h2"], d)
  })
}

///|
/// One computation of each kind that keeps state, all fed by `Item`.
fn isk_kinds_schema() -> @core.Schema raise @core.SchemaError {
  let item = @core.Entity::new("Item", properties=[
    @core.Property::string("tag"),
    @core.Property::int("v"),
    @core.Property::boolean("ok"),
    @core.Property::int("no", nullable=true),
    @core.Property::boolean("late", nullable=true),
  ])
  let line = @core.Entity::new("Line", properties=[
    @core.Property::string("src"),
    @core.Property::int("v"),
  ])
  let slot = @core.Entity::new("Slot", properties=[
    @core.Property::string("tag"),
    @core.Property::int("v"),
  ])
  let dict = fn(name : String, ty : @core.ScalarType) {
    @core.RealDictionary::new(name, ty)
  }
  let bind = fn(
    id : String,
    target : @core.BindingTarget,
    spec : @core.ComputationSpec,
  ) {
    @core.ComputationBinding::new(id=Some(id), target~, spec~)
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "isk_kinds",
      entities=[item, line, slot],
      dictionaries=[
        dict("d_avg", @core.ScalarType::Float),
        dict("d_every", @core.ScalarType::Boolean),
        dict("d_max", @core.ScalarType::Int),
        dict("d_state", @core.ScalarType::String),
      ],
      computation_bindings=[
        bind(
          "k_avg",
          @core.BindingTarget::Global("d_avg"),
          @core.ComputationSpec::Average(
            @core.AverageSpec::new(record_name="Item", value_field="v"),
          ),
        ),
        bind(
          "k_every",
          @core.BindingTarget::Global("d_every"),
          @core.ComputationSpec::Every(
            @core.EverySpec::new(
              record_name="Item",
              match_exp=Some(
                @core.BoolExp::atom(
                  "ok",
                  @core.MatchOp::eq(Json::boolean(true)),
                ),
              ),
            ),
          ),
        ),
        bind(
          "k_max",
          @core.BindingTarget::Global("d_max"),
          @core.ComputationSpec::Max(
            @core.MaxSpec::new(record_name="Item", value_field="v"),
          ),
        ),
        bind(
          "k_state",
          @core.BindingTarget::Global("d_state"),
          @core.ComputationSpec::StateMachine(
            @core.StateMachineSpec::new(
              states=[
                @core.StateNodeSpec::new("idle"),
                @core.StateNodeSpec::new("busy"),
                @core.StateNodeSpec::new("full"),
              ],
              initial_state="idle",
              transfers=[
                @core.StateTransferSpec::new(
                  current="idle",
                  next="busy",
                  trigger_record="Item",
                  target_id_path="id",
                ),
                @core.StateTransferSpec::new(
                  current="busy",
                  next="full",
                  trigger_record="Item",
                  target_id_path="id",
                ),
              ],
            ),
          ),
        ),
        bind(
          "k_late",
          @core.BindingTarget::Property(record="Item", property="late"),
          @core.ComputationSpec::RealTime(
            @core.RealTimeSpec::new(
              callback_name="late",
              attribute_query=["v"],
              next_recompute_name=Some("late_next"),
            ),
          ),
        ),
        bind(
          "k_no",
          @core.BindingTarget::Property(record="Item", property="no"),
          @core.ComputationSpec::ScopedSequence(
            @core.ScopedSequenceSpec::new(name="item_no", scope=[
              @core.ScopedSequenceScopeItem::ScalarScope(
                name="tag",
                scalar_type=@core.ScalarType::String,
                path="tag",
              ),
            ]),
          ),
        ),
        bind(
          "k_line",
          @core.BindingTarget::Entity("Line"),
          @core.ComputationSpec::Transform(
            @core.TransformSpec::new(
              track=@core.TransformTrack::DataTrack(record_name="Item", attribute_query=[
                "v",
              ]),
              callback_name="line",
            ),
          ),
        ),
        bind(
          "k_slot",
          @core.BindingTarget::Entity("Slot"),
          @core.ComputationSpec::KeyedProjection(
            @core.KeyedProjectionSpec::new(
              sources=[
                @core.KeyedProjectionSourceSpec::new(
                  alias_name="items",
                  record_name="Item",
                  attribute_query=["tag", "v"],
                ),
              ],
              key_properties=["tag"],
              callback_name="slot",
            ),
          ),
        ),
      ],
    ),
  ])
}

///|
fn isk_kinds_controller(
  schema : @core.Schema,
  driver : &@driver.DatabaseDriver,
) -> @runtime.Controller {
  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_realtime_value("late", fn(_ctx, now_ms, _deps) {
    @driver.SqlValue::Bool(now_ms > 5000L)
  })
  cbs.register_realtime_next("late_next", fn(_ctx, now_ms, _deps) {
    Some(now_ms + 1000L)
  })
  cbs.register_transform_data("line", fn(_ctx, rec) {
    [
      @computations.TransformRowOutput::entity(
        Map([
          ("src", isk_text(rec.id().unwrap_or(""))),
          ("v", rec.get("v").unwrap_or(isk_int(0L))),
        ]),
      ),
    ]
  })
  cbs.register_keyed_projection("slot", fn(_ctx, _alias, rec, _deps) {
    [
      @computations.TransformRowOutput::entity(
        Map([
          ("tag", rec.get("tag").unwrap_or(isk_text(""))),
          ("v", rec.get("v").unwrap_or(isk_int(0L))),
        ]),
      ),
    ]
  })
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    clock=@runtime.ManualClock::new(initial_ms=1000L),
    registry=@computations.builtin_computation_registry(
      schema,
      callbacks=Some(cbs),
    ),
  )
  @async_computations.ScheduledTriggerEngine::new(schema).attach(ctrl)
  ctrl
}

///|
/// Everything stored, in one comparable text.
async fn isk_dump(driver : &@driver.DatabaseDriver) -> String raise Error {
  let out = StringBuilder()
  for
    q in [
      "SELECT \"key\", \"value_type\", \"value_int\", \"value_float\", \"value_text\" FROM \"_RealDictionary_\" ORDER BY \"key\"",
      "SELECT * FROM \"Item\" ORDER BY \"id\"", "SELECT * FROM \"Line\" ORDER BY \"id\"",
      "SELECT * FROM \"Slot\" ORDER BY \"id\"",
    ] {
    for row in driver.query(q, []) {
      out.write_string(@debug.to_string(row.values))
      out.write_string("\n")
    }
  }
  out.to_string()
}

///|
/// The state left by a run of the older version: `value` under `key`, and no
/// state of the current format.
async fn isk_store_old_format(
  driver : &@driver.DatabaseDriver,
  key : String,
  column : String,
  value : @driver.SqlValue,
) -> Unit raise Error {
  let d = driver.dialect()
  let _ = driver.execute(
    "DELETE FROM \"_RealDictionary_\" WHERE \"key\" LIKE " +
    d.placeholder(1) +
    " OR \"key\" = " +
    d.placeholder(2),
    [isk_text("__axiom_state__:%"), isk_text(key)],
  )
  let _ = driver.execute(
    "INSERT INTO \"_RealDictionary_\" (\"key\", \"value_type\", \"" +
    column +
    "\") VALUES (" +
    d.placeholder(1) +
    ", " +
    d.placeholder(2) +
    ", " +
    d.placeholder(3) +
    ")",
    [
      isk_text(key),
      isk_text(if column == "value_int" { "int" } else { "text" }),
      value,
    ],
  )
}

///|
/// Stores one item, replaces the state by what the older version would have
/// left, and runs `act` on a controller that was never set up, as a second
/// process may be. It must fail, name the format, and change nothing.
async fn isk_old_format_scenario(
  key : String,
  column : String,
  value : @driver.SqlValue,
  act : async (@runtime.TestWriter) -> Unit raise Error,
  driver : &@driver.DatabaseDriver,
) -> Unit raise Error {
  let schema = isk_kinds_schema()
  let first = isk_kinds_controller(schema, driver)
  first.setup()
  let _ = first
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Item",
      Map([
        ("id", isk_text("i1")),
        ("tag", isk_text("x")),
        ("v", isk_int(1L)),
        ("ok", @driver.SqlValue::Bool(true)),
      ]),
    )
  isk_store_old_format(driver, key, column, value)
  let before = isk_dump(driver)
  let second = isk_kinds_controller(schema, driver)
  let outcome = try {
    act(second.test_writer(@test_support.TestCap::mint()))
    "accepted"
  } catch {
    e => @debug.to_string(e)
  }
  if !outcome.contains("older key format") || !outcome.contains("upgrade") {
    fail("state under " + key + " was not refused: " + outcome)
  }
  assert_eq(isk_dump(driver), before)
}

///|
async fn isk_create_second_item(tw : @runtime.TestWriter) -> Unit raise Error {
  let _ = tw.create_fact(
    "Item",
    Map([
      ("id", isk_text("i2")),
      ("tag", isk_text("x")),
      ("v", isk_int(2L)),
      ("ok", @driver.SqlValue::Bool(true)),
    ]),
  )
}

///|
async fn isk_change_first_item(tw : @runtime.TestWriter) -> Unit raise Error {
  let _ = tw.update_fact(
    "Item",
    @storage.MatchExp::Eq("id", isk_text("i1")),
    Map([("v", isk_int(7L)), ("tag", isk_text("y"))]),
  )
}

///|
async test "a sequence counter stored under the older key format stops the next number" {
  isk_on_both("isk_old_seq", async fn(d) {
    isk_old_format_scenario(
      "__axiom_seq__:item_no:[[\"tag\",\"string\",\"x\"]]",
      "value_int",
      isk_int(41L),
      isk_create_second_item,
      d,
    )
  })
}

///|
async test "an average stored under the older key format stops the next change" {
  isk_on_both("isk_old_avg", async fn(d) {
    isk_old_format_scenario(
      "__axiom_avg__:k_avg:__global__",
      "value_text",
      isk_text("{\"sum\":1,\"count\":1}"),
      isk_create_second_item,
      d,
    )
  })
}

///|
async test "boolean counters stored under the older key format stop the next change" {
  isk_on_both("isk_old_bool", async fn(d) {
    isk_old_format_scenario(
      "__axiom_bool__:k_every:__global__",
      "value_text",
      isk_text("{\"t\":1,\"m\":1}"),
      isk_create_second_item,
      d,
    )
  })
}

///|
async test "an extremum stored under the older key format stops the next change" {
  isk_on_both("isk_old_ext", async fn(d) {
    isk_old_format_scenario(
      "__axiom_ext__:k_max:__global__",
      "value_text",
      isk_text("{\"s\":\"empty\"}"),
      isk_create_second_item,
      d,
    )
  })
}

///|
async test "a state machine stored under the older key format does not start over" {
  isk_on_both("isk_old_sm", async fn(d) {
    isk_old_format_scenario(
      "__axiom_sm__:k_state:__global__",
      "value_text",
      isk_text("busy"),
      isk_create_second_item,
      d,
    )
  })
}

///|
async test "each part of real-time state stored under the older key format stops the next change" {
  for part in [("last", 1000L), ("next", 2000L), ("gen", 9L)] {
    isk_on_both("isk_old_rt_" + part.0, async fn(d) {
      isk_old_format_scenario(
        "__axiom_rt__:k_late:i1:" + part.0,
        "value_int",
        isk_int(part.1),
        isk_change_first_item,
        d,
      )
    })
  }
}

///|
async test "derived rows tracked under the older key format are not derived again" {
  isk_on_both("isk_old_tf", async fn(d) {
    isk_old_format_scenario(
      "__axiom_tf__:k_line:i1",
      "value_text",
      isk_text("[]"),
      isk_change_first_item,
      d,
    )
  })
  isk_on_both("isk_old_tf_idx", async fn(d) {
    isk_old_format_scenario(
      "__axiom_tf_idx__:k_line",
      "value_text",
      isk_text("[\"i1\"]"),
      isk_create_second_item,
      d,
    )
  })
}

///|
async test "projection sources tracked under the older key format stop the next change" {
  isk_on_both("isk_old_kp", async fn(d) {
    isk_old_format_scenario(
      "__axiom_kp_src__:k_slot:items:i1",
      "value_text",
      isk_text("[]"),
      isk_change_first_item,
      d,
    )
  })
}

///|
async test "the settlement marker of an external process is not state of the older format" {
  isk_on_both("isk_ep", async fn(d) {
    let schema = isk_kinds_schema()
    let ctrl = isk_kinds_controller(schema, d)
    ctrl.setup()
    isk_store_old_format(
      d,
      "__axiom_ep_settled__:render:i1",
      "value_text",
      isk_text("1:succeeded"),
    )
    isk_create_second_item(ctrl.test_writer(@test_support.TestCap::mint()))
    assert_eq(
      ctrl.get_global_value("__axiom_ep_settled__:render:i1"),
      Some(isk_text("1:succeeded")),
    )
  })
}

///|
/// Rows under the older key format that belong to no computation of
/// `isk_kinds_schema`: of one that is gone, and under a key an application
/// chose.
let isk_orphans : Array[String] = ["__axiom_avg__:gone:h", "__axiom_custom:x"]

///|
async fn isk_store_orphan(
  driver : &@driver.DatabaseDriver,
  key : String,
) -> Unit raise Error {
  let _ = driver.execute(
    "INSERT INTO \"_RealDictionary_\" (\"key\", \"value_type\", \"value_text\") VALUES (" +
    driver.dialect().placeholder(1) +
    ", 'text', 'x')",
    [isk_text(key)],
  )
}

///|
async fn isk_refused(act : async () -> Unit raise Error) -> Unit raise Error {
  let outcome = css_outcome(act)
  if !outcome.contains("older key format") || !outcome.contains("upgrade") {
    fail("not refused: " + outcome)
  }
}

///|
async test "while a row nobody claims is under the older key format, no computation reads or writes its state" {
  for key in isk_orphans {
    isk_on_both("isk_orphan", async fn(driver) {
      let schema = isk_kinds_schema()
      // Set up over the row: the computations of the whole database start.
      @storage.ERStorage::new(schema, driver.dialect()).setup(driver)
      isk_store_orphan(driver, key)
      let empty = isk_dump(driver)
      let first = isk_kinds_controller(schema, driver)
      isk_refused(() => first.setup())
      assert_eq(isk_dump(driver), empty)
      // The same controller goes on once the row is gone, and with it state
      // of the current format.
      let _ = driver.execute("DELETE FROM \"_RealDictionary_\"", [])
      first.setup()
      let tw = first.test_writer(@test_support.TestCap::mint())
      let _ = tw.create_fact(
        "Item",
        Map([
          ("id", isk_text("i1")),
          ("tag", isk_text("x")),
          ("v", isk_int(1L)),
          ("ok", @driver.SqlValue::Bool(true)),
        ]),
      )
      // A second process, never set up, meets the row beside current state.
      isk_store_orphan(driver, key)
      let before = isk_dump(driver)
      let second = isk_kinds_controller(schema, driver)
      let tw = second.test_writer(@test_support.TestCap::mint())
      isk_refused(() => isk_create_second_item(tw))
      isk_refused(() => isk_change_first_item(tw))
      // So do those who reserve numbers, with a controller and without.
      let sequence = schema
        .resolved_bindings()
        .iter()
        .filter_map(binding => {
          match binding.spec {
            ScopedSequence(spec) => Some(spec)
            _ => None
          }
        })
        .head()
        .unwrap()
      let handle = @computations.ScopedSequenceHandle::new(
        "k_no",
        @runtime.ComputationTarget::Property(entity="Item", property="no"),
        sequence,
      )
      let scope = handle.encode_scope_key(Map([("tag", isk_text("x"))]))
      isk_refused(async fn() raise Error {
        let _ = @computations.reserve_sequence_range(second, sequence, scope, 1)
      })
      isk_refused(async fn() raise Error {
        let _ = handle.reserve_sequence_range(
          @storage.ERStorage::new(schema, driver.dialect()),
          driver,
          scope,
          1,
        )
      })
      assert_eq(isk_dump(driver), before)
      // Without the row all of it goes through.
      let _ = driver.execute(
        "DELETE FROM \"_RealDictionary_\" WHERE \"key\" = " +
        driver.dialect().placeholder(1),
        [isk_text(key)],
      )
      isk_create_second_item(tw)
      isk_change_first_item(tw)
      assert_eq(
        @computations.reserve_sequence_range(second, sequence, scope, 1).values(),
        [3L],
      )
    })
  }
}
