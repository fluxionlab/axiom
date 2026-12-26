///|
/// Performance benchmark for compiled derived-field caching across a 48-entity
/// multi-module schema, non-default `skip_if_unsupported` manifest encoding,
/// and `MigrationEngine` graceful degradation of unsupported index methods.

///|
fn build_large_multimodule_schema() -> @core.Schema raise @core.SchemaError {
  let modules : Array[@core.SchemaModule] = []
  let num_modules = 6
  let entities_per_module = 8
  for m_idx = 0; m_idx < num_modules; m_idx = m_idx + 1 {
    let mod_name = "domain_mod_" + m_idx.to_string()
    let entities : Array[@core.Entity] = []
    let relations : Array[@core.Relation] = []
    let bindings : Array[@core.ComputationBinding] = []
    for e_idx = 0; e_idx < entities_per_module; e_idx = e_idx + 1 {
      let idx = m_idx * entities_per_module + e_idx
      let ename = "Entity_" + idx.to_string()
      let props : Array[@core.Property] = [
        @core.Property::string("code"),
        @core.Property::string("title"),
        @core.Property::int("qty"),
        @core.Property::float("score"),
        @core.Property::boolean("active"),
        @core.Property::decimal("amount", precision=12, scale=2),
        @core.Property::int("child_count"),
        @core.Property::int("child_qty_sum"),
      ]
      entities.push(
        @core.Entity::new(ename, properties=props, indexes=[
          @core.IndexSpec::new("idx_code_" + idx.to_string(), ["code"]),
        ]),
      )
      if e_idx > 0 {
        let parent_idx = m_idx * entities_per_module + (e_idx - 1)
        let parent_name = "Entity_" + parent_idx.to_string()
        let rel_name = "Rel_" + parent_idx.to_string() + "_" + idx.to_string()
        relations.push(
          @core.Relation::new(
            source=parent_name,
            source_property="children_" + idx.to_string(),
            target=ename,
            target_property="parent_" + parent_idx.to_string(),
            cardinality=@core.Cardinality::OneToMany,
            name=Some(rel_name),
          ),
        )
        bindings.push(
          @core.ComputationBinding::new(
            target=@core.BindingTarget::Property(
              record=parent_name,
              property="child_count",
            ),
            spec=@core.ComputationSpec::Count(
              @core.CountSpec::new(
                record_name=ename,
                property_name=Some("children_" + idx.to_string()),
              ),
            ),
          ),
        )
        bindings.push(
          @core.ComputationBinding::new(
            target=@core.BindingTarget::Property(
              record=parent_name,
              property="child_qty_sum",
            ),
            spec=@core.ComputationSpec::Summation(
              @core.SummationSpec::new(
                record_name=ename,
                value_field="qty",
                property_name=Some("children_" + idx.to_string()),
              ),
            ),
          ),
        )
      }
    }
    modules.push(
      @core.SchemaModule::new(
        mod_name,
        entities~,
        relations~,
        computation_bindings=bindings,
      ),
    )
  }
  @core.Schema::compile(modules)
}

///|
test "compiled derived_fields cache benchmark on 48-entity multi-module schema" {
  let schema = build_large_multimodule_schema()
  assert_eq(schema.entities.length(), 48)
  let iterations = 10
  let t0 = @driver.current_time_ms()
  let mut last_hash = ""
  for _i = 0; _i < iterations; _i = _i + 1 {
    let tm = @storage.EntityToTableMap::from_schema(schema)
    assert_true(tm.entity_order.length() >= 48)
    let manifest = build_migration_manifest(schema)
    last_hash = manifest.model_hash
  }
  let elapsed_ms = @driver.current_time_ms() - t0
  let avg_ms = elapsed_ms / iterations.to_int64()
  println(
    "PERF_DERIVED_FIELDS_48_ENTITIES: iterations=" +
    iterations.to_string() +
    " total_ms=" +
    elapsed_ms.to_string() +
    " avg_ms=" +
    avg_ms.to_string() +
    " hash=" +
    last_hash,
  )
  assert_eq(
    last_hash, "a014ef76b4c9049ff07f804a492a023807081245b2fd4914673417f56b2fe1b3",
  )
  assert_true(avg_ms < 200L)
}

///|
test "MigrationManifest omits default skip_if_unsupported and round-trips non-default true" {
  let vec_type = @core.CustomPropertyTypeDesc::new(
    "vec_man",
    sqlite_type="TEXT",
    postgres_type="vector(3)",
  )
  let build_s = fn(skip_flag : Bool) -> @core.Schema raise @core.SchemaError {
    @core.Schema::compile([
      @core.SchemaModule::new(
        "man_idx_mod",
        entities=[
          @core.Entity::new(
            "ManIdxDoc",
            properties=[
              @core.Property::string("title"),
              @core.Property::custom("emb", vec_type, nullable=true),
            ],
            indexes=[
              @core.IndexSpec::new(
                "idx_emb_hnsw",
                ["emb"],
                index_method=@core.IndexMethod::Hnsw(
                  metric=@core.VectorMetric::Cosine,
                  m=16,
                  ef_construction=64,
                ),
                skip_if_unsupported=skip_flag,
              ),
            ],
          ),
        ],
        custom_property_types=[vec_type],
      ),
    ])
  }
  let m_default = build_migration_manifest(build_s(false))
  let m_skip = build_migration_manifest(build_s(true))

  let json_default = m_default.to_canonical_json_string()
  let json_skip = m_skip.to_canonical_json_string()
  assert_false(json_default.contains("skip_if_unsupported"))
  assert_true(json_skip.contains("\"skip_if_unsupported\":true"))
  assert_true(m_default.model_hash != m_skip.model_hash)

  // Round-trip both default and non-default manifests through JSON codecs
  let rt_default = migration_manifest_from_json(m_default.to_json())
  let rt_skip = migration_manifest_from_json(m_skip.to_json())
  assert_eq(rt_default, m_default)
  assert_eq(rt_skip, m_skip)
  assert_false(rt_default.storage.managed_indexes[0].skip_if_unsupported)
  assert_true(rt_skip.storage.managed_indexes[0].skip_if_unsupported)
}

///|
async test "MigrationEngine unsupported index method degradation on SQLite vs strict default negative control" {
  let vec_type = @core.CustomPropertyTypeDesc::new(
    "vec_mig",
    sqlite_type="TEXT",
    postgres_type="vector(3)",
  )
  let make_v1_plain = fn() -> @core.Schema raise @core.SchemaError {
    @core.Schema::compile([
      @core.SchemaModule::new(
        "mig_deg_mod",
        entities=[
          @core.Entity::new(
            "MigDoc",
            properties=[
              @core.Property::string("title"),
              @core.Property::json("tags", nullable=true),
              @core.Property::custom("emb", vec_type, nullable=true),
            ],
            indexes=[@core.IndexSpec::new("idx_title", ["title"])],
          ),
        ],
        custom_property_types=[vec_type],
      ),
    ])
  }
  let make_v2_with_vec = fn(
    skip_flag : Bool,
    add_gin : Bool,
  ) -> @core.Schema raise @core.SchemaError {
    let idxs : Array[@core.IndexSpec] = [
      @core.IndexSpec::new("idx_title", ["title"]),
      @core.IndexSpec::new(
        "idx_emb_hnsw",
        ["emb"],
        index_method=@core.IndexMethod::Hnsw(
          metric=@core.VectorMetric::Cosine,
          m=16,
          ef_construction=64,
        ),
        skip_if_unsupported=skip_flag,
      ),
    ]
    if add_gin {
      idxs.push(
        @core.IndexSpec::new(
          "idx_tags_gin",
          ["tags"],
          index_method=@core.IndexMethod::Gin,
          skip_if_unsupported=skip_flag,
        ),
      )
    }
    @core.Schema::compile([
      @core.SchemaModule::new(
        "mig_deg_mod",
        entities=[
          @core.Entity::new(
            "MigDoc",
            properties=[
              @core.Property::string("title"),
              @core.Property::json("tags", nullable=true),
              @core.Property::custom("emb", vec_type, nullable=true),
            ],
            indexes=idxs,
          ),
        ],
        custom_property_types=[vec_type],
      ),
    ])
  }

  // 1. Strict default negative control on SQLite: install & migrate reject unsupported HNSW
  let sq_strict = @driver.SqliteDriver::open_memory()
  let drv_strict : &@driver.DatabaseDriver = (
    sq_strict : &@driver.DatabaseDriver)
  defer @async.protect_from_cancel(async fn() { drv_strict.close() })
  let engine_strict = MigrationEngine::new()
  let c_v1 = @computations.new_controller(make_v1_plain(), drv_strict)
  let _ = engine_strict.setup(
    c_v1,
    options=SetupMigrationOptions::new(install=true),
  )
  let c_v2_strict = @computations.new_controller(
    make_v2_with_vec(false, false),
    drv_strict,
  )
  let diff_strict = approve_migration_diff(
    engine_strict.generate_migration_diff(c_v2_strict),
    [],
  )
  let mut got_cap_err = false
  try {
    let _ = engine_strict.migrate(
      c_v2_strict,
      options=MigrationOptions::new(approved_diff=Some(diff_strict)),
    )
  } catch {
    MigrationError::DialectCapability(..) => got_cap_err = true
    other =>
      abort(
        "expected DialectCapability on strict SQLite HNSW migration, got: " +
        @debug.to_string(other),
      )
  }
  assert_true(got_cap_err)

  // 2. Per-index skip_if_unsupported=true: install, attach, migrate adding Gin, and attach again all succeed with zero drift
  let sq_skip = @driver.SqliteDriver::open_memory()
  let drv_skip : &@driver.DatabaseDriver = (sq_skip : &@driver.DatabaseDriver)
  defer @async.protect_from_cancel(async fn() { drv_skip.close() })
  let c_s1 = @computations.new_controller(
    make_v2_with_vec(true, false),
    drv_skip,
  )
  let _ = engine_strict.setup(
    c_s1,
    options=SetupMigrationOptions::new(install=true),
  )
  // Attach with require_schema_superset=true succeeds with zero violations
  let c_s1_attach = @computations.new_controller(
    make_v2_with_vec(true, false),
    drv_skip,
  )
  let attach1 = engine_strict.setup(
    c_s1_attach,
    options=SetupMigrationOptions::new(
      install=false,
      require_schema_superset=true,
    ),
  )
  assert_eq(attach1.mode, Some(SetupManifestMode::Exact))

  // Migrate to add another Gin index with skip_if_unsupported=true
  let c_s2 = @computations.new_controller(
    make_v2_with_vec(true, true),
    drv_skip,
  )
  let diff_s2 = approve_migration_diff(
    engine_strict.generate_migration_diff(c_s2),
    [],
  )
  let _ = engine_strict.migrate(
    c_s2,
    options=MigrationOptions::new(approved_diff=Some(diff_s2)),
  )
  let attach2 = engine_strict.setup(
    @computations.new_controller(make_v2_with_vec(true, true), drv_skip),
    options=SetupMigrationOptions::new(
      install=false,
      require_schema_superset=true,
    ),
  )
  assert_eq(attach2.mode, Some(SetupManifestMode::Exact))
  // Repeated diff check shows zero drift
  let diff_noop = engine_strict.generate_migration_diff(
    @computations.new_controller(make_v2_with_vec(true, true), drv_skip),
  )
  assert_eq(diff_noop.changes.length(), 0)

  // 3. ControllerConfig.ignore_unsupported_index_methods=true works even when IndexSpec.skip_if_unsupported=false
  let sq_cfg = @driver.SqliteDriver::open_memory()
  let drv_cfg : &@driver.DatabaseDriver = (sq_cfg : &@driver.DatabaseDriver)
  defer @async.protect_from_cancel(async fn() { drv_cfg.close() })
  let cfg_ignore = @runtime.ControllerConfig::new(
    ignore_unsupported_index_methods=true,
  )
  let c_cfg1 = @computations.new_controller(
    make_v2_with_vec(false, false),
    drv_cfg,
    config=cfg_ignore,
  )
  let _ = engine_strict.setup(
    c_cfg1,
    options=SetupMigrationOptions::new(install=true),
  )
  let c_cfg2 = @computations.new_controller(
    make_v2_with_vec(false, true),
    drv_cfg,
    config=cfg_ignore,
  )
  let diff_cfg2 = approve_migration_diff(
    engine_strict.generate_migration_diff(c_cfg2),
    [],
  )
  let _ = engine_strict.migrate(
    c_cfg2,
    options=MigrationOptions::new(approved_diff=Some(diff_cfg2)),
  )
  let attach_cfg = engine_strict.setup(
    @computations.new_controller(
      make_v2_with_vec(false, true),
      drv_cfg,
      config=cfg_ignore,
    ),
    options=SetupMigrationOptions::new(
      install=false,
      require_schema_superset=true,
    ),
  )
  assert_eq(attach_cfg.mode, Some(SetupManifestMode::Exact))

  // 4. MigrationEngine::new(ignore_unsupported_index_methods=true) also works with default ControllerConfig
  let sq_eng = @driver.SqliteDriver::open_memory()
  let drv_eng : &@driver.DatabaseDriver = (sq_eng : &@driver.DatabaseDriver)
  defer @async.protect_from_cancel(async fn() { drv_eng.close() })
  let engine_ignore = MigrationEngine::new(
    ignore_unsupported_index_methods=true,
  )
  let c_eng = @computations.new_controller(
    make_v2_with_vec(false, true),
    drv_eng,
  )
  let _ = engine_ignore.setup(
    c_eng,
    options=SetupMigrationOptions::new(install=true),
  )
  let attach_eng = engine_ignore.setup(
    @computations.new_controller(make_v2_with_vec(false, true), drv_eng),
    options=SetupMigrationOptions::new(
      install=false,
      require_schema_superset=true,
    ),
  )
  assert_eq(attach_eng.mode, Some(SetupManifestMode::Exact))
}

///|
/// The setup is told to leave out the index, and the hook's engine is not.
async test "a setup that leaves out unsupported indexes is not refused by the hook for them" {
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let controller = () => {
    let controller = @computations.new_controller(
      @core.Schema::compile([
        @core.SchemaModule::new("gin", entities=[
          @core.Entity::new(
            "G",
            properties=[@core.Property::json("x", nullable=true)],
            indexes=[@core.IndexSpec::new("gx", ["x"], index_method=Gin)],
          ),
        ]),
      ]),
      driver,
    )
    controller.register_setup_hook(MigrationEngine::new().as_setup_hook())
    controller
  }
  controller().setup_with_mode(Install, ignore_unsupported_index_methods=true)
  assert_true(load_migration_manifest(driver) is Some(_))
  controller().setup_with_mode(Default, ignore_unsupported_index_methods=true)
  driver.close()
}
