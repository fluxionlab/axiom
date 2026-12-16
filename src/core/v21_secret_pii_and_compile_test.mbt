///|
test "REQ-06 core: FieldSensitivity::SecretPii helpers, validation, and Pass 4 propagation across views and payloads" {
  // 1. Semantic helper checks across all 4 variants
  assert_false(@core.FieldSensitivity::Public.is_secret())
  assert_false(@core.FieldSensitivity::Public.is_pii())
  assert_eq(@core.FieldSensitivity::Public.pii_target(), None)

  assert_true(@core.FieldSensitivity::Secret.is_secret())
  assert_false(@core.FieldSensitivity::Secret.is_pii())
  assert_eq(@core.FieldSensitivity::Secret.pii_target(), None)

  let pii = @core.FieldSensitivity::Pii(
    subject_kind="User",
    subject_key_path="id",
  )
  assert_false(pii.is_secret())
  assert_true(pii.is_pii())
  assert_eq(pii.pii_target(), Some(("User", "id")))

  let spii = @core.FieldSensitivity::SecretPii(
    subject_kind="User",
    subject_key_path="owner_id",
  )
  assert_true(spii.is_secret())
  assert_true(spii.is_pii())
  assert_eq(spii.pii_target(), Some(("User", "owner_id")))

  // 2. Invalid SecretPii subject_kind / subject_key_path rejected at compile time
  let mut bad_kind_err : @core.SchemaError? = None
  try {
    let _ = @core.Schema::compile([
      @core.SchemaModule::new("m_bad_spii_kind", entities=[
        @core.Entity::new("Cred", properties=[
          @core.Property::string(
            "ssn",
            sensitivity=@core.FieldSensitivity::SecretPii(
              subject_kind="bad-kind",
              subject_key_path="id",
            ),
          ),
        ]),
      ]),
    ])
  } catch {
    e => bad_kind_err = Some(e)
  }
  assert_true(bad_kind_err is Some(@core.SchemaError::InvalidIdentifier(..)))

  let mut bad_path_err : @core.SchemaError? = None
  try {
    let _ = @core.Schema::compile([
      @core.SchemaModule::new("m_bad_spii_path", entities=[
        @core.Entity::new("Cred", properties=[
          @core.Property::string(
            "ssn",
            sensitivity=@core.FieldSensitivity::SecretPii(
              subject_kind="User",
              subject_key_path="owner..id",
            ),
          ),
        ]),
      ]),
    ])
  } catch {
    e => bad_path_err = Some(e)
  }
  assert_true(bad_path_err is Some(@core.SchemaError::InvalidIdentifier(..)))

  // 3. Pass 4: SecretPii populates BOTH redacted_secret_columns and pii_bindings,
  //    propagates conservatively across FilteredEntity / MergedEntity / Relation / MergedRelation,
  //    and marks Interaction payload items in redacted_payload_items.
  let user = @core.Entity::new("User", properties=[
    @core.Property::string("name"),
    @core.Property::string(
      "national_id",
      sensitivity=@core.FieldSensitivity::SecretPii(
        subject_kind="User",
        subject_key_path="id",
      ),
    ),
  ])
  let partner = @core.Entity::new("Partner", properties=[
    @core.Property::string("name"),
    @core.Property::string("national_id"),
  ])
  let all_people = @core.Entity::merged(
    "AllPeople",
    input_entities=["User", "Partner"],
    common_properties=[
      @core.Property::string("name"),
      @core.Property::string("national_id"),
    ],
  )
  let active_users = @core.Entity::filtered(
    "ActiveUsers",
    base_entity="User",
    match_exp=@core.BoolExp::atom("name", @core.MatchOp::IsNotNull),
  )
  let rel = @core.Relation::new(
    name=Some("UserLink"),
    source="User",
    source_property="links",
    target="Partner",
    target_property="back_links",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::string(
        "oauth_secret",
        sensitivity=@core.FieldSensitivity::SecretPii(
          subject_kind="User",
          subject_key_path="source",
        ),
      ),
    ],
  )
  let inter = @core.Interaction::public(
    name="register_user",
    action=@core.Action::new("register_user"),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "national_id",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
          sensitivity=@core.FieldSensitivity::SecretPii(
            subject_kind="User",
            subject_key_path="id",
          ),
        ),
      ]),
    ),
  )
  let compiled = @core.Schema::compile(
    [
      @core.SchemaModule::new(
        "m_spii_pass4",
        entities=[user, partner, all_people, active_users],
        relations=[rel],
        interactions=[inter],
      ),
    ],
    options=@core.CompileOptions::strict(),
  )
  let plan = compiled.plan()
  for rec_name in ["User", "AllPeople", "ActiveUsers"] {
    let rp = plan.find_record_plan(rec_name).unwrap()
    assert_true(rp.redacted_secret_columns.contains("national_id"))
    assert_true(
      rp.pii_bindings.contains({
        column: "national_id",
        subject_kind: "User",
        subject_key_path: "id",
      }),
    )
  }
  let rp_rel = plan.find_record_plan("UserLink").unwrap()
  assert_true(rp_rel.redacted_secret_columns.contains("oauth_secret"))
  assert_true(
    rp_rel.pii_bindings.contains({
      column: "oauth_secret",
      subject_kind: "User",
      subject_key_path: "source",
    }),
  )
  let ip = plan.find_interaction_plan("register_user").unwrap()
  assert_true(ip.redacted_payload_items.contains("national_id"))
}

///|
test "REQ-05 compile-time: Schema::compile unconditionally rejects FieldSensitivity::Pii and SecretPii on pure DataBased derived properties" {
  let item = @core.Entity::new("OrderItem", properties=[
    @core.Property::string("owner_id"),
    @core.Property::int("qty"),
    @core.Property::string("label"),
  ])
  // 1. Inline DataBased Count with Pii -> ConflictingDeclaration
  let user_inline_count = @core.Entity::new("User", properties=[
    @core.Property::new(
      "item_count",
      @core.PropertyKind::Scalar(@core.ScalarType::Int),
      sensitivity=@core.FieldSensitivity::Pii(
        subject_kind="User",
        subject_key_path="id",
      ),
      computation=Some(
        @core.ComputationSpec::Count(
          @core.CountSpec::new(record_name="OrderItem"),
        ),
      ),
      join_key=Some(
        @core.JoinKeySpec::KeyEquiJoin(pairs=[
          @core.KeyEquiJoinPair::new(
            host_property="id",
            source_property="owner_id",
          ),
        ]),
      ),
    ),
  ])
  let mut err1 : @core.SchemaError? = None
  try {
    let _ = @core.Schema::compile([
      @core.SchemaModule::new("m_inline_count", entities=[
        user_inline_count, item,
      ]),
    ])
  } catch {
    e => err1 = Some(e)
  }
  assert_true(err1 is Some(@core.SchemaError::ConflictingDeclaration(..)))

  // 2. External ComputationBinding multi-column Lookup with SecretPii -> ConflictingDeclaration
  let profile = @core.Entity::new("Profile", properties=[
    @core.Property::string("email"),
    @core.Property::string("phone"),
  ])
  let account = @core.Entity::new("Account", properties=[
    @core.Property::string("profile_id"),
    @core.Property::string(
      "cached_email",
      nullable=true,
      sensitivity=@core.FieldSensitivity::SecretPii(
        subject_kind="Account",
        subject_key_path="id",
      ),
    ),
    @core.Property::string("cached_phone", nullable=true),
  ])
  let lookup_binding = @core.ComputationBinding::new(
    target=@core.BindingTarget::Properties(record="Account", properties=[
      "cached_email", "cached_phone",
    ]),
    spec=@core.ComputationSpec::Lookup(
      @core.LookupSpec::new(
        pointer_property="profile_id",
        target_entity="Profile",
        projections=[
          @core.LookupProjectionField::new(
            host_property="cached_email",
            target_property="email",
          ),
          @core.LookupProjectionField::new(
            host_property="cached_phone",
            target_property="phone",
          ),
        ],
      ),
    ),
  )
  let mut err2 : @core.SchemaError? = None
  try {
    let _ = @core.Schema::compile(
      [
        @core.SchemaModule::new("m_ext_lookup", entities=[profile, account], computation_bindings=[
          lookup_binding,
        ]),
      ],
      options=@core.CompileOptions::legacy_compat(),
    )
  } catch {
    e => err2 = Some(e)
  }
  assert_true(err2 is Some(@core.SchemaError::ConflictingDeclaration(..)))

  // 3. MergedEntity common_properties @pii over input entity DataBased derived column -> ConflictingDeclaration
  let base_a = @core.Entity::new("BaseA", properties=[
    @core.Property::new(
      "item_count",
      @core.PropertyKind::Scalar(@core.ScalarType::Int),
      computation=Some(
        @core.ComputationSpec::Count(
          @core.CountSpec::new(record_name="OrderItem"),
        ),
      ),
      join_key=Some(
        @core.JoinKeySpec::KeyEquiJoin(pairs=[
          @core.KeyEquiJoinPair::new(
            host_property="id",
            source_property="owner_id",
          ),
        ]),
      ),
    ),
  ])
  let base_b = @core.Entity::new("BaseB", properties=[
    @core.Property::int("item_count"),
  ])
  let merged_ab = @core.Entity::merged(
    "MergedAB",
    input_entities=["BaseA", "BaseB"],
    common_properties=[
      @core.Property::int(
        "item_count",
        sensitivity=@core.FieldSensitivity::Pii(
          subject_kind="BaseA",
          subject_key_path="id",
        ),
      ),
    ],
  )
  let mut err3 : @core.SchemaError? = None
  try {
    let _ = @core.Schema::compile([
      @core.SchemaModule::new("m_merged_pii", entities=[
        item, base_a, base_b, merged_ab,
      ]),
    ])
  } catch {
    e => err3 = Some(e)
  }
  assert_true(err3 is Some(@core.SchemaError::ConflictingDeclaration(..)))
}

///|
test "REQ-05 compile-time: allows @pii / @secret_pii on fact, RecordStateMachine, StateMachine, and ExternalProcess columns" {
  let ev = @core.Entity::new("JobEvent", properties=[
    @core.Property::string("job_id"),
    @core.Property::string("note"),
  ])
  let user = @core.Entity::new("User", properties=[
    @core.Property::string(
      "email",
      sensitivity=@core.FieldSensitivity::Pii(
        subject_kind="User",
        subject_key_path="id",
      ),
    ),
  ])
  let job = @core.Entity::new("Job", properties=[
    @core.Property::string("user_id"),
    @core.Property::string(
      "rsm_state",
      sensitivity=@core.FieldSensitivity::Pii(
        subject_kind="User",
        subject_key_path="user_id",
      ),
    ),
    @core.Property::string(
      "rsm_secret_note",
      nullable=true,
      sensitivity=@core.FieldSensitivity::SecretPii(
        subject_kind="User",
        subject_key_path="user_id",
      ),
    ),
    @core.Property::string(
      "sm_phase",
      sensitivity=@core.FieldSensitivity::Pii(
        subject_kind="User",
        subject_key_path="user_id",
      ),
      computation=Some(
        @core.ComputationSpec::StateMachine(
          @core.StateMachineSpec::new(
            states=[
              @core.StateNodeSpec::new("init"),
              @core.StateNodeSpec::new("done"),
            ],
            initial_state="init",
            transfers=[
              @core.StateTransferSpec::new(
                current="init",
                next="done",
                trigger_record="JobEvent",
                target_id_path="job_id",
              ),
            ],
          ),
        ),
      ),
    ),
    @core.Property::int("attempt_fence"),
    @core.Property::string(
      "ep_output_summary",
      nullable=true,
      sensitivity=@core.FieldSensitivity::SecretPii(
        subject_kind="User",
        subject_key_path="user_id",
      ),
    ),
  ])
  let rsm_binding = @core.ComputationBinding::new(
    target=@core.BindingTarget::Properties(record="Job", properties=[
      "rsm_state", "rsm_secret_note",
    ]),
    spec=@core.ComputationSpec::RecordStateMachine(
      @core.RecordStateMachineSpec::new(
        state_property="rsm_state",
        owned_properties=["rsm_secret_note"],
        states=[
          @core.StateNodeSpec::new("pending"),
          @core.StateNodeSpec::new("running"),
        ],
        initial_state="pending",
        transfers=[
          @core.RecordStateTransferSpec::new(
            current="pending",
            next="running",
            trigger_record="JobEvent",
            target_id_path="job_id",
          ),
        ],
      ),
    ),
  )
  let ep = @core.ExternalProcessSpec::new(
    name="job_runner",
    host_entity="Job",
    attempt_fence_property="attempt_fence",
    outbox_topic="jobs.run",
    state_property=Some("rsm_state"),
    trigger_state=Some("running"),
    on_completed=[
      @core.FieldPatchSpec::new(
        property="ep_output_summary",
        expr=@core.FieldPatchExpr::OutcomePath("summary"),
      ),
    ],
  )
  let compiled = @core.Schema::compile(
    [
      @core.SchemaModule::new(
        "m_allowed_pii",
        entities=[user, ev, job],
        computation_bindings=[rsm_binding],
        external_processes=[ep],
      ),
    ],
    options=@core.CompileOptions::strict(),
  )
  // Derived in general, but NOT pure DataBased derived!
  assert_true(compiled.is_derived_field("Job", "rsm_state"))
  assert_true(compiled.is_derived_field("Job", "rsm_secret_note"))
  assert_true(compiled.is_derived_field("Job", "sm_phase"))
  assert_true(compiled.is_derived_field("Job", "ep_output_summary"))
  assert_false(compiled.is_data_based_derived_field("Job", "rsm_state"))
  assert_false(compiled.is_data_based_derived_field("Job", "rsm_secret_note"))
  assert_false(compiled.is_data_based_derived_field("Job", "sm_phase"))
  assert_false(compiled.is_data_based_derived_field("Job", "ep_output_summary"))
  assert_false(compiled.is_data_based_derived_field("User", "email"))
}

///|
test "REQ-05 compile-time: CompileOptions::strict() enforces declared PII subject_kind entities while default() stays backward compatible" {
  let profile = @core.Entity::new("MemberProfile", properties=[
    @core.Property::string(
      "email",
      sensitivity=@core.FieldSensitivity::Pii(
        subject_kind="LogicalUser",
        subject_key_path="id",
      ),
    ),
  ])
  let spii_profile = @core.Entity::new("SecretProfile", properties=[
    @core.Property::string(
      "ssn",
      sensitivity=@core.FieldSensitivity::SecretPii(
        subject_kind="GhostAccount",
        subject_key_path="id",
      ),
    ),
  ])
  let inter_with_ghost_pii = @core.Interaction::public(
    name="submit_ghost",
    action=@core.Action::new("submit_ghost"),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "ssn",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
          sensitivity=@core.FieldSensitivity::SecretPii(
            subject_kind="GhostAccount",
            subject_key_path="id",
          ),
        ),
      ]),
    ),
  )

  // 1. Default & legacy_compat compile options accept logical (undeclared) subject_kind
  let _ = @core.Schema::compile([
    @core.SchemaModule::new("m_compat", entities=[profile, spii_profile]),
  ])
  assert_false(@core.CompileOptions::default().enforce_pii_subject_entities)
  assert_false(
    @core.CompileOptions::legacy_compat().enforce_pii_subject_entities,
  )
  assert_true(@core.CompileOptions::strict().enforce_pii_subject_entities)

  // 2. CompileOptions::strict() rejects undeclared subject_kind on Entity Pii
  let mut err_ent_pii : @core.SchemaError? = None
  try {
    let _ = @core.Schema::compile(
      [@core.SchemaModule::new("m_strict_ent_pii", entities=[profile])],
      options=@core.CompileOptions::strict(),
    )
  } catch {
    e => err_ent_pii = Some(e)
  }
  assert_true(
    err_ent_pii
    is Some(
      @core.SchemaError::UnknownReference(
        owner_kind="FieldSensitivity",
        ref_kind="Entity",
        ref_name="LogicalUser",
        ..
      ),
    ),
  )

  // 3. CompileOptions::new(enforce_pii_subject_entities=true) rejects undeclared subject_kind on Entity SecretPii
  let mut err_ent_spii : @core.SchemaError? = None
  try {
    let _ = @core.Schema::compile(
      [@core.SchemaModule::new("m_strict_ent_spii", entities=[spii_profile])],
      options=@core.CompileOptions::new(enforce_pii_subject_entities=true),
    )
  } catch {
    e => err_ent_spii = Some(e)
  }
  assert_true(
    err_ent_spii
    is Some(
      @core.SchemaError::UnknownReference(
        owner_kind="FieldSensitivity",
        ref_kind="Entity",
        ref_name="GhostAccount",
        ..
      ),
    ),
  )

  // 4. CompileOptions::strict() rejects undeclared subject_kind on Interaction PayloadItem
  let mut err_payload_spii : @core.SchemaError? = None
  try {
    let _ = @core.Schema::compile(
      [
        @core.SchemaModule::new("m_strict_payload", interactions=[
          inter_with_ghost_pii,
        ]),
      ],
      options=@core.CompileOptions::strict(),
    )
  } catch {
    e => err_payload_spii = Some(e)
  }
  assert_true(
    err_payload_spii
    is Some(
      @core.SchemaError::UnknownReference(
        owner_kind="FieldSensitivity",
        ref_kind="Entity",
        ref_name="GhostAccount",
        ..
      ),
    ),
  )
}
