///|
fn assert_runtime_invalid_payload(
  f : () -> Map[String, @driver.SqlValue] raise @runtime.RuntimeError,
  expected_interaction : String,
  context : String,
) -> String raise {
  let res : Result[Map[String, @driver.SqlValue], @runtime.RuntimeError] = Ok(
    f(),
  ) catch {
    e => Err(e)
  }
  match res {
    Ok(_) =>
      fail("expected RuntimeError::InvalidPayload for " + context + ", got Ok")
    Err(@runtime.RuntimeError::InvalidPayload(interaction~, detail~)) => {
      assert_eq(interaction, expected_interaction)
      detail
    }
    Err(other) =>
      fail(
        "expected RuntimeError::InvalidPayload for " +
        context +
        ", got " +
        Debug::to_repr(other).to_string(),
      )
  }
}

///|
fn build_runtime_codec_schema() -> @core.Schema raise {
  let org = @core.Entity::new("CodecOrg", properties=[
    @core.Property::string("name", nullable=false),
    @core.Property::string(
      "org_secret",
      sensitivity=@core.FieldSensitivity::Secret,
    ),
  ])
  let account = @core.Entity::new("CodecAccount", properties=[
    @core.Property::string("holder", nullable=false),
    @core.Property::decimal("balance", precision=18, scale=4),
    @core.Property::int("external_seq"),
    @core.Property::boolean("verified"),
    @core.Property::bytes("key_hash"),
    @core.Property::json("settings"),
    @core.Property::string(
      "email",
      sensitivity=@core.FieldSensitivity::Pii(
        subject_kind="CodecAccount",
        subject_key_path="id",
      ),
    ),
    @core.Property::string(
      "api_token",
      sensitivity=@core.FieldSensitivity::Secret,
    ),
    @core.Property::string(
      "ssn",
      sensitivity=@core.FieldSensitivity::SecretPii(
        subject_kind="CodecAccount",
        subject_key_path="id",
      ),
    ),
  ])
  let verified_account = @core.Entity::filtered(
    "VerifiedCodecAccount",
    base_entity="CodecAccount",
    match_exp=@core.BoolExp::atom(
      "verified",
      @core.MatchOp::eq(Json::boolean(true)),
    ),
  )
  let rel_org_acct = @core.Relation::new(
    name=Some("CodecOrgAccounts"),
    source="CodecOrg",
    source_property="accounts",
    target="CodecAccount",
    target_property="org",
    cardinality=@core.Cardinality::OneToMany,
  )
  let create_acct = @core.Interaction::public(
    name="create_codec_account",
    action=@core.Action::new("create_codec_account"),
    idempotency=Some(@core.IdempotencySpec::new("payload.req_id")),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "id",
          @core.PayloadItemType::Scalar(@core.ScalarType::Id),
          required=true,
        ),
        @core.PayloadItem::new(
          "holder",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
          required=true,
        ),
        @core.PayloadItem::new(
          "balance",
          @core.PayloadItemType::Scalar(
            @core.ScalarType::Decimal(precision=18, scale=4),
          ),
          required=true,
        ),
        @core.PayloadItem::new(
          "external_seq",
          @core.PayloadItemType::Scalar(@core.ScalarType::Int),
          required=true,
        ),
        @core.PayloadItem::new(
          "verified",
          @core.PayloadItemType::Scalar(@core.ScalarType::Boolean),
          required=true,
        ),
        @core.PayloadItem::new(
          "key_hash",
          @core.PayloadItemType::Scalar(@core.ScalarType::Bytes),
          required=true,
        ),
        @core.PayloadItem::new(
          "settings",
          @core.PayloadItemType::Scalar(@core.ScalarType::Json),
          required=false,
        ),
        @core.PayloadItem::new(
          "org",
          @core.PayloadItemType::EntityRef("CodecOrg"),
          is_ref=true,
          required=true,
        ),
        @core.PayloadItem::new(
          "email",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
          required=false,
          sensitivity=@core.FieldSensitivity::Pii(
            subject_kind="CodecAccount",
            subject_key_path="id",
          ),
        ),
        @core.PayloadItem::new(
          "api_token",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
          required=false,
          sensitivity=@core.FieldSensitivity::Secret,
        ),
        @core.PayloadItem::new(
          "ssn",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
          required=false,
          sensitivity=@core.FieldSensitivity::SecretPii(
            subject_kind="CodecAccount",
            subject_key_path="id",
          ),
        ),
        @core.PayloadItem::new(
          "secret_pin",
          @core.PayloadItemType::Scalar(@core.ScalarType::Int),
          required=false,
          sensitivity=@core.FieldSensitivity::SecretPii(
            subject_kind="CodecAccount",
            subject_key_path="id",
          ),
        ),
      ]),
    ),
  )
  let update_acct = @core.Interaction::public(
    name="update_codec_account",
    action=@core.Action::new("update_codec_account"),
    data=Some(@core.Data::new("CodecAccount")),
  )
  @core.Schema::compile(
    [
      @core.SchemaModule::new(
        "m_runtime_codec",
        entities=[org, account, verified_account],
        relations=[rel_org_acct],
        interactions=[create_acct, update_acct],
      ),
    ],
    options=@core.CompileOptions::strict(),
  )
}

///|
test "runtime: decode_interaction_payload_json and decode_entity_patch_json return structured InvalidPayload and scrub secrets" {
  let schema = build_runtime_codec_schema()

  // Invalid decimal scale -> RuntimeError::InvalidPayload
  let j_bad_dec = @json.parse(
    "{\"id\":\"a1\",\"holder\":\"Alice\",\"balance\":\"1.12345\",\"external_seq\":1,\"verified\":true,\"key_hash\":\"aa\",\"org\":\"o1\"}",
  )
  let _ = assert_runtime_invalid_payload(
    () => {
      @runtime.decode_interaction_payload_json(
        schema, "create_codec_account", j_bad_dec,
      )
    },
    "create_codec_account",
    "over-scale decimal in interaction payload",
  )

  // Invalid boolean string -> RuntimeError::InvalidPayload
  let j_bad_bool = @json.parse(
    "{\"id\":\"a1\",\"holder\":\"Alice\",\"balance\":\"1.00\",\"external_seq\":1,\"verified\":\"true\",\"key_hash\":\"aa\",\"org\":\"o1\"}",
  )
  let _ = assert_runtime_invalid_payload(
    () => {
      @runtime.decode_interaction_payload_json(
        schema, "create_codec_account", j_bad_bool,
      )
    },
    "create_codec_account",
    "string boolean in interaction payload",
  )

  // SecretPii payload decode failure must not echo secret literal
  let j_bad_sec = @json.parse(
    "{\"id\":\"a1\",\"holder\":\"Alice\",\"balance\":\"1.00\",\"external_seq\":1,\"verified\":true,\"key_hash\":\"aa\",\"org\":\"o1\",\"secret_pin\":\"MY_SECRET_PIN_XYZ\"}",
  )
  let detail = assert_runtime_invalid_payload(
    () => {
      @runtime.decode_interaction_payload_json(
        schema, "create_codec_account", j_bad_sec,
      )
    },
    "create_codec_account",
    "secret_pin scrubbed in InvalidPayload",
  )
  assert_false(detail.contains("MY_SECRET_PIN_XYZ"))

  // Entity patch unknown field & disallowed id -> RuntimeError::InvalidPayload
  let j_unknown = @json.parse("{\"nonexistent\":123}")
  let _ = assert_runtime_invalid_payload(
    () => @runtime.decode_entity_patch_json(schema, "CodecAccount", j_unknown),
    "CodecAccount",
    "unknown field in entity patch",
  )
  let j_disallowed_id = @json.parse("{\"id\":\"a1\",\"holder\":\"Bob\"}")
  let _ = assert_runtime_invalid_payload(
    () => {
      @runtime.decode_entity_patch_json(
        schema,
        "CodecAccount",
        j_disallowed_id,
        options=@storage.JsonDecodeOptions::new(allow_id_field=false),
      )
    },
    "CodecAccount",
    "disallowed id in entity patch",
  )
}

///|
async fn run_runtime_codec_e2e(driver : &@driver.DatabaseDriver) -> Unit {
  let schema = build_runtime_codec_schema()
  let clock = @runtime.ManualClock::new(initial_ms=1_700_000_000_000L)
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    @kernel.Cap::mint(),
    clock~,
  )

  ctrl.register_action("create_codec_account", async fn(wctx, ictx) {
    let fields : Map[String, @driver.SqlValue] = Map([])
    ictx.payload.each(fn(k, v) { if k != "req_id" { fields.set(k, v) } })
    let _ = wctx.create_fact("CodecAccount", fields)
  })
  ctrl.register_action("update_codec_account", async fn(wctx, ictx) {
    let id = match ictx.payload.get("id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ =>
        raise @runtime.RuntimeError::InvalidPayload(
          interaction="update_codec_account",
          detail="missing id",
        )
    }
    let patch : Map[String, @driver.SqlValue] = Map([])
    ictx.payload.each(fn(k, v) { if k != "id" { patch.set(k, v) } })
    let _ = wctx.update_fact(
      "CodecAccount",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(id)),
      patch,
    )
  })
  ctrl.setup()

  // Seed parent Org with a secret field
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "CodecOrg",
      Map([
        ("id", @driver.SqlValue::Text("org-1")),
        ("name", @driver.SqlValue::Text("Acme Fin")),
        ("org_secret", @driver.SqlValue::Text("ORG_TOP_SECRET_777")),
      ]),
    )

  // Decode inbound JSON payload with > 2^53-1 Int64, Decimal(18,4), Bool, Bytes, Json, EntityRef, and implicit req_id
  let create_raw_str =
    #|{
    #|  "id": "acct-1",
    #|  "holder": "Alice",
    #|  "balance": "987654321.1250",
    #|  "external_seq": 9007199254740997,
    #|  "verified": true,
    #|  "key_hash": "cafebabe00",
    #|  "settings": {"alerts": true, "limit": 5},
    #|  "org": {"id": "org-1"},
    #|  "email": "alice@pii.test",
    #|  "api_token": "tok_live_secret_888",
    #|  "ssn": "SSN-SECRET-PII-555",
    #|  "req_id": "idem-create-1"
    #|}
  let create_raw = @json.parse(create_raw_str)
  let payload = ctrl.decode_interaction_payload_json(
    "create_codec_account", create_raw,
  )
  let _ = ctrl.dispatch(
    "create_codec_account",
    @runtime.InteractionContext::new(payload~),
  )

  // Query via FilteredEntity view with hydrated parent relation and encode via Controller::encode_record_json
  let recs = ctrl.find_records(
    "VerifiedCodecAccount",
    query=@storage.AttributeQuery::Tree(fields=["*"], relations=[
      @storage.RelationQuery::new("org", fields=["*"]),
    ]),
  )
  assert_eq(recs.length(), 1)
  let encoded = ctrl.encode_record_json("VerifiedCodecAccount", recs[0])
  let enc_str = encoded.stringify()

  // Verify zero @secret / @secretPii leakage on both root and hydrated relation, while @pii is preserved
  assert_false(enc_str.contains("tok_live_secret_888"))
  assert_false(enc_str.contains("SSN-SECRET-PII-555"))
  assert_false(enc_str.contains("ORG_TOP_SECRET_777"))
  assert_true(enc_str.contains("alice@pii.test"))
  assert_true(enc_str.contains("\"9007199254740997\""))
  assert_true(enc_str.contains("\"987654321.1250\""))
  assert_true(enc_str.contains("\"cafebabe00\""))
  assert_true(enc_str.contains("Acme Fin"))

  // Round-trip: encode without relations -> decode_entity_patch_json -> dispatch update -> re-verify DB
  let flat_encoded = ctrl.encode_record_json(
    "CodecAccount",
    recs[0],
    options=@storage.RecordJsonEncodeOptions::new(include_relations=false),
  )
  let patch_fields = ctrl.decode_entity_patch_json("CodecAccount", flat_encoded)
  assert_eq(
    patch_fields.get("external_seq"),
    Some(@driver.SqlValue::Int(9007199254740997L)),
  )
  assert_eq(
    patch_fields.get("balance"),
    Some(
      @driver.SqlValue::Decimal(
        @core.DecimalValue::from_string("987654321.1250"),
      ),
    ),
  )
  assert_eq(patch_fields.get("verified"), Some(@driver.SqlValue::Bool(true)))
  assert_eq(
    patch_fields.get("key_hash"),
    Some(
      @driver.SqlValue::Bytes(
        Bytes::from_array([b'\xca', b'\xfe', b'\xba', b'\xbe', b'\x00']),
      ),
    ),
  )
  assert_eq(patch_fields.get("api_token"), None)
  assert_eq(patch_fields.get("ssn"), None)

  // Also test data-fallback interaction decoding on update_codec_account
  let update_payload = ctrl.decode_interaction_payload_json(
    "update_codec_account", flat_encoded,
  )
  let _ = ctrl.dispatch(
    "update_codec_account",
    @runtime.InteractionContext::new(payload=update_payload),
  )
  let after_update = ctrl.find_records(
    "CodecAccount",
    match_exp=@storage.MatchExp::Eq("id", @driver.SqlValue::Text("acct-1")),
  )
  assert_eq(after_update.length(), 1)
  assert_eq(
    after_update[0].get("external_seq"),
    Some(@driver.SqlValue::Int(9007199254740997L)),
  )
  assert_eq(
    after_update[0].get("balance"),
    Some(
      @driver.SqlValue::Decimal(
        @core.DecimalValue::from_string("987654321.1250"),
      ),
    ),
  )
}

///|
async test "runtime: Controller schema codec end-to-end round-trip and secret redaction on SQLite and PostgreSQL" {
  let sqlite = @driver.SqliteDriver::open_memory()
  run_runtime_codec_e2e(sqlite)
  @driver.DatabaseDriver::close(sqlite)

  @driver.with_isolated_pg_db("v21_schema_codec_runtime", async fn(pg) {
    run_runtime_codec_e2e(pg)
  })
}

///|
fn build_runtime_merged_codec_schema() -> @core.Schema raise {
  let org = @core.Entity::new("QuotaOrg", properties=[
    @core.Property::string("label", nullable=false),
  ])
  let acct = @core.Entity::new("QuotaAccount", properties=[
    @core.Property::string("holder", nullable=false),
    @core.Property::decimal("quota", precision=18, scale=0),
    @core.Property::boolean("verified"),
    @core.Property::string("override_col", nullable=true),
    @core.Property::int(
      "secret_pin",
      sensitivity=@core.FieldSensitivity::Secret,
    ),
    @core.Property::int(
      "overridden_secret",
      sensitivity=@core.FieldSensitivity::Secret,
    ),
  ])
  let verified_acct = @core.Entity::filtered(
    "VerifiedQuotaAccount",
    base_entity="QuotaAccount",
    match_exp=@core.BoolExp::atom(
      "verified",
      @core.MatchOp::eq(Json::boolean(true)),
    ),
  )
  let rel_links = @core.Relation::new(
    name=Some("QuotaLinks"),
    source="QuotaOrg",
    source_property="links",
    target="QuotaAccount",
    target_property="orgs",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::decimal("weight", precision=10, scale=2),
      @core.Property::int(
        "edge_secret_pin",
        sensitivity=@core.FieldSensitivity::Secret,
      ),
    ],
  )
  let patch_quota_merged = @core.Interaction::public(
    name="patch_quota_merged",
    action=@core.Action::new(
      "patch_quota_merged",
      kind=@core.ActionKind::Update,
    ),
    data=Some(@core.Data::new("QuotaAccount")),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "expected_version",
          @core.PayloadItemType::Scalar(@core.ScalarType::Int),
          required=true,
        ),
        @core.PayloadItem::new(
          "override_col",
          @core.PayloadItemType::Scalar(@core.ScalarType::Int),
          required=false,
        ),
        @core.PayloadItem::new(
          "overridden_secret",
          @core.PayloadItemType::Scalar(@core.ScalarType::Int),
          required=false,
          sensitivity=@core.FieldSensitivity::Public,
        ),
        @core.PayloadItem::new(
          "ctrl_secret",
          @core.PayloadItemType::Scalar(@core.ScalarType::Int),
          required=false,
          sensitivity=@core.FieldSensitivity::Secret,
        ),
      ]),
    ),
    idempotency=Some(@core.IdempotencySpec::new("payload.req_id")),
  )
  let patch_verified_merged = @core.Interaction::public(
    name="patch_verified_merged",
    action=@core.Action::new(
      "patch_verified_merged",
      kind=@core.ActionKind::Update,
    ),
    data=Some(@core.Data::new("VerifiedQuotaAccount")),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "expected_version",
          @core.PayloadItemType::Scalar(@core.ScalarType::Int),
          required=true,
        ),
      ]),
    ),
  )
  let patch_link_merged = @core.Interaction::public(
    name="patch_link_merged",
    action=@core.Action::new("patch_link_merged", kind=@core.ActionKind::Update),
    data=Some(@core.Data::new("QuotaLinks")),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "expected_version",
          @core.PayloadItemType::Scalar(@core.ScalarType::Int),
          required=true,
        ),
      ]),
    ),
  )
  @core.Schema::compile(
    [
      @core.SchemaModule::new(
        "m_runtime_merged_codec",
        entities=[org, acct, verified_acct],
        relations=[rel_links],
        interactions=[
          patch_quota_merged, patch_verified_merged, patch_link_merged,
        ],
      ),
    ],
    options=@core.CompileOptions::strict(),
  )
}

///|
test "runtime: decode_interaction_payload_json merges data and payload with structured InvalidPayload and secret scrubbing" {
  let schema = build_runtime_merged_codec_schema()

  // Positive: partial update omits non-null holder, decodes Entity Decimal(18,0) + Payload expected_version + override + idempotency
  let raw_ok = @json.parse(
    "{\"id\":\"qa-1\",\"quota\":\"500\",\"verified\":true,\"expected_version\":4,\"override_col\":12,\"req_id\":\"rt-idem-1\"}",
  )
  let storage_dec = @storage.decode_interaction_payload_fields_json(
    schema, "patch_quota_merged", raw_ok,
  )
  let runtime_dec = @runtime.decode_interaction_payload_json(
    schema, "patch_quota_merged", raw_ok,
  )
  assert_eq(runtime_dec, storage_dec)
  assert_eq(
    runtime_dec.get("quota"),
    Some(@driver.SqlValue::Decimal(@core.DecimalValue::from_string("500"))),
  )
  assert_eq(
    runtime_dec.get("expected_version"),
    Some(@driver.SqlValue::Int(4L)),
  )
  assert_eq(runtime_dec.get("override_col"), Some(@driver.SqlValue::Int(12L)))
  assert_eq(runtime_dec.get("holder"), None)

  // FilteredEntity & Relation positive decoding
  let filt_dec = @runtime.decode_interaction_payload_json(
    schema,
    "patch_verified_merged",
    @json.parse("{\"id\":\"qa-1\",\"quota\":\"700\",\"expected_version\":5}"),
  )
  assert_eq(
    filt_dec.get("quota"),
    Some(@driver.SqlValue::Decimal(@core.DecimalValue::from_string("700"))),
  )
  let rel_dec = @runtime.decode_interaction_payload_json(
    schema,
    "patch_link_merged",
    @json.parse(
      "{\"id\":\"ql-1\",\"source\":{\"id\":\"qo-1\"},\"target\":\"qa-1\",\"weight\":\"3.50\",\"expected_version\":6}",
    ),
  )
  assert_eq(rel_dec.get("source"), Some(@driver.SqlValue::Text("qo-1")))
  assert_eq(rel_dec.get("target"), Some(@driver.SqlValue::Text("qa-1")))
  assert_eq(
    rel_dec.get("weight"),
    Some(@driver.SqlValue::Decimal(@core.DecimalValue::from_string("3.50"))),
  )

  // Negative controls -> RuntimeError::InvalidPayload
  let j_frac = @json.parse("{\"quota\":\"500.25\",\"expected_version\":4}")
  let _ = assert_runtime_invalid_payload(
    () => {
      @runtime.decode_interaction_payload_json(
        schema, "patch_quota_merged", j_frac,
      )
    },
    "patch_quota_merged",
    "Decimal(18,0) fractional rejected in runtime merged decode",
  )
  let j_missing_req = @json.parse("{\"quota\":\"500\"}")
  let _ = assert_runtime_invalid_payload(
    () => {
      @runtime.decode_interaction_payload_json(
        schema, "patch_quota_merged", j_missing_req,
      )
    },
    "patch_quota_merged",
    "missing required PayloadItem expected_version",
  )
  let j_null_holder = @json.parse("{\"holder\":null,\"expected_version\":4}")
  let _ = assert_runtime_invalid_payload(
    () => {
      @runtime.decode_interaction_payload_json(
        schema, "patch_quota_merged", j_null_holder,
      )
    },
    "patch_quota_merged",
    "explicit null for non-nullable Entity property",
  )
  let j_unknown = @json.parse(
    "{\"quota\":\"500\",\"expected_version\":4,\"rogue\":1}",
  )
  let _ = assert_runtime_invalid_payload(
    () => {
      @runtime.decode_interaction_payload_json(
        schema, "patch_quota_merged", j_unknown,
      )
    },
    "patch_quota_merged",
    "unknown field rejected when allow_unknown_fields=false",
  )
  let ignored = @runtime.decode_interaction_payload_json(
    schema,
    "patch_quota_merged",
    j_unknown,
    allow_unknown_fields=true,
  )
  assert_eq(ignored.get("rogue"), None)

  // Secret scrubbing across Entity-only, Payload-only, same-name union, and Relation edge
  let j_ent_sec = @json.parse(
    "{\"secret_pin\":\"RT_ENT_SECRET_111\",\"expected_version\":4}",
  )
  let ent_sec_detail = assert_runtime_invalid_payload(
    () => {
      @runtime.decode_interaction_payload_json(
        schema, "patch_quota_merged", j_ent_sec,
      )
    },
    "patch_quota_merged",
    "runtime Entity-side secret scrubbed",
  )
  assert_false(ent_sec_detail.contains("RT_ENT_SECRET_111"))

  let j_pay_sec = @json.parse(
    "{\"ctrl_secret\":\"RT_PAY_SECRET_222\",\"expected_version\":4}",
  )
  let pay_sec_detail = assert_runtime_invalid_payload(
    () => {
      @runtime.decode_interaction_payload_json(
        schema, "patch_quota_merged", j_pay_sec,
      )
    },
    "patch_quota_merged",
    "runtime Payload-side secret scrubbed",
  )
  assert_false(pay_sec_detail.contains("RT_PAY_SECRET_222"))

  let j_union_sec = @json.parse(
    "{\"overridden_secret\":\"RT_UNION_SECRET_333\",\"expected_version\":4}",
  )
  let union_sec_detail = assert_runtime_invalid_payload(
    () => {
      @runtime.decode_interaction_payload_json(
        schema, "patch_quota_merged", j_union_sec,
      )
    },
    "patch_quota_merged",
    "runtime same-name Entity Secret + Payload Public union scrubbed",
  )
  assert_false(union_sec_detail.contains("RT_UNION_SECRET_333"))

  let j_rel_sec = @json.parse(
    "{\"edge_secret_pin\":\"RT_REL_SECRET_444\",\"expected_version\":6}",
  )
  let rel_sec_detail = assert_runtime_invalid_payload(
    () => {
      @runtime.decode_interaction_payload_json(
        schema, "patch_link_merged", j_rel_sec,
      )
    },
    "patch_link_merged",
    "runtime Relation edge secret scrubbed",
  )
  assert_false(rel_sec_detail.contains("RT_REL_SECRET_444"))
}

///|
async fn run_runtime_merged_codec_dispatch_e2e(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let schema = build_runtime_merged_codec_schema()
  let clock = @runtime.ManualClock::new(initial_ms=1_700_000_000_000L)
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    @kernel.Cap::mint(),
    clock~,
  )
  ctrl.register_action("patch_quota_merged", async fn(wctx, ictx) {
    let id = match ictx.payload.get("id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ =>
        raise @runtime.RuntimeError::InvalidPayload(
          interaction="patch_quota_merged",
          detail="missing id",
        )
    }
    let patch : Map[String, @driver.SqlValue] = Map([])
    match ictx.payload.get("quota") {
      Some(v) => patch.set("quota", v)
      None => ()
    }
    match ictx.payload.get("verified") {
      Some(v) => patch.set("verified", v)
      None => ()
    }
    let _ = wctx.update_fact(
      "QuotaAccount",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(id)),
      patch,
    )
  })
  ctrl.setup()

  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "QuotaAccount",
      Map([
        ("id", @driver.SqlValue::Text("qa-e2e-1")),
        ("holder", @driver.SqlValue::Text("Bob")),
        (
          "quota",
          @driver.SqlValue::Decimal(@core.DecimalValue::from_string("100")),
        ),
        ("verified", @driver.SqlValue::Bool(false)),
      ]),
    )

  // Controller::decode_interaction_payload_json decodes partial Entity + Payload control fields
  let decoded = ctrl.decode_interaction_payload_json(
    "patch_quota_merged",
    @json.parse(
      "{\"id\":\"qa-e2e-1\",\"quota\":\"250\",\"verified\":true,\"expected_version\":1,\"req_id\":\"rt-e2e-req-1\"}",
    ),
  )
  assert_eq(decoded.get("expected_version"), Some(@driver.SqlValue::Int(1L)))
  let _ = ctrl.dispatch(
    "patch_quota_merged",
    @runtime.InteractionContext::new(payload=decoded),
  )
  let rows = ctrl.find_records(
    "QuotaAccount",
    match_exp=@storage.MatchExp::Eq("id", @driver.SqlValue::Text("qa-e2e-1")),
  )
  assert_eq(rows.length(), 1)
  assert_eq(rows[0].get("holder"), Some(@driver.SqlValue::Text("Bob")))
  assert_eq(
    rows[0].get("quota"),
    Some(@driver.SqlValue::Decimal(@core.DecimalValue::from_string("250"))),
  )
  assert_eq(rows[0].get("verified"), Some(@driver.SqlValue::Bool(true)))

  // Controller wrapper also enforces Decimal(18, 0) rejection and secret scrubbing
  let j_ctrl_sec = @json.parse(
    "{\"overridden_secret\":\"CTRL_SECRET_999\",\"expected_version\":2}",
  )
  let bad_detail = assert_runtime_invalid_payload(
    () => ctrl.decode_interaction_payload_json("patch_quota_merged", j_ctrl_sec),
    "patch_quota_merged",
    "Controller wrapper scrubs union secret",
  )
  assert_false(bad_detail.contains("CTRL_SECRET_999"))
}

///|
async test "runtime: Controller::decode_interaction_payload_json merged data+payload round-trip on SQLite and PostgreSQL" {
  let sqlite = @driver.SqliteDriver::open_memory()
  run_runtime_merged_codec_dispatch_e2e(sqlite)
  @driver.DatabaseDriver::close(sqlite)

  @driver.with_isolated_pg_db("v21_merged_codec_runtime", async fn(pg) {
    run_runtime_merged_codec_dispatch_e2e(pg)
  })
}
