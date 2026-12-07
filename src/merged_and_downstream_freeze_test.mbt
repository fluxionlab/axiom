///|
/// End-to-end tests for:
/// - `[Q03-C2-M1]`: Controller + DerivedFieldGuard + Count convergence over MergedEntity / concrete inputs / FilteredEntity-over-MergedEntity.
/// - `[Q03-C2-D1]`: Downstream Q-04 / Q-05 / Q-06 frozen public interface check:
///     1. Namespaced EventSource / Interaction (`<activityName>:<interactionName>`) in core + Controller::dispatch;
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
      default_value=Some(@core.DefaultValueSpec::Literal(Json::boolean(true))),
    ),
  ])
  let vendor = @core.Entity::new("Vendor", properties=[
    @core.Property::string("name", nullable=false),
    @core.Property::string("vendorCode", nullable=false),
    @core.Property::boolean(
      "isActive",
      default_value=Some(@core.DefaultValueSpec::Literal(Json::boolean(false))),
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
      @core.MatchOp::Eq(Json::boolean(true)),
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
  @computations.register_builtin_computations(registry, schema)
  let ctrl = @runtime.Controller::new(schema, driver, registry~)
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
    let _ = ctrl.create_fact(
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
  let c1 = ctrl.create_fact(
    "Customer",
    Map([("name", @driver.SqlValue::Text("Alice"))]),
  )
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
  let _ = ctrl.update_fact(
    "Vendor",
    @storage.MatchExp::Eq("vendorCode", @driver.SqlValue::Text("V1")),
    Map([("isActive", @driver.SqlValue::Bool(true))]),
  )
  assert_eq(
    ctrl.get_global_value("totalActiveContacts"),
    Some(@driver.SqlValue::Int(2L)),
  )

  // Delete Customer -> totalContacts=1, totalCustomers=0, totalActiveContacts=1
  let _ = ctrl.delete_fact(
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
async test "[Q03-C2-M1] Controller DerivedFieldGuard and Count convergence over MergedEntity on SQLite" {
  let db = @driver.SqliteDriver::open_memory()
  verify_m1_controller_and_counts_suite(db)
  @driver.DatabaseDriver::close(db)
}

///|
async test "[Q03-C2-M1] Controller DerivedFieldGuard and Count convergence over MergedEntity on PostgreSQL" {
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

  // 2. Build schema exercising ALL Q-04 / Q-05 / Q-06 frozen interfaces in reverse declaration order:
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
      @core.MatchOp::Eq(Json::boolean(true)),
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
        default_value=Some(@core.DefaultValueSpec::Literal(Json::number(0.0))),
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
      @core.MatchOp::Gte(Json::number(100.0)),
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
    ],
  )

  // Pre-seed a Membership link BEFORE Controller::setup() to exercise Scheduler::initialize_all on Relation Property target!
  let pre_storage = @storage.ERStorage::new(schema, driver.dialect())
  pre_storage.setup(driver)
  let u_seed = pre_storage.create(
    driver,
    "User",
    Map([("name", @driver.SqlValue::Text("SeedUser"))]),
    [],
  )
  let g_seed = pre_storage.create(
    driver,
    "Group",
    Map([("name", @driver.SqlValue::Text("SeedGroup"))]),
    [],
  )
  let seed_link = pre_storage.create_relation(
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
  @computations.register_builtin_computations(registry, schema)
  let ctrl = @runtime.Controller::new(schema, driver, clock~, registry~)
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
  ctrl.register_computation(rel_score_handle)
  ctrl.register_computation(task_expiry_handle)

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

  // 3. Controller::setup() runs Scheduler::initialize_all on Relation Property target (Path 1)!
  ctrl.setup()
  let initialized_seed = ctrl.storage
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
  let u2 = ctrl.create_fact(
    "User",
    Map([("name", @driver.SqlValue::Text("Bob"))]),
  )
  let link2 = ctrl.create_relation(
    "Membership",
    u2.id().unwrap(),
    g_seed.id().unwrap(),
    properties=Map([("rawScore", @driver.SqlValue::Int(5L))]),
  )
  let link2_id = link2.id().unwrap()
  let link2_after = ctrl.storage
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
  let link2_boosted = ctrl.storage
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

  // 6. BusinessTransactionScope::update_relation + DerivedFieldGuard on Relation derived property
  let bt_res = ctrl.run_in_business_transaction(
    @runtime.BusinessTransactionOptions::new(name="demote_link"),
    async fn(bt) {
      let guard_hit = try {
        let _ = bt.update_relation(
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
      assert_true(guard_hit)
      let _ = bt.update_relation(
        "Membership",
        link2_id,
        Map([("rawScore", @driver.SqlValue::Int(3L))]),
      )
      "ok"
    },
  )
  assert_eq(bt_res.value, "ok")
  let link2_demoted = ctrl.storage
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
    let _ = ctrl.update_relation(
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
  let t1 = ctrl.create_fact(
    "Task",
    Map([
      ("title", @driver.SqlValue::Text("Soon")),
      ("dueAt", @driver.SqlValue::Int(2000L)),
    ]),
  )
  let t2 = ctrl.create_fact(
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
  let t1_after = ctrl.storage
    .find_one(
      driver,
      "Task",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t1.id().unwrap())),
    )
    .unwrap()
  let t2_after = ctrl.storage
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
async test "[Q03-C2-D1] Downstream Q-04/Q-05/Q-06 frozen interfaces (namespaced Interaction, Scheduler relation Property 4 paths, recompute_time_dependent, get_env) on SQLite" {
  let db = @driver.SqliteDriver::open_memory()
  verify_d1_downstream_freeze_suite(db)
  @driver.DatabaseDriver::close(db)
}

///|
async test "[Q03-C2-D1] Downstream Q-04/Q-05/Q-06 frozen interfaces (namespaced Interaction, Scheduler relation Property 4 paths, recompute_time_dependent, get_env) on PostgreSQL" {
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
        default_value=Some(@core.DefaultValueSpec::Literal(Json::number(1.0))),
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
      @core.MatchOp::Gte(Json::number(50.0)),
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
  @computations.register_builtin_computations(registry, schema)
  let ctrl = @runtime.Controller::new(schema, driver, registry~)
  let follow_score : RelScoreHandle = {
    handle_id: "Follow.effectiveScore",
    relation_name: "Follow",
    property_name: "effectiveScore",
    read_last_values: [],
  }
  ctrl.register_computation(follow_score)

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
    let _ = ctrl.create_fact(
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
    let p_tmp = ctrl.create_fact(
      "Person",
      Map([("name", @driver.SqlValue::Text("Alice"))]),
    )
    let b_tmp = ctrl.create_fact(
      "Bot",
      Map([
        ("name", @driver.SqlValue::Text("HelperBot")),
        ("model", @driver.SqlValue::Text("v1")),
      ]),
    )
    let _ = ctrl.create_relation(
      "ActorSocial",
      p_tmp.id().unwrap(),
      b_tmp.id().unwrap(),
    )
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
  let f_link = ctrl.create_relation(
    "Follow",
    p1.id().unwrap(),
    b1.id().unwrap(),
    properties=Map([("rawScore", @driver.SqlValue::Int(2L))]),
  )
  let f_id = f_link.id().unwrap()
  let f_after = ctrl.storage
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
  let _ = ctrl.create_relation(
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
  let _ = ctrl.update_relation(
    "Follow",
    f_id,
    Map([("rawScore", @driver.SqlValue::Int(8L))]),
  )
  let f_boosted = ctrl.storage
    .find_relation_by_id(driver, "Follow", f_id)
    .unwrap()
  assert_eq(f_boosted.get("effectiveScore"), Some(@driver.SqlValue::Int(80L)))
  assert_eq(
    ctrl.get_global_value("totalStrongSocial"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_true(follow_score.read_last_values.contains(20L))

  // Delete Follow -> totalSocial=1, totalStrongSocial=0 (Mute preserved!)
  let _ = ctrl.delete_relation("Follow", p1.id().unwrap(), b1.id().unwrap())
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
async test "[Q03-C2-M2] Controller MergedRelation concrete-input Scheduler property, FilteredRelation cascade, and common_properties DerivedFieldGuard on SQLite" {
  let db = @driver.SqliteDriver::open_memory()
  verify_m2_merged_relation_and_common_derived_suite(db)
  @driver.DatabaseDriver::close(db)
}

///|
async test "[Q03-C2-M2] Controller MergedRelation concrete-input Scheduler property, FilteredRelation cascade, and common_properties DerivedFieldGuard on PostgreSQL" {
  @driver.with_isolated_pg_db("q03_c2_m2_ctrl", async fn(pg) {
    verify_m2_merged_relation_and_common_derived_suite(pg)
  })
}
