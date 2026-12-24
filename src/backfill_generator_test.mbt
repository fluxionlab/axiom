// `Property::backfilled_by` names a function for the rows that are there when a
// migration adds the column. A row made later has the `default_value`, or
// nothing: the function is not asked.
//
// Runs on SQLite and on PostgreSQL.

///|
fn bfg_schema(added : @core.Property?) -> @core.Schema raise @core.SchemaError {
  let properties = [@core.Property::string("name")]
  if added is Some(property) {
    properties.push(property)
  }
  @core.Schema::compile([
    @core.SchemaModule::new("bfg", entities=[
      @core.Entity::new("Row", properties~),
    ]),
  ])
}

///|
/// Makes the row `a`, adds the column, makes the row `b`. Returns what the
/// plan says about the rows that are there, and both rows.
async fn bfg_run(
  driver : &@driver.DatabaseDriver,
  added : @core.Property,
) -> (String, String) raise Error {
  let engine = @migration.MigrationEngine::new()
  let create = async fn(ctrl : @runtime.Controller, name : String) {
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact("Row", Map([("name", @driver.SqlValue::Text(name))]))
  }
  let before = @computations.new_controller(bfg_schema(None), driver)
  let _ = engine.setup(
    before,
    options=@migration.SetupMigrationOptions::install(),
  )
  create(before, "a")
  let after = @computations.new_controller(bfg_schema(Some(added)), driver)
  let handlers = @migration.MigrationHandlers::new(
    default_generators=Map([
      (
        "from_name",
        (_record, _property, row, _now_ms) => {
          match row.get("name") {
            Some(Text(name)) => Text("made from " + name)
            _ => Null
          }
        },
      ),
    ]),
  )
  let diff = engine.generate_migration_diff(after, handlers~)
  let plan = engine.migrate(
    after,
    options=@migration.MigrationOptions::new(
      approved_diff=Some(@migration.approve_migration_diff(diff, [])),
      handlers~,
    ),
  )
  let shown = plan.fact_property_backfills
    .map(b => b.property_name + " " + b.default_value_json.stringify())
    .join(", ")
  create(after, "b")
  let rows = after.find_records("Row")
  let text = fn(row : @storage.Record, property : String) {
    match row.get(property) {
      Some(Text(value)) => value
      _ => "nothing"
    }
  }
  let shown_rows = ["a", "b"].map(name => {
    let tags = rows
      .iter()
      .filter(row => text(row, "name") == name)
      .map(row => text(row, "tag"))
      .collect()
    name + ": " + tags.join("/")
  })
  (shown, shown_rows.join(", "))
}

///|
let bfg_cases : Array[(String, @core.Property, String)] = [
  (
    "alone",
    @core.Property::string("tag").backfilled_by("from_name"),
    "a: made from a, b: nothing",
  ),
  (
    "beside a default",
    @core.Property::string(
      "tag",
      default_value=Some(@core.DefaultValueSpec::literal(Json::string("new"))),
    ).backfilled_by("from_name"),
    "a: made from a, b: new",
  ),
  (
    "beside a default, never null",
    @core.Property::string(
      "tag",
      nullable=false,
      default_value=Some(@core.DefaultValueSpec::literal(Json::string("new"))),
    ).backfilled_by("from_name"),
    "a: made from a, b: new",
  ),
]

///|
async fn bfg_check(
  what : String,
  driver : &@driver.DatabaseDriver,
  added : @core.Property,
  expected : String,
) -> Unit raise Error {
  let (shown, rows) = bfg_run(driver, added)
  assert_eq(
    what + ": " + shown,
    what + ": tag {\"tag\":\"BackfillGenerator\",\"name\":\"from_name\"}",
  )
  assert_eq(what + ": " + rows, what + ": " + expected)
}

///|
async test "a backfill generator gives a value to the rows that are there and to no others (sqlite)" {
  for item in bfg_cases {
    let (what, added, expected) = item
    let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
    bfg_check(what, driver, added, expected)
    driver.close()
  }
}

///|
async test "a backfill generator gives a value to the rows that are there and to no others (pg)" {
  for item in bfg_cases {
    let (what, added, expected) = item
    let _ : Unit = @driver.with_isolated_pg_db("bfg", max_connections=4, async fn(
      driver,
    ) {
      bfg_check(what, driver, added, expected)
    })
  }
}

///|
/// `Schema::compile` on a row whose `state` is kept by a machine declared apart from it, and
/// whose `tag` is computed where it is declared, with a generator on `backfilled`.
fn bfg_owned(backfilled : String) -> String {
  let column = fn(p : @core.Property) {
    if p.name == backfilled {
      p.backfilled_by("from_name")
    } else {
      p
    }
  }
  let lookup = @core.LookupSpec::new(
    pointer_property="name",
    target_entity="Row",
    projections=[
      @core.LookupProjectionField::new(
        host_property="tag",
        target_property="name",
      ),
    ],
  )
  let machine = @core.RecordStateMachineSpec::new(
    state_property="state",
    states=[@core.StateNodeSpec::new("open")],
    initial_state="open",
    transfers=[],
  )
  try {
    let _ = @core.Schema::compile([
      @core.SchemaModule::new(
        "bfg",
        entities=[
          @core.Entity::new("Row", properties=[
            column(@core.Property::string("name")),
            column(@core.Property::string("state")),
            column(
              @core.Property::string("tag", computation=Some(Lookup(lookup))),
            ),
          ]),
        ],
        computation_bindings=[
          @core.ComputationBinding::new(
            target=Property(record="Row", property="state"),
            spec=RecordStateMachine(machine),
          ),
        ],
      ),
    ])
    "compiles"
  } catch {
    ConflictingDeclaration(kind="Property", name~, detail~) if detail.contains(
        "backfilled by 'from_name'",
      ) => "refused: " + name
    err => @debug.to_string(err)
  }
}

///|
test "a column another declaration writes is not backfilled by a generator" {
  assert_eq(["name", "state", "tag", "none"].map(bfg_owned), [
    "compiles", "refused: Row.state", "refused: Row.tag", "compiles",
  ])
}
