///|
priv struct CompatAuditRuntimeHook {
  mut setup_calls : Int32
  mut before_commit_calls : Int32
  mut after_commit_calls : Int32
  mut async_scheduled_calls : Int32
  async_scheduled_comp_ids : Array[String]
  after_commit_ops : Array[String]
}

///|
fn CompatAuditRuntimeHook::new() -> CompatAuditRuntimeHook {
  {
    setup_calls: 0,
    before_commit_calls: 0,
    after_commit_calls: 0,
    async_scheduled_calls: 0,
    async_scheduled_comp_ids: [],
    after_commit_ops: [],
  }
}

///|
impl @runtime.RuntimeHook for CompatAuditRuntimeHook with fn on_setup(
  self,
  _storage,
  _driver,
) {
  self.setup_calls = self.setup_calls + 1
}

///|
impl @runtime.RuntimeHook for CompatAuditRuntimeHook with fn before_commit(
  self,
  _tx,
  _events,
) {
  self.before_commit_calls = self.before_commit_calls + 1
}

///|
impl @runtime.RuntimeHook for CompatAuditRuntimeHook with fn after_commit(
  self,
  op_id,
  _events,
) {
  self.after_commit_calls = self.after_commit_calls + 1
  self.after_commit_ops.push(op_id)
}

///|
impl @runtime.RuntimeHook for CompatAuditRuntimeHook with fn on_async_scheduled(
  self,
  _ctx,
  comp_id,
  _target,
  _host_id,
  _payload,
) {
  self.async_scheduled_calls = self.async_scheduled_calls + 1
  self.async_scheduled_comp_ids.push(comp_id)
}

///|
/// Legacy synchronous `Global` `ComputationHandle` counting items in an entity.
/// Used to prove `setup` still runs `compute_full` for synchronous Global handles
/// while skipping `AsyncComputationEngine` Global handles on the same `Controller`.
priv struct LegacySyncGlobalCountHandle {
  comp_id : String
  dict_name : String
  source_entity : String
  mut init_calls : Int32
}

///|
fn LegacySyncGlobalCountHandle::new(
  comp_id : String,
  dict_name : String,
  source_entity : String,
) -> LegacySyncGlobalCountHandle {
  { comp_id, dict_name, source_entity, init_calls: 0, }
}

///|
impl @runtime.ComputationHandle for LegacySyncGlobalCountHandle with fn id(self) {
  self.comp_id
}

///|
impl @runtime.ComputationHandle for LegacySyncGlobalCountHandle with fn target(
  self,
) {
  @runtime.ComputationTarget::Global(self.dict_name)
}

///|
impl @runtime.ComputationHandle for LegacySyncGlobalCountHandle with fn kind(
  _self,
) {
  @runtime.ComputationKind::DataBased
}

///|
impl @runtime.ComputationHandle for LegacySyncGlobalCountHandle with fn data_dep_sources(
  self,
) {
  [self.source_entity]
}

///|
impl @runtime.ComputationHandle for LegacySyncGlobalCountHandle with fn event_dep_sources(
  _self,
) {
  []
}

///|
impl @runtime.ComputationHandle for LegacySyncGlobalCountHandle with fn plan_incremental(
  _self,
  event,
) {
  if event.kind == @core.MutationEventKind::Update {
    @runtime.IncrementalPlan::Skip("count unchanged on update")
  } else {
    @runtime.IncrementalPlan::FullRecompute("record create/delete")
  }
}

///|
impl @runtime.ComputationHandle for LegacySyncGlobalCountHandle with fn resolve_target_ids(
  _self,
  _ctx,
  _event,
) {
  []
}

///|
impl @runtime.ComputationHandle for LegacySyncGlobalCountHandle with fn compute_full(
  self,
  ctx,
  _host_id,
) {
  self.init_calls = self.init_calls + 1
  let rows = ctx.find_records(self.source_entity)
  @runtime.ComputationOutput::Value(
    @driver.SqlValue::Int(rows.length().to_int64()),
  )
}

///|
impl @runtime.ComputationHandle for LegacySyncGlobalCountHandle with fn compute_incremental(
  self,
  ctx,
  _event,
  _host_id,
  _last_value,
) {
  let rows = ctx.find_records(self.source_entity)
  @runtime.ComputationOutput::Value(
    @driver.SqlValue::Int(rows.length().to_int64()),
  )
}

///|
impl @runtime.ComputationHandle for LegacySyncGlobalCountHandle with fn apply_event(
  _self,
  _ctx,
  _event,
  _host_id,
  _current_value,
) {
  @runtime.ComputationOutput::Skip
}

///|
/// Legacy synchronous `Property` `ComputationHandle` that mirrors `source_prop`
/// with a prefix into `target_prop`.
priv struct LegacySyncPropMirrorHandle {
  comp_id : String
  entity_name : String
  source_prop : String
  target_prop : String
  prefix : String
}

///|
impl @runtime.ComputationHandle for LegacySyncPropMirrorHandle with fn id(self) {
  self.comp_id
}

///|
impl @runtime.ComputationHandle for LegacySyncPropMirrorHandle with fn target(
  self,
) {
  @runtime.ComputationTarget::Property(
    entity=self.entity_name,
    property=self.target_prop,
  )
}

///|
impl @runtime.ComputationHandle for LegacySyncPropMirrorHandle with fn kind(
  _self,
) {
  @runtime.ComputationKind::DataBased
}

///|
impl @runtime.ComputationHandle for LegacySyncPropMirrorHandle with fn data_dep_sources(
  self,
) {
  [self.entity_name, self.entity_name + "." + self.source_prop]
}

///|
impl @runtime.ComputationHandle for LegacySyncPropMirrorHandle with fn event_dep_sources(
  _self,
) {
  []
}

///|
impl @runtime.ComputationHandle for LegacySyncPropMirrorHandle with fn plan_incremental(
  self,
  event,
) {
  if event.kind == @core.MutationEventKind::Delete {
    return @runtime.IncrementalPlan::Skip("deleted")
  }
  if event.kind == @core.MutationEventKind::Update &&
    !event.changed_keys.contains(self.source_prop) {
    return @runtime.IncrementalPlan::Skip("source prop unchanged")
  }
  @runtime.IncrementalPlan::FullRecompute("mirror recompute")
}

///|
impl @runtime.ComputationHandle for LegacySyncPropMirrorHandle with fn resolve_target_ids(
  self,
  _ctx,
  event,
) {
  if event.record_name == self.entity_name && event.record_id.length() > 0 {
    [event.record_id]
  } else {
    []
  }
}

///|
async fn compute_legacy_mirror(
  h : LegacySyncPropMirrorHandle,
  ctx : @runtime.ComputationContext,
  host_id : String?,
) -> @runtime.ComputationOutput raise @runtime.RuntimeError {
  match host_id {
    None => @runtime.ComputationOutput::Skip
    Some(rid) =>
      match
        ctx.find_one(
          h.entity_name,
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
        ) {
        Some(row) =>
          match row.get(h.source_prop) {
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

///|
impl @runtime.ComputationHandle for LegacySyncPropMirrorHandle with fn compute_full(
  self,
  ctx,
  host_id,
) {
  compute_legacy_mirror(self, ctx, host_id)
}

///|
impl @runtime.ComputationHandle for LegacySyncPropMirrorHandle with fn compute_incremental(
  self,
  ctx,
  _event,
  host_id,
  _last_value,
) {
  compute_legacy_mirror(self, ctx, host_id)
}

///|
impl @runtime.ComputationHandle for LegacySyncPropMirrorHandle with fn apply_event(
  _self,
  _ctx,
  _event,
  _host_id,
  _current_value,
) {
  @runtime.ComputationOutput::Skip
}

///|
fn build_hygiene_coexistence_schema() -> @core.Schema raise {
  let item = @core.Entity::new("CompatItem", properties=[
    @core.Property::string("title", nullable=false),
    @core.Property::string("mode", nullable=false),
    @core.Property::string("unrelated_note", nullable=true),
    @core.Property::string(
      "sync_note_mirror",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::Custom({
          name: "legacy_note_mirror",
          data_deps: [],
          event_deps: [],
          attribute_query: [],
          use_last_value: false,
          config: None,
          async_config: None,
        }),
      ),
    ),
    @core.Property::string(
      "async_enriched",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::Custom({
          name: "compat_async_prop",
          data_deps: [],
          event_deps: [],
          attribute_query: [],
          use_last_value: false,
          config: None,
          async_config: Some(@core.AsyncConfig::new()),
        }),
      ),
    ),
    @core.Property::string(
      "downstream_badge",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::Custom({
          name: "legacy_downstream_badge",
          data_deps: [],
          event_deps: [],
          attribute_query: [],
          use_last_value: false,
          config: None,
          async_config: None,
        }),
      ),
    ),
  ])
  let sync_count_dict = @core.RealDictionary::new(
    "sync_item_count",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Custom({
        name: "legacy_global_count",
        data_deps: [
          @core.DataDepSpec::new(
            "compatitem",
            RecordDep(
              record_name="CompatItem",
              attribute_query=[],
              match_exp=None,
            ),
          ),
        ],
        event_deps: [],
        attribute_query: [],
        use_last_value: false,
        config: None,
        async_config: None,
      }),
    ),
  )
  let async_global_dict = @core.RealDictionary::new(
    "async_global_digest",
    @core.ScalarType::String,
    computation=Some(
      @core.ComputationSpec::Custom({
        name: "compat_async_global",
        data_deps: [
          @core.DataDepSpec::new(
            "compatitem",
            RecordDep(
              record_name="CompatItem",
              attribute_query=[],
              match_exp=None,
            ),
          ),
        ],
        event_deps: [],
        attribute_query: [],
        use_last_value: false,
        config: None,
        async_config: Some(@core.AsyncConfig::new()),
      }),
    ),
  )
  let create_ix = @core.Interaction::new(
    name="createCompatItem",
    action=@core.Action::new("createCompatItem"),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "title",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
          required=true,
        ),
        @core.PayloadItem::new(
          "mode",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
          required=true,
        ),
      ]),
    ),
  )
  @core.Schema::new(
    entities=[item],
    dictionaries=[sync_count_dict, async_global_dict],
    interactions=[create_ix],
  )
}

///|
async fn run_c3_z3_pure_legacy_sync_contract(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  // 1. Pure synchronous Controller + Scheduler + RuntimeHook + SideEffect + BT
  //    with ZERO AsyncComputationEngine attached.
  let note_entity = @core.Entity::new("LegacyNote", properties=[
    @core.Property::string("body", nullable=false),
    @core.Property::string(
      "mirrored",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::Custom({
          name: "legacy_mirror",
          data_deps: [],
          event_deps: [],
          attribute_query: [],
          use_last_value: false,
          config: None,
          async_config: None,
        }),
      ),
    ),
  ])
  let count_dict = @core.RealDictionary::new(
    "legacy_note_count",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Custom({
        name: "legacy_count",
        data_deps: [
          @core.DataDepSpec::new(
            "legacynote",
            RecordDep(
              record_name="LegacyNote",
              attribute_query=[],
              match_exp=None,
            ),
          ),
        ],
        event_deps: [],
        attribute_query: [],
        use_last_value: false,
        config: None,
        async_config: None,
      }),
    ),
  )
  let create_ix = @core.Interaction::new(
    name="addLegacyNote",
    action=@core.Action::new("addLegacyNote"),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "body",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
          required=true,
        ),
      ]),
    ),
  )
  let schema = @core.Schema::new(
    entities=[note_entity],
    dictionaries=[count_dict],
    interactions=[create_ix],
  )
  let controller = @runtime.Controller::new(schema, driver)
  let hook = CompatAuditRuntimeHook::new()
  let count_handle = LegacySyncGlobalCountHandle::new(
    "legacy:count", "legacy_note_count", "LegacyNote",
  )
  let mirror_handle : LegacySyncPropMirrorHandle = {
    comp_id: "legacy:mirror",
    entity_name: "LegacyNote",
    source_prop: "body",
    target_prop: "mirrored",
    prefix: "sync:",
  }
  controller.register_hook(hook)
  controller.register_computation(@kernel.Cap::mint(), count_handle)
  controller.register_computation(@kernel.Cap::mint(), mirror_handle)

  let side_effect_hits : Ref[Int32] = Ref(0)
  controller.register_record_mutation_side_effect(
    @core.RecordMutationSideEffect::new(
      name="on_legacy_note_created",
      record_name="LegacyNote",
      handler_name="on_legacy_note_created_handler",
      mutation_types=[@core.MutationEventKind::Create],
    ),
    fn(_sctx, _ev) {
      side_effect_hits.val = side_effect_hits.val + 1
      Some(Json::string("ok"))
    },
  )
  controller.register_action("addLegacyNote", async fn(wctx, ictx) {
    let fields : Map[String, @driver.SqlValue] = Map([])
    fields.set("body", ictx.payload.get("body").unwrap())
    let _ = wctx.create_fact("LegacyNote", fields)
  })

  controller.setup()
  assert_eq(hook.setup_calls, 1)
  assert_eq(count_handle.init_calls, 1)
  assert_eq(
    controller.get_global_value("legacy_note_count"),
    Some(@driver.SqlValue::Int(0L)),
  )

  let res = controller.dispatch(
    "addLegacyNote",
    @runtime.InteractionContext::new(
      payload=Map([("body", @driver.SqlValue::Text("hello"))]),
    ),
  )
  assert_eq(res.error, None)
  assert_eq(side_effect_hits.val, 1)
  assert_eq(
    controller.get_global_value("legacy_note_count"),
    Some(@driver.SqlValue::Int(1L)),
  )
  let notes = controller.find_records("LegacyNote")
  assert_eq(notes.length(), 1)
  assert_eq(
    notes[0].get("mirrored"),
    Some(@driver.SqlValue::Text("sync:hello")),
  )

  // Verify legacy Scheduler::initialize_all and Scheduler::propagate direct APIs remain unbroken.
  let direct_sched = @runtime.Scheduler::new(@kernel.Cap::mint(), [
    count_handle, mirror_handle,
  ])
  let created_direct_id = @driver.with_transaction(
    @kernel.Cap::mint(),
    driver,
    isolation=@driver.IsolationLevel::ReadCommitted,
    async fn(tx) {
      direct_sched.initialize_all(
        @kernel.Cap::mint(),
        controller.storage(@kernel.Cap::mint()),
        tx,
        100L,
        [],
      )
      let emitted : Array[@storage.RecordMutationEvent] = []
      let created_direct = controller
        .storage(@kernel.Cap::mint())
        .create_in_tx(
          @kernel.Cap::mint(),
          tx,
          "LegacyNote",
          Map([("body", @driver.SqlValue::Text("direct"))]),
          emitted,
        )
      direct_sched.propagate(
        @kernel.Cap::mint(),
        controller.storage(@kernel.Cap::mint()),
        tx,
        100L,
        emitted,
        [],
      )
      created_direct.id().unwrap()
    },
  )
  assert_eq(
    controller
    .find_one(
      "LegacyNote",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(created_direct_id)),
    )
    .unwrap()
    .get("mirrored"),
    Some(@driver.SqlValue::Text("sync:direct")),
  )
  assert_eq(
    controller.get_global_value("legacy_note_count"),
    Some(@driver.SqlValue::Int(2L)),
  )

  // Verify run_in_business_transaction still operates cleanly without async hooks.
  let bt_res = controller.run_in_business_transaction(
    @runtime.BusinessTransactionOptions::new(name="legacy_bt"),
    async fn(bt) {
      let _ = bt.dispatch(
        "addLegacyNote",
        @runtime.InteractionContext::new(
          payload=Map([("body", @driver.SqlValue::Text("bt_note"))]),
        ),
      )
      42
    },
  )
  assert_eq(bt_res.value, 42)
  assert_eq(
    controller.get_global_value("legacy_note_count"),
    Some(@driver.SqlValue::Int(3L)),
  )
}

///|
async fn run_c3_z3_coexistence_contract(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let schema = build_hygiene_coexistence_schema()
  let controller = @runtime.Controller::new(schema, driver)
  let hook = CompatAuditRuntimeHook::new()
  let sync_count = LegacySyncGlobalCountHandle::new(
    "sync:item_count", "sync_item_count", "CompatItem",
  )
  let sync_note_mirror : LegacySyncPropMirrorHandle = {
    comp_id: "sync:note_mirror",
    entity_name: "CompatItem",
    source_prop: "unrelated_note",
    target_prop: "sync_note_mirror",
    prefix: "note:",
  }
  let downstream_badge : LegacySyncPropMirrorHandle = {
    comp_id: "sync:downstream_badge",
    entity_name: "CompatItem",
    source_prop: "async_enriched",
    target_prop: "downstream_badge",
    prefix: "badge[",
  }

  let engine = @async_computations.AsyncComputationEngine::new()
  let async_prop = @async_computations.AsyncComputationDef::new(
    "async:CompatItem.async_enriched",
    @runtime.ComputationTarget::Property(
      entity="CompatItem",
      property="async_enriched",
    ),
    data_dep_sources=["CompatItem", "CompatItem.title", "CompatItem.mode"],
    watched_properties=Map([("CompatItem", ["title", "mode"])]),
    compute=async fn(ctx, host_id) {
      let rid = host_id.unwrap()
      match
        ctx.find_one(
          "CompatItem",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
        ) {
        None => @async_computations.AsyncComputeOutcome::Skip
        Some(row) => {
          let title = match row.get("title") {
            Some(@driver.SqlValue::Text(s)) => s
            _ => ""
          }
          let mode = match row.get("mode") {
            Some(@driver.SqlValue::Text(s)) => s
            _ => "skip"
          }
          if mode == "async" {
            @async_computations.AsyncComputeOutcome::Async(
              args=Json::object(Map([("title", Json::string(title))])),
              freshness_key=None,
            )
          } else if mode == "sync" {
            @async_computations.AsyncComputeOutcome::SyncValue(
              @driver.SqlValue::Text("sync:" + title),
            )
          } else {
            @async_computations.AsyncComputeOutcome::Skip
          }
        }
      }
    },
    async_return=fn(_rctx, result, _args) {
      let s = match result {
        Some(String(v)) => v
        _ => ""
      }
      @async_computations.AsyncReturnApplyResult::Value(
        @driver.SqlValue::Text("enriched:" + s),
      )
    },
  )
  let async_global = @async_computations.AsyncComputationDef::new(
    "async:global.digest",
    @runtime.ComputationTarget::Global("async_global_digest"),
    data_dep_sources=["CompatItem", "CompatItem.title"],
    watched_properties=Map([("CompatItem", ["title"])]),
    compute=async fn(ctx, _host_id) {
      let rows = ctx.find_records("CompatItem")
      @async_computations.AsyncComputeOutcome::Async(
        args=Json::object(
          Map([("count", Json::number(rows.length().to_double()))]),
        ),
        freshness_key=None,
      )
    },
    async_return=fn(_rctx, result, _args) {
      let s = match result {
        Some(String(v)) => v
        _ => ""
      }
      @async_computations.AsyncReturnApplyResult::Value(
        @driver.SqlValue::Text("digest:" + s),
      )
    },
  )

  engine.register(async_prop)
  engine.register(async_global)

  // Register legacy hook & sync handles alongside AsyncComputationEngine
  controller.register_hook(hook)
  controller.register_computation(@kernel.Cap::mint(), sync_count)
  controller.register_computation(@kernel.Cap::mint(), sync_note_mirror)
  controller.register_computation(@kernel.Cap::mint(), downstream_badge)
  engine.attach(controller)

  controller.register_action("createCompatItem", async fn(wctx, ictx) {
    let fields : Map[String, @driver.SqlValue] = Map([])
    fields.set("title", ictx.payload.get("title").unwrap())
    fields.set("mode", ictx.payload.get("mode").unwrap())
    let _ = wctx.create_fact("CompatItem", fields)
  })

  // Setup: sync Global MUST initialize to 0; async Global MUST skip blind initial compute.
  controller.setup()
  assert_eq(hook.setup_calls, 1)
  assert_eq(sync_count.init_calls, 1)
  assert_eq(
    controller.get_global_value("sync_item_count"),
    Some(@driver.SqlValue::Int(0L)),
  )
  assert_eq(controller.get_global_value("async_global_digest"), None)
  assert_eq(engine.list_tasks(driver, "async:global.digest").length(), 0)
  assert_eq(
    engine.list_tasks(driver, "async:CompatItem.async_enriched").length(),
    0,
  )

  // Dispatch creating an async item: both legacy RuntimeHook::on_async_scheduled
  // AND AsyncComputationEngine::on_async_scheduled must fire.
  let disp = controller.dispatch(
    "createCompatItem",
    @runtime.InteractionContext::new(
      payload=Map([
        ("title", @driver.SqlValue::Text("alpha")),
        ("mode", @driver.SqlValue::Text("async")),
      ]),
    ),
  )
  assert_eq(disp.error, None)
  assert_eq(
    controller.get_global_value("sync_item_count"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(hook.async_scheduled_calls, 2)
  // Under the ids the schema declares, not the engine's names for them.
  assert_true(
    hook.async_scheduled_comp_ids.contains("CompatItem.async_enriched"),
  )
  assert_true(
    hook.async_scheduled_comp_ids.contains("global:async_global_digest"),
  )

  let prop_tasks = engine.list_tasks(driver, "async:CompatItem.async_enriched")
  let glob_tasks = engine.list_tasks(driver, "async:global.digest")
  assert_eq(prop_tasks.length(), 1)
  assert_eq(glob_tasks.length(), 1)

  // Updating unrelated_note triggers legacy sync_note_mirror WITHOUT invalidating
  // or duplicating the pending async task!
  let item_id = controller.find_records("CompatItem")[0].id().unwrap()
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "CompatItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(item_id)),
      Map([("unrelated_note", @driver.SqlValue::Text("memo1"))]),
    )
  let after_note = controller
    .find_one(
      "CompatItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(item_id)),
    )
    .unwrap()
  assert_eq(
    after_note.get("sync_note_mirror"),
    Some(@driver.SqlValue::Text("note:memo1")),
  )
  assert_eq(
    engine.list_tasks(driver, "async:CompatItem.async_enriched").length(),
    1,
  )
  assert_eq(engine.list_tasks(driver, "async:global.digest").length(), 1)

  // Complete & deliver the property async task -> propagates into legacy downstream_badge,
  // invokes RuntimeHook::before_commit and RuntimeHook::after_commit.
  let bc_before = hook.before_commit_calls
  let ac_before = hook.after_commit_calls
  assert_eq(
    engine.complete_task_as_worker(
      driver,
      "async:CompatItem.async_enriched",
      prop_tasks[0].id,
      Json::string("v1"),
    ),
    1L,
  )
  let out_prop = engine.handle_async_return(
    controller,
    "async:CompatItem.async_enriched",
    prop_tasks[0].id,
  )
  assert_eq(
    out_prop,
    @async_computations.AsyncReturnOutcome::Applied(post_commit_failures=[]),
  )
  assert_true(hook.before_commit_calls > bc_before)
  assert_true(hook.after_commit_calls > ac_before)

  let delivered = controller
    .find_one(
      "CompatItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(item_id)),
    )
    .unwrap()
  assert_eq(
    delivered.get("async_enriched"),
    Some(@driver.SqlValue::Text("enriched:v1")),
  )
  assert_eq(
    delivered.get("downstream_badge"),
    Some(@driver.SqlValue::Text("badge[enriched:v1")),
  )
  assert_eq(
    delivered.get("sync_note_mirror"),
    Some(@driver.SqlValue::Text("note:memo1")),
  )
}

///|
fn build_minimal_isolated_pair(
  driver : &@driver.DatabaseDriver,
  tag : String,
) -> (@runtime.Controller, @async_computations.AsyncComputationEngine) raise {
  let ent = @core.Entity::new("IsoDoc", properties=[
    @core.Property::string("val", nullable=false),
    @core.Property::string(
      "out",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::Custom({
          name: "iso_prop",
          data_deps: [],
          event_deps: [],
          attribute_query: [],
          use_last_value: false,
          config: None,
          async_config: Some(@core.AsyncConfig::new()),
        }),
      ),
    ),
  ])
  let schema = @core.Schema::new(entities=[ent])
  let controller = @runtime.Controller::new(schema, driver)
  let engine = @async_computations.AsyncComputationEngine::new()
  // Both instances intentionally share the EXACT SAME computation ID and table name
  // to prove zero global static registry / cross-instance interference.
  engine.register(
    @async_computations.AsyncComputationDef::new(
      "shared:IsoDoc.out",
      @runtime.ComputationTarget::Property(entity="IsoDoc", property="out"),
      data_dep_sources=["IsoDoc", "IsoDoc.val"],
      watched_properties=Map([("IsoDoc", ["val"])]),
      compute=async fn(ctx, host_id) {
        let rid = host_id.unwrap()
        match
          ctx.find_one(
            "IsoDoc",
            @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
          ) {
          Some(r) => {
            let v = match r.get("val") {
              Some(@driver.SqlValue::Text(s)) => s
              _ => ""
            }
            @async_computations.AsyncComputeOutcome::Async(
              args=Json::object(
                Map([("tag", Json::string(tag)), ("val", Json::string(v))]),
              ),
              freshness_key=None,
            )
          }
          None => @async_computations.AsyncComputeOutcome::Skip
        }
      },
      async_return=fn(_rctx, result, _args) {
        let s = match result {
          Some(String(v)) => v
          _ => ""
        }
        @async_computations.AsyncReturnApplyResult::Value(
          @driver.SqlValue::Text(tag + ":" + s),
        )
      },
    ),
  )
  engine.attach(controller)
  (controller, engine)
}

///|
async fn run_c3_z3_multi_instance_isolation_and_guards(
  drv_a : &@driver.DatabaseDriver,
  drv_b : &@driver.DatabaseDriver,
) -> Unit {
  let (ctrl_a, eng_a) = build_minimal_isolated_pair(drv_a, "instA")
  let (ctrl_b, eng_b) = build_minimal_isolated_pair(drv_b, "instB")
  ctrl_a.setup()
  ctrl_b.setup()

  assert_eq(eng_a.registered_computation_ids(), ["shared:IsoDoc.out"])
  assert_eq(eng_b.registered_computation_ids(), ["shared:IsoDoc.out"])
  assert_eq(
    eng_a.task_table_name("shared:IsoDoc.out"),
    eng_b.task_table_name("shared:IsoDoc.out"),
  )

  // Interleave writes, worker completions, deliveries, and cleanup across A and B.
  let doc_a = ctrl_a
    .test_writer(@test_support.TestCap::mint())
    .create_fact("IsoDoc", Map([("val", @driver.SqlValue::Text("only_a"))]))
  let doc_b = ctrl_b
    .test_writer(@test_support.TestCap::mint())
    .create_fact("IsoDoc", Map([("val", @driver.SqlValue::Text("only_b"))]))
  let tasks_a = eng_a.list_tasks(drv_a, "shared:IsoDoc.out")
  let tasks_b = eng_b.list_tasks(drv_b, "shared:IsoDoc.out")
  assert_eq(tasks_a.length(), 1)
  assert_eq(tasks_b.length(), 1)

  assert_eq(
    eng_a.complete_task_as_worker(
      drv_a,
      "shared:IsoDoc.out",
      tasks_a[0].id,
      Json::string("payloadA"),
    ),
    1L,
  )
  // Instance B's task must still be Pending!
  assert_eq(
    eng_b.find_task(drv_b, "shared:IsoDoc.out", tasks_b[0].id).unwrap().status,
    @async_computations.AsyncTaskStatus::Pending,
  )

  assert_eq(
    eng_a.handle_async_return(ctrl_a, "shared:IsoDoc.out", tasks_a[0].id),
    @async_computations.AsyncReturnOutcome::Applied(post_commit_failures=[]),
  )
  assert_eq(
    ctrl_a
    .find_one(
      "IsoDoc",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(doc_a.id().unwrap())),
    )
    .unwrap()
    .get("out"),
    Some(@driver.SqlValue::Text("instA:payloadA")),
  )
  assert_eq(
    ctrl_b
    .find_one(
      "IsoDoc",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(doc_b.id().unwrap())),
    )
    .unwrap()
    .get("out"),
    Some(@driver.SqlValue::Null),
  )

  // Cleanup on Instance A removes A's applied task without touching Instance B's pending task.
  let rep_a = eng_a.cleanup_async_tasks(ctrl_a)
  assert_eq(rep_a.length(), 1)
  assert_eq(rep_a[0].removed, 1L)
  assert_eq(eng_a.list_tasks(drv_a, "shared:IsoDoc.out").length(), 0)
  assert_eq(eng_b.list_tasks(drv_b, "shared:IsoDoc.out").length(), 1)

  // Complete & deliver Instance B independently.
  assert_eq(
    eng_b.complete_task_as_worker(
      drv_b,
      "shared:IsoDoc.out",
      tasks_b[0].id,
      Json::string("payloadB"),
    ),
    1L,
  )
  assert_eq(
    eng_b.handle_async_return(ctrl_b, "shared:IsoDoc.out", tasks_b[0].id),
    @async_computations.AsyncReturnOutcome::Applied(post_commit_failures=[]),
  )
  assert_eq(
    ctrl_b
    .find_one(
      "IsoDoc",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(doc_b.id().unwrap())),
    )
    .unwrap()
    .get("out"),
    Some(@driver.SqlValue::Text("instB:payloadB")),
  )

  // Verify registration & lookup error guards on a fresh engine instance.
  let guard_eng = @async_computations.AsyncComputationEngine::new()
  let mut empty_id_rejected = false
  guard_eng.register(
    @async_computations.AsyncComputationDef::new(
      "",
      @runtime.ComputationTarget::Global("g1"),
      compute=fn(_ctx, _hid) { @async_computations.AsyncComputeOutcome::Skip },
      async_return=fn(_rctx, _res, _args) {
        @async_computations.AsyncReturnApplyResult::NoOp
      },
    ),
  ) catch {
    @async_computations.AsyncError::InvalidConfiguration(_) =>
      empty_id_rejected = true
    other => {
      let g : Error = other
      fail("expected InvalidConfiguration for empty id, got: " + g.to_string())
    }
  }
  assert_true(empty_id_rejected)

  guard_eng.register(
    @async_computations.AsyncComputationDef::new(
      "dup_id",
      @runtime.ComputationTarget::Global("g1"),
      config=@core.AsyncConfig::new(task_record_name="_CustomSharedTbl"),
      compute=fn(_ctx, _hid) { @async_computations.AsyncComputeOutcome::Skip },
      async_return=fn(_rctx, _res, _args) {
        @async_computations.AsyncReturnApplyResult::NoOp
      },
    ),
  )

  let mut dup_id_rejected = false
  guard_eng.register(
    @async_computations.AsyncComputationDef::new(
      "dup_id",
      @runtime.ComputationTarget::Global("g2"),
      compute=fn(_ctx, _hid) { @async_computations.AsyncComputeOutcome::Skip },
      async_return=fn(_rctx, _res, _args) {
        @async_computations.AsyncReturnApplyResult::NoOp
      },
    ),
  ) catch {
    @async_computations.AsyncError::DuplicateComputation(id) => {
      assert_eq(id, "dup_id")
      dup_id_rejected = true
    }
    other => {
      let g : Error = other
      fail("expected DuplicateComputation, got: " + g.to_string())
    }
  }
  assert_true(dup_id_rejected)

  let mut dup_tbl_rejected = false
  guard_eng.register(
    @async_computations.AsyncComputationDef::new(
      "other_id",
      @runtime.ComputationTarget::Global("g3"),
      config=@core.AsyncConfig::new(task_record_name="_CustomSharedTbl"),
      compute=fn(_ctx, _hid) { @async_computations.AsyncComputeOutcome::Skip },
      async_return=fn(_rctx, _res, _args) {
        @async_computations.AsyncReturnApplyResult::NoOp
      },
    ),
  ) catch {
    @async_computations.AsyncError::InvalidConfiguration(_) =>
      dup_tbl_rejected = true
    other => {
      let g : Error = other
      fail(
        "expected InvalidConfiguration for duplicate table, got: " +
        g.to_string(),
      )
    }
  }
  assert_true(dup_tbl_rejected)

  let mut unknown_rejected = false
  try {
    let _ = guard_eng.task_table_name("does_not_exist")
  } catch {
    @async_computations.AsyncError::UnknownComputation(id) => {
      assert_eq(id, "does_not_exist")
      unknown_rejected = true
    }
    other => {
      let g : Error = other
      fail("expected UnknownComputation, got: " + g.to_string())
    }
  }
  assert_true(unknown_rejected)
}

///|
async test "parallel worktree hygiene & runtime backward compatibility (legacy RuntimeHook/ComputationHandle/Scheduler contracts unbroken, sync+async coexistence, multi-instance engine isolation) on SQLite & real PostgreSQL" {
  // 1. SQLite: legacy pure-sync contract, sync+async coexistence, and multi-instance isolation
  let s1 = @driver.SqliteDriver::open_memory()
  run_c3_z3_pure_legacy_sync_contract(s1)
  @driver.DatabaseDriver::close(s1)

  let s2 = @driver.SqliteDriver::open_memory()
  run_c3_z3_coexistence_contract(s2)
  @driver.DatabaseDriver::close(s2)

  let s3a = @driver.SqliteDriver::open_memory()
  let s3b = @driver.SqliteDriver::open_memory()
  run_c3_z3_multi_instance_isolation_and_guards(s3a, s3b)
  @driver.DatabaseDriver::close(s3a)
  @driver.DatabaseDriver::close(s3b)

  // 2. Real PostgreSQL (127.0.0.1:55439): legacy pure-sync, coexistence, and multi-instance isolation
  @driver.with_isolated_pg_db("q06_c3_z3_legacy", max_connections=4, async fn(
    pg,
  ) {
    let drv : &@driver.DatabaseDriver = pg
    run_c3_z3_pure_legacy_sync_contract(drv)
    assert_eq(pg.active_tx_count(), 0)
    assert_eq(pg.in_flight_count(), 0)
  })

  @driver.with_isolated_pg_db("q06_c3_z3_coexist", max_connections=4, async fn(
    pg,
  ) {
    let drv : &@driver.DatabaseDriver = pg
    run_c3_z3_coexistence_contract(drv)
    assert_eq(pg.active_tx_count(), 0)
    assert_eq(pg.in_flight_count(), 0)
  })

  @driver.with_isolated_pg_db("q06_c3_z3_iso_a", max_connections=4, async fn(
    pg_a,
  ) {
    @driver.with_isolated_pg_db("q06_c3_z3_iso_b", max_connections=4, async fn(
      pg_b,
    ) {
      let da : &@driver.DatabaseDriver = pg_a
      let db : &@driver.DatabaseDriver = pg_b
      run_c3_z3_multi_instance_isolation_and_guards(da, db)
      assert_eq(pg_b.active_tx_count(), 0)
      assert_eq(pg_b.in_flight_count(), 0)
    })
    assert_eq(pg_a.active_tx_count(), 0)
    assert_eq(pg_a.in_flight_count(), 0)
  })
}
