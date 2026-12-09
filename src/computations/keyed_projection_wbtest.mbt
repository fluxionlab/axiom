///|
/// White-box unit tests for `KeyedProjectionHandle` internal race classifier,
/// token parsing, and canonical key encoding (`D-05`, `R-06`).
test "v2 KeyedProjection wb: concurrent-delete race classifier distinguishes exact upsert race from other InvalidRecord errors" {
  assert_true(
    kp_is_upsert_concurrent_delete_race(
      @storage.StorageError::InvalidRecord(
        "upsert_by_key_in_tx conflict did not find existing record for KpCatalogSlot",
      ),
    ),
  )
  assert_false(
    kp_is_upsert_concurrent_delete_race(
      @storage.StorageError::InvalidRecord(
        "upsert natural key property 'sku' must not be null on KpCatalogSlot",
      ),
    ),
  )
  assert_false(
    kp_is_upsert_concurrent_delete_race(
      @storage.StorageError::RecordNotFound(entity="KpCatalogSlot", id="x"),
    ),
  )
}

///|
test "v2 KeyedProjection wb: source token split preserves colons inside source_id and canonical key encoding is deterministic" {
  let tok = kp_source_token("orders", "tenant:1:order:42")
  assert_eq(kp_split_source_token(tok), Some(("orders", "tenant:1:order:42")))
  assert_eq(kp_split_source_token("no_colon"), None)
  assert_eq(kp_split_source_token(":missing_alias"), None)
  assert_eq(kp_split_source_token("missing_id:"), None)

  let d1 = @core.DecimalValue::from_string("123456789012.345678") catch {
    _ => abort("invalid decimal")
  }
  let kf : Map[String, @driver.SqlValue] = Map([
    ("tenant_id", @driver.SqlValue::Text("T1")),
    ("seq", @driver.SqlValue::Int(9007199254740993L)),
    ("amt", @driver.SqlValue::Decimal(d1)),
  ])
  let k1 = kp_encode_canonical_key_id(["tenant_id", "seq", "amt"], kf)
  let raw = kp_serialize_source_keys(["tenant_id", "seq", "amt"], [
    { key_id: k1, key_fields: kf, },
  ])
  let parsed = kp_parse_source_keys(raw)
  assert_eq(parsed.length(), 1)
  assert_eq(parsed[0].key_id, k1)
  assert_eq(
    parsed[0].key_fields.get("seq"),
    Some(@driver.SqlValue::Int(9007199254740993L)),
  )
  assert_eq(
    parsed[0].key_fields.get("amt"),
    Some(@driver.SqlValue::Decimal(d1)),
  )
}
