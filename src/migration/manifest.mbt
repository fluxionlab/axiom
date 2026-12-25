///|
/// System table name storing the canonical `_MigrationManifest_` document independently
/// of user `_RealDictionary_` keys.
pub let migration_manifest_table_name : String = "_MigrationManifest_"

///|
/// Primary key of the active manifest row inside `_MigrationManifest_`.
let migration_manifest_current_key : String = "current"

///|
fn parse_managed_constraint_kind(
  s : String,
) -> @storage.ManagedConstraintKind raise MigrationError {
  match s {
    "Unique" => @storage.ManagedConstraintKind::Unique
    "PartialUnique" => @storage.ManagedConstraintKind::PartialUnique
    "NonNull" => @storage.ManagedConstraintKind::NonNull
    "EntityIdentity" => @storage.ManagedConstraintKind::EntityIdentity
    "Check" => @storage.ManagedConstraintKind::Check
    _ =>
      raise MigrationError::ManifestCorrupted(
        message="Unknown managed constraint kind '" + s + "'",
      )
  }
}

///|
fn parse_managed_constraint_object_type(
  s : String,
) -> @storage.ManagedConstraintObjectType raise MigrationError {
  match s {
    "Index" => @storage.ManagedConstraintObjectType::Index
    "Check" => @storage.ManagedConstraintObjectType::Check
    _ =>
      raise MigrationError::ManifestCorrupted(
        message="Unknown managed constraint object_type '" + s + "'",
      )
  }
}

///|
fn interaction_manifest_from_json(
  j : Json,
) -> InteractionManifest raise MigrationError {
  let m = req_obj(j, "InteractionManifest")
  let name = req_str(m, "name", "InteractionManifest")
  let visibility = opt_str(m, "visibility", "InteractionManifest")
  let auto_erase_subject_json = match m.get("auto_erase_subject") {
    None | Some(Null) => None
    Some(v) => Some(v)
  }
  let signature = req_str(m, "signature", "InteractionManifest")
  { name, visibility, auto_erase_subject_json, signature, }
}

///|
fn req_obj(j : Json, ctx : String) -> Map[String, Json] raise MigrationError {
  match j {
    Object(m) => m
    _ =>
      raise MigrationError::ManifestCorrupted(
        message=ctx + ": expected JSON object",
      )
  }
}

///|
fn req_str(
  m : Map[String, Json],
  key : String,
  ctx : String,
) -> String raise MigrationError {
  match m.get(key) {
    Some(String(s)) => s
    _ =>
      raise MigrationError::ManifestCorrupted(
        message=ctx + ": missing or non-string field '" + key + "'",
      )
  }
}

///|
fn opt_str(
  m : Map[String, Json],
  key : String,
  ctx : String,
) -> String? raise MigrationError {
  match m.get(key) {
    None | Some(Null) => None
    Some(String(s)) => Some(s)
    _ =>
      raise MigrationError::ManifestCorrupted(
        message=ctx + ": expected string or null for field '" + key + "'",
      )
  }
}

///|
fn opt_json_field(m : Map[String, Json], key : String) -> Json? {
  match m.get(key) {
    None | Some(Null) => None
    Some(v) => Some(v)
  }
}

///|
fn req_bool(
  m : Map[String, Json],
  key : String,
  ctx : String,
) -> Bool raise MigrationError {
  match m.get(key) {
    Some(True) => true
    Some(False) => false
    _ =>
      raise MigrationError::ManifestCorrupted(
        message=ctx + ": missing or non-boolean field '" + key + "'",
      )
  }
}

///|
fn req_int64(
  m : Map[String, Json],
  key : String,
  ctx : String,
) -> Int64 raise MigrationError {
  match m.get(key) {
    Some(Number(n, ..)) => n.to_int64()
    _ =>
      raise MigrationError::ManifestCorrupted(
        message=ctx + ": missing or non-number field '" + key + "'",
      )
  }
}

///|
fn req_arr(
  m : Map[String, Json],
  key : String,
  ctx : String,
) -> Array[Json] raise MigrationError {
  match m.get(key) {
    Some(Array(a)) => a
    _ =>
      raise MigrationError::ManifestCorrupted(
        message=ctx + ": missing or non-array field '" + key + "'",
      )
  }
}

///|
fn req_str_arr(
  m : Map[String, Json],
  key : String,
  ctx : String,
) -> Array[String] raise MigrationError {
  let raw = req_arr(m, key, ctx)
  let out : Array[String] = []
  for item in raw {
    match item {
      String(s) => out.push(s)
      _ =>
        raise MigrationError::ManifestCorrupted(
          message=ctx + ": non-string element in '" + key + "'",
        )
    }
  }
  out
}

///|
fn property_manifest_from_json(
  j : Json,
) -> PropertyManifest raise MigrationError {
  let m = req_obj(j, "PropertyManifest")
  {
    name: req_str(m, "name", "PropertyManifest"),
    kind_tag: req_str(m, "kind_tag", "PropertyManifest"),
    scalar_type: opt_str(m, "scalar_type", "PropertyManifest"),
    custom_type_name: opt_str(m, "custom_type_name", "PropertyManifest"),
    sqlite_type: opt_str(m, "sqlite_type", "PropertyManifest"),
    postgres_type: opt_str(m, "postgres_type", "PropertyManifest"),
    custom_args: opt_json_field(m, "custom_args"),
    collection: req_bool(m, "collection", "PropertyManifest"),
    nullable: req_bool(m, "nullable", "PropertyManifest"),
    default_value_json: opt_json_field(m, "default_value"),
    backfill_generator: opt_str(m, "backfill_generator", "PropertyManifest"),
    computed: req_bool(m, "computed", "PropertyManifest"),
    sensitivity_json: opt_json_field(m, "sensitivity"),
    external_blob: m.contains("external_blob") &&
    req_bool(m, "external_blob", "PropertyManifest"),
  }
}

///|
fn opt_arr_or_empty(
  m : Map[String, Json],
  key : String,
  ctx : String,
) -> Array[Json] raise MigrationError {
  match m.get(key) {
    None | Some(Null) => []
    Some(Array(a)) => a
    _ =>
      raise MigrationError::ManifestCorrupted(
        message=ctx + ": expected array or null for field '" + key + "'",
      )
  }
}

///|
fn opt_str_arr_or_empty(
  m : Map[String, Json],
  key : String,
  ctx : String,
) -> Array[String] raise MigrationError {
  let raw = opt_arr_or_empty(m, key, ctx)
  let out : Array[String] = []
  for item in raw {
    match item {
      String(s) => out.push(s)
      _ =>
        raise MigrationError::ManifestCorrupted(
          message=ctx + ": non-string element in '" + key + "'",
        )
    }
  }
  out
}

///|
fn entity_manifest_from_json(j : Json) -> EntityManifest raise MigrationError {
  let m = req_obj(j, "EntityManifest")
  let props_raw = req_arr(m, "properties", "EntityManifest")
  let props : Array[PropertyManifest] = []
  for p in props_raw {
    props.push(property_manifest_from_json(p))
  }
  {
    name: req_str(m, "name", "EntityManifest"),
    properties: props,
    is_derived: req_bool(m, "is_derived", "EntityManifest"),
    identity_json: opt_json_field(m, "identity"),
    retention_json: opt_json_field(m, "retention"),
    constraints_json: req_arr(m, "constraints", "EntityManifest"),
    non_null_constraints_json: req_arr(
      m, "non_null_constraints", "EntityManifest",
    ),
    check_constraints_json: opt_arr_or_empty(
      m, "check_constraints", "EntityManifest",
    ),
    filtered_json: opt_json_field(m, "filtered"),
    merged_json: opt_json_field(m, "merged"),
  }
}

///|
fn relation_manifest_from_json(
  j : Json,
) -> RelationManifest raise MigrationError {
  let m = req_obj(j, "RelationManifest")
  let props_raw = req_arr(m, "properties", "RelationManifest")
  let props : Array[PropertyManifest] = []
  for p in props_raw {
    props.push(property_manifest_from_json(p))
  }
  {
    name: req_str(m, "name", "RelationManifest"),
    source: req_str(m, "source", "RelationManifest"),
    source_property: req_str(m, "source_property", "RelationManifest"),
    target: req_str(m, "target", "RelationManifest"),
    target_property: req_str(m, "target_property", "RelationManifest"),
    cardinality: req_str(m, "cardinality", "RelationManifest"),
    is_symmetric: req_bool(m, "is_symmetric", "RelationManifest"),
    is_target_reliance: req_bool(m, "is_target_reliance", "RelationManifest"),
    is_derived: req_bool(m, "is_derived", "RelationManifest"),
    layout_json: opt_json_field(m, "layout"),
    properties: props,
    constraints_json: req_arr(m, "constraints", "RelationManifest"),
    check_constraints_json: opt_arr_or_empty(
      m, "check_constraints", "RelationManifest",
    ),
    filtered_json: opt_json_field(m, "filtered"),
    merged_json: opt_json_field(m, "merged"),
  }
}

///|
fn dictionary_manifest_from_json(
  j : Json,
) -> DictionaryManifest raise MigrationError {
  let m = req_obj(j, "DictionaryManifest")
  {
    name: req_str(m, "name", "DictionaryManifest"),
    scalar_type: req_str(m, "scalar_type", "DictionaryManifest"),
    collection: req_bool(m, "collection", "DictionaryManifest"),
    default_value_json: opt_json_field(m, "default_value"),
    computed: req_bool(m, "computed", "DictionaryManifest"),
  }
}

///|
fn custom_type_manifest_from_json(
  j : Json,
) -> CustomPropertyTypeManifest raise MigrationError {
  let m = req_obj(j, "CustomPropertyTypeManifest")
  {
    name: req_str(m, "name", "CustomPropertyTypeManifest"),
    sqlite_type: req_str(m, "sqlite_type", "CustomPropertyTypeManifest"),
    postgres_type: req_str(m, "postgres_type", "CustomPropertyTypeManifest"),
    args: opt_json_field(m, "args"),
  }
}

///|
fn state_graph_from_json(j : Json) -> StateGraphManifest raise MigrationError {
  let m = req_obj(j, "StateGraphManifest")
  {
    node_names: req_str_arr(m, "node_names", "StateGraphManifest"),
    initial_state_name: req_str(m, "initial_state_name", "StateGraphManifest"),
  }
}

///|
fn computation_manifest_from_json(
  j : Json,
) -> ComputationManifest raise MigrationError {
  let m = req_obj(j, "ComputationManifest")
  let sg = match opt_json_field(m, "state_graph") {
    Some(v) => Some(state_graph_from_json(v))
    None => None
  }
  let spec_json = match m.get("spec") {
    Some(v) => v
    None =>
      raise MigrationError::ManifestCorrupted(
        message="ComputationManifest: missing 'spec'",
      )
  }
  {
    id: req_str(m, "id", "ComputationManifest"),
    data_context: req_str(m, "data_context", "ComputationManifest"),
    target_kind: req_str(m, "target_kind", "ComputationManifest"),
    target_record: req_str(m, "target_record", "ComputationManifest"),
    target_property: opt_str(m, "target_property", "ComputationManifest"),
    target_properties: opt_str_arr_or_empty(
      m, "target_properties", "ComputationManifest",
    ),
    computation_type: req_str(m, "computation_type", "ComputationManifest"),
    is_event_based: req_bool(m, "is_event_based", "ComputationManifest"),
    is_async: req_bool(m, "is_async", "ComputationManifest"),
    data_deps_signature: req_str(
      m, "data_deps_signature", "ComputationManifest",
    ),
    event_deps_signature: req_str(
      m, "event_deps_signature", "ComputationManifest",
    ),
    args_signature: req_str(m, "args_signature", "ComputationManifest"),
    state_signature: req_str(m, "state_signature", "ComputationManifest"),
    output_signature: req_str(m, "output_signature", "ComputationManifest"),
    function_signature: req_str(m, "function_signature", "ComputationManifest"),
    state_graph: sg,
    scope_signature: opt_str(m, "scope_signature", "ComputationManifest"),
    allocation_signature: opt_str(
      m, "allocation_signature", "ComputationManifest",
    ),
    signature: req_str(m, "signature", "ComputationManifest"),
    spec_json,
  }
}

///|
fn sequence_manifest_from_json(
  j : Json,
) -> ScopedSequenceManifest raise MigrationError {
  let m = req_obj(j, "ScopedSequenceManifest")
  let scope_json = match m.get("scope") {
    Some(v) => v
    None =>
      raise MigrationError::ManifestCorrupted(
        message="ScopedSequenceManifest: missing 'scope'",
      )
  }
  {
    id: req_str(m, "id", "ScopedSequenceManifest"),
    data_context: req_str(m, "data_context", "ScopedSequenceManifest"),
    sequence_name: req_str(m, "sequence_name", "ScopedSequenceManifest"),
    host_record: req_str(m, "host_record", "ScopedSequenceManifest"),
    target_property: req_str(m, "target_property", "ScopedSequenceManifest"),
    scope_json,
    scope_signature: req_str(m, "scope_signature", "ScopedSequenceManifest"),
    match_exp_json: opt_json_field(m, "match_exp"),
    initial_value: req_int64(m, "initial_value", "ScopedSequenceManifest"),
    step: req_int64(m, "step", "ScopedSequenceManifest"),
    allow_manual_value: req_bool(
      m, "allow_manual_value", "ScopedSequenceManifest",
    ),
    initialize_from_json: opt_json_field(m, "initialize_from"),
    allocation_signature: req_str(
      m, "allocation_signature", "ScopedSequenceManifest",
    ),
  }
}

///|
fn storage_column_from_json(
  j : Json,
) -> StorageColumnManifest raise MigrationError {
  let m = req_obj(j, "StorageColumnManifest")
  {
    property_name: req_str(m, "property_name", "StorageColumnManifest"),
    column_name: req_str(m, "column_name", "StorageColumnManifest"),
    sqlite_type: req_str(m, "sqlite_type", "StorageColumnManifest"),
    postgres_type: req_str(m, "postgres_type", "StorageColumnManifest"),
    logical_kind: req_str(m, "logical_kind", "StorageColumnManifest"),
    nullable: req_bool(m, "nullable", "StorageColumnManifest"),
    is_primary_key: req_bool(m, "is_primary_key", "StorageColumnManifest"),
    is_foreign_key: req_bool(m, "is_foreign_key", "StorageColumnManifest"),
    references_table: opt_str(m, "references_table", "StorageColumnManifest"),
  }
}

///|
fn storage_table_from_json(
  j : Json,
) -> StorageTableManifest raise MigrationError {
  let m = req_obj(j, "StorageTableManifest")
  let cols : Array[StorageColumnManifest] = []
  for c in req_arr(m, "columns", "StorageTableManifest") {
    cols.push(storage_column_from_json(c))
  }
  {
    table_name: req_str(m, "table_name", "StorageTableManifest"),
    kind: req_str(m, "kind", "StorageTableManifest"),
    record_names: req_str_arr(m, "record_names", "StorageTableManifest"),
    has_discriminator: req_bool(m, "has_discriminator", "StorageTableManifest"),
    columns: cols,
  }
}

///|
fn storage_attr_from_json(
  j : Json,
) -> StorageAttributeManifest raise MigrationError {
  let m = req_obj(j, "StorageAttributeManifest")
  {
    name: req_str(m, "name", "StorageAttributeManifest"),
    table_name: req_str(m, "table_name", "StorageAttributeManifest"),
    column_name: req_str(m, "column_name", "StorageAttributeManifest"),
    sqlite_type: req_str(m, "sqlite_type", "StorageAttributeManifest"),
    postgres_type: req_str(m, "postgres_type", "StorageAttributeManifest"),
    logical_kind: req_str(m, "logical_kind", "StorageAttributeManifest"),
    nullable: req_bool(m, "nullable", "StorageAttributeManifest"),
    computed: req_bool(m, "computed", "StorageAttributeManifest"),
    is_foreign_key: req_bool(m, "is_foreign_key", "StorageAttributeManifest"),
    references_table: opt_str(m, "references_table", "StorageAttributeManifest"),
  }
}

///|
fn storage_record_from_json(
  j : Json,
) -> StorageRecordManifest raise MigrationError {
  let m = req_obj(j, "StorageRecordManifest")
  let attrs : Array[StorageAttributeManifest] = []
  for a in req_arr(m, "attributes", "StorageRecordManifest") {
    attrs.push(storage_attr_from_json(a))
  }
  {
    record_name: req_str(m, "record_name", "StorageRecordManifest"),
    kind: req_str(m, "kind", "StorageRecordManifest"),
    table_name: opt_str(m, "table_name", "StorageRecordManifest"),
    is_abstract: req_bool(m, "is_abstract", "StorageRecordManifest"),
    is_synthetic: req_bool(m, "is_synthetic", "StorageRecordManifest"),
    layout_kind: opt_str(m, "layout_kind", "StorageRecordManifest"),
    layout_signature: opt_str(m, "layout_signature", "StorageRecordManifest"),
    attributes: attrs,
  }
}

///|
fn managed_constraint_from_json(
  j : Json,
) -> ManagedConstraintManifest raise MigrationError {
  let m = req_obj(j, "ManagedConstraintManifest")
  {
    kind: parse_managed_constraint_kind(
      req_str(m, "kind", "ManagedConstraintManifest"),
    ),
    object_type: parse_managed_constraint_object_type(
      req_str(m, "object_type", "ManagedConstraintManifest"),
    ),
    record_name: req_str(m, "record_name", "ManagedConstraintManifest"),
    table_name: req_str(m, "table_name", "ManagedConstraintManifest"),
    constraint_name: req_str(m, "constraint_name", "ManagedConstraintManifest"),
    physical_name: req_str(m, "physical_name", "ManagedConstraintManifest"),
    properties: req_str_arr(m, "properties", "ManagedConstraintManifest"),
    columns: req_str_arr(m, "columns", "ManagedConstraintManifest"),
    where_clause_json: opt_json_field(m, "where_clause"),
    check_expr_json: opt_json_field(m, "check_expr"),
    violation_code: opt_str(m, "violation_code", "ManagedConstraintManifest"),
  }
}

///|
fn managed_index_from_json(
  j : Json,
) -> ManagedIndexManifest raise MigrationError {
  let m = req_obj(j, "ManagedIndexManifest")
  let index_method_json = match m.get("index_method") {
    Some(v) => v
    None =>
      raise MigrationError::ManifestCorrupted(
        message="ManagedIndexManifest: missing 'index_method'",
      )
  }
  let source_json = match m.get("source") {
    Some(v) => v
    None =>
      raise MigrationError::ManifestCorrupted(
        message="ManagedIndexManifest: missing 'source'",
      )
  }
  {
    record_name: req_str(m, "record_name", "ManagedIndexManifest"),
    table_name: req_str(m, "table_name", "ManagedIndexManifest"),
    index_name: req_str(m, "index_name", "ManagedIndexManifest"),
    physical_name: req_str(m, "physical_name", "ManagedIndexManifest"),
    properties: req_str_arr(m, "properties", "ManagedIndexManifest"),
    columns: req_str_arr(m, "columns", "ManagedIndexManifest"),
    unique: req_bool(m, "unique", "ManagedIndexManifest"),
    where_clause_json: opt_json_field(m, "where_clause"),
    index_method_json,
    source_json,
    skip_if_unsupported: match m.get("skip_if_unsupported") {
      Some(True) => true
      _ => false
    },
  }
}

///|
fn policy_binding_manifest_from_json(
  j : Json,
) -> PolicyBindingManifest raise MigrationError {
  let m = req_obj(j, "PolicyBindingManifest")
  let conditions_json = match m.get("conditions") {
    Some(v) => v
    None =>
      raise MigrationError::ManifestCorrupted(
        message="PolicyBindingManifest: missing 'conditions'",
      )
  }
  {
    interaction_name: req_str(m, "interaction_name", "PolicyBindingManifest"),
    conditions_json,
    signature: req_str(m, "signature", "PolicyBindingManifest"),
  }
}

///|
fn outbox_manifest_from_json(j : Json) -> OutboxManifest raise MigrationError {
  let m = req_obj(j, "OutboxManifest")
  let spec_json = match m.get("spec") {
    Some(v) => v
    None =>
      raise MigrationError::ManifestCorrupted(
        message="OutboxManifest: missing 'spec'",
      )
  }
  {
    name: req_str(m, "name", "OutboxManifest"),
    topic: req_str(m, "topic", "OutboxManifest"),
    source_record: req_str(m, "source_record", "OutboxManifest"),
    spec_json,
    signature: req_str(m, "signature", "OutboxManifest"),
  }
}

///|
fn scheduled_trigger_manifest_from_json(
  j : Json,
) -> ScheduledTriggerManifest raise MigrationError {
  let m = req_obj(j, "ScheduledTriggerManifest")
  let spec_json = match m.get("spec") {
    Some(v) => v
    None =>
      raise MigrationError::ManifestCorrupted(
        message="ScheduledTriggerManifest: missing 'spec'",
      )
  }
  {
    name: req_str(m, "name", "ScheduledTriggerManifest"),
    host_entity: req_str(m, "host_entity", "ScheduledTriggerManifest"),
    due_at_property: req_str(m, "due_at_property", "ScheduledTriggerManifest"),
    fence_property: opt_str(m, "fence_property", "ScheduledTriggerManifest"),
    spec_json,
    signature: req_str(m, "signature", "ScheduledTriggerManifest"),
  }
}

///|
fn external_process_manifest_from_json(
  j : Json,
) -> ExternalProcessManifest raise MigrationError {
  let m = req_obj(j, "ExternalProcessManifest")
  let spec_json = match m.get("spec") {
    Some(v) => v
    None =>
      raise MigrationError::ManifestCorrupted(
        message="ExternalProcessManifest: missing 'spec'",
      )
  }
  {
    name: req_str(m, "name", "ExternalProcessManifest"),
    host_entity: req_str(m, "host_entity", "ExternalProcessManifest"),
    state_property: opt_str(m, "state_property", "ExternalProcessManifest"),
    attempt_fence_property: req_str(
      m, "attempt_fence_property", "ExternalProcessManifest",
    ),
    outbox_topic: req_str(m, "outbox_topic", "ExternalProcessManifest"),
    spec_json,
    signature: req_str(m, "signature", "ExternalProcessManifest"),
  }
}

///|
fn storage_manifest_from_json(j : Json) -> StorageManifest raise MigrationError {
  let m = req_obj(j, "StorageManifest")
  let tables : Array[StorageTableManifest] = []
  for t in req_arr(m, "tables", "StorageManifest") {
    tables.push(storage_table_from_json(t))
  }
  let records : Array[StorageRecordManifest] = []
  for r in req_arr(m, "records", "StorageManifest") {
    records.push(storage_record_from_json(r))
  }
  let mcs : Array[ManagedConstraintManifest] = []
  for mc in req_arr(m, "managed_constraints", "StorageManifest") {
    mcs.push(managed_constraint_from_json(mc))
  }
  let mis : Array[ManagedIndexManifest] = []
  for mi in opt_arr_or_empty(m, "managed_indexes", "StorageManifest") {
    mis.push(managed_index_from_json(mi))
  }
  { tables, records, managed_constraints: mcs, managed_indexes: mis, }
}

///|
fn compatibility_from_json(
  j : Json,
) -> MigrationCompatibility raise MigrationError {
  let m = req_obj(j, "MigrationCompatibility")
  {
    from_model_hash: req_str(m, "from_model_hash", "MigrationCompatibility"),
    compatible: req_bool(m, "compatible", "MigrationCompatibility"),
    reasons: req_str_arr(m, "reasons", "MigrationCompatibility"),
  }
}

///|
/// Nothing is wrong with such a manifest: it is what the schema declares.
fn manifest_too_deep(what : String) -> MigrationError {
  InstallFailed(
    phase="manifest",
    message="the manifest of the schema \{what}: it \{@text.too_deep_to_read}. Declare what is nested less deep",
  )
}

///|
/// Parses a `MigrationManifest` from JSON and validates `generator_version == "1"`.
pub fn migration_manifest_from_json(
  j : Json,
) -> MigrationManifest raise MigrationError {
  // Not one the framework wrote: the database would have refused it.
  if @text.json_has_half_pair(j) {
    raise MigrationError::ManifestCorrupted(
      message="MigrationManifest: the JSON has half a surrogate pair",
    )
  }
  if is_nested_too_deep(j) {
    raise manifest_too_deep("cannot be read")
  }
  let j = flat_where_deep(j)
  let m = req_obj(j, "MigrationManifest")
  let gen_ver = req_str(m, "generator_version", "MigrationManifest")
  if gen_ver != migration_manifest_generator_version {
    raise MigrationError::UnsupportedGeneratorVersion(
      expected=migration_manifest_generator_version,
      actual=gen_ver,
      message="Unsupported migration manifest generatorVersion '" +
        gen_ver +
        "'; expected '" +
        migration_manifest_generator_version +
        "'",
    )
  }
  let model_hash = req_str(m, "model_hash", "MigrationManifest")
  let compatible_from : Array[String]? = match m.get("compatible_from") {
    None | Some(Null) => None
    Some(Array(arr)) => {
      let out : Array[String] = []
      for item in arr {
        match item {
          String(s) => out.push(s)
          _ =>
            raise MigrationError::ManifestCorrupted(
              message="MigrationManifest: non-string entry in compatible_from",
            )
        }
      }
      Some(out)
    }
    _ =>
      raise MigrationError::ManifestCorrupted(
        message="MigrationManifest: compatible_from must be string array or null",
      )
  }
  let compatibility = match opt_json_field(m, "compatibility") {
    Some(v) => Some(compatibility_from_json(v))
    None => None
  }
  let entities : Array[EntityManifest] = []
  for e in req_arr(m, "entities", "MigrationManifest") {
    entities.push(entity_manifest_from_json(e))
  }
  let relations : Array[RelationManifest] = []
  for r in req_arr(m, "relations", "MigrationManifest") {
    relations.push(relation_manifest_from_json(r))
  }
  let dictionaries : Array[DictionaryManifest] = []
  for d in req_arr(m, "dictionaries", "MigrationManifest") {
    dictionaries.push(dictionary_manifest_from_json(d))
  }
  let custom_property_types : Array[CustomPropertyTypeManifest] = []
  for ct in req_arr(m, "custom_property_types", "MigrationManifest") {
    custom_property_types.push(custom_type_manifest_from_json(ct))
  }
  let computations : Array[ComputationManifest] = []
  for c in req_arr(m, "computations", "MigrationManifest") {
    computations.push(computation_manifest_from_json(c))
  }
  let sequences : Array[ScopedSequenceManifest] = []
  for s in req_arr(m, "sequences", "MigrationManifest") {
    sequences.push(sequence_manifest_from_json(s))
  }
  let policy_bindings : Array[PolicyBindingManifest] = []
  for pb in opt_arr_or_empty(m, "policy_bindings", "MigrationManifest") {
    policy_bindings.push(policy_binding_manifest_from_json(pb))
  }
  let interactions : Array[InteractionManifest] = []
  for im in opt_arr_or_empty(m, "interactions", "MigrationManifest") {
    interactions.push(interaction_manifest_from_json(im))
  }
  let outboxes : Array[OutboxManifest] = []
  for ob in opt_arr_or_empty(m, "outboxes", "MigrationManifest") {
    outboxes.push(outbox_manifest_from_json(ob))
  }
  let scheduled_triggers : Array[ScheduledTriggerManifest] = []
  for st in opt_arr_or_empty(m, "scheduled_triggers", "MigrationManifest") {
    scheduled_triggers.push(scheduled_trigger_manifest_from_json(st))
  }
  let external_processes : Array[ExternalProcessManifest] = []
  for ep in opt_arr_or_empty(m, "external_processes", "MigrationManifest") {
    external_processes.push(external_process_manifest_from_json(ep))
  }
  let storage_json = match m.get("storage") {
    Some(v) => v
    None =>
      raise MigrationError::ManifestCorrupted(
        message="MigrationManifest: missing 'storage'",
      )
  }
  let storage = storage_manifest_from_json(storage_json)
  {
    generator_version: gen_ver,
    model_hash,
    compatible_from,
    compatibility,
    text_collation: opt_str(m, "text_collation", "MigrationManifest"),
    entities,
    relations,
    dictionaries,
    custom_property_types,
    computations,
    sequences,
    policy_bindings,
    interactions,
    outboxes,
    scheduled_triggers,
    external_processes,
    storage,
  }
}

///|
/// Parses a `MigrationManifest` from canonical JSON text and validates `generator_version`.
pub fn migration_manifest_from_json_string(
  raw : String,
) -> MigrationManifest raise MigrationError {
  let parsed : Json = @text.parse_json_of_any_depth(raw) catch {
    err =>
      raise MigrationError::ManifestCorrupted(
        message="Failed to parse _MigrationManifest_ JSON: " + err.to_string(),
      )
  }
  migration_manifest_from_json(parsed)
}

// ============================================================================
// Persistence in Dedicated `_MigrationManifest_` System Table
// ============================================================================

///|
fn compile_manifest_table_ddl(dialect : @driver.Dialect) -> String {
  let ts_ty = match dialect {
    @driver.Dialect::Sqlite => "INTEGER"
    @driver.Dialect::Postgres => "BIGINT"
  }
  let text = @storage.text_column_type(dialect)
  "CREATE TABLE IF NOT EXISTS " +
  dialect.quote_identifier(migration_manifest_table_name) +
  " (" +
  dialect.quote_identifier("key") +
  " \{text} PRIMARY KEY, " +
  dialect.quote_identifier("model_hash") +
  " \{text} NOT NULL, " +
  dialect.quote_identifier("generator_version") +
  " \{text} NOT NULL, " +
  dialect.quote_identifier("manifest_json") +
  " \{text} NOT NULL, " +
  dialect.quote_identifier("updated_at") +
  " " +
  ts_ty +
  " NOT NULL)"
}

///|
/// Ensures the dedicated `_MigrationManifest_` system table exists.
async fn ensure_migration_manifest_table(
  driver : &@driver.DatabaseDriver,
) -> Unit raise MigrationError {
  let ddl = compile_manifest_table_ddl(driver.dialect())
  let _ = driver.execute(ddl, []) catch {
    err => raise MigrationError::Driver(err)
  }
}

///|
/// Ensures the dedicated `_MigrationManifest_` system table exists inside an active transaction.
async fn ensure_migration_manifest_table_in_tx(
  tx : &@driver.TransactionConn,
) -> Unit raise MigrationError {
  let ddl = compile_manifest_table_ddl(tx.dialect())
  let _ = tx.execute(ddl, []) catch { err => raise MigrationError::Driver(err) }
}

///|
fn compile_manifest_upsert_sql(dialect : @driver.Dialect) -> String {
  let qtbl = dialect.quote_identifier(migration_manifest_table_name)
  let qkey = dialect.quote_identifier("key")
  let qhash = dialect.quote_identifier("model_hash")
  let qver = dialect.quote_identifier("generator_version")
  let qjson = dialect.quote_identifier("manifest_json")
  let qts = dialect.quote_identifier("updated_at")
  "INSERT INTO " +
  qtbl +
  " (" +
  qkey +
  ", " +
  qhash +
  ", " +
  qver +
  ", " +
  qjson +
  ", " +
  qts +
  ") VALUES (" +
  dialect.placeholder(1) +
  ", " +
  dialect.placeholder(2) +
  ", " +
  dialect.placeholder(3) +
  ", " +
  dialect.placeholder(4) +
  ", " +
  dialect.placeholder(5) +
  ") ON CONFLICT (" +
  qkey +
  ") DO UPDATE SET " +
  qhash +
  " = EXCLUDED." +
  qhash +
  ", " +
  qver +
  " = EXCLUDED." +
  qver +
  ", " +
  qjson +
  " = EXCLUDED." +
  qjson +
  ", " +
  qts +
  " = EXCLUDED." +
  qts
}

///|
/// The text `manifest` is saved as. One that could not be read back is refused.
fn manifest_text_to_save(
  manifest : MigrationManifest,
) -> String raise MigrationError {
  let json = manifest.to_json()
  if is_nested_too_deep(json) {
    raise manifest_too_deep("cannot be saved")
  }
  canonical_json_stringify(json)
}

///|
/// Persists `manifest` under key `"current"` in `_MigrationManifest_` (creating the table if absent).
///
/// Raises `MigrationError::UnfinishedMigration`, and writes nothing, while a
/// migration has not finished: what it has done is not known to be of `manifest`.
pub async fn save_migration_manifest(
  driver : &@driver.DatabaseDriver,
  manifest : MigrationManifest,
  updated_at : Int64,
) -> Unit raise MigrationError {
  // Before the first statement: the caller can still change the arrays of its
  // manifest, whose hash is stored next to the content.
  let json_str = manifest_text_to_save(manifest)
  ensure_migration_manifest_table(driver)
  with_migration_tx(driver, ReadCommitted, "manifest", async fn(tx) -> Unit {
    refuse_manifest_beside_unfinished_run_in_tx(tx)
    write_manifest_row_in_tx(tx, manifest, json_str, updated_at)
  })
}

///|
async fn refuse_manifest_beside_unfinished_run(
  driver : &@driver.DatabaseDriver,
) -> Unit raise MigrationError {
  with_migration_tx(driver, ReadCommitted, "manifest", async fn(tx) -> Unit {
    refuse_manifest_beside_unfinished_run_in_tx(tx)
  })
}

///|
/// Only the migration itself writes a manifest while it has not finished.
async fn refuse_manifest_beside_unfinished_run_in_tx(
  tx : &@driver.TransactionConn,
) -> Unit raise MigrationError {
  let run = @unfinished_run.lock_run_before_manifest(tx) catch {
    err => raise MigrationError::Driver(err)
  }
  if run is Some(run) {
    raise unfinished_before_manifest(run)
  }
}

///|
fn unfinished_before_manifest(
  run : @unfinished_run.LockedRun,
) -> MigrationError {
  let found = run.changed()
  if found.superseded || found.manifest_gone is Some(_) {
    return changed_by_run_error(
      found, "Cannot write down which model the database has",
    )
  }
  let changed = found.changed
  let what_then = if changed.is_empty() {
    "Run it again to finish it, or discard it with `discard_unfinished_migration_run`, first"
  } else {
    "It has already changed \{changed.join("; ")}, so it cannot be discarded: run it again to finish it first"
  }
  UnfinishedMigration(
    migration_id=run.id,
    target_model_hash=run.target_model_hash,
    phase=run.phase,
    changed~,
    message="Cannot write down which model the database has: the migration '\{run.id}' to the model '\{run.target_model_hash}' (phase \{run.phase}, status \{run.status}) has not finished. \{what_then}.",
  )
}

///|
/// Persists `manifest` under key `"current"` in `_MigrationManifest_` inside an active transaction.
async fn save_migration_manifest_in_tx(
  tx : &@driver.TransactionConn,
  manifest : MigrationManifest,
  updated_at : Int64,
) -> Unit raise MigrationError {
  ensure_migration_manifest_table_in_tx(tx)
  let json_str = manifest_text_to_save(manifest)
  write_manifest_row_in_tx(tx, manifest, json_str, updated_at)
}

///|
async fn write_manifest_row_in_tx(
  tx : &@driver.TransactionConn,
  manifest : MigrationManifest,
  json_str : String,
  updated_at : Int64,
) -> Unit raise MigrationError {
  let sql = compile_manifest_upsert_sql(tx.dialect())
  let _ = tx.execute(sql, [
    @driver.SqlValue::Text(migration_manifest_current_key),
    @driver.SqlValue::Text(manifest.model_hash),
    @driver.SqlValue::Text(manifest.generator_version),
    @driver.SqlValue::Text(json_str),
    @driver.SqlValue::Int(updated_at),
  ]) catch {
    err => raise MigrationError::Driver(err)
  }
}

///|
fn decode_manifest_row(
  row : @driver.SqlRow,
) -> MigrationManifest raise MigrationError {
  let row_ver = match row.get("generator_version") {
    Some(@driver.SqlValue::Text(s)) => s
    _ =>
      raise MigrationError::ManifestCorrupted(
        message="_MigrationManifest_ row missing generator_version",
      )
  }
  if row_ver != migration_manifest_generator_version {
    raise MigrationError::UnsupportedGeneratorVersion(
      expected=migration_manifest_generator_version,
      actual=row_ver,
      message="Unsupported migration manifest generatorVersion '" +
        row_ver +
        "'; expected '" +
        migration_manifest_generator_version +
        "'",
    )
  }
  let row_hash = match row.get("model_hash") {
    Some(@driver.SqlValue::Text(s)) => s
    _ =>
      raise MigrationError::ManifestCorrupted(
        message="_MigrationManifest_ row missing model_hash",
      )
  }
  let raw_json = match row.get("manifest_json") {
    Some(@driver.SqlValue::Text(s)) => s
    _ =>
      raise MigrationError::ManifestCorrupted(
        message="_MigrationManifest_ row missing manifest_json",
      )
  }
  let manifest = migration_manifest_from_json_string(raw_json)
  if manifest.model_hash != row_hash {
    raise MigrationError::ManifestCorrupted(
      message="_MigrationManifest_ column model_hash '" +
        row_hash +
        "' does not match manifest_json.model_hash '" +
        manifest.model_hash +
        "'",
    )
  }
  manifest
}

///|
/// Loads the active `"current"` manifest from `_MigrationManifest_` if the table and row exist.
/// Validates `generator_version == "1"` and manifest integrity.
pub async fn load_migration_manifest(
  driver : &@driver.DatabaseDriver,
) -> MigrationManifest? raise MigrationError {
  let catalog = introspect_database_catalog(driver)
  if !catalog.tables.contains(migration_manifest_table_name) {
    return None
  }
  let d = driver.dialect()
  let sql = "SELECT " +
    d.quote_identifier("model_hash") +
    ", " +
    d.quote_identifier("generator_version") +
    ", " +
    d.quote_identifier("manifest_json") +
    " FROM " +
    d.quote_identifier(migration_manifest_table_name) +
    " WHERE " +
    d.quote_identifier("key") +
    " = " +
    d.placeholder(1)
  let rows = driver.query(sql, [
    @driver.SqlValue::Text(migration_manifest_current_key),
  ]) catch {
    err => raise MigrationError::Driver(err)
  }
  if rows.length() == 0 {
    None
  } else {
    Some(decode_manifest_row(rows[0]))
  }
}
