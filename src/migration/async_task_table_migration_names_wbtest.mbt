// The asynchronous engine refuses a task table name that is also the physical
// name of a framework table. The migration engine's four tables are framework
// tables of the same database; the asynchronous package names them by value
// because it cannot depend on this package, so this test checks that each of
// this package's table names is refused.

///|
async test "async task table collision: the migration engine's table names are refused as async task tables" {
  let names = [
    migration_lock_table_name,
    migration_manifest_table_name,
    migration_op_log_table_name,
    migration_run_state_table_name,
    migration_shadow_table_prefix + "Tk",
  ]
  let outcomes : Array[(String, String)] = []
  for name in names {
    let schema = @core.Schema::compile([
      @core.SchemaModule::new(
        "async_task_table_migration_names",
        entities=[
          @core.Entity::new("Shadow", properties=[
            @core.Property::string("name"),
          ]),
        ],
        computation_bindings=[
          @core.ComputationBinding::new(
            id=Some("shadow_async"),
            target=@core.BindingTarget::Entity("Shadow"),
            spec=@core.ComputationSpec::Custom(
              @core.CustomComputationSpec::new(
                name="shadow_async",
                async_config=Some(@core.AsyncConfig::new(task_record_name=name)),
              ),
            ),
          ),
        ],
      ),
    ])
    let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
    let ctrl = @computations.new_controller(schema, driver)
    let engine = @async_computations.AsyncComputationEngine::new()
    engine.register(
      @async_computations.AsyncComputationDef::new(
        "shadow_async",
        @runtime.ComputationTarget::Entity("Shadow"),
        config=@core.AsyncConfig::new(task_record_name=name),
        skip_setup_init=Some(true),
        compute=fn(_ctx, _id) {
          @async_computations.AsyncComputeOutcome::Async(
            args=Json::object(Map([])),
            freshness_key=None,
          )
        },
        async_return=fn(_rc, _args, _result) {
          @async_computations.AsyncReturnApplyResult::NoOp
        },
      ),
    )
    let attach_and_setup = async fn() -> Unit raise Error {
      engine.attach(ctrl)
      ctrl.setup()
    }
    let outcome = try {
      attach_and_setup()
      "accepted"
    } catch {
      @async_computations.AsyncError::InvalidConfiguration(_) => "rejected"
      _ => "other error"
    }
    driver.close()
    outcomes.push((name, outcome))
  }
  assert_eq(outcomes, names.map(fn(n) { (n, "rejected") }))
}
