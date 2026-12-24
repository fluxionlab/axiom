// The id of a computation names the state it keeps and the timers it sets, so
// no two computations of a controller have one id. A handle registered directly
// on a target no binding declares goes by the id it reports; that id must be
// nobody else's, and is checked before the controller writes a row.

///|
fn taken_id_handle(id : String, entity : String) -> &@runtime.ComputationHandle {
  OwnerProbeHandle::{
    handle_id: id,
    reported: @runtime.ComputationTarget::Entity(entity),
    other: None,
    calls: Ref(0),
    write_entity: entity,
  }
}

///|
/// With `handles` registered beside the computation `declared_on_shadow`, on a
/// database that is set up: what `setup` and what a write of a controller that
/// was never set up come to, and the rows of `Acct` and `Shadow` after each.
async fn taken_id_run(
  handles : Array[&@runtime.ComputationHandle],
  driver : &@driver.DatabaseDriver,
) -> Array[(String, Int32, Int32)] raise Error {
  let schema = owner_probe_entity_schema()
  @storage.ERStorage::new(schema, driver.dialect()).setup(driver)
  let out = []
  for with_setup in [false, true] {
    let ctrl = @runtime.Controller::new(schema, driver, @kernel.Cap::mint())
    ctrl.register_custom_computation_factory("probe", fn(id, _target, _spec) {
      taken_id_handle(id, "Shadow")
    })
    for handle in handles {
      ctrl.register_computation(@kernel.Cap::mint(), handle)
    }
    let outcome = try {
      if with_setup {
        ctrl.setup()
      } else {
        let _ = ctrl
          .test_writer(@test_support.TestCap::mint())
          .create_fact(
            "Acct",
            Map([("name", @driver.SqlValue::Text("written by the test"))]),
          )
      }
      "accepted"
    } catch {
      @runtime.RuntimeError::DuplicateComputation(id) => "taken: " + id
      e => Debug::to_repr(e).to_string()
    }
    out.push(
      (
        outcome,
        ctrl.find_records("Acct").length(),
        ctrl.find_records("Shadow").length(),
      ),
    )
  }
  out
}

///|
async test "a handle on an undeclared target takes no id of another computation, and nothing is written" {
  let cases : Array[
    (Array[&@runtime.ComputationHandle], Array[(String, Int32, Int32)]),
  ] = [
    // The id a binding declares.
    (
      [taken_id_handle("declared_on_shadow", "Acct")],
      [("taken: declared_on_shadow", 0, 0), ("taken: declared_on_shadow", 0, 0)],
    ),
    // The id of another such handle.
    (
      [
        taken_id_handle("mine", "Acct"),
        taken_id_handle("mine", "_InteractionEvent_"),
      ],
      [("taken: mine", 0, 0), ("taken: mine", 0, 0)],
    ),
    // One of its own: the fact is written, and `setup` runs both computations.
    (
      [taken_id_handle("mine", "Acct")],
      [("accepted", 1, 0), ("accepted", 2, 1)],
    ),
    // In place of the declared one it goes by the declared id, so what it
    // reports is free for another.
    (
      [taken_id_handle("mine", "Shadow"), taken_id_handle("mine", "Acct")],
      [("accepted", 1, 0), ("accepted", 2, 1)],
    ),
  ]
  for i, case in cases {
    let (handles, expected) = case
    let sqlite : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
    assert_eq((i, taken_id_run(handles, sqlite)), (i, expected))
    sqlite.close()
    let _ : Unit = @driver.with_isolated_pg_db("taken_id", async fn(pg) {
      let driver : &@driver.DatabaseDriver = pg
      assert_eq((i, taken_id_run(handles, driver)), (i, expected))
    })
  }
}

///|
/// The registry alone. Where no handle takes the place of `declared_on_shadow` and there is no
/// factory for it, the id is still the binding's; two handles with one id of their own are told
/// once all that is declared can be built.
test "the registry gives out no id twice" {
  let resolve = fn(
    registry : @runtime.ComputationRegistry,
    handles : Array[&@runtime.ComputationHandle],
  ) raise Error {
    for handle in handles {
      registry.register_handle(@kernel.Cap::mint(), handle)
    }
    registry
    .resolve_schema_handles(owner_probe_entity_schema())
    .map(handle => handle.id()) catch {
      @runtime.RuntimeError::DuplicateComputation(id) => ["taken: " + id]
      e => raise e
    }
  }
  assert_eq(
    [
      resolve(@runtime.ComputationRegistry::new(), [
        taken_id_handle("declared_on_shadow", "Acct"),
      ]),
      resolve(idle_computations(), [
        taken_id_handle("mine", "Acct"),
        taken_id_handle("mine", "_InteractionEvent_"),
      ]),
      resolve(@runtime.ComputationRegistry::new(), [
        taken_id_handle("mine", "Shadow"),
        taken_id_handle("yours", "Shadow"),
      ]),
      resolve(@runtime.ComputationRegistry::new(), [
        taken_id_handle("mine", "Acct"),
        taken_id_handle("yours", "Shadow"),
      ]),
    ],
    [
      ["taken: declared_on_shadow"],
      ["taken: mine"],
      ["taken: declared_on_shadow"],
      ["mine", "declared_on_shadow"],
    ],
  )
}
