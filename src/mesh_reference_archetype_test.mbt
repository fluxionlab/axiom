///|
/// Axiom v2 `Mesh` 6-Module Reference Archetype End-to-End Acceptance Suite
/// across all four operational quadrants.
///
/// Architectural discipline:
/// - Strictly consumes ONLY the top-level `@axiom.*` facade (zero internal subpackage imports).
/// - Composes six independent pure-function `SchemaModule`s in a strict DAG:
///     0. `account_mod`
///     1. `workspace_drive_mod`
///     2. `project_index_mod`
///     3. `billing_ledger_mod`
///     4. `media_lro_mod`
///     5. `canvas_companion_mod`
/// - Zero circular dependencies, zero imperative `.resolve` side-channel writes,
///   zero loading-time monkey-patching.

///|
fn mesh_dec(s : String) -> @axiom.DecimalValue {
  @axiom.DecimalValue::from_string(s) catch {
    _ => abort("invalid decimal literal in mesh archetype test: " + s)
  }
}

///|
fn mesh_dec_sql(s : String) -> @axiom.SqlValue {
  @axiom.SqlValue::Decimal(mesh_dec(s))
}

///|
fn mesh_eq(key : String, val : String) -> @axiom.BoolExp {
  @axiom.BoolExp::atom(key, @axiom.MatchOp::eq(Json::string(val)))
}

///|
fn mesh_sql_text(val : @axiom.SqlValue?) -> String {
  match val {
    Some(@axiom.SqlValue::Text(s)) => s
    _ => ""
  }
}

///|
fn mesh_sql_int(val : @axiom.SqlValue?) -> Int64 {
  match val {
    Some(@axiom.SqlValue::Int(i)) => i
    _ => -1L
  }
}

///|
fn mesh_assert_dec_eq(
  actual : @axiom.SqlValue?,
  expected : String,
  msg~ : String = "",
) -> Unit raise Error {
  let exp_dec = mesh_dec(expected)
  match actual {
    Some(@axiom.SqlValue::Decimal(act_dec)) =>
      assert_true(
        act_dec.numeric_eq(exp_dec),
        msg=msg +
          " expected Decimal(" +
          expected +
          "), got Decimal(" +
          act_dec.to_string() +
          ")",
      )
    other =>
      fail(
        msg +
        " expected Decimal(" +
        expected +
        "), got " +
        @debug.to_string(other),
      )
  }
}

///|
/// Module 1/6 (`account_mod`): User identity (`@secret` + `@pii`) and Workspace vocabulary.
/// `used_bytes` and `last_active_at` are declared as nullable slots populated externally by
/// `workspace_drive_mod` via keyless `KeyEquiJoin` bindings (zero physical `Relation`).
fn mesh_account_mod() -> @axiom.SchemaModule {
  let user_entity = @axiom.Entity::new("User", properties=[
    @axiom.Property::string(
      "email",
      sensitivity=@axiom.FieldSensitivity::Pii(
        subject_kind="User",
        subject_key_path="id",
      ),
    ),
    @axiom.Property::string(
      "display_name",
      sensitivity=@axiom.FieldSensitivity::Pii(
        subject_kind="User",
        subject_key_path="id",
      ),
    ),
    @axiom.Property::string(
      "api_key_hash",
      sensitivity=@axiom.FieldSensitivity::Secret,
    ),
    @axiom.Property::string("role"),
  ])
  let workspace_entity = @axiom.Entity::new(
    "Workspace",
    properties=[
      @axiom.Property::string("slug"),
      @axiom.Property::string("owner_user_id"),
      @axiom.Property::string("status"),
      @axiom.Property::int("used_bytes", nullable=true),
      @axiom.Property::int("last_active_at", nullable=true),
      @axiom.Property::decimal(
        "ledger_reserved_total",
        precision=18,
        scale=4,
        nullable=true,
      ),
    ],
    identity=Some(@axiom.EntityIdentity::new("workspace_slug", ["slug"])),
  )
  let create_user = @axiom.Interaction::public(
    name="CreateUser",
    action=@axiom.Action::new("CreateUser", kind=@axiom.ActionKind::Create),
    data=Some(@axiom.Data::new("User")),
    payload=Some(
      @axiom.Payload::new([
        @axiom.PayloadItem::new(
          "email",
          @axiom.PayloadItemType::Scalar(@axiom.ScalarType::String),
        ),
        @axiom.PayloadItem::new(
          "display_name",
          @axiom.PayloadItemType::Scalar(@axiom.ScalarType::String),
        ),
        @axiom.PayloadItem::new(
          "api_key_hash",
          @axiom.PayloadItemType::Scalar(@axiom.ScalarType::String),
          sensitivity=@axiom.FieldSensitivity::Secret,
        ),
        @axiom.PayloadItem::new(
          "role",
          @axiom.PayloadItemType::Scalar(@axiom.ScalarType::String),
        ),
      ]),
    ),
  )
  let create_workspace = @axiom.Interaction::public(
    name="CreateWorkspace",
    action=@axiom.Action::new("CreateWorkspace", kind=@axiom.ActionKind::Create),
    data=Some(@axiom.Data::new("Workspace")),
  )
  let user_audit_outbox = @axiom.OutboxSpec::new(
    name="mesh_user_audit_outbox",
    topic="mesh.users.audit",
    source_record="User",
    mutation_types=[
      @axiom.MutationEventKind::Create,
      @axiom.MutationEventKind::Update,
    ],
    include_old_record=true,
  )
  @axiom.SchemaModule::new(
    "account_mod",
    entities=[user_entity, workspace_entity],
    interactions=[create_user, create_workspace],
    outboxes=[user_audit_outbox],
  )
}

///|
/// Module 2/6 (`workspace_drive_mod`): Infinite self-referencing `DriveNode` directory tree
/// (`HierarchyMatch` + `AdmissionSnapshot` subtree lock), `DriveVersion` pointer multi-column
/// `LookupSpec`, and cross-module keyless `KeyEquiJoin` `SummationSpec` + `LatestBySpec`
/// targeting `Workspace` in `account_mod` without any physical `Relation`.
fn mesh_workspace_drive_mod() -> @axiom.SchemaModule {
  let drive_version = @axiom.Entity::new("DriveVersion", properties=[
    @axiom.Property::string("workspace_id"),
    @axiom.Property::string("version_tag"),
    @axiom.Property::int("duration_ms"),
    @axiom.Property::string("mime_type"),
    @axiom.Property::string("transcript_summary"),
  ])
  let drive_node = @axiom.Entity::new("DriveNode", properties=[
    @axiom.Property::string("workspace_id"),
    @axiom.Property::string("parent_id", nullable=true),
    @axiom.Property::string(
      "owner_user_id",
      nullable=true,
      sensitivity=@axiom.FieldSensitivity::Pii(
        subject_kind="User",
        subject_key_path="owner_user_id",
      ),
    ),
    @axiom.Property::string("name"),
    @axiom.Property::string("node_kind"),
    @axiom.Property::string("current_version_id", nullable=true),
    @axiom.Property::int("size_bytes"),
    @axiom.Property::int("updated_at"),
    @axiom.Property::int("display_duration_ms", nullable=true),
    @axiom.Property::string("display_mime", nullable=true),
    @axiom.Property::string("transcript_summary", nullable=true),
    @axiom.Property::int("lock_touches"),
  ])

  let create_drive_version = @axiom.Interaction::public(
    name="CreateDriveVersion",
    action=@axiom.Action::new(
      "CreateDriveVersion",
      kind=@axiom.ActionKind::Create,
    ),
    data=Some(@axiom.Data::new("DriveVersion")),
  )
  let create_drive_node = @axiom.Interaction::public(
    name="CreateDriveNode",
    action=@axiom.Action::new("CreateDriveNode", kind=@axiom.ActionKind::Create),
    data=Some(@axiom.Data::new("DriveNode")),
  )
  let switch_drive_node_version = @axiom.Interaction::public(
    name="SwitchDriveNodeVersion",
    action=@axiom.Action::new(
      "SwitchDriveNodeVersion",
      kind=@axiom.ActionKind::Update,
    ),
    data=Some(@axiom.Data::new("DriveNode")),
  )
  let update_drive_version_meta = @axiom.Interaction::public(
    name="UpdateDriveVersionMeta",
    action=@axiom.Action::new(
      "UpdateDriveVersionMeta",
      kind=@axiom.ActionKind::Update,
    ),
    data=Some(@axiom.Data::new("DriveVersion")),
  )
  let lock_drive_subtree = @axiom.Interaction::new(
    name="LockDriveSubtree",
    action=@axiom.Action::new(
      "LockDriveSubtree",
      kind=@axiom.ActionKind::Update,
    ),
    data=Some(@axiom.Data::new("DriveNode")),
    visibility=@axiom.InteractionVisibility::Protected,
    conditions=Some(
      @axiom.Conditions::single(
        @axiom.Condition::new(
          "check_subtree_permission",
          handler_name=Some("check_subtree_permission"),
        ),
      ),
    ),
    admission_snapshot=Some(
      @axiom.AdmissionSnapshot::new([
        @axiom.AdmissionLockMode::HierarchyLock(
          record_name="DriveNode",
          parent_key="parent_id",
          root_id_path="payload.root_folder_id",
          direction=@axiom.HierarchyDirection::Descendants,
          include_self=true,
          max_depth=64,
          attribute_query=["id", "name", "parent_id", "lock_touches"],
        ),
      ]),
    ),
  )

  let workspace_join_key = @axiom.JoinKeySpec::KeyEquiJoin(pairs=[
    @axiom.KeyEquiJoinPair::new(
      host_property="id",
      source_property="workspace_id",
    ),
  ])
  let bindings : Array[@axiom.ComputationBinding] = [
    @axiom.ComputationBinding::new(
      id=Some("mesh_drive_node_version_lookup"),
      target=@axiom.BindingTarget::Properties(record="DriveNode", properties=[
        "display_duration_ms", "display_mime", "transcript_summary",
      ]),
      spec=@axiom.ComputationSpec::Lookup(
        @axiom.LookupSpec::new(
          pointer_property="current_version_id",
          target_entity="DriveVersion",
          projections=[
            @axiom.LookupProjectionField::new(
              host_property="display_duration_ms",
              target_property="duration_ms",
            ),
            @axiom.LookupProjectionField::new(
              host_property="display_mime",
              target_property="mime_type",
            ),
            @axiom.LookupProjectionField::new(
              host_property="transcript_summary",
              target_property="transcript_summary",
            ),
          ],
        ),
      ),
    ),
    @axiom.ComputationBinding::new(
      id=Some("mesh_workspace_used_bytes"),
      target=@axiom.BindingTarget::Property(
        record="Workspace",
        property="used_bytes",
      ),
      spec=@axiom.ComputationSpec::Summation(
        @axiom.SummationSpec::new(
          record_name="DriveNode",
          value_field="size_bytes",
        ),
      ),
      join_key=Some(workspace_join_key),
    ),
    @axiom.ComputationBinding::new(
      id=Some("mesh_workspace_last_active_at"),
      target=@axiom.BindingTarget::Property(
        record="Workspace",
        property="last_active_at",
      ),
      spec=@axiom.ComputationSpec::LatestBy(
        @axiom.LatestBySpec::new(
          record_name="DriveNode",
          order_field="updated_at",
          value_field="updated_at",
          tie_breaker_field=Some("id"),
        ),
      ),
      join_key=Some(workspace_join_key),
    ),
  ]

  let drive_audit_outbox = @axiom.OutboxSpec::new(
    name="mesh_drive_audit_outbox",
    topic="mesh.drive.audit",
    source_record="DriveNode",
    mutation_types=[
      @axiom.MutationEventKind::Create,
      @axiom.MutationEventKind::Update,
      @axiom.MutationEventKind::Delete,
    ],
    include_old_record=true,
  )

  @axiom.SchemaModule::new(
    "workspace_drive_mod",
    entities=[drive_version, drive_node],
    interactions=[
      create_drive_version, create_drive_node, switch_drive_node_version, update_drive_version_meta,
      lock_drive_subtree,
    ],
    computation_bindings=bindings,
    outboxes=[drive_audit_outbox],
  )
}

///|
/// Module 3/6 (`project_index_mod`): `Project`, `TimelineClip`, `AudioTrackClip`,
/// multi-source natural-key `(project_id, drive_node_id)` `KeyedProjectionSpec`
/// `ProjectMaterialIndex`, and `Auto` `ReadConsistency::Replica` `GetProject`.
fn mesh_project_index_mod(
  with_view_count_binding~ : Bool = false,
  with_v2_migration_bindings~ : Bool = false,
) -> @axiom.SchemaModule {
  let project_props : Array[@axiom.Property] = [
    @axiom.Property::string("workspace_id"),
    @axiom.Property::string("owner_user_id"),
    @axiom.Property::string("title"),
    @axiom.Property::int("view_count", nullable=true),
    @axiom.Property::int("clip_count", nullable=true),
  ]
  if with_v2_migration_bindings {
    project_props.push(@axiom.Property::string("clip_summary", nullable=true))
  }
  let project_entity = @axiom.Entity::new("Project", properties=project_props)
  let timeline_clip = @axiom.Entity::new("TimelineClip", properties=[
    @axiom.Property::string("project_id"),
    @axiom.Property::string("drive_node_id"),
    @axiom.Property::string("clip_label"),
    @axiom.Property::int("in_ms"),
    @axiom.Property::int("out_ms"),
  ])
  let audio_track_clip = @axiom.Entity::new("AudioTrackClip", properties=[
    @axiom.Property::string("project_id"),
    @axiom.Property::string("drive_node_id"),
    @axiom.Property::string("track_label"),
    @axiom.Property::int("gain_db"),
  ])
  let project_material_index = @axiom.Entity::new("ProjectMaterialIndex", properties=[
    @axiom.Property::string("project_id"),
    @axiom.Property::string("drive_node_id"),
    @axiom.Property::string("source_kind"),
    @axiom.Property::string("ref_label"),
  ])

  let create_project = @axiom.Interaction::public(
    name="CreateProject",
    action=@axiom.Action::new("CreateProject", kind=@axiom.ActionKind::Create),
    data=Some(@axiom.Data::new("Project")),
  )
  let get_project = @axiom.Interaction::public(
    name="GetProject",
    action=@axiom.Action::new("GetProject", kind=@axiom.ActionKind::Get),
    data=Some(@axiom.Data::new("Project")),
    persistence=@axiom.EventPersistence::Auto,
    read_consistency=@axiom.ReadConsistency::Replica(
      max_staleness_ms=Some(5000L),
    ),
  )
  let add_timeline_clip = @axiom.Interaction::public(
    name="AddTimelineClip",
    action=@axiom.Action::new("AddTimelineClip", kind=@axiom.ActionKind::Create),
    data=Some(@axiom.Data::new("TimelineClip")),
  )
  let remove_timeline_clip = @axiom.Interaction::public(
    name="RemoveTimelineClip",
    action=@axiom.Action::new(
      "RemoveTimelineClip",
      kind=@axiom.ActionKind::Delete,
    ),
    data=Some(@axiom.Data::new("TimelineClip")),
  )
  let add_audio_clip = @axiom.Interaction::public(
    name="AddAudioTrackClip",
    action=@axiom.Action::new(
      "AddAudioTrackClip",
      kind=@axiom.ActionKind::Create,
    ),
    data=Some(@axiom.Data::new("AudioTrackClip")),
  )
  let remove_audio_clip = @axiom.Interaction::public(
    name="RemoveAudioTrackClip",
    action=@axiom.Action::new(
      "RemoveAudioTrackClip",
      kind=@axiom.ActionKind::Delete,
    ),
    data=Some(@axiom.Data::new("AudioTrackClip")),
  )

  let material_index_binding = @axiom.ComputationBinding::new(
    id=Some("mesh_project_material_index_kp"),
    target=@axiom.BindingTarget::Entity("ProjectMaterialIndex"),
    spec=@axiom.ComputationSpec::KeyedProjection(
      @axiom.KeyedProjectionSpec::new(
        sources=[
          @axiom.KeyedProjectionSourceSpec::new(
            alias_name="video",
            record_name="TimelineClip",
            attribute_query=["project_id", "drive_node_id", "clip_label"],
          ),
          @axiom.KeyedProjectionSourceSpec::new(
            alias_name="audio",
            record_name="AudioTrackClip",
            attribute_query=["project_id", "drive_node_id", "track_label"],
          ),
        ],
        key_properties=["project_id", "drive_node_id"],
        callback_name="mesh_project_material_index",
      ),
    ),
  )

  let bindings : Array[@axiom.ComputationBinding] = [material_index_binding]
  if with_view_count_binding {
    bindings.push(
      @axiom.ComputationBinding::new(
        id=Some("mesh_project_view_count_binding"),
        target=@axiom.BindingTarget::Property(
          record="Project",
          property="view_count",
        ),
        spec=@axiom.ComputationSpec::Custom(
          @axiom.CustomComputationSpec::new(
            name="mesh_project_view_count",
            event_deps=[
              @axiom.EventDepSpec::new(
                "get_project_ev",
                @axiom.interaction_event_entity_name,
                mutation_type=@axiom.MutationEventKind::Create,
              ),
            ],
            use_last_value=true,
          ),
        ),
      ),
    )
  }
  if with_v2_migration_bindings {
    let proj_clip_join = @axiom.JoinKeySpec::KeyEquiJoin(pairs=[
      @axiom.KeyEquiJoinPair::new(
        host_property="id",
        source_property="project_id",
      ),
    ])
    bindings.push(
      @axiom.ComputationBinding::new(
        id=Some("mesh_project_clip_count_v2"),
        target=@axiom.BindingTarget::Property(
          record="Project",
          property="clip_count",
        ),
        spec=@axiom.ComputationSpec::Count(
          @axiom.CountSpec::new(record_name="TimelineClip"),
        ),
        join_key=Some(proj_clip_join),
      ),
    )
    bindings.push(
      @axiom.ComputationBinding::new(
        id=Some("mesh_project_clip_summary_v2"),
        target=@axiom.BindingTarget::Property(
          record="Project",
          property="clip_summary",
        ),
        spec=@axiom.ComputationSpec::Custom(
          @axiom.CustomComputationSpec::new(name="mesh_project_clip_summary", data_deps=[
            @axiom.DataDepSpec::new(
              "clips",
              @axiom.DataDepKind::RecordDep(
                record_name="TimelineClip",
                attribute_query=["project_id", "clip_label"],
                match_exp=None,
              ),
            ),
          ]),
        ),
      ),
    )
  }

  @axiom.SchemaModule::new(
    "project_index_mod",
    entities=[
      project_entity, timeline_clip, audio_track_clip, project_material_index,
    ],
    interactions=[
      create_project, get_project, add_timeline_clip, remove_timeline_clip, add_audio_clip,
      remove_audio_clip,
    ],
    computation_bindings=bindings,
  )
}

///|
/// Module 4/6 (`billing_ledger_mod`): Fixed-point `Decimal(18, 4)` `CreditBalance`
/// guarded by `CheckConstraint(available >= 0 AND reserved >= 0)`, plus
/// `CreditReservation` driven by multi-column atomic `RecordStateMachineSpec`
/// with database-level state/version/fence CAS.
fn mesh_billing_ledger_mod() -> @axiom.SchemaModule {
  let credit_balance = @axiom.Entity::new(
    "CreditBalance",
    properties=[
      @axiom.Property::string("workspace_id"),
      @axiom.Property::string("ledger_state", nullable=true),
      @axiom.Property::new(
        "available",
        @axiom.PropertyKind::Scalar(
          @axiom.ScalarType::Decimal(precision=18, scale=4),
        ),
        default_value=Some(
          @axiom.DefaultValueSpec::literal(Json::string("0.0000")),
        ),
      ),
      @axiom.Property::new(
        "reserved",
        @axiom.PropertyKind::Scalar(
          @axiom.ScalarType::Decimal(precision=18, scale=4),
        ),
        default_value=Some(
          @axiom.DefaultValueSpec::literal(Json::string("0.0000")),
        ),
      ),
      @axiom.Property::int(
        "updated_at",
        default_value=Some(@axiom.DefaultValueSpec::literal(Json::number(0.0))),
      ),
      @axiom.Property::string("last_settled_job_id", nullable=true),
    ],
    constraints=[
      @axiom.UniqueConstraint::new("uq_credit_balance_ws", ["workspace_id"]),
    ],
    check_constraints=[
      @axiom.CheckConstraint::new(
        "credit_balance_non_negative",
        @axiom.ScalarExpr::and_(
          @axiom.ScalarExpr::gte(
            @axiom.ScalarExpr::col("available"),
            @axiom.ScalarExpr::int(0L),
          ),
          @axiom.ScalarExpr::gte(
            @axiom.ScalarExpr::col("reserved"),
            @axiom.ScalarExpr::int(0L),
          ),
        ),
      ),
    ],
  )

  let credit_balance_rsm = @axiom.RecordStateMachineSpec::new(
    state_property="ledger_state",
    owned_properties=[
      "available", "reserved", "updated_at", "last_settled_job_id",
    ],
    target_lookup_key=Some("workspace_id"),
    cas_conflict_policy=@axiom.CasConflictPolicy::FailWithConflict,
    states=[
      @axiom.StateNodeSpec::new("uninitialized"),
      @axiom.StateNodeSpec::new("active"),
    ],
    initial_state="uninitialized",
    transfers=[
      @axiom.RecordStateTransferSpec::new(
        current="uninitialized",
        next="active",
        trigger_record=@axiom.interaction_event_entity_name,
        target_id_path="payload.workspace_id",
        trigger_mutation=@axiom.MutationEventKind::Create,
        trigger_match=Some(mesh_eq("interaction_name", "CreateCreditBalance")),
        patch_fields=[
          @axiom.FieldPatchSpec::new(
            property="available",
            expr=@axiom.FieldPatchExpr::EventPath("payload.available"),
          ),
          @axiom.FieldPatchSpec::new(
            property="reserved",
            expr=@axiom.FieldPatchExpr::EventPath("payload.reserved"),
          ),
          @axiom.FieldPatchSpec::new(
            property="updated_at",
            expr=@axiom.FieldPatchExpr::NowMs,
          ),
        ],
      ),
      @axiom.RecordStateTransferSpec::new(
        current="active",
        next="active",
        trigger_record=@axiom.interaction_event_entity_name,
        target_id_path="payload.workspace_id",
        trigger_mutation=@axiom.MutationEventKind::Create,
        trigger_match=Some(mesh_eq("interaction_name", "ReserveCredits")),
        patch_fields=[
          @axiom.FieldPatchSpec::new(
            property="available",
            expr=@axiom.FieldPatchExpr::SubDecimal(
              field="available",
              delta_expr=@axiom.FieldPatchExpr::EventPath("payload.amount"),
            ),
          ),
          @axiom.FieldPatchSpec::new(
            property="reserved",
            expr=@axiom.FieldPatchExpr::AddDecimal(
              field="reserved",
              delta_expr=@axiom.FieldPatchExpr::EventPath("payload.amount"),
            ),
          ),
          @axiom.FieldPatchSpec::new(
            property="updated_at",
            expr=@axiom.FieldPatchExpr::NowMs,
          ),
        ],
      ),
      @axiom.RecordStateTransferSpec::new(
        current="active",
        next="active",
        trigger_record="MediaJob",
        target_id_path="workspace_id",
        trigger_mutation=@axiom.MutationEventKind::Create,
        patch_fields=[
          @axiom.FieldPatchSpec::new(
            property="available",
            expr=@axiom.FieldPatchExpr::SubDecimal(
              field="available",
              delta_expr=@axiom.FieldPatchExpr::EventPath("cost_amount"),
            ),
          ),
          @axiom.FieldPatchSpec::new(
            property="reserved",
            expr=@axiom.FieldPatchExpr::AddDecimal(
              field="reserved",
              delta_expr=@axiom.FieldPatchExpr::EventPath("cost_amount"),
            ),
          ),
          @axiom.FieldPatchSpec::new(
            property="updated_at",
            expr=@axiom.FieldPatchExpr::NowMs,
          ),
        ],
      ),
      @axiom.RecordStateTransferSpec::new(
        current="active",
        next="active",
        trigger_record="MediaJob",
        target_id_path="workspace_id",
        trigger_mutation=@axiom.MutationEventKind::Update,
        trigger_keys=["status"],
        trigger_match=Some(mesh_eq("status", "completed")),
        patch_fields=[
          @axiom.FieldPatchSpec::new(
            property="reserved",
            expr=@axiom.FieldPatchExpr::SubDecimal(
              field="reserved",
              delta_expr=@axiom.FieldPatchExpr::EventPath("cost_amount"),
            ),
          ),
          @axiom.FieldPatchSpec::new(
            property="updated_at",
            expr=@axiom.FieldPatchExpr::NowMs,
          ),
          @axiom.FieldPatchSpec::new(
            property="last_settled_job_id",
            expr=@axiom.FieldPatchExpr::EventPath("id"),
          ),
        ],
      ),
      @axiom.RecordStateTransferSpec::new(
        current="active",
        next="active",
        trigger_record="MediaJob",
        target_id_path="workspace_id",
        trigger_mutation=@axiom.MutationEventKind::Update,
        trigger_keys=["status"],
        trigger_match=Some(
          @axiom.BoolExp::Or(
            mesh_eq("status", "expired"),
            mesh_eq("status", "failed"),
          ),
        ),
        patch_fields=[
          @axiom.FieldPatchSpec::new(
            property="available",
            expr=@axiom.FieldPatchExpr::If(
              cond=@axiom.ScalarExpr::gt(
                @axiom.ScalarExpr::col("reserved"),
                @axiom.ScalarExpr::int(0L),
              ),
              then_expr=@axiom.FieldPatchExpr::AddDecimal(
                field="available",
                delta_expr=@axiom.FieldPatchExpr::EventPath("cost_amount"),
              ),
              else_expr=@axiom.FieldPatchExpr::HostField("available"),
            ),
          ),
          @axiom.FieldPatchSpec::new(
            property="reserved",
            expr=@axiom.FieldPatchExpr::SubDecimal(
              field="reserved",
              delta_expr=@axiom.FieldPatchExpr::EventPath("cost_amount"),
            ),
          ),
          @axiom.FieldPatchSpec::new(
            property="updated_at",
            expr=@axiom.FieldPatchExpr::NowMs,
          ),
          @axiom.FieldPatchSpec::new(
            property="last_settled_job_id",
            expr=@axiom.FieldPatchExpr::EventPath("id"),
          ),
        ],
      ),
    ],
  )

  let credit_reservation = @axiom.Entity::new("CreditReservation", properties=[
    @axiom.Property::string("workspace_id"),
    @axiom.Property::string("job_ref"),
    @axiom.Property::string("status", nullable=true),
    @axiom.Property::decimal("amount", precision=18, scale=4, nullable=true),
    @axiom.Property::string("operator_id", nullable=true),
    @axiom.Property::string("settlement_note", nullable=true),
    @axiom.Property::int("version", nullable=true),
    @axiom.Property::int(
      "fence",
      nullable=true,
      default_value=Some(@axiom.DefaultValueSpec::literal(Json::number(0.0))),
    ),
  ])

  let reservation_rsm = @axiom.RecordStateMachineSpec::new(
    state_property="status",
    owned_properties=["amount", "operator_id", "settlement_note"],
    version_property=Some("version"),
    expected_version_path=Some("payload.expected_version"),
    fence_property=Some("fence"),
    expected_fence_path=Some("payload.expected_fence"),
    cas_conflict_policy=@axiom.CasConflictPolicy::FailWithConflict,
    states=[
      @axiom.StateNodeSpec::new("pending"),
      @axiom.StateNodeSpec::new("reserved"),
      @axiom.StateNodeSpec::new("settled"),
      @axiom.StateNodeSpec::new("refunded"),
    ],
    initial_state="pending",
    transfers=[
      @axiom.RecordStateTransferSpec::new(
        current="pending",
        next="reserved",
        trigger_record=@axiom.interaction_event_entity_name,
        target_id_path="payload.reservation_id",
        trigger_mutation=@axiom.MutationEventKind::Create,
        trigger_match=Some(mesh_eq("interaction_name", "ClaimReservation")),
        patch_fields=[
          @axiom.FieldPatchSpec::new(
            property="amount",
            expr=@axiom.FieldPatchExpr::EventPath("payload.amount"),
          ),
          @axiom.FieldPatchSpec::new(
            property="operator_id",
            expr=@axiom.FieldPatchExpr::EventPath("payload.operator_id"),
          ),
          @axiom.FieldPatchSpec::new(
            property="settlement_note",
            expr=@axiom.FieldPatchExpr::EventPath("payload.settlement_note"),
          ),
        ],
      ),
      @axiom.RecordStateTransferSpec::new(
        current="reserved",
        next="reserved",
        trigger_record=@axiom.interaction_event_entity_name,
        target_id_path="payload.reservation_id",
        trigger_mutation=@axiom.MutationEventKind::Create,
        trigger_match=Some(mesh_eq("interaction_name", "UpdateReservationNote")),
        patch_fields=[
          @axiom.FieldPatchSpec::new(
            property="amount",
            expr=@axiom.FieldPatchExpr::EventPath("payload.amount"),
          ),
          @axiom.FieldPatchSpec::new(
            property="operator_id",
            expr=@axiom.FieldPatchExpr::EventPath("payload.operator_id"),
          ),
          @axiom.FieldPatchSpec::new(
            property="settlement_note",
            expr=@axiom.FieldPatchExpr::EventPath("payload.settlement_note"),
          ),
        ],
      ),
      @axiom.RecordStateTransferSpec::new(
        current="reserved",
        next="settled",
        trigger_record=@axiom.interaction_event_entity_name,
        target_id_path="payload.reservation_id",
        trigger_mutation=@axiom.MutationEventKind::Create,
        trigger_match=Some(mesh_eq("interaction_name", "SettleReservation")),
        patch_fields=[
          @axiom.FieldPatchSpec::new(
            property="amount",
            expr=@axiom.FieldPatchExpr::EventPath("payload.amount"),
          ),
          @axiom.FieldPatchSpec::new(
            property="operator_id",
            expr=@axiom.FieldPatchExpr::EventPath("payload.operator_id"),
          ),
          @axiom.FieldPatchSpec::new(
            property="settlement_note",
            expr=@axiom.FieldPatchExpr::EventPath("payload.settlement_note"),
          ),
        ],
      ),
      @axiom.RecordStateTransferSpec::new(
        current="reserved",
        next="refunded",
        trigger_record=@axiom.interaction_event_entity_name,
        target_id_path="payload.reservation_id",
        trigger_mutation=@axiom.MutationEventKind::Create,
        trigger_match=Some(mesh_eq("interaction_name", "RefundReservation")),
        patch_fields=[
          @axiom.FieldPatchSpec::new(
            property="operator_id",
            expr=@axiom.FieldPatchExpr::EventPath("payload.operator_id"),
          ),
          @axiom.FieldPatchSpec::new(
            property="settlement_note",
            expr=@axiom.FieldPatchExpr::EventPath("payload.settlement_note"),
          ),
        ],
      ),
    ],
  )

  let create_balance = @axiom.Interaction::public(
    name="CreateCreditBalance",
    action=@axiom.Action::new(
      "CreateCreditBalance",
      kind=@axiom.ActionKind::Create,
    ),
    data=Some(@axiom.Data::new("CreditBalance")),
  )
  let reserve_credits = @axiom.Interaction::new(
    name="ReserveCredits",
    action=@axiom.Action::new(
      "ReserveCredits",
      kind=@axiom.ActionKind::Custom("ReserveCredits"),
    ),
    visibility=@axiom.InteractionVisibility::Protected,
    conditions=Some(
      @axiom.Conditions::single(
        @axiom.Condition::new(
          "check_positive_reserve_amount",
          handler_name=Some("check_positive_reserve_amount"),
        ),
      ),
    ),
  )
  let claim_res = @axiom.Interaction::public(
    name="ClaimReservation",
    action=@axiom.Action::new(
      "ClaimReservation",
      kind=@axiom.ActionKind::Custom("ClaimReservation"),
    ),
  )
  let update_res_note = @axiom.Interaction::public(
    name="UpdateReservationNote",
    action=@axiom.Action::new(
      "UpdateReservationNote",
      kind=@axiom.ActionKind::Custom("UpdateReservationNote"),
    ),
  )
  let settle_res = @axiom.Interaction::public(
    name="SettleReservation",
    action=@axiom.Action::new(
      "SettleReservation",
      kind=@axiom.ActionKind::Custom("SettleReservation"),
    ),
  )
  let refund_res = @axiom.Interaction::public(
    name="RefundReservation",
    action=@axiom.Action::new(
      "RefundReservation",
      kind=@axiom.ActionKind::Custom("RefundReservation"),
    ),
  )

  let billing_balance_outbox = @axiom.OutboxSpec::new(
    name="mesh_billing_balance_outbox",
    topic="mesh.billing.balance_changed",
    source_record="CreditBalance",
    mutation_types=[@axiom.MutationEventKind::Update],
    include_old_record=true,
  )

  @axiom.SchemaModule::new(
    "billing_ledger_mod",
    entities=[credit_balance, credit_reservation],
    external_processes=[
      @axiom.ExternalProcessSpec::new(
        name="mesh_credit_hold",
        host_entity="CreditReservation",
        attempt_fence_property="fence",
        outbox_topic="credit.hold",
        trigger_interaction_names=["ReserveCredits"],
      ),
    ],
    interactions=[
      create_balance, reserve_credits, claim_res, update_res_note, settle_res, refund_res,
    ],
    computation_bindings=[
      @axiom.ComputationBinding::new(
        id=Some("mesh_credit_balance_rsm"),
        target=@axiom.BindingTarget::Properties(
          record="CreditBalance",
          properties=ReadOnlyArray::from_array(
            credit_balance_rsm.all_owned_properties(),
          ),
        ),
        spec=@axiom.ComputationSpec::RecordStateMachine(credit_balance_rsm),
      ),
      @axiom.ComputationBinding::new(
        id=Some("mesh_workspace_ledger_reserved_total"),
        target=@axiom.BindingTarget::Property(
          record="Workspace",
          property="ledger_reserved_total",
        ),
        spec=@axiom.ComputationSpec::Summation(
          @axiom.SummationSpec::new(
            record_name="CreditBalance",
            value_field="reserved",
          ),
        ),
        join_key=Some(
          @axiom.JoinKeySpec::KeyEquiJoin(pairs=[
            @axiom.KeyEquiJoinPair::new(
              host_property="id",
              source_property="workspace_id",
            ),
          ]),
        ),
      ),
      @axiom.ComputationBinding::new(
        id=Some("mesh_credit_reservation_rsm"),
        target=@axiom.BindingTarget::Properties(
          record="CreditReservation",
          properties=ReadOnlyArray::from_array(
            reservation_rsm.all_owned_properties(),
          ),
        ),
        spec=@axiom.ComputationSpec::RecordStateMachine(reservation_rsm),
      ),
    ],
    outboxes=[billing_balance_outbox],
  )
}

///|
/// Module 5/6 (`media_lro_mod`): AI Media long-running job (`MediaJob`) co-owned by
/// `RecordStateMachineSpec` + `ExternalProcessSpec`, plus cross-module `PolicyBinding`
/// tightening `ReserveCredits` via monotonic `AND` conjunction.
fn mesh_media_lro_mod() -> @axiom.SchemaModule {
  let media_job = @axiom.Entity::new("MediaJob", properties=[
    @axiom.Property::string("workspace_id"),
    @axiom.Property::string("reservation_id"),
    @axiom.Property::string("prompt"),
    @axiom.Property::string("status", nullable=true),
    @axiom.Property::int(
      "attempt_fence",
      default_value=Some(@axiom.DefaultValueSpec::literal(Json::number(0.0))),
    ),
    @axiom.Property::string("output_url", nullable=true),
    @axiom.Property::string("error_reason", nullable=true),
    @axiom.Property::decimal(
      "cost_amount",
      precision=18,
      scale=4,
      nullable=true,
    ),
    @axiom.Property::decimal(
      "held_credits",
      precision=18,
      scale=4,
      default_value=Some(
        @axiom.DefaultValueSpec::literal(Json::string("0.0000")),
      ),
    ),
    @axiom.Property::decimal(
      "charged_credits",
      precision=18,
      scale=4,
      default_value=Some(
        @axiom.DefaultValueSpec::literal(Json::string("0.0000")),
      ),
    ),
    @axiom.Property::decimal(
      "refunded_credits",
      precision=18,
      scale=4,
      default_value=Some(
        @axiom.DefaultValueSpec::literal(Json::string("0.0000")),
      ),
    ),
    @axiom.Property::string(
      "worker_secret",
      nullable=true,
      sensitivity=@axiom.FieldSensitivity::Secret,
    ),
  ])

  let media_rsm = @axiom.RecordStateMachineSpec::new(
    state_property="status",
    owned_properties=["output_url", "error_reason", "held_credits"],
    states=[
      @axiom.StateNodeSpec::new("queued"),
      @axiom.StateNodeSpec::new("running"),
      @axiom.StateNodeSpec::new("completed"),
      @axiom.StateNodeSpec::new("failed"),
      @axiom.StateNodeSpec::new("expired"),
    ],
    initial_state="queued",
    transfers=[
      @axiom.RecordStateTransferSpec::new(
        current="queued",
        next="running",
        trigger_record=@axiom.interaction_event_entity_name,
        target_id_path="payload.job_id",
        trigger_mutation=@axiom.MutationEventKind::Create,
        trigger_match=Some(mesh_eq("interaction_name", "StartMediaJob")),
        patch_fields=[
          @axiom.FieldPatchSpec::new(
            property="held_credits",
            expr=@axiom.FieldPatchExpr::HostField("cost_amount"),
          ),
        ],
      ),
      @axiom.RecordStateTransferSpec::new(
        current="running",
        next="running",
        trigger_record=@axiom.interaction_event_entity_name,
        target_id_path="payload.job_id",
        trigger_mutation=@axiom.MutationEventKind::Create,
        trigger_match=Some(mesh_eq("interaction_name", "RetryMediaJob")),
        patch_fields=[],
      ),
    ],
  )

  let media_ep = @axiom.ExternalProcessSpec::new(
    name="mesh_media_generation",
    host_entity="MediaJob",
    attempt_fence_property="attempt_fence",
    outbox_topic="mesh.media.generate",
    state_property=Some("status"),
    trigger_state=Some("running"),
    trigger_interaction_names=["RetryMediaJob"],
    input_projection=[
      "workspace_id", "reservation_id", "prompt", "worker_secret",
    ],
    timeout_ms=Some(30000L),
    on_completed=[
      @axiom.FieldPatchSpec::new(
        property="status",
        expr=@axiom.FieldPatchExpr::literal(Json::string("completed")),
      ),
      @axiom.FieldPatchSpec::new(
        property="output_url",
        expr=@axiom.FieldPatchExpr::OutcomePath("output_url"),
      ),
      @axiom.FieldPatchSpec::new(
        property="charged_credits",
        expr=@axiom.FieldPatchExpr::AddDecimal(
          field="charged_credits",
          delta_expr=@axiom.FieldPatchExpr::HostField("held_credits"),
        ),
      ),
      @axiom.FieldPatchSpec::new(
        property="held_credits",
        expr=@axiom.FieldPatchExpr::DecimalLiteral(mesh_dec("0.0000")),
      ),
    ],
    on_failed=[
      @axiom.FieldPatchSpec::new(
        property="status",
        expr=@axiom.FieldPatchExpr::literal(Json::string("failed")),
      ),
      @axiom.FieldPatchSpec::new(
        property="error_reason",
        expr=@axiom.FieldPatchExpr::OutcomePath("reason"),
      ),
      @axiom.FieldPatchSpec::new(
        property="refunded_credits",
        expr=@axiom.FieldPatchExpr::AddDecimal(
          field="refunded_credits",
          delta_expr=@axiom.FieldPatchExpr::HostField("held_credits"),
        ),
      ),
      @axiom.FieldPatchSpec::new(
        property="held_credits",
        expr=@axiom.FieldPatchExpr::DecimalLiteral(mesh_dec("0.0000")),
      ),
    ],
    on_expired=[
      @axiom.FieldPatchSpec::new(
        property="status",
        expr=@axiom.FieldPatchExpr::literal(Json::string("expired")),
      ),
      @axiom.FieldPatchSpec::new(
        property="error_reason",
        expr=@axiom.FieldPatchExpr::literal(Json::string("deadline_timeout")),
      ),
      @axiom.FieldPatchSpec::new(
        property="refunded_credits",
        expr=@axiom.FieldPatchExpr::AddDecimal(
          field="refunded_credits",
          delta_expr=@axiom.FieldPatchExpr::HostField("held_credits"),
        ),
      ),
      @axiom.FieldPatchSpec::new(
        property="held_credits",
        expr=@axiom.FieldPatchExpr::DecimalLiteral(mesh_dec("0.0000")),
      ),
    ],
  )

  let start_media_job = @axiom.Interaction::public(
    name="StartMediaJob",
    action=@axiom.Action::new(
      "StartMediaJob",
      kind=@axiom.ActionKind::Custom("StartMediaJob"),
    ),
  )
  let retry_media_job = @axiom.Interaction::public(
    name="RetryMediaJob",
    action=@axiom.Action::new(
      "RetryMediaJob",
      kind=@axiom.ActionKind::Custom("RetryMediaJob"),
    ),
  )

  // Cross-module PolicyBinding: tightens `ReserveCredits` (declared in `billing_ledger_mod`)
  // with monotonic `AND` conjunction checking that the workspace is in `"active"` status.
  let billing_active_policy = @axiom.PolicyBinding::new(
    interaction_name="ReserveCredits",
    conditions=@axiom.Conditions::single(
      @axiom.Condition::new(
        "check_workspace_billing_active",
        handler_name=Some("check_workspace_billing_active"),
      ),
    ),
  )

  @axiom.SchemaModule::new(
    "media_lro_mod",
    entities=[media_job],
    interactions=[start_media_job, retry_media_job],
    computation_bindings=[
      @axiom.ComputationBinding::new(
        id=Some("mesh_media_job_rsm"),
        target=@axiom.BindingTarget::Properties(
          record="MediaJob",
          properties=ReadOnlyArray::from_array(media_rsm.all_owned_properties()),
        ),
        spec=@axiom.ComputationSpec::RecordStateMachine(media_rsm),
      ),
    ],
    policy_bindings=[billing_active_policy],
    external_processes=[media_ep],
  )
}

///|
/// Module 6/6 (`canvas_companion_mod`): Large collaborative document companion envelope —
/// `ExternalBlobRef` offload on `CanvasSnapshot`, `ScopedSequenceSpec` + SQL window
/// `EntityRetention::Cap` on `CanvasOpReceipt`, and `IdempotencySpec` on `AppendCanvasOp`.
fn mesh_canvas_companion_mod() -> @axiom.SchemaModule {
  let canvas_snapshot = @axiom.Entity::new("CanvasSnapshot", properties=[
    @axiom.Property::string("workspace_id"),
    @axiom.Property::string("doc_id"),
    @axiom.Property::string(
      "payload_blob",
      storage_mode=@axiom.StorageMode::ExternalBlobRef(max_inline_bytes=256),
    ),
    @axiom.Property::int("created_at"),
  ])
  let canvas_op_receipt = @axiom.Entity::new(
    "CanvasOpReceipt",
    properties=[
      @axiom.Property::string("workspace_id"),
      @axiom.Property::string("doc_id"),
      @axiom.Property::int("op_seq", nullable=true),
      @axiom.Property::string("op_hash"),
      @axiom.Property::int("created_at"),
    ],
    retention=Some(
      @axiom.EntityRetention::Cap(
        partition_by=["doc_id"],
        retain_latest=3,
        order_by=["op_seq"],
        ttl=None,
      ),
    ),
  )

  let canvas_seq_spec = @axiom.ScopedSequenceSpec::new(
    name="mesh_canvas_doc_seq",
    scope=[
      @axiom.ScopedSequenceScopeItem::ScalarScope(
        name="doc_id",
        scalar_type=@axiom.ScalarType::String,
        path="doc_id",
      ),
    ],
    initial_value=1L,
    step=1L,
  )

  let save_snapshot = @axiom.Interaction::public(
    name="SaveCanvasSnapshot",
    action=@axiom.Action::new(
      "SaveCanvasSnapshot",
      kind=@axiom.ActionKind::Create,
    ),
    data=Some(@axiom.Data::new("CanvasSnapshot")),
  )
  let append_canvas_op = @axiom.Interaction::public(
    name="AppendCanvasOp",
    action=@axiom.Action::new("AppendCanvasOp", kind=@axiom.ActionKind::Create),
    data=Some(@axiom.Data::new("CanvasOpReceipt")),
    idempotency=Some(
      @axiom.IdempotencySpec::new(
        "payload.idempotency_key",
        scope=@axiom.IdempotencyScope::InteractionScope,
      ),
    ),
  )

  @axiom.SchemaModule::new(
    "canvas_companion_mod",
    entities=[canvas_snapshot, canvas_op_receipt],
    interactions=[save_snapshot, append_canvas_op],
    computation_bindings=[
      @axiom.ComputationBinding::new(
        id=Some("mesh_canvas_op_seq_binding"),
        target=@axiom.BindingTarget::Property(
          record="CanvasOpReceipt",
          property="op_seq",
        ),
        spec=@axiom.ComputationSpec::ScopedSequence(canvas_seq_spec),
      ),
    ],
  )
}

///|
/// Closed-world compilation of all 6 independent Mesh `SchemaModule`s.
fn build_mesh_archetype_schema(
  with_view_count_binding~ : Bool = false,
  with_v2_migration_bindings~ : Bool = false,
) -> @axiom.Schema raise Error {
  @axiom.Schema::compile([
    mesh_account_mod(),
    mesh_workspace_drive_mod(),
    mesh_project_index_mod(
      with_view_count_binding~,
      with_v2_migration_bindings~,
    ),
    mesh_billing_ledger_mod(),
    mesh_media_lro_mod(),
    mesh_canvas_companion_mod(),
  ])
}

///|
/// Wires a `Controller` for the 6-module Mesh archetype with built-in computations,
/// `KeyedProjection` callback, domain actions, and admission policies.
fn wire_mesh_controller(
  schema : @axiom.Schema,
  drv : &@axiom.DatabaseDriver,
  clock~ : @axiom.ManualClock,
  locked_subtree_log~ : Array[String]? = None,
  read_replica_driver~ : &@axiom.DatabaseDriver? = None,
  blob_store~ : &@axiom.ExternalBlobStore? = None,
) -> @axiom.Controller raise Error {
  let callbacks = @axiom.ComputationCallbacks::new()
  callbacks.register_keyed_projection("mesh_project_material_index", fn(
    _ctx,
    alias_name,
    rec,
    _deps,
  ) {
    let pid = rec.get("project_id").unwrap()
    let nid = rec.get("drive_node_id").unwrap()
    let label = if alias_name == "video" {
      rec.get("clip_label").unwrap()
    } else {
      rec.get("track_label").unwrap()
    }
    [
      @axiom.TransformRowOutput::entity(
        Map([
          ("project_id", pid),
          ("drive_node_id", nid),
          ("source_kind", @axiom.SqlValue::Text(alias_name)),
          ("ref_label", label),
        ]),
      ),
    ]
  })
  callbacks.register_custom_handlers(
    "mesh_project_view_count",
    @axiom.CustomComputationHandlers::new(
      plan_incremental=Some(fn(ev) {
        if ev.record_name == @axiom.interaction_event_entity_name &&
          ev.kind == @axiom.MutationEventKind::Create {
          @axiom.IncrementalPlan::Incremental([], false)
        } else {
          @axiom.IncrementalPlan::Skip("not interaction event")
        }
      }),
      resolve_target_ids=Some(fn(_ctx, ev) {
        match ev.record {
          Some(rec) => {
            if mesh_sql_text(rec.get("interaction_name")) != "GetProject" {
              return []
            }
            match rec.get("payload_json") {
              Some(@axiom.SqlValue::Text(raw)) => {
                let parsed = @json.parse(raw) catch { _ => return [] }
                match parsed {
                  Json::Object(obj) =>
                    match obj.get("project_id") {
                      Some(Json::String(pid)) if pid.length() > 0 => [pid]
                      _ => []
                    }
                  _ => []
                }
              }
              _ => []
            }
          }
          None => []
        }
      }),
      compute_full=Some(fn(_ctx, _host_id, _deps) {
        @axiom.ComputationOutput::Skip
      }),
      apply_event=Some(fn(_ctx, ev, _host_id, last) {
        match ev.record {
          Some(rec) =>
            if mesh_sql_text(rec.get("interaction_name")) != "GetProject" {
              return @axiom.ComputationOutput::Skip
            }
          None => return @axiom.ComputationOutput::Skip
        }
        let prev = match last {
          Some(@axiom.SqlValue::Int(n)) => n
          _ => 0L
        }
        @axiom.ComputationOutput::Value(@axiom.SqlValue::Int(prev + 1L))
      }),
    ),
  )
  callbacks.register_custom_handlers(
    "mesh_project_clip_summary",
    @axiom.CustomComputationHandlers::new(
      plan_incremental=Some(fn(ev) {
        if ev.record_name == "TimelineClip" {
          @axiom.IncrementalPlan::FullRecompute("clip changed")
        } else {
          @axiom.IncrementalPlan::Skip("not TimelineClip")
        }
      }),
      resolve_target_ids=Some(fn(_ctx, ev) {
        let out : Array[String] = []
        match ev.record {
          Some(r) => {
            let pid = mesh_sql_text(r.get("project_id"))
            if pid.length() > 0 && !out.contains(pid) {
              out.push(pid)
            }
          }
          None => ()
        }
        match ev.old_record {
          Some(r) => {
            let pid = mesh_sql_text(r.get("project_id"))
            if pid.length() > 0 && !out.contains(pid) {
              out.push(pid)
            }
          }
          None => ()
        }
        out
      }),
      compute_full=Some(async fn(
        ctx,
        host_id,
        _deps,
      ) -> @axiom.ComputationOutput raise @axiom.RuntimeError {
        match host_id {
          Some(pid) => {
            let cnt = ctx.count(
              "TimelineClip",
              match_exp=@axiom.MatchExp::Eq(
                "project_id",
                @axiom.SqlValue::Text(pid),
              ),
            )
            @axiom.ComputationOutput::Value(
              @axiom.SqlValue::Text("clips:" + cnt.to_string()),
            )
          }
          None => @axiom.ComputationOutput::Skip
        }
      }),
    ),
  )
  let registry = @axiom.builtin_computation_registry(callbacks=Some(callbacks))
  let ctrl = @axiom.Controller::new(
    schema,
    drv,
    clock~,
    registry~,
    read_replica_driver~,
    blob_store~,
  )

  // Account actions
  ctrl.register_action("CreateUser", async fn(wctx, ictx) {
    let fields : Map[String, @axiom.SqlValue] = Map([
      ("email", ictx.payload.get("email").unwrap()),
      ("display_name", ictx.payload.get("display_name").unwrap()),
      ("api_key_hash", ictx.payload.get("api_key_hash").unwrap()),
      ("role", ictx.payload.get("role").unwrap()),
    ])
    match ictx.payload.get("id") {
      Some(id_v) => fields.set("id", id_v)
      None => ()
    }
    let _ = wctx.create_fact("User", fields)
  })
  ctrl.register_action("CreateWorkspace", async fn(wctx, ictx) {
    let fields : Map[String, @axiom.SqlValue] = Map([
      ("slug", ictx.payload.get("slug").unwrap()),
      ("owner_user_id", ictx.payload.get("owner_user_id").unwrap()),
      ("status", ictx.payload.get("status").unwrap()),
    ])
    match ictx.payload.get("id") {
      Some(id_v) => fields.set("id", id_v)
      None => ()
    }
    let _ = wctx.create_fact("Workspace", fields)
  })

  // Workspace Drive actions & subtree-lock admission policy
  ctrl.register_action("CreateDriveVersion", async fn(wctx, ictx) {
    let fields : Map[String, @axiom.SqlValue] = Map([
      ("workspace_id", ictx.payload.get("workspace_id").unwrap()),
      ("version_tag", ictx.payload.get("version_tag").unwrap()),
      ("duration_ms", ictx.payload.get("duration_ms").unwrap()),
      ("mime_type", ictx.payload.get("mime_type").unwrap()),
      ("transcript_summary", ictx.payload.get("transcript_summary").unwrap()),
    ])
    match ictx.payload.get("id") {
      Some(id_v) => fields.set("id", id_v)
      None => ()
    }
    let _ = wctx.create_fact("DriveVersion", fields)
  })
  ctrl.register_action("CreateDriveNode", async fn(wctx, ictx) {
    let fields : Map[String, @axiom.SqlValue] = Map([
      ("workspace_id", ictx.payload.get("workspace_id").unwrap()),
      (
        "parent_id",
        ictx.payload.get("parent_id").unwrap_or(@axiom.SqlValue::Null),
      ),
      (
        "owner_user_id",
        ictx.payload.get("owner_user_id").unwrap_or(@axiom.SqlValue::Null),
      ),
      ("name", ictx.payload.get("name").unwrap()),
      ("node_kind", ictx.payload.get("node_kind").unwrap()),
      (
        "current_version_id",
        ictx.payload.get("current_version_id").unwrap_or(@axiom.SqlValue::Null),
      ),
      ("size_bytes", ictx.payload.get("size_bytes").unwrap()),
      ("updated_at", ictx.payload.get("updated_at").unwrap()),
      (
        "lock_touches",
        ictx.payload.get("lock_touches").unwrap_or(@axiom.SqlValue::Int(0L)),
      ),
    ])
    match ictx.payload.get("id") {
      Some(id_v) => fields.set("id", id_v)
      None => ()
    }
    let _ = wctx.create_fact("DriveNode", fields)
  })
  ctrl.register_action("SwitchDriveNodeVersion", async fn(wctx, ictx) {
    let nid = mesh_sql_text(ictx.payload.get("node_id"))
    let next_vid = ictx.payload
      .get("current_version_id")
      .unwrap_or(@axiom.SqlValue::Null)
    let _ = wctx.update_fact(
      "DriveNode",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(nid)),
      Map([("current_version_id", next_vid)]),
    )
  })
  ctrl.register_action("UpdateDriveVersionMeta", async fn(wctx, ictx) {
    let vid = mesh_sql_text(ictx.payload.get("version_id"))
    let patch : Map[String, @axiom.SqlValue] = Map([])
    for field in ["duration_ms", "mime_type", "transcript_summary"] {
      match ictx.payload.get(field) {
        Some(v) => patch.set(field, v)
        None => ()
      }
    }
    let _ = wctx.update_fact(
      "DriveVersion",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(vid)),
      patch,
    )
  })
  ctrl.register_condition("check_subtree_permission", fn(cctx) {
    let snap = cctx.snapshot()
    if !snap.is_sealed() {
      return false
    }
    match locked_subtree_log {
      Some(log) => {
        log.clear()
        for rec in snap.get_all("DriveNode") {
          log.push(rec.id().unwrap())
        }
        log.sort_by(fn(a, b) { a.lexical_compare(b) })
      }
      None => ()
    }
    let target_id = mesh_sql_text(
      cctx.interaction_ctx.payload.get("target_node_id"),
    )
    snap.get("DriveNode", target_id) is Some(_)
  })
  ctrl.register_action("LockDriveSubtree", async fn(wctx, ictx) {
    let target_id = mesh_sql_text(ictx.payload.get("target_node_id"))
    let next_touches = ictx.payload
      .get("next_touches")
      .unwrap_or(@axiom.SqlValue::Int(1L))
    let _ = wctx.update_fact(
      "DriveNode",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(target_id)),
      Map([("lock_touches", next_touches)]),
    )
  })

  // Project Index actions
  ctrl.register_action("CreateProject", async fn(wctx, ictx) {
    let fields : Map[String, @axiom.SqlValue] = Map([
      ("workspace_id", ictx.payload.get("workspace_id").unwrap()),
      ("owner_user_id", ictx.payload.get("owner_user_id").unwrap()),
      ("title", ictx.payload.get("title").unwrap()),
    ])
    match ictx.payload.get("id") {
      Some(id_v) => fields.set("id", id_v)
      None => ()
    }
    match ictx.payload.get("clip_count") {
      Some(cc_v) => fields.set("clip_count", cc_v)
      None => ()
    }
    let _ = wctx.create_fact("Project", fields)
  })
  ctrl.register_action("AddTimelineClip", async fn(wctx, ictx) {
    let fields : Map[String, @axiom.SqlValue] = Map([
      ("project_id", ictx.payload.get("project_id").unwrap()),
      ("drive_node_id", ictx.payload.get("drive_node_id").unwrap()),
      ("clip_label", ictx.payload.get("clip_label").unwrap()),
      ("in_ms", ictx.payload.get("in_ms").unwrap()),
      ("out_ms", ictx.payload.get("out_ms").unwrap()),
    ])
    match ictx.payload.get("id") {
      Some(id_v) => fields.set("id", id_v)
      None => ()
    }
    let _ = wctx.create_fact("TimelineClip", fields)
  })
  ctrl.register_action("RemoveTimelineClip", async fn(wctx, ictx) {
    let cid = mesh_sql_text(ictx.payload.get("clip_id"))
    let _ = wctx.delete_fact(
      "TimelineClip",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(cid)),
    )
  })
  ctrl.register_action("AddAudioTrackClip", async fn(wctx, ictx) {
    let fields : Map[String, @axiom.SqlValue] = Map([
      ("project_id", ictx.payload.get("project_id").unwrap()),
      ("drive_node_id", ictx.payload.get("drive_node_id").unwrap()),
      ("track_label", ictx.payload.get("track_label").unwrap()),
      ("gain_db", ictx.payload.get("gain_db").unwrap()),
    ])
    match ictx.payload.get("id") {
      Some(id_v) => fields.set("id", id_v)
      None => ()
    }
    let _ = wctx.create_fact("AudioTrackClip", fields)
  })
  ctrl.register_action("RemoveAudioTrackClip", async fn(wctx, ictx) {
    let cid = mesh_sql_text(ictx.payload.get("clip_id"))
    let _ = wctx.delete_fact(
      "AudioTrackClip",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(cid)),
    )
  })

  // Billing Ledger actions & cross-module conjunctive `AND` policies
  ctrl.register_action("CreateCreditBalance", async fn(wctx, ictx) {
    let fields : Map[String, @axiom.SqlValue] = Map([
      ("workspace_id", ictx.payload.get("workspace_id").unwrap()),
    ])
    match ictx.payload.get("id") {
      Some(id_v) => fields.set("id", id_v)
      None => ()
    }
    let _ = wctx.create_fact("CreditBalance", fields)
  })
  ctrl.register_condition("check_positive_reserve_amount", fn(cctx) {
    match cctx.interaction_ctx.payload.get("amount") {
      Some(@axiom.SqlValue::Decimal(d)) => d.signum() > 0
      _ => false
    }
  })
  ctrl.register_condition("check_workspace_billing_active", async fn(cctx) {
    let ws_id = mesh_sql_text(cctx.interaction_ctx.payload.get("workspace_id"))
    let ws = cctx.find_one(
      "Workspace",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(ws_id)),
    ) catch {
      _ => None
    }
    match ws {
      Some(rec) => mesh_sql_text(rec.get("status")) == "active"
      None => false
    }
  })
  ctrl.register_action("ReserveCredits", async fn(wctx, ictx) {
    let ws_id = mesh_sql_text(ictx.payload.get("workspace_id"))
    let job_ref = mesh_sql_text(ictx.payload.get("job_ref"))
    // Insert a sibling CreditReservation; CreditBalance deduction executes
    // declaratively via `mesh_credit_balance_rsm` in the same SQL transaction so
    // any CheckConstraintViolation on CreditBalance proves full SQL tx rollback.
    let _ = wctx.create_fact(
      "CreditReservation",
      Map([
        ("workspace_id", @axiom.SqlValue::Text(ws_id)),
        ("job_ref", @axiom.SqlValue::Text(job_ref)),
      ]),
    )
  })

  // Media LRO & Canvas Companion actions (wired for complete 6-module compilation)
  ctrl.register_action("StartMediaJob", async fn(wctx, ictx) {
    let job_id = mesh_sql_text(ictx.payload.get("job_id"))
    let ws_id = mesh_sql_text(ictx.payload.get("workspace_id"))
    let res_id = mesh_sql_text(ictx.payload.get("reservation_id"))
    let prompt = mesh_sql_text(ictx.payload.get("prompt"))
    let cost_amt = match ictx.payload.get("cost_amount") {
      Some(@axiom.SqlValue::Decimal(d)) => d
      _ => mesh_dec("0.0000")
    }
    let fields : Map[String, @axiom.SqlValue] = Map([
      ("id", @axiom.SqlValue::Text(job_id)),
      ("workspace_id", @axiom.SqlValue::Text(ws_id)),
      ("reservation_id", @axiom.SqlValue::Text(res_id)),
      ("prompt", @axiom.SqlValue::Text(prompt)),
      ("cost_amount", @axiom.SqlValue::Decimal(cost_amt)),
    ])
    match ictx.payload.get("worker_secret") {
      Some(sv) => fields.set("worker_secret", sv)
      None => ()
    }
    let _ = wctx.create_fact("MediaJob", fields)
  })
  ctrl.register_action("SaveCanvasSnapshot", async fn(wctx, ictx) {
    let fields : Map[String, @axiom.SqlValue] = Map([
      ("workspace_id", ictx.payload.get("workspace_id").unwrap()),
      ("doc_id", ictx.payload.get("doc_id").unwrap()),
      ("payload_blob", ictx.payload.get("payload_blob").unwrap()),
      ("created_at", @axiom.SqlValue::Int(wctx.now_ms())),
    ])
    match ictx.payload.get("id") {
      Some(id_v) => fields.set("id", id_v)
      None => ()
    }
    let _ = wctx.create_fact("CanvasSnapshot", fields)
  })
  ctrl.register_action("AppendCanvasOp", async fn(wctx, ictx) {
    let fields : Map[String, @axiom.SqlValue] = Map([
      ("workspace_id", ictx.payload.get("workspace_id").unwrap()),
      ("doc_id", ictx.payload.get("doc_id").unwrap()),
      ("op_hash", ictx.payload.get("op_hash").unwrap()),
      ("created_at", @axiom.SqlValue::Int(wctx.now_ms())),
    ])
    match ictx.payload.get("id") {
      Some(id_v) => fields.set("id", id_v)
      None => ()
    }
    let _ = wctx.create_fact("CanvasOpReceipt", fields)
  })

  ctrl
}

///|
/// Shared four-quadrant test driver for Mesh 6-module Loops 1 & 2 (workspace/drive topology and credit ledger).
/// Runs identically on SQLite and real PostgreSQL (`127.0.0.1:55439`).
async fn run_mesh_loops_1_and_2(
  drv : &@axiom.DatabaseDriver,
  label : String,
) -> Unit raise Error {
  let schema = build_mesh_archetype_schema()

  // Verify closed-world 6-module compilation plan invariants:
  // - zero physical relations (Workspace <-> DriveNode uses keyless KeyEquiJoin)
  // - GetProject compiles to zero-write ReadOnlyQuery routed to read replica
  // - LockDriveSubtree & ReserveCredits are Protected with active policies
  // - Pass 5 automatically synthesizes secondary indexes (e.g., DriveNode.parent_id, DriveNode.workspace_id)
  assert_eq(
    schema.relations.length(),
    0,
    msg=label + ": zero physical Relation",
  )
  let plan = schema.plan
  let get_proj_plan = plan.find_interaction_plan("GetProject").unwrap()
  assert_eq(get_proj_plan.execution_mode, @axiom.ExecutionMode::ReadOnlyQuery)
  assert_false(get_proj_plan.persist_interaction_event)
  assert_true(get_proj_plan.route_to_read_replica)
  let reserve_plan = plan.find_interaction_plan("ReserveCredits").unwrap()
  assert_eq(reserve_plan.visibility, @axiom.InteractionVisibility::Protected)
  assert_true(
    plan.inferred_indexes.length() >= 4,
    msg=label + ": Pass 5 must synthesize secondary indexes",
  )

  let clock = @axiom.ManualClock::new(initial_ms=1710000000000L)
  let locked_subtree_log : Array[String] = []
  let ctrl = wire_mesh_controller(
    schema,
    drv,
    clock~,
    locked_subtree_log=Some(locked_subtree_log),
  )
  ctrl.setup()

  // Seed User & two Workspaces (ws_alpha active, ws_beta suspended for cross-module PolicyBinding test)
  let _ = ctrl.dispatch(
    "CreateUser",
    @axiom.InteractionContext::new(
      payload=Map([
        ("id", @axiom.SqlValue::Text("usr_alice")),
        ("email", @axiom.SqlValue::Text("alice@mesh.dev")),
        ("display_name", @axiom.SqlValue::Text("Alice")),
        ("api_key_hash", @axiom.SqlValue::Text("sk_live_secret_hash_999")),
        ("role", @axiom.SqlValue::Text("owner")),
      ]),
    ),
  )
  let _ = ctrl.dispatch(
    "CreateWorkspace",
    @axiom.InteractionContext::new(
      payload=Map([
        ("id", @axiom.SqlValue::Text("ws_alpha")),
        ("slug", @axiom.SqlValue::Text("alpha-studio")),
        ("owner_user_id", @axiom.SqlValue::Text("usr_alice")),
        ("status", @axiom.SqlValue::Text("active")),
      ]),
    ),
  )
  let _ = ctrl.dispatch(
    "CreateWorkspace",
    @axiom.InteractionContext::new(
      payload=Map([
        ("id", @axiom.SqlValue::Text("ws_beta")),
        ("slug", @axiom.SqlValue::Text("beta-studio")),
        ("owner_user_id", @axiom.SqlValue::Text("usr_alice")),
        ("status", @axiom.SqlValue::Text("suspended")),
      ]),
    ),
  )

  // ===========================================================================
  // LOOP 1 (Workspace, Drive hierarchy lock, and lookup projection):
  //   1a. Infinite `DriveNode` tree (`WITH RECURSIVE` `HierarchyMatch` + `AdmissionSnapshot` subtree lock)
  //   1b. `DriveNode.current_version_id -> DriveVersion` multi-column `Lookup`
  //   1c. Multi-source `(project_id, drive_node_id)` `KeyedProjection` multiplicity safety
  //   1d. Cross-module keyless `KeyEquiJoin` `Workspace.used_bytes` & `LatestBy` `last_active_at`
  // ===========================================================================

  // Seed DriveVersions V1 & V2
  let _ = ctrl.dispatch(
    "CreateDriveVersion",
    @axiom.InteractionContext::new(
      payload=Map([
        ("id", @axiom.SqlValue::Text("ver_1")),
        ("workspace_id", @axiom.SqlValue::Text("ws_alpha")),
        ("version_tag", @axiom.SqlValue::Text("v1")),
        ("duration_ms", @axiom.SqlValue::Int(12000L)),
        ("mime_type", @axiom.SqlValue::Text("video/mp4")),
        ("transcript_summary", @axiom.SqlValue::Text("v1 draft transcript")),
      ]),
    ),
  )
  let _ = ctrl.dispatch(
    "CreateDriveVersion",
    @axiom.InteractionContext::new(
      payload=Map([
        ("id", @axiom.SqlValue::Text("ver_2")),
        ("workspace_id", @axiom.SqlValue::Text("ws_alpha")),
        ("version_tag", @axiom.SqlValue::Text("v2")),
        ("duration_ms", @axiom.SqlValue::Int(45000L)),
        ("mime_type", @axiom.SqlValue::Text("video/webm")),
        ("transcript_summary", @axiom.SqlValue::Text("v2 final master")),
      ]),
    ),
  )

  // Build 6-level DriveNode directory tree under ws_alpha + sibling branch + isolated ws_beta node
  let tree_nodes : Array[
    (String, String, @axiom.SqlValue, String, Int64, Int64),
  ] = [
    (
      "folder_alpha_root",
      "ws_alpha",
      @axiom.SqlValue::Null,
      "RootA",
      100L,
      1000L,
    ),
    (
      "node_a_l1",
      "ws_alpha",
      @axiom.SqlValue::Text("folder_alpha_root"),
      "Level1",
      200L,
      2000L,
    ),
    (
      "node_a_l2",
      "ws_alpha",
      @axiom.SqlValue::Text("node_a_l1"),
      "Level2",
      300L,
      3000L,
    ),
    (
      "node_a_l3",
      "ws_alpha",
      @axiom.SqlValue::Text("node_a_l2"),
      "Level3",
      400L,
      4000L,
    ),
    (
      "node_a_l4",
      "ws_alpha",
      @axiom.SqlValue::Text("node_a_l3"),
      "Level4",
      500L,
      5000L,
    ),
    (
      "node_a_l5",
      "ws_alpha",
      @axiom.SqlValue::Text("node_a_l4"),
      "LeafAsset.mp4",
      600L,
      6000L,
    ),
    (
      "node_root_b",
      "ws_alpha",
      @axiom.SqlValue::Null,
      "SiblingRootB",
      1000L,
      2500L,
    ),
    (
      "node_b_l1",
      "ws_alpha",
      @axiom.SqlValue::Text("node_root_b"),
      "SiblingChildB1",
      500L,
      3500L,
    ),
    ("node_beta_1", "ws_beta", @axiom.SqlValue::Null, "BetaAsset", 750L, 1500L),
  ]
  for entry in tree_nodes {
    let (nid, ws_id, parent_v, name, size_b, upd_at) = entry
    let _ = ctrl.dispatch(
      "CreateDriveNode",
      @axiom.InteractionContext::new(
        payload=Map([
          ("id", @axiom.SqlValue::Text(nid)),
          ("workspace_id", @axiom.SqlValue::Text(ws_id)),
          ("parent_id", parent_v),
          ("owner_user_id", @axiom.SqlValue::Text("usr_alice")),
          ("name", @axiom.SqlValue::Text(name)),
          ("node_kind", @axiom.SqlValue::Text("asset")),
          ("size_bytes", @axiom.SqlValue::Int(size_b)),
          ("updated_at", @axiom.SqlValue::Int(upd_at)),
        ]),
      ),
    )
  }

  // 1a. Verify WITH RECURSIVE HierarchyMatch (Descendants & Ancestors & sibling isolation)
  let desc_with_self = ctrl.find_records(
    "DriveNode",
    match_exp=@axiom.MatchExp::HierarchyMatch(
      parent_key="parent_id",
      root_id=@axiom.SqlValue::Text("folder_alpha_root"),
      direction=@axiom.HierarchyDirection::Descendants,
      include_self=true,
      max_depth=64,
    ),
  )
  let desc_ids = desc_with_self.map(fn(r) { r.id().unwrap() })
  desc_ids.sort_by(fn(a, b) { a.lexical_compare(b) })
  assert_eq(
    desc_ids,
    [
      "folder_alpha_root", "node_a_l1", "node_a_l2", "node_a_l3", "node_a_l4", "node_a_l5",
    ],
    msg=label + ": Descendants(folder_alpha_root, include_self=true)",
  )

  let desc_no_self = ctrl.find_records(
    "DriveNode",
    match_exp=@axiom.MatchExp::HierarchyMatch(
      parent_key="parent_id",
      root_id=@axiom.SqlValue::Text("folder_alpha_root"),
      direction=@axiom.HierarchyDirection::Descendants,
      include_self=false,
      max_depth=64,
    ),
  )
  assert_eq(desc_no_self.length(), 5)

  let ancestors_leaf = ctrl.find_records(
    "DriveNode",
    match_exp=@axiom.MatchExp::HierarchyMatch(
      parent_key="parent_id",
      root_id=@axiom.SqlValue::Text("node_a_l5"),
      direction=@axiom.HierarchyDirection::Ancestors,
      include_self=true,
      max_depth=64,
    ),
  )
  let anc_ids = ancestors_leaf.map(fn(r) { r.id().unwrap() })
  anc_ids.sort_by(fn(a, b) { a.lexical_compare(b) })
  assert_eq(
    anc_ids,
    [
      "folder_alpha_root", "node_a_l1", "node_a_l2", "node_a_l3", "node_a_l4", "node_a_l5",
    ],
    msg=label +
      ": Ancestors(node_a_l5) reaches folder_alpha_root without siblings",
  )

  // 1a (cont). Verify Protected LockDriveSubtree with dynamic AdmissionLockMode::HierarchyLock
  let _ = ctrl.dispatch(
    "LockDriveSubtree",
    @axiom.InteractionContext::new(
      payload=Map([
        ("root_folder_id", @axiom.SqlValue::Text("folder_alpha_root")),
        ("target_node_id", @axiom.SqlValue::Text("node_a_l5")),
        ("next_touches", @axiom.SqlValue::Int(1L)),
      ]),
    ),
  )
  assert_eq(
    locked_subtree_log,
    [
      "folder_alpha_root", "node_a_l1", "node_a_l2", "node_a_l3", "node_a_l4", "node_a_l5",
    ],
    msg=label +
      ": AdmissionSnapshot captured exact dynamic subtree excluding siblings",
  )
  let leaf_after_lock = ctrl
    .find_one(
      "DriveNode",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("node_a_l5")),
    )
    .unwrap()
  assert_eq(mesh_sql_int(leaf_after_lock.get("lock_touches")), 1L)

  // Target outside locked subtree (sibling node_root_b) MUST be rejected with AdmissionDenied
  let mut sibling_denied = false
  try {
    let _ = ctrl.dispatch(
      "LockDriveSubtree",
      @axiom.InteractionContext::new(
        payload=Map([
          ("root_folder_id", @axiom.SqlValue::Text("folder_alpha_root")),
          ("target_node_id", @axiom.SqlValue::Text("node_root_b")),
          ("next_touches", @axiom.SqlValue::Int(99L)),
        ]),
      ),
    )
  } catch {
    @axiom.RuntimeError::AdmissionDenied(interaction="LockDriveSubtree", ..) =>
      sibling_denied = true
    err => raise err
  }
  assert_true(
    sibling_denied,
    msg=label + ": sibling outside locked subtree must raise AdmissionDenied",
  )

  // Dynamically locking sibling subtree `node_root_b` with the exact same compiled schema
  let _ = ctrl.dispatch(
    "LockDriveSubtree",
    @axiom.InteractionContext::new(
      payload=Map([
        ("root_folder_id", @axiom.SqlValue::Text("node_root_b")),
        ("target_node_id", @axiom.SqlValue::Text("node_b_l1")),
        ("next_touches", @axiom.SqlValue::Int(2L)),
      ]),
    ),
  )
  assert_eq(
    locked_subtree_log,
    ["node_b_l1", "node_root_b"],
    msg=label +
      ": dynamic HierarchyLock switches root subtree at runtime without recompiling schema",
  )

  // 1b. Multi-column Lookup (`DriveNode.current_version_id -> DriveVersion`):
  //     bind V1 -> update V1 -> switch to V2 -> mutate historical V1 (0 pollution!) -> null pointer
  let _ = ctrl.dispatch(
    "SwitchDriveNodeVersion",
    @axiom.InteractionContext::new(
      payload=Map([
        ("node_id", @axiom.SqlValue::Text("node_a_l5")),
        ("current_version_id", @axiom.SqlValue::Text("ver_1")),
      ]),
    ),
  )
  let leaf_v1 = ctrl
    .find_one(
      "DriveNode",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("node_a_l5")),
    )
    .unwrap()
  assert_eq(mesh_sql_int(leaf_v1.get("display_duration_ms")), 12000L)
  assert_eq(mesh_sql_text(leaf_v1.get("display_mime")), "video/mp4")
  assert_eq(
    mesh_sql_text(leaf_v1.get("transcript_summary")),
    "v1 draft transcript",
  )

  // Target-update propagation while pointing to V1
  let _ = ctrl.dispatch(
    "UpdateDriveVersionMeta",
    @axiom.InteractionContext::new(
      payload=Map([
        ("version_id", @axiom.SqlValue::Text("ver_1")),
        ("transcript_summary", @axiom.SqlValue::Text("v1 revised transcript")),
      ]),
    ),
  )
  let leaf_v1_upd = ctrl
    .find_one(
      "DriveNode",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("node_a_l5")),
    )
    .unwrap()
  assert_eq(
    mesh_sql_text(leaf_v1_upd.get("transcript_summary")),
    "v1 revised transcript",
  )

  // Pointer switch V1 -> V2
  let _ = ctrl.dispatch(
    "SwitchDriveNodeVersion",
    @axiom.InteractionContext::new(
      payload=Map([
        ("node_id", @axiom.SqlValue::Text("node_a_l5")),
        ("current_version_id", @axiom.SqlValue::Text("ver_2")),
      ]),
    ),
  )
  let leaf_v2 = ctrl
    .find_one(
      "DriveNode",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("node_a_l5")),
    )
    .unwrap()
  assert_eq(mesh_sql_int(leaf_v2.get("display_duration_ms")), 45000L)
  assert_eq(mesh_sql_text(leaf_v2.get("display_mime")), "video/webm")
  assert_eq(mesh_sql_text(leaf_v2.get("transcript_summary")), "v2 final master")

  // Mutating historical V1 MUST NOT pollute node_a_l5 (currently pointing to V2)
  let _ = ctrl.dispatch(
    "UpdateDriveVersionMeta",
    @axiom.InteractionContext::new(
      payload=Map([
        ("version_id", @axiom.SqlValue::Text("ver_1")),
        ("duration_ms", @axiom.SqlValue::Int(99999L)),
        ("mime_type", @axiom.SqlValue::Text("video/corrupt")),
        ("transcript_summary", @axiom.SqlValue::Text("historical v1 edit")),
      ]),
    ),
  )
  let leaf_still_v2 = ctrl
    .find_one(
      "DriveNode",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("node_a_l5")),
    )
    .unwrap()
  assert_eq(mesh_sql_int(leaf_still_v2.get("display_duration_ms")), 45000L)
  assert_eq(mesh_sql_text(leaf_still_v2.get("display_mime")), "video/webm")
  assert_eq(
    mesh_sql_text(leaf_still_v2.get("transcript_summary")),
    "v2 final master",
    msg=label + ": editing old V1 must never overwrite current V2 lookup fields",
  )

  // Clearing pointer (`Null`) resets all 3 lookup projection columns to `Null`
  let _ = ctrl.dispatch(
    "SwitchDriveNodeVersion",
    @axiom.InteractionContext::new(
      payload=Map([
        ("node_id", @axiom.SqlValue::Text("node_a_l5")),
        ("current_version_id", @axiom.SqlValue::Null),
      ]),
    ),
  )
  let leaf_cleared = ctrl
    .find_one(
      "DriveNode",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("node_a_l5")),
    )
    .unwrap()
  assert_eq(
    leaf_cleared.get("display_duration_ms"),
    Some(@axiom.SqlValue::Null),
  )
  assert_eq(leaf_cleared.get("display_mime"), Some(@axiom.SqlValue::Null))
  assert_eq(leaf_cleared.get("transcript_summary"), Some(@axiom.SqlValue::Null))

  // Creation-time Lookup population: new DriveNode created with current_version_id = ver_2
  let _ = ctrl.dispatch(
    "CreateDriveNode",
    @axiom.InteractionContext::new(
      payload=Map([
        ("id", @axiom.SqlValue::Text("node_b_v2")),
        ("workspace_id", @axiom.SqlValue::Text("ws_beta")),
        ("parent_id", @axiom.SqlValue::Null),
        ("owner_user_id", @axiom.SqlValue::Text("usr_alice")),
        ("name", @axiom.SqlValue::Text("BetaMaster.webm")),
        ("node_kind", @axiom.SqlValue::Text("asset")),
        ("current_version_id", @axiom.SqlValue::Text("ver_2")),
        ("size_bytes", @axiom.SqlValue::Int(250L)),
        ("updated_at", @axiom.SqlValue::Int(1200L)),
      ]),
    ),
  )
  let beta_v2_row = ctrl
    .find_one(
      "DriveNode",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("node_b_v2")),
    )
    .unwrap()
  assert_eq(mesh_sql_int(beta_v2_row.get("display_duration_ms")), 45000L)
  assert_eq(mesh_sql_text(beta_v2_row.get("display_mime")), "video/webm")
  assert_eq(
    mesh_sql_text(beta_v2_row.get("transcript_summary")),
    "v2 final master",
  )
  // Remove temporary creation-time check node so ws_beta baseline counts remain clean
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "DriveNode",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("node_b_v2")),
    )

  // 1c. Multi-source `(project_id, drive_node_id)` `KeyedProjection` material index:
  //     verify multiplicity > 0 prevents spurious delete and keeps derived PK id stable,
  //     and multiplicity -> 0 deletes precisely.
  let _ = ctrl.dispatch(
    "CreateProject",
    @axiom.InteractionContext::new(
      payload=Map([
        ("id", @axiom.SqlValue::Text("proj_1")),
        ("workspace_id", @axiom.SqlValue::Text("ws_alpha")),
        ("owner_user_id", @axiom.SqlValue::Text("usr_alice")),
        ("title", @axiom.SqlValue::Text("Launch Film")),
      ]),
    ),
  )
  let _ = ctrl.dispatch(
    "AddTimelineClip",
    @axiom.InteractionContext::new(
      payload=Map([
        ("id", @axiom.SqlValue::Text("clip_v1")),
        ("project_id", @axiom.SqlValue::Text("proj_1")),
        ("drive_node_id", @axiom.SqlValue::Text("node_a_l5")),
        ("clip_label", @axiom.SqlValue::Text("Intro Cut")),
        ("in_ms", @axiom.SqlValue::Int(0L)),
        ("out_ms", @axiom.SqlValue::Int(5000L)),
      ]),
    ),
  )
  let idx_after_v1 = ctrl.find_records(
    "ProjectMaterialIndex",
    match_exp=@axiom.MatchExp::And(
      @axiom.MatchExp::Eq("project_id", @axiom.SqlValue::Text("proj_1")),
      @axiom.MatchExp::Eq("drive_node_id", @axiom.SqlValue::Text("node_a_l5")),
    ),
  )
  assert_eq(idx_after_v1.length(), 1)
  let orig_material_pk = idx_after_v1[0].id().unwrap()

  // Add second video clip + an audio track clip referencing the exact same (proj_1, node_a_l5) -> multiplicity = 3
  let _ = ctrl.dispatch(
    "AddTimelineClip",
    @axiom.InteractionContext::new(
      payload=Map([
        ("id", @axiom.SqlValue::Text("clip_v2")),
        ("project_id", @axiom.SqlValue::Text("proj_1")),
        ("drive_node_id", @axiom.SqlValue::Text("node_a_l5")),
        ("clip_label", @axiom.SqlValue::Text("Outro Cut")),
        ("in_ms", @axiom.SqlValue::Int(5000L)),
        ("out_ms", @axiom.SqlValue::Int(10000L)),
      ]),
    ),
  )
  let _ = ctrl.dispatch(
    "AddAudioTrackClip",
    @axiom.InteractionContext::new(
      payload=Map([
        ("id", @axiom.SqlValue::Text("clip_a1")),
        ("project_id", @axiom.SqlValue::Text("proj_1")),
        ("drive_node_id", @axiom.SqlValue::Text("node_a_l5")),
        ("track_label", @axiom.SqlValue::Text("Voiceover Stem")),
        ("gain_db", @axiom.SqlValue::Int(-3L)),
      ]),
    ),
  )
  // Also add an unrelated material reference to verify isolation
  let _ = ctrl.dispatch(
    "AddTimelineClip",
    @axiom.InteractionContext::new(
      payload=Map([
        ("id", @axiom.SqlValue::Text("clip_other")),
        ("project_id", @axiom.SqlValue::Text("proj_1")),
        ("drive_node_id", @axiom.SqlValue::Text("node_a_l3")),
        ("clip_label", @axiom.SqlValue::Text("B-Roll")),
        ("in_ms", @axiom.SqlValue::Int(1000L)),
        ("out_ms", @axiom.SqlValue::Int(3000L)),
      ]),
    ),
  )
  assert_eq(ctrl.find_records("ProjectMaterialIndex").length(), 2)
  let idx_mult3 = ctrl
    .find_one(
      "ProjectMaterialIndex",
      @axiom.MatchExp::And(
        @axiom.MatchExp::Eq("project_id", @axiom.SqlValue::Text("proj_1")),
        @axiom.MatchExp::Eq("drive_node_id", @axiom.SqlValue::Text("node_a_l5")),
      ),
    )
    .unwrap()
  assert_eq(
    idx_mult3.id().unwrap(),
    orig_material_pk,
    msg=label +
      ": KeyedProjection PK must stay stable across multi-source fan-in",
  )

  // Delete clip_v1 (multiplicity 3 -> 2): row MUST remain with identical PK
  let _ = ctrl.dispatch(
    "RemoveTimelineClip",
    @axiom.InteractionContext::new(
      payload=Map([("clip_id", @axiom.SqlValue::Text("clip_v1"))]),
    ),
  )
  let idx_mult2 = ctrl
    .find_one(
      "ProjectMaterialIndex",
      @axiom.MatchExp::And(
        @axiom.MatchExp::Eq("project_id", @axiom.SqlValue::Text("proj_1")),
        @axiom.MatchExp::Eq("drive_node_id", @axiom.SqlValue::Text("node_a_l5")),
      ),
    )
    .unwrap()
  assert_eq(idx_mult2.id().unwrap(), orig_material_pk)

  // Delete clip_v2 (multiplicity 2 -> 1, only AudioTrackClip survives): row MUST remain with identical PK & audio source_kind
  let _ = ctrl.dispatch(
    "RemoveTimelineClip",
    @axiom.InteractionContext::new(
      payload=Map([("clip_id", @axiom.SqlValue::Text("clip_v2"))]),
    ),
  )
  let idx_mult1 = ctrl
    .find_one(
      "ProjectMaterialIndex",
      @axiom.MatchExp::And(
        @axiom.MatchExp::Eq("project_id", @axiom.SqlValue::Text("proj_1")),
        @axiom.MatchExp::Eq("drive_node_id", @axiom.SqlValue::Text("node_a_l5")),
      ),
    )
    .unwrap()
  assert_eq(idx_mult1.id().unwrap(), orig_material_pk)
  assert_eq(mesh_sql_text(idx_mult1.get("source_kind")), "audio")
  assert_eq(mesh_sql_text(idx_mult1.get("ref_label")), "Voiceover Stem")

  // Delete final contributor clip_a1 (multiplicity 1 -> 0): row MUST be precisely deleted, sibling untouched
  let _ = ctrl.dispatch(
    "RemoveAudioTrackClip",
    @axiom.InteractionContext::new(
      payload=Map([("clip_id", @axiom.SqlValue::Text("clip_a1"))]),
    ),
  )
  let idx_mult0 = ctrl.find_one(
    "ProjectMaterialIndex",
    @axiom.MatchExp::And(
      @axiom.MatchExp::Eq("project_id", @axiom.SqlValue::Text("proj_1")),
      @axiom.MatchExp::Eq("drive_node_id", @axiom.SqlValue::Text("node_a_l5")),
    ),
  )
  assert_true(
    idx_mult0 is None,
    msg=label +
      ": KeyedProjection row must be deleted when multiplicity reaches 0",
  )
  assert_eq(ctrl.find_records("ProjectMaterialIndex").length(), 1)

  // Natural-key migration on surviving clip_other: (proj_1, node_a_l3) -> (proj_1, node_a_l2)
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "TimelineClip",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("clip_other")),
      Map([("drive_node_id", @axiom.SqlValue::Text("node_a_l2"))]),
    )
  assert_true(
    ctrl.find_one(
      "ProjectMaterialIndex",
      @axiom.MatchExp::And(
        @axiom.MatchExp::Eq("project_id", @axiom.SqlValue::Text("proj_1")),
        @axiom.MatchExp::Eq("drive_node_id", @axiom.SqlValue::Text("node_a_l3")),
      ),
    )
    is None,
  )
  assert_true(
    ctrl.find_one(
      "ProjectMaterialIndex",
      @axiom.MatchExp::And(
        @axiom.MatchExp::Eq("project_id", @axiom.SqlValue::Text("proj_1")),
        @axiom.MatchExp::Eq("drive_node_id", @axiom.SqlValue::Text("node_a_l2")),
      ),
    )
    is Some(_),
  )

  // 1d. Cross-module keyless `KeyEquiJoin` `Workspace.used_bytes` & `LatestBy` `last_active_at`
  // Initial ws_alpha sum: 100+200+300+400+500+600+1000+500 = 3600, max updated_at = 6000
  // Initial ws_beta sum: 750, max updated_at = 1500
  let ws_a1 = ctrl
    .find_one(
      "Workspace",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("ws_alpha")),
    )
    .unwrap()
  assert_eq(mesh_sql_int(ws_a1.get("used_bytes")), 3600L)
  assert_eq(mesh_sql_int(ws_a1.get("last_active_at")), 6000L)
  let ws_b1 = ctrl
    .find_one(
      "Workspace",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("ws_beta")),
    )
    .unwrap()
  assert_eq(mesh_sql_int(ws_b1.get("used_bytes")), 750L)
  assert_eq(mesh_sql_int(ws_b1.get("last_active_at")), 1500L)

  // Create a dedicated high-water leaf node under ws_alpha (size=750, updated_at=9000L)
  // so we can verify LatestBy runner-up fallback on deletion without disconnecting node_a_l5.
  let _ = ctrl.dispatch(
    "CreateDriveNode",
    @axiom.InteractionContext::new(
      payload=Map([
        ("id", @axiom.SqlValue::Text("node_a_peak")),
        ("workspace_id", @axiom.SqlValue::Text("ws_alpha")),
        ("parent_id", @axiom.SqlValue::Text("folder_alpha_root")),
        ("owner_user_id", @axiom.SqlValue::Text("usr_alice")),
        ("name", @axiom.SqlValue::Text("PeakLeaf.mov")),
        ("node_kind", @axiom.SqlValue::Text("asset")),
        ("size_bytes", @axiom.SqlValue::Int(750L)),
        ("updated_at", @axiom.SqlValue::Int(9000L)),
      ]),
    ),
  )
  let ws_a2 = ctrl
    .find_one(
      "Workspace",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("ws_alpha")),
    )
    .unwrap()
  assert_eq(mesh_sql_int(ws_a2.get("used_bytes")), 4350L)
  assert_eq(mesh_sql_int(ws_a2.get("last_active_at")), 9000L)

  // In-place update on node_a_peak (+200 bytes -> 950, timestamp 9000 -> 9500)
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "DriveNode",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("node_a_peak")),
      Map([
        ("size_bytes", @axiom.SqlValue::Int(950L)),
        ("updated_at", @axiom.SqlValue::Int(9500L)),
      ]),
    )
  let ws_a2_upd = ctrl
    .find_one(
      "Workspace",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("ws_alpha")),
    )
    .unwrap()
  assert_eq(mesh_sql_int(ws_a2_upd.get("used_bytes")), 4550L)
  assert_eq(mesh_sql_int(ws_a2_upd.get("last_active_at")), 9500L)

  // Cross-workspace migration: move node_b_l1 (size=500, updated_at=3500) from ws_alpha -> ws_beta
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "DriveNode",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("node_b_l1")),
      Map([("workspace_id", @axiom.SqlValue::Text("ws_beta"))]),
    )
  let ws_a3 = ctrl
    .find_one(
      "Workspace",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("ws_alpha")),
    )
    .unwrap()
  let ws_b3 = ctrl
    .find_one(
      "Workspace",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("ws_beta")),
    )
    .unwrap()
  assert_eq(mesh_sql_int(ws_a3.get("used_bytes")), 4050L)
  assert_eq(mesh_sql_int(ws_b3.get("used_bytes")), 1250L)
  assert_eq(mesh_sql_int(ws_b3.get("last_active_at")), 3500L)

  // Delete node_a_peak (current LatestBy winner at 9500L, size=950) -> runner-up fallback to 6000L & sum=3100L
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "DriveNode",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("node_a_peak")),
    )
  let ws_a4 = ctrl
    .find_one(
      "Workspace",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("ws_alpha")),
    )
    .unwrap()
  assert_eq(mesh_sql_int(ws_a4.get("used_bytes")), 3100L)
  assert_eq(
    mesh_sql_int(ws_a4.get("last_active_at")),
    6000L,
    msg=label +
      ": LatestBy must fall back to runner-up timestamp on extremum deletion",
  )

  // ===========================================================================
  // LOOP 2 (Credit balance reservation and ledger convergence):
  //   2a. `Decimal(18, 4)` `CreditBalance` + `CheckConstraint` + `CheckViolation` rollback
  //       + Cross-module `PolicyBinding` `AND` conjunction
  //   2b. `RecordStateMachine` multi-column atomic transitions & sequential CAS conflicts
  //       (`VersionConflict`, `FenceLost`, `StateCasMismatch`)
  // ===========================================================================
  let _ = ctrl.dispatch(
    "CreateCreditBalance",
    @axiom.InteractionContext::new(
      payload=Map([
        ("id", @axiom.SqlValue::Text("bal_alpha")),
        ("workspace_id", @axiom.SqlValue::Text("ws_alpha")),
        ("available", mesh_dec_sql("100.0000")),
        ("reserved", mesh_dec_sql("0.0000")),
      ]),
    ),
  )
  let _ = ctrl.dispatch(
    "CreateCreditBalance",
    @axiom.InteractionContext::new(
      payload=Map([
        ("id", @axiom.SqlValue::Text("bal_beta")),
        ("workspace_id", @axiom.SqlValue::Text("ws_beta")),
        ("available", mesh_dec_sql("50.0000")),
        ("reserved", mesh_dec_sql("0.0000")),
      ]),
    ),
  )

  // Exact fixed-point Decimal(18,4) arithmetic (0.1 + 0.2 + 33.3333 = 33.6333, zero float drift)
  for pair in [("job_1", "0.1000"), ("job_2", "0.2000"), ("job_3", "33.3333")] {
    let (jref, amt_str) = pair
    let _ = ctrl.dispatch(
      "ReserveCredits",
      @axiom.InteractionContext::new(
        payload=Map([
          ("workspace_id", @axiom.SqlValue::Text("ws_alpha")),
          ("job_ref", @axiom.SqlValue::Text(jref)),
          ("amount", mesh_dec_sql(amt_str)),
        ]),
      ),
    )
  }
  let bal_after_ok = ctrl
    .find_one(
      "CreditBalance",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("bal_alpha")),
    )
    .unwrap()
  mesh_assert_dec_eq(
    bal_after_ok.get("available"),
    "66.3667",
    msg=label + ": exact Decimal available",
  )
  mesh_assert_dec_eq(
    bal_after_ok.get("reserved"),
    "33.6333",
    msg=label + ": exact Decimal reserved",
  )
  // Verify declarative CreditBalance RSM mutations propagate downstream to Workspace.ledger_reserved_total
  let ws_alpha_after_reserve = ctrl
    .find_one(
      "Workspace",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("ws_alpha")),
    )
    .unwrap()
  mesh_assert_dec_eq(
    ws_alpha_after_reserve.get("ledger_reserved_total"),
    "33.6333",
    msg=label +
      ": declarative CreditBalance reserve must propagate to Workspace.ledger_reserved_total",
  )
  let res_count_before = ctrl.find_records("CreditReservation").length()
  assert_eq(res_count_before, 3)

  // Cross-module PolicyBinding `AND` test 1: inline policy rejects non-positive amount
  let mut neg_amt_denied = false
  try {
    let _ = ctrl.dispatch(
      "ReserveCredits",
      @axiom.InteractionContext::new(
        payload=Map([
          ("workspace_id", @axiom.SqlValue::Text("ws_alpha")),
          ("job_ref", @axiom.SqlValue::Text("job_zero")),
          ("amount", mesh_dec_sql("0.0000")),
        ]),
      ),
    )
  } catch {
    @axiom.RuntimeError::AdmissionDenied(
      interaction="ReserveCredits",
      condition="check_positive_reserve_amount",
      ..
    ) => neg_amt_denied = true
    err => raise err
  }
  assert_true(
    neg_amt_denied,
    msg=label + ": inline condition must deny 0.0000 amount",
  )

  // Cross-module PolicyBinding `AND` test 2: media_lro_mod external PolicyBinding rejects suspended ws_beta
  let mut suspended_ws_denied = false
  try {
    let _ = ctrl.dispatch(
      "ReserveCredits",
      @axiom.InteractionContext::new(
        payload=Map([
          ("workspace_id", @axiom.SqlValue::Text("ws_beta")),
          ("job_ref", @axiom.SqlValue::Text("job_suspended")),
          ("amount", mesh_dec_sql("5.0000")),
        ]),
      ),
    )
  } catch {
    @axiom.RuntimeError::AdmissionDenied(
      interaction="ReserveCredits",
      condition="check_workspace_billing_active",
      ..
    ) => suspended_ws_denied = true
    err => raise err
  }
  assert_true(
    suspended_ws_denied,
    msg=label + ": cross-module PolicyBinding AND must deny suspended workspace",
  )

  // CheckConstraint violation on overdraft (66.3668 > 66.3667 -> available = -0.0001):
  // MUST raise CheckConstraintViolation AND roll back sibling CreditReservation insert!
  let mut saw_check_violation = false
  try {
    let _ = ctrl.dispatch(
      "ReserveCredits",
      @axiom.InteractionContext::new(
        payload=Map([
          ("workspace_id", @axiom.SqlValue::Text("ws_alpha")),
          ("job_ref", @axiom.SqlValue::Text("job_overdraft")),
          ("amount", mesh_dec_sql("66.3668")),
        ]),
      ),
    )
  } catch {
    @axiom.RuntimeError::Storage(
      @axiom.StorageError::CheckConstraintViolation(
        entity="CreditBalance",
        constraint="credit_balance_non_negative",
        ..
      ),
    ) => saw_check_violation = true
    err => raise err
  }
  assert_true(
    saw_check_violation,
    msg=label + ": overdraft must raise CheckConstraintViolation",
  )
  let bal_after_rollback = ctrl
    .find_one(
      "CreditBalance",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("bal_alpha")),
    )
    .unwrap()
  mesh_assert_dec_eq(
    bal_after_rollback.get("available"),
    "66.3667",
    msg=label + ": available unchanged after CheckConstraintViolation rollback",
  )
  mesh_assert_dec_eq(
    bal_after_rollback.get("reserved"),
    "33.6333",
    msg=label + ": reserved unchanged after CheckConstraintViolation rollback",
  )
  assert_eq(
    ctrl.find_records("CreditReservation").length(),
    res_count_before,
    msg=label +
      ": sibling CreditReservation insert must roll back with CheckConstraintViolation",
  )

  // Physical SQL `CHECK (...)` DDL defense-in-depth verification:
  // Bypass storage pre-check via raw SQL UPDATE and assert DriverError::CheckViolation directly from DB!
  let bal_mapping = ctrl
    .storage(@kernel.Cap::mint())
    .table_map(@kernel.Cap::mint())
    .get_entity("CreditBalance")
    .unwrap()
  let avail_col = bal_mapping.column_by_property.get("available").unwrap()
  let dialect = drv.dialect()
  let raw_sql = "UPDATE " +
    dialect.quote_identifier(bal_mapping.table_name) +
    " SET " +
    dialect.quote_identifier(avail_col.column_name) +
    " = " +
    dialect.placeholder(1) +
    " WHERE " +
    dialect.quote_identifier("id") +
    " = " +
    dialect.placeholder(2)
  let raw_neg_param = match dialect {
    @axiom.Dialect::Sqlite => @axiom.SqlValue::Int(-1L)
    @axiom.Dialect::Postgres => mesh_dec_sql("-0.0001")
  }
  let mut saw_db_check_violation = false
  try {
    let _ = drv.execute(raw_sql, [
      raw_neg_param,
      @axiom.SqlValue::Text("bal_alpha"),
    ])
  } catch {
    @axiom.DriverError::CheckViolation(..) => saw_db_check_violation = true
    err => raise err
  }
  assert_true(
    saw_db_check_violation,
    msg=label +
      ": physical SQL CHECK DDL must raise DriverError::CheckViolation",
  )

  // Verify DerivedFieldGuard rejects direct fact write to derived CreditBalance.reserved
  let mut saw_derived_guard = false
  try {
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .update_fact(
        "CreditBalance",
        @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("bal_alpha")),
        Map([("reserved", mesh_dec_sql("-0.0001"))]),
      )
  } catch {
    @axiom.RuntimeError::DerivedFieldWriteForbidden(
      entity="CreditBalance",
      field="reserved",
    ) => saw_derived_guard = true
    err => raise err
  }
  assert_true(
    saw_derived_guard,
    msg=label + ": DerivedFieldGuard must block direct fact write to reserved",
  )

  // Also verify second conjunct of CheckConstraint (`reserved >= 0`) rejects negative `reserved`
  // through the declarative CreateCreditBalance front-door path
  let mut saw_reserved_neg = false
  try {
    let _ = ctrl.dispatch(
      "CreateCreditBalance",
      @axiom.InteractionContext::new(
        payload=Map([
          ("id", @axiom.SqlValue::Text("bal_neg_reserved")),
          ("workspace_id", @axiom.SqlValue::Text("ws_neg_reserved")),
          ("available", mesh_dec_sql("10.0000")),
          ("reserved", mesh_dec_sql("-0.0001")),
        ]),
      ),
    )
  } catch {
    @axiom.RuntimeError::Storage(
      @axiom.StorageError::CheckConstraintViolation(
        entity="CreditBalance",
        constraint="credit_balance_non_negative",
        ..
      ),
    ) => saw_reserved_neg = true
    err => raise err
  }
  assert_true(
    saw_reserved_neg,
    msg=label + ": negative reserved must also trigger CheckConstraintViolation",
  )

  // 2b. RecordStateMachine multi-column atomic transitions & sequential CAS classification
  let rsm_rec = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "CreditReservation",
      Map([
        ("workspace_id", @axiom.SqlValue::Text("ws_alpha")),
        ("job_ref", @axiom.SqlValue::Text("job_rsm_seq")),
      ]),
    )
  let rid = rsm_rec.id().unwrap()
  let rsm_init = ctrl
    .find_one(
      "CreditReservation",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(rid)),
    )
    .unwrap()
  assert_eq(mesh_sql_text(rsm_init.get("status")), "pending")
  assert_eq(mesh_sql_int(rsm_init.get("version")), 0L)
  // Made apart from `ReserveCredits`: no attempt was started for it.
  assert_eq(mesh_sql_int(rsm_init.get("fence")), 0L)

  // Atomic multi-column transition: pending -> reserved
  let _ = ctrl.dispatch(
    "ClaimReservation",
    @axiom.InteractionContext::new(
      payload=Map([
        ("reservation_id", @axiom.SqlValue::Text(rid)),
        ("expected_version", @axiom.SqlValue::Int(0L)),
        ("expected_fence", @axiom.SqlValue::Int(0L)),
        ("amount", mesh_dec_sql("12.3456")),
        ("operator_id", @axiom.SqlValue::Text("op_alice")),
        ("settlement_note", @axiom.SqlValue::Text("reserved_atomically")),
      ]),
    ),
  )
  let rsm_reserved = ctrl
    .find_one(
      "CreditReservation",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(rid)),
    )
    .unwrap()
  assert_eq(mesh_sql_text(rsm_reserved.get("status")), "reserved")
  assert_eq(mesh_sql_int(rsm_reserved.get("version")), 1L)
  mesh_assert_dec_eq(rsm_reserved.get("amount"), "12.3456")
  assert_eq(mesh_sql_text(rsm_reserved.get("operator_id")), "op_alice")
  assert_eq(
    mesh_sql_text(rsm_reserved.get("settlement_note")),
    "reserved_atomically",
  )

  // Stale expected_version -> ConcurrencyConflict(VersionConflict) with zero partial update
  let mut saw_ver_conflict = false
  try {
    let _ = ctrl.dispatch(
      "UpdateReservationNote",
      @axiom.InteractionContext::new(
        payload=Map([
          ("reservation_id", @axiom.SqlValue::Text(rid)),
          ("expected_version", @axiom.SqlValue::Int(0L)),
          ("expected_fence", @axiom.SqlValue::Int(0L)),
          ("amount", mesh_dec_sql("99.9999")),
          ("operator_id", @axiom.SqlValue::Text("op_stale")),
          ("settlement_note", @axiom.SqlValue::Text("must_not_apply")),
        ]),
      ),
    )
  } catch {
    @axiom.RuntimeError::ConcurrencyConflict(
      kind=@axiom.ConcurrencyConflictKind::VersionConflict,
      ..
    ) => saw_ver_conflict = true
    err => raise err
  }
  assert_true(
    saw_ver_conflict,
    msg=label + ": stale version must raise VersionConflict",
  )

  // Stale expected_fence -> ConcurrencyConflict(FenceLost) with zero partial update
  let mut saw_fence_lost = false
  try {
    let _ = ctrl.dispatch(
      "UpdateReservationNote",
      @axiom.InteractionContext::new(
        payload=Map([
          ("reservation_id", @axiom.SqlValue::Text(rid)),
          ("expected_version", @axiom.SqlValue::Int(1L)),
          ("expected_fence", @axiom.SqlValue::Int(99L)),
          ("amount", mesh_dec_sql("88.8888")),
          ("operator_id", @axiom.SqlValue::Text("op_zombie")),
          ("settlement_note", @axiom.SqlValue::Text("must_not_apply_fence")),
        ]),
      ),
    )
  } catch {
    @axiom.RuntimeError::ConcurrencyConflict(
      kind=@axiom.ConcurrencyConflictKind::FenceLost,
      ..
    ) => saw_fence_lost = true
    err => raise err
  }
  assert_true(
    saw_fence_lost,
    msg=label + ": mismatched fence must raise FenceLost",
  )

  // State mismatch (`ClaimReservation` expects `pending`, actual is `reserved`) -> StateCasMismatch
  let mut saw_state_mismatch = false
  try {
    let _ = ctrl.dispatch(
      "ClaimReservation",
      @axiom.InteractionContext::new(
        payload=Map([
          ("reservation_id", @axiom.SqlValue::Text(rid)),
          ("expected_version", @axiom.SqlValue::Int(1L)),
          ("expected_fence", @axiom.SqlValue::Int(0L)),
          ("amount", mesh_dec_sql("77.7777")),
          ("operator_id", @axiom.SqlValue::Text("op_dup")),
          ("settlement_note", @axiom.SqlValue::Text("must_not_apply_state")),
        ]),
      ),
    )
  } catch {
    @axiom.RuntimeError::ConcurrencyConflict(
      kind=@axiom.ConcurrencyConflictKind::StateCasMismatch,
      ..
    ) => saw_state_mismatch = true
    err => raise err
  }
  assert_true(
    saw_state_mismatch,
    msg=label + ": wrong source state must raise StateCasMismatch",
  )

  // Verify zero torn row after all 3 failed CAS attempts
  let rsm_untouched = ctrl
    .find_one(
      "CreditReservation",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(rid)),
    )
    .unwrap()
  assert_eq(mesh_sql_text(rsm_untouched.get("status")), "reserved")
  assert_eq(mesh_sql_int(rsm_untouched.get("version")), 1L)
  mesh_assert_dec_eq(rsm_untouched.get("amount"), "12.3456")
  assert_eq(mesh_sql_text(rsm_untouched.get("operator_id")), "op_alice")
  assert_eq(
    mesh_sql_text(rsm_untouched.get("settlement_note")),
    "reserved_atomically",
  )

  // Valid multi-column atomic settlement: reserved -> settled
  let _ = ctrl.dispatch(
    "SettleReservation",
    @axiom.InteractionContext::new(
      payload=Map([
        ("reservation_id", @axiom.SqlValue::Text(rid)),
        ("expected_version", @axiom.SqlValue::Int(1L)),
        ("expected_fence", @axiom.SqlValue::Int(0L)),
        ("amount", mesh_dec_sql("12.3456")),
        ("operator_id", @axiom.SqlValue::Text("op_fin")),
        ("settlement_note", @axiom.SqlValue::Text("settled_ok")),
      ]),
    ),
  )
  let rsm_settled = ctrl
    .find_one(
      "CreditReservation",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(rid)),
    )
    .unwrap()
  assert_eq(mesh_sql_text(rsm_settled.get("status")), "settled")
  assert_eq(mesh_sql_int(rsm_settled.get("version")), 2L)
  assert_eq(mesh_sql_text(rsm_settled.get("operator_id")), "op_fin")
  assert_eq(mesh_sql_text(rsm_settled.get("settlement_note")), "settled_ok")
}

///|
async test "Mesh 6-module archetype Loops 1-2 on SQLite" {
  let sqlite = @axiom.SqliteDriver::open_memory()
  let drv : &@axiom.DatabaseDriver = (sqlite : &@axiom.DatabaseDriver)
  defer @async.protect_from_cancel(async fn() { @axiom.close_driver(drv) })
  run_mesh_loops_1_and_2(drv, "SQLite")
}

///|
async test "Mesh 6-module archetype Loops 1-2 + PG dual-connection subtree lock & RecordStateMachine CAS" {
  let _ : Unit = @axiom.with_isolated_pg_db(
    "mesh_archetype_m031",
    max_connections=8,
    async fn(pg_a) {
      let drv_a : &@axiom.DatabaseDriver = (pg_a : &@axiom.DatabaseDriver)

      // 1. Run full Loops 1-2 parity suite on real PostgreSQL (127.0.0.1:55439)
      run_mesh_loops_1_and_2(drv_a, "PostgreSQL")

      // 2. Open a second independent PostgreSQL connection pool against the same isolated DB
      let pg_b = @axiom.PostgresDriver::open(pg_a.url(), max_connections=8)
      let drv_b : &@axiom.DatabaseDriver = (pg_b : &@axiom.DatabaseDriver)
      defer @async.protect_from_cancel(async fn() { @axiom.close_driver(drv_b) })

      let schema = build_mesh_archetype_schema()
      let clock_a = @axiom.ManualClock::new(initial_ms=1710000100000L)
      let clock_b = @axiom.ManualClock::new(initial_ms=1710000100000L)
      let ctrl_a = wire_mesh_controller(schema, drv_a, clock=clock_a)
      let ctrl_b = wire_mesh_controller(schema, drv_b, clock=clock_b)
      ctrl_a.setup_with_mode(@axiom.SetupMode::Attach)
      ctrl_b.setup_with_mode(@axiom.SetupMode::Attach)

      // 3. Real PG dual-connection dynamic AdmissionLockMode::HierarchyLock FOR UPDATE serialization:
      //    Conn A holds subtree lock on `folder_alpha_root` (covering `node_a_l5`) while:
      //    - Conn B updates sibling `node_root_b` UNBLOCKED
      //    - Conn B attempts `FOR UPDATE` on `node_a_l5` and MUST wait until Conn A commits
      let timeline : Array[String] = []
      let mut tx1_lock_acquired = false
      let mut sibling_done = false
      ctrl_a.register_condition("check_subtree_permission", async fn(cctx) {
        let snap = cctx.snapshot()
        assert_true(snap.is_sealed())
        assert_true(snap.get("DriveNode", "node_a_l5") is Some(_))
        assert_true(snap.get("DriveNode", "node_root_b") is None)
        timeline.push("tx1_locked_subtree")
        tx1_lock_acquired = true
        let mut waited = 0
        while !sibling_done && waited < 2000 {
          @async.sleep(10)
          waited = waited + 10
        }
        @async.sleep(120)
        true
      })
      ctrl_a.register_action("LockDriveSubtree", async fn(wctx, _ictx) {
        let _ = wctx.update_fact(
          "DriveNode",
          @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("node_a_l5")),
          Map([("lock_touches", @axiom.SqlValue::Int(42L))]),
        )
        timeline.push("tx1_updated_before_commit")
      })

      @async.with_task_group(async fn(group) {
        let t1 = group.spawn(async fn() {
          let _ = ctrl_a.dispatch(
            "LockDriveSubtree",
            @axiom.InteractionContext::new(
              payload=Map([
                ("root_folder_id", @axiom.SqlValue::Text("folder_alpha_root")),
                ("target_node_id", @axiom.SqlValue::Text("node_a_l5")),
              ]),
            ),
          )
        })
        let t_sibling = group.spawn(async fn() {
          while !tx1_lock_acquired {
            @async.sleep(5)
          }
          let _ = ctrl_b
            .test_writer(@test_support.TestCap::mint())
            .update_fact(
              "DriveNode",
              @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("node_root_b")),
              Map([("lock_touches", @axiom.SqlValue::Int(77L))]),
            )
          timeline.push("sibling_updated_unblocked")
          sibling_done = true
        })
        let t_contender = group.spawn(async fn() {
          while !tx1_lock_acquired {
            @async.sleep(5)
          }
          let leaf_touches : Int64 = @driver.with_transaction(
            @kernel.Cap::mint(),
            drv_b,
            async fn(tx) {
              let row = ctrl_b
                .storage(@kernel.Cap::mint())
                .find_one_in_tx(
                  tx,
                  "DriveNode",
                  @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("node_a_l5")),
                  lock_mode=Some(@axiom.RowLockMode::ForUpdate),
                )
              timeline.push("tx2_acquired_leaf")
              mesh_sql_int(row.unwrap().get("lock_touches"))
            },
          )
          assert_eq(leaf_touches, 42L)
        })
        t1.wait()
        t_sibling.wait()
        t_contender.wait()
      })

      let idx_lock = timeline
        .search_by(fn(s) { s == "tx1_locked_subtree" })
        .unwrap()
      let idx_sib = timeline
        .search_by(fn(s) { s == "sibling_updated_unblocked" })
        .unwrap()
      let idx_upd = timeline
        .search_by(fn(s) { s == "tx1_updated_before_commit" })
        .unwrap()
      let idx_tx2 = timeline
        .search_by(fn(s) { s == "tx2_acquired_leaf" })
        .unwrap()
      assert_true(idx_lock < idx_sib)
      assert_true(idx_sib < idx_upd)
      assert_true(idx_upd < idx_tx2)

      // 4. Real PG dual-connection RecordStateMachine concurrent CAS contention:
      //    4a. 6 rounds of `pending -> reserved` StateCasMismatch race (strictly 1 winner, 1 loser, 0 torn rows)
      for round = 1; round <= 6; round = round + 1 {
        let r = round
        let rec = ctrl_a
          .test_writer(@test_support.TestCap::mint())
          .create_fact(
            "CreditReservation",
            Map([
              ("workspace_id", @axiom.SqlValue::Text("ws_alpha")),
              (
                "job_ref",
                @axiom.SqlValue::Text("pg_race_state_" + r.to_string()),
              ),
            ]),
          )
        let rid = rec.id().unwrap()
        let winners : Array[String] = []
        let conflict_kinds : Array[@axiom.ConcurrencyConflictKind] = []
        @async.with_task_group(fn(group) {
          group.spawn_bg(async fn() {
            try {
              let _ = ctrl_a.dispatch(
                "ClaimReservation",
                @axiom.InteractionContext::new(
                  payload=Map([
                    ("reservation_id", @axiom.SqlValue::Text(rid)),
                    ("expected_version", @axiom.SqlValue::Int(0L)),
                    ("expected_fence", @axiom.SqlValue::Int(0L)),
                    ("amount", mesh_dec_sql("11.1111")),
                    ("operator_id", @axiom.SqlValue::Text("conn_A")),
                    ("settlement_note", @axiom.SqlValue::Text("won_by_A")),
                  ]),
                ),
              )
              winners.push("conn_A")
            } catch {
              @axiom.RuntimeError::ConcurrencyConflict(kind~, ..) =>
                conflict_kinds.push(kind)
              err => raise err
            }
          })
          group.spawn_bg(async fn() {
            try {
              let _ = ctrl_b.dispatch(
                "ClaimReservation",
                @axiom.InteractionContext::new(
                  payload=Map([
                    ("reservation_id", @axiom.SqlValue::Text(rid)),
                    ("expected_version", @axiom.SqlValue::Int(0L)),
                    ("expected_fence", @axiom.SqlValue::Int(0L)),
                    ("amount", mesh_dec_sql("22.2222")),
                    ("operator_id", @axiom.SqlValue::Text("conn_B")),
                    ("settlement_note", @axiom.SqlValue::Text("won_by_B")),
                  ]),
                ),
              )
              winners.push("conn_B")
            } catch {
              @axiom.RuntimeError::ConcurrencyConflict(kind~, ..) =>
                conflict_kinds.push(kind)
              err => raise err
            }
          })
        })
        assert_eq(
          winners.length(),
          1,
          msg="PG state race expects strictly 1 winner",
        )
        assert_eq(
          conflict_kinds.length(),
          1,
          msg="PG state race expects strictly 1 ConcurrencyConflict",
        )
        assert_eq(
          conflict_kinds[0],
          @axiom.ConcurrencyConflictKind::StateCasMismatch,
        )
        let final_row = ctrl_a
          .find_one(
            "CreditReservation",
            @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(rid)),
          )
          .unwrap()
        assert_eq(mesh_sql_text(final_row.get("status")), "reserved")
        assert_eq(mesh_sql_int(final_row.get("version")), 1L)
        if winners[0] == "conn_A" {
          mesh_assert_dec_eq(final_row.get("amount"), "11.1111")
          assert_eq(mesh_sql_text(final_row.get("operator_id")), "conn_A")
          assert_eq(mesh_sql_text(final_row.get("settlement_note")), "won_by_A")
        } else {
          mesh_assert_dec_eq(final_row.get("amount"), "22.2222")
          assert_eq(mesh_sql_text(final_row.get("operator_id")), "conn_B")
          assert_eq(mesh_sql_text(final_row.get("settlement_note")), "won_by_B")
        }
      }

      //    4b. 6 rounds of `reserved -> reserved` VersionConflict race (strictly 1 winner, 1 VersionConflict, 0 torn rows)
      let ver_rec = ctrl_a
        .test_writer(@test_support.TestCap::mint())
        .create_fact(
          "CreditReservation",
          Map([
            ("workspace_id", @axiom.SqlValue::Text("ws_alpha")),
            ("job_ref", @axiom.SqlValue::Text("pg_race_ver")),
          ]),
        )
      let vrid = ver_rec.id().unwrap()
      let _ = ctrl_a.dispatch(
        "ClaimReservation",
        @axiom.InteractionContext::new(
          payload=Map([
            ("reservation_id", @axiom.SqlValue::Text(vrid)),
            ("expected_version", @axiom.SqlValue::Int(0L)),
            ("expected_fence", @axiom.SqlValue::Int(0L)),
            ("amount", mesh_dec_sql("5.0000")),
            ("operator_id", @axiom.SqlValue::Text("init")),
            ("settlement_note", @axiom.SqlValue::Text("init")),
          ]),
        ),
      )
      for step = 1; step <= 6; step = step + 1 {
        let cur_v : Int64 = step.to_int64()
        let winners : Array[String] = []
        let conflict_kinds : Array[@axiom.ConcurrencyConflictKind] = []
        @async.with_task_group(fn(group) {
          group.spawn_bg(async fn() {
            try {
              let _ = ctrl_a.dispatch(
                "UpdateReservationNote",
                @axiom.InteractionContext::new(
                  payload=Map([
                    ("reservation_id", @axiom.SqlValue::Text(vrid)),
                    ("expected_version", @axiom.SqlValue::Int(cur_v)),
                    ("expected_fence", @axiom.SqlValue::Int(0L)),
                    ("amount", mesh_dec_sql("10.0001")),
                    ("operator_id", @axiom.SqlValue::Text("ver_A")),
                    (
                      "settlement_note",
                      @axiom.SqlValue::Text("note_A_" + step.to_string()),
                    ),
                  ]),
                ),
              )
              winners.push("ver_A")
            } catch {
              @axiom.RuntimeError::ConcurrencyConflict(kind~, ..) =>
                conflict_kinds.push(kind)
              err => raise err
            }
          })
          group.spawn_bg(async fn() {
            try {
              let _ = ctrl_b.dispatch(
                "UpdateReservationNote",
                @axiom.InteractionContext::new(
                  payload=Map([
                    ("reservation_id", @axiom.SqlValue::Text(vrid)),
                    ("expected_version", @axiom.SqlValue::Int(cur_v)),
                    ("expected_fence", @axiom.SqlValue::Int(0L)),
                    ("amount", mesh_dec_sql("20.0002")),
                    ("operator_id", @axiom.SqlValue::Text("ver_B")),
                    (
                      "settlement_note",
                      @axiom.SqlValue::Text("note_B_" + step.to_string()),
                    ),
                  ]),
                ),
              )
              winners.push("ver_B")
            } catch {
              @axiom.RuntimeError::ConcurrencyConflict(kind~, ..) =>
                conflict_kinds.push(kind)
              err => raise err
            }
          })
        })
        assert_eq(
          winners.length(),
          1,
          msg="PG version race expects strictly 1 winner",
        )
        assert_eq(
          conflict_kinds.length(),
          1,
          msg="PG version race expects strictly 1 VersionConflict",
        )
        assert_eq(
          conflict_kinds[0],
          @axiom.ConcurrencyConflictKind::VersionConflict,
        )
        let row = ctrl_a
          .find_one(
            "CreditReservation",
            @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(vrid)),
          )
          .unwrap()
        assert_eq(mesh_sql_int(row.get("version")), cur_v + 1L)
        if winners[0] == "ver_A" {
          mesh_assert_dec_eq(row.get("amount"), "10.0001")
          assert_eq(mesh_sql_text(row.get("operator_id")), "ver_A")
          assert_eq(
            mesh_sql_text(row.get("settlement_note")),
            "note_A_" + step.to_string(),
          )
        } else {
          mesh_assert_dec_eq(row.get("amount"), "20.0002")
          assert_eq(mesh_sql_text(row.get("operator_id")), "ver_B")
          assert_eq(
            mesh_sql_text(row.get("settlement_note")),
            "note_B_" + step.to_string(),
          )
        }
      }
    },
  )
}

///|
/// SQL-counting proxy driver implementing `@axiom.DatabaseDriver` to verify
/// `read_replica_driver` zero-primary routing and auto-upgrade back to primary.
priv struct MeshCountingDriver {
  inner : &@axiom.DatabaseDriver
  mut query_count : Int32
  mut execute_count : Int32
  mut tx_count : Int32
}

///|
fn MeshCountingDriver::wrap(
  inner : &@axiom.DatabaseDriver,
) -> MeshCountingDriver {
  { inner, query_count: 0, execute_count: 0, tx_count: 0, }
}

///|
fn MeshCountingDriver::reset(self : MeshCountingDriver) -> Unit {
  self.query_count = 0
  self.execute_count = 0
  self.tx_count = 0
}

///|
fn MeshCountingDriver::total_ops(self : MeshCountingDriver) -> Int32 {
  self.query_count + self.execute_count + self.tx_count
}

///|
impl @axiom.DatabaseDriver for MeshCountingDriver with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @axiom.DatabaseDriver for MeshCountingDriver with fn capabilities(self) {
  self.inner.capabilities()
}

///|
impl @axiom.DatabaseDriver for MeshCountingDriver with fn query(
  self,
  sql,
  params,
) {
  self.query_count = self.query_count + 1
  self.inner.query(sql, params)
}

///|
impl @axiom.DatabaseDriver for MeshCountingDriver with fn execute(
  self,
  sql,
  params,
) {
  self.execute_count = self.execute_count + 1
  self.inner.execute(sql, params)
}

///|
impl @axiom.DatabaseDriver for MeshCountingDriver with fn begin_transaction(
  self,
  iso,
) {
  self.tx_count = self.tx_count + 1
  self.inner.begin_transaction(iso)
}

///|
impl @axiom.DatabaseDriver for MeshCountingDriver with fn commit(self, tx) {
  self.inner.commit(tx)
}

///|
impl @axiom.DatabaseDriver for MeshCountingDriver with fn rollback(self, tx) {
  self.inner.rollback(tx)
}

///|
impl @axiom.DatabaseDriver for MeshCountingDriver with fn close(self) {
  self.inner.close()
}

///|
impl @axiom.DatabaseDriver for MeshCountingDriver with fn try_acquire_advisory_lock(
  self,
  key,
) {
  self.inner.try_acquire_advisory_lock(key)
}

///|
fn mesh_json_get_str(j : Json, key : String) -> String? {
  match j {
    Json::Object(obj) =>
      match obj.get(key) {
        Some(Json::String(s)) => Some(s)
        _ => None
      }
    _ => None
  }
}

///|
fn mesh_json_get_int(j : Json, key : String) -> Int64? {
  match j {
    Json::Object(obj) =>
      match obj.get(key) {
        Some(Json::Number(n, ..)) => Some(n.to_int64())
        _ => None
      }
    _ => None
  }
}

///|
fn mesh_make_large_string(
  prefix : String,
  total_len : Int32,
  tail : String,
) -> String {
  let buf = StringBuilder()
  buf.write_string(prefix)
  let pattern = "0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ-_"
  let plen = pattern.length()
  let mut remaining = total_len - prefix.length() - tail.length()
  let mut idx = 0
  while remaining > 0 {
    let ch = pattern.code_unit_at(idx % plen).to_int().unsafe_to_char()
    buf.write_char(ch)
    idx = idx + 1
    remaining = remaining - 1
  }
  buf.write_string(tail)
  buf.to_string()
}

///|
fn mesh_canvas_seq_spec() -> @axiom.ScopedSequenceSpec {
  @axiom.ScopedSequenceSpec::new(
    name="mesh_canvas_doc_seq",
    scope=[
      @axiom.ScopedSequenceScopeItem::ScalarScope(
        name="doc_id",
        scalar_type=@axiom.ScalarType::String,
        path="doc_id",
      ),
    ],
    initial_value=1L,
    step=1L,
  )
}

///|
fn mesh_record_contains_secret(
  rec : @axiom.Record,
  secret_key : String,
  secret_token : String,
) -> Bool {
  if rec.fields.contains(secret_key) {
    match rec.fields.get(secret_key) {
      Some(@axiom.SqlValue::Text(s)) if s == @axiom.redacted_secret_placeholder =>
        ()
      _ => return true
    }
  }
  let mut leaked = false
  rec.fields.each(fn(_k, v) {
    match v {
      @axiom.SqlValue::Text(s) => if s.contains(secret_token) { leaked = true }
      _ => ()
    }
  })
  leaked
}

///|
/// Shared four-quadrant test driver for Mesh 6-module Loops 3 & 4 (external process settlement, retention, PII erasure, and migration).
/// Runs identically on SQLite and real PostgreSQL (`127.0.0.1:55439`).
async fn run_mesh_loops_3_and_4(
  base_drv : &@axiom.DatabaseDriver,
  label : String,
) -> Unit raise Error {
  let primary_proxy = MeshCountingDriver::wrap(base_drv)
  let replica_proxy = MeshCountingDriver::wrap(base_drv)
  let primary_drv : &@axiom.DatabaseDriver = (
    primary_proxy : &@axiom.DatabaseDriver)
  let replica_drv : &@axiom.DatabaseDriver = (
    replica_proxy : &@axiom.DatabaseDriver)

  let schema = build_mesh_archetype_schema()
  let clock = @axiom.ManualClock::new(initial_ms=1720000000000L)
  let blob_store = @axiom.InMemoryBlobStore::new()
  let outbox_engine = @axiom.OutboxEngine::new(schema, clock~)
  let trig_engine = @axiom.ScheduledTriggerEngine::new(schema, clock~)
  let ep_engine = @axiom.ExternalProcessEngine::new(schema, clock~)

  let ctrl = wire_mesh_controller(
    schema,
    primary_drv,
    clock~,
    read_replica_driver=Some(replica_drv),
    blob_store=Some(blob_store),
  )
  outbox_engine.attach(ctrl)
  trig_engine.attach(ctrl)
  ep_engine.attach(ctrl)
  ctrl.setup()

  // Seed User, Workspace & CreditBalance
  let _ = ctrl.dispatch(
    "CreateUser",
    @axiom.InteractionContext::new(
      payload=Map([
        ("id", @axiom.SqlValue::Text("usr_lro")),
        ("email", @axiom.SqlValue::Text("lro@mesh.test")),
        ("display_name", @axiom.SqlValue::Text("LRO Owner")),
        ("api_key_hash", @axiom.SqlValue::Text("sk_live_LRO_SECRET_1111")),
        ("role", @axiom.SqlValue::Text("owner")),
      ]),
    ),
  )
  let _ = ctrl.dispatch(
    "CreateWorkspace",
    @axiom.InteractionContext::new(
      payload=Map([
        ("id", @axiom.SqlValue::Text("ws_lro")),
        ("slug", @axiom.SqlValue::Text("lro-studio")),
        ("owner_user_id", @axiom.SqlValue::Text("usr_lro")),
        ("status", @axiom.SqlValue::Text("active")),
      ]),
    ),
  )
  let _ = ctrl.dispatch(
    "CreateCreditBalance",
    @axiom.InteractionContext::new(
      payload=Map([
        ("id", @axiom.SqlValue::Text("bal_lro")),
        ("workspace_id", @axiom.SqlValue::Text("ws_lro")),
        ("available", mesh_dec_sql("100.0000")),
        ("reserved", mesh_dec_sql("0.0000")),
      ]),
    ),
  )

  // ===========================================================================
  // LOOP 3 (External process execution, settlement, and timeout refund):
  //   Declarative `ExternalProcess` + transactional `_Outbox_` + `attempt_fence`
  //   + `StaleAttemptIgnored` + `AlreadySettled` + `drain_due_triggers` timeout refund
  // ===========================================================================
  let ep_worker_secret = "sk_worker_MESH_EP_SECRET_4242"
  let _ = ctrl.dispatch(
    "StartMediaJob",
    @axiom.InteractionContext::new(
      payload=Map([
        ("job_id", @axiom.SqlValue::Text("job_ok")),
        ("workspace_id", @axiom.SqlValue::Text("ws_lro")),
        ("reservation_id", @axiom.SqlValue::Text("res_job_ok")),
        ("prompt", @axiom.SqlValue::Text("render cinematic opening")),
        ("cost_amount", mesh_dec_sql("18.7500")),
        ("worker_secret", @axiom.SqlValue::Text(ep_worker_secret)),
      ]),
    ),
  )

  // Verify same-transaction state transition, fence=1, CreditBalance hold, _Outbox_ & _ScheduledTrigger_
  let job1 = ctrl
    .find_one(
      "MediaJob",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("job_ok")),
    )
    .unwrap()
  assert_eq(
    mesh_sql_text(job1.get("status")),
    "running",
    msg=label + ": StartMediaJob must transition status to running",
  )
  assert_eq(
    mesh_sql_int(job1.get("attempt_fence")),
    1L,
    msg=label + ": ExternalProcessEngine must increment attempt_fence to 1",
  )
  mesh_assert_dec_eq(job1.get("held_credits"), "18.7500")
  let bal1 = ctrl
    .find_one(
      "CreditBalance",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("bal_lro")),
    )
    .unwrap()
  mesh_assert_dec_eq(bal1.get("available"), "81.2500")
  mesh_assert_dec_eq(bal1.get("reserved"), "18.7500")
  let ws_lro_after_hold = ctrl
    .find_one(
      "Workspace",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("ws_lro")),
    )
    .unwrap()
  mesh_assert_dec_eq(
    ws_lro_after_hold.get("ledger_reserved_total"),
    "18.7500",
    msg=label +
      ": StartMediaJob hold must propagate to Workspace.ledger_reserved_total",
  )
  let billing_ob_after_hold = outbox_engine.list_entries(
    base_drv,
    topic=Some("mesh.billing.balance_changed"),
  )
  assert_true(
    billing_ob_after_hold.length() >= 2,
    msg=label +
      ": CreditBalance hold must emit transactional billing outbox entry",
  )

  let ob_entries_1 = outbox_engine.list_entries(
    base_drv,
    topic=Some("mesh.media.generate"),
  )
  assert_eq(
    ob_entries_1.length(),
    1,
    msg=label + ": StartMediaJob must emit 1 _Outbox_ command atomically",
  )
  assert_eq(
    mesh_json_get_str(ob_entries_1[0].payload, "record_id"),
    Some("job_ok"),
  )
  assert_eq(
    mesh_json_get_int(ob_entries_1[0].payload, "attempt_fence"),
    Some(1L),
  )
  let ob1_payload_str = ob_entries_1[0].payload.stringify()
  assert_true(
    ob1_payload_str.contains("render cinematic opening"),
    msg=label + ": _Outbox_ payload must include input_projection prompt",
  )
  assert_false(
    ob1_payload_str.contains(ep_worker_secret),
    msg=label + ": _Outbox_ command payload MUST redact @secret worker_secret",
  )

  let trigs_1 = trig_engine.list_triggers(
    base_drv,
    trigger_kind=Some(@axiom.ScheduledTriggerKind::ExternalProcessTimeout),
    status=Some(@axiom.ScheduledTriggerStatus::Pending),
  )
  assert_eq(
    trigs_1.length(),
    1,
    msg=label + ": StartMediaJob must register 1 pending timeout trigger",
  )
  assert_eq(trigs_1[0].record_id, "job_ok")
  assert_eq(trigs_1[0].generation_fence, 1L)
  assert_eq(trigs_1[0].due_at_ms, 1720000030000L)

  // RetryMediaJob advances attempt_fence 1 -> 2, emits second _Outbox_ command, cancels fence 1 timeout
  let _ = ctrl.dispatch(
    "RetryMediaJob",
    @axiom.InteractionContext::new(
      payload=Map([("job_id", @axiom.SqlValue::Text("job_ok"))]),
    ),
  )
  let job2 = ctrl
    .find_one(
      "MediaJob",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("job_ok")),
    )
    .unwrap()
  assert_eq(mesh_sql_text(job2.get("status")), "running")
  assert_eq(
    mesh_sql_int(job2.get("attempt_fence")),
    2L,
    msg=label + ": RetryMediaJob must advance attempt_fence to 2",
  )
  let pending_trigs_after_retry = trig_engine.list_triggers(
    base_drv,
    trigger_kind=Some(@axiom.ScheduledTriggerKind::ExternalProcessTimeout),
    status=Some(@axiom.ScheduledTriggerStatus::Pending),
  )
  assert_eq(pending_trigs_after_retry.length(), 1)
  assert_eq(pending_trigs_after_retry[0].generation_fence, 2L)

  // Zombie worker callback with stale attempt_fence = 1 -> StaleAttemptIgnored, zero pollution!
  let zombie_res = @axiom.settle_external_process(
    ctrl,
    "mesh_media_generation",
    "job_ok",
    1L,
    @axiom.ExternalProcessOutcome::Completed(
      Map([("output_url", Json::string("https://zombie.mesh.test/corrupt.mp4"))]),
    ),
  )
  match zombie_res {
    @axiom.SettleOutcome::StaleAttemptIgnored(
      expected_fence=1L,
      actual_fence=Some(2L),
      ..
    ) => ()
    other =>
      fail(
        label +
        ": expected StaleAttemptIgnored for zombie fence 1, got " +
        @debug.to_string(other),
      )
  }
  let job_after_zombie = ctrl
    .find_one(
      "MediaJob",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("job_ok")),
    )
    .unwrap()
  assert_eq(mesh_sql_text(job_after_zombie.get("status")), "running")
  assert_eq(mesh_sql_int(job_after_zombie.get("attempt_fence")), 2L)
  assert_eq(job_after_zombie.get("output_url"), Some(@axiom.SqlValue::Null))
  mesh_assert_dec_eq(job_after_zombie.get("held_credits"), "18.7500")
  let bal_after_zombie = ctrl
    .find_one(
      "CreditBalance",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("bal_lro")),
    )
    .unwrap()
  mesh_assert_dec_eq(bal_after_zombie.get("available"), "81.2500")
  mesh_assert_dec_eq(bal_after_zombie.get("reserved"), "18.7500")

  // Claim _Outbox_ batch via atomic lease (second worker sees 0 while leased)
  let claimed_w1 = outbox_engine.claim_outbox_batch(
    base_drv,
    "mesh-worker-1",
    topic=Some("mesh.media.generate"),
    limit=10,
  )
  assert_eq(
    claimed_w1.length(),
    2,
    msg=label +
      ": worker-1 should claim both fence=1 and fence=2 outbox commands",
  )
  let claimed_w2 = outbox_engine.claim_outbox_batch(
    base_drv,
    "mesh-worker-2",
    topic=Some("mesh.media.generate"),
    limit=10,
  )
  assert_eq(
    claimed_w2.length(),
    0,
    msg=label + ": leased outbox entries must not be double-claimed by worker-2",
  )
  for entry in claimed_w1 {
    assert_true(outbox_engine.ack_outbox(base_drv, entry.id, "mesh-worker-1"))
  }

  // Active worker settles attempt_fence = 2 -> Applied + atomic CreditBalance settlement
  let active_res = @axiom.settle_external_process(
    ctrl,
    "mesh_media_generation",
    "job_ok",
    2L,
    @axiom.ExternalProcessOutcome::Completed(
      Map([("output_url", Json::string("https://cdn.mesh.test/final_v2.mp4"))]),
    ),
  )
  match active_res {
    @axiom.SettleOutcome::Applied(attempt_fence=2L, ..) => ()
    other =>
      fail(
        label + ": expected Applied for fence 2, got " + @debug.to_string(other),
      )
  }
  let job_done = ctrl
    .find_one(
      "MediaJob",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("job_ok")),
    )
    .unwrap()
  assert_eq(mesh_sql_text(job_done.get("status")), "completed")
  assert_eq(
    mesh_sql_text(job_done.get("output_url")),
    "https://cdn.mesh.test/final_v2.mp4",
  )
  mesh_assert_dec_eq(job_done.get("charged_credits"), "18.7500")
  mesh_assert_dec_eq(job_done.get("held_credits"), "0.0000")
  mesh_assert_dec_eq(job_done.get("refunded_credits"), "0.0000")
  let bal_settled = ctrl
    .find_one(
      "CreditBalance",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("bal_lro")),
    )
    .unwrap()
  mesh_assert_dec_eq(
    bal_settled.get("available"),
    "81.2500",
    msg=label + ": settled credits stay deducted from available",
  )
  mesh_assert_dec_eq(
    bal_settled.get("reserved"),
    "0.0000",
    msg=label + ": reserved credits cleared atomically on Completed settlement",
  )
  assert_eq(mesh_sql_text(bal_settled.get("last_settled_job_id")), "job_ok")
  // Verify declarative CreditBalance settlement propagated downstream to Workspace & Outbox
  let ws_lro_after_settle = ctrl
    .find_one(
      "Workspace",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("ws_lro")),
    )
    .unwrap()
  mesh_assert_dec_eq(
    ws_lro_after_settle.get("ledger_reserved_total"),
    "0.0000",
    msg=label +
      ": Completed settlement must propagate to Workspace.ledger_reserved_total",
  )
  let billing_ob_after_settle = outbox_engine.list_entries(
    base_drv,
    topic=Some("mesh.billing.balance_changed"),
  )
  assert_true(
    billing_ob_after_settle.length() > billing_ob_after_hold.length(),
    msg=label +
      ": Completed settlement must emit transactional billing outbox entry",
  )

  // Duplicate settlement on same fence 2 -> AlreadySettled, zero double charge!
  let dup_res = @axiom.settle_external_process(
    ctrl,
    "mesh_media_generation",
    "job_ok",
    2L,
    @axiom.ExternalProcessOutcome::Completed(
      Map([("output_url", Json::string("https://cdn.mesh.test/dup.mp4"))]),
    ),
  )
  match dup_res {
    @axiom.SettleOutcome::AlreadySettled(
      attempt_fence=2L,
      settled_as="completed",
      ..
    ) => ()
    other =>
      fail(
        label +
        ": expected AlreadySettled on duplicate fence 2, got " +
        @debug.to_string(other),
      )
  }
  let bal_after_dup = ctrl
    .find_one(
      "CreditBalance",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("bal_lro")),
    )
    .unwrap()
  mesh_assert_dec_eq(bal_after_dup.get("available"), "81.2500")
  mesh_assert_dec_eq(bal_after_dup.get("reserved"), "0.0000")

  // Timeout & automatic refund via ManualClock + drain_due_triggers
  let _ = ctrl.dispatch(
    "StartMediaJob",
    @axiom.InteractionContext::new(
      payload=Map([
        ("job_id", @axiom.SqlValue::Text("job_timeout")),
        ("workspace_id", @axiom.SqlValue::Text("ws_lro")),
        ("reservation_id", @axiom.SqlValue::Text("res_job_timeout")),
        ("prompt", @axiom.SqlValue::Text("render stalled scene")),
        ("cost_amount", mesh_dec_sql("12.5000")),
      ]),
    ),
  )
  let bal_before_timeout = ctrl
    .find_one(
      "CreditBalance",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("bal_lro")),
    )
    .unwrap()
  mesh_assert_dec_eq(bal_before_timeout.get("available"), "68.7500")
  mesh_assert_dec_eq(bal_before_timeout.get("reserved"), "12.5000")

  // Advance ManualClock past timeout_ms (30_000 ms) and drain due triggers
  clock.advance(35000L)
  let drain_outcomes = @axiom.drain_due_triggers(
    ctrl,
    now_ms=Some(@axiom.Clock::now_ms(clock)),
    limit=10,
    lease_owner="mesh-timer-worker",
  )
  let mut fired_timeout = false
  for out in drain_outcomes {
    match out {
      @axiom.DrainTriggerOutcome::Fired(
        record_id="job_timeout",
        generation_fence=1L,
        ..
      ) => fired_timeout = true
      _ => ()
    }
  }
  assert_true(
    fired_timeout,
    msg=label +
      ": drain_due_triggers must fire ExternalProcessTimeout for job_timeout",
  )

  let job_expired = ctrl
    .find_one(
      "MediaJob",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("job_timeout")),
    )
    .unwrap()
  assert_eq(
    mesh_sql_text(job_expired.get("status")),
    "expired",
    msg=label + ": timed out job must transition to expired",
  )
  assert_eq(mesh_sql_text(job_expired.get("error_reason")), "deadline_timeout")
  mesh_assert_dec_eq(job_expired.get("refunded_credits"), "12.5000")
  mesh_assert_dec_eq(job_expired.get("held_credits"), "0.0000")
  mesh_assert_dec_eq(job_expired.get("charged_credits"), "0.0000")

  // Exact Decimal conservation: reserved 12.5000 atomically refunded to available (68.7500 + 12.5000 = 81.2500)
  let bal_refunded = ctrl
    .find_one(
      "CreditBalance",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("bal_lro")),
    )
    .unwrap()
  mesh_assert_dec_eq(
    bal_refunded.get("available"),
    "81.2500",
    msg=label +
      ": timeout must atomically refund reserved Decimal credits to available",
  )
  mesh_assert_dec_eq(
    bal_refunded.get("reserved"),
    "0.0000",
    msg=label + ": reserved credits must return to 0.0000 after timeout refund",
  )
  assert_eq(
    mesh_sql_text(bal_refunded.get("last_settled_job_id")),
    "job_timeout",
  )
  let ws_lro_after_refund = ctrl
    .find_one(
      "Workspace",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("ws_lro")),
    )
    .unwrap()
  mesh_assert_dec_eq(
    ws_lro_after_refund.get("ledger_reserved_total"),
    "0.0000",
    msg=label +
      ": Timeout refund must propagate to Workspace.ledger_reserved_total",
  )
  let billing_ob_after_refund = outbox_engine.list_entries(
    base_drv,
    topic=Some("mesh.billing.balance_changed"),
  )
  assert_true(
    billing_ob_after_refund.length() > billing_ob_after_settle.length(),
    msg=label + ": Timeout refund must emit transactional billing outbox entry",
  )

  // Calling settle_external_process(..., Expired) after drain_due_triggers returns AlreadySettled (zero double-refund)
  let dup_exp = @axiom.settle_external_process(
    ctrl,
    "mesh_media_generation",
    "job_timeout",
    1L,
    @axiom.ExternalProcessOutcome::Expired,
  )
  match dup_exp {
    @axiom.SettleOutcome::AlreadySettled(
      attempt_fence=1L,
      settled_as="expired",
      ..
    ) => ()
    other =>
      fail(
        label +
        ": expected AlreadySettled(expired), got " +
        @debug.to_string(other),
      )
  }
  let bal_after_dup_exp = ctrl
    .find_one(
      "CreditBalance",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("bal_lro")),
    )
    .unwrap()
  mesh_assert_dec_eq(bal_after_dup_exp.get("available"), "81.2500")
  mesh_assert_dec_eq(bal_after_dup_exp.get("reserved"), "0.0000")

  // Acknowledge timeout job's outbox command so later outbox assertions stay clean
  let rem_media_ob = outbox_engine.claim_outbox_batch(
    base_drv,
    "mesh-worker-cleanup",
    topic=Some("mesh.media.generate"),
    limit=20,
  )
  for e in rem_media_ob {
    let _ = outbox_engine.ack_outbox(base_drv, e.id, "mesh-worker-cleanup")
  }

  // ===========================================================================
  // LOOP 4a (Windowed cap retention):
  //   `ExternalBlobRef` offload + `ScopedSequence` `reserve_sequence_range`
  //   + SQL window `EntityRetention::Cap` + `>8KB` hashed `IdempotencySpec`
  // ===========================================================================
  // 4a-1. Small CanvasSnapshot (<= 256 bytes) stays inline
  let small_payload = "inline-canvas-state-v1"
  let _ = ctrl.dispatch(
    "SaveCanvasSnapshot",
    @axiom.InteractionContext::new(
      payload=Map([
        ("id", @axiom.SqlValue::Text("snap_small")),
        ("workspace_id", @axiom.SqlValue::Text("ws_lro")),
        ("doc_id", @axiom.SqlValue::Text("doc_canvas_a")),
        ("payload_blob", @axiom.SqlValue::Text(small_payload)),
      ]),
    ),
  )
  assert_eq(
    blob_store.len(),
    0,
    msg=label + ": payload <= 256 bytes must stay inline without blob offload",
  )

  // 4a-2. Oversized CanvasSnapshot (> 256 bytes) offloads to ExternalBlobStore & hydrates transparently
  let large_payload = mesh_make_large_string("CANVAS_V2:", 1024, ":END_BLOB")
  assert_true(large_payload.length() == 1024)
  let _ = ctrl.dispatch(
    "SaveCanvasSnapshot",
    @axiom.InteractionContext::new(
      payload=Map([
        ("id", @axiom.SqlValue::Text("snap_big_1")),
        ("workspace_id", @axiom.SqlValue::Text("ws_lro")),
        ("doc_id", @axiom.SqlValue::Text("doc_canvas_a")),
        ("payload_blob", @axiom.SqlValue::Text(large_payload)),
      ]),
    ),
  )
  assert_eq(
    blob_store.len(),
    1,
    msg=label + ": oversized payload must offload 1 blob into ExternalBlobStore",
  )
  // Verify raw SQL column stores compact ExternalBlobDescriptor marker, not the 1024-byte body
  let snap_tbl = ctrl
    .storage(@kernel.Cap::mint())
    .table_map(@kernel.Cap::mint())
    .get_entity("CanvasSnapshot")
    .unwrap()
  let blob_col = snap_tbl.column_by_property.get("payload_blob").unwrap()
  let d = base_drv.dialect()
  let raw_blob_rows = base_drv.query(
    "SELECT " +
    d.quote_identifier(blob_col.column_name) +
    " FROM " +
    d.quote_identifier(snap_tbl.table_name) +
    " WHERE " +
    d.quote_identifier("id") +
    " = " +
    d.placeholder(1),
    [@axiom.SqlValue::Text("snap_big_1")],
  )
  assert_eq(raw_blob_rows.length(), 1)
  let raw_blob_cell = mesh_sql_text(raw_blob_rows[0].get(blob_col.column_name))
  assert_true(
    raw_blob_cell.contains(@axiom.external_blob_ref_marker_key),
    msg=label + ": raw DB column must hold ExternalBlobDescriptor marker",
  )
  assert_false(
    raw_blob_cell.contains("CANVAS_V2:"),
    msg=label + ": raw DB column must not inline oversized payload body",
  )
  // Read-back returns canonical ExternalBlobDescriptor and resolves exact 1024-byte payload via ExternalBlobStore
  let snap_row = ctrl
    .find_one(
      "CanvasSnapshot",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("snap_big_1")),
    )
    .unwrap()
  let desc = @axiom.ExternalBlobDescriptor::parse(
    mesh_sql_text(snap_row.get("payload_blob")),
  ).unwrap()
  assert_eq(desc.byte_length, 1024)
  assert_eq(desc.sha256, @axiom.sha256_hex(large_payload))
  let loaded_bytes = @axiom.ExternalBlobStore::get(blob_store, desc.uri).unwrap()
  assert_eq(
    @axiom.utf8_decode_bytes(loaded_bytes),
    Some(large_payload),
    msg=label +
      ": ExternalBlobStore::get must dereference exact offloaded payload",
  )
  // Content-addressed deduplication: identical oversized payload reuses same blob
  let _ = ctrl.dispatch(
    "SaveCanvasSnapshot",
    @axiom.InteractionContext::new(
      payload=Map([
        ("id", @axiom.SqlValue::Text("snap_big_2")),
        ("workspace_id", @axiom.SqlValue::Text("ws_lro")),
        ("doc_id", @axiom.SqlValue::Text("doc_canvas_a")),
        ("payload_blob", @axiom.SqlValue::Text(large_payload)),
      ]),
    ),
  )
  assert_eq(
    blob_store.len(),
    1,
    msg=label + ": identical oversized payload must deduplicate by SHA-256",
  )

  // 4a-3. ScopedSequence automatic increment + explicit `reserve_sequence_range` + SQL window `EntityRetention::Cap`
  for i = 1; i <= 2; i = i + 1 {
    let _ = ctrl.dispatch(
      "AppendCanvasOp",
      @axiom.InteractionContext::new(
        payload=Map([
          ("id", @axiom.SqlValue::Text("op_a_" + i.to_string())),
          ("workspace_id", @axiom.SqlValue::Text("ws_lro")),
          ("doc_id", @axiom.SqlValue::Text("doc_canvas_a")),
          ("op_hash", @axiom.SqlValue::Text("hash_a_" + i.to_string())),
          ("idempotency_key", @axiom.SqlValue::Text("ik_a_" + i.to_string())),
        ]),
      ),
    )
  }
  let op_a2 = ctrl
    .find_one(
      "CanvasOpReceipt",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("op_a_2")),
    )
    .unwrap()
  assert_eq(mesh_sql_int(op_a2.get("op_seq")), 2L)

  let seq_spec = mesh_canvas_seq_spec()
  let scope_key_a = @axiom.encode_scoped_sequence_key(
    seq_spec,
    Map([("doc_id", @axiom.SqlValue::Text("doc_canvas_a"))]),
  )
  let reserved_rng = @axiom.reserve_sequence_range(
    ctrl, seq_spec, scope_key_a, 5,
  )
  assert_eq(reserved_rng.start, 3L)
  assert_eq(reserved_rng.end, 7L)
  assert_eq(reserved_rng.values(), [3L, 4L, 5L, 6L, 7L])

  // Subsequent AppendCanvasOp on doc_canvas_a MUST continue at 8, 9, 10, 11 (zero overlap!)
  for i = 3; i <= 6; i = i + 1 {
    let _ = ctrl.dispatch(
      "AppendCanvasOp",
      @axiom.InteractionContext::new(
        payload=Map([
          ("id", @axiom.SqlValue::Text("op_a_" + i.to_string())),
          ("workspace_id", @axiom.SqlValue::Text("ws_lro")),
          ("doc_id", @axiom.SqlValue::Text("doc_canvas_a")),
          ("op_hash", @axiom.SqlValue::Text("hash_a_" + i.to_string())),
          ("idempotency_key", @axiom.SqlValue::Text("ik_a_" + i.to_string())),
        ]),
      ),
    )
  }
  let op_a3 = ctrl
    .find_one(
      "CanvasOpReceipt",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("op_a_3")),
    )
    .unwrap()
  assert_eq(
    mesh_sql_int(op_a3.get("op_seq")),
    8L,
    msg=label + ": next op_seq after reserve_sequence_range(3..7) must be 8",
  )

  // Independent scope doc_canvas_b starts at 1..4
  for i = 1; i <= 4; i = i + 1 {
    let _ = ctrl.dispatch(
      "AppendCanvasOp",
      @axiom.InteractionContext::new(
        payload=Map([
          ("id", @axiom.SqlValue::Text("op_b_" + i.to_string())),
          ("workspace_id", @axiom.SqlValue::Text("ws_lro")),
          ("doc_id", @axiom.SqlValue::Text("doc_canvas_b")),
          ("op_hash", @axiom.SqlValue::Text("hash_b_" + i.to_string())),
          ("idempotency_key", @axiom.SqlValue::Text("ik_b_" + i.to_string())),
        ]),
      ),
    )
  }

  // SQL window EntityRetention::Cap(partition_by=["doc_id"], retain_latest=3, order_by=["op_seq"])
  let ret_report = ctrl.maintain_entity_retention(
    entity_names=Some(["CanvasOpReceipt"]),
  )
  assert_eq(
    ret_report.removed,
    4,
    msg=label + ": Cap(retain_latest=3) must prune 3 from doc_a + 1 from doc_b",
  )
  let doc_a_left = ctrl.find_records(
    "CanvasOpReceipt",
    match_exp=@axiom.MatchExp::Eq(
      "doc_id",
      @axiom.SqlValue::Text("doc_canvas_a"),
    ),
    modifier=Some(
      @axiom.Modifier::new(order_by=[@axiom.OrderBy::asc("op_seq")]),
    ),
  )
  assert_eq(doc_a_left.length(), 3)
  assert_eq(
    doc_a_left.map(fn(r) { mesh_sql_int(r.get("op_seq")) }),
    [9L, 10L, 11L],
    msg=label +
      ": doc_canvas_a must retain strictly latest 3 op_seq [9, 10, 11]",
  )
  let doc_b_left = ctrl.find_records(
    "CanvasOpReceipt",
    match_exp=@axiom.MatchExp::Eq(
      "doc_id",
      @axiom.SqlValue::Text("doc_canvas_b"),
    ),
    modifier=Some(
      @axiom.Modifier::new(order_by=[@axiom.OrderBy::asc("op_seq")]),
    ),
  )
  assert_eq(doc_b_left.length(), 3)
  assert_eq(
    doc_b_left.map(fn(r) { mesh_sql_int(r.get("op_seq")) }),
    [2L, 3L, 4L],
    msg=label + ": doc_canvas_b must retain strictly latest 3 op_seq [2, 3, 4]",
  )

  // 4a-4. >8KB hashed IdempotencySpec (9000 bytes): exact replay + full-hash tail sensitivity
  let long_key_1 = mesh_make_large_string("IDEM_9KB_", 9000, "_A")
  let long_key_2 = mesh_make_large_string("IDEM_9KB_", 9000, "_B")
  assert_true(long_key_1.length() > 8192)
  assert_true(long_key_2.length() > 8192)
  let r_idem_1 = ctrl.dispatch(
    "AppendCanvasOp",
    @axiom.InteractionContext::new(
      payload=Map([
        ("id", @axiom.SqlValue::Text("op_idem_1")),
        ("workspace_id", @axiom.SqlValue::Text("ws_lro")),
        ("doc_id", @axiom.SqlValue::Text("doc_canvas_a")),
        ("op_hash", @axiom.SqlValue::Text("hash_idem_1")),
        ("idempotency_key", @axiom.SqlValue::Text(long_key_1)),
      ]),
    ),
  )
  assert_eq(r_idem_1.outcome, Some(@axiom.DispatchOutcome::Applied))
  let count_after_idem_1 = ctrl.count(
    "CanvasOpReceipt",
    match_exp=@axiom.MatchExp::Eq(
      "doc_id",
      @axiom.SqlValue::Text("doc_canvas_a"),
    ),
  )
  assert_eq(count_after_idem_1, 4L)

  // Replay identical >8KB key -> Replayed, zero new row
  let r_idem_replay = ctrl.dispatch(
    "AppendCanvasOp",
    @axiom.InteractionContext::new(
      payload=Map([
        ("id", @axiom.SqlValue::Text("op_idem_dup_ignored")),
        ("workspace_id", @axiom.SqlValue::Text("ws_lro")),
        ("doc_id", @axiom.SqlValue::Text("doc_canvas_a")),
        ("op_hash", @axiom.SqlValue::Text("hash_idem_1")),
        ("idempotency_key", @axiom.SqlValue::Text(long_key_1)),
      ]),
    ),
  )
  assert_eq(r_idem_replay.outcome, Some(@axiom.DispatchOutcome::Replayed))
  assert_eq(
    ctrl.count(
      "CanvasOpReceipt",
      match_exp=@axiom.MatchExp::Eq(
        "doc_id",
        @axiom.SqlValue::Text("doc_canvas_a"),
      ),
    ),
    4L,
  )

  // Distinct tail byte after 8998 identical prefix bytes -> Applied (full SHA-256 hash)
  let r_idem_2 = ctrl.dispatch(
    "AppendCanvasOp",
    @axiom.InteractionContext::new(
      payload=Map([
        ("id", @axiom.SqlValue::Text("op_idem_2")),
        ("workspace_id", @axiom.SqlValue::Text("ws_lro")),
        ("doc_id", @axiom.SqlValue::Text("doc_canvas_a")),
        ("op_hash", @axiom.SqlValue::Text("hash_idem_2")),
        ("idempotency_key", @axiom.SqlValue::Text(long_key_2)),
      ]),
    ),
  )
  assert_eq(r_idem_2.outcome, Some(@axiom.DispatchOutcome::Applied))
  assert_eq(
    ctrl.count(
      "CanvasOpReceipt",
      match_exp=@axiom.MatchExp::Eq(
        "doc_id",
        @axiom.SqlValue::Text("doc_canvas_a"),
      ),
    ),
    5L,
  )

  // ===========================================================================
  // LOOP 4c (Subject PII erasure):
  //   `@secret` redaction across `DispatchResult` / `_InteractionEvent_` / `_Outbox_`
  //   + `erase_subject("User", uid, Erase)` cross-table & Scheduler cascade
  // ===========================================================================
  let victim_secret = "sk_live_VICTIM_TOP_SECRET_9988"
  let survivor_secret = "sk_live_SURVIVOR_TOP_SECRET_7766"
  let victim_create_res = ctrl.dispatch(
    "CreateUser",
    @axiom.InteractionContext::new(
      user_id=Some("usr_pii_victim"),
      payload=Map([
        ("id", @axiom.SqlValue::Text("usr_pii_victim")),
        ("email", @axiom.SqlValue::Text("victim@mesh.test")),
        ("display_name", @axiom.SqlValue::Text("Victim User")),
        ("api_key_hash", @axiom.SqlValue::Text(victim_secret)),
        ("role", @axiom.SqlValue::Text("editor")),
      ]),
    ),
  )
  // Prefix-overlapping subject `usr_pii_victim_2` MUST survive erasure untouched!
  let _ = ctrl.dispatch(
    "CreateUser",
    @axiom.InteractionContext::new(
      user_id=Some("usr_pii_victim_2"),
      payload=Map([
        ("id", @axiom.SqlValue::Text("usr_pii_victim_2")),
        ("email", @axiom.SqlValue::Text("survivor@mesh.test")),
        ("display_name", @axiom.SqlValue::Text("Survivor User")),
        ("api_key_hash", @axiom.SqlValue::Text(survivor_secret)),
        ("role", @axiom.SqlValue::Text("editor")),
      ]),
    ),
  )

  // 1. Assert @secret 100% redacted from DispatchResult.mutations
  assert_true(victim_create_res.mutations.length() > 0)
  for ev in victim_create_res.mutations {
    match ev.record {
      Some(r) =>
        assert_false(
          mesh_record_contains_secret(r, "api_key_hash", victim_secret),
          msg=label +
            ": DispatchResult.mutations MUST NOT leak @secret api_key_hash",
        )
      None => ()
    }
  }
  // 2. Assert @secret 100% redacted from _InteractionEvent_.payload_json
  let victim_ev = ctrl
    .find_one(
      @axiom.interaction_event_entity_name,
      @axiom.MatchExp::Eq(
        "id",
        @axiom.SqlValue::Text(victim_create_res.event_id),
      ),
    )
    .unwrap()
  let victim_ev_json = mesh_sql_text(victim_ev.get("payload_json"))
  assert_false(
    victim_ev_json.contains(victim_secret),
    msg=label + ": _InteractionEvent_.payload_json MUST NOT leak @secret",
  )
  // 3. Assert @secret 100% redacted from _Outbox_ `mesh.users.audit`
  let user_ob_before = outbox_engine.list_entries(
    base_drv,
    topic=Some("mesh.users.audit"),
  )
  assert_true(user_ob_before.length() >= 2)
  for ob in user_ob_before {
    let raw = ob.payload.stringify()
    assert_false(
      raw.contains(victim_secret) || raw.contains(survivor_secret),
      msg=label + ": _Outbox_ snapshot MUST NOT leak @secret api_key_hash",
    )
  }

  // Seed workspace + DriveNodes owned by victim & survivor + idempotent dispatch by victim
  let _ = ctrl.dispatch(
    "CreateWorkspace",
    @axiom.InteractionContext::new(
      payload=Map([
        ("id", @axiom.SqlValue::Text("ws_pii")),
        ("slug", @axiom.SqlValue::Text("pii-studio")),
        ("owner_user_id", @axiom.SqlValue::Text("usr_pii_victim_2")),
        ("status", @axiom.SqlValue::Text("active")),
      ]),
    ),
  )
  let _ = ctrl.dispatch(
    "CreateDriveNode",
    @axiom.InteractionContext::new(
      user_id=Some("usr_pii_victim"),
      payload=Map([
        ("id", @axiom.SqlValue::Text("dn_victim")),
        ("workspace_id", @axiom.SqlValue::Text("ws_pii")),
        ("owner_user_id", @axiom.SqlValue::Text("usr_pii_victim")),
        ("name", @axiom.SqlValue::Text("victim_footage.mov")),
        ("node_kind", @axiom.SqlValue::Text("file")),
        ("size_bytes", @axiom.SqlValue::Int(500L)),
        ("updated_at", @axiom.SqlValue::Int(99000L)),
      ]),
    ),
  )
  let _ = ctrl.dispatch(
    "CreateDriveNode",
    @axiom.InteractionContext::new(
      user_id=Some("usr_pii_victim_2"),
      payload=Map([
        ("id", @axiom.SqlValue::Text("dn_survivor")),
        ("workspace_id", @axiom.SqlValue::Text("ws_pii")),
        ("owner_user_id", @axiom.SqlValue::Text("usr_pii_victim_2")),
        ("name", @axiom.SqlValue::Text("survivor_footage.mov")),
        ("node_kind", @axiom.SqlValue::Text("file")),
        ("size_bytes", @axiom.SqlValue::Int(700L)),
        ("updated_at", @axiom.SqlValue::Int(50000L)),
      ]),
    ),
  )
  let _ = ctrl.dispatch(
    "AppendCanvasOp",
    @axiom.InteractionContext::new(
      user_id=Some("usr_pii_victim"),
      payload=Map([
        ("id", @axiom.SqlValue::Text("op_victim_idem")),
        ("workspace_id", @axiom.SqlValue::Text("ws_pii")),
        ("doc_id", @axiom.SqlValue::Text("doc_pii")),
        ("op_hash", @axiom.SqlValue::Text("hash_victim")),
        ("idempotency_key", @axiom.SqlValue::Text("ik_victim_usr_pii_victim")),
      ]),
    ),
  )

  let ws_pii_before = ctrl
    .find_one(
      "Workspace",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("ws_pii")),
    )
    .unwrap()
  assert_eq(mesh_sql_int(ws_pii_before.get("used_bytes")), 1200L)
  assert_eq(mesh_sql_int(ws_pii_before.get("last_active_at")), 99000L)

  // Execute cross-table + framework-table + Outbox PII erasure for `usr_pii_victim`
  let erase_rep = ctrl.erase_subject(
    "User",
    "usr_pii_victim",
    @axiom.PiiErasureMode::Erase,
  )
  assert_true(
    erase_rep.fact_rows_erased >= 2,
    msg=label + ": erase_subject must erase User + DriveNode fact rows",
  )
  assert_true(
    erase_rep.derived_mutations_propagated >= 1,
    msg=label + ": erase_subject must propagate downstream Scheduler updates",
  )
  assert_true(
    erase_rep.interaction_events_erased >= 1,
    msg=label + ": erase_subject must erase _InteractionEvent_ rows",
  )
  assert_true(
    erase_rep.idempotency_rows_erased >= 1,
    msg=label + ": erase_subject must erase _DispatchIdempotency_ rows",
  )
  assert_true(
    erase_rep.hook_rows_erased >= 1,
    msg=label + ": erase_subject must invoke OutboxEngine PiiErasureHook",
  )

  // Verify victim completely erased across User, DriveNode, _Outbox_, and Scheduler refreshed ws_pii!
  assert_true(
    ctrl.find_one(
      "User",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("usr_pii_victim")),
    )
    is None,
  )
  assert_true(
    ctrl.find_one(
      "DriveNode",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("dn_victim")),
    )
    is None,
  )
  let ws_pii_after = ctrl
    .find_one(
      "Workspace",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("ws_pii")),
    )
    .unwrap()
  assert_eq(
    mesh_sql_int(ws_pii_after.get("used_bytes")),
    700L,
    msg=label +
      ": Scheduler must decrement ws_pii.used_bytes from 1200 to 700 on erase_subject",
  )
  assert_eq(
    mesh_sql_int(ws_pii_after.get("last_active_at")),
    50000L,
    msg=label +
      ": Scheduler must fall back ws_pii.last_active_at from 99000 to 50000 on erase_subject",
  )
  let all_ob_after_erase = outbox_engine.list_entries(base_drv)
  for ob in all_ob_after_erase {
    let raw = ob.payload.stringify()
    assert_false(
      raw.contains("victim@mesh.test") || raw.contains("Victim User"),
      msg=label + ": _Outbox_ must not retain erased subject PII",
    )
  }

  // Verify prefix-overlapping `usr_pii_victim_2` survived 100% intact!
  let survivor_u = ctrl
    .find_one(
      "User",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("usr_pii_victim_2")),
    )
    .unwrap()
  assert_eq(mesh_sql_text(survivor_u.get("email")), "survivor@mesh.test")
  assert_true(
    ctrl.find_one(
      "DriveNode",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("dn_survivor")),
    )
    is Some(_),
  )

  // ===========================================================================
  // LOOP 4b (Outbox delivery and SKIP LOCKED):
  //   `Auto` `GetProject` zero-`_InteractionEvent_` `ReadOnlyQuery` on `read_replica_driver`
  //   + automatic upgrade to `TransactionalWrite` after adding external `ComputationBinding`
  // ===========================================================================
  let _ = ctrl.dispatch(
    "CreateProject",
    @axiom.InteractionContext::new(
      payload=Map([
        ("id", @axiom.SqlValue::Text("proj_rep_1")),
        ("workspace_id", @axiom.SqlValue::Text("ws_lro")),
        ("owner_user_id", @axiom.SqlValue::Text("usr_lro")),
        ("title", @axiom.SqlValue::Text("Replica Cinema Cut")),
      ]),
    ),
  )
  let get_plan_before = schema.plan.find_interaction_plan("GetProject").unwrap()
  assert_eq(get_plan_before.execution_mode, @axiom.ExecutionMode::ReadOnlyQuery)
  assert_false(get_plan_before.persist_interaction_event)
  assert_true(get_plan_before.route_to_read_replica)

  let ev_cnt_before_get = ctrl.count(@axiom.interaction_event_entity_name)
  primary_proxy.reset()
  replica_proxy.reset()
  let get_ro_res = ctrl.dispatch(
    "GetProject",
    @axiom.InteractionContext::new(
      payload=Map([("project_id", @axiom.SqlValue::Text("proj_rep_1"))]),
    ),
    options=@axiom.DispatchOptions::new(
      query=Some(
        @axiom.GetQueryOptions::new(
          match_exp=Some(
            @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("proj_rep_1")),
          ),
        ),
      ),
    ),
  )
  assert_true(
    get_ro_res.read_only,
    msg=label + ": unsubscribed Auto GetProject must execute as ReadOnlyQuery",
  )
  assert_eq(get_ro_res.data.length(), 1)
  assert_eq(
    mesh_sql_text(get_ro_res.data[0].get("title")),
    "Replica Cinema Cut",
  )
  assert_eq(
    primary_proxy.total_ops(),
    0,
    msg=label + ": ReadConsistency::Replica GetProject must hit primary 0 times",
  )
  assert_true(
    replica_proxy.query_count >= 1,
    msg=label + ": GetProject must route queries to read_replica_driver",
  )
  assert_eq(
    replica_proxy.tx_count,
    0,
    msg=label + ": ReadOnlyQuery on replica must open 0 transactions",
  )
  assert_eq(
    ctrl.count(@axiom.interaction_event_entity_name),
    ev_cnt_before_get,
    msg=label +
      ": unsubscribed Auto GetProject must write 0 _InteractionEvent_ rows",
  )

  // Add external ComputationBinding counting GetProject visits -> auto-upgrades to TransactionalWrite!
  let upgraded_schema = build_mesh_archetype_schema(
    with_view_count_binding=true,
  )
  let get_plan_after = upgraded_schema.plan
    .find_interaction_plan("GetProject")
    .unwrap()
  assert_eq(
    get_plan_after.execution_mode,
    @axiom.ExecutionMode::TransactionalWrite,
    msg=label +
      ": adding ComputationBinding on GetProject must auto-upgrade execution_mode to TransactionalWrite",
  )
  assert_true(get_plan_after.persist_interaction_event)
  assert_false(get_plan_after.route_to_read_replica)

  let upgraded_ctrl = wire_mesh_controller(
    upgraded_schema,
    primary_drv,
    clock~,
    read_replica_driver=Some(replica_drv),
    blob_store=Some(blob_store),
  )
  upgraded_ctrl.setup_with_mode(@axiom.SetupMode::Attach)

  let ev_cnt_before_upg = upgraded_ctrl.count(
    @axiom.interaction_event_entity_name,
  )
  primary_proxy.reset()
  replica_proxy.reset()
  for _v = 0; _v < 2; _v = _v + 1 {
    let get_wr_res = upgraded_ctrl.dispatch(
      "GetProject",
      @axiom.InteractionContext::new(
        payload=Map([("project_id", @axiom.SqlValue::Text("proj_rep_1"))]),
      ),
      options=@axiom.DispatchOptions::new(
        query=Some(
          @axiom.GetQueryOptions::new(
            match_exp=Some(
              @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("proj_rep_1")),
            ),
          ),
        ),
      ),
    )
    assert_false(
      get_wr_res.read_only,
      msg=label + ": upgraded GetProject must run in TransactionalWrite mode",
    )
    assert_eq(get_wr_res.data.length(), 1)
  }
  assert_eq(
    replica_proxy.total_ops(),
    0,
    msg=label + ": upgraded GetProject must NOT route to read_replica_driver",
  )
  assert_true(primary_proxy.tx_count >= 2)
  assert_eq(
    upgraded_ctrl.count(@axiom.interaction_event_entity_name),
    ev_cnt_before_upg + 2L,
    msg=label + ": upgraded GetProject must persist 2 _InteractionEvent_ rows",
  )
  let proj_after_views = upgraded_ctrl
    .find_one(
      "Project",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("proj_rep_1")),
    )
    .unwrap()
  assert_eq(
    mesh_sql_int(proj_after_views.get("view_count")),
    2L,
    msg=label +
      ": Project.view_count must incrementally reach 2 after 2 GetProject calls",
  )
}

///|
/// Shared four-quadrant test driver for Mesh V1 -> V2 Online Modular Migration (v1 to v2 schema evolution):
/// - New cross-module external ComputationBindings (`KeyEquiJoin Count` + `Custom` DataBased)
/// - Pass 5 automatic `inferred_indexes` synthesis & physical DB catalog creation
/// - Audited `Fact -> Derived` `ComputationTakeover` (`TakeoverWithBackfill`)
/// - Small `batch_size = Some(3)` Keyset cursor batching & post-migration live incremental updates.
async fn run_mesh_v1_to_v2_migration(
  drv : &@axiom.DatabaseDriver,
  label : String,
) -> Unit raise Error {
  let clock = @axiom.ManualClock::new(initial_ms=1730000000000L)
  let engine = @axiom.MigrationEngine::new()

  // V1: 6-module Mesh schema where Project.clip_count is a plain nullable fact column
  let s_v1 = build_mesh_archetype_schema(with_v2_migration_bindings=false)
  let v1_has_clip_pid_idx = s_v1.plan.inferred_indexes
    .iter()
    .any(fn(idx) {
      idx.owner_record == "TimelineClip" && idx.index.columns == ["project_id"]
    })
  assert_false(
    v1_has_clip_pid_idx,
    msg=label +
      ": V1 must not yet have Pass 5 inferred index on TimelineClip(project_id)",
  )

  let ctrl_v1 = wire_mesh_controller(s_v1, drv, clock~)
  let install_out = engine.setup(
    ctrl_v1,
    options=@axiom.SetupMigrationOptions::install(),
  )
  assert_true(install_out.installed)

  // Seed 9 Projects with STALE fact `clip_count = 777` + real TimelineClip rows (i % 4 clips each)
  let _ = ctrl_v1.dispatch(
    "CreateUser",
    @axiom.InteractionContext::new(
      payload=Map([
        ("id", @axiom.SqlValue::Text("usr_mig")),
        ("email", @axiom.SqlValue::Text("mig@mesh.test")),
        ("display_name", @axiom.SqlValue::Text("Mig User")),
        ("api_key_hash", @axiom.SqlValue::Text("sk_mig_secret")),
        ("role", @axiom.SqlValue::Text("owner")),
      ]),
    ),
  )
  let _ = ctrl_v1.dispatch(
    "CreateWorkspace",
    @axiom.InteractionContext::new(
      payload=Map([
        ("id", @axiom.SqlValue::Text("ws_mig")),
        ("slug", @axiom.SqlValue::Text("mig-studio")),
        ("owner_user_id", @axiom.SqlValue::Text("usr_mig")),
        ("status", @axiom.SqlValue::Text("active")),
      ]),
    ),
  )
  let _ = ctrl_v1.dispatch(
    "CreateDriveNode",
    @axiom.InteractionContext::new(
      payload=Map([
        ("id", @axiom.SqlValue::Text("dn_mig")),
        ("workspace_id", @axiom.SqlValue::Text("ws_mig")),
        ("name", @axiom.SqlValue::Text("mig_asset.mp4")),
        ("node_kind", @axiom.SqlValue::Text("file")),
        ("size_bytes", @axiom.SqlValue::Int(100L)),
        ("updated_at", @axiom.SqlValue::Int(1000L)),
      ]),
    ),
  )
  for i = 0; i < 9; i = i + 1 {
    let pid = "proj_mig_" + i.to_string()
    let _ = ctrl_v1.dispatch(
      "CreateProject",
      @axiom.InteractionContext::new(
        payload=Map([
          ("id", @axiom.SqlValue::Text(pid)),
          ("workspace_id", @axiom.SqlValue::Text("ws_mig")),
          ("owner_user_id", @axiom.SqlValue::Text("usr_mig")),
          ("title", @axiom.SqlValue::Text("Project " + i.to_string())),
          ("clip_count", @axiom.SqlValue::Int(777L)),
        ]),
      ),
    )
    let n_clips = i % 4
    for c = 0; c < n_clips; c = c + 1 {
      let _ = ctrl_v1.dispatch(
        "AddTimelineClip",
        @axiom.InteractionContext::new(
          payload=Map([
            (
              "id",
              @axiom.SqlValue::Text(
                "clip_mig_" + i.to_string() + "_" + c.to_string(),
              ),
            ),
            ("project_id", @axiom.SqlValue::Text(pid)),
            ("drive_node_id", @axiom.SqlValue::Text("dn_mig")),
            ("clip_label", @axiom.SqlValue::Text("c_" + c.to_string())),
            ("in_ms", @axiom.SqlValue::Int(0L)),
            ("out_ms", @axiom.SqlValue::Int(1000L)),
          ]),
        ),
      )
    }
  }

  // V2: Add external KeyEquiJoin Count takeover on Project.clip_count + Custom DataBased Project.clip_summary
  let s_v2 = build_mesh_archetype_schema(with_v2_migration_bindings=true)
  let v2_has_clip_pid_idx = s_v2.plan.inferred_indexes
    .iter()
    .any(fn(idx) {
      idx.owner_record == "TimelineClip" && idx.index.columns == ["project_id"]
    })
  assert_true(
    v2_has_clip_pid_idx,
    msg=label +
      ": V2 Pass 5 must synthesize inferred_indexes entry on TimelineClip(project_id)",
  )

  let ctrl_v2 = wire_mesh_controller(s_v2, drv, clock~)
  let diff = engine.generate_migration_diff(ctrl_v2)
  assert_eq(
    diff.safety.blocking_changes,
    [],
    msg=label + ": V1->V2 migration must have 0 blocking changes",
  )
  assert_eq(
    diff.summary.computation_takeovers.length(),
    1,
    msg=label +
      ": V1->V2 diff must detect Project.clip_count ComputationTakeover",
  )

  // Approve decisions explicitly choosing `TakeoverWithBackfill`
  let decisions : Array[@axiom.MigrationDecision] = []
  for req in diff.required_decisions {
    match req {
      @axiom.MigrationDecisionRequirement::Computation(
        id~,
        data_context~,
        recommended_decision~,
        ..
      ) =>
        decisions.push(
          @axiom.MigrationDecision::Computation(
            id~,
            data_context~,
            decision=recommended_decision,
            reason="approve V2 external computation binding",
          ),
        )
      @axiom.MigrationDecisionRequirement::ComputationTakeover(
        data_context~,
        computation_id~,
        target_type~,
        expected_existing_count~,
        expected_host_count~,
        destructive_scope_ref~,
        ..
      ) =>
        decisions.push(
          @axiom.MigrationDecision::ComputationTakeover(
            data_context~,
            computation_id~,
            target_type~,
            old_data_strategy=@axiom.TakeoverStrategy::TakeoverWithBackfill.as_str(),
            expected_existing_count~,
            expected_host_count~,
            destructive_scope_ref~,
            reason="takeover Project.clip_count via TakeoverWithBackfill",
          ),
        )
      _ => ()
    }
  }
  let approved = @axiom.approve_migration_diff(diff, decisions)

  // Execute V1->V2 online modular migration with small Keyset `batch_size = Some(3)`
  let plan = engine.migrate(
    ctrl_v2,
    options=@axiom.MigrationOptions::new(
      approved_diff=Some(approved),
      batch_size=Some(3),
    ),
  )
  assert_true(
    plan.execution_stats.set_based_sql_backfills >= 1,
    msg=label +
      ": Project.clip_count takeover must execute set-based SQL backfill",
  )
  assert_true(
    plan.execution_stats.keyset_batches_executed >= 3,
    msg=label +
      ": 9 Projects with batch_size=3 must execute >= 3 Keyset batches",
  )
  assert_true(
    plan.execution_stats.max_batch_rows_read <= 3,
    msg=label + ": Keyset batch reader must never exceed batch_size=3",
  )
  assert_true(
    plan.execution_stats.used_batched_short_tx,
    msg=label + ": migration must use batched short transactions",
  )

  // Verify all 9 Projects backfilled accurately (stale 777 overwritten!)
  for i = 0; i < 9; i = i + 1 {
    let pid = "proj_mig_" + i.to_string()
    let expected_cnt = (i % 4).to_int64()
    let p_row = ctrl_v2
      .find_one(
        "Project",
        @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(pid)),
      )
      .unwrap()
    assert_eq(
      mesh_sql_int(p_row.get("clip_count")),
      expected_cnt,
      msg=label +
        ": Project.clip_count must be accurately backfilled for " +
        pid,
    )
    assert_eq(
      mesh_sql_text(p_row.get("clip_summary")),
      "clips:" + expected_cnt.to_string(),
      msg=label + ": Project.clip_summary must be Keyset-batched for " + pid,
    )
  }

  // Verify Pass 5 synthesized TimelineClip(project_id) index physically exists in DB catalog!
  let catalog = @axiom.introspect_database_catalog(drv)
  let clip_tbl = ctrl_v2
    .storage(@kernel.Cap::mint())
    .table_map(@kernel.Cap::mint())
    .get_entity("TimelineClip")
    .unwrap()
  let cat_clip_tbl = catalog.tables.get(clip_tbl.table_name).unwrap()
  let mut found_inferred_idx = false
  cat_clip_tbl.indexes.each(fn(_iname, cidx) {
    if cidx.definition.contains("project_id") {
      found_inferred_idx = true
    }
  })
  assert_true(
    found_inferred_idx,
    msg=label +
      ": Pass 5 inferred index on TimelineClip(project_id) must physically exist in DB catalog",
  )

  // Post-migration live incremental update & Exact attach verification
  let attach_out = engine.setup(
    ctrl_v2,
    options=@axiom.SetupMigrationOptions::attach(),
  )
  assert_eq(attach_out.mode, Some(@axiom.SetupManifestMode::Exact))
  let _ = ctrl_v2.dispatch(
    "AddTimelineClip",
    @axiom.InteractionContext::new(
      payload=Map([
        ("id", @axiom.SqlValue::Text("clip_mig_live_1")),
        ("project_id", @axiom.SqlValue::Text("proj_mig_0")),
        ("drive_node_id", @axiom.SqlValue::Text("dn_mig")),
        ("clip_label", @axiom.SqlValue::Text("live_post_mig")),
        ("in_ms", @axiom.SqlValue::Int(0L)),
        ("out_ms", @axiom.SqlValue::Int(500L)),
      ]),
    ),
  )
  let p0_live = ctrl_v2
    .find_one(
      "Project",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("proj_mig_0")),
    )
    .unwrap()
  assert_eq(mesh_sql_int(p0_live.get("clip_count")), 1L)
  assert_eq(mesh_sql_text(p0_live.get("clip_summary")), "clips:1")
}

///|
async test "Mesh 6-module archetype Loops 3-4 & V1->V2 online migration on SQLite" {
  // 1. Loops 3 & 4 on fresh in-memory SQLite
  let sqlite_loops = @axiom.SqliteDriver::open_memory()
  let drv_loops : &@axiom.DatabaseDriver = (
    sqlite_loops : &@axiom.DatabaseDriver)
  defer @async.protect_from_cancel(async fn() { @axiom.close_driver(drv_loops) })
  run_mesh_loops_3_and_4(drv_loops, "SQLite")

  // 2. V1 -> V2 online modular migration on fresh in-memory SQLite
  let sqlite_mig = @axiom.SqliteDriver::open_memory()
  let drv_mig : &@axiom.DatabaseDriver = (sqlite_mig : &@axiom.DatabaseDriver)
  defer @async.protect_from_cancel(async fn() { @axiom.close_driver(drv_mig) })
  run_mesh_v1_to_v2_migration(drv_mig, "SQLite")
}

///|
async test "Mesh 6-module archetype Loops 3-4 + PG multi-connection SKIP LOCKED & V1->V2 online migration" {
  // 1. Loops 3 & 4 + real PostgreSQL multi-connection FOR UPDATE SKIP LOCKED Outbox contention
  let _ : Unit = @axiom.with_isolated_pg_db(
    "mesh_archetype_m032_loops",
    max_connections=12,
    async fn(pg_main) {
      let drv_main : &@axiom.DatabaseDriver = (pg_main : &@axiom.DatabaseDriver)
      run_mesh_loops_3_and_4(drv_main, "PostgreSQL")

      // Real PG multi-connection SKIP LOCKED concurrency:
      // Emit 12 MediaJobs into `_Outbox_` (`mesh.media.generate`) and race 4 independent PG
      // connection pools calling `claim_outbox_batch` (`FOR UPDATE SKIP LOCKED`), settling each
      // claimed job via `settle_external_process` and acking via `ack_outbox`.
      let schema = build_mesh_archetype_schema()
      let clock = @axiom.ManualClock::new(initial_ms=1720000500000L)
      let outbox_main = @axiom.OutboxEngine::new(schema, clock~)
      let trig_main = @axiom.ScheduledTriggerEngine::new(schema, clock~)
      let ep_main = @axiom.ExternalProcessEngine::new(schema, clock~)
      let ctrl_main = wire_mesh_controller(schema, drv_main, clock~)
      outbox_main.attach(ctrl_main)
      trig_main.attach(ctrl_main)
      ep_main.attach(ctrl_main)
      ctrl_main.setup_with_mode(@axiom.SetupMode::Attach)

      // Seed dedicated workspace + balance for the 12-job concurrent SKIP LOCKED batch
      let _ = ctrl_main.dispatch(
        "CreateWorkspace",
        @axiom.InteractionContext::new(
          payload=Map([
            ("id", @axiom.SqlValue::Text("ws_skip_locked")),
            ("slug", @axiom.SqlValue::Text("skip-locked-studio")),
            ("owner_user_id", @axiom.SqlValue::Text("usr_lro")),
            ("status", @axiom.SqlValue::Text("active")),
          ]),
        ),
      )
      let _ = ctrl_main.dispatch(
        "CreateCreditBalance",
        @axiom.InteractionContext::new(
          payload=Map([
            ("id", @axiom.SqlValue::Text("bal_skip_locked")),
            ("workspace_id", @axiom.SqlValue::Text("ws_skip_locked")),
            ("available", mesh_dec_sql("200.0000")),
            ("reserved", mesh_dec_sql("0.0000")),
          ]),
        ),
      )

      let job_count = 12
      for j = 0; j < job_count; j = j + 1 {
        let _ = ctrl_main.dispatch(
          "StartMediaJob",
          @axiom.InteractionContext::new(
            payload=Map([
              ("job_id", @axiom.SqlValue::Text("job_sl_" + j.to_string())),
              ("workspace_id", @axiom.SqlValue::Text("ws_skip_locked")),
              (
                "reservation_id",
                @axiom.SqlValue::Text("res_sl_" + j.to_string()),
              ),
              (
                "prompt",
                @axiom.SqlValue::Text("skip locked job " + j.to_string()),
              ),
              ("cost_amount", mesh_dec_sql("5.0000")),
            ]),
          ),
        )
      }

      // Open 4 independent PG connection pools competing concurrently via SKIP LOCKED
      let worker_count = 4
      let worker_drivers : Array[@axiom.PostgresDriver] = []
      for _w = 0; _w < worker_count; _w = _w + 1 {
        worker_drivers.push(
          @axiom.PostgresDriver::open(pg_main.url(), max_connections=4),
        )
      }
      defer @async.protect_from_cancel(async fn() {
        for wd in worker_drivers {
          @axiom.close_driver((wd : &@axiom.DatabaseDriver))
        }
      })

      let claimed_ids : Array[Array[Int64]] = Array::makei(worker_count, fn(_) {
        []
      })
      @async.with_task_group(fn(group) {
        for w = 0; w < worker_count; w = w + 1 {
          let wid = w
          let w_drv : &@axiom.DatabaseDriver = (
            worker_drivers[wid] : &@axiom.DatabaseDriver)
          group.spawn_bg(async fn() {
            let w_clock = @axiom.ManualClock::new(initial_ms=1720000500000L)
            let w_outbox = @axiom.OutboxEngine::new(schema, clock=w_clock)
            let w_trig = @axiom.ScheduledTriggerEngine::new(
              schema,
              clock=w_clock,
            )
            let w_ep = @axiom.ExternalProcessEngine::new(schema, clock=w_clock)
            let w_ctrl = wire_mesh_controller(schema, w_drv, clock=w_clock)
            w_outbox.attach(w_ctrl)
            w_trig.attach(w_ctrl)
            w_ep.attach(w_ctrl)
            w_ctrl.setup_with_mode(@axiom.SetupMode::Attach)

            let owner = "pg-sl-worker-" + wid.to_string()
            let mut keep = true
            while keep {
              let batch = w_outbox.claim_outbox_batch(
                w_drv,
                owner,
                topic=Some("mesh.media.generate"),
                limit=2,
              )
              if batch.length() == 0 {
                keep = false
              } else {
                for entry in batch {
                  claimed_ids[wid].push(entry.id)
                  let rid = mesh_json_get_str(entry.payload, "record_id").unwrap()
                  let fence = mesh_json_get_int(entry.payload, "attempt_fence").unwrap()
                  let s_out = @axiom.settle_external_process(
                    w_ctrl,
                    "mesh_media_generation",
                    rid,
                    fence,
                    @axiom.ExternalProcessOutcome::Completed(
                      Map([
                        (
                          "output_url",
                          Json::string("https://pg-sl.mesh.test/" + rid),
                        ),
                      ]),
                    ),
                  )
                  match s_out {
                    @axiom.SettleOutcome::Applied(..) => ()
                    other =>
                      fail(
                        "PG SKIP LOCKED settle expected Applied on " +
                        rid +
                        ", got " +
                        @debug.to_string(other),
                      )
                  }
                  assert_true(w_outbox.ack_outbox(w_drv, entry.id, owner))
                }
              }
            }
          })
        }
      })

      // Assert strictly 0 duplicate claims and 100% coverage of all 12 commands
      let seen_ids : Map[Int64, Bool] = Map([])
      let mut total_claimed = 0
      for w = 0; w < worker_count; w = w + 1 {
        for eid in claimed_ids[w] {
          assert_false(
            seen_ids.contains(eid),
            msg="PG SKIP LOCKED duplicate outbox claim detected for id=" +
              eid.to_string(),
          )
          seen_ids.set(eid, true)
          total_claimed = total_claimed + 1
        }
      }
      assert_eq(total_claimed, job_count)

      // Exact Decimal conservation across all 12 concurrently settled jobs: 200 - 12*5 = 140.0000 available, 0.0000 reserved
      let bal_sl = ctrl_main
        .find_one(
          "CreditBalance",
          @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("bal_skip_locked")),
        )
        .unwrap()
      mesh_assert_dec_eq(bal_sl.get("available"), "140.0000")
      mesh_assert_dec_eq(bal_sl.get("reserved"), "0.0000")
    },
  )

  // 2. V1 -> V2 Online Modular Migration on fresh isolated PostgreSQL DB
  let _ : Unit = @axiom.with_isolated_pg_db(
    "mesh_archetype_m032_mig",
    max_connections=8,
    async fn(pg_mig) {
      let drv_mig : &@axiom.DatabaseDriver = (pg_mig : &@axiom.DatabaseDriver)
      run_mesh_v1_to_v2_migration(drv_mig, "PostgreSQL")
    },
  )
}
