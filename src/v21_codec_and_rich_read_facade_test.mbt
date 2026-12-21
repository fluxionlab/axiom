// Root `@axiom` facade E2E verification for Schema-driven JSON codec,
// idempotent replay mutation retention, Exists/NotExists semi-join,
// vector distance projection + HnswIterativeScan, and batch KeyEquiJoin hydration
// through top-level `@axiom` exports and `ManagedRuntime` forwarding methods.

///|
fn build_v21_facade_codec_rich_read_schema() -> @axiom.Schema raise Error {
  let vec3 = @axiom.CustomPropertyTypeDesc::new(
    "vector3",
    sqlite_type="TEXT",
    postgres_type="vector(3)",
  )
  let account = @axiom.Entity::new("FacadeAccount", properties=[
    @axiom.Property::string("handle"),
    @axiom.Property::string(
      "api_token",
      sensitivity=@axiom.FieldSensitivity::Secret,
    ),
  ])
  let item = @axiom.Entity::new("FacadeItem", properties=[
    @axiom.Property::string("account_id"),
    @axiom.Property::string("title"),
    @axiom.Property::decimal("amount", precision=18, scale=4),
    @axiom.Property::int("external_seq"),
    @axiom.Property::boolean("active"),
    @axiom.Property::string(
      "internal_secret",
      sensitivity=@axiom.FieldSensitivity::Secret,
    ),
    @axiom.Property::custom("embedding", vec3, nullable=true),
  ])
  let tag = @axiom.Entity::new("FacadeItemTag", properties=[
    @axiom.Property::string("item_id"),
    @axiom.Property::string("tag"),
  ])
  let create_item = @axiom.Interaction::public(
    name="FacadeCreateItem",
    action=@axiom.Action::new(
      "FacadeCreateItem",
      kind=@axiom.ActionKind::Create,
    ),
    data=Some(@axiom.Data::new("FacadeItem")),
    payload=Some(
      @axiom.Payload::new([
        @axiom.PayloadItem::new(
          "account_id",
          @axiom.PayloadItemType::Scalar(@axiom.ScalarType::String),
        ),
        @axiom.PayloadItem::new(
          "title",
          @axiom.PayloadItemType::Scalar(@axiom.ScalarType::String),
        ),
        @axiom.PayloadItem::new(
          "amount",
          @axiom.PayloadItemType::Scalar(
            @axiom.ScalarType::Decimal(precision=18, scale=4),
          ),
        ),
        @axiom.PayloadItem::new(
          "external_seq",
          @axiom.PayloadItemType::Scalar(@axiom.ScalarType::Int),
        ),
        @axiom.PayloadItem::new(
          "active",
          @axiom.PayloadItemType::Scalar(@axiom.ScalarType::Boolean),
        ),
        @axiom.PayloadItem::new(
          "internal_secret",
          @axiom.PayloadItemType::Scalar(@axiom.ScalarType::String),
          sensitivity=@axiom.FieldSensitivity::Secret,
        ),
        @axiom.PayloadItem::new(
          "embedding",
          @axiom.PayloadItemType::Scalar(@axiom.ScalarType::String),
          required=false,
        ),
      ]),
    ),
    idempotency=Some(@axiom.IdempotencySpec::new("payload.request_id")),
  )
  @axiom.Schema::compile([
    @axiom.SchemaModule::new(
      "facade_codec_rich_read",
      entities=[account, item, tag],
      interactions=[create_item],
      custom_property_types=[vec3],
    ),
  ])
}

///|
async test "v2.1 facade: schema codec, idempotent replay, exists semi-join, and ManagedRuntime forwarding on SQLite" {
  let schema = build_v21_facade_codec_rich_read_schema()
  let db = @axiom.SqliteDriver::open_memory()
  let rt = @axiom.new_managed_controller(schema, db)
  rt.controller.register_action("FacadeCreateItem", async fn(wctx, ictx) {
    let data : Map[String, @axiom.SqlValue] = Map([
      ("account_id", ictx.payload.get("account_id").unwrap()),
      ("title", ictx.payload.get("title").unwrap()),
      ("amount", ictx.payload.get("amount").unwrap()),
      ("external_seq", ictx.payload.get("external_seq").unwrap()),
      ("active", ictx.payload.get("active").unwrap()),
      ("internal_secret", ictx.payload.get("internal_secret").unwrap()),
    ])
    match ictx.payload.get("embedding") {
      Some(v) => data.set("embedding", v)
      None => ()
    }
    let _ = wctx.create_fact("FacadeItem", data)
  })
  rt.setup()

  let acc = rt.controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "FacadeAccount",
      Map([
        ("handle", @axiom.SqlValue::Text("studio-ops")),
        ("api_token", @axiom.SqlValue::Text("tok-secret-never-expose")),
      ]),
    )
  let acc_id = acc.id().unwrap()

  // Exercise top-level `@axiom` codec functions and `ManagedRuntime` codec forwarding
  let raw_payload = Json::object(
    Map([
      ("account_id", Json::string(acc_id)),
      ("title", Json::string("Master Clip")),
      ("amount", Json::string("42.1250")),
      ("external_seq", Json::string("9007199254740993")),
      ("active", Json::boolean(true)),
      ("internal_secret", Json::string("sec-value-123")),
      ("request_id", Json::string("req-facade-001")),
    ]),
  )
  let storage_decoded = @axiom.decode_interaction_payload_fields_json(
    schema, "FacadeCreateItem", raw_payload,
  )
  let runtime_decoded = @axiom.decode_interaction_payload_json(
    schema, "FacadeCreateItem", raw_payload,
  )
  let rt_decoded = rt.decode_interaction_payload_json(
    "FacadeCreateItem", raw_payload,
  )
  assert_eq(storage_decoded, runtime_decoded)
  assert_eq(runtime_decoded, rt_decoded)
  assert_eq(
    rt_decoded.get("external_seq"),
    Some(@axiom.SqlValue::Int(9007199254740993L)),
  )

  let raw_patch = Json::object(
    Map([("title", Json::string("Patched")), ("amount", Json::string("1.5000"))]),
  )
  let decode_opts = @axiom.JsonDecodeOptions::new(allow_unknown_fields=false)
  let patch_storage = @axiom.decode_entity_fields_json(
    schema,
    "FacadeItem",
    raw_patch,
    options=decode_opts,
  )
  let patch_runtime = @axiom.decode_entity_patch_json(
    schema,
    "FacadeItem",
    raw_patch,
    options=decode_opts,
  )
  let patch_rt = rt.decode_entity_patch_json(
    "FacadeItem",
    raw_patch,
    options=decode_opts,
  )
  assert_eq(patch_storage, patch_runtime)
  assert_eq(patch_runtime, patch_rt)

  // First dispatch + idempotent replay retains mutations with exact types and no secret
  let first = rt.dispatch(
    "FacadeCreateItem",
    @axiom.InteractionContext::new(payload=rt_decoded),
  )
  let replay = rt.dispatch(
    "FacadeCreateItem",
    @axiom.InteractionContext::new(payload=rt_decoded),
  )
  assert_eq(replay.outcome, Some(@axiom.DispatchOutcome::Replayed))
  assert_eq(replay.event_id, first.event_id)
  assert_true(replay.mutations.length() >= 1)
  let mut item_id = ""
  for m in replay.mutations {
    if m.record_name == "FacadeItem" {
      item_id = m.record_id
      let rec = m.record.unwrap()
      assert_eq(
        rec.get("external_seq"),
        Some(@axiom.SqlValue::Int(9007199254740993L)),
      )
      assert_true(rec.get("internal_secret") is None)
    }
  }
  assert_true(item_id.length() > 0)

  let _ = rt.controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "FacadeItemTag",
      Map([
        ("item_id", @axiom.SqlValue::Text(item_id)),
        ("tag", @axiom.SqlValue::Text("featured")),
      ]),
    )

  // Exists semi-join + ManagedRuntime find_records/find_one/find_page forwarding (SQLite ignores iterative_scan)
  let exists_match = @axiom.MatchExp::exists(
    target_entity="FacadeItemTag",
    join_pairs=[
      @axiom.KeyEquiJoinPair::new(host_property="id", source_property="item_id"),
    ],
    filter=@axiom.MatchExp::Eq("tag", @axiom.SqlValue::Text("featured")),
  )
  let found = rt.find_records(
    "FacadeItem",
    match_exp=exists_match,
    iterative_scan=Some(@axiom.HnswIterativeScan::RelaxedOrder),
  )
  assert_eq(found.length(), 1)
  let found_one = rt.find_one(
    "FacadeItem",
    exists_match,
    iterative_scan=Some(@axiom.HnswIterativeScan::Off),
  )
  assert_true(found_one is Some(_))
  let page = rt.find_page(
    "FacadeItem",
    match_exp=exists_match,
    page=@axiom.PageRequest::Offset(limit=5, offset=0),
    include_total=true,
    iterative_scan=Some(@axiom.HnswIterativeScan::StrictOrder),
  )
  assert_eq(page.total_count, Some(1L))

  // Batch EquiJoinLookupSpec via ManagedRuntime::hydrate_lookups + encode_record_json redaction
  let hydrated = rt.hydrate_lookups(found, [
    @axiom.EquiJoinLookupSpec::new(
      alias_name="account",
      target_entity="FacadeAccount",
      join_pairs=[
        @axiom.KeyEquiJoinPair::new(
          host_property="account_id",
          source_property="id",
        ),
      ],
      many=false,
    ),
  ])
  assert_eq(hydrated.length(), 1)
  let enc_opts = @axiom.RecordJsonEncodeOptions::new(
    int64_mode=@axiom.Int64JsonMode::SafeOrString,
    decimal_mode=@axiom.DecimalJsonMode::AlwaysString,
    include_relations=true,
  )
  let encoded_top = @axiom.encode_record_json(
    schema,
    "FacadeItem",
    hydrated[0],
    options=enc_opts,
  )
  let encoded_rt = rt.encode_record_json(
    "FacadeItem",
    hydrated[0],
    options=enc_opts,
  )
  assert_eq(encoded_top, encoded_rt)
  let encoded_str = encoded_rt.stringify()
  assert_true(encoded_str.contains("9007199254740993"))
  assert_true(encoded_str.contains("42.1250"))
  assert_true(encoded_str.contains("studio-ops"))
  assert_false(encoded_str.contains("sec-value-123"))
  assert_false(encoded_str.contains("tok-secret-never-expose"))

  rt.close()
}

///|
async test "v2.1 facade: ManagedRuntime vector distance projection and HnswIterativeScan on PostgreSQL" {
  let schema = build_v21_facade_codec_rich_read_schema()
  let _ : Unit = @axiom.with_isolated_pg_db("v21_fac_vec", async fn(pg_drv) {
    let drv : &@axiom.DatabaseDriver = pg_drv
    let _ = drv.execute("CREATE EXTENSION IF NOT EXISTS vector", [])
    let rt = @axiom.new_managed_controller(schema, drv)
    rt.setup()

    let _ = rt.controller
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "FacadeItem",
        Map([
          ("account_id", @axiom.SqlValue::Text("a1")),
          ("title", @axiom.SqlValue::Text("ExactMatch")),
          (
            "amount",
            @axiom.SqlValue::Decimal(
              @axiom.DecimalValue::from_string("10.0000"),
            ),
          ),
          ("external_seq", @axiom.SqlValue::Int(1L)),
          ("active", @axiom.SqlValue::Bool(true)),
          ("internal_secret", @axiom.SqlValue::Text("hidden-1")),
          ("embedding", @axiom.SqlValue::Text("[1,0,0]")),
        ]),
      )
    let _ = rt.controller
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "FacadeItem",
        Map([
          ("account_id", @axiom.SqlValue::Text("a1")),
          ("title", @axiom.SqlValue::Text("Orthogonal")),
          (
            "amount",
            @axiom.SqlValue::Decimal(
              @axiom.DecimalValue::from_string("20.0000"),
            ),
          ),
          ("external_seq", @axiom.SqlValue::Int(2L)),
          ("active", @axiom.SqlValue::Bool(true)),
          ("internal_secret", @axiom.SqlValue::Text("hidden-2")),
          ("embedding", @axiom.SqlValue::Text("[0,1,0]")),
        ]),
      )

    let dist_order = [
      @axiom.OrderBy::distance(
        "embedding",
        [1.0, 0.0, 0.0],
        metric=@axiom.DistanceMetric::Cosine,
      ),
    ]
    let recs = rt.find_records(
      "FacadeItem",
      query=@axiom.AttributeQuery::Fields(["title"]),
      modifier=Some(@axiom.Modifier::new(order_by=dist_order)),
      include_distance_as=Some("cos_dist"),
      iterative_scan=Some(@axiom.HnswIterativeScan::RelaxedOrder),
    )
    assert_eq(recs.length(), 2)
    assert_eq(recs[0].get("title"), Some(@axiom.SqlValue::Text("ExactMatch")))
    assert_true(recs[0].get("embedding") is None)
    assert_true(recs[0].get("internal_secret") is None)
    match recs[0].get("cos_dist") {
      Some(@axiom.SqlValue::Float(d)) =>
        assert_true(d >= -0.0001 && d <= 0.0001)
      _ => fail("expected Float distance in ManagedRuntime::find_records")
    }

    let one = rt
      .find_one(
        "FacadeItem",
        @axiom.MatchExp::All,
        query=@axiom.AttributeQuery::Fields(["title"]),
        modifier=Some(@axiom.Modifier::new(order_by=dist_order)),
        include_distance_as=Some("cos_dist"),
        iterative_scan=Some(@axiom.HnswIterativeScan::StrictOrder),
      )
      .unwrap()
    assert_eq(one.get("title"), Some(@axiom.SqlValue::Text("ExactMatch")))
    assert_true(one.get("cos_dist") is Some(@axiom.SqlValue::Float(_)))

    let page = rt.find_page(
      "FacadeItem",
      query=@axiom.AttributeQuery::Fields(["title"]),
      order_by=dist_order,
      page=@axiom.PageRequest::Offset(limit=1, offset=0),
      include_total=true,
      include_distance_as=Some("cos_dist"),
      iterative_scan=Some(@axiom.HnswIterativeScan::RelaxedOrder),
    )
    assert_eq(page.total_count, Some(2L))
    assert_eq(page.items.length(), 1)
    assert_eq(
      page.items[0].get("title"),
      Some(@axiom.SqlValue::Text("ExactMatch")),
    )
    assert_true(
      page.items[0].get("cos_dist") is Some(@axiom.SqlValue::Float(_)),
    )
  })
}

///|
fn build_facade_merged_data_payload_schema() -> @axiom.Schema raise Error {
  let tenant = @axiom.Entity::new("FacadeTenant", properties=[
    @axiom.Property::string("slug", nullable=false),
  ])
  let wallet = @axiom.Entity::new("FacadeWallet", properties=[
    @axiom.Property::string("owner", nullable=false),
    @axiom.Property::decimal("credits", precision=18, scale=0),
    @axiom.Property::boolean("active"),
    @axiom.Property::string("override_mode", nullable=true),
    @axiom.Property::int(
      "wallet_secret",
      sensitivity=@axiom.FieldSensitivity::Secret,
    ),
    @axiom.Property::int(
      "shared_secret_pin",
      sensitivity=@axiom.FieldSensitivity::Secret,
    ),
  ])
  let active_wallet = @axiom.Entity::filtered(
    "ActiveFacadeWallet",
    base_entity="FacadeWallet",
    match_exp=@axiom.BoolExp::atom(
      "active",
      @axiom.MatchOp::Eq(Json::boolean(true)),
    ),
  )
  let personal_wallet = @axiom.Entity::new("FacadePersonalWallet", properties=[
    @axiom.Property::string("owner_tag", nullable=false),
  ])
  let org_wallet = @axiom.Entity::new("FacadeOrgWallet", properties=[
    @axiom.Property::string("org_tag", nullable=false),
  ])
  let merged_wallet = @axiom.Entity::merged(
    "AnyFacadeWallet",
    input_entities=["FacadePersonalWallet", "FacadeOrgWallet"],
    common_properties=[
      @axiom.Property::string("tier"),
      @axiom.Property::int(
        "merged_secret",
        sensitivity=@axiom.FieldSensitivity::Secret,
      ),
    ],
  )
  let rel_grants = @axiom.Relation::new(
    name=Some("FacadeWalletGrants"),
    source="FacadeTenant",
    source_property="grants",
    target="FacadeWallet",
    target_property="tenants",
    cardinality=@axiom.Cardinality::ManyToMany,
    properties=[
      @axiom.Property::decimal("cap", precision=18, scale=0),
      @axiom.Property::int(
        "grant_secret",
        sensitivity=@axiom.FieldSensitivity::Secret,
      ),
    ],
  )
  let patch_wallet = @axiom.Interaction::public(
    name="FacadePatchWallet",
    action=@axiom.Action::new(
      "FacadePatchWallet",
      kind=@axiom.ActionKind::Update,
    ),
    data=Some(@axiom.Data::new("FacadeWallet")),
    payload=Some(
      @axiom.Payload::new([
        @axiom.PayloadItem::new(
          "expected_version",
          @axiom.PayloadItemType::Scalar(@axiom.ScalarType::Int),
          required=true,
        ),
        @axiom.PayloadItem::new(
          "override_mode",
          @axiom.PayloadItemType::Scalar(@axiom.ScalarType::Int),
          required=false,
        ),
        @axiom.PayloadItem::new(
          "shared_secret_pin",
          @axiom.PayloadItemType::Scalar(@axiom.ScalarType::Int),
          required=false,
          sensitivity=@axiom.FieldSensitivity::Public,
        ),
        @axiom.PayloadItem::new(
          "ctrl_secret",
          @axiom.PayloadItemType::Scalar(@axiom.ScalarType::Int),
          required=false,
          sensitivity=@axiom.FieldSensitivity::Secret,
        ),
      ]),
    ),
    idempotency=Some(@axiom.IdempotencySpec::new("payload.request_id")),
  )
  let patch_active_wallet = @axiom.Interaction::public(
    name="FacadePatchActiveWallet",
    action=@axiom.Action::new(
      "FacadePatchActiveWallet",
      kind=@axiom.ActionKind::Update,
    ),
    data=Some(@axiom.Data::new("ActiveFacadeWallet")),
    payload=Some(
      @axiom.Payload::new([
        @axiom.PayloadItem::new(
          "expected_version",
          @axiom.PayloadItemType::Scalar(@axiom.ScalarType::Int),
          required=true,
        ),
      ]),
    ),
  )
  let patch_grant = @axiom.Interaction::public(
    name="FacadePatchGrant",
    action=@axiom.Action::new(
      "FacadePatchGrant",
      kind=@axiom.ActionKind::Update,
    ),
    data=Some(@axiom.Data::new("FacadeWalletGrants")),
    payload=Some(
      @axiom.Payload::new([
        @axiom.PayloadItem::new(
          "expected_version",
          @axiom.PayloadItemType::Scalar(@axiom.ScalarType::Int),
          required=true,
        ),
      ]),
    ),
  )
  let patch_merged_wallet = @axiom.Interaction::public(
    name="FacadePatchMergedWallet",
    action=@axiom.Action::new(
      "FacadePatchMergedWallet",
      kind=@axiom.ActionKind::Update,
    ),
    data=Some(@axiom.Data::new("AnyFacadeWallet")),
    payload=Some(
      @axiom.Payload::new([
        @axiom.PayloadItem::new(
          "expected_version",
          @axiom.PayloadItemType::Scalar(@axiom.ScalarType::Int),
          required=true,
        ),
      ]),
    ),
  )
  @axiom.Schema::compile(
    [
      @axiom.SchemaModule::new(
        "facade_merged_data_payload",
        entities=[
          tenant, wallet, active_wallet, personal_wallet, org_wallet, merged_wallet,
        ],
        relations=[rel_grants],
        interactions=[
          patch_wallet, patch_active_wallet, patch_grant, patch_merged_wallet,
        ],
      ),
    ],
    options=@axiom.CompileOptions::strict(),
  )
}

///|
async fn run_facade_merged_codec_e2e(
  drv : &@axiom.DatabaseDriver,
) -> Unit raise Error {
  let schema = build_facade_merged_data_payload_schema()
  let rt = @axiom.new_managed_controller(schema, drv)
  rt.controller.register_action("FacadePatchWallet", async fn(wctx, ictx) {
    let id = match ictx.payload.get("id") {
      Some(@axiom.SqlValue::Text(s)) => s
      _ =>
        raise @axiom.RuntimeError::InvalidPayload(
          interaction="FacadePatchWallet",
          detail="missing id",
        )
    }
    let patch : Map[String, @axiom.SqlValue] = Map([])
    match ictx.payload.get("credits") {
      Some(v) => patch.set("credits", v)
      None => ()
    }
    match ictx.payload.get("active") {
      Some(v) => patch.set("active", v)
      None => ()
    }
    let _ = wctx.update_fact(
      "FacadeWallet",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(id)),
      patch,
    )
  })
  rt.setup()

  let _ = rt.controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "FacadeWallet",
      Map([
        ("id", @axiom.SqlValue::Text("fw-1")),
        ("owner", @axiom.SqlValue::Text("studio-ops")),
        (
          "credits",
          @axiom.SqlValue::Decimal(@axiom.DecimalValue::from_string("100")),
        ),
        ("active", @axiom.SqlValue::Bool(false)),
      ]),
    )

  // Positive: all three @axiom wrapper entry points return identical merged decoded maps
  let raw_ok = @json.parse(
    "{\"id\":\"fw-1\",\"credits\":\"350\",\"active\":true,\"expected_version\":2,\"override_mode\":7,\"request_id\":\"fac-merged-1\"}",
  )
  let dec_storage = @axiom.decode_interaction_payload_fields_json(
    schema, "FacadePatchWallet", raw_ok,
  )
  let dec_runtime = @axiom.decode_interaction_payload_json(
    schema, "FacadePatchWallet", raw_ok,
  )
  let dec_rt = rt.decode_interaction_payload_json("FacadePatchWallet", raw_ok)
  assert_eq(dec_storage, dec_runtime)
  assert_eq(dec_runtime, dec_rt)
  assert_eq(
    dec_rt.get("credits"),
    Some(@axiom.SqlValue::Decimal(@axiom.DecimalValue::from_string("350"))),
  )
  assert_eq(dec_rt.get("expected_version"), Some(@axiom.SqlValue::Int(2L)))
  assert_eq(dec_rt.get("override_mode"), Some(@axiom.SqlValue::Int(7L)))
  assert_eq(dec_rt.get("owner"), None)

  // Dispatch partial update and verify persisted state
  let _ = rt.dispatch(
    "FacadePatchWallet",
    @axiom.InteractionContext::new(payload=dec_rt),
  )
  let rows = rt.find_records(
    "FacadeWallet",
    match_exp=@axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("fw-1")),
  )
  assert_eq(rows.length(), 1)
  assert_eq(rows[0].get("owner"), Some(@axiom.SqlValue::Text("studio-ops")))
  assert_eq(
    rows[0].get("credits"),
    Some(@axiom.SqlValue::Decimal(@axiom.DecimalValue::from_string("350"))),
  )
  assert_eq(rows[0].get("active"), Some(@axiom.SqlValue::Bool(true)))

  // FilteredEntity, MergedEntity, & Relation positive decoding through ManagedRuntime wrapper
  let filt_dec = rt.decode_interaction_payload_json(
    "FacadePatchActiveWallet",
    @json.parse("{\"id\":\"fw-1\",\"credits\":\"500\",\"expected_version\":3}"),
  )
  assert_eq(
    filt_dec.get("credits"),
    Some(@axiom.SqlValue::Decimal(@axiom.DecimalValue::from_string("500"))),
  )
  let merged_dec = rt.decode_interaction_payload_json(
    "FacadePatchMergedWallet",
    @json.parse(
      "{\"id\":\"afw-1\",\"owner_tag\":\"alice\",\"tier\":\"pro\",\"expected_version\":5}",
    ),
  )
  assert_eq(merged_dec.get("owner_tag"), Some(@axiom.SqlValue::Text("alice")))
  assert_eq(merged_dec.get("tier"), Some(@axiom.SqlValue::Text("pro")))
  let j_merged_sec = @json.parse(
    "{\"merged_secret\":\"FAC_MERGED_SEC_505\",\"expected_version\":5}",
  )
  let res_merged_sec : Result[Map[String, @axiom.SqlValue], @axiom.RuntimeError] = Ok(
    rt.decode_interaction_payload_json("FacadePatchMergedWallet", j_merged_sec),
  ) catch {
    e => Err(e)
  }
  match res_merged_sec {
    Err(@axiom.RuntimeError::InvalidPayload(interaction~, detail~)) => {
      assert_eq(interaction, "FacadePatchMergedWallet")
      assert_false(detail.contains("FAC_MERGED_SEC_505"))
    }
    _ =>
      fail("expected RuntimeError::InvalidPayload for MergedEntity secret case")
  }
  let rel_dec = rt.decode_interaction_payload_json(
    "FacadePatchGrant",
    @json.parse(
      "{\"id\":\"fg-1\",\"source\":{\"id\":\"ft-1\"},\"target\":\"fw-1\",\"cap\":\"1000\",\"expected_version\":4}",
    ),
  )
  assert_eq(rel_dec.get("source"), Some(@axiom.SqlValue::Text("ft-1")))
  assert_eq(rel_dec.get("target"), Some(@axiom.SqlValue::Text("fw-1")))
  assert_eq(
    rel_dec.get("cap"),
    Some(@axiom.SqlValue::Decimal(@axiom.DecimalValue::from_string("1000"))),
  )

  // Negative: Decimal(18, 0) fractional rejected across all three entry points
  let j_frac = @json.parse("{\"credits\":\"350.5\",\"expected_version\":2}")
  let st_frac : Result[Map[String, @axiom.SqlValue], @axiom.StorageError] = Ok(
    @axiom.decode_interaction_payload_fields_json(
      schema, "FacadePatchWallet", j_frac,
    ),
  ) catch {
    e => Err(e)
  }
  assert_true(st_frac is Err(@axiom.StorageError::InvalidRecord(_)))

  let rt_frac : Result[Map[String, @axiom.SqlValue], @axiom.RuntimeError] = Ok(
    rt.decode_interaction_payload_json("FacadePatchWallet", j_frac),
  ) catch {
    e => Err(e)
  }
  assert_true(rt_frac is Err(@axiom.RuntimeError::InvalidPayload(..)))

  // Negative: explicit null for non-nullable Entity field & unknown field rejected
  let j_null_owner = @json.parse("{\"owner\":null,\"expected_version\":2}")
  let rt_null_owner : Result[Map[String, @axiom.SqlValue], @axiom.RuntimeError] = Ok(
    rt.decode_interaction_payload_json("FacadePatchWallet", j_null_owner),
  ) catch {
    e => Err(e)
  }
  assert_true(rt_null_owner is Err(@axiom.RuntimeError::InvalidPayload(..)))

  let j_unknown = @json.parse(
    "{\"credits\":\"10\",\"expected_version\":2,\"rogue\":1}",
  )
  let rt_unknown : Result[Map[String, @axiom.SqlValue], @axiom.RuntimeError] = Ok(
    rt.decode_interaction_payload_json("FacadePatchWallet", j_unknown),
  ) catch {
    e => Err(e)
  }
  assert_true(rt_unknown is Err(@axiom.RuntimeError::InvalidPayload(..)))
  let rt_unknown_ignored = rt.decode_interaction_payload_json(
    "FacadePatchWallet",
    j_unknown,
    allow_unknown_fields=true,
  )
  assert_eq(rt_unknown_ignored.get("rogue"), None)

  // Negative: Secret scrubbing on Entity-side, Payload-side, and same-name union across all entry points
  let j_sec_cases : Array[(String, String)] = [
    (
      "{\"wallet_secret\":\"FAC_ENT_SEC_101\",\"expected_version\":2}", "FAC_ENT_SEC_101",
    ),
    (
      "{\"ctrl_secret\":\"FAC_PAY_SEC_202\",\"expected_version\":2}", "FAC_PAY_SEC_202",
    ),
    (
      "{\"shared_secret_pin\":\"FAC_UNION_SEC_303\",\"expected_version\":2}", "FAC_UNION_SEC_303",
    ),
  ]
  for entry in j_sec_cases {
    let raw_sec = @json.parse(entry.0)
    let literal = entry.1
    let res_st : Result[Map[String, @axiom.SqlValue], @axiom.StorageError] = Ok(
      @axiom.decode_interaction_payload_fields_json(
        schema, "FacadePatchWallet", raw_sec,
      ),
    ) catch {
      e => Err(e)
    }
    match res_st {
      Err(@axiom.StorageError::InvalidRecord(detail)) =>
        assert_false(detail.contains(literal))
      _ => fail("expected StorageError::InvalidRecord for secret case")
    }
    let res_top : Result[Map[String, @axiom.SqlValue], @axiom.RuntimeError] = Ok(
      @axiom.decode_interaction_payload_json(
        schema, "FacadePatchWallet", raw_sec,
      ),
    ) catch {
      e => Err(e)
    }
    match res_top {
      Err(@axiom.RuntimeError::InvalidPayload(interaction~, detail~)) => {
        assert_eq(interaction, "FacadePatchWallet")
        assert_false(detail.contains(literal))
      }
      _ =>
        fail("expected RuntimeError::InvalidPayload for top-level secret case")
    }
    let res_rt : Result[Map[String, @axiom.SqlValue], @axiom.RuntimeError] = Ok(
      rt.decode_interaction_payload_json("FacadePatchWallet", raw_sec),
    ) catch {
      e => Err(e)
    }
    match res_rt {
      Err(@axiom.RuntimeError::InvalidPayload(interaction~, detail~)) => {
        assert_eq(interaction, "FacadePatchWallet")
        assert_false(detail.contains(literal))
      }
      _ =>
        fail(
          "expected RuntimeError::InvalidPayload for ManagedRuntime secret case",
        )
    }
  }

  // Relation edge secret scrubbing via ManagedRuntime
  let j_rel_sec = @json.parse(
    "{\"grant_secret\":\"FAC_REL_SEC_404\",\"expected_version\":4}",
  )
  let res_rel_sec : Result[Map[String, @axiom.SqlValue], @axiom.RuntimeError] = Ok(
    rt.decode_interaction_payload_json("FacadePatchGrant", j_rel_sec),
  ) catch {
    e => Err(e)
  }
  match res_rel_sec {
    Err(@axiom.RuntimeError::InvalidPayload(interaction~, detail~)) => {
      assert_eq(interaction, "FacadePatchGrant")
      assert_false(detail.contains("FAC_REL_SEC_404"))
    }
    _ => fail("expected RuntimeError::InvalidPayload for Relation secret case")
  }
}

///|
async test "v2.1 facade: merged Interaction data+payload codec and secret scrubbing on SQLite and PostgreSQL" {
  let sqlite = @axiom.SqliteDriver::open_memory()
  run_facade_merged_codec_e2e(sqlite)
  @axiom.DatabaseDriver::close(sqlite)

  let _ : Unit = @axiom.with_isolated_pg_db("v21_fac_merged_codec", async fn(
    pg_drv,
  ) {
    let drv : &@axiom.DatabaseDriver = pg_drv
    run_facade_merged_codec_e2e(drv)
  })
}
