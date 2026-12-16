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

  let acc = rt.create_fact(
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

  let _ = rt.create_fact(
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

    let _ = rt.create_fact(
      "FacadeItem",
      Map([
        ("account_id", @axiom.SqlValue::Text("a1")),
        ("title", @axiom.SqlValue::Text("ExactMatch")),
        (
          "amount",
          @axiom.SqlValue::Decimal(@axiom.DecimalValue::from_string("10.0000")),
        ),
        ("external_seq", @axiom.SqlValue::Int(1L)),
        ("active", @axiom.SqlValue::Bool(true)),
        ("internal_secret", @axiom.SqlValue::Text("hidden-1")),
        ("embedding", @axiom.SqlValue::Text("[1,0,0]")),
      ]),
    )
    let _ = rt.create_fact(
      "FacadeItem",
      Map([
        ("account_id", @axiom.SqlValue::Text("a1")),
        ("title", @axiom.SqlValue::Text("Orthogonal")),
        (
          "amount",
          @axiom.SqlValue::Decimal(@axiom.DecimalValue::from_string("20.0000")),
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
