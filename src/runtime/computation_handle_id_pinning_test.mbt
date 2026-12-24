// The scheduler is built from the handles `Controller::resolved_handles` gives:
// the id is the one the schema declares, whatever the application-built handle
// reports then or later, and its target is read once when handles are resolved
// and pinned, whether the handle came from a factory for a schema binding or
// was offered for a declared asynchronous computation.

///|
/// Reports `first_id` from its first `id()` call and `later_id` from every later
/// one; its target is fixed. It computes nothing.
priv struct IdDriftHandle {
  first_id : String
  later_id : String
  id_calls : Ref[Int32]
  reported : @runtime.ComputationTarget
}

///|
impl @runtime.ComputationHandle for IdDriftHandle with fn id(self) {
  self.id_calls.val = self.id_calls.val + 1
  if self.id_calls.val > 1 {
    self.later_id
  } else {
    self.first_id
  }
}

///|
impl @runtime.ComputationHandle for IdDriftHandle with fn target(self) {
  self.reported
}

///|
impl @runtime.ComputationHandle for IdDriftHandle with fn kind(_self) {
  @runtime.ComputationKind::DataBased
}

///|
impl @runtime.ComputationHandle for IdDriftHandle with fn data_dep_sources(
  _self,
) {
  []
}

///|
impl @runtime.ComputationHandle for IdDriftHandle with fn event_dep_sources(
  _self,
) {
  []
}

///|
impl @runtime.ComputationHandle for IdDriftHandle with fn plan_incremental(
  _self,
  _ev,
) {
  @runtime.IncrementalPlan::Skip("id drift probe")
}

///|
impl @runtime.ComputationHandle for IdDriftHandle with fn resolve_target_ids(
  _self,
  _ctx,
  _ev,
) {
  []
}

///|
impl @runtime.ComputationHandle for IdDriftHandle with fn compute_full(
  _self,
  _ctx,
  _id,
) {
  @runtime.ComputationOutput::Skip
}

///|
impl @runtime.ComputationHandle for IdDriftHandle with fn compute_incremental(
  _self,
  _ctx,
  _ev,
  _id,
  _last,
) {
  @runtime.ComputationOutput::Skip
}

///|
impl @runtime.ComputationHandle for IdDriftHandle with fn apply_event(
  _self,
  _ctx,
  _ev,
  _id,
  _last,
) {
  @runtime.ComputationOutput::Skip
}

///|
fn id_drift_handle() -> IdDriftHandle {
  {
    first_id: "id_read_when_resolved",
    later_id: "id_reported_afterwards",
    id_calls: Ref(0),
    reported: @runtime.ComputationTarget::Entity("Shadow"),
  }
}

///|
/// One entity `Shadow` with one custom computation `probe` declared on it,
/// asynchronous when `asynchronous` is true.
fn id_pinning_schema(
  asynchronous : Bool,
) -> @core.Schema raise @core.SchemaError {
  let async_config = if asynchronous {
    Some(@core.AsyncConfig::new(task_record_name="_AsyncTask_probe"))
  } else {
    None
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "id_pinning",
      entities=[
        @core.Entity::new("Shadow", properties=[@core.Property::string("name")]),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("declared_on_shadow"),
          target=@core.BindingTarget::Entity("Shadow"),
          spec=@core.ComputationSpec::Custom(
            @core.CustomComputationSpec::new(name="probe", async_config~),
          ),
        ),
      ],
    ),
  ])
}

///|
/// The ids that two successive `id()` calls return on every resolved handle
/// whose target is `Shadow`.
fn shadow_handle_ids(
  ctrl : @runtime.Controller,
) -> Array[(String, String)] raise Error {
  let out : Array[(String, String)] = []
  for h in ctrl.resolved_handles() {
    if h.target().source_key() == "entity:Shadow" {
      out.push((h.id(), h.id()))
    }
  }
  out
}

///|
test "a declared asynchronous computation's handle has the declared id, whatever it reports then or later" {
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let ctrl = @runtime.Controller::new(
    id_pinning_schema(true),
    driver,
    @kernel.Cap::mint(),
  )
  ctrl.register_declared_computation(id_drift_handle())
  assert_eq(shadow_handle_ids(ctrl), [
    ("declared_on_shadow", "declared_on_shadow"),
  ])
}

///|
test "a factory-built handle has the declared id, whatever it reports then or later" {
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let ctrl = @runtime.Controller::new(
    id_pinning_schema(false),
    driver,
    @kernel.Cap::mint(),
  )
  ctrl.register_custom_computation_binding_factory("probe", fn(_id, _t, _b) {
    id_drift_handle()
  })
  assert_eq(shadow_handle_ids(ctrl), [
    ("declared_on_shadow", "declared_on_shadow"),
  ])
}

///|
test "a declared handle on a target without an asynchronous binding is rejected when handles are resolved" {
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let ctrl = @runtime.Controller::new(
    id_pinning_schema(false),
    driver,
    @kernel.Cap::mint(),
  )
  ctrl.register_declared_computation(id_drift_handle())
  let rejected = try {
    let _ = ctrl.resolved_handles()
    false
  } catch {
    @runtime.RuntimeError::Unsupported(_) => true
    _ => false
  }
  assert_true(rejected)
}

///|
test "a declared handle keeps the target read when handles were resolved even if its own array grows" {
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "target_pinning",
      entities=[
        @core.Entity::new("Shadow", properties=[
          @core.Property::string("name"),
          @core.Property::string("note"),
        ]),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("declared_on_shadow_name"),
          target=@core.BindingTarget::Properties(record="Shadow", properties=[
            "name",
          ]),
          spec=@core.ComputationSpec::Custom(
            @core.CustomComputationSpec::new(
              name="probe",
              async_config=Some(
                @core.AsyncConfig::new(task_record_name="_AsyncTask_probe"),
              ),
            ),
          ),
        ),
      ],
    ),
  ])
  let ctrl = @runtime.Controller::new(schema, driver, @kernel.Cap::mint())
  let columns = ["name"]
  ctrl.register_declared_computation({
    ..id_drift_handle(),
    reported: @runtime.ComputationTarget::Properties(
      record="Shadow",
      properties=ReadOnlyArray::from_array(columns),
    ),
  })
  let resolved = ctrl.resolved_handles()
  columns.push("note")
  assert_eq(resolved.map(h => h.target().source_key()), [
    "properties:Shadow.[name]",
  ])
}
