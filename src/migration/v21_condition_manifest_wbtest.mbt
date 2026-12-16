///|
test "MigrationManifest omits violation_code when None and encodes non-default violation_code deterministically" {
  let make_schema = fn(vc : String?) -> @core.Schema raise @core.SchemaError {
    let entity = @core.Entity::new("Account", properties=[
      @core.Property::string("owner_id"),
    ])
    let inter = @core.Interaction::new(
      name="withdraw",
      action=@core.Action::new("withdraw"),
      visibility=@core.InteractionVisibility::Protected,
    )
    let pb = @core.PolicyBinding::new(
      interaction_name="withdraw",
      conditions=@core.Conditions::single(
        @core.Condition::new(
          "has_balance",
          handler_name=Some("check_balance"),
          violation_code=vc,
        ),
      ),
    )
    @core.Schema::compile([
      @core.SchemaModule::new("m_vc", entities=[entity], interactions=[inter], policy_bindings=[
        pb,
      ]),
    ])
  }

  let s_none = make_schema(None)
  let s_code_a = make_schema(Some("INSUFFICIENT_BALANCE"))
  let s_code_b = make_schema(Some("ACCOUNT_FROZEN"))

  let m_none = build_migration_manifest(s_none)
  let m_code_a = build_migration_manifest(s_code_a)
  let m_code_b = build_migration_manifest(s_code_b)

  let json_none = encode_conditions(
    s_none.effective_conditions("withdraw").unwrap(),
  ).stringify()
  let json_code_a = encode_conditions(
    s_code_a.effective_conditions("withdraw").unwrap(),
  ).stringify()
  let json_code_b = encode_conditions(
    s_code_b.effective_conditions("withdraw").unwrap(),
  ).stringify()

  // Default None omits "violation_code" completely (zero hash drift for existing schemas)
  assert_false(json_none.contains("violation_code"))
  assert_true(
    json_code_a.contains("\"violation_code\":\"INSUFFICIENT_BALANCE\""),
  )
  assert_true(json_code_b.contains("\"violation_code\":\"ACCOUNT_FROZEN\""))

  // Non-default violation_code deterministically changes manifest model_hash
  assert_true(m_none.model_hash != m_code_a.model_hash)
  assert_true(m_code_a.model_hash != m_code_b.model_hash)
  assert_true(m_none.model_hash != m_code_b.model_hash)

  // Re-building with the same violation_code produces the exact same hash
  let m_code_a2 = build_migration_manifest(
    make_schema(Some("INSUFFICIENT_BALANCE")),
  )
  assert_eq(m_code_a.model_hash, m_code_a2.model_hash)
}
