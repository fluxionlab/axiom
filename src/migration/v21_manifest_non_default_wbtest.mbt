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
test "REQ-04/REQ-05 MigrationManifest BoolExp::FieldRef codec & non-default from_states/host_match/initial_state_rules (zero drift on defaults)" {
  // 1. BoolExp::FieldRef encode -> decode round-trip & extract_bool_exp_atom_keys
  let fr_exp = @core.BoolExp::and_(
    @core.BoolExp::field_ref(
      "retry_count",
      @core.ScalarCompareOp::Lt,
      "max_retries",
    ),
    @core.BoolExp::atom("active", @core.MatchOp::Eq(Json::boolean(true))),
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
    @core.BoolExp::atom("is_vip", @core.MatchOp::Eq(Json::boolean(true))),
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
