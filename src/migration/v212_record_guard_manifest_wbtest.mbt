///|
test "MigrationManifest omits record_guard and status_hint when None and encodes non-default values deterministically" {
  let make_schema = fn(
    cond : @core.Condition,
  ) -> @core.Schema raise @core.SchemaError {
    let entity = @core.Entity::new("GuardItem", properties=[
      @core.Property::string("owner_id"),
      @core.Property::string("title"),
    ])
    let inter = @core.Interaction::new(
      name="update_guard_item",
      action=@core.Action::new(
        "update_guard_item",
        kind=@core.ActionKind::Update,
      ),
      visibility=@core.InteractionVisibility::Protected,
    )
    let pb = @core.PolicyBinding::new(
      interaction_name="update_guard_item",
      conditions=@core.Conditions::single(cond),
    )
    @core.Schema::compile([
      @core.SchemaModule::new(
        "m_rg_manifest",
        entities=[entity],
        interactions=[inter],
        policy_bindings=[pb],
      ),
    ])
  }

  let c_default = @core.Condition::new(
    "base_check",
    handler_name=Some("check_base"),
  )
  let c_hint_422 = @core.Condition::new(
    "base_check",
    handler_name=Some("check_base"),
    status_hint=Some(422),
  )
  let c_hint_403 = @core.Condition::new(
    "base_check",
    handler_name=Some("check_base"),
    status_hint=Some(403),
  )
  let c_guard_a = @core.Condition::record_guard(
    name="guard_item",
    record_name="GuardItem",
    id_path="payload.item_id",
    not_found_code=Some("ITEM_NOT_FOUND"),
    owner_field=Some("owner_id"),
    forbidden_code=Some("ITEM_FORBIDDEN"),
  )
  let c_guard_b = @core.Condition::record_guard(
    name="guard_item",
    record_name="GuardItem",
    id_path="payload.item_id",
    not_found_code=Some("ITEM_MISSING"),
    owner_field=Some("owner_id"),
    forbidden_code=Some("ITEM_FORBIDDEN"),
  )
  let c_guard_hint = @core.Condition::record_guard(
    name="guard_item",
    record_name="GuardItem",
    id_path="payload.item_id",
    not_found_code=Some("ITEM_NOT_FOUND"),
    owner_field=Some("owner_id"),
    forbidden_code=Some("ITEM_FORBIDDEN"),
    status_hint=Some(410),
  )

  let s_default = make_schema(c_default)
  let s_hint_422 = make_schema(c_hint_422)
  let s_hint_403 = make_schema(c_hint_403)
  let s_guard_a = make_schema(c_guard_a)
  let s_guard_b = make_schema(c_guard_b)
  let s_guard_hint = make_schema(c_guard_hint)

  let json_default = encode_conditions(
    s_default.effective_conditions("update_guard_item").unwrap(),
  ).stringify()
  let json_hint_422 = encode_conditions(
    s_hint_422.effective_conditions("update_guard_item").unwrap(),
  ).stringify()
  let json_guard_a = encode_conditions(
    s_guard_a.effective_conditions("update_guard_item").unwrap(),
  ).stringify()
  let json_guard_hint = encode_conditions(
    s_guard_hint.effective_conditions("update_guard_item").unwrap(),
  ).stringify()

  // Default None omits both "record_guard" and "status_hint" completely
  assert_false(json_default.contains("record_guard"))
  assert_false(json_default.contains("status_hint"))

  // Non-default status_hint only emits "status_hint" and omits "record_guard"
  assert_false(json_hint_422.contains("record_guard"))
  assert_true(json_hint_422.contains("\"status_hint\":422"))

  // Non-default record_guard emits "record_guard" fields and omits "status_hint" when None
  assert_true(json_guard_a.contains("\"record_guard\""))
  assert_true(json_guard_a.contains("\"record_name\":\"GuardItem\""))
  assert_true(json_guard_a.contains("\"id_path\":\"payload.item_id\""))
  assert_true(json_guard_a.contains("\"not_found_code\":\"ITEM_NOT_FOUND\""))
  assert_true(json_guard_a.contains("\"owner_field\":\"owner_id\""))
  assert_true(json_guard_a.contains("\"forbidden_code\":\"ITEM_FORBIDDEN\""))
  assert_false(json_guard_a.contains("status_hint"))

  // Non-default record_guard + status_hint emits both
  assert_true(json_guard_hint.contains("\"record_guard\""))
  assert_true(json_guard_hint.contains("\"status_hint\":410"))

  // Manifest model_hash deterministically distinguishes all non-default configurations
  let m_default = build_migration_manifest(s_default)
  let m_hint_422 = build_migration_manifest(s_hint_422)
  let m_hint_403 = build_migration_manifest(s_hint_403)
  let m_guard_a = build_migration_manifest(s_guard_a)
  let m_guard_b = build_migration_manifest(s_guard_b)
  let m_guard_hint = build_migration_manifest(s_guard_hint)

  assert_true(m_default.model_hash != m_hint_422.model_hash)
  assert_true(m_hint_422.model_hash != m_hint_403.model_hash)
  assert_true(m_default.model_hash != m_guard_a.model_hash)
  assert_true(m_guard_a.model_hash != m_guard_b.model_hash)
  assert_true(m_guard_a.model_hash != m_guard_hint.model_hash)

  // Re-building with the same condition yields identical hash
  let m_guard_hint_2 = build_migration_manifest(make_schema(c_guard_hint))
  assert_eq(m_guard_hint.model_hash, m_guard_hint_2.model_hash)
}
