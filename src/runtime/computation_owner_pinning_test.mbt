// The owner of every write a computation performs through its context is the
// computation's target. A handle that a factory builds for a schema binding is
// application code: the target it reports must be checked against the binding
// once, and the kernel must keep its own copy of the checked value, so that
// nothing the application does afterwards changes what the handle may write.

///|
/// A handle whose reported target the test controls: `Constant` always reports
/// `reported`; `FirstThenOther` reports `reported` on the first call and `other`
/// on every later call. On its full computation it creates one row of
/// `write_entity` through its context.
priv struct OwnerProbeHandle {
  handle_id : String
  reported : @runtime.ComputationTarget
  other : @runtime.ComputationTarget?
  calls : Ref[Int32]
  write_entity : String
}

///|
impl @runtime.ComputationHandle for OwnerProbeHandle with fn id(self) {
  self.handle_id
}

///|
impl @runtime.ComputationHandle for OwnerProbeHandle with fn target(self) {
  self.calls.val = self.calls.val + 1
  match self.other {
    Some(other) if self.calls.val > 1 => other
    _ => self.reported
  }
}

///|
impl @runtime.ComputationHandle for OwnerProbeHandle with fn kind(_self) {
  @runtime.ComputationKind::DataBased
}

///|
impl @runtime.ComputationHandle for OwnerProbeHandle with fn data_dep_sources(
  _self,
) {
  []
}

///|
impl @runtime.ComputationHandle for OwnerProbeHandle with fn event_dep_sources(
  _self,
) {
  []
}

///|
impl @runtime.ComputationHandle for OwnerProbeHandle with fn plan_incremental(
  _self,
  _ev,
) {
  @runtime.IncrementalPlan::Skip("owner probe")
}

///|
impl @runtime.ComputationHandle for OwnerProbeHandle with fn resolve_target_ids(
  _self,
  _ctx,
  _ev,
) {
  []
}

///|
impl @runtime.ComputationHandle for OwnerProbeHandle with fn compute_full(
  self,
  ctx,
  _id,
) {
  let emitted : Array[@storage.RecordMutationEvent] = []
  let _ = ctx.create_owned_entity(
    self.write_entity,
    Map([("name", @driver.SqlValue::Text("written by the probe"))]),
    emitted,
  )
  @runtime.ComputationOutput::Skip
}

///|
impl @runtime.ComputationHandle for OwnerProbeHandle with fn compute_incremental(
  _self,
  _ctx,
  _ev,
  _id,
  _last,
) {
  @runtime.ComputationOutput::Skip
}

///|
impl @runtime.ComputationHandle for OwnerProbeHandle with fn apply_event(
  _self,
  _ctx,
  _ev,
  _id,
  _last,
) {
  @runtime.ComputationOutput::Skip
}

///|
/// Two plain fact entities; one custom computation `probe` is declared on the
/// entity `Shadow`. Nothing declares a computation on `Acct`.
fn owner_probe_entity_schema() -> @core.Schema raise @core.SchemaError {
  @core.Schema::compile([
    @core.SchemaModule::new(
      "owner_probe",
      entities=[
        @core.Entity::new("Acct", properties=[@core.Property::string("name")]),
        @core.Entity::new("Shadow", properties=[@core.Property::string("name")]),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("declared_on_shadow"),
          target=@core.BindingTarget::Entity("Shadow"),
          spec=@core.ComputationSpec::Custom(
            @core.CustomComputationSpec::new(name="probe"),
          ),
        ),
      ],
    ),
  ])
}

///|
/// Runs `setup` with `handle` returned by the factory of the computation
/// declared on `Shadow`; returns whether setup failed and the row counts of
/// `Acct` and `Shadow` afterwards.
async fn run_owner_probe_setup(
  handle : OwnerProbeHandle,
) -> (Bool, Int32, Int32) raise Error {
  let schema = owner_probe_entity_schema()
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let ctrl = @runtime.Controller::new(schema, driver)
  ctrl.register_custom_computation_factory("probe", fn(_id, _target, _spec) {
    handle
  })
  let setup_failed = try {
    ctrl.setup()
    false
  } catch {
    _ => true
  }
  let acct_rows = ctrl.find_records("Acct").length()
  let shadow_rows = ctrl.find_records("Shadow").length()
  driver.close()
  (setup_failed, acct_rows, shadow_rows)
}

///|
async test "computation owner pinning: a factory-built handle that reports an undeclared target is rejected and writes nothing" {
  let (setup_failed, acct_rows, _) = run_owner_probe_setup({
    handle_id: "declared_on_shadow",
    reported: @runtime.ComputationTarget::Entity("Acct"),
    other: None,
    calls: Ref(0),
    write_entity: "Acct",
  })
  assert_eq(acct_rows, 0)
  assert_true(setup_failed)
}

///|
async test "computation owner pinning: a handle that reports the declared target first and another target later writes nothing outside the declaration" {
  let (setup_failed, acct_rows, _) = run_owner_probe_setup({
    handle_id: "declared_on_shadow",
    reported: @runtime.ComputationTarget::Entity("Shadow"),
    other: Some(@runtime.ComputationTarget::Entity("Acct")),
    calls: Ref(0),
    write_entity: "Acct",
  })
  assert_eq(acct_rows, 0)
  assert_true(setup_failed)
}

///|
async test "computation owner pinning control: a factory-built handle that reports its declared target writes it" {
  let (setup_failed, acct_rows, shadow_rows) = run_owner_probe_setup({
    handle_id: "declared_on_shadow",
    reported: @runtime.ComputationTarget::Entity("Shadow"),
    other: None,
    calls: Ref(0),
    write_entity: "Shadow",
  })
  assert_false(setup_failed)
  assert_eq(shadow_rows, 1)
  assert_eq(acct_rows, 0)
}

///|
/// One entity with two properties; one custom computation `probe` is declared on
/// the property set `[name]` only.
fn owner_probe_properties_binding() -> (@core.Schema, @core.ComputationBinding) raise @core.SchemaError {
  let binding = @core.ComputationBinding::new(
    id=Some("declared_on_name"),
    target=@core.BindingTarget::Properties(record="Acct", properties=["name"]),
    spec=@core.ComputationSpec::Custom(
      @core.CustomComputationSpec::new(name="probe"),
    ),
  )
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "owner_probe_props",
      entities=[
        @core.Entity::new("Acct", properties=[
          @core.Property::string("name"),
          @core.Property::string("note"),
        ]),
      ],
      computation_bindings=[binding],
    ),
  ])
  (schema, binding)
}

///|
async test "computation owner pinning: the owner the kernel keeps does not change when the application grows an array it shares with the handle" {
  let (_schema, binding) = owner_probe_properties_binding()
  let registry = @runtime.ComputationRegistry::new()
  // The handle reports its target from an array the application keeps.
  let kept_by_application : Array[String] = ["name"]
  registry.register_custom_factory("probe", fn(_id, _target, _spec) {
    OwnerProbeHandle::{
      handle_id: "declared_on_name",
      reported: @runtime.ComputationTarget::Properties(
        record="Acct",
        properties=kept_by_application,
      ),
      other: None,
      calls: Ref(0),
      write_entity: "Acct",
    }
  })
  let resolved = registry.build_handle_from_binding(
    "declared_on_name",
    @runtime.ComputationTarget::Properties(record="Acct", properties=["name"]),
    binding,
  )
  assert_eq(resolved.target().source_key(), "properties:Acct.[name]")
  kept_by_application.push("note")
  assert_eq(resolved.target().source_key(), "properties:Acct.[name]")
  // Growing the array a previous `target()` call handed out changes nothing either.
  match resolved.target() {
    @runtime.ComputationTarget::Properties(properties~, ..) =>
      properties.push("note")
    _ => ()
  }
  assert_eq(resolved.target().source_key(), "properties:Acct.[name]")
}

///|
async test "computation owner pinning: a factory that widens the declared target it receives is rejected" {
  let (_schema, binding) = owner_probe_properties_binding()
  let registry = @runtime.ComputationRegistry::new()
  registry.register_custom_factory("probe", fn(_id, target, _spec) {
    // The factory grows the target value it was given and reports it.
    match target {
      @runtime.ComputationTarget::Properties(properties~, ..) =>
        properties.push("note")
      _ => ()
    }
    OwnerProbeHandle::{
      handle_id: "declared_on_name",
      reported: target,
      other: None,
      calls: Ref(0),
      write_entity: "Acct",
    }
  })
  let declared = @runtime.ComputationTarget::Properties(record="Acct", properties=[
    "name",
  ])
  let outcome = try {
    let resolved = registry.build_handle_from_binding(
      "declared_on_name", declared, binding,
    )
    "accepted with target " + resolved.target().source_key()
  } catch {
    _ => "rejected"
  }
  assert_eq(outcome, "rejected")
  // The caller's declared value is not the one the factory grew.
  assert_eq(declared.source_key(), "properties:Acct.[name]")
}
