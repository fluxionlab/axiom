///|
fn assert_storage_invalid_record(
  f : () -> Map[String, @driver.SqlValue] raise @storage.StorageError,
  context : String,
) -> String raise {
  let res : Result[Map[String, @driver.SqlValue], @storage.StorageError] = Ok(
    f(),
  ) catch {
    e => Err(e)
  }
  match res {
    Ok(_) =>
      fail("expected StorageError::InvalidRecord for " + context + ", got Ok")
    Err(@storage.StorageError::InvalidRecord(detail)) => detail
    Err(other) =>
      fail(
        "expected StorageError::InvalidRecord for " +
        context +
        ", got " +
        Debug::to_repr(other).to_string(),
      )
  }
}

///|
fn build_codec_test_schema() -> @core.Schema raise {
  let vec3_desc = @core.CustomPropertyTypeDesc::new(
    "vec3",
    sqlite_type="TEXT",
    postgres_type="vector(3)",
  )
  let tag_code_desc = @core.CustomPropertyTypeDesc::new(
    "tag_code",
    sqlite_type="TEXT",
    postgres_type="TEXT",
  )
  let org = @core.Entity::new("Org", properties=[
    @core.Property::string("name", nullable=false),
    @core.Property::string(
      "org_secret",
      sensitivity=@core.FieldSensitivity::Secret,
    ),
  ])
  let team = @core.Entity::new("Team", properties=[
    @core.Property::string("title", nullable=false),
    @core.Property::string(
      "team_secret_pii",
      sensitivity=@core.FieldSensitivity::SecretPii(
        subject_kind="Org",
        subject_key_path="id",
      ),
    ),
  ])
  let member_ent = @core.Entity::new(
    "Member",
    properties=[
      @core.Property::string("name", nullable=false),
      @core.Property::id("ext_id"),
      @core.Property::int("big_seq"),
      @core.Property::timestamp("created_at"),
      @core.Property::float("score"),
      @core.Property::boolean("active"),
      @core.Property::decimal("balance", precision=10, scale=2),
      @core.Property::decimal("high_prec", precision=38, scale=6),
      @core.Property::new(
        "raw_json",
        @core.PropertyKind::Scalar(@core.ScalarType::Json),
      ),
      @core.Property::json("meta"),
      @core.Property::bytes("blob"),
      @core.Property::custom("embedding", vec3_desc),
      @core.Property::custom("custom_tag", tag_code_desc),
      @core.Property::new(
        "tags",
        @core.PropertyKind::Scalar(@core.ScalarType::String),
        collection=true,
      ),
      @core.Property::new(
        "big_ids",
        @core.PropertyKind::Scalar(@core.ScalarType::Int),
        collection=true,
      ),
      @core.Property::new(
        "rates",
        @core.PropertyKind::Scalar(
          @core.ScalarType::Decimal(precision=10, scale=2),
        ),
        collection=true,
      ),
      @core.Property::string(
        "email",
        sensitivity=@core.FieldSensitivity::Pii(
          subject_kind="Member",
          subject_key_path="id",
        ),
      ),
      @core.Property::string(
        "api_token",
        sensitivity=@core.FieldSensitivity::Secret,
      ),
      @core.Property::int(
        "secret_pin",
        sensitivity=@core.FieldSensitivity::SecretPii(
          subject_kind="Member",
          subject_key_path="id",
        ),
      ),
      @core.Property::string("must_exist"),
    ],
    non_null_constraints=[
      @core.NonNullConstraint::new("nn_member_must_exist", "must_exist"),
    ],
  )
  let active_member = @core.Entity::filtered(
    "ActiveMember",
    base_entity="Member",
    match_exp=@core.BoolExp::atom(
      "active",
      @core.MatchOp::Eq(Json::boolean(true)),
    ),
  )
  let personal_acct = @core.Entity::new("PersonalAccount", properties=[
    @core.Property::string("owner_name"),
    @core.Property::string(
      "personal_secret",
      sensitivity=@core.FieldSensitivity::Secret,
    ),
  ])
  let corp_acct = @core.Entity::new("CorpAccount", properties=[
    @core.Property::string("company_name"),
    @core.Property::string(
      "corp_secret_pii",
      sensitivity=@core.FieldSensitivity::SecretPii(
        subject_kind="CorpAccount",
        subject_key_path="id",
      ),
    ),
  ])
  let any_acct = @core.Entity::merged(
    "AnyAccount",
    input_entities=["PersonalAccount", "CorpAccount"],
    common_properties=[
      @core.Property::string("tier"),
      @core.Property::string(
        "shared_secret",
        sensitivity=@core.FieldSensitivity::Secret,
      ),
    ],
  )
  let rel_org_team = @core.Relation::new(
    name=Some("OrgTeams"),
    source="Org",
    source_property="teams",
    target="Team",
    target_property="org",
    cardinality=@core.Cardinality::OneToMany,
  )
  let rel_team_member = @core.Relation::new(
    name=Some("TeamMembers"),
    source="Team",
    source_property="members",
    target="Member",
    target_property="teams",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::string("role"),
      @core.Property::string(
        "invite_secret",
        sensitivity=@core.FieldSensitivity::Secret,
      ),
    ],
  )
  let create_member_ix = @core.Interaction::public(
    name="create_member",
    action=@core.Action::new("create_member"),
    idempotency=Some(@core.IdempotencySpec::new("payload.request_id")),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "name",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
          required=true,
        ),
        @core.PayloadItem::new(
          "amount",
          @core.PayloadItemType::Scalar(
            @core.ScalarType::Decimal(precision=10, scale=2),
          ),
          required=true,
        ),
        @core.PayloadItem::new(
          "flag",
          @core.PayloadItemType::Scalar(@core.ScalarType::Boolean),
          required=false,
        ),
        @core.PayloadItem::new(
          "seq",
          @core.PayloadItemType::Scalar(@core.ScalarType::Int),
          required=false,
        ),
        @core.PayloadItem::new(
          "org_ref",
          @core.PayloadItemType::EntityRef("Org"),
          is_ref=true,
          required=false,
        ),
        @core.PayloadItem::new(
          "org_refs",
          @core.PayloadItemType::EntityRef("Org"),
          is_ref=true,
          is_collection=true,
          required=false,
        ),
        @core.PayloadItem::new(
          "embedded_org",
          @core.PayloadItemType::EntityRef("Org"),
          is_ref=false,
          required=false,
        ),
        @core.PayloadItem::new(
          "embedded_orgs",
          @core.PayloadItemType::EntityRef("Org"),
          is_ref=false,
          is_collection=true,
          required=false,
        ),
        @core.PayloadItem::new(
          "membership_ref",
          @core.PayloadItemType::RelationRef("TeamMembers"),
          is_ref=true,
          required=false,
        ),
        @core.PayloadItem::new(
          "membership_obj",
          @core.PayloadItemType::RelationRef("TeamMembers"),
          is_ref=false,
          required=false,
        ),
        @core.PayloadItem::new(
          "secret_code",
          @core.PayloadItemType::Scalar(@core.ScalarType::Int),
          required=false,
          sensitivity=@core.FieldSensitivity::Secret,
        ),
      ]),
    ),
  )
  let fallback_data_ix = @core.Interaction::public(
    name="patch_org_via_data",
    action=@core.Action::new("patch_org_via_data"),
    data=Some(@core.Data::new("Org")),
    idempotency=Some(@core.IdempotencySpec::new("payload.idem_key")),
  )
  @core.Schema::compile(
    [
      @core.SchemaModule::new(
        "m_codec_test",
        entities=[
          org, team, member_ent, active_member, personal_acct, corp_acct, any_acct,
        ],
        relations=[rel_org_team, rel_team_member],
        interactions=[create_member_ix, fallback_data_ix],
        custom_property_types=[vec3_desc, tag_code_desc],
      ),
    ],
    options=@core.CompileOptions::strict(),
  )
}

///|
test "storage: decode_entity_fields_json strictly decodes all property kinds and rejects invalid inputs" {
  let schema = build_codec_test_schema()

  // 1. Positive: all 9 ScalarTypes, JsonObject, Custom (vector & non-vector), collections,
  //    > 2^53-1 Int64 via raw JSON repr AND string, 38-digit Decimal, Bytes hex (upper/lower).
  let raw_str =
    #|{
    #|  "id": "mem-1",
    #|  "name": "Alice",
    #|  "ext_id": "ext-42",
    #|  "big_seq": 9007199254740993,
    #|  "created_at": "-9223372036854775808",
    #|  "score": 98.5,
    #|  "active": true,
    #|  "balance": "12345678.90",
    #|  "high_prec": "12345678901234567890123456789012.123456",
    #|  "raw_json": [1, "two", {"k": true}],
    #|  "meta": {"nested": {"ok": false}},
    #|  "blob": "00ffAB12",
    #|  "embedding": [0.1, -0.25, 3],
    #|  "custom_tag": "VIP-GOLD",
    #|  "tags": ["alpha", "beta"],
    #|  "big_ids": [42, 9007199254740993],
    #|  "rates": ["1.5", 2.25],
    #|  "email": "alice@example.com",
    #|  "api_token": "sk_live_001",
    #|  "secret_pin": 123456,
    #|  "must_exist": "present"
    #|}
  let raw = @json.parse(raw_str)
  let decoded = @storage.decode_entity_fields_json(
    schema,
    "Member",
    raw,
    options=@storage.JsonDecodeOptions::new(require_non_null_fields=true),
  )
  assert_eq(decoded.get("id"), Some(@driver.SqlValue::Text("mem-1")))
  assert_eq(decoded.get("name"), Some(@driver.SqlValue::Text("Alice")))
  assert_eq(decoded.get("ext_id"), Some(@driver.SqlValue::Text("ext-42")))
  assert_eq(
    decoded.get("big_seq"),
    Some(@driver.SqlValue::Int(9007199254740993L)),
  )
  assert_eq(
    decoded.get("created_at"),
    Some(@driver.SqlValue::Int(-9223372036854775807L - 1L)),
  )
  assert_eq(decoded.get("score"), Some(@driver.SqlValue::Float(98.5)))
  assert_eq(decoded.get("active"), Some(@driver.SqlValue::Bool(true)))
  assert_eq(
    decoded.get("balance"),
    Some(
      @driver.SqlValue::Decimal(@core.DecimalValue::from_string("12345678.90")),
    ),
  )
  assert_eq(
    decoded.get("high_prec"),
    Some(
      @driver.SqlValue::Decimal(
        @core.DecimalValue::from_string(
          "12345678901234567890123456789012.123456",
        ),
      ),
    ),
  )
  assert_eq(
    decoded.get("blob"),
    Some(
      @driver.SqlValue::Bytes(
        Bytes::from_array([b'\x00', b'\xff', b'\xab', b'\x12']),
      ),
    ),
  )
  assert_eq(
    decoded.get("embedding"),
    Some(@driver.SqlValue::Text("[0.1,-0.25,3]")),
  )
  assert_eq(decoded.get("custom_tag"), Some(@driver.SqlValue::Text("VIP-GOLD")))
  assert_eq(
    decoded.get("tags"),
    Some(@driver.SqlValue::Text("[\"alpha\",\"beta\"]")),
  )
  assert_eq(
    decoded.get("big_ids"),
    Some(@driver.SqlValue::Text("[42,\"9007199254740993\"]")),
  )
  assert_eq(
    decoded.get("rates"),
    Some(@driver.SqlValue::Text("[\"1.50\",\"2.25\"]")),
  )

  // Also test vector text input, scientific notation decimal number, repr=None Json::number,
  // trailing zeros, and Int64::max
  let raw2 = @json.parse(
    "{\"big_seq\": 9223372036854775807, \"balance\": 1.5e-1, \"embedding\": \"[1, 2, 3]\", \"blob\": \"\", \"custom_tag\": {\"a\":1}}",
  )
  let dec2 = @storage.decode_entity_fields_json(schema, "Member", raw2)
  assert_eq(
    dec2.get("big_seq"),
    Some(@driver.SqlValue::Int(9223372036854775807L)),
  )
  assert_eq(
    dec2.get("balance"),
    Some(@driver.SqlValue::Decimal(@core.DecimalValue::from_string("0.15"))),
  )
  assert_eq(dec2.get("embedding"), Some(@driver.SqlValue::Text("[1,2,3]")))
  assert_eq(
    dec2.get("blob"),
    Some(@driver.SqlValue::Bytes(Bytes::from_array([]))),
  )
  assert_eq(dec2.get("custom_tag"), Some(@driver.SqlValue::Text("{\"a\":1}")))

  // Programmatic Json::number (repr=None) for Decimal (including 0.00001 which formats as 1e-5 in JS) and safe Int
  let prog_dec = @storage.decode_entity_fields_json(
    schema,
    "Member",
    Json::object(
      Map([
        ("big_seq", Json::number(9007199254740991.0)),
        ("balance", Json::number(12.34)),
        ("high_prec", Json::number(0.00001)),
      ]),
    ),
  )
  assert_eq(
    prog_dec.get("big_seq"),
    Some(@driver.SqlValue::Int(9007199254740991L)),
  )
  assert_eq(
    prog_dec.get("balance"),
    Some(@driver.SqlValue::Decimal(@core.DecimalValue::from_string("12.34"))),
  )
  assert_eq(
    prog_dec.get("high_prec"),
    Some(@driver.SqlValue::Decimal(@core.DecimalValue::from_string("0.000010"))),
  )

  // FilteredEntity & MergedEntity concrete member + inline FK decoding
  let filtered_dec = @storage.decode_entity_fields_json(
    schema,
    "ActiveMember",
    @json.parse("{\"name\":\"Bob\",\"active\":true}"),
  )
  assert_eq(filtered_dec.get("active"), Some(@driver.SqlValue::Bool(true)))

  let team_dec = @storage.decode_entity_fields_json(
    schema,
    "Team",
    @json.parse("{\"title\":\"Core\",\"org\":\"org-1\"}"),
  )
  assert_eq(team_dec.get("org"), Some(@driver.SqlValue::Text("org-1")))

  let personal_dec = @storage.decode_entity_fields_json(
    schema,
    "PersonalAccount",
    @json.parse("{\"owner_name\":\"Alice\",\"tier\":\"pro\"}"),
  )
  assert_eq(personal_dec.get("tier"), Some(@driver.SqlValue::Text("pro")))

  // Sibling MergedEntity member field rejected on PersonalAccount
  let j_sibling = @json.parse("{\"company_name\":\"Acme\"}")
  let _ = assert_storage_invalid_record(
    () => {
      @storage.decode_entity_fields_json(schema, "PersonalAccount", j_sibling)
    },
    "sibling merged input field",
  )

  // 2. Negative controls:
  // Boolean rejects "true", 1, 0
  let j_bool_str = @json.parse("{\"active\":\"true\"}")
  let _ = assert_storage_invalid_record(
    () => @storage.decode_entity_fields_json(schema, "Member", j_bool_str),
    "string for Boolean",
  )
  let j_bool_1 = @json.parse("{\"active\":1}")
  let _ = assert_storage_invalid_record(
    () => @storage.decode_entity_fields_json(schema, "Member", j_bool_1),
    "number 1 for Boolean",
  )
  let j_bool_0 = @json.parse("{\"active\":0}")
  let _ = assert_storage_invalid_record(
    () => @storage.decode_entity_fields_json(schema, "Member", j_bool_0),
    "number 0 for Boolean",
  )

  // Decimal rejects scale overflow, precision overflow, non-numeric, NaN, Inf, bool
  let j_dec_scale = @json.parse("{\"balance\":\"12.345\"}")
  let _ = assert_storage_invalid_record(
    () => @storage.decode_entity_fields_json(schema, "Member", j_dec_scale),
    "decimal over-scale",
  )
  let j_dec_prec = @json.parse("{\"balance\":\"123456789.00\"}")
  let _ = assert_storage_invalid_record(
    () => @storage.decode_entity_fields_json(schema, "Member", j_dec_prec),
    "decimal precision overflow",
  )
  let j_dec_sci = @json.parse("{\"balance\":\"1e2\"}")
  let _ = assert_storage_invalid_record(
    () => @storage.decode_entity_fields_json(schema, "Member", j_dec_sci),
    "decimal string scientific notation",
  )
  let j_dec_nan = Json::object(Map([("balance", Json::number(0.0 / 0.0))]))
  let _ = assert_storage_invalid_record(
    () => @storage.decode_entity_fields_json(schema, "Member", j_dec_nan),
    "decimal NaN",
  )
  let j_dec_bool = @json.parse("{\"balance\":true}")
  let _ = assert_storage_invalid_record(
    () => @storage.decode_entity_fields_json(schema, "Member", j_dec_bool),
    "decimal bool",
  )

  // Int / Timestamp rejects fractional, Int64 overflow/underflow, unsafe number without repr,
  // string when accept_int64_strings=false, bool
  let j_int_frac = @json.parse("{\"big_seq\":12.5}")
  let _ = assert_storage_invalid_record(
    () => @storage.decode_entity_fields_json(schema, "Member", j_int_frac),
    "fractional number for Int",
  )
  let j_int_over = @json.parse("{\"big_seq\":9223372036854775808}")
  let _ = assert_storage_invalid_record(
    () => @storage.decode_entity_fields_json(schema, "Member", j_int_over),
    "Int64 overflow via repr",
  )
  let j_int_under = @json.parse("{\"big_seq\":\"-9223372036854775809\"}")
  let _ = assert_storage_invalid_record(
    () => @storage.decode_entity_fields_json(schema, "Member", j_int_under),
    "Int64 underflow via string",
  )
  let j_int_unsafe = Json::object(
    Map([("big_seq", Json::number(9007199254740992.0))]),
  )
  let _ = assert_storage_invalid_record(
    () => @storage.decode_entity_fields_json(schema, "Member", j_int_unsafe),
    "unsafe double without repr for Int",
  )
  let j_int_str = @json.parse("{\"big_seq\":\"42\"}")
  let _ = assert_storage_invalid_record(
    () => {
      @storage.decode_entity_fields_json(
        schema,
        "Member",
        j_int_str,
        options=@storage.JsonDecodeOptions::new(accept_int64_strings=false),
      )
    },
    "string int when accept_int64_strings=false",
  )
  let j_int_bool = @json.parse("{\"big_seq\":true}")
  let _ = assert_storage_invalid_record(
    () => @storage.decode_entity_fields_json(schema, "Member", j_int_bool),
    "bool for Int",
  )

  // Float rejects NaN / Inf / string
  let j_flt_nan = Json::object(Map([("score", Json::number(0.0 / 0.0))]))
  let _ = assert_storage_invalid_record(
    () => @storage.decode_entity_fields_json(schema, "Member", j_flt_nan),
    "NaN for Float",
  )
  let j_flt_inf = Json::object(Map([("score", Json::number(1.0 / 0.0))]))
  let _ = assert_storage_invalid_record(
    () => @storage.decode_entity_fields_json(schema, "Member", j_flt_inf),
    "Inf for Float",
  )
  let j_flt_str = @json.parse("{\"score\":\"3.14\"}")
  let _ = assert_storage_invalid_record(
    () => @storage.decode_entity_fields_json(schema, "Member", j_flt_str),
    "string for Float",
  )

  // Bytes rejects odd hex / non-hex
  let j_bytes_odd = @json.parse("{\"blob\":\"abc\"}")
  let _ = assert_storage_invalid_record(
    () => @storage.decode_entity_fields_json(schema, "Member", j_bytes_odd),
    "odd hex for Bytes",
  )
  let j_bytes_bad = @json.parse("{\"blob\":\"0x12\"}")
  let _ = assert_storage_invalid_record(
    () => @storage.decode_entity_fields_json(schema, "Member", j_bytes_bad),
    "non-hex for Bytes",
  )

  // Custom vector rejects empty, wrong dimension, non-numeric element
  let j_vec_empty = @json.parse("{\"embedding\":[]}")
  let _ = assert_storage_invalid_record(
    () => @storage.decode_entity_fields_json(schema, "Member", j_vec_empty),
    "empty vector",
  )
  let j_vec_dim = @json.parse("{\"embedding\":[0.1,0.2]}")
  let _ = assert_storage_invalid_record(
    () => @storage.decode_entity_fields_json(schema, "Member", j_vec_dim),
    "wrong vector dim",
  )
  let j_vec_str = @json.parse("{\"embedding\":[\"x\",1,2]}")
  let _ = assert_storage_invalid_record(
    () => @storage.decode_entity_fields_json(schema, "Member", j_vec_str),
    "non-numeric vector element",
  )

  // Collection rejects non-array and invalid inner element
  let j_col_nonarr = @json.parse("{\"tags\":\"not-array\"}")
  let _ = assert_storage_invalid_record(
    () => @storage.decode_entity_fields_json(schema, "Member", j_col_nonarr),
    "non-array for collection",
  )
  let j_col_baddec = @json.parse("{\"rates\":[\"1.234\"]}")
  let _ = assert_storage_invalid_record(
    () => @storage.decode_entity_fields_json(schema, "Member", j_col_baddec),
    "invalid decimal element in collection",
  )

  // Non-nullable / NonNullConstraint / require_non_null_fields / allow_id_field / unknown field
  let j_null_name = @json.parse("{\"name\":null}")
  let _ = assert_storage_invalid_record(
    () => @storage.decode_entity_fields_json(schema, "Member", j_null_name),
    "null for non-nullable property",
  )
  let j_null_nnc = @json.parse("{\"must_exist\":null}")
  let _ = assert_storage_invalid_record(
    () => @storage.decode_entity_fields_json(schema, "Member", j_null_nnc),
    "null for NonNullConstraint property",
  )
  let j_missing_nnc = @json.parse("{\"name\":\"Alice\"}")
  let _ = assert_storage_invalid_record(
    () => {
      @storage.decode_entity_fields_json(
        schema,
        "Member",
        j_missing_nnc,
        options=@storage.JsonDecodeOptions::new(require_non_null_fields=true),
      )
    },
    "missing required non-null field (must_exist)",
  )
  let j_disallowed_id = @json.parse("{\"id\":\"m1\",\"name\":\"Alice\"}")
  let _ = assert_storage_invalid_record(
    () => {
      @storage.decode_entity_fields_json(
        schema,
        "Member",
        j_disallowed_id,
        options=@storage.JsonDecodeOptions::new(allow_id_field=false),
      )
    },
    "disallowed id field",
  )
  let j_unknown = @json.parse("{\"unknown_x\":1}")
  let _ = assert_storage_invalid_record(
    () => @storage.decode_entity_fields_json(schema, "Member", j_unknown),
    "unknown field when allow_unknown_fields=false",
  )
  let skipped_unknown = @storage.decode_entity_fields_json(
    schema,
    "Member",
    @json.parse("{\"name\":\"Ok\",\"unknown_x\":1}"),
    options=@storage.JsonDecodeOptions::new(allow_unknown_fields=true),
  )
  assert_eq(skipped_unknown.get("name"), Some(@driver.SqlValue::Text("Ok")))
  assert_eq(skipped_unknown.get("unknown_x"), None)

  // SecretPii decode error scrubs secret literal from error detail
  let j_secret_pin = @json.parse("{\"secret_pin\":\"SUPER_SECRET_PIN_999\"}")
  let secret_err = assert_storage_invalid_record(
    () => @storage.decode_entity_fields_json(schema, "Member", j_secret_pin),
    "secret_pin invalid int scrubs plaintext",
  )
  assert_false(secret_err.contains("SUPER_SECRET_PIN_999"))
}

///|
test "storage: decode_interaction_payload_fields_json handles EntityRef, RelationRef, idempotency key_path, and data fallback" {
  let schema = build_codec_test_schema()

  // 1. Positive payload with EntityRef (is_ref=true/false, collection=true/false),
  //    RelationRef (is_ref=true/false), and implicit idempotency key_path field `request_id`
  let payload_raw_str =
    #|{
    #|  "name": "Alice",
    #|  "amount": "42.5",
    #|  "flag": false,
    #|  "seq": 9007199254740995,
    #|  "org_ref": {"id": "org-1"},
    #|  "org_refs": ["org-1", {"id": "org-2"}],
    #|  "embedded_org": {"id": "org-3", "name": "Acme", "org_secret": "s1"},
    #|  "embedded_orgs": [{"name": "Beta"}],
    #|  "membership_ref": "rel-1",
    #|  "membership_obj": {"source": {"id": "t-1"}, "target": "m-1", "role": "admin"},
    #|  "request_id": "req-idem-001"
    #|}
  let payload_raw = @json.parse(payload_raw_str)
  let decoded = @storage.decode_interaction_payload_fields_json(
    schema, "create_member", payload_raw,
  )
  assert_eq(decoded.get("name"), Some(@driver.SqlValue::Text("Alice")))
  assert_eq(
    decoded.get("amount"),
    Some(@driver.SqlValue::Decimal(@core.DecimalValue::from_string("42.50"))),
  )
  assert_eq(decoded.get("flag"), Some(@driver.SqlValue::Bool(false)))
  assert_eq(decoded.get("seq"), Some(@driver.SqlValue::Int(9007199254740995L)))
  assert_eq(decoded.get("org_ref"), Some(@driver.SqlValue::Text("org-1")))
  assert_eq(
    decoded.get("org_refs"),
    Some(@driver.SqlValue::Text("[\"org-1\",\"org-2\"]")),
  )
  assert_eq(
    decoded.get("membership_ref"),
    Some(@driver.SqlValue::Text("rel-1")),
  )
  assert_eq(
    decoded.get("request_id"),
    Some(@driver.SqlValue::Text("req-idem-001")),
  )
  // Verify embedded_org kept inbound fields (no stripping on inbound decode)
  match decoded.get("embedded_org") {
    Some(@driver.SqlValue::Text(s)) => {
      assert_true(s.contains("\"name\":\"Acme\""))
      assert_true(s.contains("\"org_secret\":\"s1\""))
    }
    other =>
      fail(
        "expected Text for embedded_org, got " +
        Debug::to_repr(other).to_string(),
      )
  }

  // 2. Fallback to Interaction.data when Interaction.payload is None + idempotency key_path
  let fb = @storage.decode_interaction_payload_fields_json(
    schema,
    "patch_org_via_data",
    @json.parse("{\"name\":\"Renamed\",\"idem_key\":\"ik-77\"}"),
  )
  assert_eq(fb.get("name"), Some(@driver.SqlValue::Text("Renamed")))
  assert_eq(fb.get("idem_key"), Some(@driver.SqlValue::Text("ik-77")))

  // 3. Negative controls
  let j_miss = @json.parse("{\"name\":\"Alice\"}")
  let _ = assert_storage_invalid_record(
    () => {
      @storage.decode_interaction_payload_fields_json(
        schema, "create_member", j_miss,
      )
    },
    "missing required payload item",
  )
  let j_null_req = @json.parse("{\"name\":\"Alice\",\"amount\":null}")
  let _ = assert_storage_invalid_record(
    () => {
      @storage.decode_interaction_payload_fields_json(
        schema, "create_member", j_null_req,
      )
    },
    "null for required payload item",
  )
  let j_rogue = @json.parse(
    "{\"name\":\"Alice\",\"amount\":\"1.00\",\"rogue\":1}",
  )
  let _ = assert_storage_invalid_record(
    () => {
      @storage.decode_interaction_payload_fields_json(
        schema, "create_member", j_rogue,
      )
    },
    "unknown payload field",
  )
  let j_empty_idem = @json.parse(
    "{\"name\":\"Alice\",\"amount\":\"1.00\",\"request_id\":\"\"}",
  )
  let _ = assert_storage_invalid_record(
    () => {
      @storage.decode_interaction_payload_fields_json(
        schema, "create_member", j_empty_idem,
      )
    },
    "empty idempotency key field",
  )
  let j_empty_ref = @json.parse(
    "{\"name\":\"Alice\",\"amount\":\"1.00\",\"org_ref\":{\"id\":\"\"}}",
  )
  let _ = assert_storage_invalid_record(
    () => {
      @storage.decode_interaction_payload_fields_json(
        schema, "create_member", j_empty_ref,
      )
    },
    "empty ref object id",
  )
  let j_bad_embed = @json.parse(
    "{\"name\":\"Alice\",\"amount\":\"1.00\",\"embedded_org\":{\"bad_col\":1}}",
  )
  let _ = assert_storage_invalid_record(
    () => {
      @storage.decode_interaction_payload_fields_json(
        schema, "create_member", j_bad_embed,
      )
    },
    "unknown field inside embedded EntityRef",
  )
  let j_empty = @json.parse("{}")
  let _ = assert_storage_invalid_record(
    () => {
      @storage.decode_interaction_payload_fields_json(
        schema, "nonexistent_interaction", j_empty,
      )
    },
    "unknown interaction",
  )
  let j_secret_code = @json.parse(
    "{\"name\":\"Alice\",\"amount\":\"1.00\",\"secret_code\":\"TOP_SECRET_CODE_42\"}",
  )
  let secret_payload_err = assert_storage_invalid_record(
    () => {
      @storage.decode_interaction_payload_fields_json(
        schema, "create_member", j_secret_code,
      )
    },
    "secret payload item error scrubs value",
  )
  assert_false(secret_payload_err.contains("TOP_SECRET_CODE_42"))
}

///|
test "storage: encode_record_json strips Secret/SecretPii at all depths and encodes lossless Int64/Decimal modes" {
  let schema = build_codec_test_schema()
  let big_pos : Int64 = 9007199254740993L
  let big_neg : Int64 = -9007199254740993L

  // Build 3-hop nested Org -> teams (Team) -> members (Member with edge secret)
  let leaf_member = @storage.HydratedNode::new(
    fields=Map([
      ("id", @driver.SqlValue::Text("m-1")),
      ("name", @driver.SqlValue::Text("Alice")),
      ("email", @driver.SqlValue::Text("alice@pii.example")),
      ("api_token", @driver.SqlValue::Text("SECRET_MEMBER_TOKEN")),
      ("secret_pin", @driver.SqlValue::Int(987654L)),
      ("role", @driver.SqlValue::Text("lead")),
      ("invite_secret", @driver.SqlValue::Text("SECRET_EDGE_INVITE")),
      ("big_seq", @driver.SqlValue::Int(big_pos)),
      (
        "balance",
        @driver.SqlValue::Decimal(@core.DecimalValue::from_string("99.95")),
      ),
      ("active", @driver.SqlValue::Bool(true)),
      (
        "blob",
        @driver.SqlValue::Bytes(Bytes::from_array([b'\xde', b'\xad', b'\x01'])),
      ),
      ("meta", @driver.SqlValue::Text("{\"k\":1}")),
    ]),
  )
  let team_rr = @storage.RelatedRecord::new(
    fields=Map([
      ("id", @driver.SqlValue::Text("t-1")),
      ("title", @driver.SqlValue::Text("Platform")),
      ("team_secret_pii", @driver.SqlValue::Text("SECRET_TEAM_PII")),
    ]),
    nested_nodes=[leaf_member],
    nested_links=Map([("members", @storage.HydratedNodeLinks::Many([0]))]),
  )
  let org_rec = @storage.Record::new(
    fields=Map([
      ("id", @driver.SqlValue::Text("o-1")),
      ("name", @driver.SqlValue::Text("Acme")),
      ("org_secret", @driver.SqlValue::Text("SECRET_ORG_TOP")),
    ]),
    relations=Map([("teams", @storage.HydratedRelation::Many([team_rr]))]),
  )

  let encoded_org = @storage.encode_record_json(schema, "Org", org_rec)
  let org_str = encoded_org.stringify()
  assert_false(org_str.contains("SECRET_ORG_TOP"))
  assert_false(org_str.contains("SECRET_TEAM_PII"))
  assert_false(org_str.contains("SECRET_MEMBER_TOKEN"))
  assert_false(org_str.contains("SECRET_EDGE_INVITE"))
  assert_false(org_str.contains("987654"))
  assert_true(org_str.contains("alice@pii.example"))
  assert_true(org_str.contains("\"9007199254740993\""))
  assert_true(org_str.contains("\"99.95\""))
  assert_true(org_str.contains("\"dead01\""))
  assert_true(org_str.contains("\"meta\":{\"k\":1}"))

  // Verify include_relations=false omits relations
  let no_rel = @storage.encode_record_json(
    schema,
    "Org",
    org_rec,
    options=@storage.RecordJsonEncodeOptions::new(include_relations=false),
  )
  assert_false(no_rel.stringify().contains("\"teams\""))

  // Verify FilteredEntity alias strips Secret & SecretPii + modes for Int64 & Decimal + include_null_fields
  let mem_rec = @storage.Record::new(
    fields=Map([
      ("id", @driver.SqlValue::Text("m-2")),
      ("name", @driver.SqlValue::Text("Bob")),
      ("email", @driver.SqlValue::Text("bob@pii.example")),
      ("api_token", @driver.SqlValue::Text("SECRET_FILTERED_TOK")),
      ("secret_pin", @driver.SqlValue::Int(111222L)),
      ("big_seq", @driver.SqlValue::Int(big_neg)),
      ("created_at", @driver.SqlValue::Int(42L)),
      (
        "balance",
        @driver.SqlValue::Decimal(@core.DecimalValue::from_string("12.30")),
      ),
      ("ext_id", @driver.SqlValue::Null),
    ]),
  )
  let filtered_json = @storage.encode_record_json(
    schema, "ActiveMember", mem_rec,
  )
  let fstr = filtered_json.stringify()
  assert_false(fstr.contains("SECRET_FILTERED_TOK"))
  assert_false(fstr.contains("111222"))
  assert_true(fstr.contains("bob@pii.example"))
  assert_true(fstr.contains("\"-9007199254740993\""))
  assert_true(fstr.contains("\"created_at\":42"))
  assert_true(fstr.contains("\"balance\":\"12.30\""))
  assert_true(fstr.contains("\"ext_id\":null"))

  // AlwaysString + Decimal Number + include_null_fields=false
  let alt_json = @storage.encode_record_json(
    schema,
    "ActiveMember",
    mem_rec,
    options=@storage.RecordJsonEncodeOptions::new(
      int64_mode=@storage.Int64JsonMode::AlwaysString,
      decimal_mode=@storage.DecimalJsonMode::Number,
      include_null_fields=false,
    ),
  )
  let astr = alt_json.stringify()
  assert_true(astr.contains("\"created_at\":\"42\""))
  assert_false(astr.contains("\"ext_id\""))
  match alt_json {
    Object(m) =>
      match m.get("balance") {
        Some(Number(n, ..)) => assert_eq(n, 12.3)
        other =>
          fail(
            "expected Number for DecimalJsonMode::Number, got " +
            Debug::to_repr(other).to_string(),
          )
      }
    _ => fail("expected JSON object")
  }

  // Exact IEEE-754 safe boundary (2^53 - 1 vs 2^53) and LossyNumber mode
  let boundary_rec = @storage.Record::new(
    fields=Map([
      ("id", @driver.SqlValue::Text("m-b")),
      ("big_seq", @driver.SqlValue::Int(9007199254740991L)),
      ("created_at", @driver.SqlValue::Int(9007199254740992L)),
    ]),
  )
  let b_safe = @storage.encode_record_json(schema, "Member", boundary_rec)
  match b_safe {
    Object(m) => {
      match m.get("big_seq") {
        Some(Number(_, ..)) => ()
        other =>
          fail(
            "expected Number for 2^53-1, got " +
            Debug::to_repr(other).to_string(),
          )
      }
      assert_eq(m.get("created_at"), Some(Json::string("9007199254740992")))
    }
    _ => fail("expected JSON object")
  }
  let b_lossy = @storage.encode_record_json(
    schema,
    "Member",
    boundary_rec,
    options=@storage.RecordJsonEncodeOptions::new(
      int64_mode=@storage.Int64JsonMode::LossyNumber,
    ),
  )
  match b_lossy {
    Object(m) =>
      match m.get("created_at") {
        Some(Number(_, ..)) => ()
        other =>
          fail(
            "expected Number for LossyNumber, got " +
            Debug::to_repr(other).to_string(),
          )
      }
    _ => fail("expected JSON object")
  }

  // MergedEntity & concrete member strip both own secrets AND common_properties secrets
  let personal_rec = @storage.Record::new(
    fields=Map([
      ("id", @driver.SqlValue::Text("pa-1")),
      ("owner_name", @driver.SqlValue::Text("Carol")),
      ("tier", @driver.SqlValue::Text("gold")),
      ("personal_secret", @driver.SqlValue::Text("SECRET_PERSONAL")),
      ("shared_secret", @driver.SqlValue::Text("SECRET_SHARED_MERGED")),
    ]),
  )
  let pa_str = @storage.encode_record_json(
    schema, "PersonalAccount", personal_rec,
  ).stringify()
  assert_false(pa_str.contains("SECRET_PERSONAL"))
  assert_false(pa_str.contains("SECRET_SHARED_MERGED"))
  assert_true(pa_str.contains("Carol"))

  let merged_rec = @storage.Record::new(
    fields=Map([
      ("id", @driver.SqlValue::Text("ca-1")),
      ("company_name", @driver.SqlValue::Text("Initech")),
      ("corp_secret_pii", @driver.SqlValue::Text("SECRET_CORP_PII")),
      ("shared_secret", @driver.SqlValue::Text("SECRET_SHARED_MERGED")),
    ]),
  )
  let ma_str = @storage.encode_record_json(schema, "AnyAccount", merged_rec).stringify()
  assert_false(ma_str.contains("SECRET_CORP_PII"))
  assert_false(ma_str.contains("SECRET_SHARED_MERGED"))
  assert_true(ma_str.contains("Initech"))
}

///|
async fn run_storage_codec_db_roundtrip(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let is_pg = driver.dialect() == @driver.Dialect::Postgres
  let item = @core.Entity::new("LedgerItem", properties=[
    @core.Property::string("title", nullable=false),
    @core.Property::int("seq_id"),
    @core.Property::decimal("amount", precision=18, scale=4),
    @core.Property::boolean("settled"),
    @core.Property::bytes("checksum"),
    @core.Property::json("meta"),
    @core.Property::new(
      "labels",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
      collection=true,
    ),
    @core.Property::string(
      "owner_email",
      sensitivity=@core.FieldSensitivity::Pii(
        subject_kind="LedgerItem",
        subject_key_path="id",
      ),
    ),
    @core.Property::string(
      "api_key",
      sensitivity=@core.FieldSensitivity::Secret,
    ),
    @core.Property::string(
      "tax_id",
      sensitivity=@core.FieldSensitivity::SecretPii(
        subject_kind="LedgerItem",
        subject_key_path="id",
      ),
    ),
  ])
  let settled_view = @core.Entity::filtered(
    "SettledItem",
    base_entity="LedgerItem",
    match_exp=@core.BoolExp::atom(
      "settled",
      @core.MatchOp::Eq(Json::boolean(true)),
    ),
  )
  let root_org = @core.Entity::new("DbOrg", properties=[
    @core.Property::string("name"),
    @core.Property::string(
      "org_secret",
      sensitivity=@core.FieldSensitivity::Secret,
    ),
  ])
  let mid_team = @core.Entity::new("DbTeam", properties=[
    @core.Property::string("title"),
    @core.Property::string(
      "team_secret_pii",
      sensitivity=@core.FieldSensitivity::SecretPii(
        subject_kind="DbTeam",
        subject_key_path="id",
      ),
    ),
  ])
  let leaf_user = @core.Entity::new("DbMember", properties=[
    @core.Property::string("handle"),
    @core.Property::string(
      "member_secret",
      sensitivity=@core.FieldSensitivity::Secret,
    ),
  ])
  let rel_o_t = @core.Relation::new(
    name=Some("DbOrgTeams"),
    source="DbOrg",
    source_property="teams",
    target="DbTeam",
    target_property="org",
    cardinality=@core.Cardinality::OneToMany,
  )
  let rel_t_m = @core.Relation::new(
    name=Some("DbTeamMembers"),
    source="DbTeam",
    source_property="members",
    target="DbMember",
    target_property="team",
    cardinality=@core.Cardinality::OneToMany,
  )
  let sub_a = @core.Entity::new("DbSubA", properties=[
    @core.Property::string("a_label"),
    @core.Property::string(
      "a_secret",
      sensitivity=@core.FieldSensitivity::Secret,
    ),
  ])
  let sub_b = @core.Entity::new("DbSubB", properties=[
    @core.Property::string("b_label"),
  ])
  let merged_ab = @core.Entity::merged(
    "DbMergedAB",
    input_entities=["DbSubA", "DbSubB"],
    common_properties=[
      @core.Property::string("common_tag"),
      @core.Property::string(
        "common_secret",
        sensitivity=@core.FieldSensitivity::SecretPii(
          subject_kind="DbMergedAB",
          subject_key_path="id",
        ),
      ),
    ],
  )
  let entities : Array[@core.Entity] = if is_pg {
    let pg_big_dec = @core.Entity::new("PgBigDecimal", properties=[
      @core.Property::decimal("precise", precision=38, scale=6),
    ])
    [
      item, settled_view, root_org, mid_team, leaf_user, sub_a, sub_b, merged_ab,
      pg_big_dec,
    ]
  } else {
    [item, settled_view, root_org, mid_team, leaf_user, sub_a, sub_b, merged_ab]
  }
  let schema = @core.Schema::compile(
    [
      @core.SchemaModule::new("m_codec_db", entities~, relations=[
        rel_o_t, rel_t_m,
      ]),
    ],
    options=@core.CompileOptions::strict(),
  )
  let storage = @storage.ERStorage::new(schema, driver.dialect())
  storage.setup(driver)

  let input_json_str =
    #|{
    #|  "id": "li-1",
    #|  "title": "Settlement #1",
    #|  "seq_id": 9007199254740999,
    #|  "amount": "1234567890.1234",
    #|  "settled": true,
    #|  "checksum": "01abff",
    #|  "meta": {"source": "wire", "hops": 2},
    #|  "labels": ["fx", "urgent"],
    #|  "owner_email": "ops@example.com",
    #|  "api_key": "sk_db_secret_1",
    #|  "tax_id": "TAX-SECRET-PII-99"
    #|}
  let input_json = @json.parse(input_json_str)
  let fields = @storage.decode_entity_fields_json(
    schema,
    "LedgerItem",
    input_json,
    options=@storage.JsonDecodeOptions::new(require_non_null_fields=true),
  )
  let evs : Array[@storage.RecordMutationEvent] = []
  let _ = storage.create(driver, "LedgerItem", fields, evs)

  // Query via FilteredEntity view and encode to JSON
  let found = storage.find(driver, "SettledItem")
  assert_eq(found.length(), 1)
  let encoded = @storage.encode_record_json(schema, "SettledItem", found[0])
  let enc_str = encoded.stringify()
  assert_false(enc_str.contains("sk_db_secret_1"))
  assert_false(enc_str.contains("TAX-SECRET-PII-99"))
  assert_true(enc_str.contains("ops@example.com"))
  assert_true(enc_str.contains("\"9007199254740999\""))
  assert_true(enc_str.contains("\"1234567890.1234\""))

  // Round-trip: decode encoded JSON back and verify exact SqlValues
  let roundtrip_patch = @storage.decode_entity_fields_json(
    schema,
    "LedgerItem",
    encoded,
    options=@storage.JsonDecodeOptions::new(allow_id_field=true),
  )
  assert_eq(
    roundtrip_patch.get("seq_id"),
    Some(@driver.SqlValue::Int(9007199254740999L)),
  )
  assert_eq(
    roundtrip_patch.get("amount"),
    Some(
      @driver.SqlValue::Decimal(
        @core.DecimalValue::from_string("1234567890.1234"),
      ),
    ),
  )
  assert_eq(roundtrip_patch.get("settled"), Some(@driver.SqlValue::Bool(true)))
  assert_eq(
    roundtrip_patch.get("checksum"),
    Some(
      @driver.SqlValue::Bytes(Bytes::from_array([b'\x01', b'\xab', b'\xff'])),
    ),
  )
  assert_eq(roundtrip_patch.get("api_key"), None)
  assert_eq(roundtrip_patch.get("tax_id"), None)

  // Real DB 2-hop nested AttributeQuery::Tree (DbOrg -> teams -> members) strips secrets at every depth
  let _ = storage.create(
    driver,
    "DbOrg",
    Map([
      ("id", @driver.SqlValue::Text("do-1")),
      ("name", @driver.SqlValue::Text("RootOrg")),
      ("org_secret", @driver.SqlValue::Text("DB_ORG_SECRET_1")),
    ]),
    evs,
  )
  let _ = storage.create(
    driver,
    "DbTeam",
    Map([
      ("id", @driver.SqlValue::Text("dt-1")),
      ("title", @driver.SqlValue::Text("CoreTeam")),
      ("org", @driver.SqlValue::Text("do-1")),
      ("team_secret_pii", @driver.SqlValue::Text("DB_TEAM_SECRET_PII_2")),
    ]),
    evs,
  )
  let _ = storage.create(
    driver,
    "DbMember",
    Map([
      ("id", @driver.SqlValue::Text("dm-1")),
      ("handle", @driver.SqlValue::Text("alice_h")),
      ("team", @driver.SqlValue::Text("dt-1")),
      ("member_secret", @driver.SqlValue::Text("DB_MEMBER_SECRET_3")),
    ]),
    evs,
  )
  let rq_teams = @storage.RelationQuery::new("teams", fields=["*"])
  let _ = rq_teams.add_child(
    @storage.NestedRelationQueryNode::new("members", fields=["*"]),
  )
  let org_tree = storage.find(
    driver,
    "DbOrg",
    query=@storage.AttributeQuery::Tree(fields=["*"], relations=[rq_teams]),
  )
  assert_eq(org_tree.length(), 1)
  let org_tree_str = @storage.encode_record_json(schema, "DbOrg", org_tree[0]).stringify()
  assert_false(org_tree_str.contains("DB_ORG_SECRET_1"))
  assert_false(org_tree_str.contains("DB_TEAM_SECRET_PII_2"))
  assert_false(org_tree_str.contains("DB_MEMBER_SECRET_3"))
  assert_true(org_tree_str.contains("RootOrg"))
  assert_true(org_tree_str.contains("CoreTeam"))
  assert_true(org_tree_str.contains("alice_h"))

  // Real DB MergedEntity query strips both concrete member secret and common_properties SecretPii
  let sub_a_fields = @storage.decode_entity_fields_json(
    schema,
    "DbSubA",
    @json.parse(
      "{\"id\":\"sa-1\",\"a_label\":\"Alpha\",\"a_secret\":\"DB_SUBA_SECRET\",\"common_tag\":\"shared\",\"common_secret\":\"DB_COMMON_SECRET_PII\"}",
    ),
  )
  let _ = storage.create(driver, "DbSubA", sub_a_fields, evs)
  let merged_rows = storage.find(driver, "DbMergedAB")
  assert_eq(merged_rows.length(), 1)
  let merged_str = @storage.encode_record_json(
    schema,
    "DbMergedAB",
    merged_rows[0],
  ).stringify()
  assert_false(merged_str.contains("DB_SUBA_SECRET"))
  assert_false(merged_str.contains("DB_COMMON_SECRET_PII"))
  assert_true(merged_str.contains("Alpha"))
  assert_true(merged_str.contains("shared"))

  // PostgreSQL-specific 38-digit Decimal round-trip
  if is_pg {
    let pg_in = @json.parse(
      "{\"id\":\"pgd-1\",\"precise\":\"99999999999999999999999999999999.123456\"}",
    )
    let pg_fields = @storage.decode_entity_fields_json(
      schema, "PgBigDecimal", pg_in,
    )
    let _ = storage.create(driver, "PgBigDecimal", pg_fields, evs)
    let pg_rows = storage.find(driver, "PgBigDecimal")
    assert_eq(pg_rows.length(), 1)
    let pg_enc = @storage.encode_record_json(schema, "PgBigDecimal", pg_rows[0])
    assert_true(
      pg_enc.stringify().contains("\"99999999999999999999999999999999.123456\""),
    )
    let pg_dec = @storage.decode_entity_fields_json(
      schema, "PgBigDecimal", pg_enc,
    )
    assert_eq(
      pg_dec.get("precise"),
      Some(
        @driver.SqlValue::Decimal(
          @core.DecimalValue::from_string(
            "99999999999999999999999999999999.123456",
          ),
        ),
      ),
    )
  }
}

///|
async test "storage: schema codec lossless DB round-trip and secret redaction on SQLite and PostgreSQL" {
  let sqlite = @driver.SqliteDriver::open_memory()
  run_storage_codec_db_roundtrip(sqlite)
  @driver.DatabaseDriver::close(sqlite)

  @driver.with_isolated_pg_db("v21_schema_codec_storage", async fn(pg) {
    run_storage_codec_db_roundtrip(pg)
  })
}
