///|
test "InteractionVisibility::Internal compiles without external conditions under Theorem 3 and supports optional policy conjunction" {
  let job = @core.Entity::new("InternalJob", properties=[
    @core.Property::string("status"),
    @core.Property::int("due_at_ms"),
  ])
  let internal_bare = @core.Interaction::internal(
    name="RunInternalJob",
    action=@core.Action::new("RunInternalJob", kind=@core.ActionKind::Update),
    data=Some(@core.Data::new("InternalJob")),
  )
  let internal_with_cond = @core.Interaction::internal(
    name="RunGuardedInternalJob",
    action=@core.Action::new(
      "RunGuardedInternalJob",
      kind=@core.ActionKind::Update,
    ),
    conditions=Some(
      @core.Conditions::single(
        @core.Condition::new(
          "internal_guard",
          handler_name=Some("check_internal_guard"),
        ),
      ),
    ),
    data=Some(@core.Data::new("InternalJob")),
  )
  let internal_policy = @core.PolicyBinding::new(
    interaction_name="RunGuardedInternalJob",
    conditions=@core.Conditions::single(
      @core.Condition::new(
        "extra_policy",
        handler_name=Some("check_extra_policy"),
      ),
    ),
  )

  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "internal_mod",
      entities=[job],
      interactions=[internal_bare, internal_with_cond],
      policy_bindings=[internal_policy],
    ),
  ])

  let bare_plan = schema.plan().find_interaction_plan("RunInternalJob").unwrap()
  assert_eq(bare_plan.visibility, @core.InteractionVisibility::Internal)
  assert_true(schema.effective_conditions("RunInternalJob") is None)

  let guarded_plan = schema
    .plan()
    .find_interaction_plan("RunGuardedInternalJob")
    .unwrap()
  assert_eq(guarded_plan.visibility, @core.InteractionVisibility::Internal)
  // Monotonic AND conjunction preserved for optional conditions + PolicyBinding on Internal interaction
  assert_true(
    schema.effective_conditions("RunGuardedInternalJob")
    is Some(@core.Conditions::And(_, _)),
  )

  // Negative control: Protected without any policy still fails Theorem 3
  let unprotected = @core.Interaction::new(
    name="MissingPolicyProtected",
    action=@core.Action::new(
      "MissingPolicyProtected",
      kind=@core.ActionKind::Update,
    ),
    visibility=@core.InteractionVisibility::Protected,
  )
  let mut saw_unprotected = false
  try {
    let _ = @core.Schema::compile([
      @core.SchemaModule::new("bad_prot_mod", entities=[job], interactions=[
        unprotected,
      ]),
    ])
  } catch {
    @core.SchemaError::UnprotectedInteraction(interaction~, ..) => {
      assert_eq(interaction, "MissingPolicyProtected")
      saw_unprotected = true
    }
    err => abort("unexpected error: " + Debug::to_repr(err).to_string())
  }
  assert_true(saw_unprotected)
}

///|
test "Interaction.auto_erase_subject compile-time validation (positive and negative controls)" {
  let user = @core.Entity::new("User", properties=[
    @core.Property::string(
      "email",
      sensitivity=@core.FieldSensitivity::Pii(
        subject_kind="User",
        subject_key_path="id",
      ),
    ),
  ])

  let erase_inter = @core.Interaction::public(
    name="DeleteAccount",
    action=@core.Action::new("DeleteAccount", kind=@core.ActionKind::Delete),
    auto_erase_subject=Some(
      @core.AutoEraseSubjectSpec::new(
        subject_kind="User",
        subject_id_path="user_id",
        mode=@core.AutoEraseMode::Erase,
      ),
    ),
  )
  let pseudo_inter = @core.Interaction::internal(
    name="AnonymizeAccount",
    action=@core.Action::new(
      "AnonymizeAccount",
      kind=@core.ActionKind::Custom("anonymize"),
    ),
    auto_erase_subject=Some(
      @core.AutoEraseSubjectSpec::new(
        subject_kind="User",
        subject_id_path="payload.target_user_id",
        mode=@core.AutoEraseMode::Pseudonymize("[ANON]"),
      ),
    ),
  )
  let schema = @core.Schema::compile([
    @core.SchemaModule::new("erase_mod", entities=[user], interactions=[
      erase_inter, pseudo_inter,
    ]),
  ])
  let erase_plan = schema.plan().find_interaction_plan("DeleteAccount").unwrap()
  assert_false(erase_plan.skip_scheduler_wakeup)
  let pseudo_plan = schema
    .plan()
    .find_interaction_plan("AnonymizeAccount")
    .unwrap()
  assert_false(pseudo_plan.skip_scheduler_wakeup)

  // Negative 1: ActionKind::Get cannot declare auto_erase_subject
  let bad_get = @core.Interaction::public(
    name="GetAndErase",
    action=@core.Action::new("GetAndErase", kind=@core.ActionKind::Get),
    data=Some(@core.Data::new("User")),
    auto_erase_subject=Some(
      @core.AutoEraseSubjectSpec::new(
        subject_kind="User",
        subject_id_path="user_id",
      ),
    ),
  )
  let mut rejected_get = false
  try {
    let _ = @core.Schema::compile([
      @core.SchemaModule::new("m_get", entities=[user], interactions=[bad_get]),
    ])
  } catch {
    @core.SchemaError::InvalidInteraction(interaction~, ..) => {
      assert_eq(interaction, "GetAndErase")
      rejected_get = true
    }
    err => abort("unexpected error: " + Debug::to_repr(err).to_string())
  }
  assert_true(rejected_get)

  // Negative 2: empty subject_kind
  let bad_kind = @core.Interaction::public(
    name="EmptySubjectKind",
    action=@core.Action::new("EmptySubjectKind", kind=@core.ActionKind::Delete),
    auto_erase_subject=Some(
      @core.AutoEraseSubjectSpec::new(
        subject_kind="  ",
        subject_id_path="user_id",
      ),
    ),
  )
  let mut rejected_kind = false
  try {
    let _ = @core.Schema::compile([
      @core.SchemaModule::new("m_kind", entities=[user], interactions=[bad_kind]),
    ])
  } catch {
    @core.SchemaError::InvalidInteraction(interaction~, ..) => {
      assert_eq(interaction, "EmptySubjectKind")
      rejected_kind = true
    }
    err => abort("unexpected error: " + Debug::to_repr(err).to_string())
  }
  assert_true(rejected_kind)

  // Negative 3: invalid subject_id_path
  let bad_path = @core.Interaction::public(
    name="BadSubjectPath",
    action=@core.Action::new("BadSubjectPath", kind=@core.ActionKind::Delete),
    auto_erase_subject=Some(
      @core.AutoEraseSubjectSpec::new(
        subject_kind="User",
        subject_id_path="payload..bad",
      ),
    ),
  )
  let mut rejected_path = false
  try {
    let _ = @core.Schema::compile([
      @core.SchemaModule::new("m_path", entities=[user], interactions=[bad_path]),
    ])
  } catch {
    @core.SchemaError::InvalidInteraction(interaction~, ..) => {
      assert_eq(interaction, "BadSubjectPath")
      rejected_path = true
    }
    err => abort("unexpected error: " + Debug::to_repr(err).to_string())
  }
  assert_true(rejected_path)

  // Negative 4: empty Pseudonymize token
  let bad_tok = @core.Interaction::public(
    name="BadPseudoToken",
    action=@core.Action::new("BadPseudoToken", kind=@core.ActionKind::Update),
    auto_erase_subject=Some(
      @core.AutoEraseSubjectSpec::new(
        subject_kind="User",
        subject_id_path="user_id",
        mode=@core.AutoEraseMode::Pseudonymize("   "),
      ),
    ),
  )
  let mut rejected_tok = false
  try {
    let _ = @core.Schema::compile([
      @core.SchemaModule::new("m_tok", entities=[user], interactions=[bad_tok]),
    ])
  } catch {
    @core.SchemaError::InvalidInteraction(interaction~, ..) => {
      assert_eq(interaction, "BadPseudoToken")
      rejected_tok = true
    }
    err => abort("unexpected error: " + Debug::to_repr(err).to_string())
  }
  assert_true(rejected_tok)

  // Negative 5: unknown subject_kind entity when enforce_pii_subject_entities = true
  let unknown_subj = @core.Interaction::public(
    name="UnknownSubject",
    action=@core.Action::new("UnknownSubject", kind=@core.ActionKind::Delete),
    auto_erase_subject=Some(
      @core.AutoEraseSubjectSpec::new(
        subject_kind="GhostEntity",
        subject_id_path="user_id",
      ),
    ),
  )
  let mut rejected_unknown = false
  try {
    let _ = @core.Schema::compile(
      [
        @core.SchemaModule::new("m_unk", entities=[user], interactions=[
          unknown_subj,
        ]),
      ],
      options=@core.CompileOptions::new(enforce_pii_subject_entities=true),
    )
  } catch {
    @core.SchemaError::UnknownReference(owner_kind~, ref_name~, ..) => {
      assert_eq(owner_kind, "AutoEraseSubjectSpec")
      assert_eq(ref_name, "GhostEntity")
      rejected_unknown = true
    }
    err => abort("unexpected error: " + Debug::to_repr(err).to_string())
  }
  assert_true(rejected_unknown)
}
