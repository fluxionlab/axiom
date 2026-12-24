///|
/// Static compilation tests for per-transfer `TransferCasGuard` validation and
/// `CompileOptions::strict()` (`enforce_explicit_rsm_cas_paths`) interaction.
/// Runs on `wasm-gc`, `native`, and `js`.

///|
fn try_compile_transfer_cas_guard_err(
  modules : Array[@core.SchemaModule],
  options~ : @core.CompileOptions = @core.CompileOptions::default(),
) -> @core.SchemaError? {
  let _ = @core.Schema::compile(modules, options~) catch {
    err => return Some(err)
  }
  None
}

///|
test "TransferCasGuard defaults and constructor compatibility on new and from_many" {
  let tr_default = @core.RecordStateTransferSpec::new(
    current="open",
    next="done",
    trigger_record=@core.interaction_event_entity_name,
    target_id_path="payload.job_id",
  )
  assert_eq(tr_default.version_guard, @core.TransferCasGuard::Inherit)
  assert_eq(tr_default.fence_guard, @core.TransferCasGuard::Inherit)

  let tr_many_default = @core.RecordStateTransferSpec::from_many(
    from_states=["open", "retrying"],
    next="done",
    trigger_record=@core.interaction_event_entity_name,
    target_id_path="payload.job_id",
  )
  assert_eq(tr_many_default.version_guard, @core.TransferCasGuard::Inherit)
  assert_eq(tr_many_default.fence_guard, @core.TransferCasGuard::Inherit)

  let tr_explicit = @core.RecordStateTransferSpec::new(
    current="open",
    next="done",
    trigger_record=@core.interaction_event_entity_name,
    target_id_path="payload.job_id",
    version_guard=@core.TransferCasGuard::RequirePath("payload.expected_ver"),
    fence_guard=@core.TransferCasGuard::HostSnapshot,
  )
  assert_eq(
    tr_explicit.version_guard,
    @core.TransferCasGuard::RequirePath("payload.expected_ver"),
  )
  assert_eq(tr_explicit.fence_guard, @core.TransferCasGuard::HostSnapshot)

  let tr_many_explicit = @core.RecordStateTransferSpec::from_many(
    from_states=["open", "retrying"],
    next="done",
    trigger_record=@core.interaction_event_entity_name,
    target_id_path="payload.job_id",
    version_guard=@core.TransferCasGuard::HostSnapshot,
    fence_guard=@core.TransferCasGuard::RequirePath("payload.gen_fence"),
  )
  assert_eq(
    tr_many_explicit.version_guard,
    @core.TransferCasGuard::HostSnapshot,
  )
  assert_eq(
    tr_many_explicit.fence_guard,
    @core.TransferCasGuard::RequirePath("payload.gen_fence"),
  )
}

///|
test "TransferCasGuard compile validation: RequirePath dotted-path checks and missing parent properties" {
  let job = @core.Entity::new("GuardCompileJob", properties=[
    @core.Property::string("status", nullable=true),
    @core.Property::int("version", nullable=true),
    @core.Property::int("fence", nullable=true),
  ])
  let act = @core.Interaction::public(
    name="step_guard_job",
    action=@core.Action::new(
      "step_guard_job",
      kind=@core.ActionKind::Custom("custom"),
    ),
  )

  let compile_rsm = fn(
    rsm : @core.RecordStateMachineSpec,
    opts : @core.CompileOptions,
  ) -> @core.SchemaError? {
    try_compile_transfer_cas_guard_err(
      [
        @core.SchemaModule::new(
          "guard_compile_mod",
          entities=[job],
          interactions=[act],
          external_processes=[
            @core.ExternalProcessSpec::new(
              name="guard_compile_attempt",
              host_entity="GuardCompileJob",
              attempt_fence_property="fence",
              outbox_topic="guard_compile_attempt",
            ),
          ],
          computation_bindings=[
            @core.ComputationBinding::new(
              id=Some("guard_rsm"),
              target=@core.BindingTarget::Properties(
                record="GuardCompileJob",
                properties=ReadOnlyArray::from_array(rsm.all_owned_properties()),
              ),
              spec=@core.ComputationSpec::RecordStateMachine(rsm),
            ),
          ],
        ),
      ],
      options=opts,
    )
  }

  let states = [
    @core.StateNodeSpec::new("open"),
    @core.StateNodeSpec::new("done"),
  ]

  // 1. Invalid dotted paths on version_guard::RequirePath are rejected
  for
    bad_path in [
      "", ".ver", "payload.", "payload..ver", "payload.bad-key", "payload.1bad",
    ] {
    let rsm = @core.RecordStateMachineSpec::new(
      state_property="status",
      version_property=Some("version"),
      states~,
      initial_state="open",
      transfers=[
        @core.RecordStateTransferSpec::new(
          current="open",
          next="done",
          trigger_record=@core.interaction_event_entity_name,
          target_id_path="payload.job_id",
          version_guard=@core.TransferCasGuard::RequirePath(bad_path),
        ),
      ],
    )
    assert_true(
      compile_rsm(rsm, @core.CompileOptions::default())
      is Some(@core.SchemaError::InvalidComputation(..)),
      msg="expected InvalidComputation for invalid version_guard path: " +
        bad_path,
    )
  }

  // 2. Invalid dotted paths on fence_guard::RequirePath are rejected
  for
    bad_path in ["", ".fence", "payload.", "payload..fence", "payload.bad key"] {
    let rsm = @core.RecordStateMachineSpec::new(
      state_property="status",
      fence_property=Some("fence"),
      states~,
      initial_state="open",
      transfers=[
        @core.RecordStateTransferSpec::new(
          current="open",
          next="done",
          trigger_record=@core.interaction_event_entity_name,
          target_id_path="payload.job_id",
          fence_guard=@core.TransferCasGuard::RequirePath(bad_path),
        ),
      ],
    )
    assert_true(
      compile_rsm(rsm, @core.CompileOptions::default())
      is Some(@core.SchemaError::InvalidComputation(..)),
      msg="expected InvalidComputation for invalid fence_guard path: " +
        bad_path,
    )
  }

  // 3. Non-Inherit version_guard when parent version_property is None is rejected
  for
    guard_spec in [
      @core.TransferCasGuard::RequirePath("payload.ver"),
      @core.TransferCasGuard::HostSnapshot,
    ] {
    let rsm = @core.RecordStateMachineSpec::new(
      state_property="status",
      states~,
      initial_state="open",
      transfers=[
        @core.RecordStateTransferSpec::new(
          current="open",
          next="done",
          trigger_record=@core.interaction_event_entity_name,
          target_id_path="payload.job_id",
          version_guard=guard_spec,
        ),
      ],
    )
    assert_true(
      compile_rsm(rsm, @core.CompileOptions::default())
      is Some(@core.SchemaError::InvalidComputation(..)),
      msg="non-Inherit version_guard without version_property must fail",
    )
  }

  // 4. Non-Inherit fence_guard when parent fence_property is None is rejected
  for
    guard_spec in [
      @core.TransferCasGuard::RequirePath("payload.fence"),
      @core.TransferCasGuard::HostSnapshot,
    ] {
    let rsm = @core.RecordStateMachineSpec::new(
      state_property="status",
      states~,
      initial_state="open",
      transfers=[
        @core.RecordStateTransferSpec::new(
          current="open",
          next="done",
          trigger_record=@core.interaction_event_entity_name,
          target_id_path="payload.job_id",
          fence_guard=guard_spec,
        ),
      ],
    )
    assert_true(
      compile_rsm(rsm, @core.CompileOptions::default())
      is Some(@core.SchemaError::InvalidComputation(..)),
      msg="non-Inherit fence_guard without fence_property must fail",
    )
  }

  // 5. Valid dotted paths with declared version_property & fence_property succeed
  let rsm_valid = @core.RecordStateMachineSpec::new(
    state_property="status",
    version_property=Some("version"),
    fence_property=Some("fence"),
    states~,
    initial_state="open",
    transfers=[
      @core.RecordStateTransferSpec::new(
        current="open",
        next="done",
        trigger_record=@core.interaction_event_entity_name,
        target_id_path="payload.job_id",
        version_guard=@core.TransferCasGuard::RequirePath(
          "payload.nested.expected_version",
        ),
        fence_guard=@core.TransferCasGuard::RequirePath(
          "payload.generation_fence",
        ),
      ),
    ],
  )
  assert_true(compile_rsm(rsm_valid, @core.CompileOptions::strict()) is None)
}

///|
test "TransferCasGuard with CompileOptions::strict(): all-explicit transfers satisfy strict guard check while mixed Inherit fails" {
  let job = @core.Entity::new("StrictGuardJob", properties=[
    @core.Property::string("status", nullable=true),
    @core.Property::int("version", nullable=true),
    @core.Property::int("fence", nullable=true),
  ])
  let act_user = @core.Interaction::public(
    name="user_step",
    action=@core.Action::new(
      "user_step",
      kind=@core.ActionKind::Custom("custom"),
    ),
  )
  let act_timer = @core.Interaction::public(
    name="timer_step",
    action=@core.Action::new(
      "timer_step",
      kind=@core.ActionKind::Custom("custom"),
    ),
  )
  let act_webhook = @core.Interaction::public(
    name="webhook_step",
    action=@core.Action::new(
      "webhook_step",
      kind=@core.ActionKind::Custom("custom"),
    ),
  )

  let compile_rsm = fn(
    rsm : @core.RecordStateMachineSpec,
    opts : @core.CompileOptions,
  ) -> @core.SchemaError? {
    try_compile_transfer_cas_guard_err(
      [
        @core.SchemaModule::new(
          "strict_guard_mod",
          entities=[job],
          interactions=[act_user, act_timer, act_webhook],
          external_processes=[
            @core.ExternalProcessSpec::new(
              name="strict_guard_attempt",
              host_entity="StrictGuardJob",
              attempt_fence_property="fence",
              outbox_topic="strict_guard_attempt",
            ),
          ],
          computation_bindings=[
            @core.ComputationBinding::new(
              id=Some("strict_guard_rsm"),
              target=@core.BindingTarget::Properties(
                record="StrictGuardJob",
                properties=ReadOnlyArray::from_array(rsm.all_owned_properties()),
              ),
              spec=@core.ComputationSpec::RecordStateMachine(rsm),
            ),
          ],
        ),
      ],
      options=opts,
    )
  }

  let mk_tr = fn(
    name : String,
    from_state : String,
    to_state : String,
    vg : @core.TransferCasGuard,
    fg : @core.TransferCasGuard,
  ) -> @core.RecordStateTransferSpec {
    @core.RecordStateTransferSpec::new(
      current=from_state,
      next=to_state,
      trigger_record=@core.interaction_event_entity_name,
      target_id_path="payload.job_id",
      trigger_match=Some(
        @core.BoolExp::atom(
          "interaction_name",
          @core.MatchOp::eq(Json::string(name)),
        ),
      ),
      version_guard=vg,
      fence_guard=fg,
    )
  }

  let states = [
    @core.StateNodeSpec::new("pending"),
    @core.StateNodeSpec::new("confirmed"),
    @core.StateNodeSpec::new("expired"),
    @core.StateNodeSpec::new("settled"),
  ]

  // 1. Parent paths are None, but EVERY transfer explicitly declares non-Inherit version_guard and fence_guard -> passes strict()
  let rsm_all_explicit = @core.RecordStateMachineSpec::new(
    state_property="status",
    version_property=Some("version"),
    fence_property=Some("fence"),
    states~,
    initial_state="pending",
    transfers=[
      mk_tr(
        "user_step",
        "pending",
        "confirmed",
        @core.TransferCasGuard::RequirePath("payload.expected_version"),
        @core.TransferCasGuard::HostSnapshot,
      ),
      mk_tr(
        "timer_step",
        "pending",
        "expired",
        @core.TransferCasGuard::HostSnapshot,
        @core.TransferCasGuard::RequirePath("payload.generation_fence"),
      ),
      mk_tr(
        "webhook_step",
        "confirmed",
        "settled",
        @core.TransferCasGuard::HostSnapshot,
        @core.TransferCasGuard::HostSnapshot,
      ),
    ],
  )
  assert_true(
    compile_rsm(rsm_all_explicit, @core.CompileOptions::strict()) is None,
    msg="all transfers explicitly declaring non-Inherit guards must satisfy strict()",
  )

  // 2. Parent expected_version_path is None and ONE transfer still uses Inherit -> rejected by strict()
  let rsm_mixed_version_inherit = @core.RecordStateMachineSpec::new(
    state_property="status",
    version_property=Some("version"),
    fence_property=Some("fence"),
    expected_fence_path=Some("payload.generation_fence"),
    states~,
    initial_state="pending",
    transfers=[
      mk_tr(
        "user_step",
        "pending",
        "confirmed",
        @core.TransferCasGuard::RequirePath("payload.expected_version"),
        @core.TransferCasGuard::HostSnapshot,
      ),
      mk_tr(
        "timer_step",
        "pending",
        "expired",
        @core.TransferCasGuard::Inherit,
        @core.TransferCasGuard::Inherit,
      ),
    ],
  )
  assert_true(
    compile_rsm(rsm_mixed_version_inherit, @core.CompileOptions::strict())
    is Some(@core.SchemaError::InvalidComputation(..)),
    msg="any Inherit version_guard when expected_version_path is None must fail strict()",
  )
  assert_true(
    compile_rsm(rsm_mixed_version_inherit, @core.CompileOptions::default())
    is None,
  )

  // 3. Parent expected_fence_path is None and ONE transfer still uses Inherit -> rejected by strict()
  let rsm_mixed_fence_inherit = @core.RecordStateMachineSpec::new(
    state_property="status",
    version_property=Some("version"),
    expected_version_path=Some("payload.expected_version"),
    fence_property=Some("fence"),
    states~,
    initial_state="pending",
    transfers=[
      mk_tr(
        "user_step",
        "pending",
        "confirmed",
        @core.TransferCasGuard::Inherit,
        @core.TransferCasGuard::HostSnapshot,
      ),
      mk_tr(
        "timer_step",
        "pending",
        "expired",
        @core.TransferCasGuard::HostSnapshot,
        @core.TransferCasGuard::Inherit,
      ),
    ],
  )
  assert_true(
    compile_rsm(rsm_mixed_fence_inherit, @core.CompileOptions::strict())
    is Some(@core.SchemaError::InvalidComputation(..)),
    msg="any Inherit fence_guard when expected_fence_path is None must fail strict()",
  )

  // 4. Parent sets BOTH expected_version_path and expected_fence_path, transfers mix Inherit / HostSnapshot / RequirePath -> passes strict()
  let rsm_parent_defaults_with_overrides = @core.RecordStateMachineSpec::new(
    state_property="status",
    version_property=Some("version"),
    expected_version_path=Some("payload.expected_version"),
    fence_property=Some("fence"),
    expected_fence_path=Some("payload.generation_fence"),
    states~,
    initial_state="pending",
    transfers=[
      mk_tr(
        "user_step",
        "pending",
        "confirmed",
        @core.TransferCasGuard::Inherit,
        @core.TransferCasGuard::HostSnapshot,
      ),
      mk_tr(
        "timer_step",
        "pending",
        "expired",
        @core.TransferCasGuard::HostSnapshot,
        @core.TransferCasGuard::Inherit,
      ),
      mk_tr(
        "webhook_step",
        "confirmed",
        "settled",
        @core.TransferCasGuard::HostSnapshot,
        @core.TransferCasGuard::HostSnapshot,
      ),
    ],
  )
  assert_true(
    compile_rsm(
      rsm_parent_defaults_with_overrides,
      @core.CompileOptions::strict(),
    )
    is None,
  )
}
