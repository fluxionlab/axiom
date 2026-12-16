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
