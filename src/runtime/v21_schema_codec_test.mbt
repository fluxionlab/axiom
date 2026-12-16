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
      @core.MatchOp::Eq(Json::boolean(true)),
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
  let ctrl = @runtime.Controller::new(schema, driver, clock~)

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
  let _ = ctrl.create_fact(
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
