///|
/// Compile-time contracts for cached derived-field lookup, cross-module idempotent
/// `CustomPropertyTypeDesc` deduplication, and `IndexSpec.skip_if_unsupported`.
/// Runs across `wasm-gc`, `native`, and `js`.

///|
test "compiled Schema derived_fields cache matches all derivation sources and resists external mutation" {
  let base_a = @core.Entity::new("CacheBaseA", properties=[
    @core.Property::string("code"),
    @core.Property::int("val"),
  ])
  let base_b = @core.Entity::new("CacheBaseB", properties=[
    @core.Property::string("code"),
    @core.Property::int("val"),
  ])
  let merged = @core.Entity::merged("CacheMerged", input_entities=[
    "CacheBaseA", "CacheBaseB",
  ])
  let host = @core.Entity::new("CacheHost", properties=[
    @core.Property::string("code"),
    @core.Property::string("ref_id", nullable=true),
    @core.Property::int(
      "inline_cnt",
      computation=Some(
        @core.ComputationSpec::Count(
          @core.CountSpec::new(
            record_name="CacheBaseA",
            property_name=Some("links"),
          ),
        ),
      ),
    ),
    @core.Property::int("ext_sum", nullable=true),
    @core.Property::string("lk_code", nullable=true),
    @core.Property::string("rsm_state", nullable=true),
    @core.Property::int("rsm_ver", nullable=true),
    @core.Property::int("ep_fence", nullable=true),
    @core.Property::string("ep_out", nullable=true),
    @core.Property::int("due_at", nullable=true),
    @core.Property::string("due_flag", nullable=true),
  ])
  let edge = @core.Relation::new(
    source="CacheHost",
    source_property="links",
    target="CacheBaseA",
    target_property="host_links",
    cardinality=@core.Cardinality::ManyToMany,
    name=Some("CacheEdge"),
    properties=[
      @core.Property::int("weight"),
      @core.Property::int("edge_derived", nullable=true),
    ],
  )
  let b_sum = @core.ComputationBinding::new(
    target=@core.BindingTarget::Property(record="CacheHost", property="ext_sum"),
    join_key=Some(
      @core.JoinKeySpec::equi_join([
        @core.KeyEquiJoinPair::new(host_property="code", source_property="code"),
      ]),
    ),
    spec=@core.ComputationSpec::Summation(
      @core.SummationSpec::new(record_name="CacheBaseA", value_field="val"),
    ),
  )
  let b_lk = @core.ComputationBinding::new(
    target=@core.BindingTarget::Properties(record="CacheHost", properties=[
      "lk_code",
    ]),
    spec=@core.ComputationSpec::Lookup(
      @core.LookupSpec::new(
        target_entity="CacheBaseA",
        pointer_property="ref_id",
        projections=[
          @core.LookupProjectionField::new(
            host_property="lk_code",
            target_property="code",
          ),
        ],
      ),
    ),
  )
  let b_rsm = @core.ComputationBinding::new(
    target=@core.BindingTarget::Properties(record="CacheHost", properties=[
      "rsm_state", "rsm_ver",
    ]),
    spec=@core.ComputationSpec::RecordStateMachine(
      @core.RecordStateMachineSpec::new(
        state_property="rsm_state",
        initial_state="pending",
        states=[
          @core.StateNodeSpec::new("pending"),
          @core.StateNodeSpec::new("done"),
        ],
        version_property=Some("rsm_ver"),
        transfers=[
          @core.RecordStateTransferSpec::new(
            current="pending",
            next="done",
            trigger_record="CacheBaseB",
            target_id_path="code",
          ),
        ],
      ),
    ),
  )
  let b_edge = @core.ComputationBinding::new(
    target=@core.BindingTarget::Property(
      record="CacheEdge",
      property="edge_derived",
    ),
    join_key=Some(
      @core.JoinKeySpec::equi_join([
        @core.KeyEquiJoinPair::new(
          host_property="weight",
          source_property="val",
        ),
      ]),
    ),
    spec=@core.ComputationSpec::Count(
      @core.CountSpec::new(record_name="CacheBaseB"),
    ),
  )
  let ep = @core.ExternalProcessSpec::new(
    name="cache_ep",
    host_entity="CacheHost",
    attempt_fence_property="ep_fence",
    state_property=Some("rsm_state"),
    trigger_state=Some("pending"),
    outbox_topic="cache.ep",
    on_completed=[
      @core.FieldPatchSpec::new(
        property="ep_out",
        expr=@core.FieldPatchExpr::Literal(Json::string("ok")),
      ),
    ],
  )
  let st = @core.ScheduledTriggerSpec::new(
    name="cache_st",
    host_entity="CacheHost",
    due_at_property="due_at",
    on_due_patches=[
      @core.FieldPatchSpec::new(
        property="due_flag",
        expr=@core.FieldPatchExpr::Literal(Json::string("expired")),
      ),
    ],
  )

  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "cache_mod",
      entities=[base_a, base_b, merged, host],
      relations=[edge],
      computation_bindings=[b_sum, b_lk, b_rsm, b_edge],
      external_processes=[ep],
      scheduled_triggers=[st],
    ),
  ])

  // O(1) lookup checks for all derivation sources
  assert_true(schema.is_derived_field("CacheHost", "inline_cnt"))
  assert_true(schema.is_derived_field("CacheHost", "ext_sum"))
  assert_true(schema.is_derived_field("CacheHost", "lk_code"))
  assert_true(schema.is_derived_field("CacheHost", "rsm_state"))
  assert_true(schema.is_derived_field("CacheHost", "rsm_ver"))
  assert_true(schema.is_derived_field("CacheHost", "ep_fence"))
  assert_true(schema.is_derived_field("CacheHost", "ep_out"))
  assert_true(schema.is_derived_field("CacheHost", "due_flag"))
  assert_true(schema.is_derived_field("CacheEdge", "edge_derived"))
  assert_false(schema.is_derived_field("CacheHost", "code"))
  assert_false(schema.is_derived_field("CacheEdge", "weight"))

  // Pure DataBased derived field distinction
  assert_true(schema.is_data_based_derived_field("CacheHost", "inline_cnt"))
  assert_true(schema.is_data_based_derived_field("CacheHost", "ext_sum"))
  assert_true(schema.is_data_based_derived_field("CacheHost", "lk_code"))
  assert_true(schema.is_data_based_derived_field("CacheEdge", "edge_derived"))
  assert_false(schema.is_data_based_derived_field("CacheHost", "rsm_state"))
  assert_false(schema.is_data_based_derived_field("CacheHost", "ep_fence"))
  assert_false(schema.is_data_based_derived_field("CacheHost", "due_flag"))

  // Derived entity / O(1) find_entity / find_relation checks
  assert_true(schema.is_derived_entity("CacheMerged"))
  assert_false(schema.is_derived_entity("CacheHost"))
  assert_true(schema.find_entity("CacheHost") is Some(_))
  assert_true(schema.find_entity("NonExistent") is None)
  assert_true(schema.find_relation("CacheEdge") is Some(_))
  assert_true(schema.find_relation("NonExistentRel") is None)

  // Returned arrays are defensive copies: mutating them does not corrupt cached Schema state
  let df1 = schema.derived_fields()
  let orig_len = df1.length()
  df1.push(("Fake", "fake_field"))
  assert_eq(schema.derived_fields().length(), orig_len)
  assert_false(schema.is_derived_field("Fake", "fake_field"))
}

///|
test "cross-module structurally equivalent CustomPropertyTypeDesc merges idempotently while conflicts fail" {
  let vec_a = @core.CustomPropertyTypeDesc::new(
    "embedding_vec",
    sqlite_type="TEXT",
    postgres_type="vector(1536)",
    args=Some(Json::object(Map([("dim", Json::number(1536.0))]))),
  )
  let vec_b = @core.CustomPropertyTypeDesc::new(
    "embedding_vec",
    sqlite_type="TEXT",
    postgres_type="vector(1536)",
    args=Some(Json::object(Map([("dim", Json::number(1536.0))]))),
  )
  let mod_a = @core.SchemaModule::new(
    "search_mod_a",
    entities=[
      @core.Entity::new("DocA", properties=[
        @core.Property::custom("vec", vec_a, nullable=true),
      ]),
    ],
    custom_property_types=[vec_a, vec_b],
  )
  let mod_b = @core.SchemaModule::new(
    "search_mod_b",
    entities=[
      @core.Entity::new("DocB", properties=[
        @core.Property::custom("vec", vec_b, nullable=true),
      ]),
    ],
    custom_property_types=[vec_b],
  )
  let merged = @core.Schema::compile([mod_a, mod_b])
  assert_eq(merged.custom_property_types.length(), 1)
  assert_eq(merged.custom_property_types[0], vec_a)

  // Negative controls: same name with differing postgres_type, sqlite_type, or args must raise ConflictingDeclaration
  let vec_diff_pg = @core.CustomPropertyTypeDesc::new(
    "embedding_vec",
    sqlite_type="TEXT",
    postgres_type="vector(768)",
    args=Some(Json::object(Map([("dim", Json::number(1536.0))]))),
  )
  let vec_diff_sq = @core.CustomPropertyTypeDesc::new(
    "embedding_vec",
    sqlite_type="BLOB",
    postgres_type="vector(1536)",
    args=Some(Json::object(Map([("dim", Json::number(1536.0))]))),
  )
  let vec_diff_args = @core.CustomPropertyTypeDesc::new(
    "embedding_vec",
    sqlite_type="TEXT",
    postgres_type="vector(1536)",
    args=Some(Json::object(Map([("dim", Json::number(768.0))]))),
  )
  for bad_ct in [vec_diff_pg, vec_diff_sq, vec_diff_args] {
    let mut got_conflict = false
    let _ = @core.Schema::compile([
      @core.SchemaModule::new("m1", custom_property_types=[vec_a]),
      @core.SchemaModule::new("m2", custom_property_types=[bad_ct]),
    ]) catch {
      @core.SchemaError::ConflictingDeclaration(kind="CustomPropertyType", ..) => {
        got_conflict = true
        @core.Schema::compile([])
      }
      _ =>
        abort(
          "expected ConflictingDeclaration for mismatched CustomPropertyTypeDesc",
        )
    }
    assert_true(got_conflict)
  }
}

///|
test "IndexSpec skip_if_unsupported defaults to false and preserves explicit true" {
  let default_idx = @core.IndexSpec::new(
    "idx_tags_gin",
    ["tags"],
    index_method=@core.IndexMethod::Gin,
  )
  assert_false(default_idx.skip_if_unsupported)

  let graceful_idx = @core.IndexSpec::new(
    "idx_emb_hnsw",
    ["embedding"],
    index_method=@core.IndexMethod::Hnsw(
      metric=@core.VectorMetric::Cosine,
      m=16,
      ef_construction=64,
    ),
    skip_if_unsupported=true,
  )
  assert_true(graceful_idx.skip_if_unsupported)
}
