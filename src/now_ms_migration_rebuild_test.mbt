// `DefaultValueSpec::NowMs` on rows that computations insert while a schema
// migration rebuilds them. Without a `batch_size`, the rebuild of every plan
// item runs inside one migration transaction; every row inserted there gets one
// value, the `Controller` clock reading taken when the transaction started,
// however far the clock moves during the rebuild.

///|
fn nmr_text(s : String) -> @driver.SqlValue {
  @driver.SqlValue::Text(s)
}

///|
fn nmr_source() -> @core.Entity {
  @core.Entity::new("NmrSource", properties=[
    @core.Property::string("code"),
    @core.Property::string("label"),
  ])
}

///|
fn nmr_projection(name : String) -> @core.Entity {
  @core.Entity::new(name, properties=[
    @core.Property::string("code"),
    @core.Property::string("label"),
    @core.Property::int(
      "stamped_at",
      nullable=true,
      default_value=Some(@core.DefaultValueSpec::NowMs),
    ),
  ])
}

///|
fn nmr_binding(
  id : String,
  target : String,
  callback : String,
) -> @core.ComputationBinding {
  @core.ComputationBinding::new(
    id=Some(id),
    target=@core.BindingTarget::Entity(target),
    spec=@core.ComputationSpec::Transform(
      @core.TransformSpec::new(
        track=@core.TransformTrack::DataTrack(record_name="NmrSource", attribute_query=[
          "code", "label",
        ]),
        callback_name=callback,
      ),
    ),
  )
}

///|
/// Renders `<entity>:<code>=<stamped_at>` for every row of both projections,
/// sorted by code unit.
async fn nmr_rows(ctrl : @runtime.Controller) -> String {
  let parts : Array[String] = []
  for name in ["NmrFirst", "NmrSecond"] {
    for r in ctrl.find_records(name) {
      let stamp = match r.get("stamped_at") {
        Some(@driver.SqlValue::Int(i)) => i.to_string()
        _ => "NULL"
      }
      let code = match r.get("code") {
        Some(@driver.SqlValue::Text(t)) => t
        _ => "?"
      }
      parts.push(name + ":" + code + "=" + stamp)
    }
  }
  parts.sort_by(fn(a, b) {
    let n = if a.length() < b.length() { a.length() } else { b.length() }
    for i in 0..<n {
      let c = a[i].to_int().compare(b[i].to_int())
      if c != 0 {
        return c
      }
    }
    a.length().compare(b.length())
  })
  parts.join(";")
}

///|
async fn nmr_run(drv : &@driver.DatabaseDriver) -> Unit {
  let clock = @runtime.ManualClock::new(initial_ms=30_000L)
  let schema_v1 = @core.Schema::compile([
    @core.SchemaModule::new("nmr_mod", entities=[nmr_source()]),
  ])
  let ctrl_v1 = @runtime.Controller::new(schema_v1, drv, clock~)
  let engine = @migration.MigrationEngine::new()
  let _ = engine.setup(
    ctrl_v1,
    options=@migration.SetupMigrationOptions::install(),
  )
  for code in ["a", "b"] {
    let _ = ctrl_v1
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "NmrSource",
        Map([("code", nmr_text(code)), ("label", nmr_text("l-" + code))]),
      )
  }
  let schema_v2 = @core.Schema::compile([
    @core.SchemaModule::new(
      "nmr_mod",
      entities=[
        nmr_source(),
        nmr_projection("NmrFirst"),
        nmr_projection("NmrSecond"),
      ],
      computation_bindings=[
        nmr_binding("nmr_first", "NmrFirst", "nmr_first_rows"),
        nmr_binding("nmr_second", "NmrSecond", "nmr_second_rows"),
      ],
    ),
  ])
  let cbs = @computations.ComputationCallbacks::new()
  let project = fn(rec : @storage.Record) {
    // The clock moves on while the migration transaction rebuilds each row.
    clock.advance(100L)
    [
      @computations.TransformRowOutput::entity(
        Map([
          ("code", rec.get("code").unwrap_or(@driver.SqlValue::Null)),
          ("label", rec.get("label").unwrap_or(@driver.SqlValue::Null)),
        ]),
      ),
    ]
  }
  cbs.register_transform_data("nmr_first_rows", fn(_ctx, rec) { project(rec) })
  cbs.register_transform_data("nmr_second_rows", fn(_ctx, rec) { project(rec) })
  let ctrl_v2 = @runtime.Controller::new(
    schema_v2,
    drv,
    clock~,
    registry=@computations.builtin_computation_registry(
      schema_v2,
      callbacks=Some(cbs),
    ),
  )
  let diff = engine.generate_migration_diff(ctrl_v2)
  let decisions : Array[@migration.MigrationDecision] = []
  for req in diff.required_decisions {
    match req {
      @migration.MigrationDecisionRequirement::Computation(
        id~,
        data_context~,
        recommended_decision=_,
        ..
      ) =>
        decisions.push(
          @migration.MigrationDecision::Computation(
            id~,
            data_context~,
            decision=@migration.ComputationDecisionKind::Changed,
            reason="rebuild both projections",
          ),
        )
      other => fail("unexpected requirement: " + @debug.to_string(other))
    }
  }
  assert_eq(decisions.length(), 2)
  let approved = @migration.approve_migration_diff(diff, decisions)
  // The clock has not moved since the source rows were written: 30000 is the
  // reading the migration transaction takes when it starts.
  let _ = engine.migrate(
    ctrl_v2,
    options=@migration.MigrationOptions::new(approved_diff=Some(approved)),
  )
  // Two rebuilt items with two rows each; the clock advanced four times.
  assert_eq(ctrl_v2.now_ms(), 30_400L)
  assert_eq(
    nmr_rows(ctrl_v2),
    "NmrFirst:a=30000;NmrFirst:b=30000;NmrSecond:a=30000;NmrSecond:b=30000",
  )
}

///|
async test "NowMs on rows rebuilt in one migration transaction (sqlite)" {
  let drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  nmr_run(drv)
  drv.close()
}

///|
async test "NowMs on rows rebuilt in one migration transaction (pg)" {
  let _ : Unit = @driver.with_isolated_pg_db("nmr_rebuild", max_connections=6, async fn(
    pg,
  ) {
    let drv : &@driver.DatabaseDriver = pg
    nmr_run(drv)
  })
}
