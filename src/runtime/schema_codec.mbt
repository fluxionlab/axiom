///|
fn storage_codec_error_detail(err : @storage.StorageError) -> String {
  match err {
    @storage.StorageError::InvalidRecord(detail) => detail
    @storage.StorageError::InvalidQuery(detail) => detail
    @storage.StorageError::UnknownEntity(name) =>
      "unknown entity '" + name + "'"
    @storage.StorageError::UnknownProperty(entity~, property~) =>
      "unknown property '" + property + "' on entity '" + entity + "'"
    @storage.StorageError::UnknownRelation(owner~, relation~) =>
      "unknown relation '" + relation + "' on '" + owner + "'"
    @storage.StorageError::Unsupported(detail) => detail
    other => Debug::to_repr(other).to_string()
  }
}

///|
/// Decodes a JSON object into typed `SqlValue` interaction payload fields strictly
/// according to the compiled `@core.Schema`. Maps any schema, type, precision, scale,
/// or unknown-field error to `RuntimeError::InvalidPayload`.
pub fn decode_interaction_payload_json(
  schema : @core.Schema,
  interaction_name : String,
  raw : Json,
  allow_unknown_fields~ : Bool = false,
) -> Map[String, @driver.SqlValue] raise RuntimeError {
  @storage.decode_interaction_payload_fields_json(
    schema,
    interaction_name,
    raw,
    allow_unknown_fields~,
  ) catch {
    err =>
      raise RuntimeError::InvalidPayload(
        interaction=@text.without_half_pairs(interaction_name),
        detail=@text.without_half_pairs(storage_codec_error_detail(err)),
      )
  }
}

///|
/// Decodes a JSON object into typed `SqlValue` entity fields/patch strictly according
/// to the compiled `@core.Schema`. Maps any schema, type, precision, scale, or
/// unknown-field error to `RuntimeError::InvalidPayload`.
pub fn decode_entity_patch_json(
  schema : @core.Schema,
  entity_name : String,
  raw : Json,
  options~ : @storage.JsonDecodeOptions = @storage.JsonDecodeOptions::default(),
) -> Map[String, @driver.SqlValue] raise RuntimeError {
  @storage.decode_entity_fields_json(schema, entity_name, raw, options~) catch {
    err =>
      raise RuntimeError::InvalidPayload(
        interaction=@text.without_half_pairs(entity_name),
        detail=@text.without_half_pairs(storage_codec_error_detail(err)),
      )
  }
}

///|
/// Convenience method delegating to `decode_interaction_payload_json` using this controller's compiled schema.
pub fn Controller::decode_interaction_payload_json(
  self : Controller,
  interaction_name : String,
  raw : Json,
  allow_unknown_fields~ : Bool = false,
) -> Map[String, @driver.SqlValue] raise RuntimeError {
  decode_interaction_payload_json(
    self.schema,
    interaction_name,
    raw,
    allow_unknown_fields~,
  )
}

///|
/// Convenience method delegating to `decode_entity_patch_json` using this controller's compiled schema.
pub fn Controller::decode_entity_patch_json(
  self : Controller,
  entity_name : String,
  raw : Json,
  options~ : @storage.JsonDecodeOptions = @storage.JsonDecodeOptions::default(),
) -> Map[String, @driver.SqlValue] raise RuntimeError {
  decode_entity_patch_json(self.schema, entity_name, raw, options~)
}

///|
/// Convenience method delegating to `@storage.encode_record_json` using this controller's compiled schema.
pub fn Controller::encode_record_json(
  self : Controller,
  record_name : String,
  record : @storage.Record,
  options~ : @storage.RecordJsonEncodeOptions = @storage.RecordJsonEncodeOptions::default(),
) -> Json {
  @storage.encode_record_json(self.schema, record_name, record, options~)
}
