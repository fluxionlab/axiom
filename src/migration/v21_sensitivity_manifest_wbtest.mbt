///|
async fn run_sensitivity_manifest_migration_test(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  // 1. All-Public schema MUST omit `"sensitivity"` key from manifest JSON (zero model_hash drift!)
  let s_public = @core.Schema::compile([
    @core.SchemaModule::new("m_sens_v1", entities=[
      @core.Entity::new("Account", properties=[
        @core.Property::string("email"),
        @core.Property::string("token"),
      ]),
    ]),
  ])
  let engine = MigrationEngine::new()
  let m_public = engine.build_manifest(s_public)
  let public_json_str = m_public.to_canonical_json_string()
  assert_false(public_json_str.contains("\"sensitivity\""))
  assert_eq(m_public.entities[0].properties[0].sensitivity_json, None)
  assert_eq(m_public.entities[0].properties[1].sensitivity_json, None)

  // 2. Non-default sensitivities (Secret, Pii, SecretPii) encode into manifest JSON and round-trip cleanly
  let s_secret = @core.Schema::compile([
    @core.SchemaModule::new("m_sens_v2", entities=[
      @core.Entity::new("Account", properties=[
        @core.Property::string(
          "email",
          sensitivity=@core.FieldSensitivity::Pii(
            subject_kind="Account",
            subject_key_path="id",
          ),
        ),
        @core.Property::string(
          "token",
          sensitivity=@core.FieldSensitivity::Secret,
        ),
      ]),
    ]),
  ])
  let s_spii = @core.Schema::compile(
    [
      @core.SchemaModule::new("m_sens_v3", entities=[
        @core.Entity::new("Account", properties=[
          @core.Property::string(
            "email",
            sensitivity=@core.FieldSensitivity::Pii(
              subject_kind="Account",
              subject_key_path="id",
            ),
          ),
          @core.Property::string(
            "token",
            sensitivity=@core.FieldSensitivity::SecretPii(
              subject_kind="Account",
              subject_key_path="id",
            ),
          ),
        ]),
      ]),
    ],
    options=@core.CompileOptions::strict(),
  )
  let m_secret = engine.build_manifest(s_secret)
  let m_spii = engine.build_manifest(s_spii)
  assert_true(m_public.model_hash != m_secret.model_hash)
  assert_true(m_secret.model_hash != m_spii.model_hash)

  let spii_json_str = m_spii.to_canonical_json_string()
  assert_true(spii_json_str.contains("\"SecretPii\""))
  let round_tripped = migration_manifest_from_json_string(spii_json_str)
  assert_eq(round_tripped, m_spii)

  // 3. Live baseline + diff detection + online migrate Public -> Secret/Pii -> SecretPii
  let ctrl1 = @computations.new_controller(s_public, driver)
  ctrl1.setup()
  let _ = engine.create_migration_baseline(ctrl1)
  assert_eq(
    load_migration_manifest(driver).unwrap().model_hash,
    m_public.model_hash,
  )

  let ctrl2 = @computations.new_controller(s_secret, driver)
  let diff_1_2 = engine.generate_migration_diff(ctrl2)
  assert_true(
    diff_1_2.changes.contains(
      MigrationChange::Property(
        id="property:Account.token",
        change_type=ChangeType::Changed,
        data_context="property:Account.token",
        reason="property sensitivity changed",
      ),
    ),
  )
  let _ = engine.migrate(
    ctrl2,
    options=MigrationOptions::new(
      approved_diff=Some(approve_migration_diff(diff_1_2, [])),
    ),
  )
  assert_eq(
    load_migration_manifest(driver).unwrap().model_hash,
    m_secret.model_hash,
  )

  let ctrl3 = @computations.new_controller(s_spii, driver)
  let diff_2_3 = engine.generate_migration_diff(ctrl3)
  assert_true(
    diff_2_3.changes.contains(
      MigrationChange::Property(
        id="property:Account.token",
        change_type=ChangeType::Changed,
        data_context="property:Account.token",
        reason="property sensitivity changed",
      ),
    ),
  )
  let _ = engine.migrate(
    ctrl3,
    options=MigrationOptions::new(
      approved_diff=Some(approve_migration_diff(diff_2_3, [])),
    ),
  )
  assert_eq(
    load_migration_manifest(driver).unwrap().model_hash,
    m_spii.model_hash,
  )
}

///|
async test "migration: MigrationManifest omits Public sensitivity (zero hash drift) and tracks Secret/Pii/SecretPii diffs on SQLite & PostgreSQL" {
  let sqlite = @driver.SqliteDriver::open_memory()
  run_sensitivity_manifest_migration_test(sqlite)
  @driver.DatabaseDriver::close(sqlite)

  @driver.with_isolated_pg_db("v21_sens_manifest", async fn(pg) {
    run_sensitivity_manifest_migration_test(pg)
  })
}
