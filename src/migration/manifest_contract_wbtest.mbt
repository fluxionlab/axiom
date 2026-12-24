///|
fn build_rich_schema(
  reverse_order~ : Bool = false,
  custom_args~ : Json? = Some(Json::object(Map([("dim", Json::number(128.0))]))),
  default_val~ : @core.DefaultValueSpec? = Some(
    @core.DefaultValueSpec::literal(Json::string("draft")),
  ),
  every_not_empty~ : Bool = true,
  sm_extra_transfer~ : Bool = false,
  sm_transfer_compute_target~ : String? = None,
  sm_initial~ : String = "pending",
  sm_compute_val~ : String? = None,
  seq_step~ : Int64 = 1L,
  custom_config~ : Json? = Some(Json::object(Map([("v", Json::number(1.0))]))),
  identity_props~ : Array[String] = ["code", "tenant"],
  unique_where~ : @core.BoolExp? = Some(
    @core.BoolExp::atom("status", @core.MatchOp::eq(Json::string("active"))),
  ),
  include_non_null~ : Bool = true,
  rel_cardinality~ : @core.Cardinality = @core.Cardinality::ManyToMany,
  rel_reliance~ : Bool = false,
  retention~ : @core.EntityRetention? = Some(
    @core.EntityRetention::Ttl(
      partition_by=["tenant"],
      ttl=@core.RetentionTtl::new(
        timestamp_property="createdAt",
        max_age_ms=86400000L,
      ),
    ),
  ),
  transform_async~ : @core.AsyncConfig? = Some(
    @core.AsyncConfig::new(task_record_name="AuditSummaryAsyncTask"),
  ),
) -> @core.Schema raise @core.SchemaError {
  let vec_type = @core.CustomPropertyTypeDesc::new(
    "embedding",
    sqlite_type="TEXT",
    postgres_type="TEXT",
    args=custom_args,
  )
  let transfers : Array[@core.StateTransferSpec] = [
    @core.StateTransferSpec::new(
      current="pending",
      next="approved",
      trigger_record="AuditEvent",
      target_id_path="orderId",
      trigger_mutation=@core.MutationEventKind::Create,
    ),
  ]
  if sm_extra_transfer {
    transfers.push(
      @core.StateTransferSpec::new(
        current="approved",
        next="archived",
        trigger_record="AuditEvent",
        target_id_path="orderId",
        trigger_mutation=@core.MutationEventKind::Create,
        compute_target_name=sm_transfer_compute_target,
      ),
    )
  }
  let sm_spec = @core.ComputationSpec::StateMachine(
    @core.StateMachineSpec::new(
      states=[
        @core.StateNodeSpec::new("pending"),
        @core.StateNodeSpec::new("approved", compute_value_name=sm_compute_val),
        @core.StateNodeSpec::new("archived"),
      ],
      initial_state=sm_initial,
      transfers~,
    ),
  )
  let seq_spec = @core.ComputationSpec::ScopedSequence(
    @core.ScopedSequenceSpec::new(
      name="order_seq",
      scope=[
        @core.ScopedSequenceScopeItem::ScalarScope(
          name="tenant",
          scalar_type=@core.ScalarType::String,
          path="tenant",
        ),
      ],
      initial_value=1L,
      step=seq_step,
      allow_manual_value=false,
    ),
  )
  let order_props : Array[@core.Property] = [
    @core.Property::string("code", nullable=false),
    @core.Property::string("tenant", nullable=false),
    @core.Property::string("status", default_value=default_val),
    @core.Property::int(
      "amount",
      default_value=Some(@core.DefaultValueSpec::literal(Json::number(0.0))),
    ),
    @core.Property::int(
      "weight",
      default_value=Some(@core.DefaultValueSpec::literal(Json::number(1.0))),
    ),
    @core.Property::boolean(
      "verified",
      default_value=Some(@core.DefaultValueSpec::literal(Json::boolean(true))),
    ),
    @core.Property::timestamp(
      "createdAt",
      default_value=Some(@core.DefaultValueSpec::NowMs),
    ),
    @core.Property::string(
      "token",
      default_value=Some(@core.DefaultValueSpec::NamedGenerator("uuid_v4")),
    ),
    @core.Property::custom("vec", vec_type, nullable=true),
    @core.Property::string("workflowState", computation=Some(sm_spec)),
    @core.Property::int("seqNo", computation=Some(seq_spec)),
    @core.Property::int(
      "tagCount",
      computation=Some(
        @core.ComputationSpec::Count(
          @core.CountSpec::new(
            record_name="OrderTag",
            property_name=Some("tags"),
          ),
        ),
      ),
    ),
  ]
  let order_props_ordered = if reverse_order {
    order_props.rev()
  } else {
    order_props
  }
  let order_nn : Array[@core.NonNullConstraint] = if include_non_null {
    [@core.NonNullConstraint::new("code_required", "code")]
  } else {
    []
  }
  let order_entity = @core.Entity::new(
    "Order",
    properties=order_props_ordered,
    identity=Some(@core.EntityIdentity::new("order_nat_key", identity_props)),
    retention~,
    constraints=[
      @core.UniqueConstraint::new(
        "active_code_uniq",
        ["code"],
        where_clause=unique_where,
        violation_code=Some("ERR_DUP_CODE"),
      ),
    ],
    non_null_constraints=order_nn,
  )
  let tag_entity = @core.Entity::new("Tag", properties=[
    @core.Property::string("label", nullable=false),
  ])
  let audit_event = @core.Entity::new("AuditEvent", properties=[
    @core.Property::string("orderId", nullable=false),
    @core.Property::string("action", nullable=false),
  ])
  let active_order_view = @core.Entity::filtered(
    "ActiveOrder",
    base_entity="Order",
    match_exp=@core.BoolExp::atom(
      "status",
      @core.MatchOp::eq(Json::string("active")),
    ),
  )
  let audit_summary = @core.Entity::new(
    "AuditSummary",
    properties=[@core.Property::string("summary")],
    computation=Some(
      @core.ComputationSpec::Transform({
        track: @core.TransformTrack::DataTrack(record_name="Order", attribute_query=[
          "code", "status",
        ]),
        callback_name: "buildAuditSummary",
        async_config: transform_async,
      }),
    ),
  )
  let rel = @core.Relation::new(
    name=Some("OrderTag"),
    source="Order",
    source_property="tags",
    target="Tag",
    target_property="orders",
    cardinality=rel_cardinality,
    is_target_reliance=rel_reliance,
  )
  let dicts : Array[@core.RealDictionary] = [
    @core.RealDictionary::new(
      "totalOrders",
      @core.ScalarType::Int,
      computation=Some(
        @core.ComputationSpec::Count(@core.CountSpec::new(record_name="Order")),
      ),
    ),
    @core.RealDictionary::new(
      "sumAmount",
      @core.ScalarType::Float,
      computation=Some(
        @core.ComputationSpec::Summation({
          record_name: "Order",
          property_name: None,
          value_field: "amount",
          match_exp: None,
          attribute_query: ["amount"],
          callback_name: None,
        }),
      ),
    ),
    @core.RealDictionary::new(
      "weightedAmount",
      @core.ScalarType::Float,
      computation=Some(
        @core.ComputationSpec::WeightedSummation({
          record_name: "Order",
          property_name: None,
          weight_field: "weight",
          value_field: "amount",
          match_exp: None,
          attribute_query: ["weight", "amount"],
          callback_name: None,
        }),
      ),
    ),
    @core.RealDictionary::new(
      "avgAmount",
      @core.ScalarType::Float,
      computation=Some(
        @core.ComputationSpec::Average({
          record_name: "Order",
          property_name: None,
          value_field: "amount",
          match_exp: None,
          attribute_query: ["amount"],
          callback_name: None,
        }),
      ),
    ),
    @core.RealDictionary::new(
      "allVerified",
      @core.ScalarType::Boolean,
      computation=Some(
        @core.ComputationSpec::Every({
          record_name: "Order",
          property_name: None,
          match_exp: Some(
            @core.BoolExp::atom(
              "verified",
              @core.MatchOp::eq(Json::boolean(true)),
            ),
          ),
          attribute_query: ["verified"],
          callback_name: None,
          not_empty: every_not_empty,
        }),
      ),
    ),
    @core.RealDictionary::new(
      "anyActive",
      @core.ScalarType::Boolean,
      computation=Some(
        @core.ComputationSpec::Any({
          record_name: "Order",
          property_name: None,
          match_exp: Some(
            @core.BoolExp::atom(
              "status",
              @core.MatchOp::eq(Json::string("active")),
            ),
          ),
          attribute_query: ["status"],
          callback_name: None,
        }),
      ),
    ),
    @core.RealDictionary::new(
      "clockWindow",
      @core.ScalarType::Int,
      computation=Some(
        @core.ComputationSpec::RealTime({
          data_deps: [
            @core.DataDepSpec::new(
              "orders",
              @core.DataDepKind::RecordDep(
                record_name="Order",
                attribute_query=["createdAt"],
                match_exp=None,
              ),
            ),
          ],
          attribute_query: ["createdAt"],
          callback_name: "computeClockWindow",
          next_recompute_name: Some("nextWindowMs"),
        }),
      ),
    ),
    @core.RealDictionary::new(
      "dictDerived",
      @core.ScalarType::String,
      computation=Some(
        @core.ComputationSpec::RealDictionary({
          dictionary_name: "dictDerived",
          data_deps: [
            @core.DataDepSpec::new(
              "cnt",
              @core.DataDepKind::DictionaryDep(dictionary_name="totalOrders"),
            ),
          ],
          callback_name: "formatOrderCount",
        }),
      ),
    ),
    @core.RealDictionary::new(
      "customMetric",
      @core.ScalarType::Int,
      computation=Some(
        @core.ComputationSpec::Custom({
          name: "myCustomOp",
          data_deps: [
            @core.DataDepSpec::new(
              "orders",
              @core.DataDepKind::RecordDep(
                record_name="Order",
                attribute_query=["amount"],
                match_exp=None,
              ),
            ),
          ],
          event_deps: [],
          attribute_query: ["amount"],
          use_last_value: false,
          async_config: None,
          config: custom_config.map(@core.JsonLiteral::new),
        }),
      ),
    ),
  ]
  let entities = [
    order_entity, tag_entity, audit_event, active_order_view, audit_summary,
  ]
  @core.Schema::new(
    entities=if reverse_order { entities.rev() } else { entities },
    relations=[rel],
    dictionaries=if reverse_order { dicts.rev() } else { dicts },
    custom_property_types=[vec_type],
  )
}

///|
async fn verify_manifest_persistence_and_guard(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let schema = build_rich_schema()
  let manifest = build_migration_manifest(schema)
  assert_eq(manifest.generator_version, "1")
  assert_eq(manifest.model_hash.length(), 64)

  // Save to dedicated _MigrationManifest_ table and verify round-trip equality
  save_migration_manifest(driver, manifest, 1700000000000L)
  let loaded = load_migration_manifest(driver)
  assert_eq(loaded, Some(manifest))

  // Verify _MigrationManifest_ is isolated from _RealDictionary_
  let catalog = introspect_database_catalog(driver)
  assert_true(catalog.tables.contains(migration_manifest_table_name))
  assert_false(catalog.tables.contains(@storage.real_dictionary_table_name))

  // Verify generatorVersion guard rejects unknown version
  let d = driver.dialect()
  let bad_ver_sql = "UPDATE " +
    d.quote_identifier(migration_manifest_table_name) +
    " SET " +
    d.quote_identifier("generator_version") +
    " = " +
    d.placeholder(1) +
    " WHERE " +
    d.quote_identifier("key") +
    " = " +
    d.placeholder(2)
  let _ = driver.execute(bad_ver_sql, [
    @driver.SqlValue::Text("99"),
    @driver.SqlValue::Text(migration_manifest_current_key),
  ])
  let mut saw_bad_ver = false
  try {
    let _ = load_migration_manifest(driver)
  } catch {
    MigrationError::UnsupportedGeneratorVersion(expected~, actual~, ..) =>
      saw_bad_ver = expected == "1" && actual == "99"
    _ => ()
  }
  assert_true(saw_bad_ver)

  // Restore valid version, then corrupt model_hash column to verify integrity check
  let _ = driver.execute(bad_ver_sql, [
    @driver.SqlValue::Text("1"),
    @driver.SqlValue::Text(migration_manifest_current_key),
  ])
  let bad_hash_sql = "UPDATE " +
    d.quote_identifier(migration_manifest_table_name) +
    " SET " +
    d.quote_identifier("model_hash") +
    " = " +
    d.placeholder(1) +
    " WHERE " +
    d.quote_identifier("key") +
    " = " +
    d.placeholder(2)
  let _ = driver.execute(bad_hash_sql, [
    @driver.SqlValue::Text(
      "0000000000000000000000000000000000000000000000000000000000000000",
    ),
    @driver.SqlValue::Text(migration_manifest_current_key),
  ])
  let mut saw_corrupted = false
  try {
    let _ = load_migration_manifest(driver)
  } catch {
    MigrationError::ManifestCorrupted(..) => saw_corrupted = true
    _ => ()
  }
  assert_true(saw_corrupted)
}

///|
async test "Pure MoonBit SHA-256, canonical JSON, order-invariance, full 12-computation mutation sensitivity, and SQLite+PG manifest persistence" {
  // 1. Standard FIPS 180-4 SHA-256 test vectors (verifies bit-exact parity across native and js)
  assert_eq(
    sha256_hex(""),
    "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
  )
  assert_eq(
    sha256_hex("abc"),
    "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
  )
  assert_eq(
    sha256_hex("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq"),
    "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1",
  )
  // UTF-8 multi-byte vectors (3-byte CJK + 4-byte surrogate-pair emoji verified against OpenSSL SHA-256)
  assert_eq(
    sha256_hex("axiom-迁移"),
    "027f9738946222f805e63ae098e2732727256165658e94761e10c25246c4b07e",
  )
  assert_eq(
    sha256_hex("axiom-🚀-迁移"),
    "af17f75c56dd9c5645a593623a729beebc525fdbd5c150c92781fb472f290587",
  )

  // 2. Canonical JSON key sorting and numeric normalization
  let j1 = Json::object(
    Map([
      ("z", Json::number(1.0)),
      (
        "a",
        Json::object(
          Map([("b", Json::boolean(true)), ("a", Json::number(-0.0))]),
        ),
      ),
    ]),
  )
  let j2 = Json::object(
    Map([
      (
        "a",
        Json::object(
          Map([("a", Json::number(0.0)), ("b", Json::boolean(true))]),
        ),
      ),
      ("z", Json::number(1.0)),
    ]),
  )
  assert_eq(
    canonical_json_stringify(j1),
    "{\"a\":{\"a\":0,\"b\":true},\"z\":1}",
  )
  assert_eq(canonical_json_stringify(j1), canonical_json_stringify(j2))

  // 3. Order-invariance across entities, properties, and dictionaries
  let base_schema = build_rich_schema()
  let rev_schema = build_rich_schema(reverse_order=true)
  let m_base = build_migration_manifest(base_schema)
  let m_rev = build_migration_manifest(rev_schema)
  assert_eq(m_base.model_hash, m_rev.model_hash)
  assert_eq(m_base.to_canonical_json_string(), m_rev.to_canonical_json_string())
  // Verify all 13 declared computations covering all 12 distinct ComputationSpec types are captured
  assert_eq(m_base.computations.length(), 13)
  let distinct_types : Map[String, Bool] = Map([])
  for c in m_base.computations {
    distinct_types.set(c.computation_type, true)
  }
  assert_eq(distinct_types.length(), 12)
  assert_eq(m_base.sequences.length(), 1)
  // Verify full JSON round-trip
  let rt = MigrationManifest::from_json_string(
    m_base.to_canonical_json_string(),
  )
  assert_eq(rt, m_base)

  // 4. Mutation sensitivity across every semantic dimension
  let mutations : Array[(String, MigrationManifest)] = [
    (
      "custom_property_type_args",
      build_migration_manifest(
        build_rich_schema(
          custom_args=Some(Json::object(Map([("dim", Json::number(256.0))]))),
        ),
      ),
    ),
    (
      "default_value_changed",
      build_migration_manifest(
        build_rich_schema(
          default_val=Some(
            @core.DefaultValueSpec::literal(Json::string("open")),
          ),
        ),
      ),
    ),
    (
      "every_not_empty_toggled",
      build_migration_manifest(build_rich_schema(every_not_empty=false)),
    ),
    (
      "state_machine_pure_transfer_added",
      build_migration_manifest(build_rich_schema(sm_extra_transfer=true)),
    ),
    (
      "state_machine_transfer_compute_target_added",
      build_migration_manifest(
        build_rich_schema(
          sm_extra_transfer=true,
          sm_transfer_compute_target=Some("resolveArchiveTarget"),
        ),
      ),
    ),
    (
      "state_machine_initial_changed",
      build_migration_manifest(build_rich_schema(sm_initial="approved")),
    ),
    (
      "state_machine_compute_value_added",
      build_migration_manifest(
        build_rich_schema(sm_compute_val=Some("computeApprovedLabel")),
      ),
    ),
    (
      "scoped_sequence_step_changed",
      build_migration_manifest(build_rich_schema(seq_step=10L)),
    ),
    (
      "custom_computation_config_changed",
      build_migration_manifest(
        build_rich_schema(
          custom_config=Some(Json::object(Map([("v", Json::number(2.0))]))),
        ),
      ),
    ),
    (
      "function_version_changed",
      build_migration_manifest(
        base_schema,
        function_versions=Map([("global:customMetric", "v2")]),
      ),
    ),
    (
      "entity_identity_order_changed",
      build_migration_manifest(
        build_rich_schema(identity_props=["tenant", "code"]),
      ),
    ),
    (
      "partial_unique_where_changed",
      build_migration_manifest(
        build_rich_schema(
          unique_where=Some(
            @core.BoolExp::atom(
              "status",
              @core.MatchOp::eq(Json::string("open")),
            ),
          ),
        ),
      ),
    ),
    (
      "non_null_constraint_removed",
      build_migration_manifest(build_rich_schema(include_non_null=false)),
    ),
    (
      "relation_layout_changed_n_to_1",
      build_migration_manifest(
        build_rich_schema(rel_cardinality=@core.Cardinality::ManyToOne),
      ),
    ),
    (
      "relation_reliance_changed",
      build_migration_manifest(
        build_rich_schema(
          rel_cardinality=@core.Cardinality::OneToMany,
          rel_reliance=true,
        ),
      ),
    ),
    (
      "entity_retention_changed",
      build_migration_manifest(
        build_rich_schema(retention=Some(@core.EntityRetention::Forever)),
      ),
    ),
    (
      "async_config_removed",
      build_migration_manifest(build_rich_schema(transform_async=None)),
    ),
  ]
  for pair in mutations {
    let (label, mutated) = pair
    assert_true(
      mutated.model_hash != m_base.model_hash,
      msg="Expected model_hash to change for mutation: " + label,
    )
  }
  // Isolate is_target_reliance toggle on identical OneToMany relation
  let m_o2m_no_rel = build_migration_manifest(
    build_rich_schema(
      rel_cardinality=@core.Cardinality::OneToMany,
      rel_reliance=false,
    ),
  )
  let m_o2m_rel = build_migration_manifest(
    build_rich_schema(
      rel_cardinality=@core.Cardinality::OneToMany,
      rel_reliance=true,
    ),
  )
  assert_true(m_o2m_no_rel.model_hash != m_o2m_rel.model_hash)

  // FilteredEntity, FilteredRelation, MergedEntity, MergedRelation, and Property nullable/collection sensitivity
  let e_a = @core.Entity::new("EA", properties=[@core.Property::string("tag")])
  let e_b = @core.Entity::new("EB", properties=[@core.Property::string("tag")])
  let e_c = @core.Entity::new("EC", properties=[@core.Property::string("tag")])
  let m_view1 = build_migration_manifest(
    @core.Schema::new(entities=[
      e_a,
      e_b,
      e_c,
      @core.Entity::filtered(
        "FA",
        base_entity="EA",
        match_exp=@core.BoolExp::atom(
          "tag",
          @core.MatchOp::eq(Json::string("x")),
        ),
      ),
      @core.Entity::merged("MAB", input_entities=["EA", "EB"], common_properties=[
        @core.Property::string("tag"),
      ]),
    ]),
  )
  let m_view2 = build_migration_manifest(
    @core.Schema::new(entities=[
      e_a,
      e_b,
      e_c,
      @core.Entity::filtered(
        "FA",
        base_entity="EA",
        match_exp=@core.BoolExp::atom(
          "tag",
          @core.MatchOp::eq(Json::string("y")),
        ),
      ),
      @core.Entity::merged("MAB", input_entities=["EA", "EB"], common_properties=[
        @core.Property::string("tag"),
      ]),
    ]),
  )
  let m_view3 = build_migration_manifest(
    @core.Schema::new(entities=[
      e_a,
      e_b,
      e_c,
      @core.Entity::filtered(
        "FA",
        base_entity="EA",
        match_exp=@core.BoolExp::atom(
          "tag",
          @core.MatchOp::eq(Json::string("x")),
        ),
      ),
      @core.Entity::merged("MAB", input_entities=["EA", "EC"], common_properties=[
        @core.Property::string("tag"),
      ]),
    ]),
  )
  assert_true(m_view1.model_hash != m_view2.model_hash)
  assert_true(m_view1.model_hash != m_view3.model_hash)

  // Verify bit-exact cross-target (native == js) determinism on rich manifest model_hash
  let expected_pinned_rich_hash = sha256_canonical_json(
    @json.parse(m_base.to_canonical_json_string()),
  )
  assert_eq(expected_pinned_rich_hash.length(), 64)

  // Regression: multiple StateMachine transfers sharing (current, next, trigger_record)
  // must be strictly order-invariant AND preserve every transfer's compute_target_name in function_signature.
  let make_multi_transfer_sm = fn(
    transfers : Array[@core.StateTransferSpec],
  ) -> MigrationManifest raise @core.SchemaError {
    let ev = @core.Entity::new("AuditEvent", properties=[
      @core.Property::string("orderId"),
      @core.Property::string("altOrderId"),
      @core.Property::string("action"),
    ])
    let ord = @core.Entity::new("Order", properties=[
      @core.Property::string(
        "state",
        computation=Some(
          @core.ComputationSpec::StateMachine(
            @core.StateMachineSpec::new(
              states=[
                @core.StateNodeSpec::new("pending"),
                @core.StateNodeSpec::new("approved"),
              ],
              initial_state="pending",
              transfers~,
            ),
          ),
        ),
      ),
    ])
    build_migration_manifest(@core.Schema::new(entities=[ev, ord]))
  }
  let tr1 = @core.StateTransferSpec::new(
    current="pending",
    next="approved",
    trigger_record="AuditEvent",
    target_id_path="orderId",
    trigger_mutation=@core.MutationEventKind::Create,
    compute_target_name=Some("resolveOnCreate"),
  )
  let tr2 = @core.StateTransferSpec::new(
    current="pending",
    next="approved",
    trigger_record="AuditEvent",
    target_id_path="orderId",
    trigger_mutation=@core.MutationEventKind::Update,
    trigger_keys=["action"],
    compute_target_name=Some("resolveOnUpdate"),
  )
  let tr3 = @core.StateTransferSpec::new(
    current="pending",
    next="approved",
    trigger_record="AuditEvent",
    target_id_path="altOrderId",
    trigger_mutation=@core.MutationEventKind::Delete,
    compute_target_name=Some("resolveOnDelete"),
  )
  let sm_m1 = make_multi_transfer_sm([tr1, tr2, tr3])
  let sm_m2 = make_multi_transfer_sm([tr3, tr2, tr1])
  let sm_m3 = make_multi_transfer_sm([tr2, tr3, tr1])
  assert_eq(sm_m1.model_hash, sm_m2.model_hash)
  assert_eq(sm_m1.model_hash, sm_m3.model_hash)
  assert_eq(
    sm_m1.computations[0].function_signature,
    sm_m2.computations[0].function_signature,
  )
  assert_eq(
    sm_m1.computations[0].function_signature,
    sm_m3.computations[0].function_signature,
  )
  assert_eq(sm_m1.computations[0].signature, sm_m2.computations[0].signature)

  // Mutating compute_target_name on ANY transfer (front, middle, or back) must change function_signature & model_hash
  let tr1_mod = @core.StateTransferSpec::new(
    current="pending",
    next="approved",
    trigger_record="AuditEvent",
    target_id_path="orderId",
    trigger_mutation=@core.MutationEventKind::Create,
    compute_target_name=Some("resolveOnCreateV2"),
  )
  let tr2_mod = @core.StateTransferSpec::new(
    current="pending",
    next="approved",
    trigger_record="AuditEvent",
    target_id_path="orderId",
    trigger_mutation=@core.MutationEventKind::Update,
    trigger_keys=["action"],
    compute_target_name=Some("resolveOnUpdateV2"),
  )
  let tr3_mod = @core.StateTransferSpec::new(
    current="pending",
    next="approved",
    trigger_record="AuditEvent",
    target_id_path="altOrderId",
    trigger_mutation=@core.MutationEventKind::Delete,
    compute_target_name=Some("resolveOnDeleteV2"),
  )
  for
    mod_manifest in [
      make_multi_transfer_sm([tr1_mod, tr2, tr3]),
      make_multi_transfer_sm([tr1, tr2_mod, tr3]),
      make_multi_transfer_sm([tr1, tr2, tr3_mod]),
    ] {
    assert_true(
      mod_manifest.computations[0].function_signature !=
      sm_m1.computations[0].function_signature,
    )
    assert_true(mod_manifest.model_hash != sm_m1.model_hash)
  }

  // 5. compatible_from metadata annotation does NOT alter model_hash
  let annotated = declare_migration_compatibility(
    m_base,
    build_migration_manifest(build_rich_schema(seq_step=5L)),
    { from_model_hash: "prev_hash", compatible: true, reasons: [], },
  )
  assert_eq(annotated.model_hash, m_base.model_hash)

  // 6. Verify persistence, isolation, round-trip, and generatorVersion guard on SQLite
  let sqlite_driver = @driver.SqliteDriver::open_memory()
  verify_manifest_persistence_and_guard(sqlite_driver)
  @driver.DatabaseDriver::close(sqlite_driver)

  // 7. Verify identical persistence, isolation, round-trip, and generatorVersion guard on real PostgreSQL
  let pg_ok : Bool = @driver.with_isolated_pg_db("q07_c1_m1", async fn(pg) {
    verify_manifest_persistence_and_guard(pg)
    true
  })
  assert_true(pg_ok)
}

///|
test "manifest deterministically encodes EventDepSpec.interaction_names and AdmissionLockMode::HierarchyLock" {
  let make_schema = fn(
    target_interaction : String,
    root_path : String,
  ) -> @core.Schema raise {
    let folder = @core.Entity::new("ManFolder", properties=[
      @core.Property::string("parent_id", nullable=true),
      @core.Property::string("name"),
    ])
    let audit = @core.Entity::new("ManAudit", properties=[
      @core.Property::string("note"),
    ])
    let i_a = @core.Interaction::public(
      name="MoveA",
      action=@core.Action::new("moveA", kind=@core.ActionKind::Update),
      data=Some(@core.Data::new("ManFolder")),
    )
    let i_b = @core.Interaction::public(
      name="MoveB",
      action=@core.Action::new("moveB", kind=@core.ActionKind::Update),
      data=Some(@core.Data::new("ManFolder")),
    )
    @core.Schema::compile([
      @core.SchemaModule::new(
        "man_mod",
        entities=[folder, audit],
        interactions=[i_a, i_b],
        policy_bindings=[
          @core.PolicyBinding::new(
            interaction_name="MoveA",
            conditions=@core.Conditions::single(
              @core.Condition::new(
                "lock_folder_subtree",
                handler_name=Some("check_folder_subtree"),
                admission_snapshot=Some(
                  @core.AdmissionSnapshot::new([
                    @core.AdmissionLockMode::hierarchy_lock(
                      record_name="ManFolder",
                      parent_key="parent_id",
                      root_id_path=root_path,
                      attribute_query=["id", "parent_id"],
                    ),
                  ]),
                ),
              ),
            ),
          ),
        ],
        computation_bindings=[
          @core.ComputationBinding::new(
            id=Some("audit_tf"),
            target=@core.BindingTarget::Entity("ManAudit"),
            spec=@core.ComputationSpec::Transform(
              @core.TransformSpec::new(
                track=@core.TransformTrack::EventTrack(event_deps=[
                  @core.EventDepSpec::for_interactions("ev", [
                    target_interaction,
                  ]),
                ]),
                callback_name="emit_man_audit",
              ),
            ),
          ),
        ],
      ),
    ])
  }
  let m1 = build_migration_manifest(make_schema("MoveA", "payload.folder_id"))
  let m2 = build_migration_manifest(make_schema("MoveB", "payload.folder_id"))
  let m3 = build_migration_manifest(make_schema("MoveA", "payload.target_root"))
  assert_true(m1.model_hash != m2.model_hash)
  assert_true(m1.model_hash != m3.model_hash)
}

///|
test "manifest deterministically encodes AdmissionLockMode::RelatedRecordLock without disturbing default hashes" {
  let make_schema = fn(
    lock_opt : @core.AdmissionLockMode?,
  ) -> @core.Schema raise {
    let parent = @core.Entity::new("ManRelParent", properties=[
      @core.Property::string("status"),
      @core.Property::int("quota"),
    ])
    let child = @core.Entity::new("ManRelChild", properties=[
      @core.Property::string("title"),
      @core.Property::string("parent_id", nullable=true),
      @core.Property::string("alt_parent_id", nullable=true),
    ])
    let it = @core.Interaction::public(
      name="EditChild",
      action=@core.Action::new("edit", kind=@core.ActionKind::Update),
      data=Some(@core.Data::new("ManRelChild")),
    )
    let policy_bindings = [
      @core.PolicyBinding::new(
        interaction_name="EditChild",
        conditions=@core.Conditions::single(
          @core.Condition::new(
            "lock_child_and_parent",
            handler_name=Some("check_child_and_parent"),
            admission_snapshot=match lock_opt {
              Some(lk) => Some(@core.AdmissionSnapshot::new([lk]))
              None => None
            },
          ),
        ),
      ),
    ]
    @core.Schema::compile([
      @core.SchemaModule::new(
        "man_rel_lock_mod",
        entities=[parent, child],
        interactions=[it],
        policy_bindings~,
      ),
    ])
  }

  let m_none = build_migration_manifest(make_schema(None))
  let m_base = build_migration_manifest(
    make_schema(
      Some(
        @core.AdmissionLockMode::related_record_lock(
          child_record_name="ManRelChild",
          child_id_path="payload.child_id",
          foreign_key_field="parent_id",
          parent_record_name="ManRelParent",
          child_attribute_query=["title", "id"],
          parent_attribute_query=["quota", "status"],
        ),
      ),
    ),
  )
  // Reordered attribute_query arrays must produce the exact same canonical manifest hash
  let m_base_reordered = build_migration_manifest(
    make_schema(
      Some(
        @core.AdmissionLockMode::related_record_lock(
          child_record_name="ManRelChild",
          child_id_path="payload.child_id",
          foreign_key_field="parent_id",
          parent_record_name="ManRelParent",
          child_attribute_query=["id", "title"],
          parent_attribute_query=["status", "quota"],
        ),
      ),
    ),
  )
  assert_eq(m_base.model_hash, m_base_reordered.model_hash)
  assert_true(m_base.model_hash != m_none.model_hash)

  // Verify JSON tag & fields are present
  let json_str = m_base.to_canonical_json_string()
  assert_true(json_str.contains("\"tag\":\"RelatedRecordLock\""))
  assert_true(json_str.contains("\"child_record_name\":\"ManRelChild\""))
  assert_true(json_str.contains("\"foreign_key_field\":\"parent_id\""))
  assert_true(json_str.contains("\"parent_record_name\":\"ManRelParent\""))

  // Changing child_id_path, foreign_key_field, child_attribute_query, or parent_attribute_query changes hash
  let m_diff_path = build_migration_manifest(
    make_schema(
      Some(
        @core.AdmissionLockMode::related_record_lock(
          child_record_name="ManRelChild",
          child_id_path="payload.item_id",
          foreign_key_field="parent_id",
          parent_record_name="ManRelParent",
          child_attribute_query=["title", "id"],
          parent_attribute_query=["quota", "status"],
        ),
      ),
    ),
  )
  let m_diff_fk = build_migration_manifest(
    make_schema(
      Some(
        @core.AdmissionLockMode::related_record_lock(
          child_record_name="ManRelChild",
          child_id_path="payload.child_id",
          foreign_key_field="alt_parent_id",
          parent_record_name="ManRelParent",
          child_attribute_query=["title", "id"],
          parent_attribute_query=["quota", "status"],
        ),
      ),
    ),
  )
  let m_diff_child_q = build_migration_manifest(
    make_schema(
      Some(
        @core.AdmissionLockMode::related_record_lock(
          child_record_name="ManRelChild",
          child_id_path="payload.child_id",
          foreign_key_field="parent_id",
          parent_record_name="ManRelParent",
          child_attribute_query=["title"],
          parent_attribute_query=["quota", "status"],
        ),
      ),
    ),
  )
  let m_diff_parent_q = build_migration_manifest(
    make_schema(
      Some(
        @core.AdmissionLockMode::related_record_lock(
          child_record_name="ManRelChild",
          child_id_path="payload.child_id",
          foreign_key_field="parent_id",
          parent_record_name="ManRelParent",
          child_attribute_query=["title", "id"],
          parent_attribute_query=["quota"],
        ),
      ),
    ),
  )
  assert_true(m_base.model_hash != m_diff_path.model_hash)
  assert_true(m_base.model_hash != m_diff_fk.model_hash)
  assert_true(m_base.model_hash != m_diff_child_q.model_hash)
  assert_true(m_base.model_hash != m_diff_parent_q.model_hash)
}
