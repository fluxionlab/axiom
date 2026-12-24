///|
priv struct CommitAuditHook {
  engine : @async_computations.AsyncComputationEngine
  comp_id : String
  target_task_id : Int64
  mut before_commit_calls : Int32
  mut before_commit_saw_applied : Bool
  mut after_commit_calls : Int32
  after_commit_ops : Array[String]
}

///|
impl @runtime.RuntimeHook for CommitAuditHook with fn on_setup(
  _self,
  _storage,
  _driver,
) {
  ()
}

///|
impl @runtime.RuntimeHook for CommitAuditHook with fn before_commit(
  self,
  tx,
  _events,
) {
  self.before_commit_calls = self.before_commit_calls + 1
  let table = self.engine.task_table_name(self.comp_id) catch { _ => return }
  let d = tx.dialect()
  let sql = "SELECT " +
    d.quote_identifier("status") +
    " FROM " +
    d.quote_identifier(table) +
    " WHERE " +
    d.quote_identifier("id") +
    " = " +
    d.placeholder(1)
  let rows = tx.query(sql, [@driver.SqlValue::Int(self.target_task_id)]) catch {
    _ => return
  }
  if rows.length() > 0 {
    match rows[0].get("status") {
      Some(@driver.SqlValue::Text("applied")) =>
        self.before_commit_saw_applied = true
      _ => ()
    }
  }
}

///|
impl @runtime.RuntimeHook for CommitAuditHook with fn after_commit(
  self,
  op_id,
  _events,
) {
  self.after_commit_calls = self.after_commit_calls + 1
  self.after_commit_ops.push(op_id)
}

///|
impl @runtime.RuntimeHook for CommitAuditHook with fn on_async_scheduled(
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
priv struct DownstreamPrefixHandle {
  comp_id : String
  host_entity : String
  source_prop : String
  target_prop : String
  prefix : String
}

///|
async fn compute_prefix_full(
  h : DownstreamPrefixHandle,
  ctx : @runtime.ComputationContext,
  host_id : String?,
) -> @runtime.ComputationOutput raise @runtime.RuntimeError {
  match host_id {
    None => @runtime.ComputationOutput::Skip
    Some(rid) => {
      let row = if @storage.EntityToTableMap::from_schema(ctx.schema()).is_relation_or_relation_view(
          h.host_entity,
        ) {
        ctx.find_relation_by_id(h.host_entity, rid)
      } else {
        ctx.find_one(
          h.host_entity,
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
        )
      }
      match row {
        Some(r) =>
          match r.get(h.source_prop) {
            Some(@driver.SqlValue::Text(s)) =>
              @runtime.ComputationOutput::Value(
                @driver.SqlValue::Text(h.prefix + s),
              )
            _ => @runtime.ComputationOutput::Skip
          }
        None => @runtime.ComputationOutput::Skip
      }
    }
  }
}

///|
impl @runtime.ComputationHandle for DownstreamPrefixHandle with fn id(self) {
  self.comp_id
}

///|
impl @runtime.ComputationHandle for DownstreamPrefixHandle with fn target(self) {
  @runtime.ComputationTarget::Property(
    entity=self.host_entity,
    property=self.target_prop,
  )
}

///|
impl @runtime.ComputationHandle for DownstreamPrefixHandle with fn kind(_self) {
  @runtime.ComputationKind::DataBased
}

///|
impl @runtime.ComputationHandle for DownstreamPrefixHandle with fn data_dep_sources(
  self,
) {
  [self.host_entity + "." + self.source_prop]
}

///|
impl @runtime.ComputationHandle for DownstreamPrefixHandle with fn event_dep_sources(
  _self,
) {
  []
}

///|
impl @runtime.ComputationHandle for DownstreamPrefixHandle with fn plan_incremental(
  self,
  ev,
) {
  if ev.kind == @core.MutationEventKind::Delete &&
    ev.record_name == self.host_entity {
    return @runtime.IncrementalPlan::Skip("deleted")
  }
  if ev.kind == @core.MutationEventKind::Update &&
    !ev.changed_keys.contains(self.source_prop) {
    return @runtime.IncrementalPlan::Skip("source unchanged")
  }
  @runtime.IncrementalPlan::FullRecompute("prefix recompute")
}

///|
impl @runtime.ComputationHandle for DownstreamPrefixHandle with fn resolve_target_ids(
  self,
  _ctx,
  ev,
) {
  if ev.record_name == self.host_entity && ev.record_id.length() > 0 {
    [ev.record_id]
  } else {
    []
  }
}

///|
impl @runtime.ComputationHandle for DownstreamPrefixHandle with fn compute_full(
  self,
  ctx,
  host_id,
) {
  compute_prefix_full(self, ctx, host_id)
}

///|
impl @runtime.ComputationHandle for DownstreamPrefixHandle with fn compute_incremental(
  self,
  ctx,
  _ev,
  host_id,
  _last_val,
) {
  compute_prefix_full(self, ctx, host_id)
}

///|
impl @runtime.ComputationHandle for DownstreamPrefixHandle with fn apply_event(
  _self,
  _ctx,
  _ev,
  _host_id,
  _cur,
) {
  @runtime.ComputationOutput::Skip
}

///|
priv struct DownstreamGlobalMirrorHandle {
  comp_id : String
  source_global : String
  target_global : String
  prefix : String
}

///|
async fn compute_global_mirror_full(
  h : DownstreamGlobalMirrorHandle,
  ctx : @runtime.ComputationContext,
) -> @runtime.ComputationOutput raise @runtime.RuntimeError {
  match ctx.get_global_value(h.source_global) {
    Some(@driver.SqlValue::Text(s)) =>
      @runtime.ComputationOutput::Value(@driver.SqlValue::Text(h.prefix + s))
    _ => @runtime.ComputationOutput::Skip
  }
}

///|
impl @runtime.ComputationHandle for DownstreamGlobalMirrorHandle with fn id(
  self,
) {
  self.comp_id
}

///|
impl @runtime.ComputationHandle for DownstreamGlobalMirrorHandle with fn target(
  self,
) {
  @runtime.ComputationTarget::Global(self.target_global)
}

///|
impl @runtime.ComputationHandle for DownstreamGlobalMirrorHandle with fn kind(
  _self,
) {
  @runtime.ComputationKind::DataBased
}

///|
impl @runtime.ComputationHandle for DownstreamGlobalMirrorHandle with fn data_dep_sources(
  self,
) {
  ["global:" + self.source_global]
}

///|
impl @runtime.ComputationHandle for DownstreamGlobalMirrorHandle with fn event_dep_sources(
  _self,
) {
  []
}

///|
impl @runtime.ComputationHandle for DownstreamGlobalMirrorHandle with fn plan_incremental(
  _self,
  _ev,
) {
  @runtime.IncrementalPlan::FullRecompute("mirror global")
}

///|
impl @runtime.ComputationHandle for DownstreamGlobalMirrorHandle with fn resolve_target_ids(
  _self,
  _ctx,
  _ev,
) {
  []
}

///|
impl @runtime.ComputationHandle for DownstreamGlobalMirrorHandle with fn compute_full(
  self,
  ctx,
  _host_id,
) {
  compute_global_mirror_full(self, ctx)
}

///|
impl @runtime.ComputationHandle for DownstreamGlobalMirrorHandle with fn compute_incremental(
  self,
  ctx,
  _ev,
  _host_id,
  _last_val,
) {
  compute_global_mirror_full(self, ctx)
}

///|
impl @runtime.ComputationHandle for DownstreamGlobalMirrorHandle with fn apply_event(
  _self,
  _ctx,
  _ev,
  _host_id,
  _cur,
) {
  @runtime.ComputationOutput::Skip
}

///|
priv struct DownstreamCountHandle {
  comp_id : String
  source_name : String
  is_relation : Bool
  target_global : String
}

///|
async fn compute_count_full(
  h : DownstreamCountHandle,
  ctx : @runtime.ComputationContext,
) -> @runtime.ComputationOutput raise @runtime.RuntimeError {
  let cnt : Int64 = if h.is_relation {
    ctx.find_relations(h.source_name).length().to_int64()
  } else {
    ctx.find_records(h.source_name).length().to_int64()
  }
  @runtime.ComputationOutput::Value(@driver.SqlValue::Int(cnt))
}

///|
impl @runtime.ComputationHandle for DownstreamCountHandle with fn id(self) {
  self.comp_id
}

///|
impl @runtime.ComputationHandle for DownstreamCountHandle with fn target(self) {
  @runtime.ComputationTarget::Global(self.target_global)
}

///|
impl @runtime.ComputationHandle for DownstreamCountHandle with fn kind(_self) {
  @runtime.ComputationKind::DataBased
}

///|
impl @runtime.ComputationHandle for DownstreamCountHandle with fn data_dep_sources(
  self,
) {
  if self.is_relation {
    [self.source_name, "relation:" + self.source_name]
  } else {
    [self.source_name, "entity:" + self.source_name]
  }
}

///|
impl @runtime.ComputationHandle for DownstreamCountHandle with fn event_dep_sources(
  _self,
) {
  []
}

///|
impl @runtime.ComputationHandle for DownstreamCountHandle with fn plan_incremental(
  _self,
  _ev,
) {
  @runtime.IncrementalPlan::FullRecompute("count rows")
}

///|
impl @runtime.ComputationHandle for DownstreamCountHandle with fn resolve_target_ids(
  _self,
  _ctx,
  _ev,
) {
  []
}

///|
impl @runtime.ComputationHandle for DownstreamCountHandle with fn compute_full(
  self,
  ctx,
  _host_id,
) {
  compute_count_full(self, ctx)
}

///|
impl @runtime.ComputationHandle for DownstreamCountHandle with fn compute_incremental(
  self,
  ctx,
  _ev,
  _host_id,
  _last_val,
) {
  compute_count_full(self, ctx)
}

///|
impl @runtime.ComputationHandle for DownstreamCountHandle with fn apply_event(
  _self,
  _ctx,
  _ev,
  _host_id,
  _cur,
) {
  @runtime.ComputationOutput::Skip
}

///|
fn custom_async_spec(
  name : String,
  task_record_name~ : String = "",
  records~ : Array[String] = [],
  dictionaries~ : Array[String] = [],
) -> @core.ComputationSpec {
  let deps = records.map(record => {
    @core.DataDepSpec::new(
      record,
      RecordDep(record_name=record, attribute_query=[], match_exp=None),
    )
  })
  for name in dictionaries {
    deps.push(@core.DataDepSpec::new(name, DictionaryDep(dictionary_name=name)))
  }
  @core.ComputationSpec::Custom({
    name,
    data_deps: ReadOnlyArray::from_array(deps),
    event_deps: [],
    attribute_query: [],
    use_last_value: false,
    async_config: Some(@core.AsyncConfig::new(task_record_name~)),
    config: None,
  })
}

///|
fn json_obj(pairs : Array[(String, Json)]) -> Json {
  let m : Map[String, Json] = Map([])
  for pair in pairs {
    m.set(pair.0, pair.1)
  }
  Json::object(m)
}

///|
fn json_get_string(j : Json, key : String) -> String {
  match j {
    Object(m) =>
      match m.get(key) {
        Some(String(s)) => s
        _ => ""
      }
    _ => ""
  }
}

///|
fn json_get_int(j : Json, key : String) -> Int64 {
  match j {
    Object(m) =>
      match m.get(key) {
        Some(Number(n, ..)) => n.to_int64()
        _ => 0L
      }
    _ => 0L
  }
}

///|
async fn run_c1_s1_property_lifecycle(driver : &@driver.DatabaseDriver) -> Unit {
  let long_task_table = "_AsyncTask_VeryLongEntityNameForPostgresIdentifierBound"
  let url_entity = @core.Entity::new("URL", properties=[
    @core.Property::string("url", nullable=false),
    @core.Property::string("note", nullable=true),
    @core.Property::string(
      "content",
      nullable=true,
      computation=Some(custom_async_spec("url_crawler")),
    ),
    @core.Property::string(
      "content_summary",
      nullable=true,
      computation=Some(custom_async_spec("url_summary")),
    ),
  ])
  let user_entity = @core.Entity::new("User", properties=[
    @core.Property::string("name", nullable=false),
  ])
  let group_entity = @core.Entity::new("Group", properties=[
    @core.Property::string("title", nullable=false),
  ])
  let membership_rel = @core.Relation::new(
    name=Some("Membership"),
    source="User",
    source_property="groups",
    target="Group",
    target_property="members",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::string("role", nullable=false),
      @core.Property::string("memo", nullable=true),
      @core.Property::string(
        "badge",
        nullable=true,
        computation=Some(
          custom_async_spec(
            "membership_badge",
            task_record_name=long_task_table,
          ),
        ),
      ),
      @core.Property::string(
        "badge_tag",
        nullable=true,
        computation=Some(custom_async_spec("membership_badge_tag")),
      ),
    ],
  )

  let submit_url_interaction = @core.Interaction::new(
    name="submit_url",
    action=@core.Action::new("submit_url"),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "url",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
          required=true,
        ),
      ]),
    ),
  )
  let schema = @core.Schema::new(
    entities=[url_entity, user_entity, group_entity],
    relations=[membership_rel],
    interactions=[submit_url_interaction],
  )
  let controller = @runtime.Controller::new(schema, driver)
  controller.register_action("submit_url", async fn(wctx, ictx) {
    let f : Map[String, @driver.SqlValue] = Map([])
    f.set("url", ictx.payload.get("url").unwrap())
    let _ = wctx.create_fact("URL", f)
  })
  let engine = @async_computations.AsyncComputationEngine::new()

  let url_watched : Map[String, Array[String]] = Map([])
  url_watched.set("URL", ["url"])
  engine.register(
    @async_computations.AsyncComputationDef::new(
      "URL.content",
      @runtime.ComputationTarget::Property(entity="URL", property="content"),
      data_dep_sources=["URL", "URL.url"],
      watched_properties=url_watched,
      compute=async fn(ctx, host_id) {
        let rid = host_id.unwrap_or("")
        let rec = ctx.find_one(
          "URL",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
        )
        let url_val = match rec {
          Some(r) =>
            match r.get("url") {
              Some(@driver.SqlValue::Text(s)) => s
              _ => ""
            }
          None => ""
        }
        if url_val == "https://www.interaqt.dev" {
          @async_computations.AsyncComputeOutcome::Resolved(
            result=Json::string("reactive_framework"),
            args=json_obj([("mode", Json::string("preset"))]),
          )
        } else if url_val.has_prefix("sync://") {
          @async_computations.AsyncComputeOutcome::SyncValue(
            @driver.SqlValue::Text("sync:" + url_val),
          )
        } else if url_val.has_prefix("skip://") {
          @async_computations.AsyncComputeOutcome::Skip
        } else {
          @async_computations.AsyncComputeOutcome::Async(
            args=json_obj([
              ("url", Json::string(url_val)),
              ("mode", Json::string("remote")),
            ]),
            freshness_key=None,
          )
        }
      },
      async_return=fn(_rctx, result, args) {
        let body = match result {
          Some(String(s)) => s
          _ => "empty"
        }
        let mode = json_get_string(args, "mode")
        @async_computations.AsyncReturnApplyResult::Value(
          @driver.SqlValue::Text(body + "_crawled_by_" + mode),
        )
      },
    ),
  )

  let mem_watched : Map[String, Array[String]] = Map([])
  mem_watched.set("Membership", ["role"])
  engine.register(
    @async_computations.AsyncComputationDef::new(
      "Membership.badge",
      @runtime.ComputationTarget::Property(
        entity="Membership",
        property="badge",
      ),
      data_dep_sources=["Membership", "Membership.role"],
      watched_properties=mem_watched,
      config=@core.AsyncConfig::new(task_record_name=long_task_table),
      compute=async fn(ctx, host_id) {
        let lid = host_id.unwrap_or("")
        let rec = ctx.find_relation_by_id("Membership", lid)
        let role = match rec {
          Some(r) =>
            match r.get("role") {
              Some(@driver.SqlValue::Text(s)) => s
              _ => ""
            }
          None => ""
        }
        if role == "preset" {
          @async_computations.AsyncComputeOutcome::Resolved(
            result=Json::string("GOLD"),
            args=json_obj([("kind", Json::string("preset"))]),
          )
        } else if role == "sync_role" {
          @async_computations.AsyncComputeOutcome::SyncValue(
            @driver.SqlValue::Text("DIRECT_SYNC"),
          )
        } else if role == "skip_role" {
          @async_computations.AsyncComputeOutcome::Skip
        } else {
          @async_computations.AsyncComputeOutcome::Async(
            args=json_obj([("role", Json::string(role))]),
            freshness_key=None,
          )
        }
      },
      async_return=fn(_rctx, result, args) {
        let base = match result {
          Some(String(s)) => s
          _ => "NONE"
        }
        let kind = json_get_string(args, "kind")
        let role = json_get_string(args, "role")
        let suffix = if kind.length() > 0 { kind } else { role }
        @async_computations.AsyncReturnApplyResult::Value(
          @driver.SqlValue::Text(base + ":" + suffix),
        )
      },
    ),
  )

  engine.attach(controller)
  controller.register_computation(
    @kernel.Cap::mint(),
    (
      {
        comp_id: "URL.content_summary",
        host_entity: "URL",
        source_prop: "content",
        target_prop: "content_summary",
        prefix: "SUMMARY:",
      } : DownstreamPrefixHandle),
  )
  controller.register_computation(
    @kernel.Cap::mint(),
    (
      {
        comp_id: "Membership.badge_tag",
        host_entity: "Membership",
        source_prop: "badge",
        target_prop: "badge_tag",
        prefix: "TAG:",
      } : DownstreamPrefixHandle),
  )

  let audit : CommitAuditHook = {
    engine,
    comp_id: "URL.content",
    target_task_id: 1L,
    before_commit_calls: 0,
    before_commit_saw_applied: false,
    after_commit_calls: 0,
    after_commit_ops: [],
  }
  controller.register_hook(audit)
  controller.setup()

  // Verify default and custom table names
  assert_eq(engine.task_table_name("URL.content"), "_AsyncTask_URL_content")
  assert_eq(engine.task_table_name("Membership.badge"), long_task_table)

  // 1. Entity property Async creation
  let u1_fields : Map[String, @driver.SqlValue] = Map([])
  u1_fields.set("url", @driver.SqlValue::Text("https://not.exist.com"))
  u1_fields.set("note", @driver.SqlValue::Text("v1"))
  let u1 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("URL", u1_fields)
  let u1_id = u1.id().unwrap()

  let tasks1 = engine.list_tasks(driver, "URL.content")
  assert_eq(tasks1.length(), 1)
  assert_eq(tasks1[0].id, 1L)
  assert_eq(tasks1[0].status, @async_computations.AsyncTaskStatus::Pending)
  assert_eq(tasks1[0].host_record_id, Some(u1_id))
  assert_eq(tasks1[0].freshness_key, u1_id)

  // 2. Unchanged-value update & unrelated-field update MUST NOT schedule duplicate tasks
  let same_url : Map[String, @driver.SqlValue] = Map([])
  same_url.set("url", @driver.SqlValue::Text("https://not.exist.com"))
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "URL",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(u1_id)),
      same_url,
    )
  let unrelated_note : Map[String, @driver.SqlValue] = Map([])
  unrelated_note.set("note", @driver.SqlValue::Text("v2"))
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "URL",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(u1_id)),
      unrelated_note,
    )
  assert_eq(engine.list_tasks(driver, "URL.content").length(), 1)

  // 3. External worker completes task 1 -> handle_async_return applies + propagates downstream
  let affected = engine.complete_task_as_worker(
    driver,
    "URL.content",
    1L,
    Json::string("html_v1"),
  )
  assert_eq(affected, 1L)
  let ret1 = engine.handle_async_return(controller, "URL.content", 1L)
  assert_eq(
    ret1,
    @async_computations.AsyncReturnOutcome::Applied(post_commit_failures=[]),
  )
  assert_true(audit.before_commit_saw_applied)
  assert_true(audit.after_commit_calls > 0)

  let u1_after = controller
    .find_one("URL", @storage.MatchExp::Eq("id", @driver.SqlValue::Text(u1_id)))
    .unwrap()
  assert_eq(
    u1_after.get("content"),
    Some(@driver.SqlValue::Text("html_v1_crawled_by_remote")),
  )
  assert_eq(
    u1_after.get("content_summary"),
    Some(@driver.SqlValue::Text("SUMMARY:html_v1_crawled_by_remote")),
  )

  // 4. Monotonic numeric ID non-reuse after physical invalidation delete (1, 2 -> DEL 2 -> 3)
  let u1_upd2 : Map[String, @driver.SqlValue] = Map([])
  u1_upd2.set("url", @driver.SqlValue::Text("https://second.example"))
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "URL",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(u1_id)),
      u1_upd2,
    )
  let tasks_after_2 = engine.list_tasks(driver, "URL.content")
  assert_eq(tasks_after_2.length(), 2)
  assert_eq(tasks_after_2[1].id, 2L)

  // Switch to SyncValue -> physically deletes pending task 2 and updates content + downstream
  let u1_sync : Map[String, @driver.SqlValue] = Map([])
  u1_sync.set("url", @driver.SqlValue::Text("sync://fast"))
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "URL",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(u1_id)),
      u1_sync,
    )
  assert_eq(engine.find_task(driver, "URL.content", 2L), None)
  let u1_after_sync = controller
    .find_one("URL", @storage.MatchExp::Eq("id", @driver.SqlValue::Text(u1_id)))
    .unwrap()
  assert_eq(
    u1_after_sync.get("content"),
    Some(@driver.SqlValue::Text("sync:sync://fast")),
  )
  assert_eq(
    u1_after_sync.get("content_summary"),
    Some(@driver.SqlValue::Text("SUMMARY:sync:sync://fast")),
  )

  // Schedule another Async -> ID MUST be 3 (strictly monotonic, never reusing deleted 2)
  let u1_upd3 : Map[String, @driver.SqlValue] = Map([])
  u1_upd3.set("url", @driver.SqlValue::Text("https://third.example"))
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "URL",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(u1_id)),
      u1_upd3,
    )
  let tasks_after_3 = engine.list_tasks(driver, "URL.content")
  assert_eq(tasks_after_3.length(), 2)
  assert_eq(tasks_after_3[1].id, 3L)

  // 5. Resolved & Skip interleaving on new record u2
  let u2_fields : Map[String, @driver.SqlValue] = Map([])
  u2_fields.set("url", @driver.SqlValue::Text("https://www.interaqt.dev"))
  let u2 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("URL", u2_fields)
  let u2_id = u2.id().unwrap()
  let u2_after = controller
    .find_one("URL", @storage.MatchExp::Eq("id", @driver.SqlValue::Text(u2_id)))
    .unwrap()
  assert_eq(
    u2_after.get("content"),
    Some(@driver.SqlValue::Text("reactive_framework_crawled_by_preset")),
  )
  assert_eq(
    u2_after.get("content_summary"),
    Some(@driver.SqlValue::Text("SUMMARY:reactive_framework_crawled_by_preset")),
  )
  // Skip leaves value untouched and adds no task
  let task_count_before_skip = engine.list_tasks(driver, "URL.content").length()
  let u2_skip : Map[String, @driver.SqlValue] = Map([])
  u2_skip.set("url", @driver.SqlValue::Text("skip://ignored"))
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "URL",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(u2_id)),
      u2_skip,
    )
  assert_eq(
    engine.list_tasks(driver, "URL.content").length(),
    task_count_before_skip,
  )
  let u2_after_skip = controller
    .find_one("URL", @storage.MatchExp::Eq("id", @driver.SqlValue::Text(u2_id)))
    .unwrap()
  assert_eq(
    u2_after_skip.get("content"),
    Some(@driver.SqlValue::Text("reactive_framework_crawled_by_preset")),
  )

  // 6. Relation-hosted property async lifecycle (Membership.badge -> Membership.badge_tag)
  let user_fields : Map[String, @driver.SqlValue] = Map([])
  user_fields.set("name", @driver.SqlValue::Text("alice"))
  let user = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("User", user_fields)
  let group_fields : Map[String, @driver.SqlValue] = Map([])
  group_fields.set("title", @driver.SqlValue::Text("core"))
  let group = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Group", group_fields)

  let rel_props : Map[String, @driver.SqlValue] = Map([])
  rel_props.set("role", @driver.SqlValue::Text("admin"))
  rel_props.set("memo", @driver.SqlValue::Text("m1"))
  let link = controller
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "Membership",
      user.id().unwrap(),
      group.id().unwrap(),
      properties=rel_props,
    )
  let link_id = link.id().unwrap()

  let rel_tasks1 = engine.list_tasks(driver, "Membership.badge")
  assert_eq(rel_tasks1.length(), 1)
  assert_eq(rel_tasks1[0].id, 1L)
  assert_eq(rel_tasks1[0].host_record_id, Some(link_id))

  // Same role or unrelated memo update on relation must not schedule duplicate task
  let same_role : Map[String, @driver.SqlValue] = Map([])
  same_role.set("role", @driver.SqlValue::Text("admin"))
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_relation("Membership", link_id, same_role)
  let only_memo : Map[String, @driver.SqlValue] = Map([])
  only_memo.set("memo", @driver.SqlValue::Text("m2"))
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_relation("Membership", link_id, only_memo)
  assert_eq(engine.list_tasks(driver, "Membership.badge").length(), 1)

  // Complete relation task and deliver -> updates Membership.badge + Membership.badge_tag
  assert_eq(
    engine.complete_task_as_worker(
      driver,
      "Membership.badge",
      1L,
      Json::string("SHIELD"),
    ),
    1L,
  )
  assert_eq(
    engine.handle_async_return(controller, "Membership.badge", 1L),
    @async_computations.AsyncReturnOutcome::Applied(post_commit_failures=[]),
  )
  let rel_rows = controller.find_relations("Membership")
  assert_eq(rel_rows.length(), 1)
  assert_eq(
    rel_rows[0].get("badge"),
    Some(@driver.SqlValue::Text("SHIELD:admin")),
  )
  assert_eq(
    rel_rows[0].get("badge_tag"),
    Some(@driver.SqlValue::Text("TAG:SHIELD:admin")),
  )

  // Relation Resolved -> SyncValue -> Skip interleaving
  let preset_role : Map[String, @driver.SqlValue] = Map([])
  preset_role.set("role", @driver.SqlValue::Text("preset"))
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_relation("Membership", link_id, preset_role)
  assert_eq(
    controller.find_relations("Membership")[0].get("badge"),
    Some(@driver.SqlValue::Text("GOLD:preset")),
  )
  assert_eq(
    controller.find_relations("Membership")[0].get("badge_tag"),
    Some(@driver.SqlValue::Text("TAG:GOLD:preset")),
  )

  let sync_role : Map[String, @driver.SqlValue] = Map([])
  sync_role.set("role", @driver.SqlValue::Text("sync_role"))
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_relation("Membership", link_id, sync_role)
  assert_eq(
    controller.find_relations("Membership")[0].get("badge"),
    Some(@driver.SqlValue::Text("DIRECT_SYNC")),
  )

  let skip_role : Map[String, @driver.SqlValue] = Map([])
  skip_role.set("role", @driver.SqlValue::Text("skip_role"))
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_relation("Membership", link_id, skip_role)
  assert_eq(
    controller.find_relations("Membership")[0].get("badge"),
    Some(@driver.SqlValue::Text("DIRECT_SYNC")),
  )

  // 7. Interaction dispatch path schedules async task atomically inside dispatch transaction
  let disp_payload : Map[String, @driver.SqlValue] = Map([])
  disp_payload.set(
    "url",
    @driver.SqlValue::Text("https://via-dispatch.example"),
  )
  let _ = controller.dispatch(
    "submit_url",
    @runtime.InteractionContext::new(payload=disp_payload),
  )
  let tasks_after_dispatch = engine.list_tasks(driver, "URL.content")
  let latest_disp_task = tasks_after_dispatch[tasks_after_dispatch.length() - 1]
  assert_eq(
    json_get_string(latest_disp_task.args, "url"),
    "https://via-dispatch.example",
  )
  assert_eq(
    latest_disp_task.status,
    @async_computations.AsyncTaskStatus::Pending,
  )
}

///|
async test "property-scope async lifecycle (entity & relation hosts, monotonic IDs, 4-mode interleaving, no-op guard, downstream propagation) on SQLite and PG" {
  let sqlite = @driver.SqliteDriver::open_memory()
  run_c1_s1_property_lifecycle(sqlite)
  @driver.DatabaseDriver::close(sqlite)

  @driver.with_isolated_pg_db("q06_c1_s1", async fn(pg) {
    run_c1_s1_property_lifecycle(pg)
  })
}

///|
async fn run_c1_s2_global_lifecycle(driver : &@driver.DatabaseDriver) -> Unit {
  let product_entity = @core.Entity::new("Product", properties=[
    @core.Property::string("name", nullable=false),
    @core.Property::int("price", nullable=false),
    @core.Property::string("tag", nullable=true),
  ])
  let stats_dict = @core.RealDictionary::new(
    "productStats",
    @core.ScalarType::String,
    computation=Some(
      custom_async_spec("global_product_stats", records=["Product"]),
    ),
  )
  let banner_dict = @core.RealDictionary::new(
    "productStatsBanner",
    @core.ScalarType::String,
    computation=Some(
      custom_async_spec("global_stats_banner", dictionaries=["productStats"]),
    ),
  )
  let schema = @core.Schema::new(entities=[product_entity], dictionaries=[
    stats_dict, banner_dict,
  ])
  let controller = @runtime.Controller::new(schema, driver)
  let engine = @async_computations.AsyncComputationEngine::new()

  let compute_calls : Ref[Int32] = Ref(0)
  let watched : Map[String, Array[String]] = Map([])
  watched.set("Product", ["name", "price"])

  engine.register(
    @async_computations.AsyncComputationDef::new(
      "global:productStats",
      @runtime.ComputationTarget::Global("productStats"),
      data_dep_sources=["Product", "Product.name", "Product.price"],
      watched_properties=watched,
      compute=async fn(ctx, _host_id) {
        compute_calls.val = compute_calls.val + 1
        let products = ctx.find_records("Product")
        let mut total : Int64 = 0L
        let mut last_name = ""
        for p in products {
          match p.get("price") {
            Some(@driver.SqlValue::Int(v)) => total = total + v
            _ => ()
          }
          match p.get("name") {
            Some(@driver.SqlValue::Text(n)) => last_name = n
            _ => ()
          }
        }
        if last_name == "SYNC" {
          @async_computations.AsyncComputeOutcome::SyncValue(
            @driver.SqlValue::Text("sync_total=" + total.to_string()),
          )
        } else if last_name == "RESOLVED" {
          @async_computations.AsyncComputeOutcome::Resolved(
            result=Json::string("fast"),
            args=json_obj([
              ("count", Json::number(products.length().to_double())),
              ("total", Json::number(total.to_double())),
            ]),
          )
        } else if last_name == "SKIP" {
          @async_computations.AsyncComputeOutcome::Skip
        } else if last_name == "CUSTOM_LANE_A" {
          @async_computations.AsyncComputeOutcome::Async(
            args=json_obj([
              ("count", Json::number(products.length().to_double())),
              ("total", Json::number(total.to_double())),
            ]),
            freshness_key=Some("custom_lane_a"),
          )
        } else if last_name == "CUSTOM_LANE_B" {
          @async_computations.AsyncComputeOutcome::Async(
            args=json_obj([
              ("count", Json::number(products.length().to_double())),
              ("total", Json::number(total.to_double())),
            ]),
            freshness_key=Some("custom_lane_b"),
          )
        } else {
          @async_computations.AsyncComputeOutcome::Async(
            args=json_obj([
              ("count", Json::number(products.length().to_double())),
              ("total", Json::number(total.to_double())),
            ]),
            freshness_key=None,
          )
        }
      },
      async_return=fn(_rctx, result, args) {
        let note = match result {
          Some(String(s)) => s
          _ => "none"
        }
        let count = json_get_int(args, "count")
        let total = json_get_int(args, "total")
        @async_computations.AsyncReturnApplyResult::Value(
          @driver.SqlValue::Text(
            "count=" +
            count.to_string() +
            ",total=" +
            total.to_string() +
            ",note=" +
            note,
          ),
        )
      },
    ),
  )

  engine.attach(controller)
  controller.register_computation(
    @kernel.Cap::mint(),
    (
      {
        comp_id: "global:productStatsBanner",
        source_global: "productStats",
        target_global: "productStatsBanner",
        prefix: "BANNER:",
      } : DownstreamGlobalMirrorHandle),
  )
  controller.setup()

  // 1. Setup skips blind initial compute for global async computation
  assert_eq(compute_calls.val, 0)
  assert_eq(engine.list_tasks(driver, "global:productStats").length(), 0)
  assert_eq(controller.get_global_value("productStats"), None)

  // 2. Creating first product triggers task 1
  let p1_fields : Map[String, @driver.SqlValue] = Map([])
  p1_fields.set("name", @driver.SqlValue::Text("ItemA"))
  p1_fields.set("price", @driver.SqlValue::Int(100L))
  p1_fields.set("tag", @driver.SqlValue::Text("t1"))
  let p1 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Product", p1_fields)
  let p1_id = p1.id().unwrap()

  let tasks1 = engine.list_tasks(driver, "global:productStats")
  assert_eq(tasks1.length(), 1)
  assert_eq(tasks1[0].id, 1L)
  assert_eq(tasks1[0].global_key, Some("productStats"))
  assert_eq(tasks1[0].freshness_key, "productStats")
  assert_eq(json_get_int(tasks1[0].args, "count"), 1L)
  assert_eq(json_get_int(tasks1[0].args, "total"), 100L)

  // Unrelated field or same-value update does NOT schedule duplicate global task
  let same_price : Map[String, @driver.SqlValue] = Map([])
  same_price.set("price", @driver.SqlValue::Int(100L))
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Product",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1_id)),
      same_price,
    )
  let tag_only : Map[String, @driver.SqlValue] = Map([])
  tag_only.set("tag", @driver.SqlValue::Text("t2"))
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Product",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1_id)),
      tag_only,
    )
  assert_eq(engine.list_tasks(driver, "global:productStats").length(), 1)

  // Worker completes task 1 -> handle_async_return updates global + propagates downstream global
  assert_eq(
    engine.complete_task_as_worker(
      driver,
      "global:productStats",
      1L,
      Json::string("ok"),
    ),
    1L,
  )
  assert_eq(
    engine.handle_async_return(controller, "global:productStats", 1L),
    @async_computations.AsyncReturnOutcome::Applied(post_commit_failures=[]),
  )
  assert_eq(
    controller.get_global_value("productStats"),
    Some(@driver.SqlValue::Text("count=1,total=100,note=ok")),
  )
  assert_eq(
    controller.get_global_value("productStatsBanner"),
    Some(@driver.SqlValue::Text("BANNER:count=1,total=100,note=ok")),
  )

  // 3. Whole-table context invalidation across custom freshnessKey lanes
  let p2 : Map[String, @driver.SqlValue] = Map([])
  p2.set("name", @driver.SqlValue::Text("CUSTOM_LANE_A"))
  p2.set("price", @driver.SqlValue::Int(50L))
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Product", p2)

  let p3 : Map[String, @driver.SqlValue] = Map([])
  p3.set("name", @driver.SqlValue::Text("CUSTOM_LANE_B"))
  p3.set("price", @driver.SqlValue::Int(25L))
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Product", p3)

  // Complete task 2 (success) while task 3 stays pending; both have distinct custom freshnessKeys
  assert_eq(
    engine.complete_task_as_worker(
      driver,
      "global:productStats",
      2L,
      Json::string("lane_a_ready"),
    ),
    1L,
  )
  assert_eq(engine.list_tasks(driver, "global:productStats").length(), 3)

  // SyncValue output physically deletes ALL unapplied rows (tasks 2 & 3) across all lanes, keeping applied task 1
  let p_sync : Map[String, @driver.SqlValue] = Map([])
  p_sync.set("name", @driver.SqlValue::Text("SYNC"))
  p_sync.set("price", @driver.SqlValue::Int(0L))
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Product", p_sync)

  let after_sync_tasks = engine.list_tasks(driver, "global:productStats")
  assert_eq(after_sync_tasks.length(), 1)
  assert_eq(after_sync_tasks[0].id, 1L)
  assert_eq(
    after_sync_tasks[0].status,
    @async_computations.AsyncTaskStatus::Applied,
  )
  assert_eq(
    controller.get_global_value("productStats"),
    Some(@driver.SqlValue::Text("sync_total=175")),
  )
  assert_eq(
    controller.get_global_value("productStatsBanner"),
    Some(@driver.SqlValue::Text("BANNER:sync_total=175")),
  )

  // Blind write to physically deleted task 3 hits 0 rows and handle_async_return returns MissingTask
  assert_eq(
    engine.complete_task_as_worker(
      driver,
      "global:productStats",
      3L,
      Json::string("late"),
    ),
    0L,
  )
  assert_eq(
    engine.handle_async_return(controller, "global:productStats", 3L),
    @async_computations.AsyncReturnOutcome::Skipped(
      @async_computations.AsyncReturnSkipReason::MissingTask,
    ),
  )

  // 4. Async -> Resolved whole-table invalidation & Skip no-op
  let p4 : Map[String, @driver.SqlValue] = Map([])
  p4.set("name", @driver.SqlValue::Text("ItemD"))
  p4.set("price", @driver.SqlValue::Int(25L))
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Product", p4)
  let tasks_before_resolved = engine.list_tasks(driver, "global:productStats")
  assert_eq(tasks_before_resolved.length(), 2)
  assert_eq(tasks_before_resolved[1].id, 4L)

  let p_resolved : Map[String, @driver.SqlValue] = Map([])
  p_resolved.set("name", @driver.SqlValue::Text("RESOLVED"))
  p_resolved.set("price", @driver.SqlValue::Int(10L))
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Product", p_resolved)
  assert_eq(engine.list_tasks(driver, "global:productStats").length(), 1)
  assert_eq(
    controller.get_global_value("productStats"),
    Some(@driver.SqlValue::Text("count=6,total=210,note=fast")),
  )
  assert_eq(
    controller.get_global_value("productStatsBanner"),
    Some(@driver.SqlValue::Text("BANNER:count=6,total=210,note=fast")),
  )

  let p_skip : Map[String, @driver.SqlValue] = Map([])
  p_skip.set("name", @driver.SqlValue::Text("SKIP"))
  p_skip.set("price", @driver.SqlValue::Int(5L))
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Product", p_skip)
  assert_eq(engine.list_tasks(driver, "global:productStats").length(), 1)
  assert_eq(
    controller.get_global_value("productStats"),
    Some(@driver.SqlValue::Text("count=6,total=210,note=fast")),
  )
}

///|
async test "global-scope async lifecycle (setup skip, 4-mode interleaving, whole-table invalidation, downstream propagation) on SQLite and PG" {
  let sqlite = @driver.SqliteDriver::open_memory()
  run_c1_s2_global_lifecycle(sqlite)
  @driver.DatabaseDriver::close(sqlite)

  @driver.with_isolated_pg_db("q06_c1_s2", async fn(pg) {
    run_c1_s2_global_lifecycle(pg)
  })
}

///|
async fn run_c1_s3_entity_and_relation_lifecycle(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let product_entity = @core.Entity::new("Product", properties=[
    @core.Property::string("name", nullable=false),
    @core.Property::string("category", nullable=false),
  ])
  let rec_entity = @core.Entity::new(
    "Recommendation",
    properties=[
      @core.Property::string("product_id", nullable=false),
      @core.Property::string("score", nullable=false),
      @core.Property::string(
        "label",
        nullable=true,
        computation=Some(custom_async_spec("rec_label")),
      ),
    ],
    computation=Some(
      custom_async_spec("entity_recommendations", records=["Product"]),
    ),
  )
  let user_entity = @core.Entity::new("User", properties=[
    @core.Property::string("username", nullable=false),
  ])
  let item_entity = @core.Entity::new("Item", properties=[
    @core.Property::string("title", nullable=false),
  ])
  let signal_entity = @core.Entity::new("Signal", properties=[
    @core.Property::string("user_id", nullable=false),
    @core.Property::string("item_id", nullable=false),
    @core.Property::string("mode", nullable=false),
  ])
  let user_item_rel = @core.Relation::new(
    name=Some("UserItem"),
    source="User",
    source_property="recommended_items",
    target="Item",
    target_property="recommended_users",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::string("score", nullable=false),
      @core.Property::string(
        "display_score",
        nullable=true,
        computation=Some(custom_async_spec("user_item_display_score")),
      ),
    ],
    computation=Some(
      custom_async_spec("relation_user_item_scores", records=["Signal"]),
    ),
  )
  let rec_count_dict = @core.RealDictionary::new(
    "rec_count",
    @core.ScalarType::Int,
    computation=Some(custom_async_spec("rec_count", records=["Recommendation"])),
  )
  let rel_count_dict = @core.RealDictionary::new(
    "user_item_count",
    @core.ScalarType::Int,
    computation=Some(custom_async_spec("user_item_count", records=["UserItem"])),
  )

  let schema = @core.Schema::new(
    entities=[
      product_entity, rec_entity, user_entity, item_entity, signal_entity,
    ],
    relations=[user_item_rel],
    dictionaries=[rec_count_dict, rel_count_dict],
  )
  let controller = @runtime.Controller::new(schema, driver)
  let engine = @async_computations.AsyncComputationEngine::new()

  let entity_compute_calls : Ref[Int32] = Ref(0)
  let rel_compute_calls : Ref[Int32] = Ref(0)

  // Entity-scope async computation: Recommendation driven by Product
  engine.register(
    @async_computations.AsyncComputationDef::new(
      "entity:Recommendation",
      @runtime.ComputationTarget::Entity("Recommendation"),
      data_dep_sources=["Product"],
      compute=async fn(ctx, _host_id) {
        entity_compute_calls.val = entity_compute_calls.val + 1
        let products = ctx.find_records("Product")
        let elec_ids : Array[Json] = []
        let mut sync_mode = false
        let mut resolved_mode = false
        let mut skip_mode = false
        for p in products {
          let cat = match p.get("category") {
            Some(@driver.SqlValue::Text(c)) => c
            _ => ""
          }
          if cat == "electronics" {
            elec_ids.push(Json::string(p.id().unwrap_or("")))
          } else if cat == "sync_override" {
            sync_mode = true
          } else if cat == "resolved_override" {
            resolved_mode = true
          } else if cat == "skip_override" {
            skip_mode = true
          }
        }
        if skip_mode {
          @async_computations.AsyncComputeOutcome::Skip
        } else if resolved_mode {
          @async_computations.AsyncComputeOutcome::Resolved(
            result=Json::string("0.77"),
            args=json_obj([("productIds", Json::array(elec_ids))]),
          )
        } else if sync_mode {
          let single : Map[String, @driver.SqlValue] = Map([])
          single.set("product_id", @driver.SqlValue::Text("sync_p"))
          single.set("score", @driver.SqlValue::Text("1.0"))
          @async_computations.AsyncComputeOutcome::SyncEntityRecords([single])
        } else {
          @async_computations.AsyncComputeOutcome::Async(
            args=json_obj([("productIds", Json::array(elec_ids))]),
            freshness_key=None,
          )
        }
      },
      async_return=async fn(rctx, result, args) {
        match result {
          Some(String("patch_append")) => {
            // Incremental patch mode using Mutations
            let emitted : Array[@storage.RecordMutationEvent] = []
            let rec : Map[String, @driver.SqlValue] = Map([])
            rec.set("product_id", @driver.SqlValue::Text("patched_p"))
            rec.set("score", @driver.SqlValue::Text("0.99"))
            let _ = rctx.comp_ctx.create_owned_entity(
              "Recommendation", rec, emitted,
            )
            @async_computations.AsyncReturnApplyResult::Mutations
          }
          _ => {
            let prefix = match result {
              Some(String(s)) => s
              _ => "0.8"
            }
            let out : Array[Map[String, @driver.SqlValue]] = []
            match args {
              Object(m) =>
                match m.get("productIds") {
                  Some(Array(arr)) =>
                    for i = 0; i < arr.length(); i = i + 1 {
                      match arr[i] {
                        String(pid) => {
                          let row : Map[String, @driver.SqlValue] = Map([])
                          row.set("product_id", @driver.SqlValue::Text(pid))
                          row.set(
                            "score",
                            @driver.SqlValue::Text(prefix + "_" + i.to_string()),
                          )
                          out.push(row)
                        }
                        _ => ()
                      }
                    }
                  _ => ()
                }
              _ => ()
            }
            @async_computations.AsyncReturnApplyResult::EntityRecords(out)
          }
        }
      },
    ),
  )

  // Relation-scope async computation: UserItem driven by Signal
  engine.register(
    @async_computations.AsyncComputationDef::new(
      "relation:UserItem",
      @runtime.ComputationTarget::Relation("UserItem"),
      data_dep_sources=["Signal"],
      compute=async fn(ctx, _host_id) {
        rel_compute_calls.val = rel_compute_calls.val + 1
        let signals = ctx.find_records("Signal")
        let pairs : Array[Json] = []
        let mut last_mode = "async"
        let mut last_uid = ""
        let mut last_iid = ""
        for s in signals {
          let uid = match s.get("user_id") {
            Some(@driver.SqlValue::Text(v)) => v
            _ => ""
          }
          let iid = match s.get("item_id") {
            Some(@driver.SqlValue::Text(v)) => v
            _ => ""
          }
          let mode = match s.get("mode") {
            Some(@driver.SqlValue::Text(v)) => v
            _ => "async"
          }
          last_mode = mode
          last_uid = uid
          last_iid = iid
          pairs.push(
            json_obj([
              ("userId", Json::string(uid)),
              ("itemId", Json::string(iid)),
            ]),
          )
        }
        if last_mode == "skip" {
          @async_computations.AsyncComputeOutcome::Skip
        } else if last_mode == "resolved" {
          @async_computations.AsyncComputeOutcome::Resolved(
            result=Json::string("RES_SCORE"),
            args=json_obj([
              (
                "pairs",
                Json::array([
                  json_obj([
                    ("userId", Json::string(last_uid)),
                    ("itemId", Json::string(last_iid)),
                  ]),
                ]),
              ),
            ]),
          )
        } else if last_mode == "sync" {
          let props : Map[String, @driver.SqlValue] = Map([])
          props.set("score", @driver.SqlValue::Text("SYNC_SCORE"))
          @async_computations.AsyncComputeOutcome::SyncRelationLinks([
            @async_computations.AsyncRelationLink::new(
              last_uid,
              last_iid,
              properties=props,
            ),
          ])
        } else {
          @async_computations.AsyncComputeOutcome::Async(
            args=json_obj([("pairs", Json::array(pairs))]),
            freshness_key=None,
          )
        }
      },
      async_return=fn(_rctx, result, args) {
        let base_score = match result {
          Some(String(s)) => s
          _ => "0.5"
        }
        let links : Array[@async_computations.AsyncRelationLink] = []
        match args {
          Object(m) =>
            match m.get("pairs") {
              Some(Array(arr)) =>
                for i = 0; i < arr.length(); i = i + 1 {
                  let uid = json_get_string(arr[i], "userId")
                  let iid = json_get_string(arr[i], "itemId")
                  let props : Map[String, @driver.SqlValue] = Map([])
                  props.set(
                    "score",
                    @driver.SqlValue::Text(base_score + "_" + i.to_string()),
                  )
                  links.push(
                    @async_computations.AsyncRelationLink::new(
                      uid,
                      iid,
                      properties=props,
                    ),
                  )
                }
              _ => ()
            }
          _ => ()
        }
        @async_computations.AsyncReturnApplyResult::RelationLinks(links)
      },
    ),
  )

  engine.attach(controller)
  // Downstream derived property on async Entity
  controller.register_computation(
    @kernel.Cap::mint(),
    (
      {
        comp_id: "Recommendation.label",
        host_entity: "Recommendation",
        source_prop: "score",
        target_prop: "label",
        prefix: "LABEL:",
      } : DownstreamPrefixHandle),
  )
  // Downstream derived property on async Relation
  controller.register_computation(
    @kernel.Cap::mint(),
    (
      {
        comp_id: "UserItem.display_score",
        host_entity: "UserItem",
        source_prop: "score",
        target_prop: "display_score",
        prefix: "SCORE:",
      } : DownstreamPrefixHandle),
  )
  // Downstream global counts on async Entity and Relation
  controller.register_computation(
    @kernel.Cap::mint(),
    (
      {
        comp_id: "global:rec_count",
        source_name: "Recommendation",
        is_relation: false,
        target_global: "rec_count",
      } : DownstreamCountHandle),
  )
  controller.register_computation(
    @kernel.Cap::mint(),
    (
      {
        comp_id: "global:user_item_count",
        source_name: "UserItem",
        is_relation: true,
        target_global: "user_item_count",
      } : DownstreamCountHandle),
  )

  controller.setup()

  // 1. Setup skips blind initial compute for both Entity and Relation async computations
  assert_eq(entity_compute_calls.val, 0)
  assert_eq(rel_compute_calls.val, 0)
  assert_eq(engine.list_tasks(driver, "entity:Recommendation").length(), 0)
  assert_eq(engine.list_tasks(driver, "relation:UserItem").length(), 0)

  // 2. Entity-scope async lifecycle: create Products -> tasks -> deliver -> replace + downstream
  let prod1 : Map[String, @driver.SqlValue] = Map([])
  prod1.set("name", @driver.SqlValue::Text("Laptop"))
  prod1.set("category", @driver.SqlValue::Text("electronics"))
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Product", prod1)

  let prod2 : Map[String, @driver.SqlValue] = Map([])
  prod2.set("name", @driver.SqlValue::Text("Phone"))
  prod2.set("category", @driver.SqlValue::Text("electronics"))
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Product", prod2)

  let ent_tasks = engine.list_tasks(driver, "entity:Recommendation")
  assert_eq(ent_tasks.length(), 2)
  assert_eq(ent_tasks[1].id, 2L)
  assert_eq(ent_tasks[1].entity_name, Some("Recommendation"))
  assert_eq(ent_tasks[1].freshness_key, "Recommendation")

  // Complete latest task 2 and apply -> creates 2 Recommendation rows + initializes label + updates rec_count
  assert_eq(
    engine.complete_task_as_worker(
      driver,
      "entity:Recommendation",
      2L,
      Json::string("0.9"),
    ),
    1L,
  )
  assert_eq(
    engine.handle_async_return(controller, "entity:Recommendation", 2L),
    @async_computations.AsyncReturnOutcome::Applied(post_commit_failures=[]),
  )
  let recs = controller.find_records("Recommendation")
  assert_eq(recs.length(), 2)
  assert_eq(recs[0].get("score"), Some(@driver.SqlValue::Text("0.9_0")))
  assert_eq(recs[0].get("label"), Some(@driver.SqlValue::Text("LABEL:0.9_0")))
  assert_eq(recs[1].get("score"), Some(@driver.SqlValue::Text("0.9_1")))
  assert_eq(recs[1].get("label"), Some(@driver.SqlValue::Text("LABEL:0.9_1")))
  assert_eq(
    controller.get_global_value("rec_count"),
    Some(@driver.SqlValue::Int(2L)),
  )

  // Incremental Mutations patch path on Entity async_return
  let prod3 : Map[String, @driver.SqlValue] = Map([])
  prod3.set("name", @driver.SqlValue::Text("Book"))
  prod3.set("category", @driver.SqlValue::Text("books"))
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Product", prod3)
  assert_eq(
    engine.complete_task_as_worker(
      driver,
      "entity:Recommendation",
      3L,
      Json::string("patch_append"),
    ),
    1L,
  )
  assert_eq(
    engine.handle_async_return(controller, "entity:Recommendation", 3L),
    @async_computations.AsyncReturnOutcome::Applied(post_commit_failures=[]),
  )
  assert_eq(controller.find_records("Recommendation").length(), 3)
  assert_eq(
    controller.get_global_value("rec_count"),
    Some(@driver.SqlValue::Int(3L)),
  )

  // SyncEntityRecords replaces rows and invalidates pending tasks
  let prod4 : Map[String, @driver.SqlValue] = Map([])
  prod4.set("name", @driver.SqlValue::Text("Extra"))
  prod4.set("category", @driver.SqlValue::Text("electronics"))
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Product", prod4)
  assert_eq(
    engine.find_task(driver, "entity:Recommendation", 4L).unwrap().status,
    @async_computations.AsyncTaskStatus::Pending,
  )

  let prod_sync : Map[String, @driver.SqlValue] = Map([])
  prod_sync.set("name", @driver.SqlValue::Text("SyncTrigger"))
  prod_sync.set("category", @driver.SqlValue::Text("sync_override"))
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Product", prod_sync)
  assert_eq(engine.find_task(driver, "entity:Recommendation", 4L), None)
  let recs_sync = controller.find_records("Recommendation")
  assert_eq(recs_sync.length(), 1)
  assert_eq(
    recs_sync[0].get("label"),
    Some(@driver.SqlValue::Text("LABEL:1.0")),
  )
  assert_eq(
    controller.get_global_value("rec_count"),
    Some(@driver.SqlValue::Int(1L)),
  )

  // Entity Resolved short-circuit & Skip no-op
  let prod_resolved : Map[String, @driver.SqlValue] = Map([])
  prod_resolved.set("name", @driver.SqlValue::Text("ResolvedTrigger"))
  prod_resolved.set("category", @driver.SqlValue::Text("resolved_override"))
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Product", prod_resolved)
  let recs_res = controller.find_records("Recommendation")
  assert_eq(recs_res.length(), 3)
  assert_eq(
    recs_res[0].get("label"),
    Some(@driver.SqlValue::Text("LABEL:0.77_0")),
  )
  assert_eq(
    controller.get_global_value("rec_count"),
    Some(@driver.SqlValue::Int(3L)),
  )

  let prod_skip : Map[String, @driver.SqlValue] = Map([])
  prod_skip.set("name", @driver.SqlValue::Text("SkipTrigger"))
  prod_skip.set("category", @driver.SqlValue::Text("skip_override"))
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Product", prod_skip)
  assert_eq(controller.find_records("Recommendation").length(), 3)

  // 3. Relation-scope async lifecycle: Signal drives derived UserItem links + downstream
  let u1_f : Map[String, @driver.SqlValue] = Map([])
  u1_f.set("username", @driver.SqlValue::Text("alice"))
  let u1 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("User", u1_f)
  let i1_f : Map[String, @driver.SqlValue] = Map([])
  i1_f.set("title", @driver.SqlValue::Text("BookA"))
  let i1 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Item", i1_f)
  let i2_f : Map[String, @driver.SqlValue] = Map([])
  i2_f.set("title", @driver.SqlValue::Text("BookB"))
  let i2 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Item", i2_f)

  let sig1 : Map[String, @driver.SqlValue] = Map([])
  sig1.set("user_id", @driver.SqlValue::Text(u1.id().unwrap()))
  sig1.set("item_id", @driver.SqlValue::Text(i1.id().unwrap()))
  sig1.set("mode", @driver.SqlValue::Text("async"))
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Signal", sig1)

  let sig2 : Map[String, @driver.SqlValue] = Map([])
  sig2.set("user_id", @driver.SqlValue::Text(u1.id().unwrap()))
  sig2.set("item_id", @driver.SqlValue::Text(i2.id().unwrap()))
  sig2.set("mode", @driver.SqlValue::Text("async"))
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Signal", sig2)

  let rel_tasks = engine.list_tasks(driver, "relation:UserItem")
  assert_eq(rel_tasks.length(), 2)
  assert_eq(rel_tasks[1].id, 2L)
  assert_eq(rel_tasks[1].relation_name, Some("UserItem"))
  assert_eq(rel_tasks[1].freshness_key, "UserItem")

  assert_eq(
    engine.complete_task_as_worker(
      driver,
      "relation:UserItem",
      2L,
      Json::string("0.95"),
    ),
    1L,
  )
  assert_eq(
    engine.handle_async_return(controller, "relation:UserItem", 2L),
    @async_computations.AsyncReturnOutcome::Applied(post_commit_failures=[]),
  )
  let links = controller.find_relations("UserItem")
  assert_eq(links.length(), 2)
  assert_eq(
    links[0].get("display_score"),
    Some(@driver.SqlValue::Text("SCORE:0.95_0")),
  )
  assert_eq(
    links[1].get("display_score"),
    Some(@driver.SqlValue::Text("SCORE:0.95_1")),
  )
  assert_eq(
    controller.get_global_value("user_item_count"),
    Some(@driver.SqlValue::Int(2L)),
  )

  // Relation SyncRelationLinks replaces links cleanly and invalidates any pending task
  let sig3 : Map[String, @driver.SqlValue] = Map([])
  sig3.set("user_id", @driver.SqlValue::Text(u1.id().unwrap()))
  sig3.set("item_id", @driver.SqlValue::Text(i1.id().unwrap()))
  sig3.set("mode", @driver.SqlValue::Text("async"))
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Signal", sig3)
  assert_eq(
    engine.find_task(driver, "relation:UserItem", 3L).unwrap().status,
    @async_computations.AsyncTaskStatus::Pending,
  )

  let sig_sync : Map[String, @driver.SqlValue] = Map([])
  sig_sync.set("user_id", @driver.SqlValue::Text(u1.id().unwrap()))
  sig_sync.set("item_id", @driver.SqlValue::Text(i2.id().unwrap()))
  sig_sync.set("mode", @driver.SqlValue::Text("sync"))
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Signal", sig_sync)
  assert_eq(engine.find_task(driver, "relation:UserItem", 3L), None)
  let links_sync = controller.find_relations("UserItem")
  assert_eq(links_sync.length(), 1)
  assert_eq(
    links_sync[0].get("display_score"),
    Some(@driver.SqlValue::Text("SCORE:SYNC_SCORE")),
  )
  assert_eq(
    controller.get_global_value("user_item_count"),
    Some(@driver.SqlValue::Int(1L)),
  )

  // Relation Resolved short-circuit & Skip no-op
  let sig_res : Map[String, @driver.SqlValue] = Map([])
  sig_res.set("user_id", @driver.SqlValue::Text(u1.id().unwrap()))
  sig_res.set("item_id", @driver.SqlValue::Text(i1.id().unwrap()))
  sig_res.set("mode", @driver.SqlValue::Text("resolved"))
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Signal", sig_res)
  let links_res = controller.find_relations("UserItem")
  assert_eq(links_res.length(), 1)
  assert_eq(
    links_res[0].get("display_score"),
    Some(@driver.SqlValue::Text("SCORE:RES_SCORE_0")),
  )

  let sig_skip : Map[String, @driver.SqlValue] = Map([])
  sig_skip.set("user_id", @driver.SqlValue::Text(u1.id().unwrap()))
  sig_skip.set("item_id", @driver.SqlValue::Text(i2.id().unwrap()))
  sig_skip.set("mode", @driver.SqlValue::Text("skip"))
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Signal", sig_skip)
  assert_eq(
    controller.find_relations("UserItem")[0].get("display_score"),
    Some(@driver.SqlValue::Text("SCORE:RES_SCORE_0")),
  )
}

///|
async test "entity-scope and relation-scope async lifecycle (setup skip, replace & patch apply, downstream propagation) on SQLite and PG" {
  let sqlite = @driver.SqliteDriver::open_memory()
  run_c1_s3_entity_and_relation_lifecycle(sqlite)
  @driver.DatabaseDriver::close(sqlite)

  @driver.with_isolated_pg_db("q06_c1_s3", async fn(pg) {
    run_c1_s3_entity_and_relation_lifecycle(pg)
  })
}
