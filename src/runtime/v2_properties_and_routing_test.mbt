///|
/// Mock multi-column `Properties` handle used to verify `ComputationTarget::Properties`,
/// `ComputationOutput::RecordPatch`, exact column-set DAG edges, and single consolidated
/// mutation events.
priv struct MockPropertiesHandle {
  hid : String
  target_scope : @runtime.ComputationTarget
  comp_kind : @runtime.ComputationKind
  data_deps : Array[String]
  event_deps : Array[String]
  inter_names : Array[String]
  watched_by_record : Map[String, Array[String]]
  on_full : async (@runtime.ComputationContext, String?) -> @runtime.ComputationOutput raise @runtime.RuntimeError
  on_inc : async (
    @runtime.ComputationContext,
    @storage.RecordMutationEvent,
    String?,
    @driver.SqlValue?,
  ) -> @runtime.ComputationOutput raise @runtime.RuntimeError
  on_ev : async (
    @runtime.ComputationContext,
    @storage.RecordMutationEvent,
    String?,
    @driver.SqlValue?,
  ) -> @runtime.ComputationOutput raise @runtime.RuntimeError
  target_resolver : async (
    @runtime.ComputationContext,
    @storage.RecordMutationEvent,
  ) -> Array[String] raise @runtime.RuntimeError
  mut invokes : Int32
}

///|
impl @runtime.ComputationHandle for MockPropertiesHandle with fn id(self) {
  self.hid
}

///|
impl @runtime.ComputationHandle for MockPropertiesHandle with fn target(self) {
  self.target_scope
}

///|
impl @runtime.ComputationHandle for MockPropertiesHandle with fn kind(self) {
  self.comp_kind
}

///|
impl @runtime.ComputationHandle for MockPropertiesHandle with fn data_dep_sources(
  self,
) {
  self.data_deps
}

///|
impl @runtime.ComputationHandle for MockPropertiesHandle with fn event_dep_sources(
  self,
) {
  self.event_deps
}

///|
impl @runtime.ComputationHandle for MockPropertiesHandle with fn event_interaction_names(
  self,
) {
  self.inter_names
}

///|
impl @runtime.ComputationHandle for MockPropertiesHandle with fn watched_fields_for_source(
  self,
  source_record,
) {
  match self.watched_by_record.get(source_record) {
    Some(fs) => fs
    None => []
  }
}

///|
impl @runtime.ComputationHandle for MockPropertiesHandle with fn plan_incremental(
  _self,
  _event,
) {
  @runtime.IncrementalPlan::Incremental([], false)
}

///|
impl @runtime.ComputationHandle for MockPropertiesHandle with fn resolve_target_ids(
  self,
  ctx,
  event,
) {
  (self.target_resolver)(ctx, event)
}

///|
impl @runtime.ComputationHandle for MockPropertiesHandle with fn compute_full(
  self,
  ctx,
  host_id,
) {
  self.invokes = self.invokes + 1
  (self.on_full)(ctx, host_id)
}

///|
impl @runtime.ComputationHandle for MockPropertiesHandle with fn compute_incremental(
  self,
  ctx,
  event,
  host_id,
  last_val,
) {
  self.invokes = self.invokes + 1
  (self.on_inc)(ctx, event, host_id, last_val)
}

///|
impl @runtime.ComputationHandle for MockPropertiesHandle with fn apply_event(
  self,
  ctx,
  event,
  host_id,
  cur_val,
) {
  self.invokes = self.invokes + 1
  (self.on_ev)(ctx, event, host_id, cur_val)
}

///|
/// Legacy handle that deliberately does NOT override `event_interaction_names` or
/// `watched_fields_for_source`, proving MoonBit 1.0 default Trait methods (`= _`)
/// preserve 100% backward compatibility and wildcard fallback.
priv struct LegacyWildcardHandle {
  hid : String
  target_scope : @runtime.ComputationTarget
  ev_deps : Array[String]
  mut invokes : Int32
}

///|
impl @runtime.ComputationHandle for LegacyWildcardHandle with fn id(self) {
  self.hid
}

///|
impl @runtime.ComputationHandle for LegacyWildcardHandle with fn target(self) {
  self.target_scope
}

///|
impl @runtime.ComputationHandle for LegacyWildcardHandle with fn kind(_self) {
  @runtime.ComputationKind::EventBased
}

///|
impl @runtime.ComputationHandle for LegacyWildcardHandle with fn data_dep_sources(
  _self,
) {
  []
}

///|
impl @runtime.ComputationHandle for LegacyWildcardHandle with fn event_dep_sources(
  self,
) {
  self.ev_deps
}

///|
impl @runtime.ComputationHandle for LegacyWildcardHandle with fn plan_incremental(
  _self,
  _ev,
) {
  @runtime.IncrementalPlan::Skip("event-based")
}

///|
impl @runtime.ComputationHandle for LegacyWildcardHandle with fn resolve_target_ids(
  _self,
  _ctx,
  _ev,
) {
  []
}

///|
impl @runtime.ComputationHandle for LegacyWildcardHandle with fn compute_full(
  _self,
  _ctx,
  _hid,
) {
  @runtime.ComputationOutput::Skip
}

///|
impl @runtime.ComputationHandle for LegacyWildcardHandle with fn compute_incremental(
  _self,
  _ctx,
  _ev,
  _hid,
  _lv,
) {
  @runtime.ComputationOutput::Skip
}

///|
impl @runtime.ComputationHandle for LegacyWildcardHandle with fn apply_event(
  self,
  _ctx,
  _ev,
  _hid,
  _cv,
) {
  self.invokes = self.invokes + 1
  @runtime.ComputationOutput::Skip
}

///|
fn make_noop_mock_handle(
  hid : String,
  target_scope : @runtime.ComputationTarget,
  comp_kind~ : @runtime.ComputationKind = @runtime.ComputationKind::DataBased,
  data_deps~ : Array[String] = [],
  event_deps~ : Array[String] = [],
  inter_names~ : Array[String] = [],
  watched_by_record~ : Map[String, Array[String]] = Map([]),
) -> MockPropertiesHandle {
  {
    hid,
    target_scope,
    comp_kind,
    data_deps,
    event_deps,
    inter_names,
    watched_by_record,
    on_full: fn(_ctx, _hid) { @runtime.ComputationOutput::Skip },
    on_inc: fn(_ctx, _ev, _hid, _lv) { @runtime.ComputationOutput::Skip },
    on_ev: fn(_ctx, _ev, _hid, _cv) { @runtime.ComputationOutput::Skip },
    target_resolver: fn(_ctx, _ev) { [] },
    invokes: 0,
  }
}

///|
async test "Properties + RecordPatch full pipeline, DerivedFieldGuard precision, same-table coexistence without false cycles, and consolidated event" {
  let file_version = @core.Entity::new("FileVersion", properties=[
    @core.Property::string("name"),
    @core.Property::int("size"),
  ])
  let file_node = @core.Entity::new("FileNode", properties=[
    @core.Property::string("title"),
    @core.Property::string("version_id", nullable=true),
    @core.Property::string("raw_tag", nullable=true),
    @core.Property::string("badge", nullable=true),
    @core.Property::string("proj_name", nullable=true),
    @core.Property::int("proj_size", nullable=true),
    @core.Property::string("status", nullable=true),
    @core.Property::int("settled_at", nullable=true),
  ])
  let publish_inter = @core.Interaction::public(
    name="publish_file",
    action=@core.Action::new(
      "publish_file",
      kind=@core.ActionKind::Custom("publish"),
    ),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "file_id",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
        ),
      ]),
    ),
  )

  let vocab_mod = @core.SchemaModule::new(
    "drive_vocab",
    entities=[file_version, file_node],
    interactions=[publish_inter],
  )
  let rules_mod = @core.SchemaModule::new("drive_rules", computation_bindings=[
    @core.ComputationBinding::new(
      id=Some("FileNode.badge"),
      target=@core.BindingTarget::Property(record="FileNode", property="badge"),
      spec=@core.ComputationSpec::Custom(
        @core.CustomComputationSpec::new(name="badge_calc", data_deps=[
          @core.DataDepSpec::new(
            "self",
            @core.DataDepKind::RecordDep(
              record_name="FileNode",
              attribute_query=["title"],
              match_exp=None,
            ),
          ),
        ]),
      ),
    ),
    @core.ComputationBinding::new(
      id=Some("FileNode.lookup_version"),
      target=@core.BindingTarget::Properties(record="FileNode", properties=[
        "proj_name", "proj_size",
      ]),
      spec=@core.ComputationSpec::Lookup(
        @core.LookupSpec::new(
          pointer_property="version_id",
          target_entity="FileVersion",
          projections=[
            @core.LookupProjectionField::new(
              host_property="proj_name",
              target_property="name",
            ),
            @core.LookupProjectionField::new(
              host_property="proj_size",
              target_property="size",
            ),
          ],
        ),
      ),
    ),
    @core.ComputationBinding::new(
      id=Some("FileNode.lifecycle"),
      target=@core.BindingTarget::Properties(record="FileNode", properties=[
        "status", "settled_at",
      ]),
      spec=@core.ComputationSpec::RecordStateMachine(
        @core.RecordStateMachineSpec::new(
          state_property="status",
          owned_properties=["settled_at"],
          states=[
            @core.StateNodeSpec::new("draft"),
            @core.StateNodeSpec::new("published"),
          ],
          initial_state="draft",
          transfers=[
            @core.RecordStateTransferSpec::new(
              current="draft",
              next="published",
              trigger_record=@core.interaction_event_entity_name,
              trigger_mutation=@core.MutationEventKind::Create,
              trigger_match=Some(
                @core.BoolExp::atom(
                  "interaction_name",
                  @core.MatchOp::eq(Json::string("publish_file")),
                ),
              ),
              target_id_path="payload.file_id",
            ),
          ],
        ),
      ),
    ),
  ])

  let schema = @core.Schema::compile([vocab_mod, rules_mod])
  let driver = @driver.SqliteDriver::open_memory()
  let clock = @runtime.ManualClock::new(initial_ms=1700000100L)
  let ctrl = @runtime.Controller::new(schema, driver, clock~)

  // 1. DerivedFieldGuard precision: Properties only guards owned columns, never host entity
  assert_false(ctrl.derived_guard.is_derived_entity("FileNode"))
  assert_false(ctrl.derived_guard.is_derived_field("FileNode", "title"))
  assert_false(ctrl.derived_guard.is_derived_field("FileNode", "version_id"))
  assert_false(ctrl.derived_guard.is_derived_field("FileNode", "raw_tag"))
  assert_true(ctrl.derived_guard.is_derived_field("FileNode", "badge"))
  assert_true(ctrl.derived_guard.is_derived_field("FileNode", "proj_name"))
  assert_true(ctrl.derived_guard.is_derived_field("FileNode", "proj_size"))
  assert_true(ctrl.derived_guard.is_derived_field("FileNode", "status"))
  assert_true(ctrl.derived_guard.is_derived_field("FileNode", "settled_at"))

  // 2. Register three handles on the SAME entity FileNode:
  //    - badge (Property) depends on "FileNode"
  //    - lookup_version (Properties([proj_name, proj_size])) depends on "FileNode" + "FileVersion"
  //    - lifecycle (Properties([status, settled_at])) depends on "FileNode.proj_name" + _InteractionEvent_
  let badge_handle : MockPropertiesHandle = {
    hid: "FileNode.badge",
    target_scope: @runtime.ComputationTarget::Property(
      entity="FileNode",
      property="badge",
    ),
    comp_kind: @runtime.ComputationKind::DataBased,
    data_deps: ["FileNode"],
    event_deps: [],
    inter_names: [],
    watched_by_record: Map([("FileNode", ["title"])]),
    on_full: async fn(
      ctx,
      hid,
    ) -> @runtime.ComputationOutput raise @runtime.RuntimeError {
      match hid {
        Some(id) =>
          match
            ctx.find_one(
              "FileNode",
              @storage.MatchExp::Eq("id", @driver.SqlValue::Text(id)),
            ) {
            Some(rec) => {
              let t = rec
                .get("title")
                .bind(@driver.SqlValue::as_text)
                .unwrap_or("")
              @runtime.ComputationOutput::Value(
                @driver.SqlValue::Text("B:" + t),
              )
            }
            None => @runtime.ComputationOutput::Skip
          }
        None => @runtime.ComputationOutput::Skip
      }
    },
    on_inc: async fn(
      ctx,
      _ev,
      hid,
      _lv,
    ) -> @runtime.ComputationOutput raise @runtime.RuntimeError {
      match hid {
        Some(id) =>
          match
            ctx.find_one(
              "FileNode",
              @storage.MatchExp::Eq("id", @driver.SqlValue::Text(id)),
            ) {
            Some(rec) => {
              let t = rec
                .get("title")
                .bind(@driver.SqlValue::as_text)
                .unwrap_or("")
              @runtime.ComputationOutput::Value(
                @driver.SqlValue::Text("B:" + t),
              )
            }
            None => @runtime.ComputationOutput::Skip
          }
        None => @runtime.ComputationOutput::Skip
      }
    },
    on_ev: fn(_ctx, _ev, _hid, _cv) { @runtime.ComputationOutput::Skip },
    target_resolver: fn(_ctx, ev) {
      if ev.record_name == "FileNode" {
        [ev.record_id]
      } else {
        []
      }
    },
    invokes: 0,
  }

  let lookup_compute = async fn(
    ctx : @runtime.ComputationContext,
    hid : String?,
  ) -> @runtime.ComputationOutput raise @runtime.RuntimeError {
    let rid = match hid {
      Some(id) => id
      None => return @runtime.ComputationOutput::Skip
    }
    let host = match
      ctx.find_one(
        "FileNode",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
      ) {
      Some(r) => r
      None => return @runtime.ComputationOutput::Skip
    }
    let vid = match host.get("version_id").bind(@driver.SqlValue::as_text) {
      Some(v) if v.length() > 0 => v
      _ =>
        return @runtime.ComputationOutput::RecordPatch(
          Map([
            ("proj_name", @driver.SqlValue::Null),
            ("proj_size", @driver.SqlValue::Null),
          ]),
        )
    }
    match
      ctx.find_one(
        "FileVersion",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(vid)),
      ) {
      Some(vrec) =>
        @runtime.ComputationOutput::RecordPatch(
          Map([
            ("proj_name", vrec.get("name").unwrap_or(@driver.SqlValue::Null)),
            ("proj_size", vrec.get("size").unwrap_or(@driver.SqlValue::Null)),
          ]),
        )
      None =>
        @runtime.ComputationOutput::RecordPatch(
          Map([
            ("proj_name", @driver.SqlValue::Null),
            ("proj_size", @driver.SqlValue::Null),
          ]),
        )
    }
  }

  let lookup_handle : MockPropertiesHandle = {
    hid: "FileNode.lookup_version",
    target_scope: @runtime.ComputationTarget::Properties(record="FileNode", properties=[
      "proj_name", "proj_size",
    ]),
    comp_kind: @runtime.ComputationKind::DataBased,
    data_deps: ["FileNode", "FileVersion"],
    event_deps: [],
    inter_names: [],
    watched_by_record: Map([("FileNode", ["version_id"])]),
    on_full: lookup_compute,
    on_inc: async fn(
      ctx,
      _ev,
      hid,
      _lv,
    ) -> @runtime.ComputationOutput raise @runtime.RuntimeError {
      lookup_compute(ctx, hid)
    },
    on_ev: fn(_ctx, _ev, _hid, _cv) { @runtime.ComputationOutput::Skip },
    target_resolver: async fn(
      ctx,
      ev,
    ) -> Array[String] raise @runtime.RuntimeError {
      if ev.record_name == "FileNode" {
        [ev.record_id]
      } else if ev.record_name == "FileVersion" {
        let hosts = ctx.find_records(
          "FileNode",
          match_exp=@storage.MatchExp::Eq(
            "version_id",
            @driver.SqlValue::Text(ev.record_id),
          ),
        )
        let ids : Array[String] = []
        for h in hosts {
          match h.id() {
            Some(id) => ids.push(id)
            None => ()
          }
        }
        ids
      } else {
        []
      }
    },
    invokes: 0,
  }

  let lifecycle_handle : MockPropertiesHandle = {
    hid: "FileNode.lifecycle",
    target_scope: @runtime.ComputationTarget::Properties(record="FileNode", properties=[
      "status", "settled_at",
    ]),
    comp_kind: @runtime.ComputationKind::EventBased,
    // Explicitly depends on sibling Properties column `FileNode.proj_name` -> directed edge
    // `lookup_version -> lifecycle` with NO false cycle!
    data_deps: ["FileNode.proj_name"],
    event_deps: [@core.interaction_event_entity_name],
    inter_names: ["publish_file"],
    watched_by_record: Map([("FileNode", ["proj_name"])]),
    on_full: fn(_ctx, _hid) {
      @runtime.ComputationOutput::RecordPatch(
        Map([
          ("status", @driver.SqlValue::Text("draft")),
          ("settled_at", @driver.SqlValue::Null),
        ]),
      )
    },
    on_inc: fn(_ctx, _ev, _hid, _lv) { @runtime.ComputationOutput::Skip },
    on_ev: fn(ctx, ev, _hid, _cv) {
      if ev.record_name == @core.interaction_event_entity_name {
        @runtime.ComputationOutput::RecordPatch(
          Map([
            ("status", @driver.SqlValue::Text("published")),
            ("settled_at", @driver.SqlValue::Int(ctx.now_ms)),
          ]),
        )
      } else {
        @runtime.ComputationOutput::Skip
      }
    },
    target_resolver: fn(_ctx, ev) {
      if ev.record_name == @core.interaction_event_entity_name {
        match ev.record {
          Some(rec) =>
            match rec.get("payload_json").bind(@driver.SqlValue::as_text) {
              Some(raw) => {
                let parsed = @json.parse(raw) catch { _ => Json::null() }
                match parsed {
                  Object(m) =>
                    match m.get("file_id") {
                      Some(String(fid)) => [fid]
                      _ => []
                    }
                  _ => []
                }
              }
              None => []
            }
          None => []
        }
      } else {
        []
      }
    },
    invokes: 0,
  }

  ctrl.register_computation(@kernel.Cap::mint(), lifecycle_handle)
  ctrl.register_computation(@kernel.Cap::mint(), lookup_handle)
  ctrl.register_computation(@kernel.Cap::mint(), badge_handle)

  // Verify acyclic topological sort orders lookup_version BEFORE lifecycle!
  let sm = ctrl.build_source_map()
  let order = sm.topo_order_ids()
  assert_eq(order.length(), 3)
  let mut idx_lookup = -1
  let mut idx_lifecycle = -1
  for i = 0; i < order.length(); i = i + 1 {
    if order[i] == "FileNode.lookup_version" {
      idx_lookup = i
    } else if order[i] == "FileNode.lifecycle" {
      idx_lifecycle = i
    }
  }
  assert_true(
    idx_lookup >= 0 && idx_lifecycle >= 0 && idx_lookup < idx_lifecycle,
  )

  ctrl.setup()

  // 3. Ordinary fact writes on FileNode succeed; direct writes to any Properties column fail!
  let ver1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "FileVersion",
      Map([
        ("name", @driver.SqlValue::Text("v1.png")),
        ("size", @driver.SqlValue::Int(1024L)),
      ]),
    )
  let ver1_id = ver1.id().unwrap()

  let node1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "FileNode",
      Map([
        ("title", @driver.SqlValue::Text("Hero")),
        ("version_id", @driver.SqlValue::Text(ver1_id)),
        ("raw_tag", @driver.SqlValue::Text("initial")),
      ]),
    )
  let node1_id = node1.id().unwrap()

  // Phase A initialized badge, lookup_version (RecordPatch), and lifecycle (RecordPatch)!
  let after_create = ctrl
    .find_one(
      "FileNode",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(node1_id)),
    )
    .unwrap()
  assert_eq(after_create.get("title"), Some(@driver.SqlValue::Text("Hero")))
  assert_eq(
    after_create.get("raw_tag"),
    Some(@driver.SqlValue::Text("initial")),
  )
  assert_eq(after_create.get("badge"), Some(@driver.SqlValue::Text("B:Hero")))
  assert_eq(
    after_create.get("proj_name"),
    Some(@driver.SqlValue::Text("v1.png")),
  )
  assert_eq(after_create.get("proj_size"), Some(@driver.SqlValue::Int(1024L)))
  assert_eq(after_create.get("status"), Some(@driver.SqlValue::Text("draft")))
  assert_eq(after_create.get("settled_at"), Some(@driver.SqlValue::Null))

  // Updating ordinary fact column `raw_tag` succeeds without touching derived columns!
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "FileNode",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(node1_id)),
      Map([("raw_tag", @driver.SqlValue::Text("updated"))]),
    )

  // Direct write to EVERY owned column of Properties must raise DerivedFieldWriteForbidden!
  for
    forbidden_col in ["proj_name", "proj_size", "status", "settled_at", "badge"] {
    let mut saw_forbidden = false
    try {
      let _ = ctrl
        .test_writer(@test_support.TestCap::mint())
        .update_fact(
          "FileNode",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(node1_id)),
          Map([(forbidden_col, @driver.SqlValue::Text("tampered"))]),
        )
    } catch {
      @runtime.RuntimeError::DerivedFieldWriteForbidden(entity~, field~) => {
        assert_eq(entity, "FileNode")
        assert_eq(field, forbidden_col)
        saw_forbidden = true
      }
      _ => fail("expected DerivedFieldWriteForbidden")
    }
    assert_true(saw_forbidden)
  }

  // 4. Multi-column atomic RecordPatch emits EXACTLY 1 consolidated RecordMutationEvent!
  let captured_events : Array[@storage.RecordMutationEvent] = []
  let mut hook_events_count = 0
  let spy_hook : SpyCommitCaptureHook = {
    captured: captured_events,
    on_commit_cb: fn(evs) { hook_events_count = evs.length() },
  }
  ctrl.register_hook(spy_hook)

  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "FileVersion",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(ver1_id)),
      Map([
        ("name", @driver.SqlValue::Text("v2.png")),
        ("size", @driver.SqlValue::Int(4096L)),
      ]),
    )
  let after_v2 = ctrl
    .find_one(
      "FileNode",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(node1_id)),
    )
    .unwrap()
  assert_eq(after_v2.get("proj_name"), Some(@driver.SqlValue::Text("v2.png")))
  assert_eq(after_v2.get("proj_size"), Some(@driver.SqlValue::Int(4096L)))

  // Count FileNode Update events in captured_events: MUST be strictly 1 consolidated event!
  let file_node_updates = captured_events.filter(fn(ev) {
    ev.record_name == "FileNode" && ev.kind == @core.MutationEventKind::Update
  })
  assert_eq(file_node_updates.length(), 1)
  assert_true(file_node_updates[0].changed_keys.contains("proj_name"))
  assert_true(file_node_updates[0].changed_keys.contains("proj_size"))
  assert_eq(
    file_node_updates[0].old_record.unwrap().get("proj_name"),
    Some(@driver.SqlValue::Text("v1.png")),
  )
  assert_eq(
    file_node_updates[0].old_record.unwrap().get("proj_size"),
    Some(@driver.SqlValue::Int(1024L)),
  )
  assert_eq(
    file_node_updates[0].record.unwrap().get("proj_name"),
    Some(@driver.SqlValue::Text("v2.png")),
  )
  assert_eq(
    file_node_updates[0].record.unwrap().get("proj_size"),
    Some(@driver.SqlValue::Int(4096L)),
  )
  assert_true(hook_events_count >= 2)

  // 5. Event-based Properties RecordPatch via dispatch + repeated setup() idempotency!
  let pub_res = ctrl.dispatch(
    "publish_file",
    @runtime.InteractionContext::new(
      payload=Map([("file_id", @driver.SqlValue::Text(node1_id))]),
    ),
  )
  let pub_node_updates = pub_res.mutations.filter(fn(ev) {
    ev.record_name == "FileNode" && ev.kind == @core.MutationEventKind::Update
  })
  assert_eq(pub_node_updates.length(), 1)
  assert_true(pub_node_updates[0].changed_keys.contains("status"))
  assert_true(pub_node_updates[0].changed_keys.contains("settled_at"))

  let after_pub = ctrl
    .find_one(
      "FileNode",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(node1_id)),
    )
    .unwrap()
  assert_eq(after_pub.get("status"), Some(@driver.SqlValue::Text("published")))
  assert_eq(
    after_pub.get("settled_at"),
    Some(@driver.SqlValue::Int(1700000100L)),
  )

  // Repeated setup() MUST NOT clobber already-initialized Properties rows
  ctrl.setup()
  let after_second_setup = ctrl
    .find_one(
      "FileNode",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(node1_id)),
    )
    .unwrap()
  assert_eq(
    after_second_setup.get("status"),
    Some(@driver.SqlValue::Text("published")),
  )

  // 6. Verify real same-table cross-column cycle IS still caught!
  let cyc_a = make_noop_mock_handle(
    "cyc_a",
    @runtime.ComputationTarget::Properties(record="FileNode", properties=[
      "proj_name", "proj_size",
    ]),
    data_deps=["FileNode.status"],
  )
  let cyc_b = make_noop_mock_handle(
    "cyc_b",
    @runtime.ComputationTarget::Properties(record="FileNode", properties=[
      "status", "settled_at",
    ]),
    data_deps=["FileNode.proj_name"],
  )
  let mut saw_cycle = false
  try {
    let _ = @runtime.ComputationSourceMap::build([cyc_a, cyc_b])
  } catch {
    @runtime.RuntimeError::CyclicComputationDependency(_) => saw_cycle = true
    _ => fail("expected CyclicComputationDependency")
  }
  assert_true(saw_cycle)

  @driver.DatabaseDriver::close(driver)
}

///|
priv struct SpyCommitCaptureHook {
  captured : Array[@storage.RecordMutationEvent]
  on_commit_cb : (Array[@storage.RecordMutationEvent]) -> Unit
}

///|
impl @runtime.RuntimeHook for SpyCommitCaptureHook with fn on_setup(
  _self,
  _storage,
  _driver,
) {
  ()
}

///|
impl @runtime.RuntimeHook for SpyCommitCaptureHook with fn before_commit(
  self,
  _tx,
  events,
) {
  self.captured.clear()
  for ev in events {
    self.captured.push(ev)
  }
  (self.on_commit_cb)(events)
}

///|
impl @runtime.RuntimeHook for SpyCommitCaptureHook with fn after_commit(
  _self,
  _op,
  _events,
) {
  ()
}

///|
impl @runtime.RuntimeHook for SpyCommitCaptureHook with fn on_async_scheduled(
  _self,
  _ctx,
  _cid,
  _target,
  _hid,
  _payload,
) {
  ()
}

///|
async test "RecordPatch unowned-column rejection, _isDeleted_ hard delete, and Relation Properties" {
  let owner = @core.Entity::new("Owner", properties=[
    @core.Property::string("name"),
  ])
  let task = @core.Entity::new("Task", properties=[
    @core.Property::string("title"),
    @core.Property::boolean("kill_flag", nullable=true),
    @core.Property::string("state", nullable=true),
    @core.Property::string("note", nullable=true),
    @core.Property::boolean(@core.hard_deletion_property_name, nullable=true),
  ])
  let assign_rel = @core.Relation::new(
    name=Some("OwnerTask"),
    source="Owner",
    source_property="tasks",
    target="Task",
    target_property="owners",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::string("role"),
      @core.Property::string("sync_label", nullable=true),
      @core.Property::int("sync_rank", nullable=true),
    ],
  )
  let mod = @core.SchemaModule::new(
    "patch_safety",
    entities=[owner, task],
    relations=[assign_rel],
    computation_bindings=[
      @core.ComputationBinding::new(
        id=Some("Task.props"),
        target=@core.BindingTarget::Properties(record="Task", properties=[
          "state", "note", @core.hard_deletion_property_name,
        ]),
        spec=@core.ComputationSpec::Custom(
          @core.CustomComputationSpec::new(name="task_props", attribute_query=[
            "*",
          ]),
        ),
      ),
      @core.ComputationBinding::new(
        id=Some("OwnerTask.sync"),
        target=@core.BindingTarget::Properties(record="OwnerTask", properties=[
          "sync_label", "sync_rank",
        ]),
        spec=@core.ComputationSpec::Custom(
          @core.CustomComputationSpec::new(name="rel_sync", attribute_query=[
            "*",
          ]),
        ),
      ),
    ],
  )
  let schema = @core.Schema::compile([mod])
  let driver = @driver.SqliteDriver::open_memory()
  let ctrl = @runtime.Controller::new(schema, driver)

  // Relation Properties guard: sync_label/sync_rank guarded, ordinary `role` allowed
  assert_false(ctrl.derived_guard.is_derived_relation("OwnerTask"))
  assert_false(ctrl.derived_guard.is_derived_field("OwnerTask", "role"))
  assert_true(ctrl.derived_guard.is_derived_field("OwnerTask", "sync_label"))
  assert_true(ctrl.derived_guard.is_derived_field("OwnerTask", "sync_rank"))

  let mut try_unowned_write = false
  let task_handle : MockPropertiesHandle = {
    hid: "Task.props",
    target_scope: @runtime.ComputationTarget::Properties(record="Task", properties=[
      "state", "note", @core.hard_deletion_property_name,
    ]),
    comp_kind: @runtime.ComputationKind::DataBased,
    data_deps: ["Task"],
    event_deps: [],
    inter_names: [],
    watched_by_record: Map([("Task", ["kill_flag", "title"])]),
    on_full: fn(_ctx, _hid) {
      @runtime.ComputationOutput::RecordPatch(
        Map([
          ("state", @driver.SqlValue::Text("open")),
          ("note", @driver.SqlValue::Text("init")),
        ]),
      )
    },
    on_inc: async fn(
      ctx,
      _ev,
      hid,
      _lv,
    ) -> @runtime.ComputationOutput raise @runtime.RuntimeError {
      if try_unowned_write {
        return @runtime.ComputationOutput::RecordPatch(
          Map([("title", @driver.SqlValue::Text("ILLEGAL_OVERWRITE"))]),
        )
      }
      match hid {
        Some(id) =>
          match
            ctx.find_one(
              "Task",
              @storage.MatchExp::Eq("id", @driver.SqlValue::Text(id)),
            ) {
            Some(r) if r.get("kill_flag") == Some(@driver.SqlValue::Bool(true)) =>
              @runtime.ComputationOutput::RecordPatch(
                Map([
                  (
                    @core.hard_deletion_property_name,
                    @driver.SqlValue::Bool(true),
                  ),
                ]),
              )
            _ => @runtime.ComputationOutput::Skip
          }
        None => @runtime.ComputationOutput::Skip
      }
    },
    on_ev: fn(_ctx, _ev, _hid, _cv) { @runtime.ComputationOutput::Skip },
    target_resolver: fn(_ctx, ev) {
      if ev.record_name == "Task" {
        [ev.record_id]
      } else {
        []
      }
    },
    invokes: 0,
  }

  let rel_handle : MockPropertiesHandle = {
    hid: "OwnerTask.sync",
    target_scope: @runtime.ComputationTarget::Properties(record="OwnerTask", properties=[
      "sync_label", "sync_rank",
    ]),
    comp_kind: @runtime.ComputationKind::DataBased,
    data_deps: ["OwnerTask"],
    event_deps: [],
    inter_names: [],
    watched_by_record: Map([("OwnerTask", ["role"])]),
    on_full: async fn(
      ctx,
      hid,
    ) -> @runtime.ComputationOutput raise @runtime.RuntimeError {
      match hid {
        Some(rid) =>
          match ctx.find_relation_by_id("OwnerTask", rid) {
            Some(r) => {
              let role = r
                .get("role")
                .bind(@driver.SqlValue::as_text)
                .unwrap_or("none")
              @runtime.ComputationOutput::RecordPatch(
                Map([
                  ("sync_label", @driver.SqlValue::Text("L:" + role)),
                  ("sync_rank", @driver.SqlValue::Int(10L)),
                ]),
              )
            }
            None => @runtime.ComputationOutput::Skip
          }
        None => @runtime.ComputationOutput::Skip
      }
    },
    on_inc: fn(_ctx, _ev, _hid, _lv) { @runtime.ComputationOutput::Skip },
    on_ev: fn(_ctx, _ev, _hid, _cv) { @runtime.ComputationOutput::Skip },
    target_resolver: fn(_ctx, ev) {
      if ev.record_name == "OwnerTask" {
        [ev.record_id]
      } else {
        []
      }
    },
    invokes: 0,
  }

  ctrl.register_computation(@kernel.Cap::mint(), task_handle)
  ctrl.register_computation(@kernel.Cap::mint(), rel_handle)
  ctrl.setup()

  let o = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Owner", Map([("name", @driver.SqlValue::Text("Ada"))]))
  let t = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Task",
      Map([
        ("title", @driver.SqlValue::Text("Ship")),
        ("kill_flag", @driver.SqlValue::Bool(false)),
      ]),
    )
  let oid = o.id().unwrap()
  let tid = t.id().unwrap()

  // Relation Properties Phase A RecordPatch populates both columns atomically
  let link = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "OwnerTask",
      oid,
      tid,
      properties=Map([("role", @driver.SqlValue::Text("lead"))]),
    )
  let lid = link.id().unwrap()
  let stored_links = ctrl.find_relations(
    "OwnerTask",
    source_id=Some(oid),
    target_id=Some(tid),
  )
  assert_eq(stored_links.length(), 1)
  assert_eq(
    stored_links[0].get("sync_label"),
    Some(@driver.SqlValue::Text("L:lead")),
  )
  assert_eq(stored_links[0].get("sync_rank"), Some(@driver.SqlValue::Int(10L)))

  // Direct write to relation Properties column is forbidden
  let mut rel_forbidden = false
  try {
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .update_relation(
        "OwnerTask",
        lid,
        Map([("sync_label", @driver.SqlValue::Text("bad"))]),
      )
  } catch {
    @runtime.RuntimeError::DerivedFieldWriteForbidden(entity~, field~) => {
      assert_eq(entity, "OwnerTask")
      assert_eq(field, "sync_label")
      rel_forbidden = true
    }
    _ => fail("expected DerivedFieldWriteForbidden for relation Properties")
  }
  assert_true(rel_forbidden)

  // Unowned-column RecordPatch is rejected with ComputationFailed and rolls back!
  try_unowned_write = true
  let mut saw_unowned_err = false
  try {
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .update_fact(
        "Task",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(tid)),
        Map([("title", @driver.SqlValue::Text("Ship2"))]),
      )
  } catch {
    @runtime.RuntimeError::ComputationFailed(computation~, message~) => {
      assert_eq(computation, "Task.props")
      assert_true(message.contains("unowned property"))
      saw_unowned_err = true
    }
    _ => fail("expected ComputationFailed for unowned patch")
  }
  assert_true(saw_unowned_err)
  let still_original = ctrl
    .find_one("Task", @storage.MatchExp::Eq("id", @driver.SqlValue::Text(tid)))
    .unwrap()
  assert_eq(still_original.get("title"), Some(@driver.SqlValue::Text("Ship")))

  // RecordPatch containing `_isDeleted_ = true` executes hard delete!
  try_unowned_write = false
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Task",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(tid)),
      Map([("kill_flag", @driver.SqlValue::Bool(true))]),
    )
  let deleted = ctrl.find_one(
    "Task",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text(tid)),
  )
  assert_true(deleted is None)

  @driver.DatabaseDriver::close(driver)
}

///|
async test "ComputationRegistry 6 new factory keys, binding_factory precedence, canonical Properties deduplication, and strict mode" {
  let category = @core.Entity::new("Category", properties=[
    @core.Property::string("code"),
    @core.Property::string("label"),
  ])
  let metric = @core.Entity::new("Metric", properties=[
    @core.Property::string("group_key"),
    @core.Property::int("score"),
    @core.Property::int("ts"),
  ])
  let item = @core.Entity::new("Item", properties=[
    @core.Property::string("group_key"),
    @core.Property::string("category_code", nullable=true),
    @core.Property::int("min_score", nullable=true),
    @core.Property::int("max_score", nullable=true),
    @core.Property::int("latest_score", nullable=true),
    @core.Property::string("cat_code", nullable=true),
    @core.Property::string("cat_label", nullable=true),
    @core.Property::string("state", nullable=true),
    @core.Property::int("done_at", nullable=true),
  ])
  let summary = @core.Entity::new("ItemSummary", properties=[
    @core.Property::string("group_key"),
    @core.Property::int("total", nullable=true),
  ])
  let done_inter = @core.Interaction::public(
    name="finish_item",
    action=@core.Action::new(
      "finish_item",
      kind=@core.ActionKind::Custom("finish"),
    ),
  )

  let join_k = @core.JoinKeySpec::equi_join([
    @core.KeyEquiJoinPair::new(
      host_property="group_key",
      source_property="group_key",
    ),
  ])

  let mod = @core.SchemaModule::new(
    "registry_v2",
    entities=[category, metric, item, summary],
    interactions=[done_inter],
    computation_bindings=[
      @core.ComputationBinding::new(
        target=@core.BindingTarget::Property(
          record="Item",
          property="min_score",
        ),
        spec=@core.ComputationSpec::Min(
          @core.MinSpec::new(
            record_name="Metric",
            value_field="score",
            join_key=Some(join_k),
            version=Some("min-v2"),
          ),
        ),
        join_key=Some(join_k),
        version=Some("min-v2"),
      ),
      @core.ComputationBinding::new(
        target=@core.BindingTarget::Property(
          record="Item",
          property="max_score",
        ),
        spec=@core.ComputationSpec::Max(
          @core.MaxSpec::new(
            record_name="Metric",
            value_field="score",
            join_key=Some(join_k),
            version=Some("max-v2"),
          ),
        ),
      ),
      @core.ComputationBinding::new(
        target=@core.BindingTarget::Property(
          record="Item",
          property="latest_score",
        ),
        spec=@core.ComputationSpec::LatestBy(
          @core.LatestBySpec::new(
            record_name="Metric",
            order_field="ts",
            value_field="score",
            join_key=Some(join_k),
            version=Some("latest-v2"),
          ),
        ),
      ),
      @core.ComputationBinding::new(
        target=@core.BindingTarget::Properties(record="Item", properties=[
          "cat_code", "cat_label",
        ]),
        spec=@core.ComputationSpec::Lookup(
          @core.LookupSpec::new(
            pointer_property="category_code",
            target_entity="Category",
            target_key="code",
            projections=[
              @core.LookupProjectionField::new(
                host_property="cat_code",
                target_property="code",
              ),
              @core.LookupProjectionField::new(
                host_property="cat_label",
                target_property="label",
              ),
            ],
          ),
        ),
      ),
      @core.ComputationBinding::new(
        target=@core.BindingTarget::Entity("ItemSummary"),
        spec=@core.ComputationSpec::KeyedProjection(
          @core.KeyedProjectionSpec::single_source(
            record_name="Metric",
            key_properties=["group_key"],
            callback_name="proj_summary",
          ),
        ),
      ),
      @core.ComputationBinding::new(
        target=@core.BindingTarget::Properties(record="Item", properties=[
          "state", "done_at",
        ]),
        spec=@core.ComputationSpec::RecordStateMachine(
          @core.RecordStateMachineSpec::new(
            state_property="state",
            owned_properties=["done_at"],
            states=[
              @core.StateNodeSpec::new("pending"),
              @core.StateNodeSpec::new("done"),
            ],
            initial_state="pending",
            transfers=[
              @core.RecordStateTransferSpec::new(
                current="pending",
                next="done",
                trigger_record=@core.interaction_event_entity_name,
                trigger_mutation=@core.MutationEventKind::Create,
                trigger_match=Some(
                  @core.BoolExp::atom(
                    "interaction_name",
                    @core.MatchOp::eq(Json::string("finish_item")),
                  ),
                ),
                target_id_path="payload.item_id",
              ),
            ],
          ),
        ),
      ),
    ],
  )
  let schema = @core.Schema::compile([mod])

  // Verify exact kind keys for all 6 new specs
  let seen_keys : Array[String] = []
  for b in schema.resolved_bindings() {
    seen_keys.push(@runtime.computation_spec_kind_key(b.spec))
  }
  for
    want in [
      "Min", "Max", "LatestBy", "Lookup", "KeyedProjection", "RecordStateMachine",
    ] {
    assert_true(seen_keys.contains(want))
  }

  let reg = @runtime.ComputationRegistry::new()
  // Strict mode MUST fail when factories are missing
  let mut strict_failed = false
  try {
    let _ = reg.resolve_schema_handles(schema, strict=true)
  } catch {
    @runtime.RuntimeError::Unsupported(_) => strict_failed = true
    _ => fail("expected Unsupported in strict mode")
  }
  assert_true(strict_failed)

  // Register legacy factory AND binding_factory for "Min" -> binding_factory MUST win!
  let mut legacy_min_called = 0
  let mut binding_min_called = 0
  let mut observed_join_key : @core.JoinKeySpec? = None
  let mut observed_version : String? = None
  reg.register_factory("Min", fn(id, target, _spec) {
    legacy_min_called = legacy_min_called + 1
    make_noop_mock_handle(id, target)
  })
  reg.register_binding_factory("Min", fn(id, target, binding) {
    binding_min_called = binding_min_called + 1
    observed_join_key = binding.join_key
    observed_version = binding.version
    make_noop_mock_handle(id, target)
  })

  let factory_calls : Map[String, Int32] = Map([])
  for
    key in [
      "Max", "LatestBy", "Lookup", "KeyedProjection", "RecordStateMachine",
    ] {
    let k = key
    reg.register_factory(k, fn(id, target, _spec) {
      let cur = factory_calls.get(k).unwrap_or(0)
      factory_calls.set(k, cur + 1)
      make_noop_mock_handle(id, target)
    })
  }

  // Register a direct handle with REVERSED property order ["cat_label", "cat_code"]:
  // canonical `Properties` source_key must deduplicate against ["cat_code", "cat_label"]!
  let direct_lookup = make_noop_mock_handle(
    "direct_lookup_override",
    @runtime.ComputationTarget::Properties(record="Item", properties=[
      "cat_label", "cat_code",
    ]),
  )
  reg.register_handle(@kernel.Cap::mint(), direct_lookup)

  let handles = reg.resolve_schema_handles(schema, strict=true)
  assert_eq(handles.length(), 6)
  assert_eq(legacy_min_called, 0)
  assert_eq(binding_min_called, 1)
  assert_eq(observed_join_key, Some(join_k))
  assert_eq(observed_version, Some("min-v2"))
  // Direct handle took precedence over Lookup factory despite reversed column order!
  assert_eq(factory_calls.get("Lookup").unwrap_or(0), 0)
  assert_eq(factory_calls.get("Max").unwrap_or(0), 1)
  assert_eq(factory_calls.get("LatestBy").unwrap_or(0), 1)
  assert_eq(factory_calls.get("KeyedProjection").unwrap_or(0), 1)
  assert_eq(factory_calls.get("RecordStateMachine").unwrap_or(0), 1)
  // It goes by the id the schema declares.
  assert_eq(handles[0].id(), "properties:Item.[cat_code,cat_label]")
}

///|
async test "4D O(1) ComputationSourceMap interaction & field-level routing with 220 handles + legacy wildcard fallback" {
  let doc = @core.Entity::new("Doc", properties=[
    @core.Property::string("unrelated", nullable=true),
    @core.Property::string("target_col", nullable=true),
    @core.Property::string("state", nullable=true),
  ])
  let interactions : Array[@core.Interaction] = []
  for i = 0; i < 220; i = i + 1 {
    let name = "act_" + i.to_string()
    interactions.push(
      @core.Interaction::public(
        name~,
        action=@core.Action::new(name, kind=@core.ActionKind::Custom(name)),
      ),
    )
  }
  let mod = @core.SchemaModule::new(
    "routing_stress",
    entities=[doc],
    interactions~,
  )
  let schema = @core.Schema::compile([mod])
  let driver = @driver.SqliteDriver::open_memory()
  let ctrl = @runtime.Controller::new(schema, driver)

  // Register 220 narrowed handles: each subscribes to its own interaction `act_<i>`
  // and its own watched field `field_<i>` (with handle #105 watching `target_col`).
  let handles : Array[MockPropertiesHandle] = []
  for i = 0; i < 220; i = i + 1 {
    let wf = if i == 105 { "target_col" } else { "field_" + i.to_string() }
    let h = make_noop_mock_handle(
      "sm_" + i.to_string(),
      @runtime.ComputationTarget::Global("g_" + i.to_string()),
      comp_kind=@runtime.ComputationKind::EventBased,
      event_deps=[@core.interaction_event_entity_name, "Doc"],
      inter_names=["act_" + i.to_string()],
      watched_by_record=Map([("Doc", [wf])]),
    )
    handles.push(h)
    ctrl.register_computation(@kernel.Cap::mint(), h)
  }
  ctrl.setup()
  for h in handles {
    h.invokes = 0
  }

  let sm = ctrl.build_source_map()
  assert_eq(sm.node_count(), 220)
  // Static O(1) interaction lookup: strictly 1 candidate out of 220!
  let subs_137 = sm.subscribers_for_interaction("act_137")
  assert_eq(subs_137.length(), 1)
  assert_eq(sm.nodes[subs_137[0]].computation_id, "sm_137")

  // Live dispatch of `act_137`: strictly 1 candidate woken, 219 untouched!
  let _ = ctrl.dispatch("act_137", @runtime.InteractionContext::new())
  assert_eq(ctrl.last_routed_candidate_count(), 1)
  assert_eq(ctrl.last_routed_computation_ids(), ["sm_137"])
  assert_eq(handles[137].invokes, 1)
  for i = 0; i < 220; i = i + 1 {
    if i != 137 {
      assert_eq(handles[i].invokes, 0)
    }
  }

  // Live record Update on unrelated column: strictly 0 candidates woken!
  let d = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Doc",
      Map([
        ("unrelated", @driver.SqlValue::Text("a")),
        ("target_col", @driver.SqlValue::Text("x")),
      ]),
    )
  let did = d.id().unwrap()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Doc",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(did)),
      Map([("unrelated", @driver.SqlValue::Text("b"))]),
    )
  assert_eq(ctrl.last_routed_candidate_count(), 0)
  assert_eq(ctrl.last_routed_computation_ids(), [])

  // Live record Update on `target_col`: strictly 1 candidate (`sm_105`) woken!
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Doc",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(did)),
      Map([("target_col", @driver.SqlValue::Text("y"))]),
    )
  assert_eq(ctrl.last_routed_candidate_count(), 1)
  assert_eq(ctrl.last_routed_computation_ids(), ["sm_105"])

  // Legacy handle without overrides falls back to wildcard interaction subscription cleanly!
  let legacy : LegacyWildcardHandle = {
    hid: "legacy_wildcard",
    target_scope: @runtime.ComputationTarget::Global("g_legacy"),
    ev_deps: [@core.interaction_event_entity_name],
    invokes: 0,
  }
  ctrl.register_computation(@kernel.Cap::mint(), legacy)
  let sm2 = ctrl.build_source_map()
  assert_eq(sm2.subscribers_for_interaction("act_137").length(), 2)
  let _ = ctrl.dispatch("act_137", @runtime.InteractionContext::new())
  assert_eq(ctrl.last_routed_candidate_count(), 2)
  assert_eq(legacy.invokes, 1)

  @driver.DatabaseDriver::close(driver)
}

///|
async test "Properties + Get inside BusinessTransactionScope with SAVEPOINT isolation" {
  let note = @core.Entity::new("Note", properties=[
    @core.Property::string("body"),
    @core.Property::string("summary", nullable=true),
    @core.Property::int("char_len", nullable=true),
  ])
  let list_notes = @core.Interaction::public(
    name="list_notes",
    action=@core.Action::new("list_notes", kind=@core.ActionKind::Get),
    data=Some(@core.Data::new("Note")),
  )
  let write_note = @core.Interaction::public(
    name="write_note",
    action=@core.Action::new("write_note", kind=@core.ActionKind::Create),
  )
  let tamper_notes = @core.Interaction::public(
    name="tamper_notes",
    action=@core.Action::new("tamper_notes", kind=@core.ActionKind::Update),
  )
  let mod = @core.SchemaModule::new(
    "bt_props",
    entities=[note],
    interactions=[list_notes, write_note, tamper_notes],
    computation_bindings=[
      @core.ComputationBinding::new(
        id=Some("Note.summary_props"),
        target=@core.BindingTarget::Properties(record="Note", properties=[
          "summary", "char_len",
        ]),
        spec=@core.ComputationSpec::Custom(
          @core.CustomComputationSpec::new(name="note_summary", attribute_query=[
            "*",
          ]),
        ),
      ),
    ],
  )
  let schema = @core.Schema::compile([mod])
  let driver = @driver.SqliteDriver::open_memory()
  let ctrl = @runtime.Controller::new(schema, driver)

  let summary_handle : MockPropertiesHandle = {
    hid: "Note.summary_props",
    target_scope: @runtime.ComputationTarget::Properties(record="Note", properties=[
      "summary", "char_len",
    ]),
    comp_kind: @runtime.ComputationKind::DataBased,
    data_deps: ["Note"],
    event_deps: [],
    inter_names: [],
    watched_by_record: Map([("Note", ["body"])]),
    on_full: async fn(
      ctx,
      hid,
    ) -> @runtime.ComputationOutput raise @runtime.RuntimeError {
      match hid {
        Some(id) =>
          match
            ctx.find_one(
              "Note",
              @storage.MatchExp::Eq("id", @driver.SqlValue::Text(id)),
            ) {
            Some(rec) => {
              let b = rec
                .get("body")
                .bind(@driver.SqlValue::as_text)
                .unwrap_or("")
              @runtime.ComputationOutput::RecordPatch(
                Map([
                  ("summary", @driver.SqlValue::Text("S:" + b)),
                  ("char_len", @driver.SqlValue::Int(b.length().to_int64())),
                ]),
              )
            }
            None => @runtime.ComputationOutput::Skip
          }
        None => @runtime.ComputationOutput::Skip
      }
    },
    on_inc: fn(_ctx, _ev, _hid, _lv) { @runtime.ComputationOutput::Skip },
    on_ev: fn(_ctx, _ev, _hid, _cv) { @runtime.ComputationOutput::Skip },
    target_resolver: fn(_ctx, ev) {
      if ev.record_name == "Note" {
        [ev.record_id]
      } else {
        []
      }
    },
    invokes: 0,
  }
  ctrl.register_computation(@kernel.Cap::mint(), summary_handle)
  let written_id : Ref[String] = Ref("")
  ctrl.register_action("write_note", async fn(wctx, _ictx) {
    let created = wctx.create_fact(
      "Note",
      Map([("body", @driver.SqlValue::Text("hello"))]),
    )
    written_id.val = created.id().unwrap()
  })
  ctrl.register_action("tamper_notes", async fn(wctx, _ictx) {
    let _ = wctx.update_fact(
      "Note",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(written_id.val)),
      Map([("summary", @driver.SqlValue::Text("illegal"))]),
    )
  })
  ctrl.setup()

  // Inside BusinessTransactionScope: a dispatch that creates a Note triggers Properties Phase A
  // RecordPatch, and `scope.dispatch("list_notes", ...)` reuses the outer transaction to see the
  // uncommitted row!
  let bt_res = ctrl.run_in_business_transaction(
    @runtime.BusinessTransactionOptions::new(
      name="create_and_read_note",
      on_dispatch_error=@runtime.BusinessTransactionOnDispatchError::Continue,
    ),
    async fn(scope) {
      let created = scope.dispatch(
        "write_note",
        @runtime.InteractionContext::new(),
      )
      assert_true(created.error is None)
      // A handler writing a derived Properties column inside BT must be rejected
      let tampered = scope.dispatch(
        "tamper_notes",
        @runtime.InteractionContext::new(),
      )
      let mut guard_hit = false
      match tampered.error {
        Some(@runtime.RuntimeError::DerivedFieldWriteForbidden(entity~, field~)) => {
          assert_eq(entity, "Note")
          assert_eq(field, "summary")
          guard_hit = true
        }
        _ => fail("expected DerivedFieldWriteForbidden in BT")
      }
      assert_true(guard_hit)

      // Get inside BT sees uncommitted Note + initialized Properties columns!
      let read_res = scope.dispatch(
        "list_notes",
        @runtime.InteractionContext::new(),
      )
      assert_eq(read_res.data.length(), 1)
      assert_eq(
        read_res.data[0].get("summary"),
        Some(@driver.SqlValue::Text("S:hello")),
      )
      assert_eq(
        read_res.data[0].get("char_len"),
        Some(@driver.SqlValue::Int(5L)),
      )
      read_res.data[0].id().unwrap()
    },
  )
  assert_true(bt_res.value.length() > 0)
  // Top-level Get runs zero-write ReadOnlyQuery: the only _InteractionEvent_ row is write_note's
  let top_get = ctrl.dispatch("list_notes", @runtime.InteractionContext::new())
  assert_true(top_get.read_only)
  assert_eq(top_get.data.length(), 1)
  let ev_rows = ctrl.find_records(@core.interaction_event_entity_name)
  assert_eq(ev_rows.map(fn(r) { r.get("interaction_name") }), [
    Some(@driver.SqlValue::Text("write_note")),
  ])

  @driver.DatabaseDriver::close(driver)
}

///|
async test "External ComputationBinding Invariant A: external ComputationBinding(Relation) guards inline FK on ManyToOne, OneToMany, OneToOne, and MergedEntity members" {
  let user = @core.Entity::new("User", properties=[
    @core.Property::string("name"),
  ])
  let profile = @core.Entity::new("Profile", properties=[
    @core.Property::string("bio"),
  ])
  let order = @core.Entity::new("Order", properties=[
    @core.Property::string("title"),
  ])
  let team = @core.Entity::new("Team", properties=[
    @core.Property::string("label"),
  ])
  let team_member = @core.Entity::new("Member", properties=[
    @core.Property::string("handle"),
  ])
  let std_order = @core.Entity::new("StdOrder", properties=[
    @core.Property::string("title"),
  ])
  let vip_order = @core.Entity::new("VipOrder", properties=[
    @core.Property::string("title"),
  ])
  let all_orders = @core.Entity::merged("AllOrders", input_entities=[
    "StdOrder", "VipOrder",
  ])

  let rel_many_to_one = @core.Relation::new(
    name=Some("OrderOwner"),
    source="Order",
    source_property="owner",
    target="User",
    target_property="orders",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let rel_one_to_many = @core.Relation::new(
    name=Some("TeamMembers"),
    source="Team",
    source_property="members",
    target="Member",
    target_property="team",
    cardinality=@core.Cardinality::OneToMany,
  )
  let rel_one_to_one = @core.Relation::new(
    name=Some("UserProfile"),
    source="User",
    source_property="profile",
    target="Profile",
    target_property="user",
    cardinality=@core.Cardinality::OneToOne,
  )
  let rel_merged_many_to_one = @core.Relation::new(
    name=Some("AllOrdersOwner"),
    source="AllOrders",
    source_property="assigned_user",
    target="User",
    target_property="all_orders",
    cardinality=@core.Cardinality::ManyToOne,
  )

  let vocab = @core.SchemaModule::new(
    "d_c7_01_inv_a_vocab",
    entities=[
      user, profile, order, team, team_member, std_order, vip_order, all_orders,
    ],
    relations=[
      rel_many_to_one, rel_one_to_many, rel_one_to_one, rel_merged_many_to_one,
    ],
  )
  let rules = @core.SchemaModule::new("d_c7_01_inv_a_rules", computation_bindings=[
    @core.ComputationBinding::new(
      target=@core.BindingTarget::Relation("OrderOwner"),
      spec=@core.ComputationSpec::Custom(
        @core.CustomComputationSpec::new(name="derive_order_owner"),
      ),
    ),
    @core.ComputationBinding::new(
      target=@core.BindingTarget::Relation("TeamMembers"),
      spec=@core.ComputationSpec::Custom(
        @core.CustomComputationSpec::new(name="derive_team_members"),
      ),
    ),
    @core.ComputationBinding::new(
      target=@core.BindingTarget::Relation("UserProfile"),
      spec=@core.ComputationSpec::Custom(
        @core.CustomComputationSpec::new(name="derive_user_profile"),
      ),
    ),
    @core.ComputationBinding::new(
      target=@core.BindingTarget::Relation("AllOrdersOwner"),
      spec=@core.ComputationSpec::Custom(
        @core.CustomComputationSpec::new(name="derive_all_orders_owner"),
      ),
    ),
  ])
  let schema = @core.Schema::compile([vocab, rules])
  let driver = @driver.SqliteDriver::open_memory()
  let ctrl = @runtime.Controller::new(schema, driver)
  ctrl.setup()

  // Compiled schema & DerivedFieldGuard single authority assertions
  assert_true(schema.is_derived_relation("OrderOwner"))
  assert_true(schema.is_derived_relation("TeamMembers"))
  assert_true(schema.is_derived_relation("UserProfile"))
  assert_true(schema.is_derived_relation("AllOrdersOwner"))
  assert_true(ctrl.derived_guard.is_derived_field("Order", "owner"))
  assert_true(ctrl.derived_guard.is_derived_field("Member", "team"))
  assert_true(ctrl.derived_guard.is_derived_field("User", "profile"))
  assert_true(ctrl.derived_guard.is_derived_field("AllOrders", "assigned_user"))
  assert_true(ctrl.derived_guard.is_derived_field("StdOrder", "assigned_user"))
  assert_true(ctrl.derived_guard.is_derived_field("VipOrder", "assigned_user"))

  let u = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("User", Map([("name", @driver.SqlValue::Text("Ada"))]))
  let uid = u.id().unwrap()
  let p = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Profile", Map([("bio", @driver.SqlValue::Text("bio"))]))
  let pid = p.id().unwrap()
  let t = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Team", Map([("label", @driver.SqlValue::Text("core"))]))
  let tid = t.id().unwrap()

  // 1. ManyToOne inline FK (`Order.owner`) rejected on create_fact and update_fact
  let mut blocked_m2o = false
  try {
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "Order",
        Map([
          ("title", @driver.SqlValue::Text("o1")),
          ("owner", @driver.SqlValue::Text(uid)),
        ]),
      )
  } catch {
    @runtime.RuntimeError::DerivedFieldWriteForbidden(entity~, field~) => {
      assert_eq(entity, "Order")
      assert_eq(field, "owner")
      blocked_m2o = true
    }
    _ => fail("expected DerivedFieldWriteForbidden for ManyToOne inline FK")
  }
  assert_true(blocked_m2o)

  let ok_order = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Order", Map([("title", @driver.SqlValue::Text("ok"))]))
  let mut blocked_m2o_upd = false
  try {
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .update_fact(
        "Order",
        @storage.MatchExp::Eq(
          "id",
          @driver.SqlValue::Text(ok_order.id().unwrap()),
        ),
        Map([("owner", @driver.SqlValue::Text(uid))]),
      )
  } catch {
    @runtime.RuntimeError::DerivedFieldWriteForbidden(entity~, field~) => {
      assert_eq(entity, "Order")
      assert_eq(field, "owner")
      blocked_m2o_upd = true
    }
    _ =>
      fail("expected DerivedFieldWriteForbidden on update_fact for ManyToOne")
  }
  assert_true(blocked_m2o_upd)

  // 2. OneToMany inline FK (`Member.team`) rejected on create_fact
  let mut blocked_o2m = false
  try {
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "Member",
        Map([
          ("handle", @driver.SqlValue::Text("m1")),
          ("team", @driver.SqlValue::Text(tid)),
        ]),
      )
  } catch {
    @runtime.RuntimeError::DerivedFieldWriteForbidden(entity~, field~) => {
      assert_eq(entity, "Member")
      assert_eq(field, "team")
      blocked_o2m = true
    }
    _ => fail("expected DerivedFieldWriteForbidden for OneToMany inline FK")
  }
  assert_true(blocked_o2m)

  // 3. OneToOne inline FK (`User.profile`) rejected on create_fact
  let mut blocked_o2o = false
  try {
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "User",
        Map([
          ("name", @driver.SqlValue::Text("Bob")),
          ("profile", @driver.SqlValue::Text(pid)),
        ]),
      )
  } catch {
    @runtime.RuntimeError::DerivedFieldWriteForbidden(entity~, field~) => {
      assert_eq(entity, "User")
      assert_eq(field, "profile")
      blocked_o2o = true
    }
    _ => fail("expected DerivedFieldWriteForbidden for OneToOne inline FK")
  }
  assert_true(blocked_o2o)

  // 4. MergedEntity concrete members (`StdOrder.assigned_user`, `VipOrder.assigned_user`) rejected
  for member_ent in ["StdOrder", "VipOrder"] {
    let mut blocked_merged = false
    try {
      let _ = ctrl
        .test_writer(@test_support.TestCap::mint())
        .create_fact(
          member_ent,
          Map([
            ("title", @driver.SqlValue::Text("m")),
            ("assigned_user", @driver.SqlValue::Text(uid)),
          ]),
        )
    } catch {
      @runtime.RuntimeError::DerivedFieldWriteForbidden(entity~, field~) => {
        assert_eq(entity, member_ent)
        assert_eq(field, "assigned_user")
        blocked_merged = true
      }
      _ =>
        fail(
          "expected DerivedFieldWriteForbidden for MergedEntity member inline FK",
        )
    }
    assert_true(blocked_merged)
    // Ordinary fact column on member still succeeds
    let ok = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        member_ent,
        Map([("title", @driver.SqlValue::Text("allowed"))]),
      )
    assert_eq(ok.get("title"), Some(@driver.SqlValue::Text("allowed")))
  }

  @driver.DatabaseDriver::close(driver)
}

///|
test "External ComputationBinding Invariant B: Schema::compile rejects EntityRetention on a state-derived ComputationBinding(Entity) target" {
  let ttl = @core.RetentionTtl::new(
    timestamp_property="created_at",
    max_age_ms=1000L,
  )
  let derived_log = @core.Entity::new(
    "DerivedLog",
    properties=[
      @core.Property::string("msg"),
      @core.Property::int("created_at"),
    ],
    retention=Some(@core.EntityRetention::Ttl(partition_by=[], ttl~)),
  )
  let fact_log = @core.Entity::new(
    "FactLog",
    properties=[
      @core.Property::string("msg"),
      @core.Property::int("created_at"),
    ],
    retention=Some(@core.EntityRetention::Ttl(partition_by=[], ttl~)),
  )
  let vocab = @core.SchemaModule::new("d_c7_01_inv_b_vocab", entities=[
    derived_log, fact_log,
  ])
  let rules = @core.SchemaModule::new("d_c7_01_inv_b_rules", computation_bindings=[
    @core.ComputationBinding::new(
      target=@core.BindingTarget::Entity("DerivedLog"),
      spec=@core.ComputationSpec::KeyedProjection(
        @core.KeyedProjectionSpec::single_source(
          record_name="FactLog",
          key_properties=["msg"],
          callback_name="proj_derived_log",
        ),
      ),
    ),
  ])
  // The KeyedProjection rows are recomputed from FactLog, so retention on them
  // cannot be honoured: the declaration is rejected at compile time and names
  // the deriving binding.
  let rejected = try {
    let _ = @core.Schema::compile([vocab, rules])
    None
  } catch {
    err => Some(err)
  }
  match rejected {
    Some(@core.SchemaError::InvalidRetention(entity~, detail~)) => {
      assert_eq(entity, "DerivedLog")
      assert_true(detail.contains("entity:DerivedLog"))
    }
    Some(_) =>
      fail("expected InvalidRetention on DerivedLog, got another SchemaError")
    None =>
      fail("expected InvalidRetention on DerivedLog, but the schema compiled")
  }
}

///|
async fn run_d_c7_01_invariant_c_on_driver(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let order = @core.Entity::new("Order", properties=[
    @core.Property::string("title", nullable=false),
    @core.Property::string("badge", nullable=false),
    @core.Property::string("status", nullable=false),
    @core.Property::string("reason", nullable=false),
  ])
  let tag = @core.Entity::new("Tag", properties=[
    @core.Property::string("label", nullable=false),
  ])
  let order_tag = @core.Relation::new(
    name=Some("OrderTag"),
    source="Order",
    source_property="tags",
    target="Tag",
    target_property="orders",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[@core.Property::string("computed_weight", nullable=false)],
  )
  let bug_item = @core.Entity::new("BugItem", properties=[
    @core.Property::string("title", nullable=false),
    @core.Property::string("triage_state", nullable=false),
    @core.Property::string("triage_owner", nullable=false),
  ])
  let task_item = @core.Entity::new("TaskItem", properties=[
    @core.Property::string("title", nullable=false),
    @core.Property::string("triage_state", nullable=false),
    @core.Property::string("triage_owner", nullable=false),
  ])
  let work_item = @core.Entity::merged(
    "WorkItem",
    input_entities=["BugItem", "TaskItem"],
    common_properties=[
      @core.Property::string("triage_state", nullable=false),
      @core.Property::string("triage_owner", nullable=false),
    ],
  )
  let vocab = @core.SchemaModule::new(
    "d_c7_01_inv_c_vocab",
    entities=[order, tag, bug_item, task_item, work_item],
    relations=[order_tag],
  )
  let rules = @core.SchemaModule::new("d_c7_01_inv_c_rules", computation_bindings=[
    @core.ComputationBinding::new(
      id=Some("Order.badge"),
      target=@core.BindingTarget::Property(record="Order", property="badge"),
      spec=@core.ComputationSpec::Custom(
        @core.CustomComputationSpec::new(name="calc_badge", attribute_query=[
          "*",
        ]),
      ),
    ),
    @core.ComputationBinding::new(
      id=Some("Order.status_reason"),
      target=@core.BindingTarget::Properties(record="Order", properties=[
        "status", "reason",
      ]),
      spec=@core.ComputationSpec::Custom(
        @core.CustomComputationSpec::new(name="calc_status_reason", attribute_query=[
          "*",
        ]),
      ),
    ),
    @core.ComputationBinding::new(
      id=Some("OrderTag.computed_weight"),
      target=@core.BindingTarget::Property(
        record="OrderTag",
        property="computed_weight",
      ),
      spec=@core.ComputationSpec::Custom(
        @core.CustomComputationSpec::new(name="calc_weight", attribute_query=[
          "*",
        ]),
      ),
    ),
    @core.ComputationBinding::new(
      id=Some("WorkItem.triage"),
      target=@core.BindingTarget::Properties(record="WorkItem", properties=[
        "triage_state", "triage_owner",
      ]),
      spec=@core.ComputationSpec::Custom(
        @core.CustomComputationSpec::new(name="calc_triage", attribute_query=[
          "*",
        ]),
      ),
    ),
  ])
  let schema = @core.Schema::compile([vocab, rules])
  // Verify compiled Schema authoritative field checks propagate through MergedEntity
  assert_true(schema.is_derived_field("Order", "badge"))
  assert_true(schema.is_derived_field("Order", "status"))
  assert_true(schema.is_derived_field("Order", "reason"))
  assert_true(schema.is_derived_field("OrderTag", "computed_weight"))
  assert_true(schema.is_derived_field("WorkItem", "triage_state"))
  assert_true(schema.is_derived_field("BugItem", "triage_state"))
  assert_true(schema.is_derived_field("TaskItem", "triage_owner"))
  assert_false(schema.is_derived_field("Order", "title"))
  assert_false(schema.is_derived_field("BugItem", "title"))

  let ctrl = @runtime.Controller::new(schema, driver)
  let badge_h : MockPropertiesHandle = {
    hid: "Order.badge",
    target_scope: @runtime.ComputationTarget::Property(
      entity="Order",
      property="badge",
    ),
    comp_kind: @runtime.ComputationKind::DataBased,
    data_deps: ["Order"],
    event_deps: [],
    inter_names: [],
    watched_by_record: Map([("Order", ["title"])]),
    on_full: async fn(
      ctx,
      hid,
    ) -> @runtime.ComputationOutput raise @runtime.RuntimeError {
      match hid {
        Some(id) =>
          match
            ctx.find_one(
              "Order",
              @storage.MatchExp::Eq("id", @driver.SqlValue::Text(id)),
            ) {
            Some(r) => {
              let t = r
                .get("title")
                .bind(@driver.SqlValue::as_text)
                .unwrap_or("")
              @runtime.ComputationOutput::Value(
                @driver.SqlValue::Text("B:" + t),
              )
            }
            None => @runtime.ComputationOutput::Skip
          }
        None => @runtime.ComputationOutput::Skip
      }
    },
    on_inc: fn(_ctx, _ev, _hid, _lv) { @runtime.ComputationOutput::Skip },
    on_ev: fn(_ctx, _ev, _hid, _cv) { @runtime.ComputationOutput::Skip },
    target_resolver: fn(_ctx, ev) {
      if ev.record_name == "Order" {
        [ev.record_id]
      } else {
        []
      }
    },
    invokes: 0,
  }
  let status_h : MockPropertiesHandle = {
    hid: "Order.status_reason",
    target_scope: @runtime.ComputationTarget::Properties(record="Order", properties=[
      "status", "reason",
    ]),
    comp_kind: @runtime.ComputationKind::DataBased,
    data_deps: ["Order"],
    event_deps: [],
    inter_names: [],
    watched_by_record: Map([("Order", ["title"])]),
    on_full: fn(_ctx, _hid) {
      @runtime.ComputationOutput::RecordPatch(
        Map([
          ("status", @driver.SqlValue::Text("pending")),
          ("reason", @driver.SqlValue::Text("auto")),
        ]),
      )
    },
    on_inc: fn(_ctx, _ev, _hid, _lv) { @runtime.ComputationOutput::Skip },
    on_ev: fn(_ctx, _ev, _hid, _cv) { @runtime.ComputationOutput::Skip },
    target_resolver: fn(_ctx, ev) {
      if ev.record_name == "Order" {
        [ev.record_id]
      } else {
        []
      }
    },
    invokes: 0,
  }
  let weight_h : MockPropertiesHandle = {
    hid: "OrderTag.computed_weight",
    target_scope: @runtime.ComputationTarget::Property(
      entity="OrderTag",
      property="computed_weight",
    ),
    comp_kind: @runtime.ComputationKind::DataBased,
    data_deps: ["OrderTag"],
    event_deps: [],
    inter_names: [],
    watched_by_record: Map([]),
    on_full: fn(_ctx, _hid) {
      @runtime.ComputationOutput::Value(@driver.SqlValue::Text("W:1"))
    },
    on_inc: fn(_ctx, _ev, _hid, _lv) { @runtime.ComputationOutput::Skip },
    on_ev: fn(_ctx, _ev, _hid, _cv) { @runtime.ComputationOutput::Skip },
    target_resolver: fn(_ctx, ev) {
      if ev.record_name == "OrderTag" {
        [ev.record_id]
      } else {
        []
      }
    },
    invokes: 0,
  }
  let triage_h : MockPropertiesHandle = {
    hid: "WorkItem.triage",
    target_scope: @runtime.ComputationTarget::Properties(record="WorkItem", properties=[
      "triage_state", "triage_owner",
    ]),
    comp_kind: @runtime.ComputationKind::DataBased,
    data_deps: ["WorkItem"],
    event_deps: [],
    inter_names: [],
    watched_by_record: Map([]),
    on_full: fn(_ctx, _hid) {
      @runtime.ComputationOutput::RecordPatch(
        Map([
          ("triage_state", @driver.SqlValue::Text("queued")),
          ("triage_owner", @driver.SqlValue::Text("bot")),
        ]),
      )
    },
    on_inc: fn(_ctx, _ev, _hid, _lv) { @runtime.ComputationOutput::Skip },
    on_ev: fn(_ctx, _ev, _hid, _cv) { @runtime.ComputationOutput::Skip },
    target_resolver: fn(_ctx, ev) {
      if ev.record_name == "WorkItem" ||
        ev.record_name == "BugItem" ||
        ev.record_name == "TaskItem" {
        [ev.record_id]
      } else {
        []
      }
    },
    invokes: 0,
  }

  ctrl.register_computation(@kernel.Cap::mint(), badge_h)
  ctrl.register_computation(@kernel.Cap::mint(), status_h)
  ctrl.register_computation(@kernel.Cap::mint(), weight_h)
  ctrl.register_computation(@kernel.Cap::mint(), triage_h)
  ctrl.setup()

  // 1. Order with nullable=false externally bound Property & Properties inserts cleanly!
  let ord = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Order", Map([("title", @driver.SqlValue::Text("hello"))]))
  let oid = ord.id().unwrap()
  let stored_ord = ctrl
    .find_one("Order", @storage.MatchExp::Eq("id", @driver.SqlValue::Text(oid)))
    .unwrap()
  assert_eq(stored_ord.get("badge"), Some(@driver.SqlValue::Text("B:hello")))
  assert_eq(stored_ord.get("status"), Some(@driver.SqlValue::Text("pending")))
  assert_eq(stored_ord.get("reason"), Some(@driver.SqlValue::Text("auto")))

  // DerivedFieldGuard still blocks direct writes to Order.badge / status / reason
  for col in ["badge", "status", "reason"] {
    let mut blocked = false
    try {
      let _ = ctrl
        .test_writer(@test_support.TestCap::mint())
        .create_fact(
          "Order",
          Map([
            ("title", @driver.SqlValue::Text("x")),
            (col, @driver.SqlValue::Text("forged")),
          ]),
        )
    } catch {
      @runtime.RuntimeError::DerivedFieldWriteForbidden(entity~, field~) => {
        assert_eq(entity, "Order")
        assert_eq(field, col)
        blocked = true
      }
      _ =>
        fail("expected DerivedFieldWriteForbidden on nullable=false bound col")
    }
    assert_true(blocked)
  }

  // 2. Relation with nullable=false externally bound property inserts cleanly & initializes!
  let tg = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Tag", Map([("label", @driver.SqlValue::Text("vip"))]))
  let tid = tg.id().unwrap()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation("OrderTag", oid, tid)
  let rels = ctrl.find_relations(
    "OrderTag",
    source_id=Some(oid),
    target_id=Some(tid),
  )
  assert_eq(rels.length(), 1)
  assert_eq(rels[0].get("computed_weight"), Some(@driver.SqlValue::Text("W:1")))
  let mut rel_blocked = false
  try {
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_relation(
        "OrderTag",
        oid,
        tid,
        properties=Map([("computed_weight", @driver.SqlValue::Text("forged"))]),
      )
  } catch {
    @runtime.RuntimeError::DerivedFieldWriteForbidden(entity~, field~) => {
      assert_eq(entity, "OrderTag")
      assert_eq(field, "computed_weight")
      rel_blocked = true
    }
    _ => fail("expected DerivedFieldWriteForbidden on relation bound col")
  }
  assert_true(rel_blocked)

  // 3. MergedEntity concrete members (`BugItem`, `TaskItem`) with nullable=false externally bound Properties
  //    insert cleanly without NOT NULL deadlock AND reject direct writes!
  let bug = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("BugItem", Map([("title", @driver.SqlValue::Text("crash"))]))
  let task = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("TaskItem", Map([("title", @driver.SqlValue::Text("ship"))]))
  assert_eq(bug.get("title"), Some(@driver.SqlValue::Text("crash")))
  assert_eq(task.get("title"), Some(@driver.SqlValue::Text("ship")))

  for pair in [("BugItem", "triage_state"), ("TaskItem", "triage_owner")] {
    let (ent_name, col_name) = pair
    let mut blocked = false
    try {
      let _ = ctrl
        .test_writer(@test_support.TestCap::mint())
        .create_fact(
          ent_name,
          Map([
            ("title", @driver.SqlValue::Text("bad")),
            (col_name, @driver.SqlValue::Text("forged")),
          ]),
        )
    } catch {
      @runtime.RuntimeError::DerivedFieldWriteForbidden(entity~, field~) => {
        assert_eq(entity, ent_name)
        assert_eq(field, col_name)
        blocked = true
      }
      _ => fail("expected DerivedFieldWriteForbidden on MergedEntity member")
    }
    assert_true(blocked)
  }
}

///|
async test "External ComputationBinding Invariant C (SQLite): external binding on nullable=false Property, Properties, Relation, and MergedEntity avoids NOT NULL deadlock" {
  let driver = @driver.SqliteDriver::open_memory()
  run_d_c7_01_invariant_c_on_driver(driver)
  @driver.DatabaseDriver::close(driver)
}

///|
async test "External ComputationBinding Invariant C (PostgreSQL): external binding on nullable=false Property, Properties, Relation, and MergedEntity avoids NOT NULL deadlock" {
  @driver.with_isolated_pg_db("d_c7_01_inv_c", async fn(pg) {
    run_d_c7_01_invariant_c_on_driver(pg)
  })
}
