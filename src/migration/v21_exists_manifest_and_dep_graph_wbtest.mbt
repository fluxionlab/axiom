///|
/// Whitebox regression tests for `MigrationManifest` `BoolExp::Exists` / `BoolExp::NotExists`
/// JSON round-trip, malformed JSON negative controls, and B1 wildcard site #2
/// (`src/migration/dependency_graph.mbt::extract_bool_exp_atom_keys` + dependency graph).

///|
test "MigrationManifest BoolExp::Exists/NotExists encode/decode round-trip and malformed JSON negative controls" {
  let complex_exp = @core.BoolExp::and_(
    @core.BoolExp::exists(
      target_entity="AclEntry",
      join_pairs=[
        @core.KeyEquiJoinPair::new(
          host_property="tenant_id",
          source_property="org_id",
        ),
        @core.KeyEquiJoinPair::new(
          host_property="folder_id",
          source_property="target_folder_id",
        ),
      ],
      filter=@core.BoolExp::and_(
        @core.BoolExp::atom("role", @core.MatchOp::eq(Json::string("editor"))),
        @core.BoolExp::exists(
          target_entity="FolderNode",
          join_pairs=[
            @core.KeyEquiJoinPair::new(
              host_property="target_folder_id",
              source_property="id",
            ),
          ],
          filter=@core.BoolExp::hierarchy_match(
            parent_key="parent_id",
            root_id=Json::string("root-0"),
            direction=@core.HierarchyDirection::Descendants,
            include_self=true,
            max_depth=32,
          ),
        ),
      ),
    ),
    @core.BoolExp::not_exists(
      target_entity="Revocation",
      join_pairs=[
        @core.KeyEquiJoinPair::new(
          host_property="owner_id",
          source_property="revoked_uid",
        ),
      ],
      filter=@core.BoolExp::True,
    ),
  )

  let encoded = encode_bool_exp(complex_exp)
  let s = canonical_json_stringify(encoded)
  assert_true(s.contains("\"tag\":\"Exists\""))
  assert_true(s.contains("\"tag\":\"NotExists\""))
  assert_true(s.contains("\"target_entity\":\"AclEntry\""))
  assert_true(s.contains("\"target_entity\":\"Revocation\""))

  let decoded = decode_bool_exp_json(encoded)
  assert_eq(decoded, complex_exp)

  // Negative controls: malformed Exists/NotExists JSON payloads must raise ManifestCorrupted
  let bad_cases : Array[Json] = [
    // 1. Missing target_entity
    Json::object(
      Map([
        ("tag", Json::string("Exists")),
        (
          "join_pairs",
          Json::array([
            Json::object(
              Map([
                ("host_property", Json::string("a")),
                ("source_property", Json::string("b")),
              ]),
            ),
          ]),
        ),
        ("filter", Json::object(Map([("tag", Json::string("True"))]))),
      ]),
    ),
    // 2. Empty target_entity
    Json::object(
      Map([
        ("tag", Json::string("NotExists")),
        ("target_entity", Json::string("")),
        (
          "join_pairs",
          Json::array([
            Json::object(
              Map([
                ("host_property", Json::string("a")),
                ("source_property", Json::string("b")),
              ]),
            ),
          ]),
        ),
        ("filter", Json::object(Map([("tag", Json::string("True"))]))),
      ]),
    ),
    // 3. Empty join_pairs
    Json::object(
      Map([
        ("tag", Json::string("Exists")),
        ("target_entity", Json::string("Target")),
        ("join_pairs", Json::array([])),
        ("filter", Json::object(Map([("tag", Json::string("True"))]))),
      ]),
    ),
    // 4. Pair missing source_property
    Json::object(
      Map([
        ("tag", Json::string("Exists")),
        ("target_entity", Json::string("Target")),
        (
          "join_pairs",
          Json::array([
            Json::object(Map([("host_property", Json::string("a"))])),
          ]),
        ),
        ("filter", Json::object(Map([("tag", Json::string("True"))]))),
      ]),
    ),
    // 5. Missing filter
    Json::object(
      Map([
        ("tag", Json::string("NotExists")),
        ("target_entity", Json::string("Target")),
        (
          "join_pairs",
          Json::array([
            Json::object(
              Map([
                ("host_property", Json::string("a")),
                ("source_property", Json::string("b")),
              ]),
            ),
          ]),
        ),
      ]),
    ),
    // 6. Malformed nested filter
    Json::object(
      Map([
        ("tag", Json::string("Exists")),
        ("target_entity", Json::string("Target")),
        (
          "join_pairs",
          Json::array([
            Json::object(
              Map([
                ("host_property", Json::string("a")),
                ("source_property", Json::string("b")),
              ]),
            ),
          ]),
        ),
        ("filter", Json::object(Map([("tag", Json::string("BogusTag"))]))),
      ]),
    ),
  ]

  for idx = 0; idx < bad_cases.length(); idx = idx + 1 {
    let mut corrupted = false
    try {
      let _ = decode_bool_exp_json(bad_cases[idx])
    } catch {
      MigrationError::ManifestCorrupted(..) => corrupted = true
      _ => ()
    }
    assert_true(
      corrupted,
      msg="malformed Exists/NotExists JSON case #" +
        idx.to_string() +
        " must fail with ManifestCorrupted",
    )
  }
}

///|
test "dependency_graph extract_bool_exp_atom_keys extracts Exists/NotExists outer host_property keys without leaking target columns" {
  let exp = @core.BoolExp::and_(
    @core.BoolExp::atom("status", @core.MatchOp::eq(Json::string("open"))),
    @core.BoolExp::or_(
      @core.BoolExp::exists(
        target_entity="DepTarget",
        join_pairs=[
          @core.KeyEquiJoinPair::new(
            host_property="tenant_id",
            source_property="target_org_id",
          ),
          @core.KeyEquiJoinPair::new(
            host_property="folder_id",
            source_property="target_folder_id",
          ),
        ],
        filter=@core.BoolExp::atom(
          "target_secret_flag",
          @core.MatchOp::eq(Json::boolean(true)),
        ),
      ),
      @core.BoolExp::not_exists(
        target_entity="DepBlock",
        join_pairs=[
          @core.KeyEquiJoinPair::new(
            host_property="tenant_id",
            source_property="blocked_org_id",
          ),
          @core.KeyEquiJoinPair::new(
            host_property="owner_id",
            source_property="blocked_user_id",
          ),
        ],
        filter=@core.BoolExp::atom(
          "block_reason",
          @core.MatchOp::eq(Json::string("spam")),
        ),
      ),
    ),
  )

  let encoded = encode_bool_exp(exp)
  let keys : Array[String] = []
  extract_bool_exp_atom_keys(encoded, keys)

  // Must extract all deduplicated outer host_property keys and NEVER target_entity columns
  assert_eq(keys, ["status", "tenant_id", "folder_id", "owner_id"])
  assert_false(keys.contains("target_org_id"))
  assert_false(keys.contains("target_folder_id"))
  assert_false(keys.contains("target_secret_flag"))
  assert_false(keys.contains("blocked_org_id"))
  assert_false(keys.contains("block_reason"))

  // End-to-end MigrationManifest + build_migration_manifest round-trip with Exists FilteredEntity
  let outer = @core.Entity::new("DepOuter", properties=[
    @core.Property::string("status"),
    @core.Property::string("tenant_id"),
    @core.Property::string("folder_id"),
    @core.Property::string("owner_id"),
  ])
  let target = @core.Entity::new("DepTarget", properties=[
    @core.Property::string("target_org_id"),
    @core.Property::string("target_folder_id"),
    @core.Property::boolean("target_secret_flag"),
  ])
  let block = @core.Entity::new("DepBlock", properties=[
    @core.Property::string("blocked_org_id"),
    @core.Property::string("blocked_user_id"),
    @core.Property::string("block_reason"),
  ])
  let view = @core.Entity::filtered(
    "DepOuterAllowed",
    base_entity="DepOuter",
    match_exp=exp,
  )
  let schema = @core.Schema::compile([
    @core.SchemaModule::new("dep_exists_mod", entities=[
      outer, target, block, view,
    ]),
  ])
  let manifest = build_migration_manifest(schema)
  let mut found_view = false
  for em in manifest.entities {
    if em.name == "DepOuterAllowed" {
      found_view = true
      match em.filtered_json {
        Some(f_json) => {
          let decoded_spec = decode_filtered_entity_spec(f_json)
          assert_eq(decoded_spec.base_entity, "DepOuter")
          assert_eq(decoded_spec.match_exp, exp)
        }
        None => fail("expected filtered metadata on DepOuterAllowed")
      }
    }
  }
  assert_true(found_view)
}
