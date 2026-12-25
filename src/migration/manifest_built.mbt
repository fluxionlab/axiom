///|
/// The manifest of a schema is built by a package the runtime can use as well.
pub using @manifest {
  type ComputationManifest,
  type CustomPropertyTypeManifest,
  type DictionaryManifest,
  type EntityManifest,
  type ExternalProcessManifest,
  type InteractionManifest,
  type ManagedConstraintManifest,
  type ManagedIndexManifest,
  type MigrationCompatibility,
  type MigrationManifest,
  type OutboxManifest,
  type PolicyBindingManifest,
  type PropertyManifest,
  type RelationManifest,
  type ScheduledTriggerManifest,
  type ScopedSequenceManifest,
  type StateGraphManifest,
  type StorageAttributeManifest,
  type StorageColumnManifest,
  type StorageManifest,
  type StorageRecordManifest,
  type StorageTableManifest,
  build_migration_manifest,
}

///|
using @manifest_json {
  canonical_json_stringify,
  flat_parts,
  flat_where_deep,
  is_nested_too_deep,
  is_same_json,
  managed_constraint_kind_str,
  migration_manifest_generator_version,
  opt_json_to_json,
  opt_string_to_json,
  sha256_canonical_json,
  sorted_strings,
  string_array_to_json,
}

///|
fn property_manifest_to_json(property : PropertyManifest) -> Json {
  property.written(@kernel.Cap::mint())
}

///|
fn relation_manifest_to_json(relation : RelationManifest) -> Json {
  relation.written(@kernel.Cap::mint())
}

///|
fn dictionary_manifest_to_json(dictionary : DictionaryManifest) -> Json {
  dictionary.written(@kernel.Cap::mint())
}

///|
fn storage_manifest_to_json(storage : StorageManifest) -> Json {
  storage.written(@kernel.Cap::mint())
}
