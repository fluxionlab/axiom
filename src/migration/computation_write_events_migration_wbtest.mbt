// The migration's deletion audit sees every row a rebuilt computation deletes,
// whatever output the computation returns: the audit reads the events the
// storage layer reported for the writes made through the computation's
// context. A computation that deletes rows of its entity through the context
// and returns Skip must therefore need the same approval as one that says so.
//
// `Out(code)` is the target of the data-based transform `out_feed` over `Src`.
// Under the first schema its callback creates the rows `a` and `b` of `Out`
// through the context when the `Src` row is created; under the second it
// deletes every row of `Out` through the context. It never returns a row, so
// the transform itself writes nothing and its output is Skip.

///|
fn cwem_schema(version : String) -> @core.Schema raise Error {
  @core.Schema::compile([
    @core.SchemaModule::new(
      "computation_write_events_migration",
      entities=[
        @core.Entity::new("Src", properties=[@core.Property::string("code")]),
        @core.Entity::new("Out", properties=[@core.Property::string("code")]),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("out_feed"),
          target=@core.BindingTarget::Entity("Out"),
          version=Some(version),
          spec=@core.ComputationSpec::Transform(
            @core.TransformSpec::new(
              track=@core.TransformTrack::DataTrack(record_name="Src", attribute_query=[
                "code",
              ]),
              callback_name="out_feed",
            ),
          ),
        ),
      ],
    ),
  ])
}

///|
fn cwem_controller(
  version : String,
  driver : &@driver.DatabaseDriver,
) -> @runtime.Controller raise Error {
  let schema = cwem_schema(version)
  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_transform_data("out_feed", async fn(
    ctx,
    _src,
  ) -> Array[@computations.TransformRowOutput] raise @runtime.RuntimeError {
    let emitted : Array[@storage.RecordMutationEvent] = []
    if version == "1" {
      for code in ["a", "b"] {
        let _ = ctx.create_owned_entity(
          "Out",
          Map([("code", @driver.SqlValue::Text(code))]),
          emitted,
        )
      }
    } else {
      let _ = ctx.delete_owned_entity("Out", @storage.MatchExp::All, emitted)
    }
    []
  })
  @runtime.Controller::new(
    schema,
    driver,
    registry=@computations.builtin_computation_registry(
      schema,
      callbacks=Some(cbs),
    ),
  )
}

///|
/// Installs the first schema, then migrates to the second after approving the
/// change of `out_feed` and, for its deletions, the scope `approve` makes of the
/// ids the diff names. Returns the number of rows the diff names, whether the
/// migration was accepted, and the number of rows left.
async fn cwem_run(
  driver : &@driver.DatabaseDriver,
  approve : (Array[String]) -> Array[String],
) -> String raise Error {
  let engine = MigrationEngine::new()
  let ctrl_v1 = cwem_controller("1", driver)
  let _ = engine.setup(ctrl_v1, options=SetupMigrationOptions::install())
  let _ = ctrl_v1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Src", Map([("code", @driver.SqlValue::Text("s"))]))
  let before = ctrl_v1.find_records("Out").length()
  let ctrl_v2 = cwem_controller("2", driver)
  let diff = engine.generate_migration_diff(ctrl_v2)
  let mut named = 0
  let decisions : Array[MigrationDecision] = []
  for req in diff.required_decisions {
    match req {
      MigrationDecisionRequirement::Computation(id~, data_context~, ..) =>
        decisions.push(
          MigrationDecision::Computation(
            id~,
            data_context~,
            decision=ComputationDecisionKind::Changed,
            reason="rebuild",
          ),
        )
      MigrationDecisionRequirement::DestructiveScope(
        data_context~,
        record_name~,
        ids~,
        ..
      ) => {
        named = named + ids.length()
        decisions.push(
          MigrationDecision::DestructiveScope(
            data_context~,
            record_name~,
            ids=approve(ids),
            reason="approved",
          ),
        )
      }
      other => fail("unexpected requirement " + @debug.to_string(other))
    }
  }
  let outcome = try {
    let approved = approve_migration_diff(diff, decisions)
    let _ = engine.migrate(
      ctrl_v2,
      options=MigrationOptions::new(approved_diff=Some(approved)),
    )
    "accepted"
  } catch {
    MigrationError::DestructiveComputedOutput(..) => "refused"
    err => "raised " + @debug.to_string(err)
  }
  "rows=" +
  before.to_string() +
  " named=" +
  named.to_string() +
  " " +
  outcome +
  " left=" +
  ctrl_v1.find_records("Out").length().to_string()
}

///|
async fn cwem_on_both(
  label : String,
  expected : String,
  approve : (Array[String]) -> Array[String],
) -> Unit raise Error {
  let sqlite : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let on_sqlite = cwem_run(sqlite, approve)
  sqlite.close()
  let on_postgres = @driver.with_isolated_pg_db(
    "cwem_" + label,
    max_connections=6,
    async fn(pg) {
      let db : &@driver.DatabaseDriver = pg
      cwem_run(db, approve)
    },
  )
  assert_eq(
    "sqlite: " + on_sqlite + "\npostgres: " + on_postgres,
    "sqlite: " + expected + "\npostgres: " + expected,
  )
}

///|
async test "computation write events migration: rows a rebuilt computation deletes before Skip are named in the diff and approved" {
  cwem_on_both("named", "rows=2 named=2 accepted left=0", fn(ids) { ids })
}

///|
async test "computation write events migration: rows a rebuilt computation deletes before Skip are refused without approval" {
  cwem_on_both("refused", "rows=2 named=2 refused left=2", fn(_ids) { [] })
}
