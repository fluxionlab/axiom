// A computation's record patch may only change the target the schema declares
// for it. Hard-deleting the host record through the patch key `_isDeleted_` is a
// change of that record's existence, so it is allowed only when the
// computation's declared target properties include `_isDeleted_`; a computation
// declared on another property must not delete the host row through its output.

///|
/// A handle whose full computation returns `patch` as a record patch once
/// `armed` is set, and skips before that. It never calls a context write method.
priv struct HardDeletionPatchProbe {
  handle_id : String
  reported : @runtime.ComputationTarget
  patch : Map[String, @driver.SqlValue]
  armed : Ref[Bool]
}

///|
impl @runtime.ComputationHandle for HardDeletionPatchProbe with fn id(self) {
  self.handle_id
}

///|
impl @runtime.ComputationHandle for HardDeletionPatchProbe with fn target(self) {
  self.reported
}

///|
impl @runtime.ComputationHandle for HardDeletionPatchProbe with fn kind(_self) {
  @runtime.ComputationKind::DataBased
}

///|
impl @runtime.ComputationHandle for HardDeletionPatchProbe with fn data_dep_sources(
  _self,
) {
  []
}

///|
impl @runtime.ComputationHandle for HardDeletionPatchProbe with fn event_dep_sources(
  _self,
) {
  []
}

///|
impl @runtime.ComputationHandle for HardDeletionPatchProbe with fn plan_incremental(
  _self,
  _ev,
) {
  @runtime.IncrementalPlan::Skip("hard deletion patch probe")
}

///|
impl @runtime.ComputationHandle for HardDeletionPatchProbe with fn resolve_target_ids(
  _self,
  _ctx,
  _ev,
) {
  []
}

///|
impl @runtime.ComputationHandle for HardDeletionPatchProbe with fn compute_full(
  self,
  _ctx,
  _id,
) {
  if self.armed.val {
    @runtime.ComputationOutput::RecordPatch(self.patch)
  } else {
    @runtime.ComputationOutput::Skip
  }
}

///|
impl @runtime.ComputationHandle for HardDeletionPatchProbe with fn compute_incremental(
  _self,
  _ctx,
  _ev,
  _id,
  _last,
) {
  @runtime.ComputationOutput::Skip
}

///|
impl @runtime.ComputationHandle for HardDeletionPatchProbe with fn apply_event(
  _self,
  _ctx,
  _ev,
  _id,
  _last,
) {
  @runtime.ComputationOutput::Skip
}

///|
fn hard_deletion_patch() -> Map[String, @driver.SqlValue] {
  Map([(@core.hard_deletion_property_name, @driver.SqlValue::Bool(true))])
}

///|
/// Builds a controller whose only computation is the custom computation
/// `patcher` declared by `binding`; the factory returns a probe that reports
/// `reported` and, once armed, returns the hard-deletion record patch. Seeds one
/// host row with `seed` (after the first `setup`), arms the probe, runs `setup`
/// again (which recomputes every host) and returns whether that second `setup`
/// failed and how many rows `host` has afterwards.
async fn run_hard_deletion_patch(
  entities : Array[@core.Entity],
  relations : Array[@core.Relation],
  binding : @core.ComputationBinding,
  reported : @runtime.ComputationTarget,
  host : String,
  seed : async (@runtime.Controller) -> Unit raise Error,
) -> (Bool, Int32) raise Error {
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "record_patch_hard_deletion",
      entities~,
      relations~,
      computation_bindings=[binding],
    ),
  ])
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let ctrl = @runtime.Controller::new(schema, driver, @kernel.Cap::mint())
  let armed = Ref(false)
  ctrl.register_custom_computation_factory("patcher", fn(id, _target, _spec) {
    HardDeletionPatchProbe::{
      handle_id: id,
      reported,
      patch: hard_deletion_patch(),
      armed,
    }
  })
  ctrl.setup()
  seed(ctrl)
  armed.val = true
  let second_setup_failed = try {
    ctrl.setup()
    false
  } catch {
    _ => true
  }
  let rows = if relations.length() > 0 {
    ctrl.find_relations(host).length()
  } else {
    ctrl.find_records(host).length()
  }
  driver.close()
  (second_setup_failed, rows)
}

///|
fn patcher_spec() -> @core.ComputationSpec {
  @core.ComputationSpec::Custom(
    @core.CustomComputationSpec::new(name="patcher"),
  )
}

///|
async test "record patch hard deletion: a computation declared on another property cannot hard-delete its host entity row" {
  let acct = @core.Entity::new("Acct", properties=[
    @core.Property::string("name"),
    @core.Property::string("note", nullable=true),
  ])
  let outcome = run_hard_deletion_patch(
    [acct],
    [],
    @core.ComputationBinding::new(
      id=Some("declared_on_note"),
      target=@core.BindingTarget::Property(record="Acct", property="note"),
      spec=patcher_spec(),
    ),
    @runtime.ComputationTarget::Property(entity="Acct", property="note"),
    "Acct",
    async fn(ctrl) {
      let _ = ctrl
        .test_writer(@test_support.TestCap::mint())
        .create_fact("Acct", Map([("name", @driver.SqlValue::Text("alice"))]))
    },
  )
  assert_eq(outcome, (true, 1))
}

///|
async test "record patch hard deletion: a computation declared on another relation property cannot hard-delete its host link" {
  let owner = @core.Entity::new("Owner", properties=[
    @core.Property::string("name"),
  ])
  let task = @core.Entity::new("Task", properties=[
    @core.Property::string("title"),
  ])
  let link = @core.Relation::new(
    name=Some("OwnerTask"),
    source="Owner",
    source_property="tasks",
    target="Task",
    target_property="owners",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[@core.Property::string("note", nullable=true)],
  )
  let outcome = run_hard_deletion_patch(
    [owner, task],
    [link],
    @core.ComputationBinding::new(
      id=Some("declared_on_link_note"),
      target=@core.BindingTarget::Property(record="OwnerTask", property="note"),
      spec=patcher_spec(),
    ),
    @runtime.ComputationTarget::Property(entity="OwnerTask", property="note"),
    "OwnerTask",
    async fn(ctrl) {
      let writer = ctrl.test_writer(@test_support.TestCap::mint())
      let o = writer.create_fact(
        "Owner",
        Map([("name", @driver.SqlValue::Text("ada"))]),
      )
      let t = writer.create_fact(
        "Task",
        Map([("title", @driver.SqlValue::Text("ship"))]),
      )
      let _ = writer.create_relation(
        "OwnerTask",
        o.id().unwrap(),
        t.id().unwrap(),
      )
    },
  )
  assert_eq(outcome, (true, 1))
}

///|
async test "record patch hard deletion control: a computation whose declared target properties include the hard-deletion property hard-deletes its host row" {
  let acct = @core.Entity::new("Acct", properties=[
    @core.Property::string("name"),
    @core.Property::string("note", nullable=true),
    @core.Property::boolean(@core.hard_deletion_property_name, nullable=true),
  ])
  let outcome = run_hard_deletion_patch(
    [acct],
    [],
    @core.ComputationBinding::new(
      id=Some("declared_on_note_and_existence"),
      target=@core.BindingTarget::Properties(record="Acct", properties=[
        "note", @core.hard_deletion_property_name,
      ]),
      spec=patcher_spec(),
    ),
    @runtime.ComputationTarget::Properties(record="Acct", properties=[
      "note", @core.hard_deletion_property_name,
    ]),
    "Acct",
    async fn(ctrl) {
      let _ = ctrl
        .test_writer(@test_support.TestCap::mint())
        .create_fact("Acct", Map([("name", @driver.SqlValue::Text("alice"))]))
    },
  )
  assert_eq(outcome, (false, 0))
}
