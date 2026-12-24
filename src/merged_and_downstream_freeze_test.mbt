///|
/// End-to-end tests for:
/// - MergedEntity convergence: Controller + DerivedFieldGuard + Count convergence over MergedEntity / concrete inputs / FilteredEntity-over-MergedEntity.
/// - Downstream frozen public interface check:
///     1. Namespaced EventSource / Interaction (`<namespace>:<interactionName>`) in core + Controller::dispatch;
///     2. Scheduler all 4 `ComputationTarget::Property` paths mounted on a `Relation`
///        (`initialize_all`, `propagate` Phase A, `read_target_current_value`, `apply_computation_output`)
///        cascading into `FilteredRelation` + reverse-declared `Count`, plus `DerivedFieldGuard` on all 3 `update_relation` entrypoints;
///     3. `Controller::recompute_time_dependent` driving `RealTime` computations via `_ClockTick_` + `ManualClock`
///        cascading into `FilteredEntity` + `Count` + `RuntimeHook`;
///     4. `ComputationSourceMap::build_with_schema` topological rank order across all 4 view kinds;
///     5. `@driver.get_env` availability.

///|
priv struct RelScoreHandle {
  handle_id : String
  relation_name : String
  property_name : String
  read_last_values : Array[Int64]
}

///|
impl @runtime.ComputationHandle for RelScoreHandle with fn id(self) {
  self.handle_id
}

///|
impl @runtime.ComputationHandle for RelScoreHandle with fn target(self) {
  @runtime.ComputationTarget::Property(
    entity=self.relation_name,
    property=self.property_name,
  )
}

///|
impl @runtime.ComputationHandle for RelScoreHandle with fn kind(_self) {
  @runtime.ComputationKind::DataBased
}

///|
impl @runtime.ComputationHandle for RelScoreHandle with fn data_dep_sources(
  self,
) {
  [self.relation_name, self.relation_name + ".rawScore"]
}

///|
impl @runtime.ComputationHandle for RelScoreHandle with fn event_dep_sources(
  _self,
) {
  []
}

///|
impl @runtime.ComputationHandle for RelScoreHandle with fn plan_incremental(
  self,
  event,
) {
  if event.record_name != self.relation_name {
    return @runtime.IncrementalPlan::Skip("unrelated")
  }
  match event.kind {
    @core.MutationEventKind::Update =>
      if event.changed_keys.contains("rawScore") {
        @runtime.IncrementalPlan::Incremental(["rawScore"], true)
      } else {
        @runtime.IncrementalPlan::Skip("rawScore unchanged")
      }
    _ => @runtime.IncrementalPlan::Skip("handled by Phase A")
  }
}

///|
impl @runtime.ComputationHandle for RelScoreHandle with fn resolve_target_ids(
  self,
  _ctx,
  event,
) {
  if event.record_name == self.relation_name && event.record_id.length() > 0 {
    [event.record_id]
  } else {
    []
  }
}

///|
impl @runtime.ComputationHandle for RelScoreHandle with fn compute_full(
  self,
  ctx,
  host_id,
) {
  match host_id {
    Some(lid) =>
      match ctx.find_relation_by_id(self.relation_name, lid) {
        Some(rec) => {
          let raw = match rec.get("rawScore") {
            Some(@driver.SqlValue::Int(n)) => n
            _ => 0L
          }
          @runtime.ComputationOutput::Value(@driver.SqlValue::Int(raw * 10L))
        }
        None => @runtime.ComputationOutput::Skip
      }
    None => @runtime.ComputationOutput::Skip
  }
}

///|
impl @runtime.ComputationHandle for RelScoreHandle with fn compute_incremental(
  self,
  ctx,
  _event,
  host_id,
  last_value,
) {
  match last_value {
    Some(@driver.SqlValue::Int(prev)) => self.read_last_values.push(prev)
    _ => ()
  }
  match host_id {
    Some(lid) =>
      match ctx.find_relation_by_id(self.relation_name, lid) {
        Some(rec) => {
          let raw = match rec.get("rawScore") {
            Some(@driver.SqlValue::Int(n)) => n
            _ => 0L
          }
          @runtime.ComputationOutput::Value(@driver.SqlValue::Int(raw * 10L))
        }
        None => @runtime.ComputationOutput::Skip
      }
    None => @runtime.ComputationOutput::Skip
  }
}

///|
impl @runtime.ComputationHandle for RelScoreHandle with fn apply_event(
  _self,
  _ctx,
  _event,
  _host_id,
  _current,
) {
  @runtime.ComputationOutput::Skip
}

///|
/// RealTime-style handle subscribing to `_ClockTick_` + `Task.dueAt` to compute `Task.isExpired`.
priv struct TaskExpiryHandle {
  handle_id : String
}

///|
impl @runtime.ComputationHandle for TaskExpiryHandle with fn id(self) {
  self.handle_id
}

///|
impl @runtime.ComputationHandle for TaskExpiryHandle with fn target(_self) {
  @runtime.ComputationTarget::Property(entity="Task", property="isExpired")
}

///|
impl @runtime.ComputationHandle for TaskExpiryHandle with fn kind(_self) {
  @runtime.ComputationKind::DataBased
}

///|
impl @runtime.ComputationHandle for TaskExpiryHandle with fn data_dep_sources(
  _self,
) {
  [@runtime.clock_tick_event_record_name, "Task.dueAt"]
}

///|
impl @runtime.ComputationHandle for TaskExpiryHandle with fn event_dep_sources(
  _self,
) {
  []
}

///|
impl @runtime.ComputationHandle for TaskExpiryHandle with fn plan_incremental(
  _self,
  event,
) {
  if event.record_name == @runtime.clock_tick_event_record_name {
    @runtime.IncrementalPlan::FullRecompute("clock tick")
  } else if event.record_name == "Task" && event.changed_keys.contains("dueAt") {
    @runtime.IncrementalPlan::FullRecompute("dueAt updated")
  } else {
    @runtime.IncrementalPlan::Skip("unrelated")
  }
}

///|
impl @runtime.ComputationHandle for TaskExpiryHandle with fn resolve_target_ids(
  _self,
  ctx,
  event,
) {
  if event.record_name == @runtime.clock_tick_event_record_name {
    let tasks = ctx.find_records("Task")
    let ids : Array[String] = []
    for t in tasks {
      match t.id() {
        Some(id) => ids.push(id)
        None => ()
      }
    }
    ids
  } else if event.record_name == "Task" && event.record_id.length() > 0 {
    [event.record_id]
  } else {
    []
  }
}

///|
impl @runtime.ComputationHandle for TaskExpiryHandle with fn compute_full(
  _self,
  ctx,
  host_id,
) {
  match host_id {
    Some(tid) =>
      match
        ctx.find_one(
          "Task",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(tid)),
        ) {
        Some(rec) => {
          let due_at = match rec.get("dueAt") {
            Some(@driver.SqlValue::Int(ms)) => ms
            _ => 0L
          }
          @runtime.ComputationOutput::Value(
            @driver.SqlValue::Bool(ctx.now_ms >= due_at),
          )
        }
        None => @runtime.ComputationOutput::Skip
      }
    None => @runtime.ComputationOutput::Skip
  }
}

///|
impl @runtime.ComputationHandle for TaskExpiryHandle with fn compute_incremental(
  self,
  ctx,
  _event,
  host_id,
  _last_value,
) {
  @runtime.ComputationHandle::compute_full(self, ctx, host_id)
}

///|
impl @runtime.ComputationHandle for TaskExpiryHandle with fn apply_event(
  _self,
  _ctx,
  _event,
  _host_id,
  _current,
) {
  @runtime.ComputationOutput::Skip
}

///|
priv struct HookCounter {
  mut before_commits : Int32
  mut after_commits : Int32
  mut last_event_count : Int32
}

///|
impl @runtime.RuntimeHook for HookCounter with fn on_setup(
  _self,
  _storage,
  _driver,
) {
  ()
}

///|
impl @runtime.RuntimeHook for HookCounter with fn before_commit(
  self,
  _tx,
  events,
) {
  self.before_commits = self.before_commits + 1
  self.last_event_count = events.length()
}

///|
impl @runtime.RuntimeHook for HookCounter with fn after_commit(
  self,
  _ev_id,
  _events,
) {
  self.after_commits = self.after_commits + 1
}

///|
impl @runtime.RuntimeHook for HookCounter with fn on_async_scheduled(
  _self,
  _ctx,
  _cid,
  _target,
  _host_id,
  _payload,
) {
  ()
}

///|
async fn verify_m1_controller_and_counts_suite(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let customer = @core.Entity::new("Customer", properties=[
    @core.Property::string("name", nullable=false),
    @core.Property::boolean(
      "isActive",
      default_value=Some(@core.DefaultValueSpec::literal(Json::boolean(true))),
    ),
  ])
  let vendor = @core.Entity::new("Vendor", properties=[
    @core.Property::string("name", nullable=false),
    @core.Property::string("vendorCode", nullable=false),
    @core.Property::boolean(
      "isActive",
      default_value=Some(@core.DefaultValueSpec::literal(Json::boolean(false))),
    ),
  ])
  let contact = @core.Entity::merged("Contact", input_entities=[
    "Customer", "Vendor",
  ])
  let active_contact = @core.Entity::filtered(
    "ActiveContact",
    base_entity="Contact",
    match_exp=@core.BoolExp::atom(
      "isActive",
      @core.MatchOp::eq(Json::boolean(true)),
    ),
  )
  let total_contacts = @core.RealDictionary::new(
    "totalContacts",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(@core.CountSpec::new(record_name="Contact")),
    ),
  )
  let total_customers = @core.RealDictionary::new(
    "totalCustomers",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(@core.CountSpec::new(record_name="Customer")),
    ),
  )
  let total_active = @core.RealDictionary::new(
    "totalActiveContacts",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(
        @core.CountSpec::new(record_name="ActiveContact"),
      ),
    ),
  )
  let schema = @core.Schema::new(
    entities=[customer, vendor, contact, active_contact],
    dictionaries=[total_active, total_customers, total_contacts],
    interactions=[
      @core.Interaction::new(
        name="registerVendor",
        action=@core.Action::new("register"),
      ),
    ],
  )
  let registry = @runtime.ComputationRegistry::new()
  @computations.register_builtin_computations(registry)
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    @kernel.Cap::mint(),
    registry~,
  )
  ctrl.register_action("registerVendor", async fn(wctx, ictx) {
    let _ = wctx.create_fact(
      "Vendor",
      Map([
        ("name", ictx.payload.get("name").unwrap()),
        ("vendorCode", ictx.payload.get("vendorCode").unwrap()),
      ]),
    )
  })
  ctrl.setup()

  // DerivedFieldGuard blocks abstract Contact creation
  let blocked_abstract = try {
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "Contact",
        Map([("name", @driver.SqlValue::Text("Forbidden"))]),
      )
    false
  } catch {
    @runtime.RuntimeError::DerivedFieldWriteForbidden(entity="Contact", ..) =>
      true
    _ => false
  }
  assert_true(blocked_abstract)

  // Concrete Customer creation allowed via Controller and updates all 3 Count dictionaries
  let c1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Customer", Map([("name", @driver.SqlValue::Text("Alice"))]))
  let c1_id = c1.id().unwrap()
  assert_eq(
    ctrl.get_global_value("totalContacts"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    ctrl.get_global_value("totalCustomers"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    ctrl.get_global_value("totalActiveContacts"),
    Some(@driver.SqlValue::Int(1L)),
  )

  // Concrete Vendor creation via Interaction dispatch (default isActive=false)
  let _ = ctrl.dispatch(
    "registerVendor",
    @runtime.InteractionContext::new(
      payload=Map([
        ("name", @driver.SqlValue::Text("Acme")),
        ("vendorCode", @driver.SqlValue::Text("V1")),
      ]),
    ),
  )
  assert_eq(
    ctrl.get_global_value("totalContacts"),
    Some(@driver.SqlValue::Int(2L)),
  )
  assert_eq(
    ctrl.get_global_value("totalCustomers"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    ctrl.get_global_value("totalActiveContacts"),
    Some(@driver.SqlValue::Int(1L)),
  )

  // Activate Vendor -> ActiveContact enters -> totalActiveContacts becomes 2
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Vendor",
      @storage.MatchExp::Eq("vendorCode", @driver.SqlValue::Text("V1")),
      Map([("isActive", @driver.SqlValue::Bool(true))]),
    )
  assert_eq(
    ctrl.get_global_value("totalActiveContacts"),
    Some(@driver.SqlValue::Int(2L)),
  )

  // Delete Customer -> totalContacts=1, totalCustomers=0, totalActiveContacts=1
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "Customer",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(c1_id)),
    )
  assert_eq(
    ctrl.get_global_value("totalContacts"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    ctrl.get_global_value("totalCustomers"),
    Some(@driver.SqlValue::Int(0L)),
  )
  assert_eq(
    ctrl.get_global_value("totalActiveContacts"),
    Some(@driver.SqlValue::Int(1L)),
  )
}

///|
async test "Controller DerivedFieldGuard and Count convergence over MergedEntity on SQLite" {
  let db = @driver.SqliteDriver::open_memory()
  verify_m1_controller_and_counts_suite(db)
  @driver.DatabaseDriver::close(db)
}

///|
async test "Controller DerivedFieldGuard and Count convergence over MergedEntity on PostgreSQL" {
  @driver.with_isolated_pg_db("q03_c2_m1_ctrl", async fn(pg) {
    verify_m1_controller_and_counts_suite(pg)
  })
}

///|
async fn verify_d1_downstream_freeze_suite(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  // 1. Verify @driver.get_env frozen public helper
  assert_true(@driver.get_env("PATH") is Some(_))
  assert_eq(@driver.get_env("AXIOM_NONEXISTENT_ENV_VAR_Q03_D1"), None)

  // 2. Build schema exercising all downstream frozen interfaces in reverse declaration order:
  //    - Namespaced EventSource + Interaction (`ApprovalFlow:approve`)
  //    - Relation with derived property (`Membership.effectiveScore`) + downstream FilteredRelation (`HighScoreMembership`) + Count (`highScoreCount`)
  //    - Time-dependent `Task.isExpired` + downstream FilteredEntity (`ExpiredTasks`) + Count (`expiredTaskCount`)
  //    - MergedEntity + MergedRelation to verify ComputationSourceMap::build_with_schema topological ordering across all 4 view kinds
  let user = @core.Entity::new("User", properties=[
    @core.Property::string("name"),
  ])
  let group = @core.Entity::new("Group", properties=[
    @core.Property::string("name"),
  ])
  let task = @core.Entity::new("Task", properties=[
    @core.Property::string("title"),
    @core.Property::timestamp("dueAt"),
    @core.Property::boolean(
      "isExpired",
      computation=Some(
        @core.ComputationSpec::RealTime({
          data_deps: [
            @core.DataDepSpec::new(
              "due",
              @core.DataDepKind::PropertyDep(property_path="dueAt"),
            ),
          ],
          attribute_query: ["dueAt"],
          callback_name: "check_task_expired",
          next_recompute_name: None,
        }),
      ),
    ),
  ])
  let expired_tasks = @core.Entity::filtered(
    "ExpiredTasks",
    base_entity="Task",
    match_exp=@core.BoolExp::atom(
      "isExpired",
      @core.MatchOp::eq(Json::boolean(true)),
    ),
  )
  let membership = @core.Relation::new(
    name=Some("Membership"),
    source="User",
    source_property="groups",
    target="Group",
    target_property="members",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::int(
        "rawScore",
        default_value=Some(@core.DefaultValueSpec::literal(Json::number(0.0))),
      ),
      @core.Property::int(
        "effectiveScore",
        computation=Some(
          @core.ComputationSpec::Custom({
            name: "rel_effective_score",
            data_deps: [],
            event_deps: [],
            attribute_query: ["rawScore"],
            use_last_value: true,
            async_config: None,
            config: None,
          }),
        ),
      ),
    ],
  )
  let high_score_membership = @core.Relation::filtered(
    name="HighScoreMembership",
    base_relation="Membership",
    source="User",
    source_property="highScoreGroups",
    target="Group",
    target_property="highScoreMembers",
    cardinality=@core.Cardinality::ManyToMany,
    match_exp=@core.BoolExp::atom(
      "effectiveScore",
      @core.MatchOp::gte(Json::number(100.0)),
    ),
  )

  // Reverse declaration order: dictionaries consuming views declared BEFORE producers
  let high_score_count = @core.RealDictionary::new(
    "highScoreCount",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(
        @core.CountSpec::new(record_name="HighScoreMembership"),
      ),
    ),
  )
  let expired_task_count = @core.RealDictionary::new(
    "expiredTaskCount",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(
        @core.CountSpec::new(record_name="ExpiredTasks"),
      ),
    ),
  )

  let schema = @core.Schema::new(
    entities=[expired_tasks, user, group, task],
    relations=[high_score_membership, membership],
    dictionaries=[high_score_count, expired_task_count],
    event_sources=[
      @core.EventSource::new(
        "ApprovalFlow:approveEvent", @core.interaction_event_entity_name,
      ),
    ],
    interactions=[
      @core.Interaction::new(
        name="ApprovalFlow:approve",
        action=@core.Action::new("approve"),
        payload=Some(
          @core.Payload::new([
            @core.PayloadItem::new(
              "linkId",
              @core.PayloadItemType::Scalar(@core.ScalarType::String),
              required=true,
            ),
            @core.PayloadItem::new(
              "rawScore",
              @core.PayloadItemType::Scalar(@core.ScalarType::Int),
              required=true,
            ),
          ]),
        ),
      ),
      @core.Interaction::new(
        name="ApprovalFlow:overrideScore",
        action=@core.Action::new("override_score"),
      ),
    ],
  )

  // Pre-seed a Membership link BEFORE Controller::setup() to exercise Scheduler::initialize_all on Relation Property target!
  let pre_storage = @storage.ERStorage::new(schema, driver.dialect())
  pre_storage.setup(driver)
  let u_seed = pre_storage.create(
    @kernel.Cap::mint(),
    driver,
    "User",
    Map([("name", @driver.SqlValue::Text("SeedUser"))]),
    [],
  )
  let g_seed = pre_storage.create(
    @kernel.Cap::mint(),
    driver,
    "Group",
    Map([("name", @driver.SqlValue::Text("SeedGroup"))]),
    [],
  )
  let seed_link = pre_storage.create_relation(
    @kernel.Cap::mint(),
    driver,
    "Membership",
    u_seed.id().unwrap(),
    g_seed.id().unwrap(),
    [],
    properties=Map([("rawScore", @driver.SqlValue::Int(12L))]),
  )
  let seed_link_id = seed_link.id().unwrap()
  assert_eq(seed_link.get("effectiveScore"), Some(@driver.SqlValue::Null))

  let clock = @runtime.ManualClock::new(initial_ms=1000L)
  let registry = @runtime.ComputationRegistry::new()
  @computations.register_builtin_computations(registry)
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    @kernel.Cap::mint(),
    clock~,
    registry~,
  )
  let rel_score_handle : RelScoreHandle = {
    handle_id: "Membership.effectiveScore",
    relation_name: "Membership",
    property_name: "effectiveScore",
    read_last_values: [],
  }
  let task_expiry_handle : TaskExpiryHandle = { handle_id: "Task.isExpired", }
  let hook : HookCounter = {
    before_commits: 0,
    after_commits: 0,
    last_event_count: 0,
  }
  ctrl.register_hook(hook)
  // Builtin Count handles are already registered in `registry` FIRST;
  // registering upstream producer handles AFTER guarantees ComputationSourceMap::build_with_schema resolves reverse topological order!
  ctrl.register_computation(@kernel.Cap::mint(), rel_score_handle)
  ctrl.register_computation(@kernel.Cap::mint(), task_expiry_handle)

  // Verify topological ordering: producers MUST have strictly smaller topo_rank than view Count consumers
  let smap = ctrl.build_source_map()
  let order = smap.topo_order_ids()
  let idx_of = fn(id : String) -> Int32 {
    for i = 0; i < order.length(); i = i + 1 {
      if order[i] == id {
        return i
      }
    }
    -1
  }
  assert_true(idx_of("Membership.effectiveScore") >= 0)
  assert_true(idx_of("global:highScoreCount") >= 0)
  assert_true(
    idx_of("Membership.effectiveScore") < idx_of("global:highScoreCount"),
  )
  assert_true(idx_of("Task.isExpired") >= 0)
  assert_true(idx_of("global:expiredTaskCount") >= 0)
  assert_true(idx_of("Task.isExpired") < idx_of("global:expiredTaskCount"))

  ctrl.register_action("ApprovalFlow:approve", async fn(wctx, ictx) {
    let lid = ictx.payload.get("linkId").unwrap().as_text().unwrap()
    let raw = ictx.payload.get("rawScore").unwrap()
    let _ = wctx.update_relation("Membership", lid, Map([("rawScore", raw)]))
  })
  ctrl.register_action("ApprovalFlow:overrideScore", async fn(wctx, ictx) {
    let lid = ictx.payload.get("linkId").unwrap().as_text().unwrap()
    let _ = wctx.update_relation(
      "Membership",
      lid,
      Map([("effectiveScore", @driver.SqlValue::Int(999L))]),
    )
  })

  // 3. Controller::setup() runs Scheduler::initialize_all on Relation Property target (Path 1)!
  ctrl.setup()
  let initialized_seed = ctrl
    .storage(@kernel.Cap::mint())
    .find_relation_by_id(driver, "Membership", seed_link_id)
    .unwrap()
  assert_eq(
    initialized_seed.get("effectiveScore"),
    Some(@driver.SqlValue::Int(120L)),
  )
  assert_eq(
    ctrl.get_global_value("highScoreCount"),
    Some(@driver.SqlValue::Int(1L)),
  )

  // 4. Create new Membership link -> Scheduler::propagate Phase A initializes Relation Property target (Path 4)!
  let u2 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("User", Map([("name", @driver.SqlValue::Text("Bob"))]))
  let link2 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "Membership",
      u2.id().unwrap(),
      g_seed.id().unwrap(),
      properties=Map([("rawScore", @driver.SqlValue::Int(5L))]),
    )
  let link2_id = link2.id().unwrap()
  let link2_after = ctrl
    .storage(@kernel.Cap::mint())
    .find_relation_by_id(driver, "Membership", link2_id)
    .unwrap()
  assert_eq(link2_after.get("effectiveScore"), Some(@driver.SqlValue::Int(50L)))
  assert_eq(
    ctrl.get_global_value("highScoreCount"),
    Some(@driver.SqlValue::Int(1L)),
  )

  // 5. Dispatch namespaced interaction "ApprovalFlow:approve" -> ActionWriteContext::update_relation
  //    triggers read_target_current_value (Path 2) + apply_computation_output (Path 3) -> cascades into HighScoreMembership + Count!
  let disp = ctrl.dispatch(
    "ApprovalFlow:approve",
    @runtime.InteractionContext::new(
      payload=Map([
        ("linkId", @driver.SqlValue::Text(link2_id)),
        ("rawScore", @driver.SqlValue::Int(15L)),
      ]),
    ),
  )
  assert_eq(disp.interaction_name, "ApprovalFlow:approve")
  let link2_boosted = ctrl
    .storage(@kernel.Cap::mint())
    .find_relation_by_id(driver, "Membership", link2_id)
    .unwrap()
  assert_eq(
    link2_boosted.get("effectiveScore"),
    Some(@driver.SqlValue::Int(150L)),
  )
  assert_eq(
    ctrl.get_global_value("highScoreCount"),
    Some(@driver.SqlValue::Int(2L)),
  )
  // Verify read_target_current_value actually read previous effectiveScore=50 before updating to 150!
  assert_true(rel_score_handle.read_last_values.contains(50L))

  // 6. ActionWriteContext::update_relation in a business transaction + DerivedFieldGuard on Relation derived property
  let bt_res = ctrl.run_in_business_transaction(
    @runtime.BusinessTransactionOptions::new(
      name="demote_link",
      on_dispatch_error=@runtime.BusinessTransactionOnDispatchError::Continue,
    ),
    async fn(bt) {
      let refused = bt.dispatch(
        "ApprovalFlow:overrideScore",
        @runtime.InteractionContext::new(
          payload=Map([("linkId", @driver.SqlValue::Text(link2_id))]),
        ),
      )
      let guard_hit = match refused.error {
        Some(
          @runtime.RuntimeError::DerivedFieldWriteForbidden(
            entity="Membership",
            field="effectiveScore",
          ),
        ) => true
        _ => false
      }
      assert_true(guard_hit)
      let demoted = bt.dispatch(
        "ApprovalFlow:approve",
        @runtime.InteractionContext::new(
          payload=Map([
            ("linkId", @driver.SqlValue::Text(link2_id)),
            ("rawScore", @driver.SqlValue::Int(3L)),
          ]),
        ),
      )
      assert_true(demoted.error is None)
      "ok"
    },
  )
  assert_eq(bt_res.value, "ok")
  let link2_demoted = ctrl
    .storage(@kernel.Cap::mint())
    .find_relation_by_id(driver, "Membership", link2_id)
    .unwrap()
  assert_eq(
    link2_demoted.get("effectiveScore"),
    Some(@driver.SqlValue::Int(30L)),
  )
  assert_eq(
    ctrl.get_global_value("highScoreCount"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_true(rel_score_handle.read_last_values.contains(150L))

  // Controller::update_relation also enforces DerivedFieldGuard
  let ctrl_guard_hit = try {
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .update_relation(
        "Membership",
        link2_id,
        Map([("effectiveScore", @driver.SqlValue::Int(999L))]),
      )
    false
  } catch {
    @runtime.RuntimeError::DerivedFieldWriteForbidden(
      entity="Membership",
      field="effectiveScore",
    ) => true
    _ => false
  }
  assert_true(ctrl_guard_hit)

  // 7. Controller::recompute_time_dependent drives RealTime computation as ManualClock advances
  let t1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Task",
      Map([
        ("title", @driver.SqlValue::Text("Soon")),
        ("dueAt", @driver.SqlValue::Int(2000L)),
      ]),
    )
  let t2 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Task",
      Map([
        ("title", @driver.SqlValue::Text("Later")),
        ("dueAt", @driver.SqlValue::Int(5000L)),
      ]),
    )
  assert_eq(ctrl.now_ms(), 1000L)
  assert_eq(
    ctrl.get_global_value("expiredTaskCount"),
    Some(@driver.SqlValue::Int(0L)),
  )

  // Advance to 2500ms -> t1 expires, t2 not yet expired
  clock.advance(1500L)
  assert_eq(ctrl.now_ms(), 2500L)
  let before_hook_cnt = hook.before_commits
  let after_hook_cnt = hook.after_commits
  let tick_muts_1 = ctrl.recompute_time_dependent()
  assert_true(tick_muts_1.length() > 0)
  assert_eq(hook.before_commits, before_hook_cnt + 1)
  assert_eq(hook.after_commits, after_hook_cnt + 1)
  assert_true(hook.last_event_count > 0)
  let t1_after = ctrl
    .storage(@kernel.Cap::mint())
    .find_one(
      driver,
      "Task",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t1.id().unwrap())),
    )
    .unwrap()
  let t2_after = ctrl
    .storage(@kernel.Cap::mint())
    .find_one(
      driver,
      "Task",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t2.id().unwrap())),
    )
    .unwrap()
  assert_eq(t1_after.get("isExpired"), Some(@driver.SqlValue::Bool(true)))
  assert_eq(t2_after.get("isExpired"), Some(@driver.SqlValue::Bool(false)))
  assert_eq(
    ctrl.get_global_value("expiredTaskCount"),
    Some(@driver.SqlValue::Int(1L)),
  )

  // Advance to 6000ms -> both tasks expired
  clock.advance(3500L)
  let _ = ctrl.recompute_time_dependent()
  assert_eq(
    ctrl.get_global_value("expiredTaskCount"),
    Some(@driver.SqlValue::Int(2L)),
  )
}

///|
async test "Downstream frozen public interfaces (namespaced Interaction, Scheduler relation Property 4 paths, recompute_time_dependent, get_env) on SQLite" {
  let db = @driver.SqliteDriver::open_memory()
  verify_d1_downstream_freeze_suite(db)
  @driver.DatabaseDriver::close(db)
}

///|
async test "Downstream frozen public interfaces (namespaced Interaction, Scheduler relation Property 4 paths, recompute_time_dependent, get_env) on PostgreSQL" {
  @driver.with_isolated_pg_db("q03_c2_d1", async fn(pg) {
    verify_d1_downstream_freeze_suite(pg)
  })
}

///|
async fn verify_m2_merged_relation_and_common_derived_suite(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let person = @core.Entity::new("Person", properties=[
    @core.Property::string("name", nullable=false),
  ])
  let bot = @core.Entity::new("Bot", properties=[
    @core.Property::string("name", nullable=false),
    @core.Property::string("model", nullable=false),
  ])
  let actor = @core.Entity::merged("Actor", input_entities=["Person", "Bot"], common_properties=[
    @core.Property::int(
      "socialCount",
      computation=Some(
        @core.ComputationSpec::Count(
          @core.CountSpec::new(record_name="ActorSocial"),
        ),
      ),
    ),
  ])
  let follow = @core.Relation::new(
    name=Some("Follow"),
    source="Actor",
    source_property="followings",
    target="Actor",
    target_property="followers",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::int(
        "rawScore",
        default_value=Some(@core.DefaultValueSpec::literal(Json::number(1.0))),
      ),
      @core.Property::int(
        "effectiveScore",
        computation=Some(
          @core.ComputationSpec::Custom({
            name: "follow_effective_score",
            data_deps: [],
            event_deps: [],
            attribute_query: ["rawScore"],
            use_last_value: true,
            async_config: None,
            config: None,
          }),
        ),
      ),
    ],
  )
  let mute = @core.Relation::new(
    name=Some("Mute"),
    source="Actor",
    source_property="mutings",
    target="Actor",
    target_property="muters",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[@core.Property::string("reason")],
  )
  let actor_social = @core.Relation::merged(
    name="ActorSocial",
    source="Actor",
    source_property="allSocials",
    target="Actor",
    target_property="allSocialOf",
    cardinality=@core.Cardinality::ManyToMany,
    input_relations=["Follow", "Mute"],
  )
  let strong_social = @core.Relation::filtered(
    name="StrongSocial",
    base_relation="ActorSocial",
    source="Actor",
    source_property="strongSocials",
    target="Actor",
    target_property="strongSocialOf",
    cardinality=@core.Cardinality::ManyToMany,
    match_exp=@core.BoolExp::atom(
      "effectiveScore",
      @core.MatchOp::gte(Json::number(50.0)),
    ),
  )
  // Reverse declaration order: global counts declared BEFORE producer
  let total_social = @core.RealDictionary::new(
    "totalSocial",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(
        @core.CountSpec::new(record_name="ActorSocial"),
      ),
    ),
  )
  let total_strong_social = @core.RealDictionary::new(
    "totalStrongSocial",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(
        @core.CountSpec::new(record_name="StrongSocial"),
      ),
    ),
  )
  let schema = @core.Schema::new(
    entities=[actor, person, bot],
    relations=[strong_social, actor_social, follow, mute],
    dictionaries=[total_strong_social, total_social],
  )
  let registry = @runtime.ComputationRegistry::new()
  @computations.register_builtin_computations(registry)
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    @kernel.Cap::mint(),
    registry~,
  )
  let follow_score : RelScoreHandle = {
    handle_id: "Follow.effectiveScore",
    relation_name: "Follow",
    property_name: "effectiveScore",
    read_last_values: [],
  }
  ctrl.register_computation(@kernel.Cap::mint(), follow_score)

  // Verify topological ordering across MergedRelation -> FilteredRelation -> Count
  let smap = ctrl.build_source_map()
  let order = smap.topo_order_ids()
  let idx_of = fn(id : String) -> Int32 {
    for i = 0; i < order.length(); i = i + 1 {
      if order[i] == id {
        return i
      }
    }
    -1
  }
  assert_true(idx_of("Follow.effectiveScore") >= 0)
  assert_true(idx_of("global:totalStrongSocial") >= 0)
  assert_true(
    idx_of("Follow.effectiveScore") < idx_of("global:totalStrongSocial"),
  )

  ctrl.setup()

  // DerivedFieldGuard propagates common_properties derived field `socialCount` onto concrete inputs `Person` and `Bot`
  let blocked_person_derived = try {
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "Person",
        Map([
          ("name", @driver.SqlValue::Text("Hacker")),
          ("socialCount", @driver.SqlValue::Int(99L)),
        ]),
      )
    false
  } catch {
    @runtime.RuntimeError::DerivedFieldWriteForbidden(
      entity="Person",
      field="socialCount",
    ) => true
    _ => false
  }
  assert_true(blocked_person_derived)

  let blocked_abstract_rel = try {
    let p_tmp = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact("Person", Map([("name", @driver.SqlValue::Text("Alice"))]))
    let b_tmp = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "Bot",
        Map([
          ("name", @driver.SqlValue::Text("HelperBot")),
          ("model", @driver.SqlValue::Text("v1")),
        ]),
      )
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_relation("ActorSocial", p_tmp.id().unwrap(), b_tmp.id().unwrap())
    false
  } catch {
    @runtime.RuntimeError::DerivedFieldWriteForbidden(
      entity="ActorSocial",
      field="*",
    ) => true
    _ => false
  }
  assert_true(blocked_abstract_rel)

  let p1 = ctrl
    .find_one(
      "Person",
      @storage.MatchExp::Eq("name", @driver.SqlValue::Text("Alice")),
    )
    .unwrap()
  let b1 = ctrl
    .find_one(
      "Bot",
      @storage.MatchExp::Eq("name", @driver.SqlValue::Text("HelperBot")),
    )
    .unwrap()

  // Create concrete Follow (rawScore=2 -> effectiveScore=20 -> not StrongSocial)
  let f_link = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "Follow",
      p1.id().unwrap(),
      b1.id().unwrap(),
      properties=Map([("rawScore", @driver.SqlValue::Int(2L))]),
    )
  let f_id = f_link.id().unwrap()
  let f_after = ctrl
    .storage(@kernel.Cap::mint())
    .find_relation_by_id(driver, "Follow", f_id)
    .unwrap()
  assert_eq(f_after.get("effectiveScore"), Some(@driver.SqlValue::Int(20L)))
  assert_eq(
    ctrl.get_global_value("totalSocial"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    ctrl.get_global_value("totalStrongSocial"),
    Some(@driver.SqlValue::Int(0L)),
  )

  // Create concrete Mute on the SAME (p1, b1) pair -> totalSocial=2, totalStrongSocial=0
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "Mute",
      p1.id().unwrap(),
      b1.id().unwrap(),
      properties=Map([("reason", @driver.SqlValue::Text("noisy"))]),
    )
  assert_eq(
    ctrl.get_global_value("totalSocial"),
    Some(@driver.SqlValue::Int(2L)),
  )
  assert_eq(
    ctrl.get_global_value("totalStrongSocial"),
    Some(@driver.SqlValue::Int(0L)),
  )
  let p1_with_two = ctrl
    .find_one(
      "Person",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1.id().unwrap())),
    )
    .unwrap()
  assert_eq(p1_with_two.get("socialCount"), Some(@driver.SqlValue::Int(2L)))

  // Update Follow rawScore=8 -> effectiveScore=80 -> enters StrongSocial -> totalStrongSocial=1
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_relation(
      "Follow",
      f_id,
      Map([("rawScore", @driver.SqlValue::Int(8L))]),
    )
  let f_boosted = ctrl
    .storage(@kernel.Cap::mint())
    .find_relation_by_id(driver, "Follow", f_id)
    .unwrap()
  assert_eq(f_boosted.get("effectiveScore"), Some(@driver.SqlValue::Int(80L)))
  assert_eq(
    ctrl.get_global_value("totalStrongSocial"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_true(follow_score.read_last_values.contains(20L))

  // Delete Follow -> totalSocial=1, totalStrongSocial=0 (Mute preserved!)
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .delete_relation("Follow", p1.id().unwrap(), b1.id().unwrap())
  assert_eq(
    ctrl.get_global_value("totalSocial"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    ctrl.get_global_value("totalStrongSocial"),
    Some(@driver.SqlValue::Int(0L)),
  )
}

///|
async test "Controller MergedRelation concrete-input Scheduler property, FilteredRelation cascade, and common_properties DerivedFieldGuard on SQLite" {
  let db = @driver.SqliteDriver::open_memory()
  verify_m2_merged_relation_and_common_derived_suite(db)
  @driver.DatabaseDriver::close(db)
}

///|
async test "Controller MergedRelation concrete-input Scheduler property, FilteredRelation cascade, and common_properties DerivedFieldGuard on PostgreSQL" {
  @driver.with_isolated_pg_db("q03_c2_m2_ctrl", async fn(pg) {
    verify_m2_merged_relation_and_common_derived_suite(pg)
  })
}

///|
/// Custom handle computing `doubledWeight = weight * 2` on a MergedRelation common_property.
priv struct RelDoubledWeightHandle {
  handle_id : String
  relation_name : String
  property_name : String
}

///|
impl @runtime.ComputationHandle for RelDoubledWeightHandle with fn id(self) {
  self.handle_id
}

///|
impl @runtime.ComputationHandle for RelDoubledWeightHandle with fn target(self) {
  @runtime.ComputationTarget::Property(
    entity=self.relation_name,
    property=self.property_name,
  )
}

///|
impl @runtime.ComputationHandle for RelDoubledWeightHandle with fn kind(_self) {
  @runtime.ComputationKind::DataBased
}

///|
impl @runtime.ComputationHandle for RelDoubledWeightHandle with fn data_dep_sources(
  self,
) {
  [self.relation_name, self.relation_name + ".weight"]
}

///|
impl @runtime.ComputationHandle for RelDoubledWeightHandle with fn event_dep_sources(
  _self,
) {
  []
}

///|
impl @runtime.ComputationHandle for RelDoubledWeightHandle with fn plan_incremental(
  self,
  event,
) {
  if event.record_name != self.relation_name {
    return @runtime.IncrementalPlan::Skip("unrelated")
  }
  match event.kind {
    @core.MutationEventKind::Update =>
      if event.changed_keys.contains("weight") {
        @runtime.IncrementalPlan::Incremental(["weight"], true)
      } else {
        @runtime.IncrementalPlan::Skip("weight unchanged")
      }
    _ => @runtime.IncrementalPlan::Skip("phase A")
  }
}

///|
impl @runtime.ComputationHandle for RelDoubledWeightHandle with fn resolve_target_ids(
  self,
  _ctx,
  event,
) {
  if event.record_name == self.relation_name && event.record_id.length() > 0 {
    [event.record_id]
  } else {
    []
  }
}

///|
impl @runtime.ComputationHandle for RelDoubledWeightHandle with fn compute_full(
  self,
  ctx,
  host_id,
) {
  match host_id {
    Some(lid) =>
      match ctx.find_relation_by_id(self.relation_name, lid) {
        Some(rec) => {
          let w = match rec.get("weight") {
            Some(@driver.SqlValue::Int(n)) => n
            _ => 0L
          }
          @runtime.ComputationOutput::Value(@driver.SqlValue::Int(w * 2L))
        }
        None => @runtime.ComputationOutput::Skip
      }
    None => @runtime.ComputationOutput::Skip
  }
}

///|
impl @runtime.ComputationHandle for RelDoubledWeightHandle with fn compute_incremental(
  self,
  ctx,
  _event,
  host_id,
  _last_value,
) {
  @runtime.ComputationHandle::compute_full(self, ctx, host_id)
}

///|
impl @runtime.ComputationHandle for RelDoubledWeightHandle with fn apply_event(
  _self,
  _ctx,
  _event,
  _host_id,
  _current,
) {
  @runtime.ComputationOutput::Skip
}

///|
/// Regression suite for MergedRelation common_properties (`MergedRelation.common_properties` derived property across
/// `Schema::derived_fields`, `ComputationRegistry::resolve_schema_handles(strict=true)`,
/// `DerivedFieldGuard`, and `Controller` execution), InlineFkHost Count (`CountHandle` `InlineFkHost`
/// on `MergedEntity` concrete input and `FilteredEntity` host), and synthetic event isolation (Controller
/// `Count` convergence with zero synthetic base-table event leakage).
async fn verify_c5_runtime_and_count_regressions_suite(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  // ---- Part A: (MergedRelation.common_properties derived field) ----
  let node = @core.Entity::new("Node", properties=[
    @core.Property::string("name", nullable=false),
  ])
  let rel_a = @core.Relation::new(
    name=Some("RelA"),
    source="Node",
    source_property="outA",
    target="Node",
    target_property="inA",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[@core.Property::string("tagA")],
  )
  let rel_b = @core.Relation::new(
    name=Some("RelB"),
    source="Node",
    source_property="outB",
    target="Node",
    target_property="inB",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[@core.Property::string("tagB")],
  )
  let all_links = @core.Relation::merged(
    name="AllLinks",
    source="Node",
    source_property="allOut",
    target="Node",
    target_property="allIn",
    cardinality=@core.Cardinality::ManyToMany,
    input_relations=["RelA", "RelB"],
    common_properties=[
      @core.Property::int(
        "weight",
        default_value=Some(@core.DefaultValueSpec::literal(Json::number(1.0))),
      ),
      @core.Property::int(
        "doubledWeight",
        computation=Some(
          @core.ComputationSpec::Custom({
            name: "rel_doubled_weight",
            data_deps: [],
            event_deps: [],
            attribute_query: ["weight"],
            use_last_value: false,
            async_config: None,
            config: None,
          }),
        ),
      ),
    ],
  )
  let schema_a = @core.Schema::new(entities=[node], relations=[
    rel_a, rel_b, all_links,
  ])
  // 1. Schema::derived_fields MUST include MergedRelation.common_properties derived field
  assert_true(schema_a.derived_fields().contains(("AllLinks", "doubledWeight")))
  // 2. DerivedFieldGuard MUST protect AllLinks AND its concrete inputs RelA / RelB
  let guard_a = @runtime.DerivedFieldGuard::from_schema(schema_a)
  assert_true(guard_a.is_derived_field("AllLinks", "doubledWeight"))
  assert_true(guard_a.is_derived_field("RelA", "doubledWeight"))
  assert_true(guard_a.is_derived_field("RelB", "doubledWeight"))
  // 3. ComputationRegistry::resolve_schema_handles(strict=true) MUST resolve common_properties handle
  let reg_a = @runtime.ComputationRegistry::new()
  reg_a.register_custom_factory("rel_doubled_weight", (id, target, _spec) => {
    match target {
      @runtime.ComputationTarget::Property(entity~, property~) =>
        (
          { handle_id: id, relation_name: entity, property_name: property, } :
          RelDoubledWeightHandle)
      _ => raise @runtime.RuntimeError::Unsupported("expected property target")
    }
  })
  let resolved_handles = reg_a.resolve_schema_handles(schema_a)
  assert_eq(resolved_handles.length(), 1)
  assert_eq(resolved_handles[0].id(), "AllLinks.doubledWeight")

  let ctrl_a = @runtime.Controller::new(
    schema_a,
    driver,
    @kernel.Cap::mint(),
    registry=reg_a,
  )
  ctrl_a.setup()
  let n1 = ctrl_a
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Node", Map([("name", @driver.SqlValue::Text("N1"))]))
  let n2 = ctrl_a
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Node", Map([("name", @driver.SqlValue::Text("N2"))]))
  // External write to RelA.doubledWeight MUST be rejected by DerivedFieldGuard
  let blocked_create_derived = try {
    let _ = ctrl_a
      .test_writer(@test_support.TestCap::mint())
      .create_relation(
        "RelA",
        n1.id().unwrap(),
        n2.id().unwrap(),
        properties=Map([("doubledWeight", @driver.SqlValue::Int(999L))]),
      )
    false
  } catch {
    @runtime.RuntimeError::DerivedFieldWriteForbidden(
      entity="RelA",
      field="doubledWeight",
    ) => true
    _ => false
  }
  assert_true(blocked_create_derived)

  let la = ctrl_a
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "RelA",
      n1.id().unwrap(),
      n2.id().unwrap(),
      properties=Map([("weight", @driver.SqlValue::Int(7L))]),
    )
  let la_id = la.id().unwrap()
  let la_after = ctrl_a
    .storage(@kernel.Cap::mint())
    .find_relation_by_id(driver, "RelA", la_id)
    .unwrap()
  assert_eq(la_after.get("doubledWeight"), Some(@driver.SqlValue::Int(14L)))

  let lb = ctrl_a
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "RelB",
      n1.id().unwrap(),
      n2.id().unwrap(),
      properties=Map([("weight", @driver.SqlValue::Int(3L))]),
    )
  let lb_after = ctrl_a
    .storage(@kernel.Cap::mint())
    .find_relation_by_id(driver, "RelB", lb.id().unwrap())
    .unwrap()
  assert_eq(lb_after.get("doubledWeight"), Some(@driver.SqlValue::Int(6L)))

  let blocked_upd_derived = try {
    let _ = ctrl_a
      .test_writer(@test_support.TestCap::mint())
      .update_relation(
        "RelA",
        la_id,
        Map([("doubledWeight", @driver.SqlValue::Int(888L))]),
      )
    false
  } catch {
    @runtime.RuntimeError::DerivedFieldWriteForbidden(
      entity="RelA",
      field="doubledWeight",
    ) => true
    _ => false
  }
  assert_true(blocked_upd_derived)

  let _ = ctrl_a
    .test_writer(@test_support.TestCap::mint())
    .update_relation(
      "RelA",
      la_id,
      Map([("weight", @driver.SqlValue::Int(20L))]),
    )
  let la_upd = ctrl_a
    .storage(@kernel.Cap::mint())
    .find_relation_by_id(driver, "RelA", la_id)
    .unwrap()
  assert_eq(la_upd.get("doubledWeight"), Some(@driver.SqlValue::Int(40L)))

  // ---- Part B: (CountHandle InlineFkHost on MergedEntity concrete input & FilteredEntity host) ----
  let dept = @core.Entity::new("C5Dept", properties=[
    @core.Property::string("title", nullable=false),
    @core.Property::boolean(
      "isActive",
      default_value=Some(@core.DefaultValueSpec::literal(Json::boolean(true))),
    ),
    @core.Property::int(
      "memberCount",
      computation=Some(
        @core.ComputationSpec::Count(
          @core.CountSpec::new(
            record_name="C5Person",
            property_name=Some("members"),
          ),
        ),
      ),
    ),
  ])
  let active_dept = @core.Entity::filtered(
    "C5ActiveDept",
    base_entity="C5Dept",
    match_exp=@core.BoolExp::atom(
      "isActive",
      @core.MatchOp::eq(Json::boolean(true)),
    ),
  )
  let person = @core.Entity::new("C5Person", properties=[
    @core.Property::string("name", nullable=false),
    @core.Property::int(
      "deptCount",
      computation=Some(
        @core.ComputationSpec::Count(
          @core.CountSpec::new(record_name="C5Dept", property_name=Some("dept")),
        ),
      ),
    ),
    @core.Property::int(
      "activeDeptCount",
      computation=Some(
        @core.ComputationSpec::Count(
          @core.CountSpec::new(
            record_name="C5ActiveDept",
            property_name=Some("dept"),
          ),
        ),
      ),
    ),
  ])
  let org = @core.Entity::new("C5Org", properties=[
    @core.Property::string("name", nullable=false),
    @core.Property::string("code", nullable=false),
  ])
  let actor = @core.Entity::merged("C5Actor", input_entities=[
    "C5Person", "C5Org",
  ])
  let person_dept = @core.Relation::new(
    name=Some("C5PersonDept"),
    source="C5Person",
    source_property="dept",
    target="C5Dept",
    target_property="members",
    cardinality=@core.Cardinality::ManyToOne,
  )
  // Also test FilteredEntity host (`C5ActiveUser`) mounting an InlineFkHost Count handle directly
  let team = @core.Entity::new("C5Team", properties=[
    @core.Property::string("title", nullable=false),
  ])
  let user = @core.Entity::new("C5User", properties=[
    @core.Property::string("name", nullable=false),
    @core.Property::boolean(
      "active",
      default_value=Some(@core.DefaultValueSpec::literal(Json::boolean(true))),
    ),
    @core.Property::int("teamCount"),
  ])
  let active_user = @core.Entity::filtered(
    "C5ActiveUser",
    base_entity="C5User",
    match_exp=@core.BoolExp::atom(
      "active",
      @core.MatchOp::eq(Json::boolean(true)),
    ),
  )
  let user_team = @core.Relation::new(
    name=Some("C5UserTeam"),
    source="C5User",
    source_property="team",
    target="C5Team",
    target_property="users",
    cardinality=@core.Cardinality::ManyToOne,
  )

  let schema_b = @core.Schema::new(
    entities=[dept, active_dept, person, org, actor, team, user, active_user],
    relations=[person_dept, user_team],
  )
  let reg_b = @runtime.ComputationRegistry::new()
  @computations.register_builtin_computations(reg_b)
  // Mount CountHandle directly on FilteredEntity host `C5ActiveUser.teamCount`
  let active_user_team_count = @computations.CountHandle::new(
    "C5ActiveUser.teamCount",
    @runtime.ComputationTarget::Property(
      entity="C5ActiveUser",
      property="teamCount",
    ),
    @core.CountSpec::new(record_name="C5Team", property_name=Some("team")),
    schema=Some(schema_b),
  )
  reg_b.register_handle(@kernel.Cap::mint(), active_user_team_count)
  let ctrl_b = @runtime.Controller::new(
    schema_b,
    driver,
    @kernel.Cap::mint(),
    registry=reg_b,
  )
  ctrl_b.setup()

  let d1 = ctrl_b
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "C5Dept",
      Map([("title", @driver.SqlValue::Text("Engineering"))]),
    )
  let d1_id = d1.id().unwrap()
  let d2 = ctrl_b
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "C5Dept",
      Map([
        ("title", @driver.SqlValue::Text("Archive")),
        ("isActive", @driver.SqlValue::Bool(false)),
      ]),
    )
  let d2_id = d2.id().unwrap()

  // Create Person linked to active Dept d1 -> deptCount=1, activeDeptCount=1, d1.memberCount=1
  let p1 = ctrl_b
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "C5Person",
      Map([
        ("name", @driver.SqlValue::Text("Alice")),
        ("dept", @driver.SqlValue::Text(d1_id)),
      ]),
    )
  let p1_id = p1.id().unwrap()
  let p1_r1 = ctrl_b
    .find_one(
      "C5Person",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1_id)),
    )
    .unwrap()
  assert_eq(p1_r1.get("deptCount"), Some(@driver.SqlValue::Int(1L)))
  assert_eq(p1_r1.get("activeDeptCount"), Some(@driver.SqlValue::Int(1L)))
  let d1_r1 = ctrl_b
    .find_one(
      "C5Dept",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(d1_id)),
    )
    .unwrap()
  assert_eq(d1_r1.get("memberCount"), Some(@driver.SqlValue::Int(1L)))

  // Rebind Person to inactive Dept d2 -> deptCount=1, activeDeptCount=0, d1.memberCount=0, d2.memberCount=1
  let _ = ctrl_b
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "C5Person",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1_id)),
      Map([("dept", @driver.SqlValue::Text(d2_id))]),
    )
  let p1_r2 = ctrl_b
    .find_one(
      "C5Person",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1_id)),
    )
    .unwrap()
  assert_eq(p1_r2.get("deptCount"), Some(@driver.SqlValue::Int(1L)))
  assert_eq(p1_r2.get("activeDeptCount"), Some(@driver.SqlValue::Int(0L)))
  let d1_r2 = ctrl_b
    .find_one(
      "C5Dept",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(d1_id)),
    )
    .unwrap()
  let d2_r2 = ctrl_b
    .find_one(
      "C5Dept",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(d2_id)),
    )
    .unwrap()
  assert_eq(d1_r2.get("memberCount"), Some(@driver.SqlValue::Int(0L)))
  assert_eq(d2_r2.get("memberCount"), Some(@driver.SqlValue::Int(1L)))

  // Activate d2 -> activeDeptCount becomes 1
  let _ = ctrl_b
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "C5Dept",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(d2_id)),
      Map([("isActive", @driver.SqlValue::Bool(true))]),
    )
  let p1_r3 = ctrl_b
    .find_one(
      "C5Person",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1_id)),
    )
    .unwrap()
  assert_eq(p1_r3.get("activeDeptCount"), Some(@driver.SqlValue::Int(1L)))

  // Unbind dept -> deptCount=0, activeDeptCount=0
  let _ = ctrl_b
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "C5Person",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1_id)),
      Map([("dept", @driver.SqlValue::Null)]),
    )
  let p1_r4 = ctrl_b
    .find_one(
      "C5Person",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1_id)),
    )
    .unwrap()
  assert_eq(p1_r4.get("deptCount"), Some(@driver.SqlValue::Int(0L)))
  assert_eq(p1_r4.get("activeDeptCount"), Some(@driver.SqlValue::Int(0L)))

  // FilteredEntity host `C5ActiveUser.teamCount` (InlineFkHost) convergence
  let t1 = ctrl_b
    .test_writer(@test_support.TestCap::mint())
    .create_fact("C5Team", Map([("title", @driver.SqlValue::Text("Core"))]))
  let t1_id = t1.id().unwrap()
  let u1 = ctrl_b
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "C5User",
      Map([
        ("name", @driver.SqlValue::Text("Bob")),
        ("active", @driver.SqlValue::Bool(true)),
        ("team", @driver.SqlValue::Text(t1_id)),
      ]),
    )
  let u1_id = u1.id().unwrap()
  let u1_r1 = ctrl_b
    .find_one(
      "C5ActiveUser",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(u1_id)),
    )
    .unwrap()
  assert_eq(u1_r1.get("teamCount"), Some(@driver.SqlValue::Int(1L)))
  let _ = ctrl_b
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "C5User",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(u1_id)),
      Map([("team", @driver.SqlValue::Null)]),
    )
  let u1_r2 = ctrl_b
    .find_one(
      "C5ActiveUser",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(u1_id)),
    )
    .unwrap()
  assert_eq(u1_r2.get("teamCount"), Some(@driver.SqlValue::Int(0L)))

  // ---- Part C: (Controller Count convergence + zero synthetic base events in DispatchResult) ----
  let fi_p = @core.Entity::new("C5FiPerson", properties=[
    @core.Property::string("name", nullable=false),
    @core.Property::boolean(
      "active",
      default_value=Some(@core.DefaultValueSpec::literal(Json::boolean(false))),
    ),
  ])
  let fi_o = @core.Entity::new("C5FiOrg", properties=[
    @core.Property::string("name", nullable=false),
  ])
  let fi_ap = @core.Entity::filtered(
    "C5FiActivePerson",
    base_entity="C5FiPerson",
    match_exp=@core.BoolExp::atom(
      "active",
      @core.MatchOp::eq(Json::boolean(true)),
    ),
  )
  let fi_aa = @core.Entity::merged("C5FiActiveActor", input_entities=[
    "C5FiActivePerson", "C5FiOrg",
  ])
  let cnt_aa = @core.RealDictionary::new(
    "c5ActiveActorCount",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(
        @core.CountSpec::new(record_name="C5FiActiveActor"),
      ),
    ),
  )
  let cnt_ap = @core.RealDictionary::new(
    "c5ActivePersonCount",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(
        @core.CountSpec::new(record_name="C5FiActivePerson"),
      ),
    ),
  )
  let schema_c = @core.Schema::new(
    entities=[fi_p, fi_o, fi_ap, fi_aa],
    dictionaries=[cnt_aa, cnt_ap],
    interactions=[
      @core.Interaction::new(
        name="createFiOrg",
        action=@core.Action::new("create"),
      ),
    ],
  )
  let reg_c = @runtime.ComputationRegistry::new()
  @computations.register_builtin_computations(reg_c)
  let ctrl_c = @runtime.Controller::new(
    schema_c,
    driver,
    @kernel.Cap::mint(),
    registry=reg_c,
  )
  ctrl_c.register_action("createFiOrg", async fn(wctx, ictx) {
    let _ = wctx.create_fact(
      "C5FiOrg",
      Map([("name", ictx.payload.get("name").unwrap())]),
    )
  })
  ctrl_c.setup()
  let d_res = ctrl_c.dispatch(
    "createFiOrg",
    @runtime.InteractionContext::new(
      payload=Map([("name", @driver.SqlValue::Text("OrgX"))]),
    ),
  )
  for ev in d_res.mutations {
    assert_true(!ev.record_name.has_prefix("__"))
  }
  assert_eq(
    ctrl_c.get_global_value("c5ActiveActorCount"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    ctrl_c.get_global_value("c5ActivePersonCount"),
    Some(@driver.SqlValue::Int(0L)),
  )
  let fp1 = ctrl_c
    .test_writer(@test_support.TestCap::mint())
    .create_fact("C5FiPerson", Map([("name", @driver.SqlValue::Text("Carol"))]))
  assert_eq(
    ctrl_c.get_global_value("c5ActiveActorCount"),
    Some(@driver.SqlValue::Int(1L)),
  )
  let _ = ctrl_c
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "C5FiPerson",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(fp1.id().unwrap())),
      Map([("active", @driver.SqlValue::Bool(true))]),
    )
  assert_eq(
    ctrl_c.get_global_value("c5ActiveActorCount"),
    Some(@driver.SqlValue::Int(2L)),
  )
  assert_eq(
    ctrl_c.get_global_value("c5ActivePersonCount"),
    Some(@driver.SqlValue::Int(1L)),
  )
  let _ = ctrl_c
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "C5FiPerson",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(fp1.id().unwrap())),
    )
  assert_eq(
    ctrl_c.get_global_value("c5ActiveActorCount"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    ctrl_c.get_global_value("c5ActivePersonCount"),
    Some(@driver.SqlValue::Int(0L)),
  )
}

///|
async test "regressions (MergedRelation.common_properties derived, InlineFkHost Count on merged input & FilteredEntity, zero synthetic base leak) on SQLite" {
  let db = @driver.SqliteDriver::open_memory()
  verify_c5_runtime_and_count_regressions_suite(db)
  @driver.DatabaseDriver::close(db)
}

///|
async test "regressions (MergedRelation.common_properties derived, InlineFkHost Count on merged input & FilteredEntity, zero synthetic base leak) on PostgreSQL" {
  @driver.with_isolated_pg_db("q03_c2_c5_rt", async fn(pg) {
    verify_c5_runtime_and_count_regressions_suite(pg)
  })
}

///|
/// Regression suite for FilteredEntity/FilteredRelation leave/re-enter convergence:
/// 1. FilteredEntity (`C6ActiveUser`) leave -> outside JoinTableLink add / InlineFkHost clear -> re-enter:
///    verifies DataBased Property counts (`InlineFkHost` teamCount & `JoinTableLink` tagCount) recompute
///    accurately on view re-entry (never stale, never double-incremented to 2), cascading into 2-level
///    downstream FilteredEntity (`C6HighTagActiveUser`) + global Count;
/// 2. FilteredRelation (`C6FRActive`) leave -> outside weight update -> re-enter:
///    verifies DataBased Property (`doubledWeight`) recomputes accurately (`10 -> 18`), cascading into
///    downstream FilteredRelation (`C6FRHeavy`) + global Count;
/// 3. EventBased (`StateMachine`) mounted on FilteredEntity preserves non-null state across view leave/re-entry.
async fn verify_c6_view_reentry_regressions_suite(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let team = @core.Entity::new("C6Team", properties=[
    @core.Property::string("title", nullable=false),
  ])
  let tag = @core.Entity::new("C6Tag", properties=[
    @core.Property::string("label", nullable=false),
  ])
  let user = @core.Entity::new("C6User", properties=[
    @core.Property::string("name", nullable=false),
    @core.Property::boolean(
      "active",
      default_value=Some(@core.DefaultValueSpec::literal(Json::boolean(true))),
    ),
    @core.Property::int("teamCount"),
    @core.Property::int("tagCount"),
    @core.Property::string("stage"),
  ])
  let active_user = @core.Entity::filtered(
    "C6ActiveUser",
    base_entity="C6User",
    match_exp=@core.BoolExp::atom(
      "active",
      @core.MatchOp::eq(Json::boolean(true)),
    ),
  )
  let high_tag_active_user = @core.Entity::filtered(
    "C6HighTagActiveUser",
    base_entity="C6ActiveUser",
    match_exp=@core.BoolExp::atom(
      "tagCount",
      @core.MatchOp::gte(Json::number(2.0)),
    ),
  )
  let user_team = @core.Relation::new(
    name=Some("C6UserTeam"),
    source="C6User",
    source_property="team",
    target="C6Team",
    target_property="members",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let user_tags = @core.Relation::new(
    name=Some("C6UserTags"),
    source="C6User",
    source_property="tags",
    target="C6Tag",
    target_property="users",
    cardinality=@core.Cardinality::ManyToMany,
  )
  let base_rel = @core.Relation::new(
    name=Some("C6Rel"),
    source="C6User",
    source_property="outRels",
    target="C6Team",
    target_property="inRels",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::boolean(
        "enabled",
        default_value=Some(@core.DefaultValueSpec::literal(Json::boolean(true))),
      ),
      @core.Property::int(
        "weight",
        default_value=Some(@core.DefaultValueSpec::literal(Json::number(1.0))),
      ),
      @core.Property::int("doubledWeight"),
    ],
  )
  let fr_active = @core.Relation::filtered(
    name="C6FRActive",
    base_relation="C6Rel",
    source="C6User",
    source_property="activeOutRels",
    target="C6Team",
    target_property="activeInRels",
    cardinality=@core.Cardinality::ManyToMany,
    match_exp=@core.BoolExp::atom(
      "enabled",
      @core.MatchOp::eq(Json::boolean(true)),
    ),
  )
  let fr_heavy = @core.Relation::filtered(
    name="C6FRHeavy",
    base_relation="C6FRActive",
    source="C6User",
    source_property="heavyOutRels",
    target="C6Team",
    target_property="heavyInRels",
    cardinality=@core.Cardinality::ManyToMany,
    match_exp=@core.BoolExp::atom(
      "doubledWeight",
      @core.MatchOp::gte(Json::number(15.0)),
    ),
  )
  let high_tag_cnt = @core.RealDictionary::new(
    "c6HighTagActiveUserCount",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(
        @core.CountSpec::new(record_name="C6HighTagActiveUser"),
      ),
    ),
  )
  let heavy_rel_cnt = @core.RealDictionary::new(
    "c6HeavyActiveRelCount",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(
        @core.CountSpec::new(record_name="C6FRHeavy"),
      ),
    ),
  )
  let schema = @core.Schema::new(
    entities=[team, tag, user, active_user, high_tag_active_user],
    relations=[user_team, user_tags, base_rel, fr_active, fr_heavy],
    dictionaries=[high_tag_cnt, heavy_rel_cnt],
    interactions=[
      @core.Interaction::new(
        name="c6Publish",
        action=@core.Action::new("publish"),
        payload=Some(
          @core.Payload::new([
            @core.PayloadItem::new(
              "userId",
              @core.PayloadItemType::Scalar(@core.ScalarType::String),
              required=true,
            ),
          ]),
        ),
      ),
    ],
  )
  let reg = @runtime.ComputationRegistry::new()
  @computations.register_builtin_computations(reg)
  reg.register_handle(
    @kernel.Cap::mint(),
    @computations.CountHandle::new(
      "C6ActiveUser.teamCount",
      @runtime.ComputationTarget::Property(
        entity="C6ActiveUser",
        property="teamCount",
      ),
      @core.CountSpec::new(record_name="C6Team", property_name=Some("team")),
      schema=Some(schema),
    ),
  )
  reg.register_handle(
    @kernel.Cap::mint(),
    @computations.CountHandle::new(
      "C6ActiveUser.tagCount",
      @runtime.ComputationTarget::Property(
        entity="C6ActiveUser",
        property="tagCount",
      ),
      @core.CountSpec::new(record_name="C6Tag", property_name=Some("tags")),
      schema=Some(schema),
    ),
  )
  reg.register_handle(
    @kernel.Cap::mint(),
    (
      {
        handle_id: "C6FRActive.doubledWeight",
        relation_name: "C6FRActive",
        property_name: "doubledWeight",
      } : RelDoubledWeightHandle),
  )
  // EventBased StateMachine mounted on FilteredEntity `C6ActiveUser.stage`
  reg.register_handle(
    @kernel.Cap::mint(),
    @computations.StateMachineHandle::new(
      "C6ActiveUser.stage",
      @runtime.ComputationTarget::Property(
        entity="C6ActiveUser",
        property="stage",
      ),
      @core.StateMachineSpec::new(
        states=[
          @core.StateNodeSpec::new("draft"),
          @core.StateNodeSpec::new("published"),
        ],
        initial_state="draft",
        transfers=[
          @core.StateTransferSpec::new(
            current="draft",
            next="published",
            trigger_record=@core.interaction_event_entity_name,
            trigger_mutation=@core.MutationEventKind::Create,
            trigger_match=Some(
              @core.BoolExp::atom(
                "interaction_name",
                @core.MatchOp::eq(Json::string("c6Publish")),
              ),
            ),
            target_id_path="payload.userId",
          ),
        ],
      ),
    ),
  )

  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    @kernel.Cap::mint(),
    registry=reg,
  )
  ctrl.register_action("c6Publish", async fn(wctx, _ictx) {
    let _ = wctx.find_records("C6Team")
  })
  ctrl.setup()

  let t1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("C6Team", Map([("title", @driver.SqlValue::Text("Platform"))]))
  let t1_id = t1.id().unwrap()
  let g1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("C6Tag", Map([("label", @driver.SqlValue::Text("alpha"))]))
  let g1_id = g1.id().unwrap()
  let g2 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("C6Tag", Map([("label", @driver.SqlValue::Text("beta"))]))
  let g2_id = g2.id().unwrap()

  // 1. FilteredEntity enter -> teamCount=1, tagCount=1, stage="draft"
  let u1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "C6User",
      Map([
        ("name", @driver.SqlValue::Text("Alice")),
        ("active", @driver.SqlValue::Bool(true)),
        ("team", @driver.SqlValue::Text(t1_id)),
      ]),
    )
  let u1_id = u1.id().unwrap()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation("C6UserTags", u1_id, g1_id)
  let u1_enter = ctrl
    .find_one(
      "C6ActiveUser",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(u1_id)),
    )
    .unwrap()
  assert_eq(u1_enter.get("teamCount"), Some(@driver.SqlValue::Int(1L)))
  assert_eq(u1_enter.get("tagCount"), Some(@driver.SqlValue::Int(1L)))
  assert_eq(u1_enter.get("stage"), Some(@driver.SqlValue::Text("draft")))
  assert_eq(
    ctrl.get_global_value("c6HighTagActiveUserCount"),
    Some(@driver.SqlValue::Int(0L)),
  )

  // Transition EventBased stage -> "published"
  let _ = ctrl.dispatch(
    "c6Publish",
    @runtime.InteractionContext::new(
      payload=Map([("userId", @driver.SqlValue::Text(u1_id))]),
    ),
  )
  let u1_pub = ctrl
    .find_one(
      "C6ActiveUser",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(u1_id)),
    )
    .unwrap()
  assert_eq(u1_pub.get("stage"), Some(@driver.SqlValue::Text("published")))

  // Leave view (`active=false`), add g2 while outside view, then re-enter (`active=true`)
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "C6User",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(u1_id)),
      Map([("active", @driver.SqlValue::Bool(false))]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation("C6UserTags", u1_id, g2_id)
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "C6User",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(u1_id)),
      Map([("active", @driver.SqlValue::Bool(true))]),
    )
  let u1_reenter1 = ctrl
    .find_one(
      "C6ActiveUser",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(u1_id)),
    )
    .unwrap()
  // teamCount MUST remain 1 (NOT corrupted to 2!), tagCount MUST be 2 (NOT stale 1!),
  // stage MUST remain "published" (EventBased NOT clobbered back to "draft"!),
  // and 2-level downstream C6HighTagActiveUser count MUST converge to 1!
  assert_eq(u1_reenter1.get("teamCount"), Some(@driver.SqlValue::Int(1L)))
  assert_eq(u1_reenter1.get("tagCount"), Some(@driver.SqlValue::Int(2L)))
  assert_eq(u1_reenter1.get("stage"), Some(@driver.SqlValue::Text("published")))
  assert_eq(
    ctrl.get_global_value("c6HighTagActiveUserCount"),
    Some(@driver.SqlValue::Int(1L)),
  )

  // Leave view again, clear team=Null and unlink g1 while outside view, then re-enter
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "C6User",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(u1_id)),
      Map([("active", @driver.SqlValue::Bool(false))]),
    )
  assert_eq(
    ctrl.get_global_value("c6HighTagActiveUserCount"),
    Some(@driver.SqlValue::Int(0L)),
  )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "C6User",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(u1_id)),
      Map([("team", @driver.SqlValue::Null)]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .delete_relation("C6UserTags", u1_id, g1_id)
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "C6User",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(u1_id)),
      Map([("active", @driver.SqlValue::Bool(true))]),
    )
  let u1_reenter2 = ctrl
    .find_one(
      "C6ActiveUser",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(u1_id)),
    )
    .unwrap()
  assert_eq(u1_reenter2.get("teamCount"), Some(@driver.SqlValue::Int(0L)))
  assert_eq(u1_reenter2.get("tagCount"), Some(@driver.SqlValue::Int(1L)))
  assert_eq(u1_reenter2.get("stage"), Some(@driver.SqlValue::Text("published")))
  assert_eq(
    ctrl.get_global_value("c6HighTagActiveUserCount"),
    Some(@driver.SqlValue::Int(0L)),
  )

  // 2. FilteredRelation (`C6FRActive`) enter -> leave -> outside weight update -> re-enter
  let link = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "C6Rel",
      u1_id,
      t1_id,
      properties=Map([
        ("enabled", @driver.SqlValue::Bool(true)),
        ("weight", @driver.SqlValue::Int(5L)),
      ]),
    )
  let lid = link.id().unwrap()
  let link_enter = ctrl
    .storage(@kernel.Cap::mint())
    .find_relation_by_id(driver, "C6FRActive", lid)
    .unwrap()
  assert_eq(link_enter.get("doubledWeight"), Some(@driver.SqlValue::Int(10L)))
  assert_eq(
    ctrl.get_global_value("c6HeavyActiveRelCount"),
    Some(@driver.SqlValue::Int(0L)),
  )

  // Leave FilteredRelation (`enabled=false`), update weight=9 while outside, then re-enter (`enabled=true`)
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_relation(
      "C6Rel",
      lid,
      Map([("enabled", @driver.SqlValue::Bool(false))]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_relation("C6Rel", lid, Map([("weight", @driver.SqlValue::Int(9L))]))
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_relation(
      "C6Rel",
      lid,
      Map([("enabled", @driver.SqlValue::Bool(true))]),
    )
  let link_reenter = ctrl
    .storage(@kernel.Cap::mint())
    .find_relation_by_id(driver, "C6FRActive", lid)
    .unwrap()
  assert_eq(link_reenter.get("doubledWeight"), Some(@driver.SqlValue::Int(18L)))
  assert_eq(
    ctrl.get_global_value("c6HeavyActiveRelCount"),
    Some(@driver.SqlValue::Int(1L)),
  )
}

///|
async test "regression: FilteredEntity & FilteredRelation leave/mutate-outside/re-enter convergence and EventBased preservation on SQLite" {
  let db = @driver.SqliteDriver::open_memory()
  verify_c6_view_reentry_regressions_suite(db)
  @driver.DatabaseDriver::close(db)
}

///|
async test "regression: FilteredEntity & FilteredRelation leave/mutate-outside/re-enter convergence and EventBased preservation on PostgreSQL" {
  @driver.with_isolated_pg_db("q03_c2_c6_reentry", async fn(pg) {
    verify_c6_view_reentry_regressions_suite(pg)
  })
}
