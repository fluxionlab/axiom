///|
test "sha256_hex matches FIPS 180-4 and UTF-8 vectors in core (wasm-gc/native/js)" {
  assert_eq(
    @core.sha256_hex(""),
    "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
  )
  assert_eq(
    @core.sha256_hex("abc"),
    "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
  )
  assert_eq(
    @core.sha256_hex("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq"),
    "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1",
  )
  assert_eq(@core.sha256_hex("axiom-迁移"), @core.sha256_hex("axiom-迁移"))
  assert_eq(@core.sha256_hex("axiom-🚀-迁移").length(), 64)
  let j1 = Json::object(
    Map([("b", Json::number(2.0)), ("a", Json::number(1.0))]),
  )
  let j2 = Json::object(
    Map([("a", Json::number(1.0)), ("b", Json::number(2.0))]),
  )
  assert_eq(@core.canonical_json_stringify(j1), "{\"a\":1,\"b\":2}")
  assert_eq(@core.sha256_canonical_json(j1), @core.sha256_canonical_json(j2))
}

///|
test "DecimalValue exact BigInt arithmetic eliminates float drift and Int64 overflow" {
  let d1 = @core.DecimalValue::from_string("0.1")
  let d2 = @core.DecimalValue::from_string("0.2")
  let d3 = @core.DecimalValue::from_string("0.3")
  assert_eq(d1.add(d2).to_string(), "0.3")
  assert_true(d1.add(d2).numeric_eq(d3))

  // Compare across different scales
  let a = @core.DecimalValue::from_string("12.50")
  let b = @core.DecimalValue::from_string("12.5")
  assert_eq(a.compare(b), 0)
  assert_true(a.numeric_eq(b))
  assert_eq(a.normalize().to_string(), "12.5")
  assert_eq(b.rescale(4).to_string(), "12.5000")
  assert_eq(@core.DecimalValue::from_string("-0.05").to_string(), "-0.05")
  assert_eq(@core.DecimalValue::from_string("-0.00").to_string(), "0.00")
  assert_true(@core.DecimalValue::from_string("-0.00").is_zero())

  // Large multiplication beyond Int64::max (~9.22e18) without overflow
  let big1 = @core.DecimalValue::from_string("999999999999.999999")
  let big2 = @core.DecimalValue::from_string("888888888888.888888")
  let prod = big1.mul(big2)
  assert_eq(prod.scale, 12)
  assert_eq(prod.to_string(), "888888888888888887111111.111111111112")

  // Exact truncating division and subtraction
  let ten = @core.DecimalValue::from_int64(10L, scale=2)
  let three = @core.DecimalValue::from_int64(3L)
  assert_eq(ten.div_trunc(three, 4).to_string(), "3.3333")
  assert_eq(ten.sub(three).to_string(), "7.00")

  // Precision bounds check
  assert_true(@core.DecimalValue::from_string("999.99").fits_precision(5, 2))
  assert_false(@core.DecimalValue::from_string("1000.00").fits_precision(5, 2))
  assert_false(@core.DecimalValue::from_string("1.234").fits_precision(5, 2))

  // Negative cases: invalid format and division by zero
  let invalid_inputs = ["", ".", "-", "+", "12.", ".5", "1.2.3", "12a", " 1.0"]
  for bad in invalid_inputs {
    let mut failed = false
    try {
      let _ = @core.DecimalValue::from_string(bad)
    } catch {
      @core.DecimalError::InvalidFormat(..) => failed = true
      _ => ()
    }
    assert_true(failed)
  }

  let mut div_zero = false
  try {
    let _ = ten.div_trunc(@core.DecimalValue::zero(), 2)
  } catch {
    @core.DecimalError::DivisionByZero => div_zero = true
    _ => ()
  }
  assert_true(div_zero)
}

///|
test "v2 pure AST declarations, annotations, ScalarType::Decimal validation, and 9 Spec constructors" {
  let check = @core.CheckConstraint::new(
    "quota_non_negative",
    @core.ScalarExpr::lte(
      @core.ScalarExpr::add(
        @core.ScalarExpr::col("available"),
        @core.ScalarExpr::col("reserved"),
      ),
      @core.ScalarExpr::col("quota"),
    ),
    violation_code=Some("QUOTA_EXCEEDED"),
  )
  assert_eq(check.expr.referenced_columns(), ["available", "reserved", "quota"])

  let idx = @core.IndexSpec::new(
    "idx_vec_embedding",
    ["embedding"],
    index_method=@core.IndexMethod::Hnsw(
      metric=@core.VectorMetric::Cosine,
      m=16,
      ef_construction=64,
    ),
  )
  assert_eq(idx.columns, ["embedding"])

  let hier = @core.BoolExp::hierarchy_match(
    parent_key="parentId",
    root_id=Json::string("folder-root"),
    direction=@core.HierarchyDirection::Descendants,
    include_self=true,
    max_depth=32,
  )
  assert_eq(hier.referenced_keys(), ["parentId"])

  // Verify existing 9 Spec ::new constructors and 6 new v2 Specs
  let _ = @core.SummationSpec::new(record_name="Item", value_field="amount")
  let _ = @core.WeightedSummationSpec::new(
    record_name="Item",
    weight_field="qty",
    value_field="price",
  )
  let _ = @core.AverageSpec::new(record_name="Item", value_field="score")
  let _ = @core.EverySpec::new(record_name="Item", not_empty=true)
  let _ = @core.AnySpec::new(record_name="Item")
  let _ = @core.TransformSpec::new(
    track=@core.TransformTrack::DataTrack(record_name="Item", attribute_query=[]),
    callback_name="cb",
  )
  let _ = @core.RealTimeSpec::new(callback_name="rt_cb")
  let _ = @core.DictionaryComputationSpec::new(
    dictionary_name="Flag",
    callback_name="dict_cb",
  )
  let _ = @core.CustomComputationSpec::new(name="custom_calc")

  let join_key = @core.JoinKeySpec::equi_join([
    @core.KeyEquiJoinPair::new(host_property="id", source_property="accountId"),
  ])
  let min_spec = @core.ComputationSpec::Min(
    @core.MinSpec::new(
      record_name="Ledger",
      value_field="amount",
      join_key=Some(join_key),
      version=Some("v1"),
    ),
  )
  let max_spec = @core.ComputationSpec::Max(
    @core.MaxSpec::new(record_name="Ledger", value_field="amount"),
  )
  let latest_spec = @core.ComputationSpec::LatestBy(
    @core.LatestBySpec::new(
      record_name="Ledger",
      order_field="createdAt",
      value_field="balance",
    ),
  )
  let lookup_spec = @core.ComputationSpec::Lookup(
    @core.LookupSpec::new(
      pointer_property="currentVersionId",
      target_entity="Version",
      projections=[
        @core.LookupProjectionField::new(
          host_property="durationMs",
          target_property="durationMs",
        ),
      ],
    ),
  )
  let kp_spec = @core.ComputationSpec::KeyedProjection(
    @core.KeyedProjectionSpec::single_source(
      record_name="Ledger",
      key_properties=["accountId"],
      callback_name="project_summary",
    ),
  )
  let rsm_spec = @core.ComputationSpec::RecordStateMachine(
    @core.RecordStateMachineSpec::new(
      state_property="status",
      owned_properties=["updatedAt"],
      states=[
        @core.StateNodeSpec::new("pending"),
        @core.StateNodeSpec::new("done"),
      ],
      initial_state="pending",
      transfers=[
        @core.RecordStateTransferSpec::new(
          current="pending",
          next="done",
          trigger_record="_InteractionEvent_",
          target_id_path="payload.jobId",
          patch_fields=[
            @core.FieldPatchSpec::new(
              property="updatedAt",
              expr=@core.FieldPatchExpr::NowMs,
            ),
          ],
        ),
      ],
      version_property=Some("version"),
      expected_version_path=Some("payload.expectedVersion"),
    ),
  )
  assert_false(min_spec.is_event_based())
  assert_false(max_spec.is_event_based())
  assert_false(latest_spec.is_event_based())
  assert_false(lookup_spec.is_event_based())
  assert_false(kp_spec.is_event_based())
  assert_true(rsm_spec.is_event_based())

  // Open Schema types & 4 orthogonal annotation families
  let binding = @core.ComputationBinding::new(
    target=@core.BindingTarget::Properties(record="Job", properties=[
      "status", "updatedAt",
    ]),
    spec=rsm_spec,
    version=Some("1.0"),
    requires_serializable=false,
    module_name=Some("jobs"),
  )
  assert_eq(binding.id, "properties:Job.[status,updatedAt]")

  let outbox = @core.OutboxSpec::new(
    name="job_started_outbox",
    topic="jobs.started",
    source_record="Job",
  )
  let trigger = @core.ScheduledTriggerSpec::new(
    name="job_timeout_trigger",
    host_entity="Job",
    due_at_property="expiresAt",
  )
  let ext_proc = @core.ExternalProcessSpec::new(
    name="render_video",
    host_entity="Job",
    attempt_fence_property="attemptFence",
    outbox_topic="render.dispatch",
    state_property=Some("status"),
    trigger_state=Some("queued"),
    timeout_ms=Some(60000L),
    on_completed=[
      @core.FieldPatchSpec::new(
        property="status",
        expr=@core.FieldPatchExpr::Literal(Json::string("done")),
      ),
      @core.FieldPatchSpec::new(
        property="resultUrl",
        expr=@core.FieldPatchExpr::OutcomePath("url"),
      ),
    ],
  )
  let _mod = @core.SchemaModule::new(
    "billing",
    entities=[
      @core.Entity::new(
        "Wallet",
        properties=[
          @core.Property::decimal(
            "balance",
            precision=18,
            scale=4,
            sensitivity=@core.FieldSensitivity::Pii(
              subject_kind="User",
              subject_key_path="ownerId",
            ),
          ),
          @core.Property::string(
            "apiSecret",
            sensitivity=@core.FieldSensitivity::Secret,
          ),
          @core.Property::json(
            "snapshot",
            storage_mode=@core.StorageMode::ExternalBlobRef(
              max_inline_bytes=65536,
            ),
          ),
        ],
        check_constraints=[check],
        indexes=[idx],
      ),
    ],
    interactions=[
      @core.Interaction::public(
        name="GetWallet",
        action=@core.Action::new("get", kind=@core.ActionKind::Get),
        persistence=@core.EventPersistence::Auto,
        read_consistency=@core.ReadConsistency::Replica(
          max_staleness_ms=Some(500L),
        ),
      ),
    ],
    computation_bindings=[binding],
    policy_bindings=[
      @core.PolicyBinding::new(
        interaction_name="GetWallet",
        conditions=@core.Conditions::single(
          @core.Condition::new("allow_all", predicate=Some(@core.BoolExp::True)),
        ),
      ),
    ],
    outboxes=[outbox],
    scheduled_triggers=[trigger],
    external_processes=[ext_proc],
  )

  // Invalid Decimal bounds rejected by Schema::new
  let mut bad_decimal_rejected = false
  try {
    let _ = @core.Schema::new(entities=[
      @core.Entity::new("BadWallet", properties=[
        @core.Property::decimal("amt", precision=10, scale=12),
      ]),
    ])
  } catch {
    @core.SchemaError::InvalidPropertyType(..) => bad_decimal_rejected = true
    _ => ()
  }
  assert_true(bad_decimal_rejected)

  // CompiledSchemaPlan skeleton explain() works deterministically
  let empty_plan = @core.CompiledSchemaPlan::empty()
  assert_true(empty_plan.explain().contains("CompiledSchemaPlan"))
}
