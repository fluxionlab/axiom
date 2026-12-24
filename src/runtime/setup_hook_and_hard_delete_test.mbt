///|
priv struct RecordingSetupHook {
  action : @runtime.SetupAction
  before_modes : Array[@runtime.SetupMode]
  after_modes : Array[@runtime.SetupMode]
}

///|
impl @runtime.SetupAcceptanceHook for RecordingSetupHook with fn before_setup(
  self,
  _schema,
  _storage,
  _driver,
  mode,
) {
  self.before_modes.push(mode)
  self.action
}

///|
impl @runtime.SetupAcceptanceHook for RecordingSetupHook with fn after_setup(
  self,
  _schema,
  _storage,
  _driver,
  mode,
) {
  self.after_modes.push(mode)
}

///|
priv struct GlobalCountHandle {
  comp_id : String
  global_key : String
  record_name : String
  is_relation : Bool
}

///|
impl @runtime.ComputationHandle for GlobalCountHandle with fn id(self) {
  self.comp_id
}

///|
impl @runtime.ComputationHandle for GlobalCountHandle with fn target(self) {
  @runtime.ComputationTarget::Global(self.global_key)
}

///|
impl @runtime.ComputationHandle for GlobalCountHandle with fn kind(_self) {
  @runtime.ComputationKind::DataBased
}

///|
impl @runtime.ComputationHandle for GlobalCountHandle with fn data_dep_sources(
  self,
) {
  [self.record_name]
}

///|
impl @runtime.ComputationHandle for GlobalCountHandle with fn event_dep_sources(
  _self,
) {
  []
}

///|
impl @runtime.ComputationHandle for GlobalCountHandle with fn plan_incremental(
  self,
  ev,
) {
  if ev.record_name == self.record_name {
    @runtime.IncrementalPlan::FullRecompute("count_recompute")
  } else {
    @runtime.IncrementalPlan::Skip("unrelated")
  }
}

///|
impl @runtime.ComputationHandle for GlobalCountHandle with fn resolve_target_ids(
  _self,
  _ctx,
  _ev,
) {
  []
}

///|
impl @runtime.ComputationHandle for GlobalCountHandle with fn compute_full(
  self,
  ctx,
  _host_id,
) {
  let rows = if self.is_relation {
    ctx.find_relations(self.record_name)
  } else {
    ctx.find_records(self.record_name)
  }
  @runtime.ComputationOutput::Value(
    @driver.SqlValue::Int(rows.length().to_int64()),
  )
}

///|
impl @runtime.ComputationHandle for GlobalCountHandle with fn compute_incremental(
  self,
  ctx,
  _ev,
  host_id,
  _last_val,
) {
  @runtime.ComputationHandle::compute_full(self, ctx, host_id)
}

///|
impl @runtime.ComputationHandle for GlobalCountHandle with fn apply_event(
  _self,
  _ctx,
  _ev,
  _host_id,
  _last_val,
) {
  @runtime.ComputationOutput::Skip
}

///|
priv struct FlagHardDeleteHandle {
  comp_id : String
  host_name : String
  flag_prop : String
  is_relation : Bool
}

///|
impl @runtime.ComputationHandle for FlagHardDeleteHandle with fn id(self) {
  self.comp_id
}

///|
impl @runtime.ComputationHandle for FlagHardDeleteHandle with fn target(self) {
  @runtime.ComputationTarget::Property(
    entity=self.host_name,
    property=@core.hard_deletion_property_name,
  )
}

///|
impl @runtime.ComputationHandle for FlagHardDeleteHandle with fn kind(_self) {
  @runtime.ComputationKind::DataBased
}

///|
impl @runtime.ComputationHandle for FlagHardDeleteHandle with fn data_dep_sources(
  self,
) {
  [self.host_name, self.host_name + "." + self.flag_prop]
}

///|
impl @runtime.ComputationHandle for FlagHardDeleteHandle with fn event_dep_sources(
  _self,
) {
  []
}

///|
impl @runtime.ComputationHandle for FlagHardDeleteHandle with fn plan_incremental(
  self,
  ev,
) {
  if ev.record_name == self.host_name &&
    ev.kind != @core.MutationEventKind::Delete {
    @runtime.IncrementalPlan::FullRecompute("eval_hard_delete")
  } else {
    @runtime.IncrementalPlan::Skip("skip")
  }
}

///|
impl @runtime.ComputationHandle for FlagHardDeleteHandle with fn resolve_target_ids(
  _self,
  _ctx,
  ev,
) {
  if ev.record_id.length() > 0 {
    [ev.record_id]
  } else {
    []
  }
}

///|
impl @runtime.ComputationHandle for FlagHardDeleteHandle with fn compute_full(
  self,
  ctx,
  host_id,
) {
  match host_id {
    None => @runtime.ComputationOutput::Skip
    Some(rid) => {
      let row = if self.is_relation {
        ctx.find_relation_by_id(self.host_name, rid)
      } else {
        ctx.find_one(
          self.host_name,
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
        )
      }
      match row {
        None => @runtime.ComputationOutput::Skip
        Some(rec) => {
          let should_delete = match rec.get(self.flag_prop) {
            Some(@driver.SqlValue::Bool(true)) => true
            Some(@driver.SqlValue::Int(n)) => n != 0L
            Some(@driver.SqlValue::Text("delete")) => true
            _ => false
          }
          @runtime.ComputationOutput::Value(
            @driver.SqlValue::Bool(should_delete),
          )
        }
      }
    }
  }
}

///|
impl @runtime.ComputationHandle for FlagHardDeleteHandle with fn compute_incremental(
  self,
  ctx,
  _ev,
  host_id,
  _last_val,
) {
  @runtime.ComputationHandle::compute_full(self, ctx, host_id)
}

///|
impl @runtime.ComputationHandle for FlagHardDeleteHandle with fn apply_event(
  _self,
  _ctx,
  _ev,
  _host_id,
  _last_val,
) {
  @runtime.ComputationOutput::Skip
}

///|
async test "SetupAcceptanceHook, SetupMode, and narrow migration accessors work backward-compatibly" {
  let driver = @driver.SqliteDriver::open_memory()
  let item = @core.Entity::new("Item", properties=[
    @core.Property::string("name", nullable=false),
  ])
  let dict = @core.RealDictionary::new("itemCount", @core.ScalarType::Int)
  let schema = @core.Schema::new(entities=[item], dictionaries=[dict])

  // 1. Proceed mode creates tables and runs initialization
  let ctrl1 = @runtime.Controller::new(schema, driver, @kernel.Cap::mint())
  let proceed_hook : RecordingSetupHook = {
    action: @runtime.SetupAction::Proceed,
    before_modes: [],
    after_modes: [],
  }
  ctrl1.register_setup_hook(proceed_hook)
  ctrl1.register_computation(
    @kernel.Cap::mint(),
    (
      {
        comp_id: "global:itemCount",
        global_key: "itemCount",
        record_name: "Item",
        is_relation: false,
      } : GlobalCountHandle),
  )
  ctrl1.setup_with_mode(@runtime.SetupMode::Install)
  assert_eq(proceed_hook.before_modes, [@runtime.SetupMode::Install])
  assert_eq(proceed_hook.after_modes, [@runtime.SetupMode::Install])
  assert_eq(
    ctrl1.driver(@kernel.Cap::mint()).dialect(),
    @driver.Dialect::Sqlite,
  )
  assert_eq(ctrl1.resolved_handles().length(), 1)
  assert_eq(
    ctrl1.get_global_value("itemCount"),
    Some(@driver.SqlValue::Int(0L)),
  )

  // Insert one row so we can verify SkipInit / Attach does not wipe or re-init
  let f1 : Map[String, @driver.SqlValue] = Map([])
  f1.set("name", @driver.SqlValue::Text("alpha"))
  let _ = ctrl1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Item", f1)
  assert_eq(
    ctrl1.get_global_value("itemCount"),
    Some(@driver.SqlValue::Int(1L)),
  )

  // 2. SkipInit mode attaches scheduler without re-running DDL or init
  let ctrl2 = @runtime.Controller::new(schema, driver, @kernel.Cap::mint())
  let skip_hook : RecordingSetupHook = {
    action: @runtime.SetupAction::SkipInit,
    before_modes: [],
    after_modes: [],
  }
  ctrl2.register_setup_hook(skip_hook)
  ctrl2.register_computation(
    @kernel.Cap::mint(),
    (
      {
        comp_id: "global:itemCount",
        global_key: "itemCount",
        record_name: "Item",
        is_relation: false,
      } : GlobalCountHandle),
  )
  ctrl2.setup_with_mode(@runtime.SetupMode::Attach)
  assert_eq(skip_hook.before_modes, [@runtime.SetupMode::Attach])
  assert_eq(skip_hook.after_modes, [@runtime.SetupMode::Attach])
  assert_eq(ctrl2.find_records("Item").length(), 1)

  // 3. Handled mode returns immediately before after_setup
  let ctrl3 = @runtime.Controller::new(schema, driver, @kernel.Cap::mint())
  let handled_hook : RecordingSetupHook = {
    action: @runtime.SetupAction::Handled,
    before_modes: [],
    after_modes: [],
  }
  ctrl3.register_setup_hook(handled_hook)
  ctrl3.setup()
  assert_eq(handled_hook.before_modes, [@runtime.SetupMode::Default])
  assert_eq(handled_hook.after_modes, [])

  // 4. reset_scheduler and initialize_scheduler_only
  ctrl2.reset_scheduler()
  ignore(ctrl2.initialize_scheduler_only())
  assert_eq(ctrl2.build_source_map().node_count(), 1)
  @driver.DatabaseDriver::close(driver)
}

///|
async test "_isDeleted_ hard-deletes entity, relation, reliance cascade, and propagates to filtered/merged views regardless of declaration order" {
  let driver = @driver.SqliteDriver::open_memory()

  // Deliberately declare summary/filtered/merged consumers BEFORE the host entity & relation
  // so Kahn's topological order MUST derive from _isDeleted_ edges rather than declaration order.
  let active_item_view = @core.Entity::filtered(
    "ActiveItem",
    base_entity="Item",
    match_exp=@core.BoolExp::atom(
      "status",
      @core.MatchOp::eq(Json::string("active")),
    ),
  )
  let merged_work = @core.Entity::merged(
    "WorkEntry",
    input_entities=["Item", "ExtraItem"],
    common_properties=[@core.Property::string("status")],
  )
  let extra_item = @core.Entity::new("ExtraItem", properties=[
    @core.Property::string("status"),
  ])
  let child_detail = @core.Entity::new("ChildDetail", properties=[
    @core.Property::string("label"),
  ])
  let item = @core.Entity::new("Item", properties=[
    @core.Property::string("status"),
    @core.Property::boolean(
      "removeFlag",
      default_value=Some(@core.DefaultValueSpec::literal(Json::boolean(false))),
    ),
    @core.Property::boolean(@core.hard_deletion_property_name),
  ])
  let tag = @core.Entity::new("Tag", properties=[
    @core.Property::string("label"),
  ])
  let item_detail_rel = @core.Relation::new(
    name=Some("ItemDetail"),
    source="Item",
    source_property="details",
    target="ChildDetail",
    target_property="ownerItem",
    cardinality=@core.Cardinality::OneToMany,
    is_target_reliance=true,
  )
  let item_tag_rel = @core.Relation::new(
    name=Some("ItemTag"),
    source="Item",
    source_property="tags",
    target="Tag",
    target_property="items",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::boolean("dropLink"),
      @core.Property::boolean(@core.hard_deletion_property_name),
    ],
  )
  let schema = @core.Schema::new(
    entities=[
      active_item_view, merged_work, extra_item, child_detail, item, tag,
    ],
    relations=[item_detail_rel, item_tag_rel],
    dictionaries=[
      @core.RealDictionary::new("activeItemCount", @core.ScalarType::Int),
      @core.RealDictionary::new("workEntryCount", @core.ScalarType::Int),
      @core.RealDictionary::new("childDetailCount", @core.ScalarType::Int),
      @core.RealDictionary::new("itemTagCount", @core.ScalarType::Int),
    ],
  )

  let ctrl = @runtime.Controller::new(schema, driver, @kernel.Cap::mint())
  // Register downstream consumers FIRST (worst-case reverse registration order)
  ctrl.register_computation(
    @kernel.Cap::mint(),
    (
      {
        comp_id: "global:activeItemCount",
        global_key: "activeItemCount",
        record_name: "ActiveItem",
        is_relation: false,
      } : GlobalCountHandle),
  )
  ctrl.register_computation(
    @kernel.Cap::mint(),
    (
      {
        comp_id: "global:workEntryCount",
        global_key: "workEntryCount",
        record_name: "WorkEntry",
        is_relation: false,
      } : GlobalCountHandle),
  )
  ctrl.register_computation(
    @kernel.Cap::mint(),
    (
      {
        comp_id: "global:childDetailCount",
        global_key: "childDetailCount",
        record_name: "ChildDetail",
        is_relation: false,
      } : GlobalCountHandle),
  )
  ctrl.register_computation(
    @kernel.Cap::mint(),
    (
      {
        comp_id: "global:itemTagCount",
        global_key: "itemTagCount",
        record_name: "ItemTag",
        is_relation: true,
      } : GlobalCountHandle),
  )
  // Register _isDeleted_ handles AFTER all downstream consumers
  ctrl.register_computation(
    @kernel.Cap::mint(),
    (
      {
        comp_id: "Item._isDeleted_",
        host_name: "Item",
        flag_prop: "removeFlag",
        is_relation: false,
      } : FlagHardDeleteHandle),
  )
  ctrl.register_computation(
    @kernel.Cap::mint(),
    (
      {
        comp_id: "ItemTag._isDeleted_",
        host_name: "ItemTag",
        flag_prop: "dropLink",
        is_relation: true,
      } : FlagHardDeleteHandle),
  )

  // Verify topological rank strictly places _isDeleted_ before all downstream view/cascade counts
  let smap = ctrl.build_source_map()
  let item_del_idx = smap.find_node("Item._isDeleted_").unwrap().node_id.index
  let active_cnt_idx = smap.find_node("global:activeItemCount").unwrap().node_id.index
  let work_cnt_idx = smap.find_node("global:workEntryCount").unwrap().node_id.index
  let detail_cnt_idx = smap.find_node("global:childDetailCount").unwrap().node_id.index
  let rel_del_idx = smap.find_node("ItemTag._isDeleted_").unwrap().node_id.index
  let rel_cnt_idx = smap.find_node("global:itemTagCount").unwrap().node_id.index
  assert_true(smap.topo_rank[item_del_idx] < smap.topo_rank[active_cnt_idx])
  assert_true(smap.topo_rank[item_del_idx] < smap.topo_rank[work_cnt_idx])
  assert_true(smap.topo_rank[item_del_idx] < smap.topo_rank[detail_cnt_idx])
  assert_true(smap.topo_rank[rel_del_idx] < smap.topo_rank[rel_cnt_idx])

  ctrl.setup()

  // Seed data: 2 Items, 1 ExtraItem, 2 ChildDetails (reliant on Item 1), 1 Tag linked to Item 2
  let i1_fields : Map[String, @driver.SqlValue] = Map([])
  i1_fields.set("status", @driver.SqlValue::Text("active"))
  i1_fields.set("removeFlag", @driver.SqlValue::Bool(false))
  let i1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Item", i1_fields)
  let i1_id = i1.id().unwrap()

  let i2_fields : Map[String, @driver.SqlValue] = Map([])
  i2_fields.set("status", @driver.SqlValue::Text("active"))
  i2_fields.set("removeFlag", @driver.SqlValue::Bool(false))
  let i2 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Item", i2_fields)
  let i2_id = i2.id().unwrap()

  let ex_fields : Map[String, @driver.SqlValue] = Map([])
  ex_fields.set("status", @driver.SqlValue::Text("active"))
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("ExtraItem", ex_fields)

  let d1_fields : Map[String, @driver.SqlValue] = Map([])
  d1_fields.set("label", @driver.SqlValue::Text("d1"))
  let d1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("ChildDetail", d1_fields)
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation("ItemDetail", i1_id, d1.id().unwrap())

  let tag_fields : Map[String, @driver.SqlValue] = Map([])
  tag_fields.set("label", @driver.SqlValue::Text("urgent"))
  let t1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Tag", tag_fields)
  let rel_props : Map[String, @driver.SqlValue] = Map([])
  rel_props.set("dropLink", @driver.SqlValue::Bool(false))
  let link = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation("ItemTag", i2_id, t1.id().unwrap(), properties=rel_props)
  let link_id = link.id().unwrap()

  assert_eq(
    ctrl.get_global_value("activeItemCount"),
    Some(@driver.SqlValue::Int(2L)),
  )
  assert_eq(
    ctrl.get_global_value("workEntryCount"),
    Some(@driver.SqlValue::Int(3L)),
  )
  assert_eq(
    ctrl.get_global_value("childDetailCount"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    ctrl.get_global_value("itemTagCount"),
    Some(@driver.SqlValue::Int(1L)),
  )

  // Trigger relation _isDeleted_ -> hard-deletes ItemTag link and updates itemTagCount to 0
  let drop_patch : Map[String, @driver.SqlValue] = Map([])
  drop_patch.set("dropLink", @driver.SqlValue::Bool(true))
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_relation("ItemTag", link_id, drop_patch)
  assert_eq(ctrl.find_relations("ItemTag").length(), 0)
  assert_eq(
    ctrl.get_global_value("itemTagCount"),
    Some(@driver.SqlValue::Int(0L)),
  )

  // Trigger entity _isDeleted_ on Item 1 -> hard-deletes Item 1 + cascades ChildDetail d1
  // and propagates view exits to ActiveItem, WorkEntry, and ChildDetail counts!
  let del_patch : Map[String, @driver.SqlValue] = Map([])
  del_patch.set("removeFlag", @driver.SqlValue::Bool(true))
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Item",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(i1_id)),
      del_patch,
    )
  assert_eq(ctrl.find_records("Item").length(), 1)
  assert_eq(ctrl.find_records("ChildDetail").length(), 0)
  assert_eq(
    ctrl.get_global_value("activeItemCount"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    ctrl.get_global_value("workEntryCount"),
    Some(@driver.SqlValue::Int(2L)),
  )
  assert_eq(
    ctrl.get_global_value("childDetailCount"),
    Some(@driver.SqlValue::Int(0L)),
  )
  @driver.DatabaseDriver::close(driver)
}
