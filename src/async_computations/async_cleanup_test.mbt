///|
priv struct CleanupAuditHook {
  mut before_commit_calls : Int32
  mut after_commit_calls : Int32
  before_commit_tables : Array[String]
  after_commit_ops : Array[String]
  mut fail_once_40001_table : String?
  mut fatal_fail_table : String?
}

///|
fn CleanupAuditHook::new() -> CleanupAuditHook {
  {
    before_commit_calls: 0,
    after_commit_calls: 0,
    before_commit_tables: [],
    after_commit_ops: [],
    fail_once_40001_table: None,
    fatal_fail_table: None,
  }
}

///|
impl @runtime.RuntimeHook for CleanupAuditHook with fn on_setup(
  _self,
  _storage,
  _driver,
) {
  ()
}

///|
impl @runtime.RuntimeHook for CleanupAuditHook with fn before_commit(
  self,
  _tx,
  events,
) {
  self.before_commit_calls = self.before_commit_calls + 1
  for ev in events {
    if ev.kind == @core.MutationEventKind::Delete {
      self.before_commit_tables.push(ev.record_name)
      match self.fail_once_40001_table {
        Some(target_tbl) if target_tbl == ev.record_name => {
          self.fail_once_40001_table = None
          raise @runtime.RuntimeError::Driver(
            @driver.DriverError::RetryableConflict(
              sqlstate=Some("40001"),
              message="simulated transient 40001 during cleanup before_commit",
            ),
          )
        }
        _ => ()
      }
      match self.fatal_fail_table {
        Some(target_tbl) if target_tbl == ev.record_name =>
          raise @runtime.RuntimeError::ComputationFailed(
            computation="cleanup_audit_hook",
            message="fatal before_commit failure on " + target_tbl,
          )
        _ => ()
      }
    }
  }
}

///|
impl @runtime.RuntimeHook for CleanupAuditHook with fn after_commit(
  self,
  op_id,
  _events,
) {
  self.after_commit_calls = self.after_commit_calls + 1
  self.after_commit_ops.push(op_id)
}

///|
impl @runtime.RuntimeHook for CleanupAuditHook with fn on_async_scheduled(
  _self,
  _ctx,
  _comp_id,
  _target,
  _host_id,
  _payload,
) {
  ()
}

///|
/// Downstream computation handle subscribing to an async task table's Delete events.
/// Mirrors a data-based Transform traversing the host-to-task link that requires
/// SERIALIZABLE isolation (`RequireSerializableRetry`) on its first ReadCommitted attempt.
priv struct CleanupTaskLinkObserverHandle {
  comp_id : String
  target_dict : String
  watched_task_table : String
  mut require_serializable_once : Bool
  mut observed_delete_batches : Int32
  observed_deleted_ids : Array[String]
}

///|
fn CleanupTaskLinkObserverHandle::new(
  comp_id : String,
  target_dict : String,
  watched_task_table : String,
) -> CleanupTaskLinkObserverHandle {
  {
    comp_id,
    target_dict,
    watched_task_table,
    require_serializable_once: false,
    observed_delete_batches: 0,
    observed_deleted_ids: [],
  }
}

///|
impl @runtime.ComputationHandle for CleanupTaskLinkObserverHandle with fn id(
  self,
) {
  self.comp_id
}

///|
impl @runtime.ComputationHandle for CleanupTaskLinkObserverHandle with fn target(
  self,
) {
  @runtime.ComputationTarget::Global(self.target_dict)
}

///|
impl @runtime.ComputationHandle for CleanupTaskLinkObserverHandle with fn kind(
  _self,
) {
  @runtime.ComputationKind::DataBased
}

///|
impl @runtime.ComputationHandle for CleanupTaskLinkObserverHandle with fn data_dep_sources(
  self,
) {
  [self.watched_task_table]
}

///|
impl @runtime.ComputationHandle for CleanupTaskLinkObserverHandle with fn event_dep_sources(
  _self,
) {
  []
}

///|
impl @runtime.ComputationHandle for CleanupTaskLinkObserverHandle with fn plan_incremental(
  self,
  event,
) {
  if event.kind == @core.MutationEventKind::Delete &&
    event.record_name == self.watched_task_table {
    @runtime.IncrementalPlan::Incremental([self.watched_task_table], false)
  } else {
    @runtime.IncrementalPlan::Skip("not target task table delete")
  }
}

///|
impl @runtime.ComputationHandle for CleanupTaskLinkObserverHandle with fn resolve_target_ids(
  _self,
  _ctx,
  _event,
) {
  []
}

///|
impl @runtime.ComputationHandle for CleanupTaskLinkObserverHandle with fn compute_full(
  _self,
  _ctx,
  _host_id,
) {
  @runtime.ComputationOutput::Value(@driver.SqlValue::Text("init"))
}

///|
impl @runtime.ComputationHandle for CleanupTaskLinkObserverHandle with fn compute_incremental(
  self,
  _ctx,
  event,
  _host_id,
  _last_value,
) {
  if self.require_serializable_once {
    self.require_serializable_once = false
    raise @runtime.RuntimeError::RequireSerializableRetry(
      reason="downstream task-link observer requires SERIALIZABLE",
    )
  }
  self.observed_delete_batches = self.observed_delete_batches + 1
  self.observed_deleted_ids.push(event.record_id)
  @runtime.ComputationOutput::Value(
    @driver.SqlValue::Text("cleaned:" + event.record_id),
  )
}

///|
impl @runtime.ComputationHandle for CleanupTaskLinkObserverHandle with fn apply_event(
  _self,
  _ctx,
  _event,
  _host_id,
  _current_value,
) {
  @runtime.ComputationOutput::Skip
}

///|
fn find_cleanup_report(
  reports : Array[@async_computations.AsyncCleanupTableReport],
  comp_id : String,
) -> @async_computations.AsyncCleanupTableReport? {
  for r in reports {
    if r.computation_id == comp_id {
      return Some(r)
    }
  }
  None
}

///|
fn find_cleanup_failure(
  failures : Array[@async_computations.AsyncCleanupFailure],
  comp_id : String,
) -> @async_computations.AsyncCleanupFailure? {
  for f in failures {
    if f.computation_id == comp_id {
      return Some(f)
    }
  }
  None
}

///|
fn build_c2_r1_all_scopes_schema() -> @core.Schema raise @core.SchemaError {
  let item = @core.Entity::new("RetItem", properties=[
    @core.Property::string("title"),
    @core.Property::string("custom_fk"),
    @core.Property::string(
      "summary",
      computation=Some(custom_async_spec("ret_item_summary")),
    ),
  ])
  let peer = @core.Entity::new("RetPeer", properties=[
    @core.Property::string("label"),
  ])
  let seed = @core.Entity::new("RetSeed", properties=[
    @core.Property::string("tag"),
    @core.Property::string("fk"),
  ])
  let derived_ent = @core.Entity::new(
    "RetDerivedRow",
    properties=[@core.Property::string("label")],
    computation=Some(custom_async_spec("ret_derived_row", records=["RetSeed"])),
  )
  let edge = @core.Relation::new(
    name=Some("RetEdge"),
    source="RetItem",
    target="RetPeer",
    source_property="peers",
    target_property="items",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::string("note"),
      @core.Property::string("edge_fk"),
      @core.Property::string(
        "edge_tag",
        computation=Some(custom_async_spec("ret_edge_tag")),
      ),
    ],
  )
  let derived_rel = @core.Relation::new(
    name=Some("RetDerivedLink"),
    source="RetItem",
    target="RetPeer",
    source_property="derived_peers",
    target_property="derived_items",
    cardinality=@core.Cardinality::ManyToMany,
    computation=Some(custom_async_spec("ret_derived_link", records=["RetSeed"])),
  )
  let dict = [
    @core.RealDictionary::new(
      "ret_global_summary",
      @core.ScalarType::String,
      computation=Some(
        custom_async_spec("ret_global_summary", records=["RetSeed"]),
      ),
    ),
  ]
  @core.Schema::new(
    entities=[item, peer, seed, derived_ent],
    relations=[edge, derived_rel],
    dictionaries=dict,
  )
}

///|
async fn run_c2_r1_retention_contract_on_driver(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let schema = build_c2_r1_all_scopes_schema()
  let clock = @runtime.ManualClock::new(initial_ms=30_000L)
  let controller = @runtime.Controller::new(schema, driver, clock~)
  let audit_hook = CleanupAuditHook::new()
  controller.register_hook(audit_hook)

  let engine = @async_computations.AsyncComputationEngine::new()

  // 1. Entity Property scope
  engine.register(
    @async_computations.AsyncComputationDef::new(
      "prop:RetItem.summary",
      @runtime.ComputationTarget::Property(entity="RetItem", property="summary"),
      data_dep_sources=["RetItem.title"],
      watched_properties=Map([("RetItem", ["title"])]),
      compute=async fn(ctx, host_id) {
        match host_id {
          None => @async_computations.AsyncComputeOutcome::Skip
          Some(rid) => {
            let row = ctx.find_one(
              "RetItem",
              @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
            )
            match row {
              None => @async_computations.AsyncComputeOutcome::Skip
              Some(r) => {
                let title = match r.get("title") {
                  Some(@driver.SqlValue::Text(s)) => s
                  _ => ""
                }
                let fk_opt = match r.get("custom_fk") {
                  Some(@driver.SqlValue::Text(s)) if s.length() > 0 => Some(s)
                  _ => None
                }
                @async_computations.AsyncComputeOutcome::Async(
                  args=json_obj([("title", Json::string(title))]),
                  freshness_key=fk_opt,
                )
              }
            }
          }
        }
      },
      async_return=fn(_rctx, result, _args) {
        let s = match result {
          Some(String(v)) => "sum:" + v
          _ => "sum:empty"
        }
        @async_computations.AsyncReturnApplyResult::Value(
          @driver.SqlValue::Text(s),
        )
      },
    ),
  )

  // 2. Relation Property scope
  engine.register(
    @async_computations.AsyncComputationDef::new(
      "relprop:RetEdge.edge_tag",
      @runtime.ComputationTarget::Property(
        entity="RetEdge",
        property="edge_tag",
      ),
      data_dep_sources=["RetEdge.note"],
      watched_properties=Map([("RetEdge", ["note"])]),
      compute=async fn(ctx, host_id) {
        match host_id {
          None => @async_computations.AsyncComputeOutcome::Skip
          Some(rid) => {
            let row = ctx.find_relation_by_id("RetEdge", rid)
            match row {
              None => @async_computations.AsyncComputeOutcome::Skip
              Some(r) => {
                let note = match r.get("note") {
                  Some(@driver.SqlValue::Text(s)) => s
                  _ => ""
                }
                let fk_opt = match r.get("edge_fk") {
                  Some(@driver.SqlValue::Text(s)) if s.length() > 0 => Some(s)
                  _ => None
                }
                @async_computations.AsyncComputeOutcome::Async(
                  args=json_obj([("note", Json::string(note))]),
                  freshness_key=fk_opt,
                )
              }
            }
          }
        }
      },
      async_return=fn(_rctx, result, _args) {
        let s = match result {
          Some(String(v)) => "edge:" + v
          _ => "edge:empty"
        }
        @async_computations.AsyncReturnApplyResult::Value(
          @driver.SqlValue::Text(s),
        )
      },
    ),
  )

  // 3. Global scope
  engine.register(
    @async_computations.AsyncComputationDef::new(
      "global:ret_global_summary",
      @runtime.ComputationTarget::Global("ret_global_summary"),
      data_dep_sources=["RetSeed"],
      compute=async fn(ctx, _host_id) {
        let seeds = ctx.find_records("RetSeed")
        if seeds.length() == 0 {
          return @async_computations.AsyncComputeOutcome::Skip
        }
        let last = seeds[seeds.length() - 1]
        let tag = match last.get("tag") {
          Some(@driver.SqlValue::Text(s)) => s
          _ => ""
        }
        let fk_opt = match last.get("fk") {
          Some(@driver.SqlValue::Text(s)) if s.length() > 0 => Some(s)
          _ => None
        }
        @async_computations.AsyncComputeOutcome::Async(
          args=json_obj([("tag", Json::string(tag))]),
          freshness_key=fk_opt,
        )
      },
      async_return=fn(_rctx, result, _args) {
        let s = match result {
          Some(String(v)) => "glob:" + v
          _ => "glob:empty"
        }
        @async_computations.AsyncReturnApplyResult::Value(
          @driver.SqlValue::Text(s),
        )
      },
    ),
  )

  // 4. Entity scope
  engine.register(
    @async_computations.AsyncComputationDef::new(
      "entity:RetDerivedRow",
      @runtime.ComputationTarget::Entity("RetDerivedRow"),
      data_dep_sources=["RetSeed"],
      compute=async fn(ctx, _host_id) {
        let seeds = ctx.find_records("RetSeed")
        if seeds.length() == 0 {
          return @async_computations.AsyncComputeOutcome::Skip
        }
        let last = seeds[seeds.length() - 1]
        let tag = match last.get("tag") {
          Some(@driver.SqlValue::Text(s)) => s
          _ => ""
        }
        @async_computations.AsyncComputeOutcome::Async(
          args=json_obj([("tag", Json::string(tag))]),
          freshness_key=None,
        )
      },
      async_return=fn(_rctx, result, _args) {
        let label = match result {
          Some(String(v)) => "ent:" + v
          _ => "ent:empty"
        }
        let rec : Map[String, @driver.SqlValue] = Map([])
        rec.set("label", @driver.SqlValue::Text(label))
        @async_computations.AsyncReturnApplyResult::EntityRecords([rec])
      },
    ),
  )

  // 5. Relation scope
  let link_source_id : Ref[String] = Ref("")
  let link_target_id : Ref[String] = Ref("")
  engine.register(
    @async_computations.AsyncComputationDef::new(
      "relation:RetDerivedLink",
      @runtime.ComputationTarget::Relation("RetDerivedLink"),
      data_dep_sources=["RetSeed"],
      compute=async fn(ctx, _host_id) {
        let seeds = ctx.find_records("RetSeed")
        if seeds.length() == 0 ||
          link_source_id.val.length() == 0 ||
          link_target_id.val.length() == 0 {
          return @async_computations.AsyncComputeOutcome::Skip
        }
        let last = seeds[seeds.length() - 1]
        let tag = match last.get("tag") {
          Some(@driver.SqlValue::Text(s)) => s
          _ => ""
        }
        @async_computations.AsyncComputeOutcome::Async(
          args=json_obj([("tag", Json::string(tag))]),
          freshness_key=None,
        )
      },
      async_return=fn(_rctx, result, _args) {
        match result {
          Some(String("link")) =>
            @async_computations.AsyncReturnApplyResult::RelationLinks([
              @async_computations.AsyncRelationLink::new(
                link_source_id.val,
                link_target_id.val,
              ),
            ])
          _ => @async_computations.AsyncReturnApplyResult::RelationLinks([])
        }
      },
    ),
  )

  engine.attach(controller)
  controller.setup()

  // =========================================================================
  // Part 1: Fail-fast rejection on active protocol states and empty statuses
  // (must fail BEFORE starting any DB transaction or deleting any row)
  // =========================================================================
  let r1 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "RetItem",
      Map([
        ("title", @driver.SqlValue::Text("t1")),
        ("custom_fk", @driver.SqlValue::Text("")),
      ]),
    )
  let r1_id = r1.id().unwrap()
  let t_r1_list = engine.list_tasks(driver, "prop:RetItem.summary")
  assert_eq(t_r1_list.length(), 1)
  let _ = engine.complete_task_as_worker(
    driver,
    "prop:RetItem.summary",
    t_r1_list[0].id,
    Json::string("one"),
  )
  assert_eq(
    engine.handle_async_return(
      controller,
      "prop:RetItem.summary",
      t_r1_list[0].id,
    ),
    @async_computations.AsyncReturnOutcome::Applied(post_commit_failures=[]),
  )

  let bc_before_invalid = audit_hook.before_commit_calls
  let invalid_cases : Array[
    (
      Array[@async_computations.AsyncTaskStatus],
      Array[@async_computations.AsyncTaskStatus],
    ),
  ] = [
    ([], []),
    (
      [@async_computations.AsyncTaskStatus::Pending],
      [@async_computations.AsyncTaskStatus::Pending],
    ),
    (
      [@async_computations.AsyncTaskStatus::Success],
      [@async_computations.AsyncTaskStatus::Success],
    ),
    (
      [
        @async_computations.AsyncTaskStatus::Applied,
        @async_computations.AsyncTaskStatus::Pending,
      ],
      [@async_computations.AsyncTaskStatus::Pending],
    ),
    (
      [
        @async_computations.AsyncTaskStatus::Skipped,
        @async_computations.AsyncTaskStatus::Success,
      ],
      [@async_computations.AsyncTaskStatus::Success],
    ),
    (
      [
        @async_computations.AsyncTaskStatus::Pending,
        @async_computations.AsyncTaskStatus::Success,
      ],
      [
        @async_computations.AsyncTaskStatus::Pending,
        @async_computations.AsyncTaskStatus::Success,
      ],
    ),
  ]
  for pair in invalid_cases {
    let (bad_statuses, expected_illegal) = pair
    let mut got_invalid = false
    try {
      let _ = engine.cleanup_async_tasks(controller, statuses=bad_statuses)
      fail("expected InvalidCleanupStatus error")
    } catch {
      @async_computations.AsyncError::InvalidCleanupStatus(actual) => {
        assert_eq(actual, expected_illegal)
        got_invalid = true
      }
      other => fail("unexpected error: " + other.to_string())
    }
    assert_true(got_invalid)
  }
  assert_eq(audit_hook.before_commit_calls, bc_before_invalid)
  assert_eq(engine.list_tasks(driver, "prop:RetItem.summary").length(), 1)

  // =========================================================================
  // Part 2: Terminal-only filtering ([Applied] vs [Skipped] vs duplicate) +
  // live pending/success preservation & post-cleanup delivery
  // =========================================================================
  // Create r2 (will become skipped via orphan), r3 (remains pending), r4 (remains success)
  let r2 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "RetItem",
      Map([
        ("title", @driver.SqlValue::Text("t2")),
        ("custom_fk", @driver.SqlValue::Text("")),
      ]),
    )
  let r2_id = r2.id().unwrap()
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "RetItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(r2_id)),
    )
  let tasks_after_r2_del = engine.list_tasks(driver, "prop:RetItem.summary")
  assert_eq(tasks_after_r2_del.length(), 2)
  let t_r2_id = tasks_after_r2_del[1].id
  assert_eq(
    engine.handle_async_return(controller, "prop:RetItem.summary", t_r2_id),
    @async_computations.AsyncReturnOutcome::Skipped(
      @async_computations.AsyncReturnSkipReason::OrphanedRecord,
    ),
  )

  let r3 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "RetItem",
      Map([
        ("title", @driver.SqlValue::Text("t3")),
        ("custom_fk", @driver.SqlValue::Text("")),
      ]),
    )
  let r3_id = r3.id().unwrap()
  let r4 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "RetItem",
      Map([
        ("title", @driver.SqlValue::Text("t4")),
        ("custom_fk", @driver.SqlValue::Text("")),
      ]),
    )
  let r4_id = r4.id().unwrap()
  let tasks_part2 = engine.list_tasks(driver, "prop:RetItem.summary")
  assert_eq(tasks_part2.length(), 4)
  let t_r3_id = tasks_part2[2].id
  let t_r4_id = tasks_part2[3].id
  // Mark r4 task as `success` (undelivered live protocol state)
  let _ = engine.complete_task_as_worker(
    driver,
    "prop:RetItem.summary",
    t_r4_id,
    Json::string("four"),
  )

  // Cleanup ONLY [Applied, Applied] (tests subset + deduplication)
  let rep_applied = engine.cleanup_async_tasks(controller, statuses=[
    @async_computations.AsyncTaskStatus::Applied,
    @async_computations.AsyncTaskStatus::Applied,
  ])
  assert_eq(
    find_cleanup_report(rep_applied, "prop:RetItem.summary").unwrap().removed,
    1L,
  )
  let after_applied = engine.list_tasks(driver, "prop:RetItem.summary")
  assert_eq(after_applied.length(), 3)
  assert_eq(after_applied[0].id, t_r2_id)
  assert_eq(
    after_applied[0].status,
    @async_computations.AsyncTaskStatus::Skipped,
  )
  assert_eq(after_applied[1].id, t_r3_id)
  assert_eq(
    after_applied[1].status,
    @async_computations.AsyncTaskStatus::Pending,
  )
  assert_eq(after_applied[2].id, t_r4_id)
  assert_eq(
    after_applied[2].status,
    @async_computations.AsyncTaskStatus::Success,
  )

  // Cleanup ONLY [Skipped]
  let rep_skipped = engine.cleanup_async_tasks(controller, statuses=[
    @async_computations.AsyncTaskStatus::Skipped,
  ])
  assert_eq(
    find_cleanup_report(rep_skipped, "prop:RetItem.summary").unwrap().removed,
    1L,
  )
  let after_skipped = engine.list_tasks(driver, "prop:RetItem.summary")
  assert_eq(after_skipped.length(), 2)
  assert_eq(after_skipped[0].id, t_r3_id)
  assert_eq(after_skipped[1].id, t_r4_id)

  // Host value of r1 must remain intact after cleanup, and remaining pending/success rows deliver normally
  let r1_row = controller
    .find_one(
      "RetItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(r1_id)),
    )
    .unwrap()
  assert_eq(r1_row.get("summary"), Some(@driver.SqlValue::Text("sum:one")))

  let _ = engine.complete_task_as_worker(
    driver,
    "prop:RetItem.summary",
    t_r3_id,
    Json::string("three"),
  )
  assert_eq(
    engine.handle_async_return(controller, "prop:RetItem.summary", t_r3_id),
    @async_computations.AsyncReturnOutcome::Applied(post_commit_failures=[]),
  )
  assert_eq(
    engine.handle_async_return(controller, "prop:RetItem.summary", t_r4_id),
    @async_computations.AsyncReturnOutcome::Applied(post_commit_failures=[]),
  )
  assert_eq(
    controller
    .find_one(
      "RetItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(r3_id)),
    )
    .unwrap()
    .get("summary"),
    Some(@driver.SqlValue::Text("sum:three")),
  )
  assert_eq(
    controller
    .find_one(
      "RetItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(r4_id)),
    )
    .unwrap()
    .get("summary"),
    Some(@driver.SqlValue::Text("sum:four")),
  )
  // Default cleanup ([Applied, Skipped]) removes r3 and r4 tasks
  let rep_default = engine.cleanup_async_tasks(controller)
  assert_eq(
    find_cleanup_report(rep_default, "prop:RetItem.summary").unwrap().removed,
    2L,
  )
  assert_eq(engine.list_tasks(driver, "prop:RetItem.summary").length(), 0)

  // =========================================================================
  // Part 3: Anti-Stale-Resurrection Partition Protection (Property scope —
  // cross-record shared freshnessKey AND same-host displaced task)
  // =========================================================================
  // 3a. Cross-record shared freshnessKey="shared_part":
  // H1 gets T1 (id smaller, pending, STILL linked to H1!).
  // H2 gets T2 (id larger, success -> applied, linked to H2).
  // Cleanup MUST skip `shared_part` because T1 is still pending!
  let h1 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "RetItem",
      Map([
        ("title", @driver.SqlValue::Text("h1_v1")),
        ("custom_fk", @driver.SqlValue::Text("shared_part")),
      ]),
    )
  let h1_id = h1.id().unwrap()
  let h2 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "RetItem",
      Map([
        ("title", @driver.SqlValue::Text("h2_v2")),
        ("custom_fk", @driver.SqlValue::Text("shared_part")),
      ]),
    )
  let h2_id = h2.id().unwrap()
  // Also create an independent clean partition `clean_part` that SHOULD be removed
  let h3 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "RetItem",
      Map([
        ("title", @driver.SqlValue::Text("h3_clean")),
        ("custom_fk", @driver.SqlValue::Text("clean_part")),
      ]),
    )
  let _ = h3

  let p3_tasks = engine.list_tasks(driver, "prop:RetItem.summary")
  assert_eq(p3_tasks.length(), 3)
  let t_h1_id = p3_tasks[0].id
  let t_h2_id = p3_tasks[1].id
  let t_h3_id = p3_tasks[2].id
  assert_true(t_h1_id < t_h2_id)

  let _ = engine.complete_task_as_worker(
    driver,
    "prop:RetItem.summary",
    t_h2_id,
    Json::string("h2_res"),
  )
  assert_eq(
    engine.handle_async_return(controller, "prop:RetItem.summary", t_h2_id),
    @async_computations.AsyncReturnOutcome::Applied(post_commit_failures=[]),
  )
  let _ = engine.complete_task_as_worker(
    driver,
    "prop:RetItem.summary",
    t_h3_id,
    Json::string("h3_res"),
  )
  assert_eq(
    engine.handle_async_return(controller, "prop:RetItem.summary", t_h3_id),
    @async_computations.AsyncReturnOutcome::Applied(post_commit_failures=[]),
  )

  // Now: shared_part = [t_h1 (pending, linked to H1), t_h2 (applied, linked to H2)]
  //      clean_part  = [t_h3 (applied)]
  // Cleanup MUST remove ONLY t_h3 (clean_part) and SKIP t_h2 (shared_part)!
  let rep_p3_a = engine.cleanup_async_tasks(controller)
  assert_eq(
    find_cleanup_report(rep_p3_a, "prop:RetItem.summary").unwrap().removed,
    1L,
  )
  let surv_p3 = engine.list_tasks(driver, "prop:RetItem.summary")
  assert_eq(surv_p3.length(), 2)
  assert_eq(surv_p3[0].id, t_h1_id)
  assert_eq(surv_p3[0].status, @async_computations.AsyncTaskStatus::Pending)
  assert_eq(surv_p3[1].id, t_h2_id)
  assert_eq(surv_p3[1].status, @async_computations.AsyncTaskStatus::Applied)

  // Now worker completes older T1 and delivers it: MUST be rejected as StaleTask
  // (NOT resurrected as Applied!), leaving H1.summary untouched!
  let _ = engine.complete_task_as_worker(
    driver,
    "prop:RetItem.summary",
    t_h1_id,
    Json::string("stale_resurrection"),
  )
  assert_eq(
    engine.handle_async_return(controller, "prop:RetItem.summary", t_h1_id),
    @async_computations.AsyncReturnOutcome::Skipped(
      @async_computations.AsyncReturnSkipReason::StaleTask,
    ),
  )
  assert_eq(
    controller
    .find_one(
      "RetItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(h1_id)),
    )
    .unwrap()
    .get("summary"),
    Some(@driver.SqlValue::Null),
  )
  assert_eq(
    controller
    .find_one(
      "RetItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(h2_id)),
    )
    .unwrap()
    .get("summary"),
    Some(@driver.SqlValue::Text("sum:h2_res")),
  )

  // Now ALL rows in shared_part are terminal (t_h1=skipped, t_h2=applied) -> cleanup removes BOTH!
  let rep_p3_b = engine.cleanup_async_tasks(controller)
  assert_eq(
    find_cleanup_report(rep_p3_b, "prop:RetItem.summary").unwrap().removed,
    2L,
  )
  assert_eq(engine.list_tasks(driver, "prop:RetItem.summary").length(), 0)

  // =========================================================================
  // Part 4: Relation-Property, Global, Entity & Relation scopes — partition
  // skip protection (including older `success` + newer `applied`) & full cleanup
  // =========================================================================
  let peer1 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("RetPeer", Map([("label", @driver.SqlValue::Text("p1"))]))
  let peer1_id = peer1.id().unwrap()
  let peer2 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("RetPeer", Map([("label", @driver.SqlValue::Text("p2"))]))
  let peer2_id = peer2.id().unwrap()

  // Relation-Property scope (shared custom freshnessKey across two edges)
  let e1 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "RetEdge",
      h1_id,
      peer1_id,
      properties=Map([
        ("note", @driver.SqlValue::Text("n1")),
        ("edge_fk", @driver.SqlValue::Text("shared_edge_fk")),
      ]),
    )
  let e1_id = e1.id().unwrap()
  let e2 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "RetEdge",
      h2_id,
      peer2_id,
      properties=Map([
        ("note", @driver.SqlValue::Text("n2")),
        ("edge_fk", @driver.SqlValue::Text("shared_edge_fk")),
      ]),
    )
  let e2_id = e2.id().unwrap()
  let edge_tasks = engine.list_tasks(driver, "relprop:RetEdge.edge_tag")
  assert_eq(edge_tasks.length(), 2)
  let et1_id = edge_tasks[0].id
  let et2_id = edge_tasks[1].id
  let _ = engine.complete_task_as_worker(
    driver,
    "relprop:RetEdge.edge_tag",
    et2_id,
    Json::string("e2_ok"),
  )
  assert_eq(
    engine.handle_async_return(controller, "relprop:RetEdge.edge_tag", et2_id),
    @async_computations.AsyncReturnOutcome::Applied(post_commit_failures=[]),
  )
  // Mark older et1 as `success` (undelivered!) to verify `success` ALSO protects the partition
  let _ = engine.complete_task_as_worker(
    driver,
    "relprop:RetEdge.edge_tag",
    et1_id,
    Json::string("e1_stale"),
  )

  // Global, Entity, and Relation scopes (2 seeds -> older task + newer task in same partition)
  link_source_id.val = h1_id
  link_target_id.val = peer1_id
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "RetSeed",
      Map([
        ("tag", @driver.SqlValue::Text("s1")),
        ("fk", @driver.SqlValue::Text("glob_part")),
      ]),
    )
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "RetSeed",
      Map([
        ("tag", @driver.SqlValue::Text("s2")),
        ("fk", @driver.SqlValue::Text("glob_part")),
      ]),
    )

  let g_tasks = engine.list_tasks(driver, "global:ret_global_summary")
  let ent_tasks = engine.list_tasks(driver, "entity:RetDerivedRow")
  let rel_tasks = engine.list_tasks(driver, "relation:RetDerivedLink")
  assert_eq(g_tasks.length(), 2)
  assert_eq(ent_tasks.length(), 2)
  assert_eq(rel_tasks.length(), 2)

  // Global: older g_tasks[0] is `success` (undelivered), newer g_tasks[1] is `applied`
  let _ = engine.complete_task_as_worker(
    driver,
    "global:ret_global_summary",
    g_tasks[0].id,
    Json::string("g_stale"),
  )
  let _ = engine.complete_task_as_worker(
    driver,
    "global:ret_global_summary",
    g_tasks[1].id,
    Json::string("g_latest"),
  )
  assert_eq(
    engine.handle_async_return(
      controller,
      "global:ret_global_summary",
      g_tasks[1].id,
    ),
    @async_computations.AsyncReturnOutcome::Applied(post_commit_failures=[]),
  )

  // Entity: older ent_tasks[0] is `pending`, newer ent_tasks[1] is `applied`
  let _ = engine.complete_task_as_worker(
    driver,
    "entity:RetDerivedRow",
    ent_tasks[1].id,
    Json::string("e_latest"),
  )
  assert_eq(
    engine.handle_async_return(
      controller,
      "entity:RetDerivedRow",
      ent_tasks[1].id,
    ),
    @async_computations.AsyncReturnOutcome::Applied(post_commit_failures=[]),
  )

  // Relation: older rel_tasks[0] is `pending`, newer rel_tasks[1] is `applied`
  let _ = engine.complete_task_as_worker(
    driver,
    "relation:RetDerivedLink",
    rel_tasks[1].id,
    Json::string("link"),
  )
  assert_eq(
    engine.handle_async_return(
      controller,
      "relation:RetDerivedLink",
      rel_tasks[1].id,
    ),
    @async_computations.AsyncReturnOutcome::Applied(post_commit_failures=[]),
  )

  // Cleanup MUST remove 0 rows from ALL 4 tables because every partition has an undelivered row!
  let rep_protected = engine.cleanup_async_tasks(controller)
  assert_eq(
    find_cleanup_report(rep_protected, "relprop:RetEdge.edge_tag").unwrap().removed,
    0L,
  )
  assert_eq(
    find_cleanup_report(rep_protected, "global:ret_global_summary").unwrap().removed,
    0L,
  )
  assert_eq(
    find_cleanup_report(rep_protected, "entity:RetDerivedRow").unwrap().removed,
    0L,
  )
  assert_eq(
    find_cleanup_report(rep_protected, "relation:RetDerivedLink").unwrap().removed,
    0L,
  )

  // Now deliver all 4 older tasks -> every single one MUST return StaleTask (zero resurrection!)
  assert_eq(
    engine.handle_async_return(controller, "relprop:RetEdge.edge_tag", et1_id),
    @async_computations.AsyncReturnOutcome::Skipped(
      @async_computations.AsyncReturnSkipReason::StaleTask,
    ),
  )
  assert_eq(
    engine.handle_async_return(
      controller,
      "global:ret_global_summary",
      g_tasks[0].id,
    ),
    @async_computations.AsyncReturnOutcome::Skipped(
      @async_computations.AsyncReturnSkipReason::StaleTask,
    ),
  )
  let _ = engine.complete_task_as_worker(
    driver,
    "entity:RetDerivedRow",
    ent_tasks[0].id,
    Json::string("e_stale"),
  )
  assert_eq(
    engine.handle_async_return(
      controller,
      "entity:RetDerivedRow",
      ent_tasks[0].id,
    ),
    @async_computations.AsyncReturnOutcome::Skipped(
      @async_computations.AsyncReturnSkipReason::StaleTask,
    ),
  )
  let _ = engine.complete_task_as_worker(
    driver,
    "relation:RetDerivedLink",
    rel_tasks[0].id,
    Json::string("empty"),
  )
  assert_eq(
    engine.handle_async_return(
      controller,
      "relation:RetDerivedLink",
      rel_tasks[0].id,
    ),
    @async_computations.AsyncReturnOutcome::Skipped(
      @async_computations.AsyncReturnSkipReason::StaleTask,
    ),
  )

  // Now all partitions are 100% terminal -> cleanup removes 2 rows from each of the 4 tables!
  let rep_all_clean = engine.cleanup_async_tasks(controller)
  assert_eq(
    find_cleanup_report(rep_all_clean, "relprop:RetEdge.edge_tag").unwrap().removed,
    2L,
  )
  assert_eq(
    find_cleanup_report(rep_all_clean, "global:ret_global_summary").unwrap().removed,
    2L,
  )
  assert_eq(
    find_cleanup_report(rep_all_clean, "entity:RetDerivedRow").unwrap().removed,
    2L,
  )
  assert_eq(
    find_cleanup_report(rep_all_clean, "relation:RetDerivedLink").unwrap().removed,
    2L,
  )
  assert_eq(engine.list_tasks(driver, "relprop:RetEdge.edge_tag").length(), 0)
  assert_eq(engine.list_tasks(driver, "global:ret_global_summary").length(), 0)
  assert_eq(engine.list_tasks(driver, "entity:RetDerivedRow").length(), 0)
  assert_eq(engine.list_tasks(driver, "relation:RetDerivedLink").length(), 0)

  // Verify derived data across all 4 scopes survived cleanup completely intact!
  let e1_after = controller
    .storage(@kernel.Cap::mint())
    .find_relation_by_id(driver, "RetEdge", e1_id)
    .unwrap()
  let e2_after = controller
    .storage(@kernel.Cap::mint())
    .find_relation_by_id(driver, "RetEdge", e2_id)
    .unwrap()
  assert_eq(e1_after.get("edge_tag"), Some(@driver.SqlValue::Null))
  assert_eq(
    e2_after.get("edge_tag"),
    Some(@driver.SqlValue::Text("edge:e2_ok")),
  )
  assert_eq(
    controller.get_global_value("ret_global_summary"),
    Some(@driver.SqlValue::Text("glob:g_latest")),
  )
  let derived_rows = controller.find_records("RetDerivedRow")
  assert_eq(derived_rows.length(), 1)
  assert_eq(
    derived_rows[0].get("label"),
    Some(@driver.SqlValue::Text("ent:e_latest")),
  )
  let derived_links = controller.find_relations("RetDerivedLink")
  assert_eq(derived_links.length(), 1)
  assert_eq(
    derived_links[0].get("source_id"),
    Some(@driver.SqlValue::Text(h1_id)),
  )
  assert_eq(
    derived_links[0].get("target_id"),
    Some(@driver.SqlValue::Text(peer1_id)),
  )
}

///|
async test "cleanup_async_tasks terminal-only cleanup, active-state fail-fast, anti-stale-resurrection partition protection, and post-delivery cleanup across all 4 scopes on SQLite & real PostgreSQL" {
  // 1. SQLite full contract
  let sqlite = @driver.SqliteDriver::open_memory()
  run_c2_r1_retention_contract_on_driver(sqlite)
  @driver.DatabaseDriver::close(sqlite)

  // 2. Real PostgreSQL full contract + concurrent cleanup vs handle_async_return race
  @driver.with_isolated_pg_db("q06_c2_r1", max_connections=8, async fn(pg) {
    let driver : &@driver.DatabaseDriver = pg
    run_c2_r1_retention_contract_on_driver(driver)

    // Concurrent race on real PG: handle_async_return on newer task vs cleanup_async_tasks
    // while an older pending task occupies the same freshness_key partition.
    let race_schema = @core.Schema::new(
      entities=[
        @core.Entity::new("RaceSeed", properties=[@core.Property::string("v")]),
      ],
      dictionaries=[
        @core.RealDictionary::new(
          "race_glob",
          @core.ScalarType::String,
          computation=Some(
            custom_async_spec("race_glob_comp", records=["RaceSeed"]),
          ),
        ),
      ],
    )
    let race_ctrl = @runtime.Controller::new(race_schema, driver)
    let race_engine = @async_computations.AsyncComputationEngine::new()
    race_engine.register(
      @async_computations.AsyncComputationDef::new(
        "global:race_glob",
        @runtime.ComputationTarget::Global("race_glob"),
        data_dep_sources=["RaceSeed"],
        compute=async fn(ctx, _host_id) {
          let rows = ctx.find_records("RaceSeed")
          if rows.length() == 0 {
            return @async_computations.AsyncComputeOutcome::Skip
          }
          @async_computations.AsyncComputeOutcome::Async(
            args=json_obj([("n", Json::number(rows.length().to_double()))]),
            freshness_key=Some("race_fk"),
          )
        },
        async_return=fn(_rctx, result, _args) {
          let s = match result {
            Some(String(v)) => v
            _ => ""
          }
          @async_computations.AsyncReturnApplyResult::Value(
            @driver.SqlValue::Text(s),
          )
        },
      ),
    )
    race_engine.attach(race_ctrl)
    race_ctrl.setup()

    let _ = race_ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact("RaceSeed", Map([("v", @driver.SqlValue::Text("a"))]))
    let _ = race_ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact("RaceSeed", Map([("v", @driver.SqlValue::Text("b"))]))
    let rtasks = race_engine.list_tasks(driver, "global:race_glob")
    assert_eq(rtasks.length(), 2)
    let old_id = rtasks[0].id
    let new_id = rtasks[1].id
    let _ = race_engine.complete_task_as_worker(
      driver,
      "global:race_glob",
      new_id,
      Json::string("winner"),
    )

    let mut deliver_out : @async_computations.AsyncReturnOutcome? = None
    let mut cleanup_rep : Array[@async_computations.AsyncCleanupTableReport]? = None
    let mut race_err : String? = None
    @async.with_task_group(fn(group) {
      group.spawn_bg(async fn() {
        try {
          deliver_out = Some(
            race_engine.handle_async_return(
              race_ctrl, "global:race_glob", new_id,
            ),
          )
        } catch {
          err => race_err = Some("deliver:" + async_err_to_string(err))
        }
      })
      group.spawn_bg(async fn() {
        try {
          cleanup_rep = Some(race_engine.cleanup_async_tasks(race_ctrl))
        } catch {
          err => race_err = Some("cleanup:" + async_err_to_string(err))
        }
      })
    })
    match race_err {
      Some(msg) => fail("PG concurrent cleanup/deliver race failed: " + msg)
      None => ()
    }
    assert_eq(
      deliver_out,
      Some(
        @async_computations.AsyncReturnOutcome::Applied(post_commit_failures=[]),
      ),
    )
    assert_eq(cleanup_rep.unwrap()[0].removed, 0L)
    // Verify newer applied row survived and blocks older pending row from resurrection
    let _ = race_engine.complete_task_as_worker(
      driver,
      "global:race_glob",
      old_id,
      Json::string("stale_loser"),
    )
    assert_eq(
      race_engine.handle_async_return(race_ctrl, "global:race_glob", old_id),
      @async_computations.AsyncReturnOutcome::Skipped(
        @async_computations.AsyncReturnSkipReason::StaleTask,
      ),
    )
    assert_eq(
      race_ctrl.get_global_value("race_glob"),
      Some(@driver.SqlValue::Text("winner")),
    )
    // Now cleanup succeeds and removes both
    let final_rep = race_engine.cleanup_async_tasks(race_ctrl)
    assert_eq(final_rep[0].removed, 2L)
    assert_eq(race_engine.list_tasks(driver, "global:race_glob").length(), 0)

    assert_eq(pg.active_tx_count(), 0)
    assert_eq(pg.in_flight_count(), 0)
  })
}

///|
fn build_c2_r2_isolation_schema() -> @core.Schema raise @core.SchemaError {
  let item = @core.Entity::new("CleanItem", properties=[
    @core.Property::string("title"),
    @core.Property::string(
      "summary",
      computation=Some(custom_async_spec("clean_item_summary")),
    ),
  ])
  let seed = @core.Entity::new("CleanSeed", properties=[
    @core.Property::string("tag"),
  ])
  let derived_ent = @core.Entity::new(
    "CleanDerived",
    properties=[@core.Property::string("label")],
    computation=Some(
      custom_async_spec("clean_derived_entity", records=["CleanSeed"]),
    ),
  )
  let canary = @core.Entity::new("CleanCanary", properties=[
    @core.Property::string("marker"),
  ])
  let dict = [
    @core.RealDictionary::new(
      "clean_glob",
      @core.ScalarType::String,
      computation=Some(
        custom_async_spec("clean_glob_comp", records=["CleanSeed"]),
      ),
    ),
    @core.RealDictionary::new(
      "clean_link_observer",
      @core.ScalarType::String,
      computation=Some(custom_async_spec("clean_link_observer_comp")),
    ),
  ]
  @core.Schema::new(
    entities=[item, seed, derived_ent, canary],
    dictionaries=dict,
  )
}

///|
async fn run_c2_r2_isolation_contract_on_driver(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let schema = build_c2_r2_isolation_schema()
  let clock = @runtime.ManualClock::new(initial_ms=40_000L)
  let controller = @runtime.Controller::new(schema, driver, clock~)
  let audit_hook = CleanupAuditHook::new()
  controller.register_hook(audit_hook)

  let engine = @async_computations.AsyncComputationEngine::new()

  // Table 1: Property scope
  engine.register(
    @async_computations.AsyncComputationDef::new(
      "prop:CleanItem.summary",
      @runtime.ComputationTarget::Property(
        entity="CleanItem",
        property="summary",
      ),
      data_dep_sources=["CleanItem.title"],
      watched_properties=Map([("CleanItem", ["title"])]),
      compute=async fn(ctx, host_id) {
        match host_id {
          None => @async_computations.AsyncComputeOutcome::Skip
          Some(rid) => {
            let row = ctx.find_one(
              "CleanItem",
              @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
            )
            match row {
              None => @async_computations.AsyncComputeOutcome::Skip
              Some(r) => {
                let t = match r.get("title") {
                  Some(@driver.SqlValue::Text(s)) => s
                  _ => ""
                }
                @async_computations.AsyncComputeOutcome::Async(
                  args=json_obj([("title", Json::string(t))]),
                  freshness_key=None,
                )
              }
            }
          }
        }
      },
      async_return=fn(_rctx, result, _args) {
        let s = match result {
          Some(String(v)) => "ok:" + v
          _ => "ok"
        }
        @async_computations.AsyncReturnApplyResult::Value(
          @driver.SqlValue::Text(s),
        )
      },
    ),
  )

  // Table 2: Global scope
  engine.register(
    @async_computations.AsyncComputationDef::new(
      "global:clean_glob",
      @runtime.ComputationTarget::Global("clean_glob"),
      data_dep_sources=["CleanSeed"],
      compute=async fn(ctx, _host_id) {
        let seeds = ctx.find_records("CleanSeed")
        if seeds.length() == 0 {
          return @async_computations.AsyncComputeOutcome::Skip
        }
        @async_computations.AsyncComputeOutcome::Async(
          args=json_obj([("n", Json::number(seeds.length().to_double()))]),
          freshness_key=None,
        )
      },
      async_return=fn(_rctx, result, _args) {
        let s = match result {
          Some(String(v)) => "g:" + v
          _ => "g"
        }
        @async_computations.AsyncReturnApplyResult::Value(
          @driver.SqlValue::Text(s),
        )
      },
    ),
  )

  // Table 3: Entity scope
  engine.register(
    @async_computations.AsyncComputationDef::new(
      "entity:CleanDerived",
      @runtime.ComputationTarget::Entity("CleanDerived"),
      data_dep_sources=["CleanSeed"],
      compute=async fn(ctx, _host_id) {
        let seeds = ctx.find_records("CleanSeed")
        if seeds.length() == 0 {
          return @async_computations.AsyncComputeOutcome::Skip
        }
        @async_computations.AsyncComputeOutcome::Async(
          args=json_obj([("n", Json::number(seeds.length().to_double()))]),
          freshness_key=None,
        )
      },
      async_return=fn(_rctx, result, _args) {
        let s = match result {
          Some(String(v)) => "e:" + v
          _ => "e"
        }
        let rec : Map[String, @driver.SqlValue] = Map([])
        rec.set("label", @driver.SqlValue::Text(s))
        @async_computations.AsyncReturnApplyResult::EntityRecords([rec])
      },
    ),
  )

  let tbl1 = engine.task_table_name("prop:CleanItem.summary")
  let tbl2 = engine.task_table_name("global:clean_glob")
  let tbl3 = engine.task_table_name("entity:CleanDerived")

  // Downstream computation subscribing to Table 1's Delete events (simulating Transform
  // traversing the task link that requires SERIALIZABLE isolation).
  let observer = CleanupTaskLinkObserverHandle::new(
    "downstream:clean_link_observer", "clean_link_observer", tbl1,
  )
  controller.register_computation(@kernel.Cap::mint(), observer)

  engine.attach(controller)
  controller.setup()

  let populate_all_three_tables = async fn(tag : String) -> Unit {
    let _ = controller
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "CleanItem",
        Map([("title", @driver.SqlValue::Text("item_" + tag))]),
      )
    let _ = controller
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "CleanSeed",
        Map([("tag", @driver.SqlValue::Text("seed_" + tag))]),
      )
    for
      comp_id in [
        "prop:CleanItem.summary", "global:clean_glob", "entity:CleanDerived",
      ] {
      let tasks = engine.list_tasks(driver, comp_id)
      for t in tasks {
        if !t.status.is_terminal() {
          let _ = engine.complete_task_as_worker(
            driver,
            comp_id,
            t.id,
            Json::string(tag),
          )
          assert_eq(
            engine.handle_async_return(controller, comp_id, t.id),
            @async_computations.AsyncReturnOutcome::Applied(post_commit_failures=[]),
          )
        }
      }
    }
  }

  // =========================================================================
  // Scenario 1: `on_tasks_deleted` callback requests RequireSerializableRetry
  // -> attempt 1 rolls back cleanly (canary + delete rolled back), attempt 2
  // runs under IsolationLevel::Serializable and commits with accurate count.
  // =========================================================================
  populate_all_three_tables("s1")
  assert_eq(engine.list_tasks(driver, "prop:CleanItem.summary").length(), 1)
  assert_eq(engine.list_tasks(driver, "global:clean_glob").length(), 1)
  assert_eq(engine.list_tasks(driver, "entity:CleanDerived").length(), 1)

  let observed_t1_attempts : Array[(Int32, @driver.IsolationLevel, Int32)] = []
  let rep_s1 = engine.cleanup_async_tasks(
    controller,
    on_tasks_deleted=Some(async fn(hctx) {
      if hctx.task_table_name == tbl1 {
        observed_t1_attempts.push(
          (hctx.attempt, hctx.isolation, hctx.deleted_tasks.length()),
        )
        if hctx.isolation != @driver.IsolationLevel::Serializable {
          // Write a canary inside attempt 1 tx to prove attempt 1 is truly rolled back
          let canary_events : Array[@storage.RecordMutationEvent] = []
          let _ = hctx.storage.create_in_tx(
            @kernel.Cap::mint(),
            hctx.tx,
            "CleanCanary",
            Map([("marker", @driver.SqlValue::Text("attempt1_must_rollback"))]),
            canary_events,
          )
          raise @runtime.RuntimeError::RequireSerializableRetry(
            reason="cleanup on_tasks_deleted demands SERIALIZABLE",
          )
        }
      }
    }),
  )
  assert_eq(observed_t1_attempts, [
    (1, @driver.IsolationLevel::ReadCommitted, 1),
    (2, @driver.IsolationLevel::Serializable, 1),
  ])
  assert_eq(
    find_cleanup_report(rep_s1, "prop:CleanItem.summary").unwrap().removed,
    1L,
  )
  assert_eq(
    find_cleanup_report(rep_s1, "global:clean_glob").unwrap().removed,
    1L,
  )
  assert_eq(
    find_cleanup_report(rep_s1, "entity:CleanDerived").unwrap().removed,
    1L,
  )
  // Attempt 1 canary MUST NOT exist after commit!
  assert_eq(controller.find_records("CleanCanary").length(), 0)
  assert_eq(engine.list_tasks(driver, "prop:CleanItem.summary").length(), 0)
  assert_eq(engine.list_tasks(driver, "global:clean_glob").length(), 0)
  assert_eq(engine.list_tasks(driver, "entity:CleanDerived").length(), 0)

  // =========================================================================
  // Scenario 2: Downstream ComputationHandle subscribing to task table Delete
  // triggers RequireSerializableRetry upgrade AND RuntimeHook::before_commit
  // triggers transient 40001 retry -> both converge cleanly.
  // =========================================================================
  populate_all_three_tables("s2")
  observer.require_serializable_once = true
  let obs_batches_before = observer.observed_delete_batches
  audit_hook.fail_once_40001_table = Some(tbl2)
  let ac_before_s2 = audit_hook.after_commit_calls

  let s2_t1_iso_seen : Array[@driver.IsolationLevel] = []
  let rep_s2 = engine.cleanup_async_tasks(
    controller,
    on_tasks_deleted=Some(fn(hctx) {
      if hctx.task_table_name == tbl1 {
        s2_t1_iso_seen.push(hctx.isolation)
      }
    }),
  )
  assert_eq(s2_t1_iso_seen, [
    @driver.IsolationLevel::ReadCommitted,
    @driver.IsolationLevel::Serializable,
  ])
  assert_eq(observer.observed_delete_batches, obs_batches_before + 1)
  assert_eq(
    find_cleanup_report(rep_s2, "prop:CleanItem.summary").unwrap().removed,
    1L,
  )
  assert_eq(
    find_cleanup_report(rep_s2, "global:clean_glob").unwrap().removed,
    1L,
  )
  assert_eq(
    find_cleanup_report(rep_s2, "entity:CleanDerived").unwrap().removed,
    1L,
  )
  // Each of the 3 tables committed once -> 3 after_commit notifications total
  assert_eq(audit_hook.after_commit_calls, ac_before_s2 + 3)
  let obs_val = controller.get_global_value("clean_link_observer")
  match obs_val {
    Some(@driver.SqlValue::Text(s)) => assert_true(s.has_prefix("cleaned:"))
    _ => fail("expected clean_link_observer global value updated on delete")
  }

  // =========================================================================
  // Scenario 3a: Per-table independent transaction isolation — Table 1 fails
  // (non-retryable error in on_tasks_deleted), Tables 2 & 3 continue & commit.
  // =========================================================================
  populate_all_three_tables("s3a")
  assert_eq(engine.list_tasks(driver, "prop:CleanItem.summary").length(), 1)
  assert_eq(engine.list_tasks(driver, "global:clean_glob").length(), 1)
  assert_eq(engine.list_tasks(driver, "entity:CleanDerived").length(), 1)

  let mut got_s3a_err = false
  try {
    let _ = engine.cleanup_async_tasks(
      controller,
      on_tasks_deleted=Some(fn(hctx) raise {
        if hctx.task_table_name == tbl1 {
          raise @runtime.RuntimeError::ComputationFailed(
            computation="cleanup_test_fault",
            message="listener failed on table 1",
          )
        }
      }),
    )
    fail("expected MaintenanceFailed in Scenario 3a")
  } catch {
    @async_computations.AsyncError::MaintenanceFailed(
      operation~,
      report~,
      failures~,
    ) => {
      assert_eq(operation, "cleanup_async_tasks")
      assert_eq(report.length(), 2)
      assert_eq(
        find_cleanup_report(report, "global:clean_glob").unwrap().removed,
        1L,
      )
      assert_eq(
        find_cleanup_report(report, "entity:CleanDerived").unwrap().removed,
        1L,
      )
      assert_eq(failures.length(), 1)
      let f1 = find_cleanup_failure(failures, "prop:CleanItem.summary").unwrap()
      assert_eq(f1.task_table_name, tbl1)
      assert_true(f1.error.contains("listener failed on table 1"))
      got_s3a_err = true
    }
    other => fail("unexpected error in Scenario 3a: " + other.to_string())
  }
  assert_true(got_s3a_err)

  // Verify persisted DB state: Table 1 rolled back (1 row remains), Tables 2 & 3 committed (0 rows)!
  assert_eq(engine.list_tasks(driver, "prop:CleanItem.summary").length(), 1)
  assert_eq(engine.list_tasks(driver, "global:clean_glob").length(), 0)
  assert_eq(engine.list_tasks(driver, "entity:CleanDerived").length(), 0)

  // =========================================================================
  // Scenario 3b: Middle table (Table 2) exhausts retry budget on persistent 40001;
  // Table 1 (carrying its surviving row from 3a + a new row) & Table 3 succeed!
  // =========================================================================
  populate_all_three_tables("s3b")
  assert_eq(engine.list_tasks(driver, "prop:CleanItem.summary").length(), 2)
  assert_eq(engine.list_tasks(driver, "global:clean_glob").length(), 1)
  assert_eq(engine.list_tasks(driver, "entity:CleanDerived").length(), 1)

  let mut t2_attempts = 0
  let mut got_s3b_err = false
  try {
    let _ = engine.cleanup_async_tasks(
      controller,
      options=@runtime.DispatchOptions::new(max_retries=1, retry_backoff_ms=[1]),
      on_tasks_deleted=Some(fn(hctx) raise {
        if hctx.task_table_name == tbl2 {
          t2_attempts = t2_attempts + 1
          raise @runtime.RuntimeError::Driver(
            @driver.DriverError::RetryableConflict(
              sqlstate=Some("40001"),
              message="persistent 40001 on table 2",
            ),
          )
        }
      }),
    )
    fail("expected MaintenanceFailed in Scenario 3b")
  } catch {
    @async_computations.AsyncError::MaintenanceFailed(
      operation~,
      report~,
      failures~,
    ) => {
      assert_eq(operation, "cleanup_async_tasks")
      assert_eq(report.length(), 2)
      assert_eq(
        find_cleanup_report(report, "prop:CleanItem.summary").unwrap().removed,
        2L,
      )
      assert_eq(
        find_cleanup_report(report, "entity:CleanDerived").unwrap().removed,
        1L,
      )
      assert_eq(failures.length(), 1)
      let f2 = find_cleanup_failure(failures, "global:clean_glob").unwrap()
      assert_eq(f2.task_table_name, tbl2)
      assert_true(f2.error.contains("TransactionRetryExhausted"))
      got_s3b_err = true
    }
    other => fail("unexpected error in Scenario 3b: " + other.to_string())
  }
  assert_true(got_s3b_err)
  assert_eq(t2_attempts, 2) // 1 initial attempt + 1 retry
  assert_eq(engine.list_tasks(driver, "prop:CleanItem.summary").length(), 0)
  assert_eq(engine.list_tasks(driver, "global:clean_glob").length(), 1)
  assert_eq(engine.list_tasks(driver, "entity:CleanDerived").length(), 0)

  // =========================================================================
  // Scenario 3c: Multi-table failure (Table 1 fails in RuntimeHook::before_commit,
  // Table 3 fails in on_tasks_deleted), while Table 2 succeeds and commits!
  // =========================================================================
  populate_all_three_tables("s3c")
  assert_eq(engine.list_tasks(driver, "prop:CleanItem.summary").length(), 1)
  assert_eq(engine.list_tasks(driver, "global:clean_glob").length(), 2)
  assert_eq(engine.list_tasks(driver, "entity:CleanDerived").length(), 1)

  audit_hook.fatal_fail_table = Some(tbl1)
  let mut got_s3c_err = false
  try {
    let _ = engine.cleanup_async_tasks(
      controller,
      on_tasks_deleted=Some(fn(hctx) raise {
        if hctx.task_table_name == tbl3 {
          raise @runtime.RuntimeError::ComputationFailed(
            computation="cleanup_test_fault",
            message="listener failed on table 3",
          )
        }
      }),
    )
    fail("expected MaintenanceFailed in Scenario 3c")
  } catch {
    @async_computations.AsyncError::MaintenanceFailed(
      operation~,
      report~,
      failures~,
    ) => {
      assert_eq(operation, "cleanup_async_tasks")
      assert_eq(report.length(), 1)
      assert_eq(
        find_cleanup_report(report, "global:clean_glob").unwrap().removed,
        2L,
      )
      assert_eq(failures.length(), 2)
      let f1 = find_cleanup_failure(failures, "prop:CleanItem.summary").unwrap()
      let f3 = find_cleanup_failure(failures, "entity:CleanDerived").unwrap()
      assert_eq(f1.task_table_name, tbl1)
      assert_true(f1.error.contains("fatal before_commit failure"))
      assert_eq(f3.task_table_name, tbl3)
      assert_true(f3.error.contains("listener failed on table 3"))
      got_s3c_err = true
    }
    other => fail("unexpected error in Scenario 3c: " + other.to_string())
  }
  assert_true(got_s3c_err)
  audit_hook.fatal_fail_table = None

  // Persisted DB verification: Table 1 & Table 3 retained; Table 2 deleted!
  assert_eq(engine.list_tasks(driver, "prop:CleanItem.summary").length(), 1)
  assert_eq(engine.list_tasks(driver, "global:clean_glob").length(), 0)
  assert_eq(engine.list_tasks(driver, "entity:CleanDerived").length(), 1)

  // =========================================================================
  // Scenario 3d: Subsequent clean cleanup recovers all previously failed tables
  // =========================================================================
  let rep_recover = engine.cleanup_async_tasks(controller)
  assert_eq(rep_recover.length(), 3)
  assert_eq(
    find_cleanup_report(rep_recover, "prop:CleanItem.summary").unwrap().removed,
    1L,
  )
  assert_eq(
    find_cleanup_report(rep_recover, "global:clean_glob").unwrap().removed,
    0L,
  )
  assert_eq(
    find_cleanup_report(rep_recover, "entity:CleanDerived").unwrap().removed,
    1L,
  )
  assert_eq(engine.list_tasks(driver, "prop:CleanItem.summary").length(), 0)
  assert_eq(engine.list_tasks(driver, "global:clean_glob").length(), 0)
  assert_eq(engine.list_tasks(driver, "entity:CleanDerived").length(), 0)
}

///|
async test "cleanup_async_tasks SERIALIZABLE upgrade on delete-triggered hooks/computations, retryable conflict recovery, and per-table independent transaction isolation with MaintenanceFailed report on SQLite & real PostgreSQL" {
  // 1. SQLite full contract
  let sqlite = @driver.SqliteDriver::open_memory()
  run_c2_r2_isolation_contract_on_driver(sqlite)
  @driver.DatabaseDriver::close(sqlite)

  // 2. Real PostgreSQL full contract
  @driver.with_isolated_pg_db("q06_c2_r2", max_connections=8, async fn(pg) {
    let driver : &@driver.DatabaseDriver = pg
    run_c2_r2_isolation_contract_on_driver(driver)
    assert_eq(pg.active_tx_count(), 0)
    assert_eq(pg.in_flight_count(), 0)
  })
}
