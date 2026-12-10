///|
/// Axiom v2 `Mesh` 6-Module Reference Archetype End-to-End Acceptance Suite
/// (`REQ-04`, `REQ-05`, `REQ-06`, `D-04`, `C-03`).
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
  @axiom.BoolExp::atom(key, @axiom.MatchOp::Eq(Json::string(val)))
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
  @axiom.SchemaModule::new(
    "account_mod",
    entities=[user_entity, workspace_entity],
    interactions=[create_user, create_workspace],
  )
}

///|
/// Module 2/6 (`workspace_drive_mod`): Infinite self-referencing `DriveNode` directory tree
/// (`HierarchyMatch` + `AdmissionSnapshot` subtree lock), `DriveVersion` pointer multi-column
/// `LookupSpec`, and cross-module keyless `KeyEquiJoin` `SummationSpec` + `LatestBySpec`
/// targeting `Workspace` in `account_mod` without any physical `Relation`.
fn mesh_workspace_drive_mod(
  subtree_lock_root_id~ : String = "node_root_a",
) -> @axiom.SchemaModule {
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
        @axiom.AdmissionLockMode::MatchLock(
          record_name="DriveNode",
          match_exp=@axiom.BoolExp::hierarchy_match(
            parent_key="parent_id",
            root_id=Json::string(subtree_lock_root_id),
            direction=@axiom.HierarchyDirection::Descendants,
            include_self=true,
            max_depth=64,
          ),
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

  @axiom.SchemaModule::new(
    "workspace_drive_mod",
    entities=[drive_version, drive_node],
    interactions=[
      create_drive_version, create_drive_node, switch_drive_node_version, update_drive_version_meta,
      lock_drive_subtree,
    ],
    computation_bindings=bindings,
  )
}

///|
/// Module 3/6 (`project_index_mod`): `Project`, `TimelineClip`, `AudioTrackClip`,
/// multi-source natural-key `(project_id, drive_node_id)` `KeyedProjectionSpec`
/// `ProjectMaterialIndex`, and `Auto` `ReadConsistency::Replica` `GetProject`.
fn mesh_project_index_mod() -> @axiom.SchemaModule {
  let project_entity = @axiom.Entity::new("Project", properties=[
    @axiom.Property::string("workspace_id"),
    @axiom.Property::string("owner_user_id"),
    @axiom.Property::string("title"),
    @axiom.Property::int("view_count", nullable=true),
  ])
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

  @axiom.SchemaModule::new(
    "project_index_mod",
    entities=[
      project_entity, timeline_clip, audio_track_clip, project_material_index,
    ],
    interactions=[
      create_project, get_project, add_timeline_clip, remove_timeline_clip, add_audio_clip,
      remove_audio_clip,
    ],
    computation_bindings=[material_index_binding],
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
      @axiom.Property::new(
        "available",
        @axiom.PropertyKind::Scalar(
          @axiom.ScalarType::Decimal(precision=18, scale=4),
        ),
      ),
      @axiom.Property::new(
        "reserved",
        @axiom.PropertyKind::Scalar(
          @axiom.ScalarType::Decimal(precision=18, scale=4),
        ),
      ),
      @axiom.Property::int("updated_at"),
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

  let credit_reservation = @axiom.Entity::new("CreditReservation", properties=[
    @axiom.Property::string("workspace_id"),
    @axiom.Property::string("job_ref"),
    @axiom.Property::string("status", nullable=true),
    @axiom.Property::decimal("amount", precision=18, scale=4, nullable=true),
    @axiom.Property::string("operator_id", nullable=true),
    @axiom.Property::string("settlement_note", nullable=true),
    @axiom.Property::int("version", nullable=true),
    @axiom.Property::int("fence", nullable=true),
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

  @axiom.SchemaModule::new(
    "billing_ledger_mod",
    entities=[credit_balance, credit_reservation],
    interactions=[
      create_balance, reserve_credits, claim_res, update_res_note, settle_res, refund_res,
    ],
    computation_bindings=[
      @axiom.ComputationBinding::new(
        id=Some("mesh_credit_reservation_rsm"),
        target=@axiom.BindingTarget::Properties(
          record="CreditReservation",
          properties=reservation_rsm.all_owned_properties(),
        ),
        spec=@axiom.ComputationSpec::RecordStateMachine(reservation_rsm),
      ),
    ],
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
      default_value=Some(@axiom.DefaultValueSpec::Literal(Json::number(0.0))),
    ),
    @axiom.Property::string("output_url", nullable=true),
    @axiom.Property::string("error_reason", nullable=true),
    @axiom.Property::decimal(
      "cost_amount",
      precision=18,
      scale=4,
      nullable=true,
    ),
  ])

  let media_rsm = @axiom.RecordStateMachineSpec::new(
    state_property="status",
    owned_properties=["output_url", "error_reason"],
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
        patch_fields=[],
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
    input_projection=["workspace_id", "reservation_id", "prompt"],
    timeout_ms=Some(30000L),
    on_completed=[
      @axiom.FieldPatchSpec::new(
        property="status",
        expr=@axiom.FieldPatchExpr::Literal(Json::string("completed")),
      ),
      @axiom.FieldPatchSpec::new(
        property="output_url",
        expr=@axiom.FieldPatchExpr::OutcomePath("output_url"),
      ),
    ],
    on_failed=[
      @axiom.FieldPatchSpec::new(
        property="status",
        expr=@axiom.FieldPatchExpr::Literal(Json::string("failed")),
      ),
      @axiom.FieldPatchSpec::new(
        property="error_reason",
        expr=@axiom.FieldPatchExpr::OutcomePath("reason"),
      ),
    ],
    on_expired=[
      @axiom.FieldPatchSpec::new(
        property="status",
        expr=@axiom.FieldPatchExpr::Literal(Json::string("expired")),
      ),
      @axiom.FieldPatchSpec::new(
        property="error_reason",
        expr=@axiom.FieldPatchExpr::Literal(Json::string("deadline_timeout")),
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
          properties=media_rsm.all_owned_properties(),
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
  subtree_lock_root_id~ : String = "node_root_a",
) -> @axiom.Schema raise Error {
  @axiom.Schema::compile([
    mesh_account_mod(),
    mesh_workspace_drive_mod(subtree_lock_root_id~),
    mesh_project_index_mod(),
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
  let registry = @axiom.builtin_computation_registry(
    schema,
    callbacks=Some(callbacks),
  )
  let ctrl = @axiom.Controller::new(schema, drv, clock~, registry~)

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
      ("available", ictx.payload.get("available").unwrap()),
      ("reserved", ictx.payload.get("reserved").unwrap()),
      ("updated_at", @axiom.SqlValue::Int(wctx.now_ms())),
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
    let req_amt = match ictx.payload.get("amount") {
      Some(@axiom.SqlValue::Decimal(d)) => d
      _ => mesh_dec("0.0000")
    }
    // Insert a sibling CreditReservation BEFORE updating CreditBalance so that
    // any CheckConstraintViolation on CreditBalance proves full SQL tx rollback.
    let _ = wctx.create_fact(
      "CreditReservation",
      Map([
        ("workspace_id", @axiom.SqlValue::Text(ws_id)),
        ("job_ref", @axiom.SqlValue::Text(job_ref)),
        ("fence", @axiom.SqlValue::Int(1L)),
      ]),
    )
    let bal = wctx
      .find_one(
        "CreditBalance",
        @axiom.MatchExp::Eq("workspace_id", @axiom.SqlValue::Text(ws_id)),
      )
      .unwrap()
    let cur_avail = match bal.get("available") {
      Some(@axiom.SqlValue::Decimal(d)) => d
      _ => mesh_dec("0.0000")
    }
    let cur_res = match bal.get("reserved") {
      Some(@axiom.SqlValue::Decimal(d)) => d
      _ => mesh_dec("0.0000")
    }
    let next_avail = cur_avail.sub(req_amt)
    let next_res = cur_res.add(req_amt)
    let _ = wctx.update_fact(
      "CreditBalance",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(bal.id().unwrap())),
      Map([
        ("available", @axiom.SqlValue::Decimal(next_avail)),
        ("reserved", @axiom.SqlValue::Decimal(next_res)),
        ("updated_at", @axiom.SqlValue::Int(wctx.now_ms())),
      ]),
    )
  })
  ctrl.register_action("ClaimReservation", fn(_wctx, _ictx) { () })
  ctrl.register_action("UpdateReservationNote", fn(_wctx, _ictx) { () })
  ctrl.register_action("SettleReservation", fn(_wctx, _ictx) { () })
  ctrl.register_action("RefundReservation", fn(_wctx, _ictx) { () })

  // Media LRO & Canvas Companion actions (wired for complete 6-module compilation)
  ctrl.register_action("StartMediaJob", fn(_wctx, _ictx) { () })
  ctrl.register_action("RetryMediaJob", fn(_wctx, _ictx) { () })
  ctrl.register_action("SaveCanvasSnapshot", async fn(wctx, ictx) {
    let _ = wctx.create_fact(
      "CanvasSnapshot",
      Map([
        ("workspace_id", ictx.payload.get("workspace_id").unwrap()),
        ("doc_id", ictx.payload.get("doc_id").unwrap()),
        ("payload_blob", ictx.payload.get("payload_blob").unwrap()),
        ("created_at", @axiom.SqlValue::Int(wctx.now_ms())),
      ]),
    )
  })
  ctrl.register_action("AppendCanvasOp", async fn(wctx, ictx) {
    let _ = wctx.create_fact(
      "CanvasOpReceipt",
      Map([
        ("workspace_id", ictx.payload.get("workspace_id").unwrap()),
        ("doc_id", ictx.payload.get("doc_id").unwrap()),
        ("op_hash", ictx.payload.get("op_hash").unwrap()),
        ("created_at", @axiom.SqlValue::Int(wctx.now_ms())),
      ]),
    )
  })

  ctrl
}

///|
/// Shared four-quadrant test driver for Mesh 6-module Loops 1 & 2 (`REQ-04` + `REQ-05` first half).
/// Runs identically on SQLite and real PostgreSQL (`127.0.0.1:55439`).
async fn run_mesh_loops_1_and_2(
  drv : &@axiom.DatabaseDriver,
  label : String,
) -> Unit raise Error {
  let schema = build_mesh_archetype_schema(subtree_lock_root_id="node_root_a")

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
  // LOOP 1 (`REQ-04`):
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
    ("node_root_a", "ws_alpha", @axiom.SqlValue::Null, "RootA", 100L, 1000L),
    (
      "node_a_l1",
      "ws_alpha",
      @axiom.SqlValue::Text("node_root_a"),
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
      root_id=@axiom.SqlValue::Text("node_root_a"),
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
      "node_a_l1", "node_a_l2", "node_a_l3", "node_a_l4", "node_a_l5", "node_root_a",
    ],
    msg=label + ": Descendants(node_root_a, include_self=true)",
  )

  let desc_no_self = ctrl.find_records(
    "DriveNode",
    match_exp=@axiom.MatchExp::HierarchyMatch(
      parent_key="parent_id",
      root_id=@axiom.SqlValue::Text("node_root_a"),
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
      "node_a_l1", "node_a_l2", "node_a_l3", "node_a_l4", "node_a_l5", "node_root_a",
    ],
    msg=label + ": Ancestors(node_a_l5) reaches node_root_a without siblings",
  )

  // 1a (cont). Verify Protected LockDriveSubtree with AdmissionSnapshot HierarchyMatch lock
  let _ = ctrl.dispatch(
    "LockDriveSubtree",
    @axiom.InteractionContext::new(
      payload=Map([
        ("target_node_id", @axiom.SqlValue::Text("node_a_l5")),
        ("next_touches", @axiom.SqlValue::Int(1L)),
      ]),
    ),
  )
  assert_eq(
    locked_subtree_log,
    [
      "node_a_l1", "node_a_l2", "node_a_l3", "node_a_l4", "node_a_l5", "node_root_a",
    ],
    msg=label + ": AdmissionSnapshot captured exact subtree excluding siblings",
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
  let _ = ctrl.delete_fact(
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
  let _ = ctrl.update_fact(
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
        ("parent_id", @axiom.SqlValue::Text("node_root_a")),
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
  let _ = ctrl.update_fact(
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
  let _ = ctrl.update_fact(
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
  let _ = ctrl.delete_fact(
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
  // LOOP 2 (`REQ-05` first half):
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
  let bal_mapping = ctrl.storage.table_map.get_entity("CreditBalance").unwrap()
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

  // Also verify second conjunct of CheckConstraint (`reserved >= 0`) rejects negative `reserved`
  let mut saw_reserved_neg = false
  try {
    let _ = ctrl.update_fact(
      "CreditBalance",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("bal_alpha")),
      Map([("reserved", mesh_dec_sql("-0.0001"))]),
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
  let rsm_rec = ctrl.create_fact(
    "CreditReservation",
    Map([
      ("workspace_id", @axiom.SqlValue::Text("ws_alpha")),
      ("job_ref", @axiom.SqlValue::Text("job_rsm_seq")),
      ("fence", @axiom.SqlValue::Int(1L)),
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
  assert_eq(mesh_sql_int(rsm_init.get("fence")), 1L)

  // Atomic multi-column transition: pending -> reserved
  let _ = ctrl.dispatch(
    "ClaimReservation",
    @axiom.InteractionContext::new(
      payload=Map([
        ("reservation_id", @axiom.SqlValue::Text(rid)),
        ("expected_version", @axiom.SqlValue::Int(0L)),
        ("expected_fence", @axiom.SqlValue::Int(1L)),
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
          ("expected_fence", @axiom.SqlValue::Int(1L)),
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
          ("expected_fence", @axiom.SqlValue::Int(1L)),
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
        ("expected_fence", @axiom.SqlValue::Int(1L)),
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
async test "[Q06-C3-M1] Mesh 6-module archetype Loops 1-2 on SQLite" {
  let sqlite = @axiom.SqliteDriver::open_memory()
  let drv : &@axiom.DatabaseDriver = (sqlite : &@axiom.DatabaseDriver)
  defer @async.protect_from_cancel(async fn() { @axiom.close_driver(drv) })
  run_mesh_loops_1_and_2(drv, "SQLite")
}

///|
async test "[Q06-C3-M2] Mesh 6-module archetype Loops 1-2 + PG dual-connection subtree lock & RecordStateMachine CAS" {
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

      let schema = build_mesh_archetype_schema(
        subtree_lock_root_id="node_root_a",
      )
      let clock_a = @axiom.ManualClock::new(initial_ms=1710000100000L)
      let clock_b = @axiom.ManualClock::new(initial_ms=1710000100000L)
      let ctrl_a = wire_mesh_controller(schema, drv_a, clock=clock_a)
      let ctrl_b = wire_mesh_controller(schema, drv_b, clock=clock_b)
      ctrl_a.setup_with_mode(@axiom.SetupMode::Attach)
      ctrl_b.setup_with_mode(@axiom.SetupMode::Attach)

      // 3. Real PG dual-connection AdmissionSnapshot HierarchyMatch FOR UPDATE serialization:
      //    Conn A holds subtree lock on `node_root_a` (covering `node_a_l5`) while:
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
                ("target_node_id", @axiom.SqlValue::Text("node_a_l5")),
              ]),
            ),
          )
        })
        let t_sibling = group.spawn(async fn() {
          while !tx1_lock_acquired {
            @async.sleep(5)
          }
          let _ = ctrl_b.update_fact(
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
          let leaf_touches : Int64 = @axiom.with_transaction(drv_b, async fn(
            tx,
          ) {
            let row = ctrl_b.storage.find_one_in_tx(
              tx,
              "DriveNode",
              @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("node_a_l5")),
              lock_mode=Some(@axiom.RowLockMode::ForUpdate),
            )
            timeline.push("tx2_acquired_leaf")
            mesh_sql_int(row.unwrap().get("lock_touches"))
          })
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
        let rec = ctrl_a.create_fact(
          "CreditReservation",
          Map([
            ("workspace_id", @axiom.SqlValue::Text("ws_alpha")),
            ("job_ref", @axiom.SqlValue::Text("pg_race_state_" + r.to_string())),
            ("fence", @axiom.SqlValue::Int(1L)),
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
                    ("expected_fence", @axiom.SqlValue::Int(1L)),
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
                    ("expected_fence", @axiom.SqlValue::Int(1L)),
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
      let ver_rec = ctrl_a.create_fact(
        "CreditReservation",
        Map([
          ("workspace_id", @axiom.SqlValue::Text("ws_alpha")),
          ("job_ref", @axiom.SqlValue::Text("pg_race_ver")),
          ("fence", @axiom.SqlValue::Int(1L)),
        ]),
      )
      let vrid = ver_rec.id().unwrap()
      let _ = ctrl_a.dispatch(
        "ClaimReservation",
        @axiom.InteractionContext::new(
          payload=Map([
            ("reservation_id", @axiom.SqlValue::Text(vrid)),
            ("expected_version", @axiom.SqlValue::Int(0L)),
            ("expected_fence", @axiom.SqlValue::Int(1L)),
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
                    ("expected_fence", @axiom.SqlValue::Int(1L)),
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
                    ("expected_fence", @axiom.SqlValue::Int(1L)),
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
