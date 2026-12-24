///|
/// Runtime tests for per-transfer `TransferCasGuard` resolution, multi-edge guard
/// ambiguity rejection, and `State -> Version -> Fence` conflict precedence on
/// SQLite and PostgreSQL.

///|
async fn run_transfer_cas_guard_matrix(
  drv : &@driver.DatabaseDriver,
  label : String,
) -> Unit {
  let order = @core.Entity::new("GuardMatrixOrder", properties=[
    @core.Property::string("status", nullable=true),
    @core.Property::int("version", nullable=true),
    rsm_fence("fence", 5.0),
    @core.Property::int("renew_at", nullable=true),
    @core.Property::string("note", nullable=true),
  ])
  let implicit_order = @core.Entity::new("GuardImplicitOrder", properties=[
    @core.Property::string("status", nullable=true),
    @core.Property::int("version", nullable=true),
    rsm_fence("fence", 9.0),
    @core.Property::int("renew_at", nullable=true),
  ])
  let ignore_order = @core.Entity::new("GuardIgnoreOrder", properties=[
    @core.Property::string("status", nullable=true),
    @core.Property::int("version", nullable=true),
    rsm_fence("fence", 3.0),
    @core.Property::int("renew_at", nullable=true),
  ])

  let mk_act = fn(name : String) -> @core.Interaction {
    @core.Interaction::public(
      name~,
      action=@core.Action::new(name, kind=@core.ActionKind::Custom("custom")),
    )
  }

  let mk_tr = fn(
    from_state : String,
    to_state : String,
    act_name : String,
    vg : @core.TransferCasGuard,
    fg : @core.TransferCasGuard,
    note_val : String?,
  ) -> @core.RecordStateTransferSpec {
    let patches : Array[@core.FieldPatchSpec] = match note_val {
      Some(s) =>
        [
          @core.FieldPatchSpec::new(
            property="note",
            expr=@core.FieldPatchExpr::literal(Json::string(s)),
          ),
        ]
      None => []
    }
    @core.RecordStateTransferSpec::new(
      current=from_state,
      next=to_state,
      trigger_record=@core.interaction_event_entity_name,
      target_id_path="payload.order_id",
      trigger_match=Some(
        @core.BoolExp::atom(
          "interaction_name",
          @core.MatchOp::eq(Json::string(act_name)),
        ),
      ),
      patch_fields=patches,
      version_guard=vg,
      fence_guard=fg,
    )
  }

  // Primary RSM: parent declares BOTH expected_version_path and expected_fence_path
  let rsm_primary = @core.RecordStateMachineSpec::new(
    state_property="status",
    owned_properties=["note"],
    version_property=Some("version"),
    expected_version_path=Some("payload.expected_version"),
    fence_property=Some("fence"),
    expected_fence_path=Some("payload.expected_fence"),
    states=[
      @core.StateNodeSpec::new("draft"),
      @core.StateNodeSpec::new("active"),
      @core.StateNodeSpec::new("paused"),
      @core.StateNodeSpec::new("closed"),
    ],
    initial_state="draft",
    transfers=[
      // Inherit version + Inherit fence
      mk_tr(
        "draft",
        "active",
        "act_inherit_both",
        @core.TransferCasGuard::Inherit,
        @core.TransferCasGuard::Inherit,
        Some("inherit_both"),
      ),
      // RequirePath overrides parent version & fence paths
      mk_tr(
        "draft",
        "active",
        "act_override_paths",
        @core.TransferCasGuard::RequirePath("payload.alt_ver"),
        @core.TransferCasGuard::RequirePath("payload.alt_fence"),
        Some("override_paths"),
      ),
      // Inherit version + HostSnapshot fence
      mk_tr(
        "active",
        "paused",
        "act_user_pause",
        @core.TransferCasGuard::Inherit,
        @core.TransferCasGuard::HostSnapshot,
        Some("user_paused"),
      ),
      // HostSnapshot version + Inherit fence
      mk_tr(
        "paused",
        "active",
        "act_timer_resume",
        @core.TransferCasGuard::HostSnapshot,
        @core.TransferCasGuard::Inherit,
        Some("timer_resumed"),
      ),
      // HostSnapshot version + HostSnapshot fence (pure state snapshot CAS)
      mk_tr(
        "active",
        "closed",
        "act_snapshot_close",
        @core.TransferCasGuard::HostSnapshot,
        @core.TransferCasGuard::HostSnapshot,
        Some("snapshot_closed"),
      ),
    ],
  )

  // Secondary RSM: parent expected_version_path & expected_fence_path are BOTH None
  // - Edge 1 uses Inherit (falls back to host snapshot CAS)
  // - Edge 2 uses RequirePath (enforces strict fail-closed extraction despite parent None)
  let rsm_implicit = @core.RecordStateMachineSpec::new(
    state_property="status",
    version_property=Some("version"),
    fence_property=Some("fence"),
    states=[
      @core.StateNodeSpec::new("open"),
      @core.StateNodeSpec::new("mid"),
      @core.StateNodeSpec::new("done"),
    ],
    initial_state="open",
    transfers=[
      mk_tr(
        "open",
        "mid",
        "act_implicit_inherit",
        @core.TransferCasGuard::Inherit,
        @core.TransferCasGuard::Inherit,
        None,
      ),
      mk_tr(
        "mid",
        "done",
        "act_implicit_require",
        @core.TransferCasGuard::RequirePath("payload.strict_ver"),
        @core.TransferCasGuard::RequirePath("payload.strict_fence"),
        None,
      ),
    ],
  )

  // IgnoreStale RSM: verifies edge-level RequirePath respects CasConflictPolicy::IgnoreStale
  let rsm_ignore = @core.RecordStateMachineSpec::new(
    state_property="status",
    version_property=Some("version"),
    fence_property=Some("fence"),
    cas_conflict_policy=@core.CasConflictPolicy::IgnoreStale,
    states=[@core.StateNodeSpec::new("open"), @core.StateNodeSpec::new("done")],
    initial_state="open",
    transfers=[
      mk_tr(
        "open",
        "done",
        "act_ignore_require",
        @core.TransferCasGuard::RequirePath("payload.ver"),
        @core.TransferCasGuard::HostSnapshot,
        None,
      ),
    ],
  )

  let acts = [
    mk_act("act_inherit_both"),
    mk_act("act_override_paths"),
    mk_act("act_user_pause"),
    mk_act("act_timer_resume"),
    mk_act("act_snapshot_close"),
    mk_act("act_implicit_inherit"),
    mk_act("act_implicit_require"),
    mk_act("act_ignore_require"),
  ]

  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "guard_matrix_mod",
      entities=[order, implicit_order, ignore_order],
      interactions=acts,
      scheduled_triggers=[
        rsm_fence_timer("GuardMatrixOrder"),
        rsm_fence_timer("GuardImplicitOrder"),
        rsm_fence_timer("GuardIgnoreOrder"),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("rsm_primary"),
          target=@core.BindingTarget::Properties(
            record="GuardMatrixOrder",
            properties=ReadOnlyArray::from_array(
              rsm_primary.all_owned_properties(),
            ),
          ),
          spec=@core.ComputationSpec::RecordStateMachine(rsm_primary),
        ),
        @core.ComputationBinding::new(
          id=Some("rsm_implicit"),
          target=@core.BindingTarget::Properties(
            record="GuardImplicitOrder",
            properties=ReadOnlyArray::from_array(
              rsm_implicit.all_owned_properties(),
            ),
          ),
          spec=@core.ComputationSpec::RecordStateMachine(rsm_implicit),
        ),
        @core.ComputationBinding::new(
          id=Some("rsm_ignore"),
          target=@core.BindingTarget::Properties(
            record="GuardIgnoreOrder",
            properties=ReadOnlyArray::from_array(
              rsm_ignore.all_owned_properties(),
            ),
          ),
          spec=@core.ComputationSpec::RecordStateMachine(rsm_ignore),
        ),
      ],
    ),
  ])
  let ctrl = @runtime.Controller::new(schema, drv)
  @computations.register_builtin_computations_on_controller(ctrl)
  for a in acts {
    ctrl.register_action(a.name, fn(_wctx, _ictx) { () })
  }
  ctrl.setup()

  let expect_conflict = async fn(
    act_name : String,
    payload : Map[String, @driver.SqlValue],
    expected_kind : @runtime.ConcurrencyConflictKind,
    case_name : String,
  ) -> Unit {
    let mut got = false
    try {
      let _ = ctrl.dispatch(
        act_name,
        @runtime.InteractionContext::new(payload~),
      )
    } catch {
      @runtime.RuntimeError::ConcurrencyConflict(kind~, ..) =>
        if kind == expected_kind {
          got = true
        } else {
          abort(
            label +
            " " +
            case_name +
            ": unexpected conflict kind " +
            Debug::to_repr(kind).to_string(),
          )
        }
      err => raise err
    }
    assert_true(got, msg=label + " " + case_name + ": expected conflict")
  }

  // 1. Primary order with RequirePath overriding parent paths
  let o1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("GuardMatrixOrder", Map([]))
    .id()
    .unwrap()

  // Passing parent paths instead of RequirePath alt_ver / alt_fence fails closed!
  expect_conflict(
    "act_override_paths",
    Map([
      ("order_id", @driver.SqlValue::Text(o1)),
      ("expected_version", @driver.SqlValue::Int(0L)),
      ("expected_fence", @driver.SqlValue::Int(5L)),
    ]),
    @runtime.ConcurrencyConflictKind::VersionConflict,
    "override_ignores_parent_version_path",
  )
  expect_conflict(
    "act_override_paths",
    Map([
      ("order_id", @driver.SqlValue::Text(o1)),
      ("alt_ver", @driver.SqlValue::Int(0L)),
      ("expected_fence", @driver.SqlValue::Int(5L)),
    ]),
    @runtime.ConcurrencyConflictKind::FenceLost,
    "override_ignores_parent_fence_path",
  )
  // Providing alt_ver & alt_fence succeeds and advances draft -> active, v0 -> v1
  let _ = ctrl.dispatch(
    "act_override_paths",
    @runtime.InteractionContext::new(
      payload=Map([
        ("order_id", @driver.SqlValue::Text(o1)),
        ("alt_ver", @driver.SqlValue::Int(0L)),
        ("alt_fence", @driver.SqlValue::Int(5L)),
      ]),
    ),
  )
  let r1 = ctrl
    .find_one(
      "GuardMatrixOrder",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(o1)),
    )
    .unwrap()
  assert_eq(r1.get("status"), Some(@driver.SqlValue::Text("active")))
  assert_eq(r1.get("version"), Some(@driver.SqlValue::Int(1L)))
  assert_eq(r1.get("note"), Some(@driver.SqlValue::Text("override_paths")))

  // 2. User pause edge: version_guard = Inherit (expected_version), fence_guard = HostSnapshot
  // Missing expected_version fails closed; omitting expected_fence succeeds!
  expect_conflict(
    "act_user_pause",
    Map([("order_id", @driver.SqlValue::Text(o1))]),
    @runtime.ConcurrencyConflictKind::VersionConflict,
    "user_pause_missing_version",
  )
  let _ = ctrl.dispatch(
    "act_user_pause",
    @runtime.InteractionContext::new(
      payload=Map([
        ("order_id", @driver.SqlValue::Text(o1)),
        ("expected_version", @driver.SqlValue::Int(1L)),
      ]),
    ),
  )
  let r2 = ctrl
    .find_one(
      "GuardMatrixOrder",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(o1)),
    )
    .unwrap()
  assert_eq(r2.get("status"), Some(@driver.SqlValue::Text("paused")))
  assert_eq(r2.get("version"), Some(@driver.SqlValue::Int(2L)))
  assert_eq(r2.get("note"), Some(@driver.SqlValue::Text("user_paused")))

  // 3. Timer resume edge: version_guard = HostSnapshot, fence_guard = Inherit (expected_fence)
  // Missing or stale expected_fence -> FenceLost; valid expected_fence without expected_version succeeds & bumps version 2 -> 3
  expect_conflict(
    "act_timer_resume",
    Map([("order_id", @driver.SqlValue::Text(o1))]),
    @runtime.ConcurrencyConflictKind::FenceLost,
    "timer_resume_missing_fence",
  )
  expect_conflict(
    "act_timer_resume",
    Map([
      ("order_id", @driver.SqlValue::Text(o1)),
      ("expected_fence", @driver.SqlValue::Int(4L)),
    ]),
    @runtime.ConcurrencyConflictKind::FenceLost,
    "timer_resume_stale_fence",
  )
  let _ = ctrl.dispatch(
    "act_timer_resume",
    @runtime.InteractionContext::new(
      payload=Map([
        ("order_id", @driver.SqlValue::Text(o1)),
        ("expected_fence", @driver.SqlValue::Int(5L)),
      ]),
    ),
  )
  let r3 = ctrl
    .find_one(
      "GuardMatrixOrder",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(o1)),
    )
    .unwrap()
  assert_eq(r3.get("status"), Some(@driver.SqlValue::Text("active")))
  assert_eq(r3.get("version"), Some(@driver.SqlValue::Int(3L)))
  assert_eq(r3.get("note"), Some(@driver.SqlValue::Text("timer_resumed")))

  // 4. Snapshot close edge: version_guard = HostSnapshot, fence_guard = HostSnapshot
  // Neither expected_version nor expected_fence provided -> succeeds & bumps version 3 -> 4
  let _ = ctrl.dispatch(
    "act_snapshot_close",
    @runtime.InteractionContext::new(
      payload=Map([("order_id", @driver.SqlValue::Text(o1))]),
    ),
  )
  let r4 = ctrl
    .find_one(
      "GuardMatrixOrder",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(o1)),
    )
    .unwrap()
  assert_eq(r4.get("status"), Some(@driver.SqlValue::Text("closed")))
  assert_eq(r4.get("version"), Some(@driver.SqlValue::Int(4L)))
  assert_eq(r4.get("note"), Some(@driver.SqlValue::Text("snapshot_closed")))

  // 5. Implicit parent (parent paths = None):
  // - Inherit edge succeeds without event tokens and increments version 0 -> 1
  // - RequirePath edge enforces strict fail-closed extraction despite parent None
  let oi = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("GuardImplicitOrder", Map([]))
    .id()
    .unwrap()
  let _ = ctrl.dispatch(
    "act_implicit_inherit",
    @runtime.InteractionContext::new(
      payload=Map([("order_id", @driver.SqlValue::Text(oi))]),
    ),
  )
  let ri1 = ctrl
    .find_one(
      "GuardImplicitOrder",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(oi)),
    )
    .unwrap()
  assert_eq(ri1.get("status"), Some(@driver.SqlValue::Text("mid")))
  assert_eq(ri1.get("version"), Some(@driver.SqlValue::Int(1L)))

  expect_conflict(
    "act_implicit_require",
    Map([("order_id", @driver.SqlValue::Text(oi))]),
    @runtime.ConcurrencyConflictKind::VersionConflict,
    "implicit_parent_require_path_missing_ver",
  )
  expect_conflict(
    "act_implicit_require",
    Map([
      ("order_id", @driver.SqlValue::Text(oi)),
      ("strict_ver", @driver.SqlValue::Int(1L)),
      ("strict_fence", @driver.SqlValue::Null),
    ]),
    @runtime.ConcurrencyConflictKind::FenceLost,
    "implicit_parent_require_path_null_fence",
  )
  let _ = ctrl.dispatch(
    "act_implicit_require",
    @runtime.InteractionContext::new(
      payload=Map([
        ("order_id", @driver.SqlValue::Text(oi)),
        ("strict_ver", @driver.SqlValue::Int(1L)),
        ("strict_fence", @driver.SqlValue::Int(9L)),
      ]),
    ),
  )
  let ri2 = ctrl
    .find_one(
      "GuardImplicitOrder",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(oi)),
    )
    .unwrap()
  assert_eq(ri2.get("status"), Some(@driver.SqlValue::Text("done")))
  assert_eq(ri2.get("version"), Some(@driver.SqlValue::Int(2L)))

  // 6. IgnoreStale policy with RequirePath safely skips without raising
  let og = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("GuardIgnoreOrder", Map([]))
    .id()
    .unwrap()
  let _ = ctrl.dispatch(
    "act_ignore_require",
    @runtime.InteractionContext::new(
      payload=Map([("order_id", @driver.SqlValue::Text(og))]),
    ),
  )
  let rg = ctrl
    .find_one(
      "GuardIgnoreOrder",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(og)),
    )
    .unwrap()
  assert_eq(rg.get("status"), Some(@driver.SqlValue::Text("open")))
  assert_eq(rg.get("version"), Some(@driver.SqlValue::Int(0L)))
}

///|
async fn run_multi_edge_ambiguity_and_precedence_case(
  drv : &@driver.DatabaseDriver,
  label : String,
) -> Unit {
  let amb_ver = @core.Entity::new("AmbVerJob", properties=[
    @core.Property::string("status", nullable=true),
    @core.Property::int("version", nullable=true),
    rsm_fence("fence", 1.0),
    @core.Property::int("renew_at", nullable=true),
  ])
  let amb_fence = @core.Entity::new("AmbFenceJob", properties=[
    @core.Property::string("status", nullable=true),
    @core.Property::int("version", nullable=true),
    rsm_fence("fence", 1.0),
    @core.Property::int("renew_at", nullable=true),
  ])
  let amb_same_str = @core.Entity::new("AmbSameStrJob", properties=[
    @core.Property::string("status", nullable=true),
    @core.Property::int("version", nullable=true),
  ])
  let amb_ok = @core.Entity::new("AmbConsistentJob", properties=[
    @core.Property::string("status", nullable=true),
    @core.Property::int("version", nullable=true),
    rsm_fence("fence", 1.0),
    @core.Property::int("renew_at", nullable=true),
  ])
  let prec_job = @core.Entity::new("PrecGuardJob", properties=[
    @core.Property::string("status", nullable=true),
    @core.Property::int("version", nullable=true),
    rsm_fence("fence", 10.0),
    @core.Property::int("renew_at", nullable=true),
  ])
  let rel_src = @core.Entity::new("GuardRelSrc", properties=[
    @core.Property::string("name"),
  ])
  let rel_dst = @core.Entity::new("GuardRelDst", properties=[
    @core.Property::string("name"),
  ])
  let rel_edge = @core.Relation::new(
    name=Some("GuardRelEdge"),
    source="GuardRelSrc",
    source_property="edges",
    target="GuardRelDst",
    target_property="incoming_edges",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::string("status", nullable=true),
      @core.Property::int("version", nullable=true),
      rsm_fence("fence", 4.0),
      @core.Property::string("lease", nullable=true),
    ],
  )

  let mk_act = fn(name : String) -> @core.Interaction {
    @core.Interaction::public(
      name~,
      action=@core.Action::new(name, kind=@core.ActionKind::Custom("custom")),
    )
  }
  let mk_tr = fn(
    from_state : String,
    to_state : String,
    act_name : String,
    vg : @core.TransferCasGuard,
    fg : @core.TransferCasGuard,
  ) -> @core.RecordStateTransferSpec {
    @core.RecordStateTransferSpec::new(
      current=from_state,
      next=to_state,
      trigger_record=@core.interaction_event_entity_name,
      target_id_path="payload.target_id",
      trigger_match=Some(
        @core.BoolExp::atom(
          "interaction_name",
          @core.MatchOp::eq(Json::string(act_name)),
        ),
      ),
      version_guard=vg,
      fence_guard=fg,
    )
  }

  let states = [
    @core.StateNodeSpec::new("open"),
    @core.StateNodeSpec::new("done"),
  ]

  // 1. Two edges with same (open -> done, same event) but conflicting version_guard: Inherit vs HostSnapshot
  let rsm_amb_ver = @core.RecordStateMachineSpec::new(
    state_property="status",
    version_property=Some("version"),
    expected_version_path=Some("payload.ver"),
    fence_property=Some("fence"),
    expected_fence_path=Some("payload.fence"),
    states~,
    initial_state="open",
    transfers=[
      mk_tr(
        "open",
        "done",
        "fire_amb_ver",
        @core.TransferCasGuard::Inherit,
        @core.TransferCasGuard::HostSnapshot,
      ),
      mk_tr(
        "open",
        "done",
        "fire_amb_ver",
        @core.TransferCasGuard::HostSnapshot,
        @core.TransferCasGuard::HostSnapshot,
      ),
    ],
  )

  // 2. Two edges with same (open -> done, same event) but conflicting fence_guard: Inherit vs RequirePath
  let rsm_amb_fence = @core.RecordStateMachineSpec::new(
    state_property="status",
    version_property=Some("version"),
    expected_version_path=Some("payload.ver"),
    fence_property=Some("fence"),
    expected_fence_path=Some("payload.fence"),
    states~,
    initial_state="open",
    transfers=[
      mk_tr(
        "open",
        "done",
        "fire_amb_fence",
        @core.TransferCasGuard::HostSnapshot,
        @core.TransferCasGuard::Inherit,
      ),
      mk_tr(
        "open",
        "done",
        "fire_amb_fence",
        @core.TransferCasGuard::HostSnapshot,
        @core.TransferCasGuard::RequirePath("payload.other_fence"),
      ),
    ],
  )

  // 3. Two edges with same (open -> done, same event): Inherit vs RequirePath("payload.ver")
  let rsm_amb_same_str = @core.RecordStateMachineSpec::new(
    state_property="status",
    version_property=Some("version"),
    expected_version_path=Some("payload.ver"),
    states~,
    initial_state="open",
    transfers=[
      mk_tr(
        "open",
        "done",
        "fire_amb_same_str",
        @core.TransferCasGuard::Inherit,
        @core.TransferCasGuard::Inherit,
      ),
      mk_tr(
        "open",
        "done",
        "fire_amb_same_str",
        @core.TransferCasGuard::RequirePath("payload.ver"),
        @core.TransferCasGuard::Inherit,
      ),
    ],
  )

  // 4. Control: two edges with same (open -> done, same event) and IDENTICAL guards -> succeeds
  let rsm_amb_ok = @core.RecordStateMachineSpec::new(
    state_property="status",
    version_property=Some("version"),
    expected_version_path=Some("payload.ver"),
    fence_property=Some("fence"),
    expected_fence_path=Some("payload.fence"),
    states~,
    initial_state="open",
    transfers=[
      mk_tr(
        "open",
        "done",
        "fire_amb_ok",
        @core.TransferCasGuard::RequirePath("payload.v_edge"),
        @core.TransferCasGuard::HostSnapshot,
      ),
      mk_tr(
        "open",
        "done",
        "fire_amb_ok",
        @core.TransferCasGuard::RequirePath("payload.v_edge"),
        @core.TransferCasGuard::HostSnapshot,
      ),
    ],
  )

  // 5. Conflict precedence State -> Version -> Fence under edge RequirePath & HostSnapshot
  let rsm_prec = @core.RecordStateMachineSpec::new(
    state_property="status",
    version_property=Some("version"),
    expected_version_path=Some("payload.parent_ver"),
    fence_property=Some("fence"),
    expected_fence_path=Some("payload.parent_fence"),
    states=[
      @core.StateNodeSpec::new("open"),
      @core.StateNodeSpec::new("closed"),
    ],
    initial_state="open",
    transfers=[
      mk_tr(
        "open",
        "closed",
        "fire_prec_both_req",
        @core.TransferCasGuard::RequirePath("payload.v_req"),
        @core.TransferCasGuard::RequirePath("payload.f_req"),
      ),
      mk_tr(
        "open",
        "closed",
        "fire_prec_snap_ver",
        @core.TransferCasGuard::HostSnapshot,
        @core.TransferCasGuard::RequirePath("payload.f_req"),
      ),
    ],
  )

  // 6. Relation-host RSM with TransferCasGuard
  let rsm_rel = @core.RecordStateMachineSpec::new(
    state_property="status",
    version_property=Some("version"),
    expected_version_path=Some("payload.ver"),
    fence_property=Some("fence"),
    expected_fence_path=Some("payload.fence"),
    states~,
    initial_state="open",
    transfers=[
      mk_tr(
        "open",
        "done",
        "fire_rel_step",
        @core.TransferCasGuard::RequirePath("payload.rel_ver"),
        @core.TransferCasGuard::HostSnapshot,
      ),
    ],
  )

  let acts = [
    mk_act("fire_amb_ver"),
    mk_act("fire_amb_fence"),
    mk_act("fire_amb_same_str"),
    mk_act("fire_amb_ok"),
    mk_act("fire_prec_both_req"),
    mk_act("fire_prec_snap_ver"),
    mk_act("fire_rel_step"),
  ]

  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "guard_amb_prec_mod",
      entities=[
        amb_ver, amb_fence, amb_same_str, amb_ok, prec_job, rel_src, rel_dst,
      ],
      relations=[rel_edge],
      interactions=[..acts, rsm_custom_action("renew_edge")],
      scheduled_triggers=[
        rsm_fence_timer("AmbVerJob"),
        rsm_fence_timer("AmbFenceJob"),
        rsm_fence_timer("AmbConsistentJob"),
        rsm_fence_timer("PrecGuardJob"),
      ],
      computation_bindings=[
        rsm_fence_lease("GuardRelEdge", "renew_edge"),
        @core.ComputationBinding::new(
          id=Some("b_amb_ver"),
          target=@core.BindingTarget::Properties(
            record="AmbVerJob",
            properties=ReadOnlyArray::from_array(
              rsm_amb_ver.all_owned_properties(),
            ),
          ),
          spec=@core.ComputationSpec::RecordStateMachine(rsm_amb_ver),
        ),
        @core.ComputationBinding::new(
          id=Some("b_amb_fence"),
          target=@core.BindingTarget::Properties(
            record="AmbFenceJob",
            properties=ReadOnlyArray::from_array(
              rsm_amb_fence.all_owned_properties(),
            ),
          ),
          spec=@core.ComputationSpec::RecordStateMachine(rsm_amb_fence),
        ),
        @core.ComputationBinding::new(
          id=Some("b_amb_same_str"),
          target=@core.BindingTarget::Properties(
            record="AmbSameStrJob",
            properties=ReadOnlyArray::from_array(
              rsm_amb_same_str.all_owned_properties(),
            ),
          ),
          spec=@core.ComputationSpec::RecordStateMachine(rsm_amb_same_str),
        ),
        @core.ComputationBinding::new(
          id=Some("b_amb_ok"),
          target=@core.BindingTarget::Properties(
            record="AmbConsistentJob",
            properties=ReadOnlyArray::from_array(
              rsm_amb_ok.all_owned_properties(),
            ),
          ),
          spec=@core.ComputationSpec::RecordStateMachine(rsm_amb_ok),
        ),
        @core.ComputationBinding::new(
          id=Some("b_prec"),
          target=@core.BindingTarget::Properties(
            record="PrecGuardJob",
            properties=ReadOnlyArray::from_array(
              rsm_prec.all_owned_properties(),
            ),
          ),
          spec=@core.ComputationSpec::RecordStateMachine(rsm_prec),
        ),
        @core.ComputationBinding::new(
          id=Some("b_rel"),
          target=@core.BindingTarget::Properties(
            record="GuardRelEdge",
            properties=ReadOnlyArray::from_array(rsm_rel.all_owned_properties()),
          ),
          spec=@core.ComputationSpec::RecordStateMachine(rsm_rel),
        ),
      ],
    ),
  ])
  let ctrl = @runtime.Controller::new(schema, drv)
  @computations.register_builtin_computations_on_controller(ctrl)
  for a in acts {
    ctrl.register_action(a.name, fn(_wctx, _ictx) { () })
  }
  ctrl.setup()

  let expect_comp_failed = async fn(
    act_name : String,
    payload : Map[String, @driver.SqlValue],
    case_name : String,
  ) -> Unit {
    let mut got = false
    try {
      let _ = ctrl.dispatch(
        act_name,
        @runtime.InteractionContext::new(payload~),
      )
    } catch {
      @runtime.RuntimeError::ComputationFailed(message~, ..) => {
        assert_true(
          message.contains("conflicting CAS guards"),
          msg=label + " " + case_name + ": unexpected message " + message,
        )
        got = true
      }
      err => raise err
    }
    assert_true(
      got,
      msg=label + " " + case_name + ": expected ComputationFailed",
    )
  }

  let expect_conflict = async fn(
    act_name : String,
    payload : Map[String, @driver.SqlValue],
    expected_kind : @runtime.ConcurrencyConflictKind,
    case_name : String,
  ) -> Unit {
    let mut got = false
    try {
      let _ = ctrl.dispatch(
        act_name,
        @runtime.InteractionContext::new(payload~),
      )
    } catch {
      @runtime.RuntimeError::ConcurrencyConflict(kind~, ..) =>
        if kind == expected_kind {
          got = true
        } else {
          abort(
            label +
            " " +
            case_name +
            ": unexpected conflict kind " +
            Debug::to_repr(kind).to_string(),
          )
        }
      err => raise err
    }
    assert_true(got, msg=label + " " + case_name + ": expected conflict")
  }

  // Multi-edge ambiguity rejection
  let id_av = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("AmbVerJob", Map([]))
    .id()
    .unwrap()
  expect_comp_failed(
    "fire_amb_ver",
    Map([
      ("target_id", @driver.SqlValue::Text(id_av)),
      ("ver", @driver.SqlValue::Int(0L)),
    ]),
    "ambiguous_version_guard",
  )

  let id_af = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("AmbFenceJob", Map([]))
    .id()
    .unwrap()
  expect_comp_failed(
    "fire_amb_fence",
    Map([
      ("target_id", @driver.SqlValue::Text(id_af)),
      ("fence", @driver.SqlValue::Int(1L)),
      ("other_fence", @driver.SqlValue::Int(1L)),
    ]),
    "ambiguous_fence_guard",
  )

  let id_as = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("AmbSameStrJob", Map([]))
    .id()
    .unwrap()
  expect_comp_failed(
    "fire_amb_same_str",
    Map([
      ("target_id", @driver.SqlValue::Text(id_as)),
      ("ver", @driver.SqlValue::Int(0L)),
    ]),
    "ambiguous_inherit_vs_require_path",
  )

  // Control: identical guards on duplicate edges succeed
  let id_ok = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("AmbConsistentJob", Map([]))
    .id()
    .unwrap()
  let _ = ctrl.dispatch(
    "fire_amb_ok",
    @runtime.InteractionContext::new(
      payload=Map([
        ("target_id", @driver.SqlValue::Text(id_ok)),
        ("v_edge", @driver.SqlValue::Int(0L)),
      ]),
    ),
  )
  let r_ok = ctrl
    .find_one(
      "AmbConsistentJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(id_ok)),
    )
    .unwrap()
  assert_eq(r_ok.get("status"), Some(@driver.SqlValue::Text("done")))
  assert_eq(r_ok.get("version"), Some(@driver.SqlValue::Int(1L)))

  // Conflict precedence: State -> Version -> Fence
  let id_p = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("PrecGuardJob", Map([]))
    .id()
    .unwrap()

  // (a) Right state, stale integer v_req (99 != 0) + missing f_req -> VersionConflict beats FenceLost
  expect_conflict(
    "fire_prec_both_req",
    Map([
      ("target_id", @driver.SqlValue::Text(id_p)),
      ("v_req", @driver.SqlValue::Int(99L)),
    ]),
    @runtime.ConcurrencyConflictKind::VersionConflict,
    "stale_version_beats_missing_fence",
  )
  // (b) Right state, stale integer v_req (99 != 0) + stale integer f_req (88 != 10) -> VersionConflict beats FenceLost in SQL CAS
  expect_conflict(
    "fire_prec_both_req",
    Map([
      ("target_id", @driver.SqlValue::Text(id_p)),
      ("v_req", @driver.SqlValue::Int(99L)),
      ("f_req", @driver.SqlValue::Int(88L)),
    ]),
    @runtime.ConcurrencyConflictKind::VersionConflict,
    "stale_version_beats_stale_fence_in_sql",
  )
  // (c) Right state, HostSnapshot version + stale f_req -> FenceLost
  expect_conflict(
    "fire_prec_snap_ver",
    Map([
      ("target_id", @driver.SqlValue::Text(id_p)),
      ("f_req", @driver.SqlValue::Int(88L)),
    ]),
    @runtime.ConcurrencyConflictKind::FenceLost,
    "host_snapshot_ver_with_stale_fence",
  )
  // (d) Transition open -> closed with matching v_req=0 & f_req=10
  let _ = ctrl.dispatch(
    "fire_prec_both_req",
    @runtime.InteractionContext::new(
      payload=Map([
        ("target_id", @driver.SqlValue::Text(id_p)),
        ("v_req", @driver.SqlValue::Int(0L)),
        ("f_req", @driver.SqlValue::Int(10L)),
      ]),
    ),
  )
  // (e) Wrong state (closed) + missing v_req + missing f_req -> StateCasMismatch beats Version & Fence
  expect_conflict(
    "fire_prec_both_req",
    Map([("target_id", @driver.SqlValue::Text(id_p))]),
    @runtime.ConcurrencyConflictKind::StateCasMismatch,
    "state_beats_missing_version_and_fence",
  )

  // Relation-host RSM with TransferCasGuard
  let s_id = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("GuardRelSrc", Map([("name", @driver.SqlValue::Text("s1"))]))
    .id()
    .unwrap()
  let d_id = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("GuardRelDst", Map([("name", @driver.SqlValue::Text("d1"))]))
    .id()
    .unwrap()
  let rel_id = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation("GuardRelEdge", s_id, d_id)
    .id()
    .unwrap()
  expect_conflict(
    "fire_rel_step",
    Map([("target_id", @driver.SqlValue::Text(rel_id))]),
    @runtime.ConcurrencyConflictKind::VersionConflict,
    "relation_host_missing_rel_ver",
  )
  let _ = ctrl.dispatch(
    "fire_rel_step",
    @runtime.InteractionContext::new(
      payload=Map([
        ("target_id", @driver.SqlValue::Text(rel_id)),
        ("rel_ver", @driver.SqlValue::Int(0L)),
      ]),
    ),
  )
  let rel_after = ctrl
    .storage(@kernel.Cap::mint())
    .find_relation_by_id(drv, "GuardRelEdge", rel_id)
    .unwrap()
  assert_eq(rel_after.get("status"), Some(@driver.SqlValue::Text("done")))
  assert_eq(rel_after.get("version"), Some(@driver.SqlValue::Int(1L)))
}

///|
async test "TransferCasGuard runtime resolution matrix on SQLite and PostgreSQL" {
  let sqlite = @driver.SqliteDriver::open_memory()
  let sdrv : &@driver.DatabaseDriver = (sqlite : &@driver.DatabaseDriver)
  defer @async.protect_from_cancel(async fn() { sdrv.close() })
  run_transfer_cas_guard_matrix(sdrv, "sqlite")

  @driver.with_isolated_pg_db("v211_transfer_cas_matrix", async fn(pg) {
    run_transfer_cas_guard_matrix((pg : &@driver.DatabaseDriver), "postgres")
  })
}

///|
async test "TransferCasGuard multi-edge ambiguity rejection and State->Version->Fence precedence on SQLite and PostgreSQL" {
  let sqlite = @driver.SqliteDriver::open_memory()
  let sdrv : &@driver.DatabaseDriver = (sqlite : &@driver.DatabaseDriver)
  defer @async.protect_from_cancel(async fn() { sdrv.close() })
  run_multi_edge_ambiguity_and_precedence_case(sdrv, "sqlite")

  @driver.with_isolated_pg_db("v211_transfer_cas_amb_prec", async fn(pg) {
    run_multi_edge_ambiguity_and_precedence_case(
      (pg : &@driver.DatabaseDriver),
      "postgres",
    )
  })
}
