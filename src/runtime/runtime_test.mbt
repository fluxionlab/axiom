///|
/// Helper mock DataBased computation handle supporting all 4 `IncrementalPlan`
/// branches (`Incremental`, `FullRecompute`, `Skip`, `Async`) and all 4
/// `ComputationOutput` variants (`Value`, `Skip`, `AsyncScheduled`, `FullRecomputeFallback`).
priv struct MockFourBranchHandle {
  handle_id : String
  target_scope : @runtime.ComputationTarget
  source_entity : String
  mut incremental_calls : Int32
  mut full_calls : Int32
  mut skip_plans : Int32
  mut async_plans : Int32
  fail_on_title : String?
}

///|
fn MockFourBranchHandle::new(
  id : String,
  target : @runtime.ComputationTarget,
  source_entity : String,
  fail_on_title~ : String? = None,
) -> MockFourBranchHandle {
  {
    handle_id: id,
    target_scope: target,
    source_entity,
    incremental_calls: 0,
    full_calls: 0,
    skip_plans: 0,
    async_plans: 0,
    fail_on_title,
  }
}

///|
fn event_title(ev : @storage.RecordMutationEvent) -> String {
  match ev.record {
    Some(rec) =>
      match rec.get("title") {
        Some(@driver.SqlValue::Text(s)) => s
        _ => ""
      }
    None => ""
  }
}

///|
impl @runtime.ComputationHandle for MockFourBranchHandle with fn id(self) {
  self.handle_id
}

///|
impl @runtime.ComputationHandle for MockFourBranchHandle with fn target(self) {
  self.target_scope
}

///|
impl @runtime.ComputationHandle for MockFourBranchHandle with fn kind(_self) {
  @runtime.ComputationKind::DataBased
}

///|
impl @runtime.ComputationHandle for MockFourBranchHandle with fn data_dep_sources(
  self,
) {
  [self.source_entity]
}

///|
impl @runtime.ComputationHandle for MockFourBranchHandle with fn event_dep_sources(
  _self,
) {
  []
}

///|
impl @runtime.ComputationHandle for MockFourBranchHandle with fn plan_incremental(
  self,
  event,
) {
  let title = event_title(event)
  if title == "SKIP_ME" {
    self.skip_plans = self.skip_plans + 1
    return @runtime.IncrementalPlan::Skip("explicit mock skip")
  }
  if title == "FULL_ME" {
    return @runtime.IncrementalPlan::FullRecompute("explicit mock full")
  }
  if title == "ASYNC_PLAN" {
    self.async_plans = self.async_plans + 1
    let payload : Map[String, Json] = Map([])
    payload.set("kind", Json::string("plan_async"))
    payload.set("record_id", Json::string(event.record_id))
    return @runtime.IncrementalPlan::Async(Json::object(payload))
  }
  @runtime.IncrementalPlan::Incremental([], true)
}

///|
impl @runtime.ComputationHandle for MockFourBranchHandle with fn resolve_target_ids(
  self,
  _ctx,
  event,
) {
  match self.target_scope {
    @runtime.ComputationTarget::Property(..) => [event.record_id]
    _ => []
  }
}

///|
impl @runtime.ComputationHandle for MockFourBranchHandle with fn compute_full(
  self,
  ctx,
  _host_id,
) {
  self.full_calls = self.full_calls + 1
  let rows = ctx.find_records(self.source_entity)
  @runtime.ComputationOutput::Value(
    @driver.SqlValue::Int(rows.length().to_int64() * 100L),
  )
}

///|
impl @runtime.ComputationHandle for MockFourBranchHandle with fn compute_incremental(
  self,
  _ctx,
  event,
  _host_id,
  last_value,
) {
  self.incremental_calls = self.incremental_calls + 1
  let title = event_title(event)
  match self.fail_on_title {
    Some(bad) if title == bad =>
      raise @runtime.RuntimeError::ComputationFailed(
        computation=self.handle_id,
        message="simulated computation failure on " + bad,
      )
    _ => ()
  }
  if title == "FALLBACK_ME" {
    return @runtime.ComputationOutput::FullRecomputeFallback(
      "requested fallback to full recompute",
    )
  }
  if title == "ASYNC_OUT" {
    let payload : Map[String, Json] = Map([])
    payload.set("kind", Json::string("output_async"))
    payload.set("record_id", Json::string(event.record_id))
    return @runtime.ComputationOutput::AsyncScheduled(Json::object(payload))
  }
  if title == "SKIP_OUT" {
    return @runtime.ComputationOutput::Skip
  }
  let base = match last_value {
    Some(@driver.SqlValue::Int(v)) => v
    _ => 0L
  }
  @runtime.ComputationOutput::Value(@driver.SqlValue::Int(base + 1L))
}

///|
impl @runtime.ComputationHandle for MockFourBranchHandle with fn apply_event(
  _self,
  _ctx,
  _event,
  _host_id,
  _current_value,
) {
  @runtime.ComputationOutput::Skip
}

///|
/// Minimal mock handle used to build arbitrary dependency topologies for Kahn sort / cycle tests.
priv struct MockGraphNode {
  handle_id : String
  target_scope : @runtime.ComputationTarget
  comp_kind : @runtime.ComputationKind
  data_deps : Array[String]
  event_deps : Array[String]
  exec_log : Array[String]
}

///|
fn MockGraphNode::new(
  id : String,
  target : @runtime.ComputationTarget,
  kind~ : @runtime.ComputationKind = @runtime.ComputationKind::DataBased,
  data_deps~ : Array[String] = [],
  event_deps~ : Array[String] = [],
  exec_log~ : Array[String] = [],
) -> MockGraphNode {
  {
    handle_id: id,
    target_scope: target,
    comp_kind: kind,
    data_deps,
    event_deps,
    exec_log,
  }
}

///|
impl @runtime.ComputationHandle for MockGraphNode with fn id(self) {
  self.handle_id
}

///|
impl @runtime.ComputationHandle for MockGraphNode with fn target(self) {
  self.target_scope
}

///|
impl @runtime.ComputationHandle for MockGraphNode with fn kind(self) {
  self.comp_kind
}

///|
impl @runtime.ComputationHandle for MockGraphNode with fn data_dep_sources(self) {
  self.data_deps
}

///|
impl @runtime.ComputationHandle for MockGraphNode with fn event_dep_sources(
  self,
) {
  self.event_deps
}

///|
impl @runtime.ComputationHandle for MockGraphNode with fn plan_incremental(
  _self,
  _event,
) {
  @runtime.IncrementalPlan::FullRecompute("mock graph recompute")
}

///|
impl @runtime.ComputationHandle for MockGraphNode with fn resolve_target_ids(
  _self,
  _ctx,
  event,
) {
  if event.record_id.length() > 0 {
    [event.record_id]
  } else {
    []
  }
}

///|
impl @runtime.ComputationHandle for MockGraphNode with fn compute_full(
  self,
  _ctx,
  _host_id,
) {
  self.exec_log.push(self.handle_id)
  @runtime.ComputationOutput::Skip
}

///|
impl @runtime.ComputationHandle for MockGraphNode with fn compute_incremental(
  self,
  _ctx,
  _event,
  _host_id,
  _last_value,
) {
  self.exec_log.push(self.handle_id)
  @runtime.ComputationOutput::Skip
}

///|
impl @runtime.ComputationHandle for MockGraphNode with fn apply_event(
  self,
  _ctx,
  _event,
  _host_id,
  _current_value,
) {
  self.exec_log.push(self.handle_id)
  @runtime.ComputationOutput::Skip
}

///|
/// Mock EventBased stage state machine handle for multi-hop cascade test.
priv struct MockStageHandle {
  handle_id : String
  exec_log : Array[String]
}

///|
impl @runtime.ComputationHandle for MockStageHandle with fn id(self) {
  self.handle_id
}

///|
impl @runtime.ComputationHandle for MockStageHandle with fn target(_self) {
  @runtime.ComputationTarget::Property(entity="Post", property="stage")
}

///|
impl @runtime.ComputationHandle for MockStageHandle with fn kind(_self) {
  @runtime.ComputationKind::EventBased
}

///|
impl @runtime.ComputationHandle for MockStageHandle with fn data_dep_sources(
  _self,
) {
  []
}

///|
impl @runtime.ComputationHandle for MockStageHandle with fn event_dep_sources(
  _self,
) {
  [@core.interaction_event_entity_name]
}

///|
impl @runtime.ComputationHandle for MockStageHandle with fn plan_incremental(
  _self,
  _event,
) {
  @runtime.IncrementalPlan::Skip("event-based")
}

///|
impl @runtime.ComputationHandle for MockStageHandle with fn resolve_target_ids(
  _self,
  _ctx,
  event,
) {
  match event.record {
    Some(rec) =>
      match rec.get("interaction_name") {
        Some(@driver.SqlValue::Text("PublishPost")) =>
          match rec.get("payload_json") {
            Some(@driver.SqlValue::Text(pj)) => {
              let parsed = @json.parse(pj) catch { _ => return [] }
              match parsed {
                Object(obj) =>
                  match obj.get("post_id") {
                    Some(String(pid)) => [pid]
                    _ => []
                  }
                _ => []
              }
            }
            _ => []
          }
        _ => []
      }
    None => []
  }
}

///|
impl @runtime.ComputationHandle for MockStageHandle with fn compute_full(
  self,
  _ctx,
  _host_id,
) {
  self.exec_log.push("init:" + self.handle_id)
  @runtime.ComputationOutput::Value(@driver.SqlValue::Text("draft"))
}

///|
impl @runtime.ComputationHandle for MockStageHandle with fn compute_incremental(
  _self,
  _ctx,
  _event,
  _host_id,
  _last_value,
) {
  @runtime.ComputationOutput::Skip
}

///|
impl @runtime.ComputationHandle for MockStageHandle with fn apply_event(
  self,
  _ctx,
  _event,
  _host_id,
  current_value,
) {
  if current_value == Some(@driver.SqlValue::Text("draft")) {
    self.exec_log.push("event:" + self.handle_id)
    @runtime.ComputationOutput::Value(@driver.SqlValue::Text("published"))
  } else {
    @runtime.ComputationOutput::Skip
  }
}

///|
/// Mock DataBased property handle depending on `Post.stage` -> sets `Post.badge`.
priv struct MockBadgeHandle {
  handle_id : String
  exec_log : Array[String]
}

///|
impl @runtime.ComputationHandle for MockBadgeHandle with fn id(self) {
  self.handle_id
}

///|
impl @runtime.ComputationHandle for MockBadgeHandle with fn target(_self) {
  @runtime.ComputationTarget::Property(entity="Post", property="badge")
}

///|
impl @runtime.ComputationHandle for MockBadgeHandle with fn kind(_self) {
  @runtime.ComputationKind::DataBased
}

///|
impl @runtime.ComputationHandle for MockBadgeHandle with fn data_dep_sources(
  _self,
) {
  ["Post.stage"]
}

///|
impl @runtime.ComputationHandle for MockBadgeHandle with fn event_dep_sources(
  _self,
) {
  []
}

///|
impl @runtime.ComputationHandle for MockBadgeHandle with fn plan_incremental(
  _self,
  _event,
) {
  @runtime.IncrementalPlan::FullRecompute("derive badge from stage")
}

///|
impl @runtime.ComputationHandle for MockBadgeHandle with fn resolve_target_ids(
  _self,
  _ctx,
  event,
) {
  [event.record_id]
}

///|
impl @runtime.ComputationHandle for MockBadgeHandle with fn compute_full(
  self,
  ctx,
  host_id,
) {
  self.exec_log.push("full:" + self.handle_id)
  match host_id {
    Some(rid) => {
      let row = ctx.find_one(
        "Post",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
      )
      let stage = match row {
        Some(r) =>
          match r.get("stage") {
            Some(@driver.SqlValue::Text(s)) => s
            _ => "draft"
          }
        None => "draft"
      }
      let badge = if stage == "published" {
        "PUBLISHED_BADGE"
      } else {
        "DRAFT_BADGE"
      }
      @runtime.ComputationOutput::Value(@driver.SqlValue::Text(badge))
    }
    None => @runtime.ComputationOutput::Skip
  }
}

///|
impl @runtime.ComputationHandle for MockBadgeHandle with fn compute_incremental(
  _self,
  _ctx,
  _event,
  _host_id,
  _last_value,
) {
  @runtime.ComputationOutput::Skip
}

///|
impl @runtime.ComputationHandle for MockBadgeHandle with fn apply_event(
  _self,
  _ctx,
  _event,
  _host_id,
  _current_value,
) {
  @runtime.ComputationOutput::Skip
}

///|
/// Mock DataBased Global handle counting published Posts.
priv struct MockPublishedTotalHandle {
  handle_id : String
  exec_log : Array[String]
}

///|
impl @runtime.ComputationHandle for MockPublishedTotalHandle with fn id(self) {
  self.handle_id
}

///|
impl @runtime.ComputationHandle for MockPublishedTotalHandle with fn target(
  _self,
) {
  @runtime.ComputationTarget::Global("published_total")
}

///|
impl @runtime.ComputationHandle for MockPublishedTotalHandle with fn kind(_self) {
  @runtime.ComputationKind::DataBased
}

///|
impl @runtime.ComputationHandle for MockPublishedTotalHandle with fn data_dep_sources(
  _self,
) {
  ["Post"]
}

///|
impl @runtime.ComputationHandle for MockPublishedTotalHandle with fn event_dep_sources(
  _self,
) {
  []
}

///|
impl @runtime.ComputationHandle for MockPublishedTotalHandle with fn plan_incremental(
  _self,
  _event,
) {
  @runtime.IncrementalPlan::FullRecompute("recount published posts")
}

///|
impl @runtime.ComputationHandle for MockPublishedTotalHandle with fn resolve_target_ids(
  _self,
  _ctx,
  _event,
) {
  []
}

///|
impl @runtime.ComputationHandle for MockPublishedTotalHandle with fn compute_full(
  self,
  ctx,
  _host_id,
) {
  self.exec_log.push("full:" + self.handle_id)
  let rows = ctx.find_records(
    "Post",
    match_exp=@storage.MatchExp::Eq(
      "stage",
      @driver.SqlValue::Text("published"),
    ),
  )
  @runtime.ComputationOutput::Value(
    @driver.SqlValue::Int(rows.length().to_int64()),
  )
}

///|
impl @runtime.ComputationHandle for MockPublishedTotalHandle with fn compute_incremental(
  _self,
  _ctx,
  _event,
  _host_id,
  _last_value,
) {
  @runtime.ComputationOutput::Skip
}

///|
impl @runtime.ComputationHandle for MockPublishedTotalHandle with fn apply_event(
  _self,
  _ctx,
  _event,
  _host_id,
  _current_value,
) {
  @runtime.ComputationOutput::Skip
}

///|
/// Mock downstream Global handle depending on `global:published_total` -> computes `total * 10`.
priv struct MockPublishedScoreHandle {
  handle_id : String
  exec_log : Array[String]
}

///|
impl @runtime.ComputationHandle for MockPublishedScoreHandle with fn id(self) {
  self.handle_id
}

///|
impl @runtime.ComputationHandle for MockPublishedScoreHandle with fn target(
  _self,
) {
  @runtime.ComputationTarget::Global("published_score")
}

///|
impl @runtime.ComputationHandle for MockPublishedScoreHandle with fn kind(_self) {
  @runtime.ComputationKind::DataBased
}

///|
impl @runtime.ComputationHandle for MockPublishedScoreHandle with fn data_dep_sources(
  _self,
) {
  ["global:published_total"]
}

///|
impl @runtime.ComputationHandle for MockPublishedScoreHandle with fn event_dep_sources(
  _self,
) {
  []
}

///|
impl @runtime.ComputationHandle for MockPublishedScoreHandle with fn plan_incremental(
  _self,
  _event,
) {
  @runtime.IncrementalPlan::FullRecompute("multiply published_total by 10")
}

///|
impl @runtime.ComputationHandle for MockPublishedScoreHandle with fn resolve_target_ids(
  _self,
  _ctx,
  _event,
) {
  []
}

///|
impl @runtime.ComputationHandle for MockPublishedScoreHandle with fn compute_full(
  self,
  ctx,
  _host_id,
) {
  self.exec_log.push("full:" + self.handle_id)
  let total = match ctx.get_global_value("published_total") {
    Some(@driver.SqlValue::Int(v)) => v
    _ => 0L
  }
  @runtime.ComputationOutput::Value(@driver.SqlValue::Int(total * 10L))
}

///|
impl @runtime.ComputationHandle for MockPublishedScoreHandle with fn compute_incremental(
  _self,
  _ctx,
  _event,
  _host_id,
  _last_value,
) {
  @runtime.ComputationOutput::Skip
}

///|
impl @runtime.ComputationHandle for MockPublishedScoreHandle with fn apply_event(
  _self,
  _ctx,
  _event,
  _host_id,
  _current_value,
) {
  @runtime.ComputationOutput::Skip
}

///|
/// Mock `RuntimeHook` simulating transactional async task persistence and migration setup hooks.
priv struct MockLifecycleHook {
  events_log : Array[String]
  async_payloads : Array[(String, Json)]
  mut fail_before_commit : Bool
}

///|
fn MockLifecycleHook::new() -> MockLifecycleHook {
  { events_log: [], async_payloads: [], fail_before_commit: false, }
}

///|
impl @runtime.RuntimeHook for MockLifecycleHook with fn on_setup(
  self,
  _storage,
  driver,
) {
  self.events_log.push("on_setup")
  let _ = driver.execute(
    "CREATE TABLE IF NOT EXISTS \"_MockAsyncTasks_\" (\"id\" INTEGER PRIMARY KEY AUTOINCREMENT, \"computation_id\" TEXT NOT NULL, \"payload_json\" TEXT NOT NULL, \"created_at\" INTEGER NOT NULL)",
    [],
  ) catch {
    err => raise @runtime.RuntimeError::Driver(err)
  }
}

///|
impl @runtime.RuntimeHook for MockLifecycleHook with fn before_commit(
  self,
  _tx,
  mutations,
) {
  self.events_log.push("before_commit:" + mutations.length().to_string())
  if self.fail_before_commit {
    raise @runtime.RuntimeError::ComputationFailed(
      computation="MockLifecycleHook",
      message="simulated before_commit rejection",
    )
  }
}

///|
impl @runtime.RuntimeHook for MockLifecycleHook with fn after_commit(
  self,
  event_id,
  mutations,
) {
  self.events_log.push(
    "after_commit:" + event_id + ":" + mutations.length().to_string(),
  )
}

///|
impl @runtime.RuntimeHook for MockLifecycleHook with fn keeps_tasks_of(
  _self,
  _target,
) {
  true
}

///|
impl @runtime.RuntimeHook for MockLifecycleHook with fn on_async_scheduled(
  self,
  ctx,
  computation_id,
  _target,
  _host_id,
  payload,
) {
  self.events_log.push("on_async_scheduled:" + computation_id)
  self.async_payloads.push((computation_id, payload))
  let seq = self.async_payloads.length().to_string()
  ctx.set_internal_state(
    @kernel.Cap::mint(),
    Application(name="mock_async:" + seq),
    @driver.SqlValue::Int(ctx.now_ms),
  )
}

///|
/// The key `MockLifecycleHook` marks the scheduling `seq` of `post_metric` under.
fn mock_async_key(seq : String) -> String {
  @storage.internal_state_key(
    "global:post_metric",
    Application(name="mock_async:" + seq),
  )
}

///|
fn mock_async_keys_sql() -> String {
  "SELECT \"key\" FROM \"_RealDictionary_\" WHERE \"key\" LIKE '" +
  mock_async_key("%") +
  "'"
}

///|
async test "Controller dispatch commits atomically, escapes payload_json legally, and rolls back on denial or failure" {
  let post = @core.Entity::new("Post", properties=[
    @core.Property::string("title"),
    @core.Property::int(
      "comment_count",
      computation=Some(
        @core.ComputationSpec::Count(@core.CountSpec::new(record_name="Post")),
      ),
    ),
  ])
  let create_post = @core.Interaction::new(
    name="CreatePost",
    action=@core.Action::new("createPost", kind=@core.ActionKind::Create),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "title",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
          required=true,
        ),
      ]),
    ),
    conditions=Some(
      @core.Conditions::single(
        @core.Condition::new("must_be_allowed", handler_name=Some("allow_user")),
      ),
    ),
  )
  let schema = @core.Schema::new(entities=[post], interactions=[create_post])
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let clock = @runtime.ManualClock::new(initial_ms=1700000000000L)
  let controller = @runtime.Controller::new(
    schema,
    driver,
    @kernel.Cap::mint(),
    clock~,
    registry=idle_computations(),
  )

  // Verify SystemClock produces real epoch millis on both native and js
  let sys_clock = @runtime.SystemClock::new()
  assert_true(@runtime.Clock::now_ms(sys_clock) > 1700000000000L)

  controller.register_condition("allow_user", async fn(ctx) {
    let _ = ctx.find_records("Post")
    assert_true(ctx.now_ms() >= 1700000000000L)
    match ctx.interaction_ctx.user_id {
      Some("banned") => false
      Some(_) => true
      None => false
    }
  })

  controller.register_action("CreatePost", async fn(write_ctx, ictx) {
    let title = match ictx.payload.get("title") {
      Some(v) => v
      None => @driver.SqlValue::Text("")
    }
    let data : Map[String, @driver.SqlValue] = Map([])
    data.set("title", title)
    let _ = write_ctx.create_fact("Post", data)
    if title == @driver.SqlValue::Text("FAIL_AFTER_INSERT") {
      raise @runtime.RuntimeError::ActionFailed(
        interaction="CreatePost",
        message="simulated mid-action failure",
      )
    }
  })

  controller.setup()

  // 1. Valid dispatch with quotes, backslashes, newlines, tabs, and Unicode -> legal JSON
  let tricky_title = "He said \"hello\\world\"\nline2\t中文🚀"
  let p1 : Map[String, @driver.SqlValue] = Map([])
  p1.set("title", @driver.SqlValue::Text(tricky_title))
  p1.set("flag", @driver.SqlValue::Bool(true))
  p1.set("count", @driver.SqlValue::Int(7L))
  let res = controller.dispatch(
    "CreatePost",
    @runtime.InteractionContext::new(user_id=Some("alice"), payload=p1),
  )
  assert_eq(res.interaction_name, "CreatePost")
  assert_eq(res.mutations.length(), 2)
  assert_eq(controller.find_records("Post").length(), 1)
  let ev_rows = controller.find_records(@core.interaction_event_entity_name)
  assert_eq(ev_rows.length(), 1)
  assert_eq(
    ev_rows[0].get("created_at"),
    Some(@driver.SqlValue::Int(1700000000000L)),
  )
  match ev_rows[0].get("payload_json") {
    Some(@driver.SqlValue::Text(raw_json)) => {
      let parsed = @json.parse(raw_json)
      match parsed {
        Object(obj) => {
          assert_eq(obj.get("title"), Some(Json::string(tricky_title)))
          assert_eq(obj.get("flag"), Some(Json::boolean(true)))
          assert_eq(obj.get("count"), Some(Json::number(7.0)))
        }
        _ => fail("expected JSON object for payload_json")
      }
    }
    _ => fail("expected payload_json text on _InteractionEvent_")
  }

  // 2. Admission denial rejects and leaves DB unchanged
  clock.advance(1000L)
  let p2 : Map[String, @driver.SqlValue] = Map([])
  p2.set("title", @driver.SqlValue::Text("Blocked Post"))
  let mut saw_denied = false
  try {
    let _ = controller.dispatch(
      "CreatePost",
      @runtime.InteractionContext::new(user_id=Some("banned"), payload=p2),
    )
  } catch {
    @runtime.RuntimeError::AdmissionDenied(condition~, ..) =>
      saw_denied = condition == "must_be_allowed"
    _ => ()
  }
  assert_true(saw_denied)
  assert_eq(controller.find_records("Post").length(), 1)
  assert_eq(
    controller.find_records(@core.interaction_event_entity_name).length(),
    1,
  )

  // 3. Mid-action failure rolls back BOTH the inserted Post AND _InteractionEvent_
  let p3 : Map[String, @driver.SqlValue] = Map([])
  p3.set("title", @driver.SqlValue::Text("FAIL_AFTER_INSERT"))
  let mut saw_action_err = false
  try {
    let _ = controller.dispatch(
      "CreatePost",
      @runtime.InteractionContext::new(user_id=Some("alice"), payload=p3),
    )
  } catch {
    @runtime.RuntimeError::ActionFailed(..) => saw_action_err = true
    _ => ()
  }
  assert_true(saw_action_err)
  assert_eq(controller.find_records("Post").length(), 1)
  assert_eq(
    controller.find_records(@core.interaction_event_entity_name).length(),
    1,
  )

  // 4. Missing required payload item and unknown interaction are cleanly rejected
  let mut saw_invalid_payload = false
  try {
    let _ = controller.dispatch(
      "CreatePost",
      @runtime.InteractionContext::new(user_id=Some("alice")),
    )
  } catch {
    @runtime.RuntimeError::InvalidPayload(..) => saw_invalid_payload = true
    _ => ()
  }
  assert_true(saw_invalid_payload)

  let mut saw_unknown_interaction = false
  try {
    let _ = controller.dispatch(
      "DoesNotExist",
      @runtime.InteractionContext::new(user_id=Some("alice")),
    )
  } catch {
    @runtime.RuntimeError::UnknownInteraction(name) =>
      saw_unknown_interaction = name == "DoesNotExist"
    _ => ()
  }
  assert_true(saw_unknown_interaction)
  driver.close()
}

///|
async test "DerivedFieldGuard blocks all external entity/property/relation tamper paths and rolls back actions" {
  let post = @core.Entity::new("Post", properties=[
    @core.Property::string("title"),
    @core.Property::int(
      "review_count",
      computation=Some(
        @core.ComputationSpec::Count(@core.CountSpec::new(record_name="Post")),
      ),
    ),
  ])
  let tag = @core.Entity::new("Tag", properties=[
    @core.Property::string("label"),
  ])
  let audit = @core.Entity::new(
    "AuditLog",
    properties=[@core.Property::string("note")],
    computation=Some(
      @core.ComputationSpec::Transform({
        track: @core.TransformTrack::DataTrack(record_name="Post", attribute_query=[
          "title",
        ]),
        callback_name: "project_audit",
        async_config: None,
      }),
    ),
  )
  let post_tags = @core.Relation::new(
    name=Some("PostTags"),
    source="Post",
    source_property="tags",
    target="Tag",
    target_property="posts",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::int("weight"),
      @core.Property::int(
        "score",
        computation=Some(
          @core.ComputationSpec::Count(@core.CountSpec::new(record_name="Tag")),
        ),
      ),
    ],
  )
  let featured_tags = @core.Relation::filtered(
    name="FeaturedTags",
    base_relation="PostTags",
    source="Post",
    source_property="featuredTags",
    target="Tag",
    target_property="featuredPosts",
    cardinality=@core.Cardinality::ManyToMany,
    match_exp=@core.BoolExp::atom(
      "weight",
      @core.MatchOp::gte(Json::number(5.0)),
    ),
  )
  let tamper_update = @core.Interaction::new(
    name="TamperAfterFact",
    action=@core.Action::new("tamperAfterFact", kind=@core.ActionKind::Update),
  )
  let schema = @core.Schema::new(
    entities=[post, tag, audit],
    relations=[post_tags, featured_tags],
    interactions=[tamper_update],
  )
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let controller = @runtime.Controller::new(
    schema,
    driver,
    @kernel.Cap::mint(),
    registry=idle_computations(),
  )
  controller.setup()

  // Seed legitimate Post & Tag
  let p_rec = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Post", Map([("title", @driver.SqlValue::Text("Legit"))]))
  let t_rec = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Tag", Map([("label", @driver.SqlValue::Text("moonbit"))]))
  let pid = p_rec.id().unwrap()
  let tid = t_rec.id().unwrap()

  // 1. Direct create_fact on derived property -> forbidden
  let mut err1 = false
  try {
    let _ = controller
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "Post",
        Map([
          ("title", @driver.SqlValue::Text("Bad")),
          ("review_count", @driver.SqlValue::Int(99L)),
        ]),
      )
  } catch {
    @runtime.RuntimeError::DerivedFieldWriteForbidden(
      entity="Post",
      field="review_count",
    ) => err1 = true
    _ => ()
  }
  assert_true(err1)

  // 2. Direct update_fact on derived property -> forbidden
  let mut err2 = false
  try {
    let _ = controller
      .test_writer(@test_support.TestCap::mint())
      .update_fact(
        "Post",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(pid)),
        Map([("review_count", @driver.SqlValue::Int(123L))]),
      )
  } catch {
    @runtime.RuntimeError::DerivedFieldWriteForbidden(
      entity="Post",
      field="review_count",
    ) => err2 = true
    _ => ()
  }
  assert_true(err2)

  // 3. Direct create_fact and delete_fact on derived entity -> forbidden
  let mut err3a = false
  try {
    let _ = controller
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "AuditLog",
        Map([("note", @driver.SqlValue::Text("forged"))]),
      )
  } catch {
    @runtime.RuntimeError::DerivedFieldWriteForbidden(
      entity="AuditLog",
      field="*",
    ) => err3a = true
    _ => ()
  }
  assert_true(err3a)

  let mut err3b = false
  try {
    let _ = controller
      .test_writer(@test_support.TestCap::mint())
      .delete_fact("AuditLog", @storage.MatchExp::All)
  } catch {
    @runtime.RuntimeError::DerivedFieldWriteForbidden(
      entity="AuditLog",
      field="*",
    ) => err3b = true
    _ => ()
  }
  assert_true(err3b)

  // 4. Direct create_relation with derived relation property -> forbidden
  let mut err4 = false
  try {
    let _ = controller
      .test_writer(@test_support.TestCap::mint())
      .create_relation(
        "PostTags",
        pid,
        tid,
        properties=Map([("score", @driver.SqlValue::Int(10L))]),
      )
  } catch {
    @runtime.RuntimeError::DerivedFieldWriteForbidden(
      entity="PostTags",
      field="score",
    ) => err4 = true
    _ => ()
  }
  assert_true(err4)

  // 5. Direct create_relation and delete_relation on derived relation -> forbidden
  let mut err5a = false
  try {
    let _ = controller
      .test_writer(@test_support.TestCap::mint())
      .create_relation("FeaturedTags", pid, tid)
  } catch {
    @runtime.RuntimeError::DerivedFieldWriteForbidden(
      entity="FeaturedTags",
      field="*",
    ) => err5a = true
    _ => ()
  }
  assert_true(err5a)

  let mut err5b = false
  try {
    let _ = controller
      .test_writer(@test_support.TestCap::mint())
      .delete_relation("FeaturedTags", pid, tid)
  } catch {
    @runtime.RuntimeError::DerivedFieldWriteForbidden(
      entity="FeaturedTags",
      field="*",
    ) => err5b = true
    _ => ()
  }
  assert_true(err5b)

  // 6. Action performing a valid fact insert followed by illegal derived field update rolls back EVERYTHING
  controller.register_action("TamperAfterFact", async fn(write_ctx, _ictx) {
    let _ = write_ctx.create_fact(
      "Post",
      Map([("title", @driver.SqlValue::Text("ShouldRollback"))]),
    )
    let _ = write_ctx.update_fact(
      "Post",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(pid)),
      Map([("review_count", @driver.SqlValue::Int(555L))]),
    )
  })
  let mut err6 = false
  try {
    let _ = controller.dispatch(
      "TamperAfterFact",
      @runtime.InteractionContext::new(user_id=Some("mallory")),
    )
  } catch {
    @runtime.RuntimeError::DerivedFieldWriteForbidden(
      entity="Post",
      field="review_count",
    ) => err6 = true
    _ => ()
  }
  assert_true(err6)
  // Confirm both the earlier fact insert and _InteractionEvent_ rolled back
  assert_eq(controller.find_records("Post").length(), 1)
  assert_eq(
    controller.find_records(@core.interaction_event_entity_name).length(),
    0,
  )

  // 7. Legitimate fact relation link with non-derived property succeeds
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "PostTags",
      pid,
      tid,
      properties=Map([("weight", @driver.SqlValue::Int(9L))]),
    )
  assert_eq(
    controller.find_relations("PostTags", source_id=Some(pid)).length(),
    1,
  )
  driver.close()
}

///|
async test "ComputationSourceMap Kahn sort detects cycles and executes multi-hop DAG propagation in order" {
  // 1. Direct 2-node Global cycle
  let g_a = MockGraphNode::new(
    "comp_a",
    @runtime.ComputationTarget::Global("a"),
    data_deps=["global:b"],
  )
  let g_b = MockGraphNode::new(
    "comp_b",
    @runtime.ComputationTarget::Global("b"),
    data_deps=["global:a"],
  )
  let mut saw_2_cycle = false
  try {
    let _ = @runtime.ComputationSourceMap::build([g_a, g_b])
  } catch {
    @runtime.RuntimeError::CyclicComputationDependency(cycle) =>
      saw_2_cycle = cycle.length() >= 3 &&
        cycle.contains("comp_a") &&
        cycle.contains("comp_b")
    _ => ()
  }
  assert_true(saw_2_cycle)

  // 2. 3-node Property cycle (Order.subtotal -> Order.tax -> Order.total -> Order.subtotal)
  let p_a = MockGraphNode::new(
    "order_subtotal",
    @runtime.ComputationTarget::Property(entity="Order", property="subtotal"),
    data_deps=["Order.total"],
  )
  let p_b = MockGraphNode::new(
    "order_tax",
    @runtime.ComputationTarget::Property(entity="Order", property="tax"),
    data_deps=["Order.subtotal"],
  )
  let p_c = MockGraphNode::new(
    "order_total",
    @runtime.ComputationTarget::Property(entity="Order", property="total"),
    data_deps=["Order.tax"],
  )
  let mut saw_3_cycle = false
  try {
    let _ = @runtime.ComputationSourceMap::build([p_a, p_b, p_c])
  } catch {
    @runtime.RuntimeError::CyclicComputationDependency(cycle) =>
      saw_3_cycle = cycle.length() >= 4
    _ => ()
  }
  assert_true(saw_3_cycle)

  // 3. Self-cycle on Global and Property
  let self_g = MockGraphNode::new(
    "self_global",
    @runtime.ComputationTarget::Global("x"),
    data_deps=["global:x"],
  )
  let mut saw_self_g = false
  try {
    let _ = @runtime.ComputationSourceMap::build([self_g])
  } catch {
    @runtime.RuntimeError::CyclicComputationDependency(_) => saw_self_g = true
    _ => ()
  }
  assert_true(saw_self_g)

  let self_p = MockGraphNode::new(
    "self_prop",
    @runtime.ComputationTarget::Property(entity="Order", property="score"),
    data_deps=["Order.score"],
  )
  let mut saw_self_p = false
  try {
    let _ = @runtime.ComputationSourceMap::build([self_p])
  } catch {
    @runtime.RuntimeError::CyclicComputationDependency(_) => saw_self_p = true
    _ => ()
  }
  assert_true(saw_self_p)

  // 4. Cross-entity mutual cycle (User.p depends on Post, Post.u depends on User)
  let cross_u = MockGraphNode::new(
    "user_p",
    @runtime.ComputationTarget::Property(entity="User", property="p"),
    data_deps=["Post"],
  )
  let cross_p = MockGraphNode::new(
    "post_u",
    @runtime.ComputationTarget::Property(entity="Post", property="u"),
    data_deps=["User"],
  )
  let mut saw_cross_cycle = false
  try {
    let _ = @runtime.ComputationSourceMap::build([cross_u, cross_p])
  } catch {
    @runtime.RuntimeError::CyclicComputationDependency(_) =>
      saw_cross_cycle = true
    _ => ()
  }
  assert_true(saw_cross_cycle)

  // 5. Duplicate computation ID rejected
  let dup1 = MockGraphNode::new(
    "dup_id",
    @runtime.ComputationTarget::Global("d1"),
  )
  let dup2 = MockGraphNode::new(
    "dup_id",
    @runtime.ComputationTarget::Global("d2"),
  )
  let mut saw_dup = false
  try {
    let _ = @runtime.ComputationSourceMap::build([dup1, dup2])
  } catch {
    @runtime.RuntimeError::DuplicateComputation("dup_id") => saw_dup = true
    _ => ()
  }
  assert_true(saw_dup)

  // 6. Controller::setup rejects cyclic computations fail-fast
  let dummy_schema = @core.Schema::new(entities=[
    @core.Entity::new("Post", properties=[@core.Property::string("title")]),
  ])
  let cyc_driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let cyc_ctrl = @runtime.Controller::new(
    dummy_schema,
    cyc_driver,
    @kernel.Cap::mint(),
  )
  cyc_ctrl.register_computation(@kernel.Cap::mint(), g_a)
  cyc_ctrl.register_computation(@kernel.Cap::mint(), g_b)
  let mut saw_setup_cycle = false
  cyc_ctrl.setup() catch {
    @runtime.RuntimeError::CyclicComputationDependency(_) =>
      saw_setup_cycle = true
    _ => ()
  }
  assert_true(saw_setup_cycle)
  cyc_driver.close()

  // 7. End-to-end 4-hop DAG propagation registered in REVERSE order:
  //    EventBased Post.stage -> Post.badge -> Global(published_total) -> Global(published_score)
  let stage_sm = @core.ComputationSpec::StateMachine(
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
          target_id_path="payload.post_id",
        ),
      ],
    ),
  )
  let badge_spec = @core.ComputationSpec::Custom({
    name: "post_badge",
    data_deps: [
      @core.DataDepSpec::new(
        "stage",
        @core.DataDepKind::PropertyDep(property_path="stage"),
      ),
    ],
    event_deps: [],
    attribute_query: ["stage"],
    use_last_value: false,
    async_config: None,
    config: None,
  })
  let post_entity = @core.Entity::new("Post", properties=[
    @core.Property::string("title"),
    @core.Property::string("stage", computation=Some(stage_sm)),
    @core.Property::string("badge", computation=Some(badge_spec)),
  ])
  let create_post = @core.Interaction::new(
    name="CreatePost",
    action=@core.Action::new("createPost", kind=@core.ActionKind::Create),
  )
  let publish_post = @core.Interaction::new(
    name="PublishPost",
    action=@core.Action::new("publishPost", kind=@core.ActionKind::Update),
  )
  let schema = @core.Schema::new(entities=[post_entity], interactions=[
    create_post, publish_post,
  ])
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let controller = @runtime.Controller::new(schema, driver, @kernel.Cap::mint())

  let exec_log : Array[String] = []
  let h_score : MockPublishedScoreHandle = {
    handle_id: "published_score",
    exec_log,
  }
  let h_total : MockPublishedTotalHandle = {
    handle_id: "published_total",
    exec_log,
  }
  let h_badge : MockBadgeHandle = { handle_id: "post_badge", exec_log, }
  let h_stage : MockStageHandle = { handle_id: "post_stage", exec_log, }
  // Register deliberately in REVERSE topological order
  controller.register_computation(@kernel.Cap::mint(), h_score)
  controller.register_computation(@kernel.Cap::mint(), h_total)
  controller.register_computation(@kernel.Cap::mint(), h_badge)
  controller.register_computation(@kernel.Cap::mint(), h_stage)

  let source_map = controller.build_source_map()
  // A handle on a declared target goes by the id the schema declares.
  assert_eq(source_map.topo_order_ids(), [
    "Post.stage", "Post.badge", "published_total", "published_score",
  ])

  controller.register_action("CreatePost", async fn(write_ctx, ictx) {
    let title = match ictx.payload.get("title") {
      Some(v) => v
      None => @driver.SqlValue::Text("Untitled")
    }
    let _ = write_ctx.create_fact("Post", Map([("title", title)]))
  })

  controller.setup()
  assert_eq(
    controller.get_global_value("published_total"),
    Some(@driver.SqlValue::Int(0L)),
  )
  assert_eq(
    controller.get_global_value("published_score"),
    Some(@driver.SqlValue::Int(0L)),
  )

  // Dispatch CreatePost -> Post.stage initializes to "draft", Post.badge to "DRAFT_BADGE"
  let _ = controller.dispatch(
    "CreatePost",
    @runtime.InteractionContext::new(
      user_id=Some("alice"),
      payload=Map([("title", @driver.SqlValue::Text("Hello DAG"))]),
    ),
  )
  let posts = controller.find_records("Post")
  assert_eq(posts.length(), 1)
  let pid = posts[0].id().unwrap()
  assert_eq(posts[0].get("stage"), Some(@driver.SqlValue::Text("draft")))
  assert_eq(posts[0].get("badge"), Some(@driver.SqlValue::Text("DRAFT_BADGE")))
  assert_eq(
    controller.get_global_value("published_total"),
    Some(@driver.SqlValue::Int(0L)),
  )
  assert_eq(
    controller.get_global_value("published_score"),
    Some(@driver.SqlValue::Int(0L)),
  )

  // Dispatch PublishPost -> 4-hop cascade in ONE transaction!
  exec_log.clear()
  let _ = controller.dispatch(
    "PublishPost",
    @runtime.InteractionContext::new(
      user_id=Some("alice"),
      payload=Map([("post_id", @driver.SqlValue::Text(pid))]),
    ),
  )
  let updated = controller.find_one(
    "Post",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text(pid)),
  )
  assert_eq(
    updated.unwrap().get("stage"),
    Some(@driver.SqlValue::Text("published")),
  )
  assert_eq(
    updated.unwrap().get("badge"),
    Some(@driver.SqlValue::Text("PUBLISHED_BADGE")),
  )
  assert_eq(
    controller.get_global_value("published_total"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    controller.get_global_value("published_score"),
    Some(@driver.SqlValue::Int(10L)),
  )
  assert_eq(exec_log, [
    "event:post_stage", "full:post_badge", "full:published_total", "full:published_score",
  ])

  // Re-running setup() is idempotent and preserves computed values
  controller.setup()
  assert_eq(
    controller.get_global_value("published_total"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    controller.get_global_value("published_score"),
    Some(@driver.SqlValue::Int(10L)),
  )

  // Direct delete_fact propagates reactive updates downstream through Scheduler
  let deleted = controller
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "Post",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(pid)),
    )
  assert_eq(deleted.length(), 1)
  assert_eq(
    controller.get_global_value("published_total"),
    Some(@driver.SqlValue::Int(0L)),
  )
  assert_eq(
    controller.get_global_value("published_score"),
    Some(@driver.SqlValue::Int(0L)),
  )
  driver.close()
}

///|
async test "plan_incremental 4 branches, ComputationOutput 4 variants, ComputationRegistry, and RuntimeHook lifecycle" {
  let post = @core.Entity::new("Post", properties=[
    @core.Property::string("title"),
  ])
  let dict = @core.RealDictionary::new(
    "post_metric",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Custom({
        name: "four_branch_metric",
        data_deps: [
          @core.DataDepSpec::new(
            "posts",
            @core.DataDepKind::RecordDep(
              record_name="Post",
              attribute_query=["title"],
              match_exp=None,
            ),
          ),
        ],
        event_deps: [],
        attribute_query: [],
        use_last_value: true,
        async_config: Some(
          @core.AsyncConfig::new(task_record_name="_AsyncMetric_"),
        ),
        config: None,
      }),
    ),
  )
  let add_post = @core.Interaction::new(
    name="AddPost",
    action=@core.Action::new("addPost", kind=@core.ActionKind::Create),
  )
  let schema = @core.Schema::new(entities=[post], dictionaries=[dict], interactions=[
    add_post,
  ])

  // A registry without the factory is refused, and the computation named
  let empty_reg = @runtime.ComputationRegistry::new()
  let missing = try {
    let _ = empty_reg.resolve_schema_handles(schema)
    []
  } catch {
    @runtime.RuntimeError::HandlersMissing(missing~, ..) => missing
    err => raise err
  }
  assert_eq(missing.map(it => (it.kind, it.name)), [
    (@runtime.HandlerKind::CustomComputation, "four_branch_metric"),
  ])

  // Register custom factory in ComputationRegistry and verify resolution
  let shared_handle = MockFourBranchHandle::new(
    "global:post_metric",
    @runtime.ComputationTarget::Global("post_metric"),
    "Post",
    fail_on_title=Some("FAIL_COMP"),
  )
  let registry = @runtime.ComputationRegistry::new()
  registry.register_custom_factory("four_branch_metric", fn(
    _id,
    _target,
    _spec,
  ) {
    (shared_handle : &@runtime.ComputationHandle)
  })
  assert_eq(registry.resolve_schema_handles(schema).length(), 1)

  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let clock = @runtime.ManualClock::new(initial_ms=5000L)
  let controller = @runtime.Controller::new(
    schema,
    driver,
    @kernel.Cap::mint(),
    clock~,
    registry~,
  )
  let hook = MockLifecycleHook::new()
  controller.register_hook(hook)

  controller.register_action("AddPost", async fn(write_ctx, ictx) {
    let title = match ictx.payload.get("title") {
      Some(v) => v
      None => @driver.SqlValue::Text("")
    }
    let _ = write_ctx.create_fact("Post", Map([("title", title)]))
  })

  controller.setup()
  assert_eq(hook.events_log, ["on_setup"])
  assert_eq(shared_handle.full_calls, 1)
  assert_eq(
    controller.get_global_value("post_metric"),
    Some(@driver.SqlValue::Int(0L)),
  )

  // Branch 1: IncrementalPlan::Incremental -> ComputationOutput::Value (0 + 1 = 1)
  hook.events_log.clear()
  let r1 = controller.dispatch(
    "AddPost",
    @runtime.InteractionContext::new(
      payload=Map([("title", @driver.SqlValue::Text("INC_ME"))]),
    ),
  )
  assert_eq(shared_handle.incremental_calls, 1)
  assert_eq(shared_handle.full_calls, 1)
  assert_eq(
    controller.get_global_value("post_metric"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(hook.events_log, [
    "before_commit:3",
    "after_commit:" + r1.event_id + ":3",
  ])

  // Branch 2: IncrementalPlan::Skip -> neither compute_incremental nor compute_full called
  let _ = controller.dispatch(
    "AddPost",
    @runtime.InteractionContext::new(
      payload=Map([("title", @driver.SqlValue::Text("SKIP_ME"))]),
    ),
  )
  assert_eq(shared_handle.skip_plans, 1)
  assert_eq(shared_handle.incremental_calls, 1)
  assert_eq(shared_handle.full_calls, 1)
  assert_eq(
    controller.get_global_value("post_metric"),
    Some(@driver.SqlValue::Int(1L)),
  )

  // Branch 3: IncrementalPlan::FullRecompute -> compute_full called (3 rows * 100 = 300)
  let _ = controller.dispatch(
    "AddPost",
    @runtime.InteractionContext::new(
      payload=Map([("title", @driver.SqlValue::Text("FULL_ME"))]),
    ),
  )
  assert_eq(shared_handle.incremental_calls, 1)
  assert_eq(shared_handle.full_calls, 2)
  assert_eq(
    controller.get_global_value("post_metric"),
    Some(@driver.SqlValue::Int(300L)),
  )

  // Branch 4: IncrementalPlan::Incremental -> ComputationOutput::FullRecomputeFallback -> compute_full (4 * 100 = 400)
  let _ = controller.dispatch(
    "AddPost",
    @runtime.InteractionContext::new(
      payload=Map([("title", @driver.SqlValue::Text("FALLBACK_ME"))]),
    ),
  )
  assert_eq(shared_handle.incremental_calls, 2)
  assert_eq(shared_handle.full_calls, 3)
  assert_eq(
    controller.get_global_value("post_metric"),
    Some(@driver.SqlValue::Int(400L)),
  )

  // Branch 5: IncrementalPlan::Async -> calls RuntimeHook::on_async_scheduled inside tx, preserves metric 400
  clock.advance(250L)
  hook.events_log.clear()
  let r5 = controller.dispatch(
    "AddPost",
    @runtime.InteractionContext::new(
      payload=Map([("title", @driver.SqlValue::Text("ASYNC_PLAN"))]),
    ),
  )
  assert_eq(shared_handle.async_plans, 1)
  assert_eq(shared_handle.incremental_calls, 2)
  assert_eq(
    controller.get_global_value("post_metric"),
    Some(@driver.SqlValue::Int(400L)),
  )
  assert_eq(hook.events_log, [
    "on_async_scheduled:global:post_metric",
    "before_commit:2",
    "after_commit:" + r5.event_id + ":2",
  ])
  let tasks_after_plan = driver.query(mock_async_keys_sql(), [])
  assert_eq(tasks_after_plan.length(), 1)
  assert_eq(
    controller.get_global_value(mock_async_key("1")),
    Some(@driver.SqlValue::Int(5250L)),
  )

  // Branch 6: ComputationOutput::AsyncScheduled -> calls RuntimeHook::on_async_scheduled inside tx
  hook.events_log.clear()
  let r6 = controller.dispatch(
    "AddPost",
    @runtime.InteractionContext::new(
      payload=Map([("title", @driver.SqlValue::Text("ASYNC_OUT"))]),
    ),
  )
  assert_eq(hook.events_log, [
    "on_async_scheduled:global:post_metric",
    "before_commit:2",
    "after_commit:" + r6.event_id + ":2",
  ])
  assert_eq(driver.query(mock_async_keys_sql(), []).length(), 2)

  // Branch 7: ComputationOutput::Skip preserves metric 400
  let _ = controller.dispatch(
    "AddPost",
    @runtime.InteractionContext::new(
      payload=Map([("title", @driver.SqlValue::Text("SKIP_OUT"))]),
    ),
  )
  assert_eq(
    controller.get_global_value("post_metric"),
    Some(@driver.SqlValue::Int(400L)),
  )

  // Rollback 1: before_commit hook fails -> Post, _InteractionEvent_, AND _MockAsyncTasks_ roll back; after_commit NOT called!
  let posts_before_rb1 = controller.find_records("Post").length()
  let events_before_rb1 = controller
    .find_records(@core.interaction_event_entity_name)
    .length()
  hook.events_log.clear()
  hook.fail_before_commit = true
  let mut saw_hook_fail = false
  try {
    let _ = controller.dispatch(
      "AddPost",
      @runtime.InteractionContext::new(
        payload=Map([("title", @driver.SqlValue::Text("ASYNC_PLAN"))]),
      ),
    )
  } catch {
    @runtime.RuntimeError::ComputationFailed(
      computation="MockLifecycleHook",
      ..
    ) => saw_hook_fail = true
    _ => ()
  }
  assert_true(saw_hook_fail)
  assert_eq(controller.find_records("Post").length(), posts_before_rb1)
  assert_eq(
    controller.find_records(@core.interaction_event_entity_name).length(),
    events_before_rb1,
  )
  assert_eq(driver.query(mock_async_keys_sql(), []).length(), 2)
  // Verify after_commit was NEVER called on rollback
  for entry in hook.events_log {
    assert_false(entry.has_prefix("after_commit"))
  }

  // Rollback 2: computation throws mid-dispatch -> Post, _InteractionEvent_, and metric all roll back; after_commit NOT called!
  hook.fail_before_commit = false
  hook.events_log.clear()
  let mut saw_comp_fail = false
  try {
    let _ = controller.dispatch(
      "AddPost",
      @runtime.InteractionContext::new(
        payload=Map([("title", @driver.SqlValue::Text("FAIL_COMP"))]),
      ),
    )
  } catch {
    @runtime.RuntimeError::ComputationFailed(
      computation="global:post_metric",
      ..
    ) => saw_comp_fail = true
    _ => ()
  }
  assert_true(saw_comp_fail)
  assert_eq(controller.find_records("Post").length(), posts_before_rb1)
  assert_eq(
    controller.find_records(@core.interaction_event_entity_name).length(),
    events_before_rb1,
  )
  assert_eq(
    controller.get_global_value("post_metric"),
    Some(@driver.SqlValue::Int(400L)),
  )
  assert_eq(hook.events_log, [])

  driver.close()
}

///|
async test "DerivedFieldGuard blocks inline foreign-key writes for OneToOne, ManyToOne, and OneToMany derived relations" {
  let user = @core.Entity::new("User", properties=[
    @core.Property::string("name"),
  ])
  let post = @core.Entity::new("Post", properties=[
    @core.Property::string("title"),
  ])
  let profile = @core.Entity::new("Profile", properties=[
    @core.Property::string("bio"),
  ])

  let fact_author_rel = @core.Relation::new(
    name=Some("PostAuthor"),
    source="Post",
    source_property="author",
    target="User",
    target_property="authored_posts",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let derived_m2o_rel = @core.Relation::new(
    name=Some("PostPrimaryReviewer"),
    source="Post",
    source_property="primary_reviewer",
    target="User",
    target_property="reviewed_posts",
    cardinality=@core.Cardinality::ManyToOne,
    computation=Some(
      @core.ComputationSpec::Transform({
        track: @core.TransformTrack::DataTrack(record_name="Post", attribute_query=[
          "title",
        ]),
        callback_name: "assign_reviewer",
        async_config: None,
      }),
    ),
  )
  let derived_o2m_rel = @core.Relation::new(
    name=Some("UserFeaturedPosts"),
    source="User",
    source_property="featured_posts",
    target="Post",
    target_property="featured_owner",
    cardinality=@core.Cardinality::OneToMany,
    computation=Some(
      @core.ComputationSpec::Transform({
        track: @core.TransformTrack::DataTrack(record_name="Post", attribute_query=[
          "title",
        ]),
        callback_name: "assign_featured_owner",
        async_config: None,
      }),
    ),
  )
  let derived_o2o_rel = @core.Relation::new(
    name=Some("UserPrimaryProfile"),
    source="User",
    source_property="primary_profile",
    target="Profile",
    target_property="profile_owner",
    cardinality=@core.Cardinality::OneToOne,
    computation=Some(
      @core.ComputationSpec::Transform({
        track: @core.TransformTrack::DataTrack(record_name="Profile", attribute_query=[
          "bio",
        ]),
        callback_name: "assign_primary_profile",
        async_config: None,
      }),
    ),
  )

  let tamper_fk_create = @core.Interaction::new(
    name="TamperDerivedFkCreate",
    action=@core.Action::new("tamperFkCreate", kind=@core.ActionKind::Create),
  )
  let tamper_fk_update = @core.Interaction::new(
    name="TamperDerivedFkUpdate",
    action=@core.Action::new("tamperFkUpdate", kind=@core.ActionKind::Update),
  )

  let schema = @core.Schema::new(
    entities=[user, post, profile],
    relations=[
      fact_author_rel, derived_m2o_rel, derived_o2m_rel, derived_o2o_rel,
    ],
    interactions=[tamper_fk_create, tamper_fk_update],
  )
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let controller = @runtime.Controller::new(
    schema,
    driver,
    @kernel.Cap::mint(),
    registry=idle_computations(),
  )
  controller.setup()

  // Verify guard metadata covers all three inline FK cardinalities and excludes ordinary fact FK
  assert_true(
    controller.derived_guard.is_derived_field("Post", "primary_reviewer"),
  )
  assert_true(
    controller.derived_guard.is_derived_field("Post", "featured_owner"),
  )
  assert_true(
    controller.derived_guard.is_derived_field("User", "primary_profile"),
  )
  assert_false(controller.derived_guard.is_derived_field("Post", "author"))

  let u_rec = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("User", Map([("name", @driver.SqlValue::Text("Alice"))]))
  let uid = u_rec.id().unwrap()
  let prof_rec = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Profile", Map([("bio", @driver.SqlValue::Text("Engineer"))]))
  let prof_id = prof_rec.id().unwrap()

  // Ordinary fact inline FK write succeeds
  let ok_post = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Post",
      Map([
        ("title", @driver.SqlValue::Text("Legit Post")),
        ("author", @driver.SqlValue::Text(uid)),
      ]),
    )
  let pid = ok_post.id().unwrap()
  assert_eq(ok_post.get("author"), Some(@driver.SqlValue::Text(uid)))

  // 1. ManyToOne derived inline FK blocked on create_fact and update_fact
  let mut blocked_m2o_create = false
  try {
    let _ = controller
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "Post",
        Map([
          ("title", @driver.SqlValue::Text("P_M2O")),
          ("primary_reviewer", @driver.SqlValue::Text(uid)),
        ]),
      )
  } catch {
    @runtime.RuntimeError::DerivedFieldWriteForbidden(
      entity="Post",
      field="primary_reviewer",
    ) => blocked_m2o_create = true
    _ => ()
  }
  assert_true(blocked_m2o_create)

  let mut blocked_m2o_update = false
  try {
    let _ = controller
      .test_writer(@test_support.TestCap::mint())
      .update_fact(
        "Post",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(pid)),
        Map([("primary_reviewer", @driver.SqlValue::Text(uid))]),
      )
  } catch {
    @runtime.RuntimeError::DerivedFieldWriteForbidden(
      entity="Post",
      field="primary_reviewer",
    ) => blocked_m2o_update = true
    _ => ()
  }
  assert_true(blocked_m2o_update)

  // 2. OneToMany derived inline FK (on target entity) blocked on create_fact and update_fact
  let mut blocked_o2m_create = false
  try {
    let _ = controller
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "Post",
        Map([
          ("title", @driver.SqlValue::Text("P_O2M")),
          ("featured_owner", @driver.SqlValue::Text(uid)),
        ]),
      )
  } catch {
    @runtime.RuntimeError::DerivedFieldWriteForbidden(
      entity="Post",
      field="featured_owner",
    ) => blocked_o2m_create = true
    _ => ()
  }
  assert_true(blocked_o2m_create)

  let mut blocked_o2m_update = false
  try {
    let _ = controller
      .test_writer(@test_support.TestCap::mint())
      .update_fact(
        "Post",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(pid)),
        Map([("featured_owner", @driver.SqlValue::Text(uid))]),
      )
  } catch {
    @runtime.RuntimeError::DerivedFieldWriteForbidden(
      entity="Post",
      field="featured_owner",
    ) => blocked_o2m_update = true
    _ => ()
  }
  assert_true(blocked_o2m_update)

  // 3. OneToOne derived inline FK blocked on create_fact and update_fact
  let mut blocked_o2o_create = false
  try {
    let _ = controller
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "User",
        Map([
          ("name", @driver.SqlValue::Text("Bob")),
          ("primary_profile", @driver.SqlValue::Text(prof_id)),
        ]),
      )
  } catch {
    @runtime.RuntimeError::DerivedFieldWriteForbidden(
      entity="User",
      field="primary_profile",
    ) => blocked_o2o_create = true
    _ => ()
  }
  assert_true(blocked_o2o_create)

  let mut blocked_o2o_update = false
  try {
    let _ = controller
      .test_writer(@test_support.TestCap::mint())
      .update_fact(
        "User",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(uid)),
        Map([("primary_profile", @driver.SqlValue::Text(prof_id))]),
      )
  } catch {
    @runtime.RuntimeError::DerivedFieldWriteForbidden(
      entity="User",
      field="primary_profile",
    ) => blocked_o2o_update = true
    _ => ()
  }
  assert_true(blocked_o2o_update)

  // 4. Inside ActionWriteContext: prior valid fact write + _InteractionEvent_ roll back atomically
  controller.register_action("TamperDerivedFkCreate", async fn(
    write_ctx,
    _ictx,
  ) {
    let _ = write_ctx.create_fact(
      "Post",
      Map([("title", @driver.SqlValue::Text("ShouldRollbackCreate"))]),
    )
    let _ = write_ctx.create_fact(
      "Post",
      Map([
        ("title", @driver.SqlValue::Text("BadFk")),
        ("primary_reviewer", @driver.SqlValue::Text(uid)),
      ]),
    )
  })
  let mut blocked_action_create = false
  try {
    let _ = controller.dispatch(
      "TamperDerivedFkCreate",
      @runtime.InteractionContext::new(user_id=Some("mallory")),
    )
  } catch {
    @runtime.RuntimeError::DerivedFieldWriteForbidden(
      entity="Post",
      field="primary_reviewer",
    ) => blocked_action_create = true
    _ => ()
  }
  assert_true(blocked_action_create)
  assert_eq(controller.find_records("Post").length(), 1)
  assert_eq(
    controller.find_records(@core.interaction_event_entity_name).length(),
    0,
  )

  controller.register_action("TamperDerivedFkUpdate", async fn(
    write_ctx,
    _ictx,
  ) {
    let _ = write_ctx.create_fact(
      "Post",
      Map([("title", @driver.SqlValue::Text("ShouldRollbackUpdate"))]),
    )
    let _ = write_ctx.update_fact(
      "Post",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(pid)),
      Map([("featured_owner", @driver.SqlValue::Text(uid))]),
    )
  })
  let mut blocked_action_update = false
  try {
    let _ = controller.dispatch(
      "TamperDerivedFkUpdate",
      @runtime.InteractionContext::new(user_id=Some("mallory")),
    )
  } catch {
    @runtime.RuntimeError::DerivedFieldWriteForbidden(
      entity="Post",
      field="featured_owner",
    ) => blocked_action_update = true
    _ => ()
  }
  assert_true(blocked_action_update)
  assert_eq(controller.find_records("Post").length(), 1)
  assert_eq(
    controller.find_records(@core.interaction_event_entity_name).length(),
    0,
  )
  driver.close()
}

///|
/// Mock `Entity`-scoped Transform handle creating an `AuditLog` row for each created `Post`
/// and returning `ComputationOutput::Mutations`.
priv struct MockAuditLogEntityHandle {
  handle_id : String
}

///|
impl @runtime.ComputationHandle for MockAuditLogEntityHandle with fn id(self) {
  self.handle_id
}

///|
impl @runtime.ComputationHandle for MockAuditLogEntityHandle with fn target(
  _self,
) {
  @runtime.ComputationTarget::Entity("AuditLog")
}

///|
impl @runtime.ComputationHandle for MockAuditLogEntityHandle with fn kind(_self) {
  @runtime.ComputationKind::DataBased
}

///|
impl @runtime.ComputationHandle for MockAuditLogEntityHandle with fn data_dep_sources(
  _self,
) {
  ["Post"]
}

///|
impl @runtime.ComputationHandle for MockAuditLogEntityHandle with fn event_dep_sources(
  _self,
) {
  []
}

///|
impl @runtime.ComputationHandle for MockAuditLogEntityHandle with fn plan_incremental(
  _self,
  event,
) {
  if event.record_name == "Post" &&
    event.kind == @core.MutationEventKind::Create {
    @runtime.IncrementalPlan::Incremental([], false)
  } else {
    @runtime.IncrementalPlan::Skip("only reacts to Post creation")
  }
}

///|
impl @runtime.ComputationHandle for MockAuditLogEntityHandle with fn resolve_target_ids(
  _self,
  _ctx,
  _event,
) {
  []
}

///|
impl @runtime.ComputationHandle for MockAuditLogEntityHandle with fn compute_full(
  _self,
  _ctx,
  _host_id,
) {
  @runtime.ComputationOutput::Skip
}

///|
impl @runtime.ComputationHandle for MockAuditLogEntityHandle with fn compute_incremental(
  _self,
  ctx,
  event,
  _host_id,
  _last_value,
) {
  let title = event_title(event)
  let emitted : Array[@storage.RecordMutationEvent] = []
  let _ = ctx.create_owned_entity(
    "AuditLog",
    Map([("note", @driver.SqlValue::Text("audit:" + title))]),
    emitted,
  )
  @runtime.ComputationOutput::Mutations
}

///|
impl @runtime.ComputationHandle for MockAuditLogEntityHandle with fn apply_event(
  _self,
  _ctx,
  _event,
  _host_id,
  _current_value,
) {
  @runtime.ComputationOutput::Skip
}

///|
/// Mock `Property`-scoped handle on derived entity `AuditLog.severity_badge` with NO explicit
/// data_dep_sources — relies on structural ownership edge `Entity("AuditLog") -> Property("AuditLog", *)`
/// and Phase A initialization when `Entity("AuditLog")` dynamically emits a `Create` mutation.
priv struct MockAuditSeverityHandle {
  handle_id : String
}

///|
impl @runtime.ComputationHandle for MockAuditSeverityHandle with fn id(self) {
  self.handle_id
}

///|
impl @runtime.ComputationHandle for MockAuditSeverityHandle with fn target(
  _self,
) {
  @runtime.ComputationTarget::Property(
    entity="AuditLog",
    property="severity_badge",
  )
}

///|
impl @runtime.ComputationHandle for MockAuditSeverityHandle with fn kind(_self) {
  @runtime.ComputationKind::EventBased
}

///|
impl @runtime.ComputationHandle for MockAuditSeverityHandle with fn data_dep_sources(
  _self,
) {
  []
}

///|
impl @runtime.ComputationHandle for MockAuditSeverityHandle with fn event_dep_sources(
  _self,
) {
  []
}

///|
impl @runtime.ComputationHandle for MockAuditSeverityHandle with fn plan_incremental(
  _self,
  _event,
) {
  @runtime.IncrementalPlan::Skip("event-based")
}

///|
impl @runtime.ComputationHandle for MockAuditSeverityHandle with fn resolve_target_ids(
  _self,
  _ctx,
  _event,
) {
  []
}

///|
impl @runtime.ComputationHandle for MockAuditSeverityHandle with fn compute_full(
  _self,
  ctx,
  host_id,
) {
  match host_id {
    Some(rid) => {
      let row = ctx.find_one(
        "AuditLog",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
      )
      let note = match row {
        Some(r) =>
          match r.get("note") {
            Some(@driver.SqlValue::Text(s)) => s
            _ => ""
          }
        None => ""
      }
      let badge = if note.contains("URGENT") { "HIGH" } else { "NORMAL" }
      @runtime.ComputationOutput::Value(@driver.SqlValue::Text(badge))
    }
    None => @runtime.ComputationOutput::Skip
  }
}

///|
impl @runtime.ComputationHandle for MockAuditSeverityHandle with fn compute_incremental(
  _self,
  _ctx,
  _event,
  _host_id,
  _last_value,
) {
  @runtime.ComputationOutput::Skip
}

///|
impl @runtime.ComputationHandle for MockAuditSeverityHandle with fn apply_event(
  _self,
  _ctx,
  _event,
  _host_id,
  _current_value,
) {
  @runtime.ComputationOutput::Skip
}

///|
/// Mock downstream Global handle counting `AuditLog` rows (and optionally failing on a trigger note).
priv struct MockAuditCountHandle {
  handle_id : String
}

///|
impl @runtime.ComputationHandle for MockAuditCountHandle with fn id(self) {
  self.handle_id
}

///|
impl @runtime.ComputationHandle for MockAuditCountHandle with fn target(_self) {
  @runtime.ComputationTarget::Global("audit_count")
}

///|
impl @runtime.ComputationHandle for MockAuditCountHandle with fn kind(_self) {
  @runtime.ComputationKind::DataBased
}

///|
impl @runtime.ComputationHandle for MockAuditCountHandle with fn data_dep_sources(
  _self,
) {
  ["AuditLog"]
}

///|
impl @runtime.ComputationHandle for MockAuditCountHandle with fn event_dep_sources(
  _self,
) {
  []
}

///|
impl @runtime.ComputationHandle for MockAuditCountHandle with fn plan_incremental(
  _self,
  event,
) {
  if event.record_name == "AuditLog" {
    @runtime.IncrementalPlan::FullRecompute("recount AuditLog")
  } else {
    @runtime.IncrementalPlan::Skip("unrelated")
  }
}

///|
impl @runtime.ComputationHandle for MockAuditCountHandle with fn resolve_target_ids(
  _self,
  _ctx,
  _event,
) {
  []
}

///|
impl @runtime.ComputationHandle for MockAuditCountHandle with fn compute_full(
  self,
  ctx,
  _host_id,
) {
  let rows = ctx.find_records("AuditLog")
  for row in rows {
    match row.get("note") {
      Some(@driver.SqlValue::Text(s)) if s.contains("BOOM_DOWNSTREAM") =>
        raise @runtime.RuntimeError::ComputationFailed(
          computation=self.handle_id,
          message="simulated downstream failure on AuditLog",
        )
      _ => ()
    }
  }
  @runtime.ComputationOutput::Value(
    @driver.SqlValue::Int(rows.length().to_int64()),
  )
}

///|
impl @runtime.ComputationHandle for MockAuditCountHandle with fn compute_incremental(
  _self,
  _ctx,
  _event,
  _host_id,
  _last_value,
) {
  @runtime.ComputationOutput::Skip
}

///|
impl @runtime.ComputationHandle for MockAuditCountHandle with fn apply_event(
  _self,
  _ctx,
  _event,
  _host_id,
  _current_value,
) {
  @runtime.ComputationOutput::Skip
}

///|
/// Mock `Relation`-scoped Transform handle automatically linking created `Post` records
/// to a default `Tag` via `PostAutoTags` and returning `ComputationOutput::Mutations`.
priv struct MockAutoTagRelationHandle {
  handle_id : String
  default_tag_id : String
}

///|
impl @runtime.ComputationHandle for MockAutoTagRelationHandle with fn id(self) {
  self.handle_id
}

///|
impl @runtime.ComputationHandle for MockAutoTagRelationHandle with fn target(
  _self,
) {
  @runtime.ComputationTarget::Relation("PostAutoTags")
}

///|
impl @runtime.ComputationHandle for MockAutoTagRelationHandle with fn kind(
  _self,
) {
  @runtime.ComputationKind::DataBased
}

///|
impl @runtime.ComputationHandle for MockAutoTagRelationHandle with fn data_dep_sources(
  _self,
) {
  ["Post"]
}

///|
impl @runtime.ComputationHandle for MockAutoTagRelationHandle with fn event_dep_sources(
  _self,
) {
  []
}

///|
impl @runtime.ComputationHandle for MockAutoTagRelationHandle with fn plan_incremental(
  _self,
  event,
) {
  if event.record_name == "Post" &&
    event.kind == @core.MutationEventKind::Create {
    @runtime.IncrementalPlan::Incremental([], false)
  } else {
    @runtime.IncrementalPlan::Skip("only reacts to Post creation")
  }
}

///|
impl @runtime.ComputationHandle for MockAutoTagRelationHandle with fn resolve_target_ids(
  _self,
  _ctx,
  _event,
) {
  []
}

///|
impl @runtime.ComputationHandle for MockAutoTagRelationHandle with fn compute_full(
  _self,
  _ctx,
  _host_id,
) {
  @runtime.ComputationOutput::Skip
}

///|
impl @runtime.ComputationHandle for MockAutoTagRelationHandle with fn compute_incremental(
  self,
  ctx,
  event,
  _host_id,
  _last_value,
) {
  let emitted : Array[@storage.RecordMutationEvent] = []
  let _ = ctx.create_owned_relation(
    "PostAutoTags",
    event.record_id,
    self.default_tag_id,
    emitted,
  )
  @runtime.ComputationOutput::Mutations
}

///|
impl @runtime.ComputationHandle for MockAutoTagRelationHandle with fn apply_event(
  _self,
  _ctx,
  _event,
  _host_id,
  _current_value,
) {
  @runtime.ComputationOutput::Skip
}

///|
/// Mock downstream Global handle counting `PostAutoTags` relation links.
priv struct MockAutoTagCountHandle {
  handle_id : String
}

///|
impl @runtime.ComputationHandle for MockAutoTagCountHandle with fn id(self) {
  self.handle_id
}

///|
impl @runtime.ComputationHandle for MockAutoTagCountHandle with fn target(_self) {
  @runtime.ComputationTarget::Global("auto_tag_count")
}

///|
impl @runtime.ComputationHandle for MockAutoTagCountHandle with fn kind(_self) {
  @runtime.ComputationKind::DataBased
}

///|
impl @runtime.ComputationHandle for MockAutoTagCountHandle with fn data_dep_sources(
  _self,
) {
  ["PostAutoTags"]
}

///|
impl @runtime.ComputationHandle for MockAutoTagCountHandle with fn event_dep_sources(
  _self,
) {
  []
}

///|
impl @runtime.ComputationHandle for MockAutoTagCountHandle with fn plan_incremental(
  _self,
  event,
) {
  if event.record_name == "PostAutoTags" {
    @runtime.IncrementalPlan::FullRecompute("recount PostAutoTags")
  } else {
    @runtime.IncrementalPlan::Skip("unrelated")
  }
}

///|
impl @runtime.ComputationHandle for MockAutoTagCountHandle with fn resolve_target_ids(
  _self,
  _ctx,
  _event,
) {
  []
}

///|
impl @runtime.ComputationHandle for MockAutoTagCountHandle with fn compute_full(
  _self,
  ctx,
  _host_id,
) {
  let links = ctx.find_relations("PostAutoTags")
  @runtime.ComputationOutput::Value(
    @driver.SqlValue::Int(links.length().to_int64()),
  )
}

///|
impl @runtime.ComputationHandle for MockAutoTagCountHandle with fn compute_incremental(
  _self,
  _ctx,
  _event,
  _host_id,
  _last_value,
) {
  @runtime.ComputationOutput::Skip
}

///|
impl @runtime.ComputationHandle for MockAutoTagCountHandle with fn apply_event(
  _self,
  _ctx,
  _event,
  _host_id,
  _current_value,
) {
  @runtime.ComputationOutput::Skip
}

///|
async test "Entity and Relation computation handles propagate Mutations downstream, initialize derived properties, and roll back atomically" {
  let post = @core.Entity::new("Post", properties=[
    @core.Property::string("title"),
  ])
  let tag = @core.Entity::new("Tag", properties=[
    @core.Property::string("label"),
  ])
  let severity_sm = @core.ComputationSpec::StateMachine(
    @core.StateMachineSpec::new(
      states=[
        @core.StateNodeSpec::new("NORMAL"),
        @core.StateNodeSpec::new("HIGH"),
      ],
      initial_state="NORMAL",
      transfers=[],
    ),
  )
  let audit = @core.Entity::new(
    "AuditLog",
    properties=[
      @core.Property::string("note"),
      @core.Property::string("severity_badge", computation=Some(severity_sm)),
    ],
    computation=Some(
      @core.ComputationSpec::Transform({
        track: @core.TransformTrack::DataTrack(record_name="Post", attribute_query=[
          "title",
        ]),
        callback_name: "derive_audit_log",
        async_config: None,
      }),
    ),
  )
  let auto_tags = @core.Relation::new(
    name=Some("PostAutoTags"),
    source="Post",
    source_property="auto_tags",
    target="Tag",
    target_property="auto_posts",
    cardinality=@core.Cardinality::ManyToMany,
    computation=Some(
      @core.ComputationSpec::Transform({
        track: @core.TransformTrack::DataTrack(record_name="Post", attribute_query=[
          "title",
        ]),
        callback_name: "derive_auto_tags",
        async_config: None,
      }),
    ),
  )
  let create_post = @core.Interaction::new(
    name="CreatePostWithAudit",
    action=@core.Action::new(
      "createPostWithAudit",
      kind=@core.ActionKind::Create,
    ),
  )
  let schema = @core.Schema::new(
    entities=[post, tag, audit],
    relations=[auto_tags],
    interactions=[create_post],
  )
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let controller = @runtime.Controller::new(schema, driver, @kernel.Cap::mint())
  let default_tag_id = "auto_tag"

  // Register handles deliberately in REVERSE topological order
  let h_audit_count : MockAuditCountHandle = {
    handle_id: "global:audit_count",
  }
  let h_severity : MockAuditSeverityHandle = {
    handle_id: "AuditLog.severity_badge",
  }
  let h_audit_entity : MockAuditLogEntityHandle = {
    handle_id: "entity:AuditLog",
  }
  let h_tag_count : MockAutoTagCountHandle = {
    handle_id: "global:auto_tag_count",
  }
  let h_auto_tag_rel : MockAutoTagRelationHandle = {
    handle_id: "relation:PostAutoTags",
    default_tag_id,
  }
  controller.register_computation(@kernel.Cap::mint(), h_audit_count)
  controller.register_computation(@kernel.Cap::mint(), h_severity)
  controller.register_computation(@kernel.Cap::mint(), h_audit_entity)
  controller.register_computation(@kernel.Cap::mint(), h_tag_count)
  controller.register_computation(@kernel.Cap::mint(), h_auto_tag_rel)

  // Verify Kahn topological ordering places Entity/Relation producers strictly before their downstream Property & Global consumers
  let smap = controller.build_source_map()
  let order = smap.topo_order_ids()
  let mut idx_audit_entity = -1
  let mut idx_severity = -1
  let mut idx_audit_count = -1
  let mut idx_tag_rel = -1
  let mut idx_tag_count = -1
  for i = 0; i < order.length(); i = i + 1 {
    if order[i] == "entity:AuditLog" {
      idx_audit_entity = i
    } else if order[i] == "AuditLog.severity_badge" {
      idx_severity = i
    } else if order[i] == "global:audit_count" {
      idx_audit_count = i
    } else if order[i] == "relation:PostAutoTags" {
      idx_tag_rel = i
    } else if order[i] == "global:auto_tag_count" {
      idx_tag_count = i
    }
  }
  assert_true(idx_audit_entity >= 0 && idx_severity > idx_audit_entity)
  assert_true(idx_audit_count > idx_audit_entity)
  assert_true(idx_tag_rel >= 0 && idx_tag_count > idx_tag_rel)

  controller.register_action("CreatePostWithAudit", async fn(write_ctx, ictx) {
    let title = match ictx.payload.get("title") {
      Some(v) => v
      None => @driver.SqlValue::Text("")
    }
    let _ = write_ctx.create_fact("Post", Map([("title", title)]))
  })

  // Initialize globals to 0
  controller.setup()

  // Seed default tag for Relation computation
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Tag",
      Map([
        ("id", @driver.SqlValue::Text(default_tag_id)),
        ("label", @driver.SqlValue::Text("auto")),
      ]),
    )
  assert_eq(
    controller.get_global_value("audit_count"),
    Some(@driver.SqlValue::Int(0L)),
  )
  assert_eq(
    controller.get_global_value("auto_tag_count"),
    Some(@driver.SqlValue::Int(0L)),
  )

  // 1. Happy path: Post -> Entity("AuditLog") -> AuditLog.severity_badge Phase A init & Global("audit_count") = 1
  //                Post -> Relation("PostAutoTags") -> Global("auto_tag_count") = 1
  let res = controller.dispatch(
    "CreatePostWithAudit",
    @runtime.InteractionContext::new(
      user_id=Some("alice"),
      payload=Map([("title", @driver.SqlValue::Text("URGENT outage"))]),
    ),
  )
  let audit_rows = controller.find_records("AuditLog")
  assert_eq(audit_rows.length(), 1)
  assert_eq(
    audit_rows[0].get("note"),
    Some(@driver.SqlValue::Text("audit:URGENT outage")),
  )
  assert_eq(
    audit_rows[0].get("severity_badge"),
    Some(@driver.SqlValue::Text("HIGH")),
  )
  assert_eq(
    controller.get_global_value("audit_count"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(controller.find_relations("PostAutoTags").length(), 1)
  assert_eq(
    controller.get_global_value("auto_tag_count"),
    Some(@driver.SqlValue::Int(1L)),
  )
  // Verify emitted mutations include AuditLog create, severity_badge update, and PostAutoTags create
  let mut saw_audit_create = false
  let mut saw_severity_update = false
  let mut saw_rel_create = false
  for m in res.mutations {
    if m.record_name == "AuditLog" && m.kind == @core.MutationEventKind::Create {
      saw_audit_create = true
    }
    if m.record_name == "AuditLog" &&
      m.kind == @core.MutationEventKind::Update &&
      m.changed_keys.contains("severity_badge") {
      saw_severity_update = true
    }
    if m.record_name == "PostAutoTags" &&
      m.kind == @core.MutationEventKind::Create {
      saw_rel_create = true
    }
  }
  assert_true(saw_audit_create)
  assert_true(saw_severity_update)
  assert_true(saw_rel_create)

  // 2. Downstream failure in Global("audit_count") rolls back EVERYTHING:
  //    Post, _InteractionEvent_, AuditLog, PostAutoTags, audit_count, and auto_tag_count!
  let mut saw_downstream_fail = false
  try {
    let _ = controller.dispatch(
      "CreatePostWithAudit",
      @runtime.InteractionContext::new(
        user_id=Some("alice"),
        payload=Map([("title", @driver.SqlValue::Text("BOOM_DOWNSTREAM"))]),
      ),
    )
  } catch {
    @runtime.RuntimeError::ComputationFailed(
      computation="global:audit_count",
      ..
    ) => saw_downstream_fail = true
    _ => ()
  }
  assert_true(saw_downstream_fail)
  assert_eq(controller.find_records("Post").length(), 1)
  assert_eq(controller.find_records("AuditLog").length(), 1)
  assert_eq(controller.find_relations("PostAutoTags").length(), 1)
  assert_eq(
    controller.find_records(@core.interaction_event_entity_name).length(),
    1,
  )
  assert_eq(
    controller.get_global_value("audit_count"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    controller.get_global_value("auto_tag_count"),
    Some(@driver.SqlValue::Int(1L)),
  )

  driver.close()
}
