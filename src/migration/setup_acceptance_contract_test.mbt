///|
priv struct FailingInitHandle {
  comp_id : String
  global_key : String
  should_fail : Bool
}

///|
impl @runtime.ComputationHandle for FailingInitHandle with fn id(self) {
  self.comp_id
}

///|
impl @runtime.ComputationHandle for FailingInitHandle with fn target(self) {
  @runtime.ComputationTarget::Global(self.global_key)
}

///|
impl @runtime.ComputationHandle for FailingInitHandle with fn kind(_self) {
  @runtime.ComputationKind::DataBased
}

///|
impl @runtime.ComputationHandle for FailingInitHandle with fn data_dep_sources(
  _self,
) {
  []
}

///|
impl @runtime.ComputationHandle for FailingInitHandle with fn event_dep_sources(
  _self,
) {
  []
}

///|
impl @runtime.ComputationHandle for FailingInitHandle with fn plan_incremental(
  _self,
  _ev,
) {
  @runtime.IncrementalPlan::Skip("none")
}

///|
impl @runtime.ComputationHandle for FailingInitHandle with fn resolve_target_ids(
  _self,
  _ctx,
  _ev,
) {
  []
}

///|
impl @runtime.ComputationHandle for FailingInitHandle with fn compute_full(
  self,
  _ctx,
  _host_id,
) {
  if self.should_fail {
    raise @runtime.RuntimeError::ComputationFailed(
      computation=self.comp_id,
      message="injected init failure",
    )
  }
  @runtime.ComputationOutput::Value(@driver.SqlValue::Int(42L))
}

///|
impl @runtime.ComputationHandle for FailingInitHandle with fn compute_incremental(
  self,
  ctx,
  _ev,
  host_id,
  _last_val,
) {
  @runtime.ComputationHandle::compute_full(self, ctx, host_id)
}

///|
impl @runtime.ComputationHandle for FailingInitHandle with fn apply_event(
  _self,
  _ctx,
  _ev,
  _host_id,
  _last_val,
) {
  @runtime.ComputationOutput::Skip
}

///|
fn make_v1_schema() -> @core.Schema raise @core.SchemaError {
  let user = @core.Entity::new(
    "User",
    properties=[
      @core.Property::string("email", nullable=false),
      @core.Property::string("status"),
    ],
    identity=Some(@core.EntityIdentity::new("user_email_id", ["email"])),
    constraints=[
      @core.UniqueConstraint::new(
        "active_email_uq",
        ["email"],
        where_clause=Some(
          @core.BoolExp::atom(
            "status",
            @core.MatchOp::Eq(Json::string("active")),
          ),
        ),
      ),
    ],
    non_null_constraints=[@core.NonNullConstraint::new("email_nn", "email")],
  )
  @core.Schema::new(entities=[user])
}

///|
fn make_v2_compatible_schema() -> @core.Schema raise @core.SchemaError {
  let user = @core.Entity::new(
    "User",
    properties=[
      @core.Property::string("email", nullable=false),
      @core.Property::string("status"),
      @core.Property::string("bio", nullable=true),
    ],
    identity=Some(@core.EntityIdentity::new("user_email_id", ["email"])),
    constraints=[
      @core.UniqueConstraint::new(
        "active_email_uq",
        ["email"],
        where_clause=Some(
          @core.BoolExp::atom(
            "status",
            @core.MatchOp::Eq(Json::string("active")),
          ),
        ),
      ),
    ],
    non_null_constraints=[@core.NonNullConstraint::new("email_nn", "email")],
  )
  let audit = @core.Entity::new("AuditNote", properties=[
    @core.Property::string("body"),
  ])
  @core.Schema::new(entities=[user, audit])
}

///|
fn make_v3_compatible_schema() -> @core.Schema raise @core.SchemaError {
  let user = @core.Entity::new(
    "User",
    properties=[
      @core.Property::string("email", nullable=false),
      @core.Property::string("status"),
      @core.Property::string("bio", nullable=true),
      @core.Property::string("nickname", nullable=true),
    ],
    identity=Some(@core.EntityIdentity::new("user_email_id", ["email"])),
    constraints=[
      @core.UniqueConstraint::new(
        "active_email_uq",
        ["email"],
        where_clause=Some(
          @core.BoolExp::atom(
            "status",
            @core.MatchOp::Eq(Json::string("active")),
          ),
        ),
      ),
    ],
    non_null_constraints=[@core.NonNullConstraint::new("email_nn", "email")],
  )
  let audit = @core.Entity::new("AuditNote", properties=[
    @core.Property::string("body"),
  ])
  @core.Schema::new(entities=[user, audit])
}

///|
async fn run_setup_acceptance_suite(driver : &@driver.DatabaseDriver) -> Unit {
  let engine = @migration.MigrationEngine::new()
  let v1 = make_v1_schema()
  let v2 = make_v2_compatible_schema()
  let v3 = make_v3_compatible_schema()
  let m1 = engine.build_manifest(v1)
  let m2 = engine.build_manifest(v2)
  let m3 = engine.build_manifest(v3)
  assert_true(m1.model_hash != m2.model_hash)
  assert_true(m2.model_hash != m3.model_hash)

  // 1. Mid-install failure raises InstallFailed (NOT MigrationBaseline), and retry Install succeeds
  let init_schema = @core.Schema::new(
    entities=[
      @core.Entity::new("BootItem", properties=[@core.Property::string("title")]),
    ],
    dictionaries=[@core.RealDictionary::new("bootVal", @core.ScalarType::Int)],
  )
  let ctrl_fail = @runtime.Controller::new(init_schema, driver)
  ctrl_fail.register_computation(
    (
      { comp_id: "global:bootVal", global_key: "bootVal", should_fail: true, } :
      FailingInitHandle),
  )
  let mut saw_install_failed = false
  try {
    let _ = engine.setup(
      ctrl_fail,
      options=@migration.SetupMigrationOptions::install(),
    )
  } catch {
    @migration.MigrationError::InstallFailed(..) => saw_install_failed = true
    _ => ()
  }
  assert_true(saw_install_failed)

  // Tables exist without manifest -> attach MUST raise MigrationBaseline
  let ctrl_attach_pre = @runtime.Controller::new(init_schema, driver)
  let mut saw_baseline_err = false
  try {
    let _ = engine.setup(
      ctrl_attach_pre,
      options=@migration.SetupMigrationOptions::attach(),
    )
  } catch {
    @migration.MigrationError::MigrationBaseline(..) => saw_baseline_err = true
    _ => ()
  }
  assert_true(saw_baseline_err)

  // Retry install after fixing failing computation -> succeeds and writes manifest
  let ctrl_ok = @runtime.Controller::new(init_schema, driver)
  ctrl_ok.register_computation(
    (
      { comp_id: "global:bootVal", global_key: "bootVal", should_fail: false, } :
      FailingInitHandle),
  )
  let res_install = engine.setup(
    ctrl_ok,
    options=@migration.SetupMigrationOptions::install(),
  )
  assert_true(res_install.installed)
  assert_eq(
    ctrl_ok.get_global_value("bootVal"),
    Some(@driver.SqlValue::Int(42L)),
  )

  // Exact idempotent attach preserves state
  let ctrl_exact = @runtime.Controller::new(init_schema, driver)
  ctrl_exact.register_computation(
    (
      { comp_id: "global:bootVal", global_key: "bootVal", should_fail: false, } :
      FailingInitHandle),
  )
  let res_exact = engine.setup(
    ctrl_exact,
    options=@migration.SetupMigrationOptions::attach(),
  )
  assert_false(res_exact.installed)
  assert_eq(res_exact.mode, Some(@migration.SetupManifestMode::Exact))

  // Clean up boot tables to test v1 -> v2 -> v3 read-compatibility cleanly
  let d = driver.dialect()
  let _ = driver.execute(
    "DROP TABLE IF EXISTS " + d.quote_identifier("BootItem"),
    [],
  )
  let _ = driver.execute(
    "DROP TABLE IF EXISTS " +
    d.quote_identifier(@migration.migration_manifest_table_name),
    [],
  )
  let _ = driver.execute(
    "DROP TABLE IF EXISTS " +
    d.quote_identifier(@storage.real_dictionary_table_name),
    [],
  )
  let _ = driver.execute(
    "DROP TABLE IF EXISTS " +
    d.quote_identifier(@storage.dispatch_idempotency_table_name),
    [],
  )

  // 2. Existing tables without manifest -> create_migration_baseline recovers cleanly
  let ctrl_v2_raw = @runtime.Controller::new(v2, driver)
  ctrl_v2_raw.setup()
  let u1_fields : Map[String, @driver.SqlValue] = Map([])
  u1_fields.set("email", @driver.SqlValue::Text("alice@example.com"))
  u1_fields.set("status", @driver.SqlValue::Text("active"))
  u1_fields.set("bio", @driver.SqlValue::Text("hello"))
  let _ = ctrl_v2_raw.create_fact("User", u1_fields)

  let mut saw_legacy_baseline = false
  try {
    let _ = engine.setup(@runtime.Controller::new(v2, driver))
  } catch {
    @migration.MigrationError::MigrationBaseline(..) =>
      saw_legacy_baseline = true
    _ => ()
  }
  assert_true(saw_legacy_baseline)

  let baseline_v2 = engine.create_migration_baseline(
    @runtime.Controller::new(v2, driver),
  )
  assert_eq(baseline_v2.model_hash, m2.model_hash)

  // 3. Single-hop non-chaining compatibleFrom: v1 attaches to v2 as DeclaredCompatible
  let m2_decl = @migration.declare_migration_compatibility(m2, m1, {
    from_model_hash: m1.model_hash,
    compatible: true,
    reasons: [],
  })
  assert_eq(m2_decl.compatible_from, Some([m1.model_hash]))
  @migration.save_migration_manifest(driver, m2_decl, 1700000001000L)

  // v1 code attaches to v2 database without accept_model_hashes -> DeclaredCompatible
  let ctrl_v1_on_v2 = @runtime.Controller::new(v1, driver)
  let res_decl = engine.setup(ctrl_v1_on_v2)
  assert_eq(
    res_decl.mode,
    Some(@migration.SetupManifestMode::DeclaredCompatible),
  )
  let read_users = ctrl_v1_on_v2.find_records("User")
  assert_eq(read_users.length(), 1)
  assert_eq(
    read_users[0].get("email"),
    Some(@driver.SqlValue::Text("alice@example.com")),
  )

  // Also test MigrationSetupHook integration via Controller::register_setup_hook + setup_with_mode
  let ctrl_v1_hook = @runtime.Controller::new(v1, driver)
  let hook = engine.as_setup_hook()
  ctrl_v1_hook.register_setup_hook(hook)
  ctrl_v1_hook.setup_with_mode(@runtime.SetupMode::Attach)
  assert_eq(
    hook.last_mode(),
    Some(@migration.SetupManifestMode::DeclaredCompatible),
  )
  assert_eq(ctrl_v1_hook.find_records("User").length(), 1)

  // Non-chaining check: declare v3 compatible from v2 only -> v1 MUST be rejected by default
  let _ = driver.execute(
    "ALTER TABLE " +
    d.quote_identifier("User") +
    " ADD COLUMN " +
    d.quote_identifier("nickname") +
    " TEXT",
    [],
  )
  let m3_decl = @migration.declare_migration_compatibility(m3, m2_decl, {
    from_model_hash: m2_decl.model_hash,
    compatible: true,
    reasons: [],
  })
  assert_eq(m3_decl.compatible_from, Some([m2_decl.model_hash]))
  // Same-hash reconciliation preserves compatible_from
  let m3_same = @migration.declare_migration_compatibility(m3, m3_decl, {
    from_model_hash: m3_decl.model_hash,
    compatible: true,
    reasons: [],
  })
  assert_eq(m3_same.compatible_from, Some([m2_decl.model_hash]))
  @migration.save_migration_manifest(driver, m3_decl, 1700000002000L)

  // v2 attaches to v3 as DeclaredCompatible
  let res_v2_on_v3 = engine.setup(@runtime.Controller::new(v2, driver))
  assert_eq(
    res_v2_on_v3.mode,
    Some(@migration.SetupManifestMode::DeclaredCompatible),
  )

  // v1 on v3 MUST fail with ManifestMismatch (compatibleFrom does not chain!)
  let mut saw_no_chain = false
  try {
    let _ = engine.setup(@runtime.Controller::new(v1, driver))
  } catch {
    @migration.MigrationError::ManifestMismatch(
      database_model_hash~,
      declared_model_hash~,
      ..
    ) =>
      saw_no_chain = database_model_hash == m3.model_hash &&
        declared_model_hash == m1.model_hash
    _ => ()
  }
  assert_true(saw_no_chain)

  // 4. Explicit accept_model_hashes admits v1 on v3 as Accepted
  let res_accepted = engine.setup(
    @runtime.Controller::new(v1, driver),
    options=@migration.SetupMigrationOptions::attach(accept_model_hashes=[
      m2.model_hash,
      m3.model_hash,
    ]),
  )
  assert_eq(res_accepted.mode, Some(@migration.SetupManifestMode::Accepted))

  // 5. Live catalog SchemaSupersetError: extra managed constraint installed outside v1
  let extra_idx_name = @storage.managed_unique_index_name(
    "User",
    "extra_status_uq",
    ["status"],
  )
  let _ = driver.execute(
    "CREATE UNIQUE INDEX " +
    d.quote_identifier(extra_idx_name) +
    " ON " +
    d.quote_identifier("User") +
    " (" +
    d.quote_identifier("status") +
    ")",
    [],
  )
  let mut saw_extra_constraint = false
  try {
    let _ = engine.setup(
      @runtime.Controller::new(v1, driver),
      options=@migration.SetupMigrationOptions::attach(accept_model_hashes=[
        m3.model_hash,
      ]),
    )
  } catch {
    @migration.MigrationError::SchemaSuperset(violations~, ..) =>
      for v in violations {
        if v.kind == @migration.SchemaSupersetViolationKind::ConstraintMismatch &&
          v.constraint_status ==
          Some(@migration.ConstraintMismatchStatus::Extra) &&
          v.physical_name == Some(extra_idx_name) {
          saw_extra_constraint = true
        }
      }
    _ => ()
  }
  assert_true(saw_extra_constraint)

  // Even with require_schema_superset=false, attach-time constraint reconciliation rejects extra constraint
  let mut saw_extra_when_superset_off = false
  try {
    let _ = engine.setup(
      @runtime.Controller::new(v1, driver),
      options=@migration.SetupMigrationOptions::attach(
        accept_model_hashes=[m3.model_hash],
        require_schema_superset=false,
      ),
    )
  } catch {
    @migration.MigrationError::SchemaSuperset(violations~, ..) =>
      saw_extra_when_superset_off = violations.length() > 0
    _ => ()
  }
  assert_true(saw_extra_when_superset_off)

  // Drop extra index and alter existing managed index definition -> Different
  let _ = driver.execute("DROP INDEX " + d.quote_identifier(extra_idx_name), [])
  let active_uq_name = @storage.managed_unique_index_name(
    "User",
    "active_email_uq",
    ["email"],
  )
  let _ = driver.execute("DROP INDEX " + d.quote_identifier(active_uq_name), [])
  // Missing managed index -> Missing
  let mut saw_missing_constraint = false
  try {
    let _ = engine.setup(
      @runtime.Controller::new(v1, driver),
      options=@migration.SetupMigrationOptions::attach(accept_model_hashes=[
        m3.model_hash,
      ]),
    )
  } catch {
    @migration.MigrationError::SchemaSuperset(violations~, ..) =>
      for v in violations {
        if v.kind == @migration.SchemaSupersetViolationKind::ConstraintMismatch &&
          v.constraint_status ==
          Some(@migration.ConstraintMismatchStatus::Missing) &&
          v.physical_name == Some(active_uq_name) {
          saw_missing_constraint = true
        }
      }
    _ => ()
  }
  assert_true(saw_missing_constraint)

  // Recreate with DIFFERENT WHERE predicate -> Different
  let _ = driver.execute(
    "CREATE UNIQUE INDEX " +
    d.quote_identifier(active_uq_name) +
    " ON " +
    d.quote_identifier("User") +
    " (" +
    d.quote_identifier("email") +
    ") WHERE " +
    d.quote_identifier("status") +
    " = 'archived'",
    [],
  )
  let mut saw_diff_constraint = false
  try {
    let _ = engine.setup(
      @runtime.Controller::new(v1, driver),
      options=@migration.SetupMigrationOptions::attach(accept_model_hashes=[
        m3.model_hash,
      ]),
    )
  } catch {
    @migration.MigrationError::SchemaSuperset(violations~, ..) =>
      for v in violations {
        if v.kind == @migration.SchemaSupersetViolationKind::ConstraintMismatch &&
          v.constraint_status ==
          Some(@migration.ConstraintMismatchStatus::Different) &&
          v.physical_name == Some(active_uq_name) {
          saw_diff_constraint = true
        }
      }
    _ => ()
  }
  assert_true(saw_diff_constraint)

  // Restore exact active_email_uq index
  let _ = driver.execute("DROP INDEX " + d.quote_identifier(active_uq_name), [])
  let _ = driver.execute(
    "CREATE UNIQUE INDEX " +
    d.quote_identifier(active_uq_name) +
    " ON " +
    d.quote_identifier("User") +
    " (" +
    d.quote_identifier("email") +
    ") WHERE " +
    d.quote_identifier("status") +
    " = 'active'",
    [],
  )

  // Verify EntityIdentity missing & PG NonNull extra/missing constraint drift detection
  let ident_idx_name = @storage.managed_identity_index_name("User", ["email"])
  let _ = driver.execute("DROP INDEX " + d.quote_identifier(ident_idx_name), [])
  let mut saw_missing_ident = false
  try {
    let _ = engine.setup(
      @runtime.Controller::new(v1, driver),
      options=@migration.SetupMigrationOptions::attach(accept_model_hashes=[
        m3.model_hash,
      ]),
    )
  } catch {
    @migration.MigrationError::SchemaSuperset(violations~, ..) =>
      for v in violations {
        if v.kind == @migration.SchemaSupersetViolationKind::ConstraintMismatch &&
          v.constraint_status ==
          Some(@migration.ConstraintMismatchStatus::Missing) &&
          v.constraint_kind ==
          Some(@storage.ManagedConstraintKind::EntityIdentity) &&
          v.physical_name == Some(ident_idx_name) {
          saw_missing_ident = true
        }
      }
    _ => ()
  }
  assert_true(saw_missing_ident)
  let _ = driver.execute(
    "CREATE UNIQUE INDEX " +
    d.quote_identifier(ident_idx_name) +
    " ON " +
    d.quote_identifier("User") +
    " (" +
    d.quote_identifier("email") +
    ")",
    [],
  )

  if driver.dialect() == @driver.Dialect::Postgres {
    let extra_nn_name = @storage.managed_non_null_check_name(
      "User", "extra_status_nn", "status",
    )
    let _ = driver.execute(
      "ALTER TABLE " +
      d.quote_identifier("User") +
      " ADD CONSTRAINT " +
      d.quote_identifier(extra_nn_name) +
      " CHECK (" +
      d.quote_identifier("status") +
      " IS NOT NULL)",
      [],
    )
    let mut saw_extra_nn = false
    try {
      let _ = engine.setup(
        @runtime.Controller::new(v1, driver),
        options=@migration.SetupMigrationOptions::attach(accept_model_hashes=[
          m3.model_hash,
        ]),
      )
    } catch {
      @migration.MigrationError::SchemaSuperset(violations~, ..) =>
        for v in violations {
          if v.kind ==
            @migration.SchemaSupersetViolationKind::ConstraintMismatch &&
            v.constraint_status ==
            Some(@migration.ConstraintMismatchStatus::Extra) &&
            v.constraint_kind == Some(@storage.ManagedConstraintKind::NonNull) &&
            v.physical_name == Some(extra_nn_name) {
            saw_extra_nn = true
          }
        }
      _ => ()
    }
    assert_true(saw_extra_nn)
    let _ = driver.execute(
      "ALTER TABLE " +
      d.quote_identifier("User") +
      " DROP CONSTRAINT " +
      d.quote_identifier(extra_nn_name),
      [],
    )
  }

  // 6. Live catalog MissingTable, MissingColumn, and IncompatibleColumnType
  let v_missing_col_and_tbl = @core.Schema::new(entities=[
    @core.Entity::new(
      "User",
      properties=[
        @core.Property::string("email", nullable=false),
        @core.Property::int("status"), // incompatible type: DB has TEXT!
        @core.Property::string("nonExistentCol"),
      ],
      identity=Some(@core.EntityIdentity::new("user_email_id", ["email"])),
      constraints=[
        @core.UniqueConstraint::new(
          "active_email_uq",
          ["email"],
          where_clause=Some(
            @core.BoolExp::atom(
              "status",
              @core.MatchOp::Eq(Json::string("active")),
            ),
          ),
        ),
      ],
      non_null_constraints=[@core.NonNullConstraint::new("email_nn", "email")],
    ),
    @core.Entity::new("MissingTableEntity", properties=[
      @core.Property::string("x"),
    ]),
  ])
  let mut saw_missing_tbl = false
  let mut saw_missing_col = false
  let mut saw_bad_col_type = false
  try {
    let _ = engine.setup(
      @runtime.Controller::new(v_missing_col_and_tbl, driver),
      options=@migration.SetupMigrationOptions::attach(accept_model_hashes=[
        m3.model_hash,
      ]),
    )
  } catch {
    @migration.MigrationError::SchemaSuperset(violations~, ..) =>
      for v in violations {
        match v.kind {
          @migration.SchemaSupersetViolationKind::MissingTable =>
            if v.table_name == Some("MissingTableEntity") {
              saw_missing_tbl = true
            }
          @migration.SchemaSupersetViolationKind::MissingColumn =>
            if v.column_name == Some("nonExistentCol") {
              saw_missing_col = true
            }
          @migration.SchemaSupersetViolationKind::IncompatibleColumnType =>
            if v.column_name == Some("status") {
              saw_bad_col_type = true
            }
          _ => ()
        }
      }
    _ => ()
  }
  assert_true(saw_missing_tbl)
  assert_true(saw_missing_col)
  assert_true(saw_bad_col_type)

  // Verify require_schema_superset=false skips MissingColumn when constraints match
  let v_extra_col_only = @core.Schema::new(entities=[
    @core.Entity::new(
      "User",
      properties=[
        @core.Property::string("email", nullable=false),
        @core.Property::string("status"),
        @core.Property::string("futureCol"),
      ],
      identity=Some(@core.EntityIdentity::new("user_email_id", ["email"])),
      constraints=[
        @core.UniqueConstraint::new(
          "active_email_uq",
          ["email"],
          where_clause=Some(
            @core.BoolExp::atom(
              "status",
              @core.MatchOp::Eq(Json::string("active")),
            ),
          ),
        ),
      ],
      non_null_constraints=[@core.NonNullConstraint::new("email_nn", "email")],
    ),
  ])
  let res_skip_superset = engine.setup(
    @runtime.Controller::new(v_extra_col_only, driver),
    options=@migration.SetupMigrationOptions::attach(
      accept_model_hashes=[m3.model_hash],
      require_schema_superset=false,
    ),
  )
  assert_eq(
    res_skip_superset.mode,
    Some(@migration.SetupManifestMode::Accepted),
  )

  // 7. PostgreSQL-specific to_regtype synonym check (INT/INTEGER/INT4 compare equal!)
  if driver.dialect() == @driver.Dialect::Postgres {
    let syn_type = @core.CustomPropertyTypeDesc::new(
      "pg_int_alias",
      sqlite_type="INTEGER",
      postgres_type="INTEGER",
    )
    let syn_schema = @core.Schema::new(
      entities=[
        @core.Entity::new("SynonymProbe", properties=[
          @core.Property::custom("n", syn_type),
        ]),
      ],
      custom_property_types=[syn_type],
    )
    let _ = driver.execute(
      "CREATE TABLE \"SynonymProbe\" (\"id\" TEXT PRIMARY KEY, \"n\" INT4)",
      [],
    )
    let syn_ctrl = @runtime.Controller::new(syn_schema, driver)
    let syn_manifest = engine.build_manifest(syn_schema)
    let syn_viols = @migration.find_catalog_superset_violations(
      syn_ctrl.storage,
      driver,
      syn_manifest,
    )
    assert_eq(syn_viols.length(), 0)
  }

  // 8. DEF-C1-01 regression: full MatchOp + compound And/Or/Not PartialUnique catalog reconciliation
  // on freshly Controller::setup()'d SQLite & real PostgreSQL (0 false positives + strict drift detection)
  let pred_constraints : Array[@core.UniqueConstraint] = [
    @core.UniqueConstraint::new(
      "pu_eq_ne",
      ["k1"],
      where_clause=Some(
        @core.BoolExp::and_(
          @core.BoolExp::atom(
            "status",
            @core.MatchOp::Eq(Json::string("active")),
          ),
          @core.BoolExp::atom(
            "status",
            @core.MatchOp::Ne(Json::string("deleted")),
          ),
        ),
      ),
    ),
    @core.UniqueConstraint::new(
      "pu_num_cmp",
      ["k2"],
      where_clause=Some(
        @core.BoolExp::all([
          @core.BoolExp::atom("score", @core.MatchOp::Gt(Json::number(-5.0))),
          @core.BoolExp::atom("score", @core.MatchOp::Gte(Json::number(0.0))),
          @core.BoolExp::atom("score", @core.MatchOp::Lt(Json::number(100.0))),
          @core.BoolExp::atom("score", @core.MatchOp::Lte(Json::number(99.0))),
          @core.BoolExp::atom("ratio", @core.MatchOp::Gt(Json::number(1.5))),
        ]),
      ),
    ),
    @core.UniqueConstraint::new(
      "pu_in_multi",
      ["k3"],
      where_clause=Some(
        @core.BoolExp::atom(
          "status",
          @core.MatchOp::In([Json::string("a"), Json::string("b")]),
        ),
      ),
    ),
    @core.UniqueConstraint::new(
      "pu_in_single_and_int",
      ["k4"],
      where_clause=Some(
        @core.BoolExp::and_(
          @core.BoolExp::atom(
            "status",
            @core.MatchOp::In([Json::string("only")]),
          ),
          @core.BoolExp::atom(
            "score",
            @core.MatchOp::In([
              Json::number(1.0),
              Json::number(2.0),
              Json::number(-3.0),
            ]),
          ),
        ),
      ),
    ),
    @core.UniqueConstraint::new(
      "pu_notin_multi",
      ["k5"],
      where_clause=Some(
        @core.BoolExp::atom(
          "status",
          @core.MatchOp::NotIn([Json::string("x"), Json::string("y")]),
        ),
      ),
    ),
    @core.UniqueConstraint::new(
      "pu_notin_single_and_null",
      ["k6"],
      where_clause=Some(
        @core.BoolExp::and_(
          @core.BoolExp::atom(
            "status",
            @core.MatchOp::NotIn([Json::string("gone")]),
          ),
          @core.BoolExp::atom("note", @core.MatchOp::IsNotNull),
        ),
      ),
    ),
    @core.UniqueConstraint::new(
      "pu_isnull_and_bool",
      ["k7"],
      where_clause=Some(
        @core.BoolExp::and_(
          @core.BoolExp::atom("note", @core.MatchOp::IsNull),
          @core.BoolExp::atom("enabled", @core.MatchOp::Eq(Json::boolean(true))),
        ),
      ),
    ),
    @core.UniqueConstraint::new(
      "pu_prec_and_or",
      ["k9"],
      where_clause=Some(
        @core.BoolExp::or_(
          @core.BoolExp::and_(
            @core.BoolExp::atom("score", @core.MatchOp::Eq(Json::number(1.0))),
            @core.BoolExp::atom("tier", @core.MatchOp::Eq(Json::number(2.0))),
          ),
          @core.BoolExp::atom("rank", @core.MatchOp::Eq(Json::number(3.0))),
        ),
      ),
    ),
    @core.UniqueConstraint::new(
      "pu_prec_not_and",
      ["k10"],
      where_clause=Some(
        @core.BoolExp::not_(
          @core.BoolExp::and_(
            @core.BoolExp::atom("score", @core.MatchOp::Eq(Json::number(1.0))),
            @core.BoolExp::atom("tier", @core.MatchOp::Eq(Json::number(2.0))),
          ),
        ),
      ),
    ),
    @core.UniqueConstraint::new(
      "pu_in_with_null",
      ["k11"],
      where_clause=Some(
        @core.BoolExp::atom(
          "status",
          @core.MatchOp::In([Json::string("a"), Json::null()]),
        ),
      ),
    ),
    @core.UniqueConstraint::new(
      "pu_notin_with_null",
      ["k12"],
      where_clause=Some(
        @core.BoolExp::atom(
          "status",
          @core.MatchOp::NotIn([Json::string("x"), Json::null()]),
        ),
      ),
    ),
  ]
  // SQLite rejects LIKE inside partial index WHERE clauses as non-deterministic;
  // PostgreSQL supports LIKE ... ESCAPE (deparsed as ~~ like_escape(...)) in partial indexes.
  if driver.dialect() == @driver.Dialect::Postgres {
    pred_constraints.push(
      @core.UniqueConstraint::new(
        "pu_like_ops",
        ["k8"],
        where_clause=Some(
          @core.BoolExp::all([
            @core.BoolExp::atom("status", @core.MatchOp::Contains("foo")),
            @core.BoolExp::atom("note", @core.MatchOp::StartsWith("pre")),
            @core.BoolExp::atom("code", @core.MatchOp::EndsWith("suf")),
          ]),
        ),
      ),
    )
  }
  let pred_entity = @core.Entity::new(
    "PredProbe",
    properties=[
      @core.Property::string("k1"),
      @core.Property::string("k2"),
      @core.Property::string("k3"),
      @core.Property::string("k4"),
      @core.Property::string("k5"),
      @core.Property::string("k6"),
      @core.Property::string("k7"),
      @core.Property::string("k8"),
      @core.Property::string("k9"),
      @core.Property::string("k10"),
      @core.Property::string("k11"),
      @core.Property::string("k12"),
      @core.Property::string("status"),
      @core.Property::string("note"),
      @core.Property::string("code"),
      @core.Property::int("score"),
      @core.Property::int("tier"),
      @core.Property::int("rank"),
      @core.Property::float("ratio"),
      @core.Property::boolean("enabled"),
    ],
    constraints=pred_constraints,
  )
  let pred_schema = @core.Schema::new(entities=[pred_entity])
  let pred_ctrl = @runtime.Controller::new(pred_schema, driver)
  pred_ctrl.setup()
  let pred_manifest = engine.build_manifest(pred_schema)
  let pred_viols = @migration.find_catalog_superset_violations(
    pred_ctrl.storage,
    driver,
    pred_manifest,
  )
  assert_eq(pred_viols.length(), 0)
  // create_migration_baseline must also succeed with 0 violations on freshly setup() DB
  let _ = engine.create_migration_baseline(pred_ctrl)

  // Negative drift assertions: semantically distinct precedence / value-set / LIKE patterns MUST report Different
  let verify_drift = async fn(
    idx_name : String,
    col_name : String,
    drifted_where : String,
  ) -> Unit {
    let _ = driver.execute("DROP INDEX " + d.quote_identifier(idx_name), [])
    let _ = driver.execute(
      "CREATE UNIQUE INDEX " +
      d.quote_identifier(idx_name) +
      " ON " +
      d.quote_identifier("PredProbe") +
      " (" +
      d.quote_identifier(col_name) +
      ") WHERE " +
      drifted_where,
      [],
    )
    let viols = @migration.find_catalog_superset_violations(
      pred_ctrl.storage,
      driver,
      pred_manifest,
    )
    let mut saw_diff = false
    for v in viols {
      if v.kind == @migration.SchemaSupersetViolationKind::ConstraintMismatch &&
        v.constraint_status ==
        Some(@migration.ConstraintMismatchStatus::Different) &&
        v.physical_name == Some(idx_name) {
        saw_diff = true
      }
    }
    assert_true(saw_diff)
  }

  // Flip (score = 1 AND tier = 2) OR rank = 3  ==>  score = 1 AND (tier = 2 OR rank = 3)
  let idx_and_or = @storage.managed_unique_index_name(
    "PredProbe",
    "pu_prec_and_or",
    ["k9"],
  )
  verify_drift(
    idx_and_or, "k9", "(\"score\" = 1 AND (\"tier\" = 2 OR \"rank\" = 3))",
  )

  // Flip NOT (score = 1 AND tier = 2)  ==>  (NOT (score = 1)) AND tier = 2
  let idx_not_and = @storage.managed_unique_index_name(
    "PredProbe",
    "pu_prec_not_and",
    ["k10"],
  )
  verify_drift(idx_not_and, "k10", "((NOT (\"score\" = 1)) AND \"tier\" = 2)")

  // Change In value set ('a', 'b') ==> ('a', 'c')
  let idx_in = @storage.managed_unique_index_name("PredProbe", "pu_in_multi", [
    "k3",
  ])
  verify_drift(idx_in, "k3", "\"status\" IN ('a', 'c')")

  // Change NotIn value set ('x', 'y') ==> ('x', 'z')
  let idx_notin = @storage.managed_unique_index_name(
    "PredProbe",
    "pu_notin_multi",
    ["k5"],
  )
  verify_drift(idx_notin, "k5", "\"status\" NOT IN ('x', 'z')")

  // Change LIKE pattern '%foo%' ==> '%bar%' (PostgreSQL partial index supports LIKE ... ESCAPE)
  if driver.dialect() == @driver.Dialect::Postgres {
    let idx_like = @storage.managed_unique_index_name(
      "PredProbe",
      "pu_like_ops",
      ["k8"],
    )
    verify_drift(
      idx_like, "k8", "((\"status\" LIKE '%bar%' ESCAPE '\\' AND \"note\" LIKE 'pre%' ESCAPE '\\') AND \"code\" LIKE '%suf' ESCAPE '\\')",
    )
  }
}

///|
async test "[Q07-C1-A1] setup acceptance, declared read compatibility, accept_model_hashes validation, and logical+catalog SchemaSupersetError on SQLite & PG" {
  // 1. Validate SetupMigrationOptions rules (max-2, empty, duplicate, conflict with install/migrate)
  let invalid_cases : Array[@migration.SetupMigrationOptions] = [
    @migration.SetupMigrationOptions::attach(accept_model_hashes=["a", "b", "c"]),
    @migration.SetupMigrationOptions::attach(accept_model_hashes=[""]),
    @migration.SetupMigrationOptions::attach(accept_model_hashes=["dup", "dup"]),
    @migration.SetupMigrationOptions::new(install=true, accept_model_hashes=[
      "h1",
    ]),
    @migration.SetupMigrationOptions::new(migrate=true, accept_model_hashes=[
      "h1",
    ]),
    @migration.SetupMigrationOptions::new(install=true, migrate=true),
  ]
  for opts in invalid_cases {
    let mut rejected = false
    try {
      let _ = @migration.resolve_setup_acceptance(opts)
    } catch {
      @migration.MigrationError::InvalidSetupOptions(..) => rejected = true
      _ => ()
    }
    assert_true(rejected)
  }

  // 1b. Direct SQL predicate canonicalizer precedence & PG deparse invariants (DEF-C1-01)
  assert_true(
    @migration.normalize_sql_predicate("(a = 1 AND b = 2) OR c = 3") !=
    @migration.normalize_sql_predicate("a = 1 AND (b = 2 OR c = 3)"),
  )
  assert_true(
    @migration.normalize_sql_predicate("NOT (a = 1 AND b = 2)") !=
    @migration.normalize_sql_predicate("(NOT a = 1) AND b = 2"),
  )
  assert_eq(
    @migration.normalize_sql_predicate(
      "((\"a\" = 1 AND \"b\" = 2) OR \"c\" = 3)",
    ),
    @migration.normalize_sql_predicate("(((a = 1) AND (b = 2)) OR (c = 3))"),
  )
  assert_eq(
    @migration.normalize_sql_predicate("\"s\" IN ('a', 'b')"),
    @migration.normalize_sql_predicate(
      "(s = ANY (ARRAY['a'::text, 'b'::text]))",
    ),
  )
  assert_eq(
    @migration.normalize_sql_predicate("\"s\" NOT IN ('x', 'y')"),
    @migration.normalize_sql_predicate(
      "(s <> ALL (ARRAY['x'::text, 'y'::text]))",
    ),
  )
  assert_eq(
    @migration.normalize_sql_predicate("\"s\" LIKE '%foo%' ESCAPE '\\'"),
    @migration.normalize_sql_predicate(
      "(s ~~ like_escape('%foo%'::text, '\\'::text))",
    ),
  )

  // 2. Logical model superset violations (physical-path-move & computed-physical-path-move)
  let a = @core.Entity::new("A", properties=[@core.Property::string("name")])
  let b = @core.Entity::new("B", properties=[@core.Property::string("title")])
  let rel_inline = @core.Relation::new(
    name=Some("AB"),
    source="A",
    source_property="b",
    target="B",
    target_property="as",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let rel_join = @core.Relation::new(
    name=Some("AB"),
    source="A",
    source_property="bs",
    target="B",
    target_property="as",
    cardinality=@core.Cardinality::ManyToMany,
  )
  let m_inline = @migration.build_migration_manifest(
    @core.Schema::new(entities=[a, b], relations=[rel_inline]),
  )
  let m_join = @migration.build_migration_manifest(
    @core.Schema::new(entities=[a, b], relations=[rel_join]),
  )
  let layout_viols = @migration.find_model_superset_violations(m_inline, m_join)
  let mut saw_layout_move = false
  for v in layout_viols {
    if v.kind == @migration.SchemaSupersetViolationKind::ModelDifference &&
      v.change_kind == Some("physical-path-move") {
      saw_layout_move = true
    }
  }
  assert_true(saw_layout_move)

  // Computed attribute physical path move
  let comp_entity = @core.Entity::new("Order", properties=[
    @core.Property::int(
      "score",
      computation=Some(
        @core.ComputationSpec::Count(@core.CountSpec::new(record_name="Order")),
      ),
    ),
  ])
  let m_comp_decl = @migration.build_migration_manifest(
    @core.Schema::new(entities=[comp_entity]),
  )
  // Simulate a database manifest where computed attribute `Order.score` moved to another column
  let moved_records = m_comp_decl.storage.records.map(fn(r) {
    if r.record_name == "Order" {
      let moved_attrs = r.attributes.map(fn(at) {
        if at.name == "score" {
          { ..at, column_name: "score_v2", }
        } else {
          at
        }
      })
      { ..r, attributes: moved_attrs, }
    } else {
      r
    }
  })
  let m_comp_db : @migration.MigrationManifest = {
    ..m_comp_decl,
    storage: { ..m_comp_decl.storage, records: moved_records, },
  }
  let comp_move_viols = @migration.find_model_superset_violations(
    m_comp_decl, m_comp_db,
  )
  let mut saw_computed_move = false
  for v in comp_move_viols {
    if v.change_kind == Some("computed-physical-path-move") &&
      v.logical_path == Some("Order.score") {
      saw_computed_move = true
    }
  }
  assert_true(saw_computed_move)

  // 3. Full end-to-end setup acceptance suite on SQLite
  let sqlite_driver = @driver.SqliteDriver::open_memory()
  run_setup_acceptance_suite(sqlite_driver)
  @driver.DatabaseDriver::close(sqlite_driver)

  // 4. Full end-to-end setup acceptance suite on real PostgreSQL (127.0.0.1:55439)
  let pg_ok : Bool = @driver.with_isolated_pg_db("q07_c1_a1", async fn(pg) {
    run_setup_acceptance_suite(pg)
    true
  })
  assert_true(pg_ok)
}
