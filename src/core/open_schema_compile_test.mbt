///|
/// Open Schema compilation verification suite:
/// - Multi-module Open Schema assembly & inline desugaring (`Schema::compile`)
/// - Compile-time Security Theorem 1 (unique derived owner + controlled `ExternalProcess`/`RecordStateMachine` state co-ownership)
/// - Compile-time Security Theorem 2 (stratified acyclic dependency graph across modules, views, sync events, and dotted relation paths)
/// - Compile-time Security Theorem 3 (monotonic `AND` policy conjunction & default Fail-Closed for `Protected` interactions)
/// - Complete v2 declaration validation (`CheckConstraint`, `IndexSpec`, `HierarchyMatch`, `JoinKeySpec`, `OutboxSpec`, `ScheduledTriggerSpec`, `ExternalProcessSpec`, annotations)
/// - Deterministic 40-seed `DecimalValue` exact arithmetic invariants (`mulberry32`).

///|
priv struct Mulberry32 {
  mut state : UInt32
}

///|
fn Mulberry32::new(seed : UInt32) -> Mulberry32 {
  { state: seed, }
}

///|
fn Mulberry32::next_u32(self : Mulberry32) -> UInt32 {
  self.state = self.state + 0x6D2B79F5U
  let mut t = self.state
  t = (t ^ (t >> 15)) * (t | 1U)
  t = t ^ (t + (t ^ (t >> 7)) * (t | 61U))
  t ^ (t >> 14)
}

///|
fn Mulberry32::next_int_range(
  self : Mulberry32,
  lo : Int32,
  hi : Int32,
) -> Int32 {
  let span = (hi - lo + 1).reinterpret_as_uint()
  lo + (self.next_u32() % span).reinterpret_as_int()
}

///|
test "multi-module Open Schema assembly, inline desugaring, derived views, and effective_conditions" {
  // Module 1: pure vocabulary (zero rule bindings, zero cross-module mutation)
  let mod_vocab = @core.SchemaModule::new(
    "vocab_core",
    entities=[
      @core.Entity::new("User", properties=[
        @core.Property::string("email"),
        @core.Property::string("displayName"),
      ]),
      @core.Entity::new("FileVersion", properties=[
        @core.Property::string("fileId"),
        @core.Property::int("sizeBytes"),
        @core.Property::int("durationMs"),
        @core.Property::string("mimeType"),
        @core.Property::timestamp("createdAt"),
      ]),
      @core.Entity::new(
        "FileNode",
        properties=[
          @core.Property::string("ownerId"),
          @core.Property::string("parentId"),
          @core.Property::string("currentVersionId"),
          @core.Property::int("durationMs"),
          @core.Property::string("mimeType"),
          @core.Property::int("versionCount"),
          @core.Property::int("totalBytes"),
          @core.Property::int("minSize"),
          @core.Property::int("maxSize"),
          @core.Property::int("latestSize"),
          @core.Property::string("label"),
        ],
        check_constraints=[
          @core.CheckConstraint::new(
            "non_neg_bytes",
            @core.ScalarExpr::gte(
              @core.ScalarExpr::col("totalBytes"),
              @core.ScalarExpr::int(0L),
            ),
          ),
        ],
        indexes=[
          @core.IndexSpec::new(
            "idx_file_parent",
            ["parentId"],
            where_clause=Some(
              @core.BoolExp::atom("parentId", @core.MatchOp::IsNotNull),
            ),
          ),
        ],
      ),
      @core.Entity::new("FolderSummary", properties=[
        @core.Property::string("folderKey"),
        @core.Property::int("fileCount"),
      ]),
      @core.Entity::new("RenderJob", properties=[
        @core.Property::string("fileId"),
        @core.Property::string("status"),
        @core.Property::string("errorMessage"),
        @core.Property::string("resultUrl"),
        @core.Property::int("version"),
        @core.Property::int("attemptFence"),
        @core.Property::timestamp("expiresAt"),
        @core.Property::decimal("cost", precision=18, scale=4),
      ]),
    ],
    dictionaries=[
      @core.RealDictionary::new("totalFiles", @core.ScalarType::Int),
    ],
    event_sources=[
      @core.EventSource::new("RenderWebhook", "_InteractionEvent_"),
    ],
    interactions=[
      @core.Interaction::public(
        name="GetFileNode",
        action=@core.Action::new("get", kind=@core.ActionKind::Get),
        data=Some(@core.Data::new("FileNode")),
      ),
      @core.Interaction::new(
        name="UpdateFileNode",
        action=@core.Action::new("update", kind=@core.ActionKind::Update),
        conditions=Some(
          @core.Conditions::single(
            @core.Condition::new("is_authenticated", handler_name=Some("auth")),
          ),
        ),
      ),
      @core.Interaction::new(
        name="StartRender",
        action=@core.Action::new("startRender", kind=@core.ActionKind::Create),
      ),
    ],
  )

  // Module 2: external drive derivations (Lookup, KeyEquiJoin aggregations, KeyedProjection) + PolicyBinding #1
  let equi_file_versions = @core.JoinKeySpec::equi_join([
    @core.KeyEquiJoinPair::new(host_property="id", source_property="fileId"),
  ])
  let mod_drive = @core.SchemaModule::new(
    "rules_drive",
    computation_bindings=[
      @core.ComputationBinding::new(
        target=@core.BindingTarget::Properties(record="FileNode", properties=[
          "durationMs", "mimeType",
        ]),
        spec=@core.ComputationSpec::Lookup(
          @core.LookupSpec::new(
            pointer_property="currentVersionId",
            target_entity="FileVersion",
            target_key="id",
            projections=[
              @core.LookupProjectionField::new(
                host_property="durationMs",
                target_property="durationMs",
              ),
              @core.LookupProjectionField::new(
                host_property="mimeType",
                target_property="mimeType",
              ),
            ],
            version=Some("v1"),
          ),
        ),
        version=Some("v1"),
      ),
      @core.ComputationBinding::new(
        target=@core.BindingTarget::Property(
          record="FileNode",
          property="versionCount",
        ),
        spec=@core.ComputationSpec::Count(
          @core.CountSpec::new(record_name="FileVersion"),
        ),
        join_key=Some(equi_file_versions),
      ),
      @core.ComputationBinding::new(
        target=@core.BindingTarget::Property(
          record="FileNode",
          property="totalBytes",
        ),
        spec=@core.ComputationSpec::Summation(
          @core.SummationSpec::new(
            record_name="FileVersion",
            value_field="sizeBytes",
          ),
        ),
        join_key=Some(equi_file_versions),
      ),
      @core.ComputationBinding::new(
        target=@core.BindingTarget::Property(
          record="FileNode",
          property="minSize",
        ),
        spec=@core.ComputationSpec::Min(
          @core.MinSpec::new(
            record_name="FileVersion",
            value_field="sizeBytes",
            join_key=Some(equi_file_versions),
          ),
        ),
      ),
      @core.ComputationBinding::new(
        target=@core.BindingTarget::Property(
          record="FileNode",
          property="maxSize",
        ),
        spec=@core.ComputationSpec::Max(
          @core.MaxSpec::new(
            record_name="FileVersion",
            value_field="sizeBytes",
            join_key=Some(equi_file_versions),
          ),
        ),
      ),
      @core.ComputationBinding::new(
        target=@core.BindingTarget::Property(
          record="FileNode",
          property="latestSize",
        ),
        spec=@core.ComputationSpec::LatestBy(
          @core.LatestBySpec::new(
            record_name="FileVersion",
            order_field="createdAt",
            value_field="sizeBytes",
            tie_breaker_field=Some("id"),
            join_key=Some(equi_file_versions),
          ),
        ),
      ),
      @core.ComputationBinding::new(
        target=@core.BindingTarget::Entity("FolderSummary"),
        spec=@core.ComputationSpec::KeyedProjection(
          @core.KeyedProjectionSpec::single_source(
            record_name="FileNode",
            key_properties=["folderKey"],
            callback_name="summarize_folder",
            attribute_query=["parentId", "totalBytes"],
          ),
        ),
      ),
      @core.ComputationBinding::new(
        target=@core.BindingTarget::Global("totalFiles"),
        spec=@core.ComputationSpec::Count(
          @core.CountSpec::new(record_name="FileNode"),
        ),
      ),
    ],
    policy_bindings=[
      @core.PolicyBinding::new(
        interaction_name="UpdateFileNode",
        conditions=@core.Conditions::single(
          @core.Condition::new("owns_file", handler_name=Some("check_owner")),
        ),
      ),
    ],
  )

  // Module 3: external RecordStateMachine + co-owning ExternalProcess + Outbox + ScheduledTrigger + PolicyBinding #2
  let mod_render = @core.SchemaModule::new(
    "rules_render",
    computation_bindings=[
      @core.ComputationBinding::new(
        target=@core.BindingTarget::Properties(record="RenderJob", properties=[
          "status", "errorMessage", "version",
        ]),
        spec=@core.ComputationSpec::RecordStateMachine(
          @core.RecordStateMachineSpec::new(
            state_property="status",
            owned_properties=["errorMessage"],
            states=[
              @core.StateNodeSpec::new("pending"),
              @core.StateNodeSpec::new("queued"),
              @core.StateNodeSpec::new("running"),
              @core.StateNodeSpec::new("done"),
              @core.StateNodeSpec::new("failed"),
              @core.StateNodeSpec::new("cancelled"),
              @core.StateNodeSpec::new("expired"),
            ],
            initial_state="pending",
            transfers=[
              @core.RecordStateTransferSpec::new(
                current="pending",
                next="queued",
                trigger_record="_InteractionEvent_",
                target_id_path="payload.jobId",
                trigger_match=Some(
                  @core.BoolExp::atom(
                    "interaction_name",
                    @core.MatchOp::eq(Json::string("StartRender")),
                  ),
                ),
                patch_fields=[
                  @core.FieldPatchSpec::new(
                    property="errorMessage",
                    expr=@core.FieldPatchExpr::Null,
                  ),
                ],
              ),
            ],
            version_property=Some("version"),
            expected_version_path=Some("payload.expectedVersion"),
            fence_property=Some("attemptFence"),
            expected_fence_path=Some("payload.expectedFence"),
          ),
        ),
      ),
    ],
    policy_bindings=[
      @core.PolicyBinding::new(
        interaction_name="StartRender",
        conditions=@core.Conditions::single(
          @core.Condition::new("has_quota", handler_name=Some("check_quota")),
        ),
      ),
      @core.PolicyBinding::new(
        interaction_name="UpdateFileNode",
        conditions=@core.Conditions::single(
          @core.Condition::new("not_locked", handler_name=Some("check_lock")),
        ),
      ),
    ],
    outboxes=[
      @core.OutboxSpec::new(
        name="render_job_outbox",
        topic="render.jobs",
        source_record="RenderJob",
        mutation_types=[
          @core.MutationEventKind::Create,
          @core.MutationEventKind::Update,
        ],
        interaction_names=["StartRender"],
        payload_fields=["fileId", "status", "attemptFence"],
        include_old_record=true,
      ),
    ],
    scheduled_triggers=[
      @core.ScheduledTriggerSpec::new(
        name="render_expiry_trigger",
        host_entity="RenderJob",
        due_at_property="expiresAt",
        fence_property=Some("attemptFence"),
        target_event_source=Some("RenderWebhook"),
        on_due_patches=[
          @core.FieldPatchSpec::new(
            property="status",
            expr=@core.FieldPatchExpr::literal(Json::string("expired")),
          ),
        ],
        payload_fields=["fileId"],
      ),
    ],
    external_processes=[
      @core.ExternalProcessSpec::new(
        name="video_renderer",
        host_entity="RenderJob",
        attempt_fence_property="attemptFence",
        outbox_topic="render.dispatch",
        state_property=Some("status"),
        trigger_state=Some("queued"),
        trigger_interaction_names=["StartRender"],
        input_projection=["fileId", "cost"],
        timeout_ms=Some(120000L),
        on_started=[
          @core.FieldPatchSpec::new(
            property="status",
            expr=@core.FieldPatchExpr::literal(Json::string("running")),
          ),
        ],
        on_completed=[
          @core.FieldPatchSpec::new(
            property="status",
            expr=@core.FieldPatchExpr::literal(Json::string("done")),
          ),
          @core.FieldPatchSpec::new(
            property="resultUrl",
            expr=@core.FieldPatchExpr::OutcomePath("output.url"),
          ),
        ],
        on_failed=[
          @core.FieldPatchSpec::new(
            property="status",
            expr=@core.FieldPatchExpr::literal(Json::string("failed")),
          ),
          @core.FieldPatchSpec::new(
            property="errorMessage",
            expr=@core.FieldPatchExpr::OutcomePath("error"),
          ),
        ],
        on_cancelled=[
          @core.FieldPatchSpec::new(
            property="status",
            expr=@core.FieldPatchExpr::literal(Json::string("cancelled")),
          ),
        ],
        on_expired=[
          @core.FieldPatchSpec::new(
            property="status",
            expr=@core.FieldPatchExpr::literal(Json::string("expired")),
          ),
        ],
      ),
    ],
  )

  // Module 4: inline entity & property computation desugared into unified bindings
  let mod_inline = @core.SchemaModule::new("rules_inline_audit", entities=[
    @core.Entity::new("AuditStat", properties=[
      @core.Property::int(
        "renderCount",
        computation=Some(
          @core.ComputationSpec::Count(
            @core.CountSpec::new(record_name="RenderJob"),
          ),
        ),
      ),
    ]),
  ])

  let schema = @core.Schema::compile([
    mod_vocab, mod_drive, mod_render, mod_inline,
  ])

  // Normalized bindings include both inline-desugared (1) and external (9) = 10 bindings
  assert_eq(schema.resolved_bindings().length(), 10)
  assert_true(
    schema.find_computation_binding("property:AuditStat.renderCount") is Some(_),
  )
  assert_eq(
    schema.find_computation_binding("property:AuditStat.renderCount").unwrap().module_name,
    Some("rules_inline_audit"),
  )
  assert_eq(
    schema
    .find_computation_binding("properties:FileNode.[durationMs,mimeType]")
    .unwrap().module_name,
    Some("rules_drive"),
  )

  // derived_fields reflects inline computation, external Property/Properties,
  // Lookup owned_properties, RecordStateMachine all_owned_properties (including version_property),
  // and ExternalProcess attempt_fence_property + state_property, excluding fact fields.
  let df = schema.derived_fields()
  assert_false(df.contains(("FileNode", "label")))
  assert_true(df.contains(("FileNode", "durationMs")))
  assert_true(df.contains(("FileNode", "mimeType")))
  assert_true(df.contains(("FileNode", "versionCount")))
  assert_true(df.contains(("FileNode", "totalBytes")))
  assert_true(df.contains(("FileNode", "minSize")))
  assert_true(df.contains(("FileNode", "maxSize")))
  assert_true(df.contains(("FileNode", "latestSize")))
  assert_true(df.contains(("RenderJob", "status")))
  assert_true(df.contains(("RenderJob", "errorMessage")))
  assert_true(df.contains(("RenderJob", "version")))
  assert_true(df.contains(("RenderJob", "attemptFence")))
  assert_true(df.contains(("AuditStat", "renderCount")))
  assert_false(df.contains(("FileNode", "ownerId")))
  assert_true(df.contains(("RenderJob", "resultUrl")))
  assert_false(df.contains(("RenderJob", "fileId")))

  // derived_entities includes external BindingTarget::Entity("FolderSummary")
  assert_true(schema.derived_entities().contains("FolderSummary"))
  assert_false(schema.derived_entities().contains("FileNode"))

  // Monotonic AND conjunction on UpdateFileNode: inline AND rules_drive AND rules_render
  let eff = schema.effective_conditions("UpdateFileNode")
  let expected_eff = @core.Conditions::and_(
    @core.Conditions::and_(
      @core.Conditions::single(
        @core.Condition::new("is_authenticated", handler_name=Some("auth")),
      ),
      @core.Conditions::single(
        @core.Condition::new("owns_file", handler_name=Some("check_owner")),
      ),
    ),
    @core.Conditions::single(
      @core.Condition::new("not_locked", handler_name=Some("check_lock")),
    ),
  )
  assert_eq(eff, Some(expected_eff))
  assert_eq(schema.effective_conditions("GetFileNode"), None)
  assert_true(schema.effective_conditions("StartRender") is Some(_))

  // Ports & topological order populated
  assert_eq(schema.outboxes().length(), 1)
  assert_eq(schema.scheduled_triggers().length(), 1)
  assert_eq(schema.external_processes().length(), 1)
  let topo = schema.plan().topological_order
  assert_eq(topo.length(), 10)
  // FileNode.totalBytes must come before FolderSummary (which reads FileNode.totalBytes)
  let mut idx_total_bytes = -1
  let mut idx_folder_summary = -1
  for i = 0; i < topo.length(); i = i + 1 {
    if topo[i] == "property:FileNode.totalBytes" {
      idx_total_bytes = i
    }
    if topo[i] == "entity:FolderSummary" {
      idx_folder_summary = i
    }
  }
  assert_true(idx_total_bytes >= 0 && idx_folder_summary >= 0)
  assert_true(idx_total_bytes < idx_folder_summary)

  // Empty module array compiles cleanly
  let empty_schema = @core.Schema::compile([])
  assert_eq(empty_schema.entities.length(), 0)
  assert_eq(empty_schema.resolved_bindings().length(), 0)
}

///|
test "Open Schema Theorem 1: unique derived owner rejection matrix and ExternalProcess/RecordStateMachine co-ownership rules" {
  let base_vocab = @core.SchemaModule::new("vocab", entities=[
    @core.Entity::new("Item", properties=[
      @core.Property::int("amount"),
      @core.Property::string("title"),
    ]),
    @core.Entity::new("Host", properties=[
      @core.Property::string("refId"),
      @core.Property::string("status"),
      @core.Property::string("errMsg"),
      @core.Property::int("ver"),
      @core.Property::int("fence"),
      @core.Property::string("badFenceStr"),
      @core.Property::int("cnt"),
      @core.Property::string("refTitle"),
    ]),
    @core.Entity::filtered(
      "FilteredItem",
      base_entity="Item",
      match_exp=@core.BoolExp::atom(
        "amount",
        @core.MatchOp::gt(Json::number(0.0)),
      ),
    ),
  ])

  let count_item = @core.ComputationSpec::Count(
    @core.CountSpec::new(record_name="Item"),
  )

  // 1. Two external bindings owning same property -> DuplicateDerivedOwner
  let mut err1 : @core.SchemaError? = None
  try {
    let _ = @core.Schema::compile([
      base_vocab,
      @core.SchemaModule::new("m1", computation_bindings=[
        @core.ComputationBinding::new(
          target=@core.BindingTarget::Property(record="Host", property="cnt"),
          spec=count_item,
        ),
      ]),
      @core.SchemaModule::new("m2", computation_bindings=[
        @core.ComputationBinding::new(
          target=@core.BindingTarget::Property(record="Host", property="cnt"),
          spec=count_item,
        ),
      ]),
    ])
  } catch {
    e => err1 = Some(e)
  }
  assert_true(
    err1
    is Some(
      @core.SchemaError::DuplicateDerivedOwner(target="property:Host.cnt", ..),
    ),
  )

  // 2. Inline computation + external binding on same property -> DuplicateDerivedOwner
  let mut err2 : @core.SchemaError? = None
  try {
    let _ = @core.Schema::compile([
      @core.SchemaModule::new("inline_mod", entities=[
        @core.Entity::new("A", properties=[@core.Property::int("x")]),
        @core.Entity::new("B", properties=[
          @core.Property::int(
            "n",
            computation=Some(
              @core.ComputationSpec::Count(
                @core.CountSpec::new(record_name="A"),
              ),
            ),
          ),
        ]),
      ]),
      @core.SchemaModule::new("ext_mod", computation_bindings=[
        @core.ComputationBinding::new(
          target=@core.BindingTarget::Property(record="B", property="n"),
          spec=@core.ComputationSpec::Count(
            @core.CountSpec::new(record_name="A"),
          ),
        ),
      ]),
    ])
  } catch {
    e => err2 = Some(e)
  }
  assert_true(
    err2
    is Some(@core.SchemaError::DuplicateDerivedOwner(target="property:B.n", ..)),
  )

  // 3. Duplicate inline computation + external binding on same property covered above;
  // verify a single external binding on Host.cnt succeeds without conflict.
  let ok_single = @core.Schema::compile([
    base_vocab,
    @core.SchemaModule::new("m_single_cnt", computation_bindings=[
      @core.ComputationBinding::new(
        target=@core.BindingTarget::Property(record="Host", property="cnt"),
        spec=count_item,
      ),
    ]),
  ])
  assert_true(ok_single.is_derived_field("Host", "cnt"))

  // 4. FilteredEntity + external ComputationBinding(Entity) -> DuplicateDerivedOwner
  let mut err4 : @core.SchemaError? = None
  try {
    let _ = @core.Schema::compile([
      base_vocab,
      @core.SchemaModule::new("m_filt_dup", computation_bindings=[
        @core.ComputationBinding::new(
          target=@core.BindingTarget::Entity("FilteredItem"),
          spec=@core.ComputationSpec::KeyedProjection(
            @core.KeyedProjectionSpec::single_source(
              record_name="Item",
              key_properties=["title"],
              callback_name="cb",
            ),
          ),
        ),
      ]),
    ])
  } catch {
    e => err4 = Some(e)
  }
  assert_true(
    err4
    is Some(
      @core.SchemaError::DuplicateDerivedOwner(target="entity:FilteredItem", ..),
    ),
  )

  // 5. Lookup multi-column conflict with another property binding -> DuplicateDerivedOwner
  let mut err5 : @core.SchemaError? = None
  try {
    let _ = @core.Schema::compile([
      base_vocab,
      @core.SchemaModule::new("m_lookup", computation_bindings=[
        @core.ComputationBinding::new(
          target=@core.BindingTarget::Properties(record="Host", properties=[
            "refTitle", "cnt",
          ]),
          spec=@core.ComputationSpec::Lookup(
            @core.LookupSpec::new(
              pointer_property="refId",
              target_entity="Item",
              projections=[
                @core.LookupProjectionField::new(
                  host_property="refTitle",
                  target_property="title",
                ),
                @core.LookupProjectionField::new(
                  host_property="cnt",
                  target_property="amount",
                ),
              ],
            ),
          ),
        ),
      ]),
      @core.SchemaModule::new("m_cnt_clash", computation_bindings=[
        @core.ComputationBinding::new(
          target=@core.BindingTarget::Property(record="Host", property="cnt"),
          spec=count_item,
        ),
      ]),
    ])
  } catch {
    e => err5 = Some(e)
  }
  assert_true(
    err5
    is Some(
      @core.SchemaError::DuplicateDerivedOwner(target="property:Host.cnt", ..),
    ),
  )

  // 6. RecordStateMachine owned_properties & version_property conflict -> DuplicateDerivedOwner
  let rsm_binding = @core.ComputationBinding::new(
    target=@core.BindingTarget::Properties(record="Host", properties=[
      "status", "errMsg",
    ]),
    spec=@core.ComputationSpec::RecordStateMachine(
      @core.RecordStateMachineSpec::new(
        state_property="status",
        owned_properties=["errMsg"],
        states=[
          @core.StateNodeSpec::new("idle"),
          @core.StateNodeSpec::new("queued"),
          @core.StateNodeSpec::new("done"),
        ],
        initial_state="idle",
        transfers=[],
        version_property=Some("ver"),
      ),
    ),
  )
  let mut err6 : @core.SchemaError? = None
  try {
    let _ = @core.Schema::compile([
      base_vocab,
      @core.SchemaModule::new("m_rsm", computation_bindings=[rsm_binding]),
      @core.SchemaModule::new("m_ver_clash", computation_bindings=[
        @core.ComputationBinding::new(
          target=@core.BindingTarget::Property(record="Host", property="ver"),
          spec=count_item,
        ),
      ]),
    ])
  } catch {
    e => err6 = Some(e)
  }
  assert_true(
    err6
    is Some(
      @core.SchemaError::DuplicateDerivedOwner(target="property:Host.ver", ..),
    ),
  )

  // 7. ExternalProcess attempt_fence_property is strictly exclusive (clash with Count or second ExternalProcess)
  let mut err7a : @core.SchemaError? = None
  try {
    let _ = @core.Schema::compile([
      base_vocab,
      @core.SchemaModule::new("m_fence_cnt", computation_bindings=[
        @core.ComputationBinding::new(
          target=@core.BindingTarget::Property(record="Host", property="fence"),
          spec=count_item,
        ),
      ]),
      @core.SchemaModule::new("m_ep", external_processes=[
        @core.ExternalProcessSpec::new(
          name="proc_a",
          host_entity="Host",
          attempt_fence_property="fence",
          outbox_topic="t",
        ),
      ]),
    ])
  } catch {
    e => err7a = Some(e)
  }
  assert_true(
    err7a
    is Some(
      @core.SchemaError::DuplicateDerivedOwner(target="property:Host.fence", ..),
    ),
  )

  let mut err7b : @core.SchemaError? = None
  try {
    let _ = @core.Schema::compile([
      base_vocab,
      @core.SchemaModule::new("m_ep_dup", external_processes=[
        @core.ExternalProcessSpec::new(
          name="proc_a",
          host_entity="Host",
          attempt_fence_property="fence",
          outbox_topic="t1",
        ),
        @core.ExternalProcessSpec::new(
          name="proc_b",
          host_entity="Host",
          attempt_fence_property="fence",
          outbox_topic="t2",
        ),
      ]),
    ])
  } catch {
    e => err7b = Some(e)
  }
  assert_true(
    err7b
    is Some(
      @core.SchemaError::DuplicateDerivedOwner(target="property:Host.fence", ..),
    ),
  )

  // 8. ExternalProcess co-owning state_property with non-RecordStateMachine (legacy StateMachine) -> DuplicateDerivedOwner
  let mut err8 : @core.SchemaError? = None
  try {
    let _ = @core.Schema::compile([
      base_vocab,
      @core.SchemaModule::new("m_old_sm", computation_bindings=[
        @core.ComputationBinding::new(
          target=@core.BindingTarget::Property(record="Host", property="status"),
          spec=@core.ComputationSpec::StateMachine(
            @core.StateMachineSpec::new(
              states=[@core.StateNodeSpec::new("queued")],
              initial_state="queued",
              transfers=[],
            ),
          ),
        ),
      ]),
      @core.SchemaModule::new("m_ep_bad_co", external_processes=[
        @core.ExternalProcessSpec::new(
          name="proc_old_sm",
          host_entity="Host",
          attempt_fence_property="fence",
          outbox_topic="t",
          state_property=Some("status"),
          trigger_state=Some("queued"),
        ),
      ]),
    ])
  } catch {
    e => err8 = Some(e)
  }
  assert_true(
    err8
    is Some(
      @core.SchemaError::DuplicateDerivedOwner(
        target="property:Host.status",
        ..
      ),
    ),
  )

  // 9. ExternalProcess + RecordStateMachine co-ownership with invalid trigger_state -> InvalidExternalProcess
  let mut err9a : @core.SchemaError? = None
  try {
    let _ = @core.Schema::compile([
      base_vocab,
      @core.SchemaModule::new("m_rsm", computation_bindings=[rsm_binding]),
      @core.SchemaModule::new("m_ep_bad_trigger", external_processes=[
        @core.ExternalProcessSpec::new(
          name="proc_bad_trig",
          host_entity="Host",
          attempt_fence_property="fence",
          outbox_topic="t",
          state_property=Some("status"),
          trigger_state=Some("nonexistent_state"),
        ),
      ]),
    ])
  } catch {
    e => err9a = Some(e)
  }
  assert_true(
    err9a
    is Some(
      @core.SchemaError::InvalidExternalProcess(process="proc_bad_trig", ..),
    ),
  )

  // 10. ExternalProcess + RecordStateMachine co-ownership with invalid terminal patch state -> InvalidExternalProcess
  let mut err9b : @core.SchemaError? = None
  try {
    let _ = @core.Schema::compile([
      base_vocab,
      @core.SchemaModule::new("m_rsm", computation_bindings=[rsm_binding]),
      @core.SchemaModule::new("m_ep_bad_term", external_processes=[
        @core.ExternalProcessSpec::new(
          name="proc_bad_term",
          host_entity="Host",
          attempt_fence_property="fence",
          outbox_topic="t",
          state_property=Some("status"),
          trigger_state=Some("queued"),
          on_failed=[
            @core.FieldPatchSpec::new(
              property="status",
              expr=@core.FieldPatchExpr::literal(
                Json::string("crashed_unknown"),
              ),
            ),
          ],
        ),
      ]),
    ])
  } catch {
    e => err9b = Some(e)
  }
  assert_true(
    err9b
    is Some(
      @core.SchemaError::InvalidExternalProcess(process="proc_bad_term", ..),
    ),
  )

  // 11. ExternalProcess attempt_fence_property with non-Int type -> InvalidExternalProcess
  let mut err10 : @core.SchemaError? = None
  try {
    let _ = @core.Schema::compile([
      base_vocab,
      @core.SchemaModule::new("m_ep_bad_fence_type", external_processes=[
        @core.ExternalProcessSpec::new(
          name="proc_str_fence",
          host_entity="Host",
          attempt_fence_property="badFenceStr",
          outbox_topic="t",
        ),
      ]),
    ])
  } catch {
    e => err10 = Some(e)
  }
  assert_true(
    err10
    is Some(
      @core.SchemaError::InvalidExternalProcess(process="proc_str_fence", ..),
    ),
  )
}

///|
test "Open Schema Theorem 2: stratified acyclic DAG detection across modules, views, sync events, and dotted relation paths" {
  // 1. Direct self-loop on Lookup
  let mut err_self : @core.SchemaError? = None
  try {
    let _ = @core.Schema::compile([
      @core.SchemaModule::new(
        "m_self",
        entities=[
          @core.Entity::new("Node", properties=[
            @core.Property::string("parentId"),
            @core.Property::string("path"),
          ]),
        ],
        computation_bindings=[
          @core.ComputationBinding::new(
            target=@core.BindingTarget::Property(record="Node", property="path"),
            spec=@core.ComputationSpec::Lookup(
              @core.LookupSpec::new(
                pointer_property="parentId",
                target_entity="Node",
                projections=[
                  @core.LookupProjectionField::new(
                    host_property="path",
                    target_property="path",
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    ])
  } catch {
    e => err_self = Some(e)
  }
  match err_self {
    Some(@core.SchemaError::CyclicDependency(cycle_path~, ..)) => {
      assert_true(cycle_path.length() >= 2)
      assert_eq(cycle_path[0], cycle_path[cycle_path.length() - 1])
    }
    _ => fail("expected CyclicDependency for self-loop Lookup")
  }

  // 2. 3-hop cross-module cycle: A.v <- B.v <- C.v <- A.v
  let vocab_abc = @core.SchemaModule::new("abc_vocab", entities=[
    @core.Entity::new("A", properties=[
      @core.Property::string("bRef"),
      @core.Property::int("v"),
    ]),
    @core.Entity::new("B", properties=[
      @core.Property::string("cRef"),
      @core.Property::int("v"),
    ]),
    @core.Entity::new("C", properties=[
      @core.Property::string("aRef"),
      @core.Property::int("v"),
    ]),
  ])
  let mod_ab = @core.SchemaModule::new("mod_ab", computation_bindings=[
    @core.ComputationBinding::new(
      target=@core.BindingTarget::Property(record="A", property="v"),
      spec=@core.ComputationSpec::Summation(
        @core.SummationSpec::new(record_name="B", value_field="v"),
      ),
      join_key=Some(
        @core.JoinKeySpec::equi_join([
          @core.KeyEquiJoinPair::new(host_property="bRef", source_property="id"),
        ]),
      ),
    ),
  ])
  let mod_bc = @core.SchemaModule::new("mod_bc", computation_bindings=[
    @core.ComputationBinding::new(
      target=@core.BindingTarget::Property(record="B", property="v"),
      spec=@core.ComputationSpec::Min(
        @core.MinSpec::new(
          record_name="C",
          value_field="v",
          join_key=Some(
            @core.JoinKeySpec::equi_join([
              @core.KeyEquiJoinPair::new(
                host_property="cRef",
                source_property="id",
              ),
            ]),
          ),
        ),
      ),
    ),
  ])
  let mod_ca = @core.SchemaModule::new("mod_ca", computation_bindings=[
    @core.ComputationBinding::new(
      target=@core.BindingTarget::Property(record="C", property="v"),
      spec=@core.ComputationSpec::Lookup(
        @core.LookupSpec::new(pointer_property="aRef", target_entity="A", projections=[
          @core.LookupProjectionField::new(
            host_property="v",
            target_property="v",
          ),
        ]),
      ),
    ),
  ])
  let mut err_3hop : @core.SchemaError? = None
  try {
    let _ = @core.Schema::compile([vocab_abc, mod_ab, mod_bc, mod_ca])
  } catch {
    e => err_3hop = Some(e)
  }
  match err_3hop {
    Some(@core.SchemaError::CyclicDependency(cycle_path~, ..)) => {
      assert_true(cycle_path.length() == 4)
      assert_eq(cycle_path[0], cycle_path[3])
      assert_true(cycle_path.contains("property:A.v"))
      assert_true(cycle_path.contains("property:B.v"))
      assert_true(cycle_path.contains("property:C.v"))
    }
    _ => fail("expected 3-hop CyclicDependency across modules")
  }

  // 3. Cross-entity synchronous event trigger cycle (Order.status <-> Payment.status)
  let mut err_event_cyc : @core.SchemaError? = None
  try {
    let _ = @core.Schema::compile([
      @core.SchemaModule::new(
        "ev_cyc",
        entities=[
          @core.Entity::new("Order", properties=[
            @core.Property::string("status"),
          ]),
          @core.Entity::new("Payment", properties=[
            @core.Property::string("status"),
            @core.Property::string("orderId"),
          ]),
        ],
        computation_bindings=[
          @core.ComputationBinding::new(
            target=@core.BindingTarget::Property(
              record="Order",
              property="status",
            ),
            spec=@core.ComputationSpec::RecordStateMachine(
              @core.RecordStateMachineSpec::new(
                state_property="status",
                states=[
                  @core.StateNodeSpec::new("open"),
                  @core.StateNodeSpec::new("paid"),
                ],
                initial_state="open",
                transfers=[
                  @core.RecordStateTransferSpec::new(
                    current="open",
                    next="paid",
                    trigger_record="Payment",
                    target_id_path="orderId",
                    trigger_mutation=@core.MutationEventKind::Update,
                    trigger_keys=["status"],
                  ),
                ],
              ),
            ),
          ),
          @core.ComputationBinding::new(
            target=@core.BindingTarget::Property(
              record="Payment",
              property="status",
            ),
            spec=@core.ComputationSpec::RecordStateMachine(
              @core.RecordStateMachineSpec::new(
                state_property="status",
                states=[
                  @core.StateNodeSpec::new("init"),
                  @core.StateNodeSpec::new("settled"),
                ],
                initial_state="init",
                transfers=[
                  @core.RecordStateTransferSpec::new(
                    current="init",
                    next="settled",
                    trigger_record="Order",
                    target_id_path="id",
                    trigger_mutation=@core.MutationEventKind::Update,
                    trigger_keys=["status"],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    ])
  } catch {
    e => err_event_cyc = Some(e)
  }
  match err_event_cyc {
    Some(@core.SchemaError::CyclicDependency(cycle_path~, ..)) => {
      assert_true(cycle_path.length() == 3)
      assert_eq(cycle_path[0], cycle_path[2])
    }
    _ => fail("expected CyclicDependency for sync event trigger cycle")
  }

  // 4. Cycle through FilteredEntity view (Order.score -> HighOrder -> Summary.cnt -> Order.score)
  let mut err_view_cyc : @core.SchemaError? = None
  try {
    let _ = @core.Schema::compile([
      @core.SchemaModule::new(
        "view_cyc",
        entities=[
          @core.Entity::new("Order", properties=[@core.Property::int("score")]),
          @core.Entity::filtered(
            "HighOrder",
            base_entity="Order",
            match_exp=@core.BoolExp::atom(
              "score",
              @core.MatchOp::gt(Json::number(10.0)),
            ),
          ),
          @core.Entity::new("Summary", properties=[@core.Property::int("cnt")]),
        ],
        computation_bindings=[
          @core.ComputationBinding::new(
            target=@core.BindingTarget::Property(
              record="Summary",
              property="cnt",
            ),
            spec=@core.ComputationSpec::Count(
              @core.CountSpec::new(record_name="HighOrder"),
            ),
          ),
          @core.ComputationBinding::new(
            target=@core.BindingTarget::Property(
              record="Order",
              property="score",
            ),
            spec=@core.ComputationSpec::Custom(
              @core.CustomComputationSpec::new(
                name="order_score_from_summary",
                data_deps=[
                  @core.DataDepSpec::new(
                    "sum",
                    @core.DataDepKind::RecordDep(
                      record_name="Summary",
                      attribute_query=["cnt"],
                      match_exp=None,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    ])
  } catch {
    e => err_view_cyc = Some(e)
  }
  assert_true(err_view_cyc is Some(@core.SchemaError::CyclicDependency(..)))

  // 5. Dotted relation path cycle (`post.status` in Count.match_exp on Approval <-> Post.status)
  let status_sm = @core.ComputationSpec::StateMachine(
    @core.StateMachineSpec::new(
      states=[
        @core.StateNodeSpec::new("draft"),
        @core.StateNodeSpec::new("approved"),
      ],
      initial_state="draft",
      transfers=[
        @core.StateTransferSpec::new(
          current="draft",
          next="approved",
          trigger_record="Post",
          target_id_path="id",
          trigger_mutation=@core.MutationEventKind::Update,
          trigger_keys=["approval_count"],
        ),
      ],
    ),
  )
  let cyclic_cnt = @core.ComputationSpec::Count(
    @core.CountSpec::new(
      record_name="Approval",
      property_name=Some("approvals"),
      match_exp=Some(
        @core.BoolExp::atom(
          "post.status",
          @core.MatchOp::eq(Json::string("approved")),
        ),
      ),
    ),
  )
  let post_ent = @core.Entity::new("Post", properties=[
    @core.Property::string("status", computation=Some(status_sm)),
    @core.Property::int("approval_count", computation=Some(cyclic_cnt)),
  ])
  let appr_ent = @core.Entity::new("Approval", properties=[
    @core.Property::string("reviewer"),
  ])
  let rel_pa = @core.Relation::new(
    name=Some("PostApprovals"),
    source="Post",
    source_property="approvals",
    target="Approval",
    target_property="post",
    cardinality=@core.Cardinality::OneToMany,
  )
  // Schema::compile catches it at compile time (Theorem 2)
  let mut err_dotted : @core.SchemaError? = None
  try {
    let _ = @core.Schema::compile([
      @core.SchemaModule::new("dotted_cyc", entities=[post_ent, appr_ent], relations=[
        rel_pa,
      ]),
    ])
  } catch {
    e => err_dotted = Some(e)
  }
  assert_true(err_dotted is Some(@core.SchemaError::CyclicDependency(..)))

  // Schema::new (legacy_compat) delegates to Schema::compile with enforce_acyclic_dependencies=false
  // and terminates cleanly without infinite loop
  let legacy_schema = @core.Schema::new(entities=[post_ent, appr_ent], relations=[
    rel_pa,
  ])
  assert_eq(legacy_schema.plan().topological_order.length(), 2)
}

///|
test "Open Schema Theorem 3: Protected Fail-Closed, Public exemption, PolicyBinding AND conjunction, and legacy_compat" {
  let vocab = @core.SchemaModule::new(
    "auth_vocab",
    entities=[
      @core.Entity::new("Doc", properties=[@core.Property::string("title")]),
    ],
    interactions=[
      @core.Interaction::public(
        name="ListDocs",
        action=@core.Action::new("list", kind=@core.ActionKind::Get),
        data=Some(@core.Data::new("Doc")),
      ),
      @core.Interaction::new(
        name="DeleteDoc",
        action=@core.Action::new("delete", kind=@core.ActionKind::Delete),
      ),
    ],
  )

  // 1. Default Schema::compile rejects Protected interaction with empty policy
  let mut err_unprotected : @core.SchemaError? = None
  try {
    let _ = @core.Schema::compile([vocab])
  } catch {
    e => err_unprotected = Some(e)
  }
  assert_true(
    err_unprotected
    is Some(
      @core.SchemaError::UnprotectedInteraction(interaction="DeleteDoc", ..),
    ),
  )

  // 2. Attaching PolicyBinding from an independent security module satisfies Fail-Closed
  let sec_mod_1 = @core.SchemaModule::new("sec_org", policy_bindings=[
    @core.PolicyBinding::new(
      interaction_name="DeleteDoc",
      conditions=@core.Conditions::single(
        @core.Condition::new("same_org", handler_name=Some("check_org")),
      ),
    ),
  ])
  let sec_mod_2 = @core.SchemaModule::new("sec_role", policy_bindings=[
    @core.PolicyBinding::new(
      interaction_name="DeleteDoc",
      conditions=@core.Conditions::single(
        @core.Condition::new("is_admin", handler_name=Some("check_admin")),
      ),
    ),
  ])
  let compiled = @core.Schema::compile([vocab, sec_mod_1, sec_mod_2])
  assert_eq(
    compiled.effective_conditions("DeleteDoc"),
    Some(
      @core.Conditions::and_(
        @core.Conditions::single(
          @core.Condition::new("same_org", handler_name=Some("check_org")),
        ),
        @core.Conditions::single(
          @core.Condition::new("is_admin", handler_name=Some("check_admin")),
        ),
      ),
    ),
  )

  // 3. PolicyBinding targeting unknown interaction -> UnknownReference
  let mut err_unknown_pb : @core.SchemaError? = None
  try {
    let _ = @core.Schema::compile([
      vocab,
      sec_mod_1,
      @core.SchemaModule::new("bad_pb", policy_bindings=[
        @core.PolicyBinding::new(
          interaction_name="GhostInteraction",
          conditions=@core.Conditions::single(
            @core.Condition::new("allow", predicate=Some(@core.BoolExp::True)),
          ),
        ),
      ]),
    ])
  } catch {
    e => err_unknown_pb = Some(e)
  }
  assert_true(
    err_unknown_pb
    is Some(
      @core.SchemaError::UnknownReference(
        owner_kind="PolicyBinding",
        ref_kind="Interaction",
        ref_name="GhostInteraction",
        ..
      ),
    ),
  )

  // 4. Schema::new delegates with legacy_compat (allows unprotected legacy test interaction)
  let legacy = @core.Schema::new(
    entities=[
      @core.Entity::new("Doc", properties=[@core.Property::string("title")]),
    ],
    interactions=[
      @core.Interaction::new(
        name="LegacyWrite",
        action=@core.Action::new("write", kind=@core.ActionKind::Create),
      ),
    ],
  )
  assert_eq(legacy.interactions.length(), 1)
  assert_eq(
    legacy.interactions[0].visibility,
    @core.InteractionVisibility::Protected,
  )
}

///|
test "v2 declarations validation matrix (CheckConstraint, IndexSpec, HierarchyMatch, JoinKeySpec, Outbox, Trigger, Annotations)" {
  let base_entities = [
    @core.Entity::new("Account", properties=[
      @core.Property::decimal("available", precision=18, scale=2),
      @core.Property::decimal("reserved", precision=18, scale=2),
      @core.Property::decimal("quota", precision=18, scale=2),
      @core.Property::string("embedding"),
      @core.Property::string("parentId"),
      @core.Property::timestamp("dueAt"),
      @core.Property::int("fence"),
    ]),
    @core.Entity::new("Entry", properties=[
      @core.Property::string("accountId"),
      @core.Property::decimal("amount", precision=18, scale=2),
    ]),
  ]

  // 1. CheckConstraint unknown column & empty Coalesce rejected
  let mut err_chk_col : @core.SchemaError? = None
  try {
    let _ = @core.Schema::compile([
      @core.SchemaModule::new("chk1", entities=[
        @core.Entity::new("Wallet", properties=[@core.Property::int("bal")], check_constraints=[
          @core.CheckConstraint::new(
            "bad_col",
            @core.ScalarExpr::gte(
              @core.ScalarExpr::col("missingCol"),
              @core.ScalarExpr::int(0L),
            ),
          ),
        ]),
      ]),
    ])
  } catch {
    e => err_chk_col = Some(e)
  }
  assert_true(
    err_chk_col
    is Some(
      @core.SchemaError::UnknownReference(owner_kind="CheckConstraint", ..),
    ),
  )

  let mut err_chk_coalesce : @core.SchemaError? = None
  try {
    let _ = @core.Schema::compile([
      @core.SchemaModule::new("chk2", entities=[
        @core.Entity::new("Wallet", properties=[@core.Property::int("bal")], check_constraints=[
          @core.CheckConstraint::new(
            "bad_coalesce",
            @core.ScalarExpr::gte(
              @core.ScalarExpr::Coalesce([]),
              @core.ScalarExpr::int(0L),
            ),
          ),
        ]),
      ]),
    ])
  } catch {
    e => err_chk_coalesce = Some(e)
  }
  assert_true(
    err_chk_coalesce is Some(@core.SchemaError::InvalidConstraint(..)),
  )

  // 2. IndexSpec validation: empty cols, unique Hnsw, Hnsw bad params, partial where with HierarchyMatch
  let bad_indexes = [
    @core.IndexSpec::new("empty_idx", []),
    @core.IndexSpec::new("dup_idx", ["available", "available"]),
    @core.IndexSpec::new(
      "uniq_gin",
      ["embedding"],
      unique=true,
      index_method=@core.IndexMethod::Gin,
    ),
    @core.IndexSpec::new(
      "multi_hnsw",
      ["available", "reserved"],
      index_method=@core.IndexMethod::Hnsw(
        metric=@core.VectorMetric::Cosine,
        m=16,
        ef_construction=64,
      ),
    ),
    @core.IndexSpec::new(
      "bad_hnsw_m",
      ["embedding"],
      index_method=@core.IndexMethod::Hnsw(
        metric=@core.VectorMetric::L2,
        m=0,
        ef_construction=64,
      ),
    ),
    @core.IndexSpec::new(
      "bad_where_hier",
      ["parentId"],
      where_clause=Some(
        @core.BoolExp::hierarchy_match(
          parent_key="parentId",
          root_id=Json::string("r0"),
        ),
      ),
    ),
  ]
  for bad_idx in bad_indexes {
    let mut saw_err = false
    try {
      let _ = @core.Schema::compile([
        @core.SchemaModule::new("idx_test", entities=[
          @core.Entity::new("Account", properties=base_entities[0].properties, indexes=[
            bad_idx,
          ]),
        ]),
      ])
    } catch {
      @core.SchemaError::InvalidIndex(..) => saw_err = true
      _ => ()
    }
    assert_true(saw_err)
  }

  // 3. HierarchyMatch max_depth <= 0 rejected
  let mut err_hier : @core.SchemaError? = None
  try {
    let _ = @core.Schema::compile([
      @core.SchemaModule::new("hier_bad", entities=[
        @core.Entity::new("Folder", properties=[
          @core.Property::string("parentId"),
        ]),
        @core.Entity::filtered(
          "SubTree",
          base_entity="Folder",
          match_exp=@core.BoolExp::hierarchy_match(
            parent_key="parentId",
            root_id=Json::string("root"),
            max_depth=0,
          ),
        ),
      ]),
    ])
  } catch {
    e => err_hier = Some(e)
  }
  assert_true(err_hier is Some(@core.SchemaError::ConflictingDeclaration(..)))

  // 4. JoinKeySpec validation: empty pairs, unknown property, unknown relation
  let mut err_jk_empty : @core.SchemaError? = None
  try {
    let _ = @core.Schema::compile([
      @core.SchemaModule::new("jk_bad", entities=base_entities, computation_bindings=[
        @core.ComputationBinding::new(
          target=@core.BindingTarget::Property(
            record="Account",
            property="available",
          ),
          spec=@core.ComputationSpec::Summation(
            @core.SummationSpec::new(record_name="Entry", value_field="amount"),
          ),
          join_key=Some(@core.JoinKeySpec::equi_join([])),
        ),
      ]),
    ])
  } catch {
    e => err_jk_empty = Some(e)
  }
  assert_true(err_jk_empty is Some(@core.SchemaError::InvalidComputation(..)))

  let mut err_jk_prop : @core.SchemaError? = None
  try {
    let _ = @core.Schema::compile([
      @core.SchemaModule::new("jk_bad2", entities=base_entities, computation_bindings=[
        @core.ComputationBinding::new(
          target=@core.BindingTarget::Property(
            record="Account",
            property="available",
          ),
          spec=@core.ComputationSpec::Min(
            @core.MinSpec::new(
              record_name="Entry",
              value_field="amount",
              join_key=Some(
                @core.JoinKeySpec::equi_join([
                  @core.KeyEquiJoinPair::new(
                    host_property="id",
                    source_property="nonExistentFk",
                  ),
                ]),
              ),
            ),
          ),
        ),
      ]),
    ])
  } catch {
    e => err_jk_prop = Some(e)
  }
  assert_true(
    err_jk_prop
    is Some(@core.SchemaError::UnknownReference(owner_kind="JoinKeySpec", ..)),
  )

  // 5. OutboxSpec & ScheduledTriggerSpec invalid declarations
  let mut err_ob : @core.SchemaError? = None
  try {
    let _ = @core.Schema::compile([
      @core.SchemaModule::new("ob_bad", entities=base_entities, outboxes=[
        @core.OutboxSpec::new(name="bad_ob", topic="", source_record="Account"),
      ]),
    ])
  } catch {
    e => err_ob = Some(e)
  }
  assert_true(err_ob is Some(@core.SchemaError::InvalidOutbox(..)))

  let mut err_trig : @core.SchemaError? = None
  try {
    let _ = @core.Schema::compile([
      @core.SchemaModule::new("trig_bad", entities=base_entities, scheduled_triggers=[
        @core.ScheduledTriggerSpec::new(
          name="bad_trig",
          host_entity="Account",
          due_at_property="embedding",
        ),
      ]),
    ])
  } catch {
    e => err_trig = Some(e)
  }
  assert_true(err_trig is Some(@core.SchemaError::InvalidScheduledTrigger(..)))

  // 6. Duplicate SchemaModule name & invalid module identifier
  let mut err_dup_mod : @core.SchemaError? = None
  try {
    let _ = @core.Schema::compile([
      @core.SchemaModule::new("dup_mod"),
      @core.SchemaModule::new("dup_mod"),
    ])
  } catch {
    e => err_dup_mod = Some(e)
  }
  assert_true(
    err_dup_mod
    is Some(
      @core.SchemaError::DuplicateName(kind="SchemaModule", name="dup_mod"),
    ),
  )

  // 7. External binding targeting EntityIdentity property rejected
  let mut err_id_ext : @core.SchemaError? = None
  try {
    let _ = @core.Schema::compile([
      @core.SchemaModule::new("id_vocab", entities=[
        @core.Entity::new(
          "Token",
          properties=[@core.Property::string("code")],
          identity=Some(@core.EntityIdentity::new("token_code", ["code"])),
        ),
      ]),
      @core.SchemaModule::new("id_bind", computation_bindings=[
        @core.ComputationBinding::new(
          target=@core.BindingTarget::Property(record="Token", property="code"),
          spec=@core.ComputationSpec::Custom(
            @core.CustomComputationSpec::new(name="compute_code"),
          ),
        ),
      ]),
    ])
  } catch {
    e => err_id_ext = Some(e)
  }
  assert_true(
    err_id_ext is Some(@core.SchemaError::InvalidIdentity(entity="Token", ..)),
  )
}

///|
test "40-seed deterministic DecimalValue algebraic invariants and Decimal(p,s) boundary validation" {
  // Valid Decimal(p, s) bounds
  let valid_bounds : Array[(Int32, Int32)] = [
    (1, 0),
    (1, 1),
    (18, 4),
    (38, 0),
    (38, 38),
  ]
  for pair in valid_bounds {
    let (p, s) = pair
    let _ = @core.Schema::compile([
      @core.SchemaModule::new("dec_ok", entities=[
        @core.Entity::new("M", properties=[
          @core.Property::decimal("v", precision=p, scale=s),
        ]),
      ]),
    ])
  }
  // Invalid Decimal(p, s) bounds
  let bad_bounds : Array[(Int32, Int32)] = [(0, 0), (39, 2), (10, -1), (10, 11)]
  for pair in bad_bounds {
    let (p, s) = pair
    let mut rejected = false
    try {
      let _ = @core.Schema::compile([
        @core.SchemaModule::new("dec_bad", entities=[
          @core.Entity::new("M", properties=[
            @core.Property::decimal("v", precision=p, scale=s),
          ]),
        ]),
      ])
    } catch {
      @core.SchemaError::InvalidPropertyType(..) => rejected = true
      _ => ()
    }
    assert_true(rejected)
  }

  // 40-seed deterministic Mulberry32 algebraic law verification
  for seed = 1; seed <= 40; seed = seed + 1 {
    let rng = Mulberry32::new(seed.reinterpret_as_uint())
    for _step = 0; _step < 15; _step = _step + 1 {
      let a_raw = rng.next_int_range(-999999, 999999).to_int64()
      let b_raw = rng.next_int_range(-999999, 999999).to_int64()
      let c_raw = rng.next_int_range(-999999, 999999).to_int64()
      let sa = rng.next_int_range(0, 6)
      let sb = rng.next_int_range(0, 6)
      let sc = rng.next_int_range(0, 6)

      let a = @core.DecimalValue::from_unscaled_int64(a_raw, sa)
      let b = @core.DecimalValue::from_unscaled_int64(b_raw, sb)
      let c = @core.DecimalValue::from_unscaled_int64(c_raw, sc)

      // String round-trip preserves exact value & scale
      assert_eq(@core.DecimalValue::from_string(a.to_string()), a)
      // Commutativity & associativity of add
      assert_true(a.add(b).numeric_eq(b.add(a)))
      assert_true(a.add(b).add(c).numeric_eq(a.add(b.add(c))))
      // Additive inverse
      assert_true(a.add(b).sub(b).numeric_eq(a))
      // Commutativity & distributivity of mul
      assert_true(a.mul(b).numeric_eq(b.mul(a)))
      assert_true(a.mul(b.add(c)).numeric_eq(a.mul(b).add(a.mul(c))))
      // Truncating division identity when b != 0: |a - q * b| < |b| * 10^(-target_scale)
      if !b.is_zero() {
        let target_scale = 4
        let q = a.div_trunc(b, target_scale)
        let rem = a.sub(q.mul(b)).abs()
        let bound = b
          .abs()
          .mul(@core.DecimalValue::from_unscaled_int64(1L, target_scale))
        assert_true(rem.compare(bound) < 0)
      }
    }
  }
}

///|
test "additional edge-case guard matrix (Relation bindings, RelationPath join keys, Lookup/KeyedProjection/RSM/Annotation guards)" {
  let mod_base = @core.SchemaModule::new(
    "edge_base",
    entities=[
      @core.Entity::new("Author", properties=[
        @core.Property::string("name"),
        @core.Property::int("postCount"),
      ]),
      @core.Entity::new("Post", properties=[
        @core.Property::string("title"),
        @core.Property::string("authorId"),
        @core.Property::string("authorName"),
        @core.Property::string("status"),
        @core.Property::string("note"),
        @core.Property::string("badVerStr"),
      ]),
      @core.Entity::new("Tag", properties=[@core.Property::string("label")]),
      @core.Entity::merged("UnifiedContent", input_entities=["Post", "Tag"]),
    ],
    relations=[
      @core.Relation::new(
        name=Some("AuthorPosts"),
        source="Author",
        source_property="posts",
        target="Post",
        target_property="author",
        cardinality=@core.Cardinality::OneToMany,
      ),
      @core.Relation::new(
        name=Some("DerivedLinks"),
        source="Post",
        source_property="tags",
        target="Tag",
        target_property="posts",
        cardinality=@core.Cardinality::ManyToMany,
        properties=[@core.Property::int("weight")],
      ),
      @core.Relation::filtered(
        name="ActiveAuthorPosts",
        base_relation="AuthorPosts",
        source="Author",
        source_property="activePosts",
        target="Post",
        target_property="activeAuthor",
        cardinality=@core.Cardinality::OneToMany,
        match_exp=@core.BoolExp::True,
      ),
    ],
  )

  // 1. Valid JoinKeySpec::RelationPath + external BindingTarget::Relation -> derived_relations reflects it
  let ok_schema = @core.Schema::compile([
    mod_base,
    @core.SchemaModule::new("edge_rules", computation_bindings=[
      @core.ComputationBinding::new(
        target=@core.BindingTarget::Property(
          record="Author",
          property="postCount",
        ),
        spec=@core.ComputationSpec::Count(
          @core.CountSpec::new(record_name="Post"),
        ),
        join_key=Some(
          @core.JoinKeySpec::relation_path(
            "AuthorPosts",
            direction=@core.JoinDirection::FromSource,
          ),
        ),
      ),
      @core.ComputationBinding::new(
        target=@core.BindingTarget::Relation("DerivedLinks"),
        spec=@core.ComputationSpec::KeyedProjection(
          @core.KeyedProjectionSpec::single_source(
            record_name="Post",
            key_properties=["weight"],
            callback_name="derive_links",
          ),
        ),
      ),
    ]),
  ])
  assert_true(ok_schema.derived_relations().contains("DerivedLinks"))
  assert_true(ok_schema.derived_relations().contains("ActiveAuthorPosts"))
  assert_false(ok_schema.derived_relations().contains("AuthorPosts"))

  // 2. MergedEntity + external BindingTarget::Entity -> DuplicateDerivedOwner
  let mut err_merged : @core.SchemaError? = None
  try {
    let _ = @core.Schema::compile([
      mod_base,
      @core.SchemaModule::new("m_merged_dup", computation_bindings=[
        @core.ComputationBinding::new(
          target=@core.BindingTarget::Entity("UnifiedContent"),
          spec=@core.ComputationSpec::KeyedProjection(
            @core.KeyedProjectionSpec::single_source(
              record_name="Post",
              key_properties=["title"],
              callback_name="cb",
            ),
          ),
        ),
      ]),
    ])
  } catch {
    e => err_merged = Some(e)
  }
  assert_true(
    err_merged
    is Some(
      @core.SchemaError::DuplicateDerivedOwner(
        target="entity:UnifiedContent",
        ..
      ),
    ),
  )

  // 3. FilteredRelation + external BindingTarget::Relation -> DuplicateDerivedOwner
  let mut err_frel : @core.SchemaError? = None
  try {
    let _ = @core.Schema::compile([
      mod_base,
      @core.SchemaModule::new("m_frel_dup", computation_bindings=[
        @core.ComputationBinding::new(
          target=@core.BindingTarget::Relation("ActiveAuthorPosts"),
          spec=@core.ComputationSpec::Custom(
            @core.CustomComputationSpec::new(name="frel_override"),
          ),
        ),
      ]),
    ])
  } catch {
    e => err_frel = Some(e)
  }
  assert_true(
    err_frel
    is Some(
      @core.SchemaError::DuplicateDerivedOwner(
        target="relation:ActiveAuthorPosts",
        ..
      ),
    ),
  )

  // 4. Duplicate explicit ComputationBinding.id on distinct targets -> DuplicateName
  let mut err_dup_bid : @core.SchemaError? = None
  try {
    let _ = @core.Schema::compile([
      mod_base,
      @core.SchemaModule::new("m_dup_bid", computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("same_explicit_id"),
          target=@core.BindingTarget::Property(
            record="Author",
            property="postCount",
          ),
          spec=@core.ComputationSpec::Count(
            @core.CountSpec::new(record_name="Post"),
          ),
        ),
        @core.ComputationBinding::new(
          id=Some("same_explicit_id"),
          target=@core.BindingTarget::Property(record="Post", property="note"),
          spec=@core.ComputationSpec::Custom(
            @core.CustomComputationSpec::new(name="note_calc"),
          ),
        ),
      ]),
    ])
  } catch {
    e => err_dup_bid = Some(e)
  }
  assert_true(
    err_dup_bid
    is Some(
      @core.SchemaError::DuplicateName(
        kind="ComputationBinding",
        name="same_explicit_id",
      ),
    ),
  )

  // 5. JoinKeySpec::RelationPath with mismatched direction/endpoints -> InvalidComputation
  let mut err_rel_dir : @core.SchemaError? = None
  try {
    let _ = @core.Schema::compile([
      mod_base,
      @core.SchemaModule::new("m_bad_dir", computation_bindings=[
        @core.ComputationBinding::new(
          target=@core.BindingTarget::Property(
            record="Author",
            property="postCount",
          ),
          spec=@core.ComputationSpec::Count(
            @core.CountSpec::new(record_name="Post"),
          ),
          join_key=Some(
            @core.JoinKeySpec::relation_path(
              "AuthorPosts",
              direction=@core.JoinDirection::FromTarget,
            ),
          ),
        ),
      ]),
    ])
  } catch {
    e => err_rel_dir = Some(e)
  }
  assert_true(err_rel_dir is Some(@core.SchemaError::InvalidComputation(..)))

  // 6. RecordStateMachine with non-Int version_property & unowned patch_fields rejected
  let mut err_rsm_ver : @core.SchemaError? = None
  try {
    let _ = @core.Schema::compile([
      mod_base,
      @core.SchemaModule::new("m_rsm_ver", computation_bindings=[
        @core.ComputationBinding::new(
          target=@core.BindingTarget::Property(record="Post", property="status"),
          spec=@core.ComputationSpec::RecordStateMachine(
            @core.RecordStateMachineSpec::new(
              state_property="status",
              states=[@core.StateNodeSpec::new("draft")],
              initial_state="draft",
              transfers=[],
              version_property=Some("badVerStr"),
            ),
          ),
        ),
      ]),
    ])
  } catch {
    e => err_rsm_ver = Some(e)
  }
  assert_true(err_rsm_ver is Some(@core.SchemaError::InvalidComputation(..)))

  let mut err_rsm_patch : @core.SchemaError? = None
  try {
    let _ = @core.Schema::compile([
      mod_base,
      @core.SchemaModule::new("m_rsm_patch", computation_bindings=[
        @core.ComputationBinding::new(
          target=@core.BindingTarget::Property(record="Post", property="status"),
          spec=@core.ComputationSpec::RecordStateMachine(
            @core.RecordStateMachineSpec::new(
              state_property="status",
              states=[
                @core.StateNodeSpec::new("draft"),
                @core.StateNodeSpec::new("live"),
              ],
              initial_state="draft",
              transfers=[
                @core.RecordStateTransferSpec::new(
                  current="draft",
                  next="live",
                  trigger_record="_InteractionEvent_",
                  target_id_path="payload.id",
                  patch_fields=[
                    @core.FieldPatchSpec::new(
                      property="note",
                      expr=@core.FieldPatchExpr::literal(Json::string("hi")),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ]),
    ])
  } catch {
    e => err_rsm_patch = Some(e)
  }
  assert_true(err_rsm_patch is Some(@core.SchemaError::InvalidComputation(..)))

  // 7. Invalid FieldSensitivity::Pii, StorageMode::ExternalBlobRef, TransactionalAudit TTL, Replica staleness
  let mut err_pii : @core.SchemaError? = None
  try {
    let _ = @core.Schema::compile([
      @core.SchemaModule::new("m_bad_pii", entities=[
        @core.Entity::new("U", properties=[
          @core.Property::string(
            "email",
            sensitivity=@core.FieldSensitivity::Pii(
              subject_kind="bad-kind",
              subject_key_path="id",
            ),
          ),
        ]),
      ]),
    ])
  } catch {
    e => err_pii = Some(e)
  }
  assert_true(err_pii is Some(@core.SchemaError::InvalidIdentifier(..)))

  let mut err_blob : @core.SchemaError? = None
  try {
    let _ = @core.Schema::compile([
      @core.SchemaModule::new("m_bad_blob", entities=[
        @core.Entity::new("U", properties=[
          @core.Property::json(
            "doc",
            storage_mode=@core.StorageMode::ExternalBlobRef(max_inline_bytes=-1),
          ),
        ]),
      ]),
    ])
  } catch {
    e => err_blob = Some(e)
  }
  assert_true(err_blob is Some(@core.SchemaError::ConflictingDeclaration(..)))

  let mut err_ttl : @core.SchemaError? = None
  try {
    let _ = @core.Schema::compile([
      @core.SchemaModule::new("m_bad_ttl", interactions=[
        @core.Interaction::public(
          name="AuditPing",
          action=@core.Action::new("ping", kind=@core.ActionKind::Get),
          persistence=@core.EventPersistence::TransactionalAudit(
            capture_result_ids=false,
            retention_ttl_ms=Some(0L),
          ),
        ),
      ]),
    ])
  } catch {
    e => err_ttl = Some(e)
  }
  assert_true(err_ttl is Some(@core.SchemaError::InvalidInteraction(..)))

  let mut err_rep : @core.SchemaError? = None
  try {
    let _ = @core.Schema::compile([
      @core.SchemaModule::new("m_bad_rep", interactions=[
        @core.Interaction::public(
          name="RepPing",
          action=@core.Action::new("ping", kind=@core.ActionKind::Get),
          read_consistency=@core.ReadConsistency::Replica(
            max_staleness_ms=Some(-5L),
          ),
        ),
      ]),
    ])
  } catch {
    e => err_rep = Some(e)
  }
  assert_true(err_rep is Some(@core.SchemaError::InvalidInteraction(..)))

  // 8. MergedEntity.common_properties & MergedRelation.common_properties support both inline & external ComputationBindings
  let m_compiled = @core.Schema::compile([
    @core.SchemaModule::new(
      "merged_props_vocab",
      entities=[
        @core.Entity::new("Person", properties=[@core.Property::string("name")]),
        @core.Entity::new("Bot", properties=[@core.Property::string("name")]),
        @core.Entity::merged("Actor", input_entities=["Person", "Bot"], common_properties=[
          @core.Property::int(
            "inlineCnt",
            computation=Some(
              @core.ComputationSpec::Count(
                @core.CountSpec::new(record_name="Person"),
              ),
            ),
          ),
          @core.Property::int("extCnt"),
        ]),
      ],
      relations=[
        @core.Relation::new(
          name=Some("Follow1"),
          source="Person",
          source_property="f1",
          target="Bot",
          target_property="b1",
          cardinality=@core.Cardinality::ManyToMany,
        ),
        @core.Relation::merged(
          name="AllFollows",
          input_relations=["Follow1"],
          source="Actor",
          source_property="allF",
          target="Actor",
          target_property="allB",
          cardinality=@core.Cardinality::ManyToMany,
          common_properties=[@core.Property::int("edgeScore")],
        ),
      ],
    ),
    @core.SchemaModule::new("merged_props_rules", computation_bindings=[
      @core.ComputationBinding::new(
        target=@core.BindingTarget::Property(record="Actor", property="extCnt"),
        spec=@core.ComputationSpec::Count(
          @core.CountSpec::new(record_name="Bot"),
        ),
      ),
      @core.ComputationBinding::new(
        target=@core.BindingTarget::Property(
          record="AllFollows",
          property="edgeScore",
        ),
        spec=@core.ComputationSpec::Count(
          @core.CountSpec::new(record_name="Person"),
        ),
      ),
    ]),
  ])
  assert_true(m_compiled.derived_fields().contains(("Actor", "inlineCnt")))
  assert_true(m_compiled.derived_fields().contains(("Actor", "extCnt")))
  assert_true(m_compiled.derived_fields().contains(("AllFollows", "edgeScore")))
}

///|
test "RecordStateMachine target_lookup_key uniqueness validation, Pass 5 index inference, and strict co-owned state checks" {
  let account = @core.Entity::new(
    "LedgerAccount",
    properties=[
      @core.Property::string("workspace_id"),
      @core.Property::string("region"),
      @core.Property::string("status", nullable=true),
      @core.Property::decimal("available", precision=18, scale=4),
      @core.Property::int("attempt_fence"),
      @core.Property::string("hint", nullable=true),
      @core.Property::string("result_url", nullable=true),
      @core.Property::timestamp("due_at", nullable=true),
      @core.Property::int("due_hits", nullable=true),
    ],
    constraints=[
      @core.UniqueConstraint::new("uq_workspace", ["workspace_id"]),
      @core.UniqueConstraint::new(
        "uq_partial_region",
        ["region"],
        where_clause=Some(
          @core.BoolExp::atom("region", @core.MatchOp::IsNotNull),
        ),
      ),
    ],
  )
  let item = @core.Entity::new("LedgerItem", properties=[
    @core.Property::string("acct_id"),
  ])
  let rsm_ok = @core.RecordStateMachineSpec::new(
    state_property="status",
    owned_properties=["available"],
    target_lookup_key=Some("workspace_id"),
    states=[
      @core.StateNodeSpec::new("active"),
      @core.StateNodeSpec::new("running"),
      @core.StateNodeSpec::new("done"),
      @core.StateNodeSpec::new("failed"),
    ],
    initial_state="active",
    transfers=[],
  )
  // Valid target_lookup_key backed by single-column unconditional UniqueConstraint + valid static If on co-owned state_property
  let ep_if_ok = @core.ExternalProcessSpec::new(
    name="ep_if_ok",
    host_entity="LedgerAccount",
    attempt_fence_property="attempt_fence",
    outbox_topic="ledger.jobs",
    state_property=Some("status"),
    trigger_state=Some("running"),
    on_completed=[
      @core.FieldPatchSpec::new(
        property="status",
        expr=@core.FieldPatchExpr::If(
          cond=@core.ScalarExpr::eq(
            @core.ScalarExpr::col("hint"),
            @core.ScalarExpr::str("ok"),
          ),
          then_expr=@core.FieldPatchExpr::literal(Json::string("done")),
          else_expr=@core.FieldPatchExpr::Scalar(
            @core.ScalarExpr::if_(
              cond=@core.ScalarExpr::IsNotNull(@core.ScalarExpr::col("hint")),
              then_expr=@core.ScalarExpr::str("failed"),
              else_expr=@core.ScalarExpr::str("active"),
            ),
          ),
        ),
      ),
      @core.FieldPatchSpec::new(
        property="result_url",
        expr=@core.FieldPatchExpr::OutcomePath("url"),
      ),
    ],
  )
  let st_ok = @core.ScheduledTriggerSpec::new(
    name="st_due_ok",
    host_entity="LedgerAccount",
    due_at_property="due_at",
    on_due_patches=[
      @core.FieldPatchSpec::new(
        property="status",
        expr=@core.FieldPatchExpr::literal(Json::string("failed")),
      ),
      @core.FieldPatchSpec::new(
        property="due_hits",
        expr=@core.FieldPatchExpr::IncrementInt(field="due_hits", delta=1L),
      ),
    ],
  )
  let compiled_ok = @core.Schema::compile([
    @core.SchemaModule::new(
      "ledger_ok",
      entities=[account, item],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("rsm_ledger_ok"),
          target=@core.BindingTarget::Properties(record="LedgerAccount", properties=[
            "status", "available",
          ]),
          spec=@core.ComputationSpec::RecordStateMachine(rsm_ok),
        ),
      ],
      external_processes=[ep_if_ok],
      scheduled_triggers=[st_ok],
    ),
  ])
  let df = compiled_ok.derived_fields()
  assert_true(df.contains(("LedgerAccount", "result_url")))
  assert_true(df.contains(("LedgerAccount", "due_hits")))
  assert_true(df.contains(("LedgerAccount", "status")))
  assert_true(df.contains(("LedgerAccount", "attempt_fence")))
  assert_false(df.contains(("LedgerAccount", "workspace_id")))

  // Entity.identity single-column natural key also accepted for target_lookup_key
  let id_ent = @core.Entity::new(
    "IdentHost",
    properties=[
      @core.Property::string("ext_code"),
      @core.Property::string("status", nullable=true),
    ],
    identity=Some(@core.EntityIdentity::new("id_ext_code", ["ext_code"])),
  )
  let _ = @core.Schema::compile([
    @core.SchemaModule::new("ident_ok", entities=[id_ent], computation_bindings=[
      @core.ComputationBinding::new(
        id=Some("rsm_ident_ok"),
        target=@core.BindingTarget::Property(
          record="IdentHost",
          property="status",
        ),
        spec=@core.ComputationSpec::RecordStateMachine(
          @core.RecordStateMachineSpec::new(
            state_property="status",
            target_lookup_key=Some("ext_code"),
            states=[@core.StateNodeSpec::new("init")],
            initial_state="init",
            transfers=[],
          ),
        ),
      ),
    ]),
  ])

  // Partial unique constraint is rejected for target_lookup_key
  let mut partial_err : @core.SchemaError? = None
  try {
    let _ = @core.Schema::compile([
      @core.SchemaModule::new("partial_bad", entities=[account], computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("rsm_partial_bad"),
          target=@core.BindingTarget::Property(
            record="LedgerAccount",
            property="status",
          ),
          spec=@core.ComputationSpec::RecordStateMachine(
            @core.RecordStateMachineSpec::new(
              state_property="status",
              target_lookup_key=Some("region"),
              states=[@core.StateNodeSpec::new("active")],
              initial_state="active",
              transfers=[],
            ),
          ),
        ),
      ]),
    ])
  } catch {
    e => partial_err = Some(e)
  }
  assert_true(partial_err is Some(@core.SchemaError::InvalidComputation(..)))

  // Non-unique property is rejected for target_lookup_key
  let mut nonuniq_err : @core.SchemaError? = None
  try {
    let _ = @core.Schema::compile([
      @core.SchemaModule::new("nonuniq_bad", entities=[account], computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("rsm_nonuniq_bad"),
          target=@core.BindingTarget::Property(
            record="LedgerAccount",
            property="status",
          ),
          spec=@core.ComputationSpec::RecordStateMachine(
            @core.RecordStateMachineSpec::new(
              state_property="status",
              target_lookup_key=Some("hint"),
              states=[@core.StateNodeSpec::new("active")],
              initial_state="active",
              transfers=[],
            ),
          ),
        ),
      ]),
    ])
  } catch {
    e => nonuniq_err = Some(e)
  }
  assert_true(nonuniq_err is Some(@core.SchemaError::InvalidComputation(..)))

  // Dynamic OutcomePath or If with dynamic leaf on co-owned state_property rejected
  for
    bad_expr in [
      @core.FieldPatchExpr::OutcomePath("dynamic_state"),
      @core.FieldPatchExpr::EventPath("state"),
      @core.FieldPatchExpr::HostField("hint"),
      @core.FieldPatchExpr::If(
        cond=@core.ScalarExpr::bool_(true),
        then_expr=@core.FieldPatchExpr::literal(Json::string("done")),
        else_expr=@core.FieldPatchExpr::OutcomePath("other_state"),
      ),
    ] {
    let mut co_err : @core.SchemaError? = None
    try {
      let _ = @core.Schema::compile([
        @core.SchemaModule::new(
          "co_dyn_bad",
          entities=[account],
          computation_bindings=[
            @core.ComputationBinding::new(
              id=Some("rsm_co_bad"),
              target=@core.BindingTarget::Property(
                record="LedgerAccount",
                property="status",
              ),
              spec=@core.ComputationSpec::RecordStateMachine(rsm_ok),
            ),
          ],
          external_processes=[
            @core.ExternalProcessSpec::new(
              name="ep_dyn_bad",
              host_entity="LedgerAccount",
              attempt_fence_property="attempt_fence",
              outbox_topic="ledger.jobs",
              state_property=Some("status"),
              trigger_state=Some("running"),
              on_completed=[
                @core.FieldPatchSpec::new(property="status", expr=bad_expr),
              ],
            ),
          ],
        ),
      ])
    } catch {
      e => co_err = Some(e)
    }
    assert_true(
      co_err
      is Some(
        @core.SchemaError::InvalidExternalProcess(process="ep_dyn_bad", ..),
      ),
    )
  }

  // ScheduledTrigger patching ExternalProcess attempt_fence_property -> DuplicateDerivedOwner
  let mut fence_err : @core.SchemaError? = None
  try {
    let _ = @core.Schema::compile([
      @core.SchemaModule::new(
        "fence_st_bad",
        entities=[account],
        external_processes=[ep_if_ok],
        scheduled_triggers=[
          @core.ScheduledTriggerSpec::new(
            name="st_steal_fence",
            host_entity="LedgerAccount",
            due_at_property="due_at",
            on_due_patches=[
              @core.FieldPatchSpec::new(
                property="attempt_fence",
                expr=@core.FieldPatchExpr::IncrementInt(
                  field="attempt_fence",
                  delta=1L,
                ),
              ),
            ],
          ),
        ],
      ),
    ])
  } catch {
    e => fence_err = Some(e)
  }
  assert_true(
    fence_err
    is Some(
      @core.SchemaError::DuplicateDerivedOwner(
        target="property:LedgerAccount.attempt_fence",
        ..
      ),
    ),
  )

  // ScheduledTriggerSpec on_due_patches co-owning RecordStateMachine.state_property:
  // Legal static state literals & If of literals compile cleanly
  let rsm_for_st = @core.ComputationBinding::new(
    id=Some("rsm_ledger_st"),
    target=@core.BindingTarget::Properties(record="LedgerAccount", properties=[
      "status",
    ]),
    spec=@core.ComputationSpec::RecordStateMachine(
      @core.RecordStateMachineSpec::new(
        state_property="status",
        initial_state="pending",
        states=[
          @core.StateNodeSpec::new("pending"),
          @core.StateNodeSpec::new("expired"),
          @core.StateNodeSpec::new("cancelled"),
        ],
        transfers=[],
      ),
    ),
  )
  let _ = @core.Schema::compile([
    @core.SchemaModule::new(
      "st_state_ok",
      entities=[account],
      computation_bindings=[rsm_for_st],
      scheduled_triggers=[
        @core.ScheduledTriggerSpec::new(
          name="st_expire_literal",
          host_entity="LedgerAccount",
          due_at_property="due_at",
          on_due_patches=[
            @core.FieldPatchSpec::new(
              property="status",
              expr=@core.FieldPatchExpr::If(
                cond=@core.ScalarExpr::Compare(
                  op=@core.ScalarCompareOp::Eq,
                  lhs=@core.ScalarExpr::Column("status"),
                  rhs=@core.ScalarExpr::StringLit("pending"),
                ),
                then_expr=@core.FieldPatchExpr::literal(Json::string("expired")),
                else_expr=@core.FieldPatchExpr::Scalar(
                  @core.ScalarExpr::StringLit("cancelled"),
                ),
              ),
            ),
          ],
        ),
      ],
    ),
  ])

  // Illegal ScheduledTriggerSpec co-owning state_property must be rejected at compile time
  let bad_st_exprs : Array[(String, @core.FieldPatchExpr)] = [
    ("st_bad_undeclared", @core.FieldPatchExpr::literal(Json::string("bogus"))),
    (
      "st_bad_scalar_undeclared",
      @core.FieldPatchExpr::Scalar(@core.ScalarExpr::StringLit("ghost")),
    ),
    (
      "st_bad_if_branch",
      @core.FieldPatchExpr::If(
        cond=@core.ScalarExpr::BoolLit(true),
        then_expr=@core.FieldPatchExpr::literal(Json::string("expired")),
        else_expr=@core.FieldPatchExpr::literal(Json::string("unknown_state")),
      ),
    ),
    ("st_bad_null", @core.FieldPatchExpr::Null),
    ("st_bad_host_field", @core.FieldPatchExpr::HostField("workspace_id")),
    (
      "st_bad_scalar_col",
      @core.FieldPatchExpr::Scalar(@core.ScalarExpr::Column("workspace_id")),
    ),
    ("st_bad_event_path", @core.FieldPatchExpr::EventPath("next_status")),
  ]
  for pair in bad_st_exprs {
    let (tname, bad_expr) = pair
    let mut st_err : @core.SchemaError? = None
    try {
      let _ = @core.Schema::compile([
        @core.SchemaModule::new(
          "st_state_bad_" + tname,
          entities=[account],
          computation_bindings=[rsm_for_st],
          scheduled_triggers=[
            @core.ScheduledTriggerSpec::new(
              name=tname,
              host_entity="LedgerAccount",
              due_at_property="due_at",
              on_due_patches=[
                @core.FieldPatchSpec::new(property="status", expr=bad_expr),
              ],
            ),
          ],
        ),
      ])
    } catch {
      e => st_err = Some(e)
    }
    assert_true(
      st_err is Some(@core.SchemaError::InvalidScheduledTrigger(trigger=t, ..)) &&
      t == tname,
      msg="expected InvalidScheduledTrigger for " + tname,
    )
  }
}

///|
/// A reference to a content outside the database is copied as it is, so the copy has to be in a
/// column that is declared for one.
test "a Lookup copies an ExternalBlobRef property only into another one" {
  let compiled = (kept : Bool) => {
    let long = (name : String, mode : @core.StorageMode) => {
      @core.Property::string(name, nullable=true, storage_mode=mode)
    }
    let outside = @core.StorageMode::ExternalBlobRef(max_inline_bytes=8)
    try {
      ignore(
        @core.Schema::compile([
          @core.SchemaModule::new(
            "copies",
            entities=[
              @core.Entity::new("Source", properties=[long("text", outside)]),
              @core.Entity::new("Host", properties=[
                @core.Property::string("source_id", nullable=true),
                long("copy", if kept { outside } else { Inline }),
              ]),
            ],
            computation_bindings=[
              @core.ComputationBinding::new(
                target=Property(record="Host", property="copy"),
                spec=Lookup(
                  @core.LookupSpec::new(
                    pointer_property="source_id",
                    target_entity="Source",
                    projections=[
                      @core.LookupProjectionField::new(
                        host_property="copy",
                        target_property="text",
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ]),
      )
      "compiled"
    } catch {
      InvalidComputation(detail~, ..) => detail
      _ => "another error"
    }
  }
  inspect(compiled(true), content="compiled")
  inspect(
    compiled(false),
    content="Lookup copies 'Source.text', which is declared ExternalBlobRef, into 'Host.copy', which is not",
  )
}
