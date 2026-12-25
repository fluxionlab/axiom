///|
/// Axiom v2.1 MigrationManifest non-default encoding contract (zero hash drift on defaults):
/// - `auto_create_host=false` (default) is omitted from manifest JSON (zero hash drift);
///   `auto_create_host=true` is encoded into `args.auto_create_host` and deterministically
///   changes `model_hash`.
/// - `allow_implicit_cas_paths=false` (default) is omitted from manifest JSON;
///   `allow_implicit_cas_paths=true` is encoded into `args.allow_implicit_cas_paths`.
/// - `IndexSpec.skip_if_unsupported=false` (default) is omitted from `ManagedIndexManifest`
///   JSON; `skip_if_unsupported=true` is encoded and round-trips through JSON codecs.

///|
test "v2.1 MigrationManifest omits default auto_create_host and allow_implicit_cas_paths and encodes non-default true" {
  let src = @core.Entity::new("ManAcSrc", properties=[
    @core.Property::string("code"),
  ])
  let host = @core.Entity::new(
    "ManAcHost",
    properties=[
      @core.Property::string("code"),
      @core.Property::int("cnt", nullable=true),
      @core.Property::string("status", nullable=true),
      @core.Property::int("ver", nullable=true),
    ],
    identity=Some(@core.EntityIdentity::new("uk_man_ac", ["code"])),
  )
  let jk = @core.JoinKeySpec::equi_join([
    @core.KeyEquiJoinPair::new(host_property="code", source_property="code"),
  ])

  let build_schema = fn(
    auto_create : Bool,
    allow_implicit : Bool,
  ) -> @core.Schema raise @core.SchemaError {
    let rsm = @core.RecordStateMachineSpec::new(
      state_property="status",
      version_property=Some("ver"),
      states=[@core.StateNodeSpec::new("init")],
      initial_state="init",
      transfers=[],
      allow_implicit_cas_paths=allow_implicit,
    )
    @core.Schema::compile([
      @core.SchemaModule::new("man_ac_mod", entities=[src, host], computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("man_cnt"),
          target=@core.BindingTarget::Property(
            record="ManAcHost",
            property="cnt",
          ),
          spec=@core.ComputationSpec::Count(
            @core.CountSpec::new(record_name="ManAcSrc"),
          ),
          join_key=Some(jk),
          auto_create_host=auto_create,
        ),
        @core.ComputationBinding::new(
          id=Some("man_rsm"),
          target=@core.BindingTarget::Properties(record="ManAcHost", properties=[
            "status", "ver",
          ]),
          spec=@core.ComputationSpec::RecordStateMachine(rsm),
        ),
      ]),
    ])
  }

  let m_default = build_migration_manifest(build_schema(false, false))
  let m_default_json = m_default.to_canonical_json_string()
  assert_false(m_default_json.contains("auto_create_host"))
  assert_false(m_default_json.contains("allow_implicit_cas_paths"))

  let m_auto = build_migration_manifest(build_schema(true, false))
  let m_auto_json = m_auto.to_canonical_json_string()
  assert_true(m_auto_json.contains("\"auto_create_host\":true"))
  assert_false(m_auto_json.contains("allow_implicit_cas_paths"))
  assert_true(m_auto.model_hash != m_default.model_hash)

  let m_exempt = build_migration_manifest(build_schema(false, true))
  let m_exempt_json = m_exempt.to_canonical_json_string()
  assert_false(m_exempt_json.contains("auto_create_host"))
  assert_true(m_exempt_json.contains("\"allow_implicit_cas_paths\":true"))
  assert_true(m_exempt.model_hash != m_default.model_hash)
}

///|
test "MigrationManifest BoolExp::FieldRef codec & non-default from_states/host_match/initial_state_rules (zero drift on defaults)" {
  // 1. BoolExp::FieldRef encode -> decode round-trip & extract_bool_exp_atom_keys
  let fr_exp = @core.BoolExp::and_(
    @core.BoolExp::field_ref(
      "retry_count",
      @core.ScalarCompareOp::Lt,
      "max_retries",
    ),
    @core.BoolExp::atom("active", @core.MatchOp::eq(Json::boolean(true))),
  )
  let fr_json = encode_bool_exp(fr_exp)
  let fr_str = canonical_json_stringify(fr_json)
  assert_true(fr_str.contains("\"tag\":\"FieldRef\""))
  assert_true(fr_str.contains("\"lhs\":\"retry_count\""))
  assert_true(fr_str.contains("\"op\":\"Lt\""))
  assert_true(fr_str.contains("\"rhs\":\"max_retries\""))
  let decoded = decode_bool_exp_json(fr_json)
  assert_eq(decoded, fr_exp)
  let keys : Array[String] = []
  extract_bool_exp_atom_keys(fr_json, keys)
  assert_eq(keys, ["retry_count", "max_retries", "active"])

  // 2. RecordStateTransferSpec / RecordStateMachineSpec non-default encoding & zero drift on defaults
  let job = @core.Entity::new("ManMealyJob", properties=[
    @core.Property::string("status", nullable=false),
    @core.Property::int("retry_count"),
    @core.Property::int("max_retries"),
    @core.Property::boolean("is_vip"),
    @core.Property::int("ver", nullable=false),
  ])
  let evt = @core.Entity::new("ManMealyEvt", properties=[
    @core.Property::string("job_id"),
  ])
  let states = [
    @core.StateNodeSpec::new("pending"),
    @core.StateNodeSpec::new("vip"),
    @core.StateNodeSpec::new("running"),
    @core.StateNodeSpec::new("done"),
  ]

  let build_mealy_schema = fn(
    from_states : Array[String],
    host_match : @core.BoolExp?,
    initial_state_rules : Array[(@core.BoolExp, String)],
  ) -> @core.Schema raise @core.SchemaError {
    let tr = @core.RecordStateTransferSpec::new(
      current="pending",
      from_states~,
      next="done",
      trigger_record="ManMealyEvt",
      target_id_path="job_id",
      host_match~,
    )
    let rsm = @core.RecordStateMachineSpec::new(
      state_property="status",
      version_property=Some("ver"),
      states~,
      initial_state="pending",
      initial_state_rules~,
      transfers=[tr],
    )
    @core.Schema::compile([
      @core.SchemaModule::new("man_mealy_mod", entities=[job, evt], computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("man_mealy_rsm"),
          target=@core.BindingTarget::Properties(record="ManMealyJob", properties=[
            "status", "ver",
          ]),
          spec=@core.ComputationSpec::RecordStateMachine(rsm),
        ),
      ]),
    ])
  }

  let m_base = build_migration_manifest(build_mealy_schema([], None, []))
  let base_json = m_base.to_canonical_json_string()
  assert_false(base_json.contains("from_states"))
  assert_false(base_json.contains("host_match"))
  assert_false(base_json.contains("initial_state_rules"))

  // Non-default from_states: encoded & changes hash; set-order normalized
  let m_from_a = build_migration_manifest(
    build_mealy_schema(["pending", "running"], None, []),
  )
  let m_from_b = build_migration_manifest(
    build_mealy_schema(["running", "pending"], None, []),
  )
  assert_true(m_from_a.to_canonical_json_string().contains("\"from_states\""))
  assert_true(m_from_a.model_hash != m_base.model_hash)
  assert_eq(m_from_a.model_hash, m_from_b.model_hash)

  // Non-default host_match with FieldRef: encoded & changes hash
  let m_hm = build_migration_manifest(
    build_mealy_schema(
      [],
      Some(
        @core.BoolExp::field_ref(
          "retry_count",
          @core.ScalarCompareOp::Lt,
          "max_retries",
        ),
      ),
      [],
    ),
  )
  let hm_json = m_hm.to_canonical_json_string()
  assert_true(hm_json.contains("\"host_match\""))
  assert_true(hm_json.contains("\"tag\":\"FieldRef\""))
  assert_true(m_hm.model_hash != m_base.model_hash)

  // Non-default initial_state_rules: encoded in order & changes hash (order sensitive)
  let r1 = (
    @core.BoolExp::atom("is_vip", @core.MatchOp::eq(Json::boolean(true))),
    "vip",
  )
  let r2 = (
    @core.BoolExp::field_ref(
      "retry_count",
      @core.ScalarCompareOp::Gte,
      "max_retries",
    ),
    "running",
  )
  let m_rules_12 = build_migration_manifest(
    build_mealy_schema([], None, [r1, r2]),
  )
  let m_rules_21 = build_migration_manifest(
    build_mealy_schema([], None, [r2, r1]),
  )
  assert_true(
    m_rules_12.to_canonical_json_string().contains("\"initial_state_rules\""),
  )
  assert_true(m_rules_12.model_hash != m_base.model_hash)
  assert_true(m_rules_12.model_hash != m_rules_21.model_hash)
}

///|
test "MigrationManifest ExternalProcessSpec co_owned_properties and settle_host_match non-default encoding" {
  let job = @core.Entity::new("ManEpJob", properties=[
    @core.Property::string("status", nullable=true),
    @core.Property::int(
      "attempt_fence",
      default_value=Some(@core.DefaultValueSpec::literal(Json::number(0.0))),
    ),
    @core.Property::string("result_url", nullable=true),
    @core.Property::string("review_note", nullable=true),
    @core.Property::boolean(
      "manual_locked",
      default_value=Some(@core.DefaultValueSpec::literal(Json::boolean(false))),
    ),
    @core.Property::int(
      "applied_rev",
      default_value=Some(@core.DefaultValueSpec::literal(Json::number(0.0))),
    ),
    @core.Property::int(
      "target_rev",
      default_value=Some(@core.DefaultValueSpec::literal(Json::number(1.0))),
    ),
  ])

  let build_ep_schema = fn(
    co_owned : Array[String],
    settle_match : @core.BoolExp?,
  ) -> @core.Schema raise @core.SchemaError {
    let ep = @core.ExternalProcessSpec::new(
      name="man_render_ep",
      host_entity="ManEpJob",
      attempt_fence_property="attempt_fence",
      outbox_topic="man.render",
      state_property=Some("status"),
      trigger_state=Some("running"),
      on_completed=[
        @core.FieldPatchSpec::new(
          property="status",
          expr=@core.FieldPatchExpr::literal(Json::string("completed")),
        ),
        @core.FieldPatchSpec::new(
          property="result_url",
          expr=@core.FieldPatchExpr::OutcomePath("url"),
        ),
      ],
      co_owned_properties=co_owned,
      settle_host_match=settle_match,
    )
    @core.Schema::compile([
      @core.SchemaModule::new("man_ep_mod", entities=[job], external_processes=[
        ep,
      ]),
    ])
  }

  // Defaults omit co_owned_properties and settle_host_match completely (zero hash drift)
  let m_default = build_migration_manifest(build_ep_schema([], None))
  let default_json = m_default.to_canonical_json_string()
  assert_false(default_json.contains("co_owned_properties"))
  assert_false(default_json.contains("settle_host_match"))

  // Non-default co_owned_properties: sorted & deduplicated deterministically, changes hash
  let m_co_a = build_migration_manifest(
    build_ep_schema(["review_note", "result_url", "review_note"], None),
  )
  let m_co_b = build_migration_manifest(
    build_ep_schema(["result_url", "review_note"], None),
  )
  let co_json = m_co_a.to_canonical_json_string()
  assert_true(
    co_json.contains("\"co_owned_properties\":[\"result_url\",\"review_note\"]"),
  )
  assert_false(co_json.contains("settle_host_match"))
  assert_true(m_co_a.model_hash != m_default.model_hash)
  assert_eq(m_co_a.model_hash, m_co_b.model_hash)
  assert_true(
    m_co_a.external_processes[0].signature !=
    m_default.external_processes[0].signature,
  )

  // Non-default settle_host_match (including BoolExp::FieldRef): encoded & changes hash
  let sm_a = @core.BoolExp::and_(
    @core.BoolExp::atom(
      "manual_locked",
      @core.MatchOp::eq(Json::boolean(false)),
    ),
    @core.BoolExp::field_ref(
      "applied_rev",
      @core.ScalarCompareOp::Lt,
      "target_rev",
    ),
  )
  let sm_b = @core.BoolExp::atom(
    "manual_locked",
    @core.MatchOp::eq(Json::boolean(false)),
  )
  let m_sm_a = build_migration_manifest(build_ep_schema([], Some(sm_a)))
  let m_sm_b = build_migration_manifest(build_ep_schema([], Some(sm_b)))
  let sm_a_json = m_sm_a.to_canonical_json_string()
  assert_true(sm_a_json.contains("\"settle_host_match\""))
  assert_true(sm_a_json.contains("\"tag\":\"FieldRef\""))
  assert_false(sm_a_json.contains("co_owned_properties"))
  assert_true(m_sm_a.model_hash != m_default.model_hash)
  assert_true(m_sm_a.model_hash != m_sm_b.model_hash)

  // Combined round-trip through MigrationManifest JSON codec
  let m_both = build_migration_manifest(
    build_ep_schema(["result_url"], Some(sm_a)),
  )
  let decoded = migration_manifest_from_json(m_both.to_json())
  assert_eq(decoded, m_both)
}

///|
test "MigrationManifest omits default interactions and deterministically encodes InteractionVisibility::Internal and auto_erase_subject" {
  let build_inter_schema = fn(
    vis : @core.InteractionVisibility,
    auto_erase : @core.AutoEraseSubjectSpec?,
  ) -> @core.Schema raise @core.SchemaError {
    let user = @core.Entity::new("User", properties=[
      @core.Property::string(
        "email",
        sensitivity=@core.FieldSensitivity::Pii(
          subject_kind="User",
          subject_key_path="id",
        ),
      ),
    ])
    let conds : @core.Conditions? = match vis {
      @core.InteractionVisibility::Protected =>
        Some(
          @core.Conditions::single(
            @core.Condition::new("auth", handler_name=Some("check_auth")),
          ),
        )
      @core.InteractionVisibility::Public
      | @core.InteractionVisibility::Internal => None
    }
    let inter = @core.Interaction::new(
      name="ManageAccount",
      action=@core.Action::new("ManageAccount", kind=@core.ActionKind::Delete),
      conditions=conds,
      visibility=vis,
      auto_erase_subject=auto_erase,
    )
    @core.Schema::compile([
      @core.SchemaModule::new("man_inter_mod", entities=[user], interactions=[
        inter,
      ]),
    ])
  }

  // Defaults (Public or Protected, auto_erase_subject = None) omit "interactions" completely (zero hash drift)
  let m_pub = build_migration_manifest(
    build_inter_schema(@core.InteractionVisibility::Public, None),
  )
  let pub_json = m_pub.to_canonical_json_string()
  assert_eq(m_pub.interactions.length(), 0)
  assert_false(pub_json.contains("\"interactions\""))
  assert_false(pub_json.contains("auto_erase_subject"))

  let m_prot = build_migration_manifest(
    build_inter_schema(@core.InteractionVisibility::Protected, None),
  )
  let prot_json = m_prot.to_canonical_json_string()
  assert_eq(m_prot.interactions.length(), 0)
  assert_false(prot_json.contains("\"interactions\""))

  // Non-default InteractionVisibility::Internal is encoded as "Internal" and changes model_hash
  let m_int = build_migration_manifest(
    build_inter_schema(@core.InteractionVisibility::Internal, None),
  )
  let int_json = m_int.to_canonical_json_string()
  assert_eq(m_int.interactions.length(), 1)
  assert_eq(m_int.interactions[0].visibility, Some("Internal"))
  assert_true(m_int.interactions[0].auto_erase_subject_json is None)
  assert_true(int_json.contains("\"visibility\":\"Internal\""))
  assert_false(int_json.contains("auto_erase_subject"))
  assert_true(m_int.model_hash != m_pub.model_hash)

  // Non-default auto_erase_subject (Erase vs Pseudonymize) changes model_hash deterministically
  let ae_erase = @core.AutoEraseSubjectSpec::new(
    subject_kind="User",
    subject_id_path="user_id",
    mode=@core.AutoEraseMode::Erase,
  )
  let ae_pseudo = @core.AutoEraseSubjectSpec::new(
    subject_kind="User",
    subject_id_path="user_id",
    mode=@core.AutoEraseMode::Pseudonymize("[ANON]"),
  )
  let m_erase = build_migration_manifest(
    build_inter_schema(@core.InteractionVisibility::Public, Some(ae_erase)),
  )
  let m_pseudo = build_migration_manifest(
    build_inter_schema(@core.InteractionVisibility::Public, Some(ae_pseudo)),
  )
  let erase_json = m_erase.to_canonical_json_string()
  let pseudo_json = m_pseudo.to_canonical_json_string()
  assert_true(erase_json.contains("\"auto_erase_subject\""))
  assert_true(erase_json.contains("\"tag\":\"Erase\""))
  assert_true(pseudo_json.contains("\"tag\":\"Pseudonymize\""))
  assert_true(pseudo_json.contains("\"[ANON]\""))
  assert_true(m_erase.model_hash != m_pub.model_hash)
  assert_true(m_pseudo.model_hash != m_erase.model_hash)

  // Combined Internal + auto_erase_subject round-trips cleanly through JSON codec
  let m_both = build_migration_manifest(
    build_inter_schema(@core.InteractionVisibility::Internal, Some(ae_pseudo)),
  )
  assert_true(m_both.model_hash != m_int.model_hash)
  assert_true(m_both.model_hash != m_pseudo.model_hash)
  let decoded = migration_manifest_from_json(m_both.to_json())
  assert_eq(decoded, m_both)
}

///|
test "MigrationManifest TransferCasGuard omits default Inherit (zero hash drift) and deterministically encodes non-default guards" {
  let job = @core.Entity::new("ManGuardJob", properties=[
    @core.Property::string("status", nullable=true),
    @core.Property::int("ver", nullable=true),
    @core.Property::int("fence", nullable=true),
  ])
  let evt = @core.Entity::new("ManGuardEvt", properties=[
    @core.Property::string("job_id"),
  ])

  let build_guard_schema = fn(
    vg : @core.TransferCasGuard,
    fg : @core.TransferCasGuard,
  ) -> @core.Schema raise @core.SchemaError {
    let tr = @core.RecordStateTransferSpec::new(
      current="pending",
      next="done",
      trigger_record="ManGuardEvt",
      target_id_path="job_id",
      version_guard=vg,
      fence_guard=fg,
    )
    let rsm = @core.RecordStateMachineSpec::new(
      state_property="status",
      version_property=Some("ver"),
      expected_version_path=Some("payload.ver"),
      fence_property=Some("fence"),
      expected_fence_path=Some("payload.fence"),
      states=[
        @core.StateNodeSpec::new("pending"),
        @core.StateNodeSpec::new("done"),
      ],
      initial_state="pending",
      transfers=[tr],
    )
    @core.Schema::compile([
      @core.SchemaModule::new(
        "man_guard_mod",
        entities=[job, evt],
        external_processes=[
          @core.ExternalProcessSpec::new(
            name="man_guard_attempts",
            host_entity="ManGuardJob",
            attempt_fence_property="fence",
            outbox_topic="man_guard_attempts",
          ),
        ],
        computation_bindings=[
          @core.ComputationBinding::new(
            id=Some("man_guard_rsm"),
            target=@core.BindingTarget::Properties(record="ManGuardJob", properties=[
              "status", "ver",
            ]),
            spec=@core.ComputationSpec::RecordStateMachine(rsm),
          ),
        ],
      ),
    ])
  }

  // Default Inherit on both guards omits version_guard & fence_guard completely
  let m_default = build_migration_manifest(
    build_guard_schema(
      @core.TransferCasGuard::Inherit,
      @core.TransferCasGuard::Inherit,
    ),
  )
  let default_json = m_default.to_canonical_json_string()
  assert_false(default_json.contains("version_guard"))
  assert_false(default_json.contains("fence_guard"))

  // Non-default version_guard = HostSnapshot
  let m_v_snap = build_migration_manifest(
    build_guard_schema(
      @core.TransferCasGuard::HostSnapshot,
      @core.TransferCasGuard::Inherit,
    ),
  )
  let v_snap_json = m_v_snap.to_canonical_json_string()
  assert_true(
    v_snap_json.contains("\"version_guard\":{\"tag\":\"HostSnapshot\"}"),
  )
  assert_false(v_snap_json.contains("fence_guard"))
  assert_true(m_v_snap.model_hash != m_default.model_hash)

  // Non-default version_guard = RequirePath(...)
  let m_v_req_a = build_migration_manifest(
    build_guard_schema(
      @core.TransferCasGuard::RequirePath("payload.ver_a"),
      @core.TransferCasGuard::Inherit,
    ),
  )
  let m_v_req_b = build_migration_manifest(
    build_guard_schema(
      @core.TransferCasGuard::RequirePath("payload.ver_b"),
      @core.TransferCasGuard::Inherit,
    ),
  )
  let v_req_a_json = m_v_req_a.to_canonical_json_string()
  assert_true(
    v_req_a_json.contains(
      "\"version_guard\":{\"path\":\"payload.ver_a\",\"tag\":\"RequirePath\"}",
    ),
  )
  assert_false(v_req_a_json.contains("fence_guard"))
  assert_true(m_v_req_a.model_hash != m_default.model_hash)
  assert_true(m_v_req_a.model_hash != m_v_snap.model_hash)
  assert_true(m_v_req_a.model_hash != m_v_req_b.model_hash)

  // Non-default fence_guard = HostSnapshot vs RequirePath(...)
  let m_f_snap = build_migration_manifest(
    build_guard_schema(
      @core.TransferCasGuard::Inherit,
      @core.TransferCasGuard::HostSnapshot,
    ),
  )
  let m_f_req = build_migration_manifest(
    build_guard_schema(
      @core.TransferCasGuard::Inherit,
      @core.TransferCasGuard::RequirePath("payload.gen_fence"),
    ),
  )
  let f_snap_json = m_f_snap.to_canonical_json_string()
  let f_req_json = m_f_req.to_canonical_json_string()
  assert_false(f_snap_json.contains("version_guard"))
  assert_true(
    f_snap_json.contains("\"fence_guard\":{\"tag\":\"HostSnapshot\"}"),
  )
  assert_true(
    f_req_json.contains(
      "\"fence_guard\":{\"path\":\"payload.gen_fence\",\"tag\":\"RequirePath\"}",
    ),
  )
  assert_true(m_f_snap.model_hash != m_default.model_hash)
  assert_true(m_f_req.model_hash != m_default.model_hash)
  assert_true(m_f_req.model_hash != m_f_snap.model_hash)

  // Both guards non-default: deterministic across repeated builds and JSON round-trip
  let m_both_1 = build_migration_manifest(
    build_guard_schema(
      @core.TransferCasGuard::HostSnapshot,
      @core.TransferCasGuard::RequirePath("payload.gen_fence"),
    ),
  )
  let m_both_2 = build_migration_manifest(
    build_guard_schema(
      @core.TransferCasGuard::HostSnapshot,
      @core.TransferCasGuard::RequirePath("payload.gen_fence"),
    ),
  )
  assert_eq(m_both_1.model_hash, m_both_2.model_hash)
  assert_true(m_both_1.model_hash != m_v_snap.model_hash)
  assert_true(m_both_1.model_hash != m_f_req.model_hash)
  let decoded_both = migration_manifest_from_json(m_both_1.to_json())
  assert_eq(decoded_both, m_both_1)
}
