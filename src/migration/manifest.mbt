///|
/// System table name storing the canonical `_MigrationManifest_` document independently
/// of user `_RealDictionary_` keys (`D-02`).
pub let migration_manifest_table_name : String = "_MigrationManifest_"

///|
/// Primary key of the active manifest row inside `_MigrationManifest_`.
let migration_manifest_current_key : String = "current"

///|
/// Authoritative manifest generator version enforced on load (`REQ-01`, `D-02`).
let migration_manifest_generator_version : String = "1"

///|
/// Read-compatibility classification attached to a manifest written by a migration (`D-03`).
#derive(Eq, Debug)
pub(all) struct MigrationCompatibility {
  from_model_hash : String
  compatible : Bool
  reasons : Array[String]
}

///|
/// StateMachine state-graph topology summary captured for state-graph diffing and mapping (`D-02`, `D-06`).
#derive(Eq, Debug)
pub(all) struct StateGraphManifest {
  node_names : Array[String]
  initial_state_name : String
}

///|
/// Canonical manifest entry for a declared `ScopedSequence` property computation (`REQ-01`).
#derive(Eq, Debug)
pub(all) struct ScopedSequenceManifest {
  id : String
  data_context : String
  sequence_name : String
  host_record : String
  target_property : String
  scope_json : Json
  scope_signature : String
  match_exp_json : Json?
  initial_value : Int64
  step : Int64
  allow_manual_value : Bool
  initialize_from_json : Json?
  allocation_signature : String
}

///|
/// Canonical manifest entry for any of the 12 sync/async `ComputationSpec` kinds (`REQ-01`).
#derive(Eq, Debug)
pub(all) struct ComputationManifest {
  id : String
  data_context : String
  target_kind : String
  target_record : String
  target_property : String?
  computation_type : String
  is_event_based : Bool
  is_async : Bool
  data_deps_signature : String
  event_deps_signature : String
  args_signature : String
  state_signature : String
  output_signature : String
  function_signature : String
  state_graph : StateGraphManifest?
  scope_signature : String?
  allocation_signature : String?
  signature : String
  spec_json : Json
}

///|
/// Canonical manifest descriptor for a declared entity or relation property.
#derive(Eq, Debug)
pub(all) struct PropertyManifest {
  name : String
  kind_tag : String
  scalar_type : String?
  custom_type_name : String?
  sqlite_type : String?
  postgres_type : String?
  custom_args : Json?
  collection : Bool
  nullable : Bool
  default_value_json : Json?
  computed_expr : String?
  computed : Bool
}

///|
/// Canonical manifest descriptor for a declared `Entity`.
#derive(Eq, Debug)
pub(all) struct EntityManifest {
  name : String
  properties : Array[PropertyManifest]
  is_derived : Bool
  identity_json : Json?
  retention_json : Json?
  constraints_json : Array[Json]
  non_null_constraints_json : Array[Json]
  filtered_json : Json?
  merged_json : Json?
}

///|
/// Canonical manifest descriptor for a declared `Relation` and its physical layout.
#derive(Eq, Debug)
pub(all) struct RelationManifest {
  name : String
  source : String
  source_property : String
  target : String
  target_property : String
  cardinality : String
  is_symmetric : Bool
  is_target_reliance : Bool
  is_derived : Bool
  layout_json : Json?
  properties : Array[PropertyManifest]
  constraints_json : Array[Json]
  filtered_json : Json?
  merged_json : Json?
}

///|
/// Canonical manifest descriptor for a declared `RealDictionary`.
#derive(Eq, Debug)
pub(all) struct DictionaryManifest {
  name : String
  scalar_type : String
  collection : Bool
  default_value_json : Json?
  computed : Bool
}

///|
/// Canonical manifest descriptor for a registered custom `PropertyType` extension.
#derive(Eq, Debug)
pub(all) struct CustomPropertyTypeManifest {
  name : String
  sqlite_type : String
  postgres_type : String
  args : Json?
}

///|
/// Canonical physical column descriptor derived from `EntityToTableMap`.
#derive(Eq, Debug)
pub(all) struct StorageColumnManifest {
  property_name : String
  column_name : String
  sqlite_type : String
  postgres_type : String
  logical_kind : String
  nullable : Bool
  is_primary_key : Bool
  is_foreign_key : Bool
  references_table : String?
}

///|
/// Canonical physical table descriptor derived from `EntityToTableMap`.
#derive(Eq, Debug)
pub(all) struct StorageTableManifest {
  table_name : String
  kind : String
  record_names : Array[String]
  has_discriminator : Bool
  columns : Array[StorageColumnManifest]
}

///|
/// Canonical attribute-to-physical-column mapping for logical superset & path-move detection.
#derive(Eq, Debug)
pub(all) struct StorageAttributeManifest {
  name : String
  table_name : String
  column_name : String
  sqlite_type : String
  postgres_type : String
  logical_kind : String
  nullable : Bool
  computed : Bool
  is_foreign_key : Bool
  references_table : String?
}

///|
/// Canonical logical-record-to-physical-storage mapping descriptor.
#derive(Eq, Debug)
pub(all) struct StorageRecordManifest {
  record_name : String
  kind : String
  table_name : String?
  is_abstract : Bool
  is_synthetic : Bool
  layout_kind : String?
  layout_signature : String?
  attributes : Array[StorageAttributeManifest]
}

///|
/// Canonical managed constraint descriptor compiled from `EntityToTableMap`.
#derive(Eq, Debug)
pub(all) struct ManagedConstraintManifest {
  kind : @storage.ManagedConstraintKind
  object_type : @storage.ManagedConstraintObjectType
  record_name : String
  table_name : String
  constraint_name : String
  physical_name : String
  properties : Array[String]
  columns : Array[String]
  where_clause_json : Json?
  violation_code : String?
}

///|
/// Compiled storage layout snapshot persisted inside `_MigrationManifest_`.
#derive(Eq, Debug)
pub(all) struct StorageManifest {
  tables : Array[StorageTableManifest]
  records : Array[StorageRecordManifest]
  managed_constraints : Array[ManagedConstraintManifest]
}

///|
/// Complete canonical `_MigrationManifest_` document (`REQ-01`, `D-02`, `D-03`).
/// `compatible_from` and `compatibility` are migration-time annotations excluded from `model_hash`.
#derive(Eq, Debug)
pub(all) struct MigrationManifest {
  generator_version : String
  model_hash : String
  compatible_from : Array[String]?
  compatibility : MigrationCompatibility?
  entities : Array[EntityManifest]
  relations : Array[RelationManifest]
  dictionaries : Array[DictionaryManifest]
  custom_property_types : Array[CustomPropertyTypeManifest]
  computations : Array[ComputationManifest]
  sequences : Array[ScopedSequenceManifest]
  storage : StorageManifest
}

///|
fn opt_string_to_json(v : String?) -> Json {
  match v {
    Some(s) => Json::string(s)
    None => Json::null()
  }
}

///|
fn opt_json_to_json(v : Json?) -> Json {
  match v {
    Some(j) => j
    None => Json::null()
  }
}

///|
fn string_array_to_json(arr : Array[String]) -> Json {
  Json::array(arr.map(Json::string))
}

///|
fn sorted_strings(arr : Array[String]) -> Array[String] {
  let out = arr.copy()
  out.sort()
  out
}

///|
fn mutation_event_kind_str(kind : @core.MutationEventKind) -> String {
  match kind {
    @core.MutationEventKind::Create => "Create"
    @core.MutationEventKind::Update => "Update"
    @core.MutationEventKind::Delete => "Delete"
    @core.MutationEventKind::Any => "Any"
  }
}

///|
fn computation_phase_str(phase : @core.ComputationPhase) -> String {
  match phase {
    @core.ComputationPhase::BeforeAll => "BeforeAll"
    @core.ComputationPhase::Normal => "Normal"
    @core.ComputationPhase::AfterAll => "AfterAll"
  }
}

///|
fn column_logical_kind_str(kind : @storage.ColumnLogicalKind) -> String {
  match kind {
    @storage.ColumnLogicalKind::Text => "Text"
    @storage.ColumnLogicalKind::Int => "Int"
    @storage.ColumnLogicalKind::Float => "Float"
    @storage.ColumnLogicalKind::Decimal(precision~, scale~) =>
      "Decimal(" + precision.to_string() + "," + scale.to_string() + ")"
    @storage.ColumnLogicalKind::Bool => "Bool"
    @storage.ColumnLogicalKind::Bytes => "Bytes"
    @storage.ColumnLogicalKind::Json => "Json"
    @storage.ColumnLogicalKind::Custom(name) => "Custom:" + name
  }
}

///|
fn managed_constraint_kind_str(kind : @storage.ManagedConstraintKind) -> String {
  match kind {
    @storage.ManagedConstraintKind::Unique => "Unique"
    @storage.ManagedConstraintKind::PartialUnique => "PartialUnique"
    @storage.ManagedConstraintKind::NonNull => "NonNull"
    @storage.ManagedConstraintKind::EntityIdentity => "EntityIdentity"
    @storage.ManagedConstraintKind::Check => "Check"
  }
}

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
fn managed_constraint_object_type_str(
  ot : @storage.ManagedConstraintObjectType,
) -> String {
  match ot {
    @storage.ManagedConstraintObjectType::Index => "Index"
    @storage.ManagedConstraintObjectType::Check => "Check"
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
fn encode_match_op(op : @core.MatchOp) -> Json {
  let obj : Map[String, Json] = Map([])
  match op {
    @core.MatchOp::Eq(v) => {
      obj.set("tag", Json::string("Eq"))
      obj.set("value", v)
    }
    @core.MatchOp::Ne(v) => {
      obj.set("tag", Json::string("Ne"))
      obj.set("value", v)
    }
    @core.MatchOp::Gt(v) => {
      obj.set("tag", Json::string("Gt"))
      obj.set("value", v)
    }
    @core.MatchOp::Gte(v) => {
      obj.set("tag", Json::string("Gte"))
      obj.set("value", v)
    }
    @core.MatchOp::Lt(v) => {
      obj.set("tag", Json::string("Lt"))
      obj.set("value", v)
    }
    @core.MatchOp::Lte(v) => {
      obj.set("tag", Json::string("Lte"))
      obj.set("value", v)
    }
    @core.MatchOp::In(vs) => {
      obj.set("tag", Json::string("In"))
      obj.set("values", Json::array(vs))
    }
    @core.MatchOp::NotIn(vs) => {
      obj.set("tag", Json::string("NotIn"))
      obj.set("values", Json::array(vs))
    }
    @core.MatchOp::IsNull => obj.set("tag", Json::string("IsNull"))
    @core.MatchOp::IsNotNull => obj.set("tag", Json::string("IsNotNull"))
    @core.MatchOp::Contains(s) => {
      obj.set("tag", Json::string("Contains"))
      obj.set("value", Json::string(s))
    }
    @core.MatchOp::StartsWith(s) => {
      obj.set("tag", Json::string("StartsWith"))
      obj.set("value", Json::string(s))
    }
    @core.MatchOp::EndsWith(s) => {
      obj.set("tag", Json::string("EndsWith"))
      obj.set("value", Json::string(s))
    }
  }
  Json::object(obj)
}

///|
fn encode_bool_exp(exp : @core.BoolExp) -> Json {
  let obj : Map[String, Json] = Map([])
  match exp {
    @core.BoolExp::True => obj.set("tag", Json::string("True"))
    @core.BoolExp::False => obj.set("tag", Json::string("False"))
    @core.BoolExp::Atom(atom) => {
      obj.set("tag", Json::string("Atom"))
      obj.set("key", Json::string(atom.key))
      obj.set("op", encode_match_op(atom.op))
    }
    @core.BoolExp::And(left, right) => {
      obj.set("tag", Json::string("And"))
      obj.set("left", encode_bool_exp(left))
      obj.set("right", encode_bool_exp(right))
    }
    @core.BoolExp::Or(left, right) => {
      obj.set("tag", Json::string("Or"))
      obj.set("left", encode_bool_exp(left))
      obj.set("right", encode_bool_exp(right))
    }
    @core.BoolExp::Not(inner) => {
      obj.set("tag", Json::string("Not"))
      obj.set("inner", encode_bool_exp(inner))
    }
    @core.BoolExp::HierarchyMatch(
      parent_key~,
      root_id~,
      direction~,
      include_self~,
      max_depth~,
    ) => {
      obj.set("tag", Json::string("HierarchyMatch"))
      obj.set("parent_key", Json::string(parent_key))
      obj.set("root_id", root_id)
      obj.set(
        "direction",
        Json::string(
          match direction {
            @core.HierarchyDirection::Descendants => "Descendants"
            @core.HierarchyDirection::Ancestors => "Ancestors"
          },
        ),
      )
      obj.set("include_self", Json::boolean(include_self))
      obj.set("max_depth", Json::number(max_depth.to_double()))
    }
  }
  Json::object(obj)
}

///|
fn encode_default_value(dv : @core.DefaultValueSpec) -> Json {
  let obj : Map[String, Json] = Map([])
  match dv {
    @core.DefaultValueSpec::Literal(j) => {
      obj.set("tag", Json::string("Literal"))
      obj.set("value", j)
    }
    @core.DefaultValueSpec::NowMs => obj.set("tag", Json::string("NowMs"))
    @core.DefaultValueSpec::NamedGenerator(name) => {
      obj.set("tag", Json::string("NamedGenerator"))
      obj.set("name", Json::string(name))
    }
  }
  Json::object(obj)
}

///|
fn encode_async_config(ac : @core.AsyncConfig) -> Json {
  let obj : Map[String, Json] = Map([])
  obj.set("task_record_name", Json::string(ac.task_record_name))
  let fs_obj : Map[String, Json] = Map([])
  match ac.freshness_strategy {
    @core.AsyncFreshnessStrategy::ByRecordAndComputation =>
      fs_obj.set("tag", Json::string("ByRecordAndComputation"))
    @core.AsyncFreshnessStrategy::ByComputationGlobal =>
      fs_obj.set("tag", Json::string("ByComputationGlobal"))
    @core.AsyncFreshnessStrategy::CustomKey(k) => {
      fs_obj.set("tag", Json::string("CustomKey"))
      fs_obj.set("key", Json::string(k))
    }
  }
  obj.set("freshness_strategy", Json::object(fs_obj))
  obj.set("max_retries", Json::number(ac.max_retries.to_double()))
  obj.set(
    "timeout_ms",
    match ac.timeout_ms {
      Some(t) => Json::number(t.to_double())
      None => Json::null()
    },
  )
  obj.set(
    "orphan_policy",
    Json::string(
      match ac.orphan_policy {
        @core.OrphanTaskPolicy::ParkOrphanedRecord => "ParkOrphanedRecord"
        @core.OrphanTaskPolicy::DeleteOnHostDelete => "DeleteOnHostDelete"
      },
    ),
  )
  obj.set(
    "retention_ms",
    match ac.retention_ms {
      Some(r) => Json::number(r.to_double())
      None => Json::null()
    },
  )
  Json::object(obj)
}

///|
fn encode_data_dep_spec(dep : @core.DataDepSpec) -> Json {
  let obj : Map[String, Json] = Map([])
  obj.set("alias_name", Json::string(dep.alias_name))
  let kind_obj : Map[String, Json] = Map([])
  match dep.dep {
    @core.DataDepKind::RecordDep(record_name~, attribute_query~, match_exp~) => {
      kind_obj.set("tag", Json::string("RecordDep"))
      kind_obj.set("record_name", Json::string(record_name))
      kind_obj.set(
        "attribute_query",
        string_array_to_json(sorted_strings(attribute_query)),
      )
      kind_obj.set(
        "match_exp",
        match match_exp {
          Some(me) => encode_bool_exp(me)
          None => Json::null()
        },
      )
    }
    @core.DataDepKind::PropertyDep(property_path~) => {
      kind_obj.set("tag", Json::string("PropertyDep"))
      kind_obj.set("property_path", Json::string(property_path))
    }
    @core.DataDepKind::DictionaryDep(dictionary_name~) => {
      kind_obj.set("tag", Json::string("DictionaryDep"))
      kind_obj.set("dictionary_name", Json::string(dictionary_name))
    }
  }
  obj.set("dep", Json::object(kind_obj))
  Json::object(obj)
}

///|
fn encode_data_deps_sorted(deps : Array[@core.DataDepSpec]) -> Json {
  let encoded : Array[(String, Json)] = deps.map(fn(d) {
    let j = encode_data_dep_spec(d)
    (d.alias_name + "|" + canonical_json_stringify(j), j)
  })
  encoded.sort_by(fn(a, b) { a.0.compare(b.0) })
  Json::array(encoded.map(fn(p) { p.1 }))
}

///|
fn encode_event_dep_spec(dep : @core.EventDepSpec) -> Json {
  let obj : Map[String, Json] = Map([])
  obj.set("alias_name", Json::string(dep.alias_name))
  obj.set("record_name", Json::string(dep.record_name))
  obj.set(
    "mutation_type",
    Json::string(mutation_event_kind_str(dep.mutation_type)),
  )
  obj.set("keys", string_array_to_json(sorted_strings(dep.keys)))
  obj.set("phase", Json::string(computation_phase_str(dep.phase)))
  Json::object(obj)
}

///|
fn encode_event_deps_sorted(deps : Array[@core.EventDepSpec]) -> Json {
  let encoded : Array[(String, Json)] = deps.map(fn(d) {
    let j = encode_event_dep_spec(d)
    (d.alias_name + "|" + canonical_json_stringify(j), j)
  })
  encoded.sort_by(fn(a, b) { a.0.compare(b.0) })
  Json::array(encoded.map(fn(p) { p.1 }))
}

///|
fn encode_scoped_sequence_scope_item(
  item : @core.ScopedSequenceScopeItem,
) -> Json {
  let obj : Map[String, Json] = Map([])
  match item {
    @core.ScopedSequenceScopeItem::ScalarScope(name~, scalar_type~, path~) => {
      obj.set("tag", Json::string("ScalarScope"))
      obj.set("name", Json::string(name))
      obj.set("scalar_type", Json::string(scalar_type.as_str()))
      obj.set("path", Json::string(path))
    }
    @core.ScopedSequenceScopeItem::RefScope(name~, base_entity~, path~) => {
      obj.set("tag", Json::string("RefScope"))
      obj.set("name", Json::string(name))
      obj.set("base_entity", Json::string(base_entity))
      obj.set("path", Json::string(path))
    }
  }
  Json::object(obj)
}

///|
fn encode_scoped_sequence_initializer(
  init : @core.ScopedSequenceInitializer,
) -> Json {
  let obj : Map[String, Json] = Map([])
  obj.set("record_name", Json::string(init.record_name))
  obj.set("value_path", Json::string(init.value_path))
  let sp = init.scope_paths.copy()
  sp.sort_by(fn(a, b) { a.0.compare(b.0) })
  obj.set(
    "scope_paths",
    Json::array(
      sp.map(fn(p) { Json::array([Json::string(p.0), Json::string(p.1)]) }),
    ),
  )
  obj.set(
    "match_exp",
    match init.match_exp {
      Some(me) => encode_bool_exp(me)
      None => Json::null()
    },
  )
  Json::object(obj)
}

///|
fn encode_unique_constraint(c : @core.UniqueConstraint) -> Json {
  let obj : Map[String, Json] = Map([])
  obj.set("name", Json::string(c.name))
  obj.set("properties", string_array_to_json(c.properties))
  obj.set(
    "where_clause",
    match c.where_clause {
      Some(w) => encode_bool_exp(w)
      None => Json::null()
    },
  )
  obj.set("violation_code", opt_string_to_json(c.violation_code))
  Json::object(obj)
}

///|
fn encode_non_null_constraint(c : @core.NonNullConstraint) -> Json {
  let obj : Map[String, Json] = Map([])
  obj.set("name", Json::string(c.name))
  obj.set("property", Json::string(c.property))
  obj.set("violation_code", opt_string_to_json(c.violation_code))
  Json::object(obj)
}

///|
fn encode_entity_identity(id : @core.EntityIdentity) -> Json {
  let obj : Map[String, Json] = Map([])
  obj.set("name", Json::string(id.name))
  obj.set("properties", string_array_to_json(id.properties))
  Json::object(obj)
}

///|
fn encode_retention_ttl(ttl : @core.RetentionTtl) -> Json {
  let obj : Map[String, Json] = Map([])
  obj.set("timestamp_property", Json::string(ttl.timestamp_property))
  obj.set("max_age_ms", Json::number(ttl.max_age_ms.to_double()))
  Json::object(obj)
}

///|
fn encode_entity_retention(ret : @core.EntityRetention) -> Json {
  let obj : Map[String, Json] = Map([])
  match ret {
    @core.EntityRetention::Forever => obj.set("tag", Json::string("Forever"))
    @core.EntityRetention::Cap(partition_by~, retain_latest~, order_by~, ttl~) => {
      obj.set("tag", Json::string("Cap"))
      obj.set("partition_by", string_array_to_json(partition_by))
      obj.set("retain_latest", Json::number(retain_latest.to_double()))
      obj.set("order_by", string_array_to_json(order_by))
      obj.set(
        "ttl",
        match ttl {
          Some(t) => encode_retention_ttl(t)
          None => Json::null()
        },
      )
    }
    @core.EntityRetention::Ttl(partition_by~, ttl~) => {
      obj.set("tag", Json::string("Ttl"))
      obj.set("partition_by", string_array_to_json(partition_by))
      obj.set("ttl", encode_retention_ttl(ttl))
    }
  }
  Json::object(obj)
}

///|
fn encode_relation_layout(layout : @storage.RelationLayout) -> Json {
  let obj : Map[String, Json] = Map([])
  match layout {
    @storage.RelationLayout::InlineForeignKey(
      host_entity~,
      fk_property~,
      fk_column~,
      target_entity~,
    ) => {
      obj.set("tag", Json::string("InlineForeignKey"))
      obj.set("host_entity", Json::string(host_entity))
      obj.set("fk_property", Json::string(fk_property))
      obj.set("fk_column", Json::string(fk_column))
      obj.set("target_entity", Json::string(target_entity))
    }
    @storage.RelationLayout::JoinTable(
      table_name~,
      source_column~,
      target_column~,
    ) => {
      obj.set("tag", Json::string("JoinTable"))
      obj.set("table_name", Json::string(table_name))
      obj.set("source_column", Json::string(source_column))
      obj.set("target_column", Json::string(target_column))
    }
  }
  Json::object(obj)
}

///|
fn build_property_manifest(prop : @core.Property) -> PropertyManifest {
  let (
    kind_tag,
    scalar_type,
    custom_type_name,
    sqlite_type,
    postgres_type,
    custom_args,
  ) = match prop.kind {
    @core.PropertyKind::Scalar(st) =>
      ("Scalar", Some(st.as_str()), None, None, None, None)
    @core.PropertyKind::JsonObject =>
      ("JsonObject", None, None, None, None, None)
    @core.PropertyKind::Custom(desc) =>
      (
        "Custom",
        None,
        Some(desc.name),
        Some(desc.sqlite_type),
        Some(desc.postgres_type),
        desc.args,
      )
  }
  {
    name: prop.name,
    kind_tag,
    scalar_type,
    custom_type_name,
    sqlite_type,
    postgres_type,
    custom_args,
    collection: prop.collection,
    nullable: prop.nullable,
    default_value_json: prop.default_value.map(encode_default_value),
    computed_expr: prop.computed_expr,
    computed: prop.is_derived(),
  }
}

///|
fn build_sorted_property_manifests(
  props : Array[@core.Property],
) -> Array[PropertyManifest] {
  let out = props.map(build_property_manifest)
  out.sort_by(fn(a, b) { a.name.compare(b.name) })
  out
}

///|
fn build_computation_manifest(
  id : String,
  data_context : String,
  target_kind : String,
  target_record : String,
  target_property : String?,
  spec : @core.ComputationSpec,
  function_versions : Map[String, String],
  sequences_out : Array[ScopedSequenceManifest],
) -> ComputationManifest {
  let comp_type = @runtime.computation_spec_kind_key(spec)
  let is_event_based = spec.is_event_based()
  let is_async = spec.async_config() is Some(_)
  let fn_ver = function_versions.get(id)

  let data_deps_obj : Map[String, Json] = Map([])
  let event_deps_obj : Map[String, Json] = Map([])
  let args_obj : Map[String, Json] = Map([])
  let state_obj : Map[String, Json] = Map([])
  let fn_obj : Map[String, Json] = Map([])
  let spec_obj : Map[String, Json] = Map([])
  spec_obj.set("type", Json::string(comp_type))
  match fn_ver {
    Some(v) => fn_obj.set("version", Json::string(v))
    None => ()
  }

  let mut state_graph : StateGraphManifest? = None
  let mut scope_sig_opt : String? = None
  let mut alloc_sig_opt : String? = None

  match spec {
    @core.ComputationSpec::Count(s) => {
      data_deps_obj.set("record_name", Json::string(s.record_name))
      data_deps_obj.set("property_name", opt_string_to_json(s.property_name))
      data_deps_obj.set(
        "attribute_query",
        string_array_to_json(sorted_strings(s.attribute_query)),
      )
      args_obj.set(
        "match_exp",
        match s.match_exp {
          Some(m) => encode_bool_exp(m)
          None => Json::null()
        },
      )
      fn_obj.set("callback_name", opt_string_to_json(s.callback_name))
    }
    @core.ComputationSpec::Summation(s) => {
      data_deps_obj.set("record_name", Json::string(s.record_name))
      data_deps_obj.set("property_name", opt_string_to_json(s.property_name))
      data_deps_obj.set(
        "attribute_query",
        string_array_to_json(sorted_strings(s.attribute_query)),
      )
      args_obj.set("value_field", Json::string(s.value_field))
      args_obj.set(
        "match_exp",
        match s.match_exp {
          Some(m) => encode_bool_exp(m)
          None => Json::null()
        },
      )
      fn_obj.set("callback_name", opt_string_to_json(s.callback_name))
    }
    @core.ComputationSpec::WeightedSummation(s) => {
      data_deps_obj.set("record_name", Json::string(s.record_name))
      data_deps_obj.set("property_name", opt_string_to_json(s.property_name))
      data_deps_obj.set(
        "attribute_query",
        string_array_to_json(sorted_strings(s.attribute_query)),
      )
      args_obj.set("weight_field", Json::string(s.weight_field))
      args_obj.set("value_field", Json::string(s.value_field))
      args_obj.set(
        "match_exp",
        match s.match_exp {
          Some(m) => encode_bool_exp(m)
          None => Json::null()
        },
      )
      fn_obj.set("callback_name", opt_string_to_json(s.callback_name))
    }
    @core.ComputationSpec::Average(s) => {
      data_deps_obj.set("record_name", Json::string(s.record_name))
      data_deps_obj.set("property_name", opt_string_to_json(s.property_name))
      data_deps_obj.set(
        "attribute_query",
        string_array_to_json(sorted_strings(s.attribute_query)),
      )
      args_obj.set("value_field", Json::string(s.value_field))
      args_obj.set(
        "match_exp",
        match s.match_exp {
          Some(m) => encode_bool_exp(m)
          None => Json::null()
        },
      )
      fn_obj.set("callback_name", opt_string_to_json(s.callback_name))
    }
    @core.ComputationSpec::Every(s) => {
      data_deps_obj.set("record_name", Json::string(s.record_name))
      data_deps_obj.set("property_name", opt_string_to_json(s.property_name))
      data_deps_obj.set(
        "attribute_query",
        string_array_to_json(sorted_strings(s.attribute_query)),
      )
      args_obj.set("not_empty", Json::boolean(s.not_empty))
      args_obj.set(
        "match_exp",
        match s.match_exp {
          Some(m) => encode_bool_exp(m)
          None => Json::null()
        },
      )
      fn_obj.set("callback_name", opt_string_to_json(s.callback_name))
    }
    @core.ComputationSpec::Any(s) => {
      data_deps_obj.set("record_name", Json::string(s.record_name))
      data_deps_obj.set("property_name", opt_string_to_json(s.property_name))
      data_deps_obj.set(
        "attribute_query",
        string_array_to_json(sorted_strings(s.attribute_query)),
      )
      args_obj.set(
        "match_exp",
        match s.match_exp {
          Some(m) => encode_bool_exp(m)
          None => Json::null()
        },
      )
      fn_obj.set("callback_name", opt_string_to_json(s.callback_name))
    }
    @core.ComputationSpec::Transform(s) => {
      match s.track {
        @core.TransformTrack::DataTrack(record_name~, attribute_query~) => {
          data_deps_obj.set("track", Json::string("DataTrack"))
          data_deps_obj.set("record_name", Json::string(record_name))
          data_deps_obj.set(
            "attribute_query",
            string_array_to_json(sorted_strings(attribute_query)),
          )
        }
        @core.TransformTrack::EventTrack(event_deps~) => {
          event_deps_obj.set("track", Json::string("EventTrack"))
          event_deps_obj.set("event_deps", encode_event_deps_sorted(event_deps))
        }
      }
      fn_obj.set("callback_name", Json::string(s.callback_name))
      args_obj.set(
        "async_config",
        match s.async_config {
          Some(ac) => {
            let target = match target_kind {
              "global" => @runtime.ComputationTarget::Global(target_record)
              "entity" => @runtime.ComputationTarget::Entity(target_record)
              "relation" => @runtime.ComputationTarget::Relation(target_record)
              _ =>
                @runtime.ComputationTarget::Property(
                  entity=target_record,
                  property=target_property.unwrap_or(""),
                )
            }
            let ac_obj : Map[String, Json] = Map([])
            ac_obj.set("config", encode_async_config(ac))
            ac_obj.set(
              "task_table_name",
              Json::string(
                @async_computations.resolve_task_table_name(target, ac),
              ),
            )
            Json::object(ac_obj)
          }
          None => Json::null()
        },
      )
    }
    @core.ComputationSpec::StateMachine(s) => {
      let sorted_nodes = s.states.copy()
      sorted_nodes.sort_by(fn(a, b) { a.name.compare(b.name) })
      let node_names = sorted_nodes.map(fn(st) { st.name })
      let encoded_nodes = sorted_nodes.map(fn(st) {
        let nobj : Map[String, Json] = Map([])
        nobj.set("name", Json::string(st.name))
        nobj.set(
          "compute_value_name",
          opt_string_to_json(st.compute_value_name),
        )
        Json::object(nobj)
      })
      let encoded_transfers : Array[(String, Json)] = s.transfers.map(fn(tr) {
        let tobj : Map[String, Json] = Map([])
        tobj.set("current", Json::string(tr.current))
        tobj.set("next", Json::string(tr.next))
        tobj.set("trigger_record", Json::string(tr.trigger_record))
        tobj.set(
          "trigger_mutation",
          Json::string(mutation_event_kind_str(tr.trigger_mutation)),
        )
        tobj.set(
          "trigger_match",
          match tr.trigger_match {
            Some(tm) => encode_bool_exp(tm)
            None => Json::null()
          },
        )
        tobj.set(
          "trigger_keys",
          string_array_to_json(sorted_strings(tr.trigger_keys)),
        )
        tobj.set("target_id_path", Json::string(tr.target_id_path))
        tobj.set(
          "compute_target_name",
          opt_string_to_json(tr.compute_target_name),
        )
        let tj = Json::object(tobj)
        (canonical_json_stringify(tj), tj)
      })
      encoded_transfers.sort_by(fn(a, b) { a.0.compare(b.0) })
      let transfers_json = Json::array(encoded_transfers.map(fn(p) { p.1 }))

      state_obj.set("initial_state", Json::string(s.initial_state))
      state_obj.set("node_names", string_array_to_json(node_names))
      args_obj.set("initial_state", Json::string(s.initial_state))
      args_obj.set("states", Json::array(encoded_nodes))
      args_obj.set("transfers", transfers_json)
      event_deps_obj.set("transfers", transfers_json)

      let state_cbs : Array[Json] = []
      for st in sorted_nodes {
        match st.compute_value_name {
          Some(cv) => {
            let sc : Map[String, Json] = Map([])
            sc.set("state", Json::string(st.name))
            sc.set("compute_value_name", Json::string(cv))
            state_cbs.push(Json::object(sc))
          }
          None => ()
        }
      }
      let transfer_cbs : Array[(String, Json)] = []
      for tr in s.transfers {
        match tr.compute_target_name {
          Some(ct) => {
            let tc : Map[String, Json] = Map([])
            tc.set("current", Json::string(tr.current))
            tc.set("next", Json::string(tr.next))
            tc.set("trigger_record", Json::string(tr.trigger_record))
            tc.set(
              "trigger_mutation",
              Json::string(mutation_event_kind_str(tr.trigger_mutation)),
            )
            tc.set(
              "trigger_match",
              match tr.trigger_match {
                Some(tm) => encode_bool_exp(tm)
                None => Json::null()
              },
            )
            tc.set(
              "trigger_keys",
              string_array_to_json(sorted_strings(tr.trigger_keys)),
            )
            tc.set("target_id_path", Json::string(tr.target_id_path))
            tc.set("compute_target_name", Json::string(ct))
            let tcj = Json::object(tc)
            transfer_cbs.push((canonical_json_stringify(tcj), tcj))
          }
          None => ()
        }
      }
      transfer_cbs.sort_by(fn(a, b) { a.0.compare(b.0) })
      fn_obj.set("state_callbacks", Json::array(state_cbs))
      fn_obj.set(
        "transfer_callbacks",
        Json::array(transfer_cbs.map(fn(p) { p.1 })),
      )
      state_graph = Some({ node_names, initial_state_name: s.initial_state, })
    }
    @core.ComputationSpec::RealTime(s) => {
      data_deps_obj.set("data_deps", encode_data_deps_sorted(s.data_deps))
      data_deps_obj.set(
        "attribute_query",
        string_array_to_json(sorted_strings(s.attribute_query)),
      )
      fn_obj.set("callback_name", Json::string(s.callback_name))
      fn_obj.set(
        "next_recompute_name",
        opt_string_to_json(s.next_recompute_name),
      )
    }
    @core.ComputationSpec::ScopedSequence(s) => {
      let scope_json = Json::array(
        s.scope.map(encode_scoped_sequence_scope_item),
      )
      let match_exp_json = s.match_exp.map(encode_bool_exp)
      let init_json = s.initialize_from.map(encode_scoped_sequence_initializer)
      let scope_sig = sha256_canonical_json(scope_json)
      let alloc_obj : Map[String, Json] = Map([])
      alloc_obj.set("sequence_name", Json::string(s.name))
      alloc_obj.set("scope", scope_json)
      alloc_obj.set("match_exp", opt_json_to_json(match_exp_json))
      alloc_obj.set("initial_value", Json::number(s.initial_value.to_double()))
      alloc_obj.set("step", Json::number(s.step.to_double()))
      alloc_obj.set("allow_manual_value", Json::boolean(s.allow_manual_value))
      alloc_obj.set("initialize_from", opt_json_to_json(init_json))
      let alloc_sig = sha256_canonical_json(Json::object(alloc_obj))

      args_obj.set("allocation", Json::object(alloc_obj))
      state_obj.set("sequence_name", Json::string(s.name))
      state_obj.set("scope_signature", Json::string(scope_sig))
      scope_sig_opt = Some(scope_sig)
      alloc_sig_opt = Some(alloc_sig)

      sequences_out.push({
        id,
        data_context,
        sequence_name: s.name,
        host_record: target_record,
        target_property: target_property.unwrap_or(""),
        scope_json,
        scope_signature: scope_sig,
        match_exp_json,
        initial_value: s.initial_value,
        step: s.step,
        allow_manual_value: s.allow_manual_value,
        initialize_from_json: init_json,
        allocation_signature: alloc_sig,
      })
    }
    @core.ComputationSpec::RealDictionary(s) => {
      data_deps_obj.set("data_deps", encode_data_deps_sorted(s.data_deps))
      args_obj.set("dictionary_name", Json::string(s.dictionary_name))
      fn_obj.set("callback_name", Json::string(s.callback_name))
    }
    @core.ComputationSpec::Custom(s) => {
      data_deps_obj.set("data_deps", encode_data_deps_sorted(s.data_deps))
      data_deps_obj.set(
        "attribute_query",
        string_array_to_json(sorted_strings(s.attribute_query)),
      )
      event_deps_obj.set("event_deps", encode_event_deps_sorted(s.event_deps))
      args_obj.set("name", Json::string(s.name))
      args_obj.set("use_last_value", Json::boolean(s.use_last_value))
      args_obj.set(
        "async_config",
        match s.async_config {
          Some(ac) => {
            let target = match target_kind {
              "global" => @runtime.ComputationTarget::Global(target_record)
              "entity" => @runtime.ComputationTarget::Entity(target_record)
              "relation" => @runtime.ComputationTarget::Relation(target_record)
              _ =>
                @runtime.ComputationTarget::Property(
                  entity=target_record,
                  property=target_property.unwrap_or(""),
                )
            }
            let ac_obj : Map[String, Json] = Map([])
            ac_obj.set("config", encode_async_config(ac))
            ac_obj.set(
              "task_table_name",
              Json::string(
                @async_computations.resolve_task_table_name(target, ac),
              ),
            )
            Json::object(ac_obj)
          }
          None => Json::null()
        },
      )
      args_obj.set("config", opt_json_to_json(s.config))
      fn_obj.set("custom_name", Json::string(s.name))
    }
    @core.ComputationSpec::Min(s) => {
      data_deps_obj.set("record_name", Json::string(s.record_name))
      data_deps_obj.set("property_name", opt_string_to_json(s.property_name))
      data_deps_obj.set(
        "attribute_query",
        string_array_to_json(sorted_strings(s.attribute_query)),
      )
      args_obj.set("value_field", Json::string(s.value_field))
      args_obj.set(
        "match_exp",
        match s.match_exp {
          Some(m) => encode_bool_exp(m)
          None => Json::null()
        },
      )
      fn_obj.set("spec_version", opt_string_to_json(s.version))
    }
    @core.ComputationSpec::Max(s) => {
      data_deps_obj.set("record_name", Json::string(s.record_name))
      data_deps_obj.set("property_name", opt_string_to_json(s.property_name))
      data_deps_obj.set(
        "attribute_query",
        string_array_to_json(sorted_strings(s.attribute_query)),
      )
      args_obj.set("value_field", Json::string(s.value_field))
      args_obj.set(
        "match_exp",
        match s.match_exp {
          Some(m) => encode_bool_exp(m)
          None => Json::null()
        },
      )
      fn_obj.set("spec_version", opt_string_to_json(s.version))
    }
    @core.ComputationSpec::LatestBy(s) => {
      data_deps_obj.set("record_name", Json::string(s.record_name))
      data_deps_obj.set("property_name", opt_string_to_json(s.property_name))
      data_deps_obj.set(
        "attribute_query",
        string_array_to_json(sorted_strings(s.attribute_query)),
      )
      args_obj.set("order_field", Json::string(s.order_field))
      args_obj.set("value_field", Json::string(s.value_field))
      args_obj.set("tie_breaker_field", opt_string_to_json(s.tie_breaker_field))
      args_obj.set(
        "match_exp",
        match s.match_exp {
          Some(m) => encode_bool_exp(m)
          None => Json::null()
        },
      )
      fn_obj.set("spec_version", opt_string_to_json(s.version))
    }
    @core.ComputationSpec::Lookup(s) => {
      data_deps_obj.set("target_entity", Json::string(s.target_entity))
      data_deps_obj.set("target_key", Json::string(s.target_key))
      args_obj.set("pointer_property", Json::string(s.pointer_property))
      args_obj.set(
        "owned_properties",
        string_array_to_json(sorted_strings(s.owned_properties())),
      )
      fn_obj.set("spec_version", opt_string_to_json(s.version))
    }
    @core.ComputationSpec::KeyedProjection(s) => {
      let src_records = s.sources.map(fn(src) { src.record_name })
      data_deps_obj.set(
        "sources",
        string_array_to_json(sorted_strings(src_records)),
      )
      args_obj.set("key_properties", string_array_to_json(s.key_properties))
      fn_obj.set("callback_name", Json::string(s.callback_name))
      fn_obj.set("spec_version", opt_string_to_json(s.version))
    }
    @core.ComputationSpec::RecordStateMachine(s) => {
      state_obj.set("state_property", Json::string(s.state_property))
      state_obj.set("initial_state", Json::string(s.initial_state))
      state_obj.set(
        "owned_properties",
        string_array_to_json(sorted_strings(s.all_owned_properties())),
      )
      fn_obj.set("spec_version", opt_string_to_json(s.version))
    }
  }

  let output_obj : Map[String, Json] = Map([])
  output_obj.set("target_kind", Json::string(target_kind))
  output_obj.set("target_record", Json::string(target_record))
  output_obj.set("target_property", opt_string_to_json(target_property))
  output_obj.set("is_async", Json::boolean(is_async))

  spec_obj.set("data_deps", Json::object(data_deps_obj))
  spec_obj.set("event_deps", Json::object(event_deps_obj))
  spec_obj.set("args", Json::object(args_obj))
  spec_obj.set("state", Json::object(state_obj))
  spec_obj.set("function", Json::object(fn_obj))
  spec_obj.set("output", Json::object(output_obj))
  let spec_json = Json::object(spec_obj)

  let data_deps_signature = sha256_canonical_json(Json::object(data_deps_obj))
  let event_deps_signature = sha256_canonical_json(Json::object(event_deps_obj))
  let args_signature = sha256_canonical_json(Json::object(args_obj))
  let state_signature = sha256_canonical_json(Json::object(state_obj))
  let output_signature = sha256_canonical_json(Json::object(output_obj))
  let function_signature = sha256_canonical_json(Json::object(fn_obj))

  let combined_sig_obj : Map[String, Json] = Map([])
  combined_sig_obj.set("type", Json::string(comp_type))
  combined_sig_obj.set("is_event_based", Json::boolean(is_event_based))
  combined_sig_obj.set("is_async", Json::boolean(is_async))
  combined_sig_obj.set("data_deps_signature", Json::string(data_deps_signature))
  combined_sig_obj.set(
    "event_deps_signature",
    Json::string(event_deps_signature),
  )
  combined_sig_obj.set("args_signature", Json::string(args_signature))
  combined_sig_obj.set("state_signature", Json::string(state_signature))
  combined_sig_obj.set("output_signature", Json::string(output_signature))
  combined_sig_obj.set("function_signature", Json::string(function_signature))
  let signature = sha256_canonical_json(Json::object(combined_sig_obj))

  {
    id,
    data_context,
    target_kind,
    target_record,
    target_property,
    computation_type: comp_type,
    is_event_based,
    is_async,
    data_deps_signature,
    event_deps_signature,
    args_signature,
    state_signature,
    output_signature,
    function_signature,
    state_graph,
    scope_signature: scope_sig_opt,
    allocation_signature: alloc_sig_opt,
    signature,
    spec_json,
  }
}

///|
fn build_storage_manifest(
  schema : @core.Schema,
  table_map : @storage.EntityToTableMap,
) -> StorageManifest {
  // Build lookup of computed property flags per logical record
  let computed_prop_keys : Map[String, Bool] = Map([])
  for e in schema.entities {
    for p in e.declared_properties() {
      if p.is_derived() {
        computed_prop_keys.set(e.name + "." + p.name, true)
      }
    }
  }
  for r in schema.relations {
    for p in r.declared_properties() {
      if p.is_derived() {
        computed_prop_keys.set(r.name + "." + p.name, true)
      }
    }
  }

  let tables : Array[StorageTableManifest] = []
  let table_records_map : Map[String, Array[String]] = Map([])
  let add_table_rec = fn(tname : String, rname : String) -> Unit {
    match table_records_map.get(tname) {
      Some(arr) => if !arr.contains(rname) { arr.push(rname) }
      None => table_records_map.set(tname, [rname])
    }
  }
  table_map.entities.each(fn(ename, m) {
    if !m.is_synthetic_base {
      add_table_rec(m.table_name, ename)
    }
  })
  table_map.merged_entity_inputs.each(fn(inp_name, inp) {
    match table_map.get_entity(inp.physical_base_name) {
      Some(m) => add_table_rec(m.table_name, inp_name)
      None => ()
    }
  })
  table_map.relations.each(fn(rname, r) {
    match r.layout {
      @storage.RelationLayout::JoinTable(table_name~, ..) =>
        if !r.is_synthetic_base {
          add_table_rec(table_name, rname)
        }
      @storage.RelationLayout::InlineForeignKey(..) => ()
    }
  })
  table_map.merged_relation_inputs.each(fn(inp_name, inp) {
    match table_map.get_relation(inp.physical_base_name) {
      Some(r) =>
        match r.layout {
          @storage.RelationLayout::JoinTable(table_name~, ..) =>
            add_table_rec(table_name, inp_name)
          @storage.RelationLayout::InlineForeignKey(..) => ()
        }
      None => ()
    }
  })

  table_map.entities.each(fn(_ename, m) {
    let cols : Array[StorageColumnManifest] = m.columns.map(fn(c) {
      {
        property_name: c.property_name,
        column_name: c.column_name,
        sqlite_type: c.sqlite_type,
        postgres_type: c.postgres_type,
        logical_kind: column_logical_kind_str(c.logical_kind),
        nullable: c.nullable,
        is_primary_key: c.is_primary_key,
        is_foreign_key: c.is_foreign_key,
        references_table: c.references_table,
      }
    })
    cols.sort_by(fn(a, b) { a.column_name.compare(b.column_name) })
    let rec_names = sorted_strings(
      table_records_map.get(m.table_name).unwrap_or([m.entity_name]),
    )
    tables.push({
      table_name: m.table_name,
      kind: "entity",
      record_names: rec_names,
      has_discriminator: m.has_discriminator,
      columns: cols,
    })
  })
  table_map.relations.each(fn(_rname, r) {
    match r.layout {
      @storage.RelationLayout::JoinTable(table_name~, ..) => {
        let cols : Array[StorageColumnManifest] = r.columns.map(fn(c) {
          {
            property_name: c.property_name,
            column_name: c.column_name,
            sqlite_type: c.sqlite_type,
            postgres_type: c.postgres_type,
            logical_kind: column_logical_kind_str(c.logical_kind),
            nullable: c.nullable,
            is_primary_key: c.is_primary_key,
            is_foreign_key: c.is_foreign_key,
            references_table: c.references_table,
          }
        })
        cols.sort_by(fn(a, b) { a.column_name.compare(b.column_name) })
        let rec_names = sorted_strings(
          table_records_map.get(table_name).unwrap_or([r.relation_name]),
        )
        tables.push({
          table_name,
          kind: "join_table",
          record_names: rec_names,
          has_discriminator: r.has_discriminator,
          columns: cols,
        })
      }
      @storage.RelationLayout::InlineForeignKey(..) => ()
    }
  })
  tables.sort_by(fn(a, b) { a.table_name.compare(b.table_name) })

  let records : Array[StorageRecordManifest] = []
  let seen_rec_names : Map[String, Bool] = Map([])
  table_map.entities.each(fn(ename, m) {
    seen_rec_names.set(ename, true)
    let attrs : Array[StorageAttributeManifest] = m.columns.map(fn(c) {
      {
        name: c.property_name,
        table_name: m.table_name,
        column_name: c.column_name,
        sqlite_type: c.sqlite_type,
        postgres_type: c.postgres_type,
        logical_kind: column_logical_kind_str(c.logical_kind),
        nullable: c.nullable,
        computed: computed_prop_keys.contains(ename + "." + c.property_name),
        is_foreign_key: c.is_foreign_key,
        references_table: c.references_table,
      }
    })
    attrs.sort_by(fn(a, b) { a.name.compare(b.name) })
    records.push({
      record_name: ename,
      kind: "entity",
      table_name: Some(m.table_name),
      is_abstract: table_map.is_abstract_entity(ename),
      is_synthetic: m.is_synthetic_base,
      layout_kind: None,
      layout_signature: None,
      attributes: attrs,
    })
  })
  table_map.merged_entity_inputs.each(fn(inp_name, inp) {
    if !seen_rec_names.contains(inp_name) {
      seen_rec_names.set(inp_name, true)
      let base_m = table_map.get_entity(inp.physical_base_name)
      let attrs : Array[StorageAttributeManifest] = []
      match base_m {
        Some(m) =>
          for c in m.columns {
            if c.property_name == "id" ||
              c.property_name == @storage.merged_type_column_name ||
              inp.writable_properties.contains(c.property_name) {
              attrs.push({
                name: c.property_name,
                table_name: m.table_name,
                column_name: c.column_name,
                sqlite_type: c.sqlite_type,
                postgres_type: c.postgres_type,
                logical_kind: column_logical_kind_str(c.logical_kind),
                nullable: c.nullable,
                computed: computed_prop_keys.contains(
                  inp_name + "." + c.property_name,
                ),
                is_foreign_key: c.is_foreign_key,
                references_table: c.references_table,
              })
            }
          }
        None => ()
      }
      attrs.sort_by(fn(a, b) { a.name.compare(b.name) })
      records.push({
        record_name: inp_name,
        kind: "entity",
        table_name: base_m.map(fn(m) { m.table_name }),
        is_abstract: false,
        is_synthetic: false,
        layout_kind: None,
        layout_signature: None,
        attributes: attrs,
      })
    }
  })
  table_map.relations.each(fn(rname, r) {
    seen_rec_names.set(rname, true)
    let (tbl_opt, lkind, lsig, attrs) = match r.layout {
      @storage.RelationLayout::JoinTable(
        table_name~,
        source_column~,
        target_column~,
      ) => {
        let a : Array[StorageAttributeManifest] = r.columns.map(fn(c) {
          {
            name: c.property_name,
            table_name,
            column_name: c.column_name,
            sqlite_type: c.sqlite_type,
            postgres_type: c.postgres_type,
            logical_kind: column_logical_kind_str(c.logical_kind),
            nullable: c.nullable,
            computed: computed_prop_keys.contains(rname + "." + c.property_name),
            is_foreign_key: c.is_foreign_key,
            references_table: c.references_table,
          }
        })
        a.sort_by(fn(x, y) { x.name.compare(y.name) })
        (
          Some(table_name),
          Some("JoinTable"),
          Some(table_name + ":" + source_column + ":" + target_column),
          a,
        )
      }
      @storage.RelationLayout::InlineForeignKey(
        host_entity~,
        fk_property~,
        fk_column~,
        target_entity~,
      ) => {
        let host_table = match table_map.get_entity(host_entity) {
          Some(hm) => hm.table_name
          None => host_entity
        }
        let attrs_arr : Array[StorageAttributeManifest] = [
          {
            name: fk_property,
            table_name: host_table,
            column_name: fk_column,
            sqlite_type: "TEXT",
            postgres_type: "TEXT",
            logical_kind: "Text",
            nullable: true,
            computed: false,
            is_foreign_key: true,
            references_table: Some(target_entity),
          },
        ]
        (
          Some(host_table),
          Some("InlineForeignKey"),
          Some(host_table + "." + fk_column + "->" + target_entity),
          attrs_arr,
        )
      }
    }
    records.push({
      record_name: rname,
      kind: "relation",
      table_name: tbl_opt,
      is_abstract: table_map.is_abstract_relation(rname),
      is_synthetic: r.is_synthetic_base,
      layout_kind: lkind,
      layout_signature: lsig,
      attributes: attrs,
    })
  })
  table_map.views.each(fn(vname, v) {
    if !seen_rec_names.contains(vname) {
      seen_rec_names.set(vname, true)
      let vkind = if v.is_relation_view() {
        "relation_view"
      } else {
        "entity_view"
      }
      let base_tbl = if v.is_relation_view() {
        match table_map.get_relation(v.resolved_base_name) {
          Some(r) =>
            match r.layout {
              @storage.RelationLayout::JoinTable(table_name~, ..) =>
                Some(table_name)
              @storage.RelationLayout::InlineForeignKey(host_entity~, ..) =>
                table_map.get_entity(host_entity).map(fn(m) { m.table_name })
            }
          None => None
        }
      } else {
        table_map.get_entity(v.resolved_base_name).map(fn(m) { m.table_name })
      }
      records.push({
        record_name: vname,
        kind: vkind,
        table_name: base_tbl,
        is_abstract: table_map.is_abstract_entity(vname) ||
        table_map.is_abstract_relation(vname),
        is_synthetic: false,
        layout_kind: None,
        layout_signature: None,
        attributes: [],
      })
    }
  })
  records.sort_by(fn(a, b) { a.record_name.compare(b.record_name) })

  let managed_constraints : Array[ManagedConstraintManifest] = table_map
    .managed_constraints()
    .map(fn(mc) {
      {
        kind: mc.kind,
        object_type: mc.object_type,
        record_name: mc.record_name,
        table_name: mc.table_name,
        constraint_name: mc.constraint_name,
        physical_name: mc.physical_name,
        properties: mc.properties.copy(),
        columns: mc.columns.copy(),
        where_clause_json: mc.where_clause.map(encode_bool_exp),
        violation_code: mc.violation_code,
      }
    })
  managed_constraints.sort_by(fn(a, b) {
    let c1 = a.table_name.compare(b.table_name)
    if c1 != 0 {
      c1
    } else {
      a.physical_name.compare(b.physical_name)
    }
  })

  { tables, records, managed_constraints, }
}

///|
fn property_manifest_to_json(p : PropertyManifest) -> Json {
  let obj : Map[String, Json] = Map([])
  obj.set("name", Json::string(p.name))
  obj.set("kind_tag", Json::string(p.kind_tag))
  obj.set("scalar_type", opt_string_to_json(p.scalar_type))
  obj.set("custom_type_name", opt_string_to_json(p.custom_type_name))
  obj.set("sqlite_type", opt_string_to_json(p.sqlite_type))
  obj.set("postgres_type", opt_string_to_json(p.postgres_type))
  obj.set("custom_args", opt_json_to_json(p.custom_args))
  obj.set("collection", Json::boolean(p.collection))
  obj.set("nullable", Json::boolean(p.nullable))
  obj.set("default_value", opt_json_to_json(p.default_value_json))
  obj.set("computed_expr", opt_string_to_json(p.computed_expr))
  obj.set("computed", Json::boolean(p.computed))
  Json::object(obj)
}

///|
fn entity_manifest_to_json(e : EntityManifest) -> Json {
  let obj : Map[String, Json] = Map([])
  obj.set("name", Json::string(e.name))
  obj.set(
    "properties",
    Json::array(e.properties.map(property_manifest_to_json)),
  )
  obj.set("is_derived", Json::boolean(e.is_derived))
  obj.set("identity", opt_json_to_json(e.identity_json))
  obj.set("retention", opt_json_to_json(e.retention_json))
  obj.set("constraints", Json::array(e.constraints_json))
  obj.set("non_null_constraints", Json::array(e.non_null_constraints_json))
  obj.set("filtered", opt_json_to_json(e.filtered_json))
  obj.set("merged", opt_json_to_json(e.merged_json))
  Json::object(obj)
}

///|
fn relation_manifest_to_json(r : RelationManifest) -> Json {
  let obj : Map[String, Json] = Map([])
  obj.set("name", Json::string(r.name))
  obj.set("source", Json::string(r.source))
  obj.set("source_property", Json::string(r.source_property))
  obj.set("target", Json::string(r.target))
  obj.set("target_property", Json::string(r.target_property))
  obj.set("cardinality", Json::string(r.cardinality))
  obj.set("is_symmetric", Json::boolean(r.is_symmetric))
  obj.set("is_target_reliance", Json::boolean(r.is_target_reliance))
  obj.set("is_derived", Json::boolean(r.is_derived))
  obj.set("layout", opt_json_to_json(r.layout_json))
  obj.set(
    "properties",
    Json::array(r.properties.map(property_manifest_to_json)),
  )
  obj.set("constraints", Json::array(r.constraints_json))
  obj.set("filtered", opt_json_to_json(r.filtered_json))
  obj.set("merged", opt_json_to_json(r.merged_json))
  Json::object(obj)
}

///|
fn dictionary_manifest_to_json(d : DictionaryManifest) -> Json {
  let obj : Map[String, Json] = Map([])
  obj.set("name", Json::string(d.name))
  obj.set("scalar_type", Json::string(d.scalar_type))
  obj.set("collection", Json::boolean(d.collection))
  obj.set("default_value", opt_json_to_json(d.default_value_json))
  obj.set("computed", Json::boolean(d.computed))
  Json::object(obj)
}

///|
fn custom_type_manifest_to_json(ct : CustomPropertyTypeManifest) -> Json {
  let obj : Map[String, Json] = Map([])
  obj.set("name", Json::string(ct.name))
  obj.set("sqlite_type", Json::string(ct.sqlite_type))
  obj.set("postgres_type", Json::string(ct.postgres_type))
  obj.set("args", opt_json_to_json(ct.args))
  Json::object(obj)
}

///|
fn state_graph_manifest_to_json(sg : StateGraphManifest) -> Json {
  let obj : Map[String, Json] = Map([])
  obj.set("node_names", string_array_to_json(sg.node_names))
  obj.set("initial_state_name", Json::string(sg.initial_state_name))
  Json::object(obj)
}

///|
fn computation_manifest_to_json(c : ComputationManifest) -> Json {
  let obj : Map[String, Json] = Map([])
  obj.set("id", Json::string(c.id))
  obj.set("data_context", Json::string(c.data_context))
  obj.set("target_kind", Json::string(c.target_kind))
  obj.set("target_record", Json::string(c.target_record))
  obj.set("target_property", opt_string_to_json(c.target_property))
  obj.set("computation_type", Json::string(c.computation_type))
  obj.set("is_event_based", Json::boolean(c.is_event_based))
  obj.set("is_async", Json::boolean(c.is_async))
  obj.set("data_deps_signature", Json::string(c.data_deps_signature))
  obj.set("event_deps_signature", Json::string(c.event_deps_signature))
  obj.set("args_signature", Json::string(c.args_signature))
  obj.set("state_signature", Json::string(c.state_signature))
  obj.set("output_signature", Json::string(c.output_signature))
  obj.set("function_signature", Json::string(c.function_signature))
  obj.set(
    "state_graph",
    match c.state_graph {
      Some(sg) => state_graph_manifest_to_json(sg)
      None => Json::null()
    },
  )
  obj.set("scope_signature", opt_string_to_json(c.scope_signature))
  obj.set("allocation_signature", opt_string_to_json(c.allocation_signature))
  obj.set("signature", Json::string(c.signature))
  obj.set("spec", c.spec_json)
  Json::object(obj)
}

///|
fn sequence_manifest_to_json(s : ScopedSequenceManifest) -> Json {
  let obj : Map[String, Json] = Map([])
  obj.set("id", Json::string(s.id))
  obj.set("data_context", Json::string(s.data_context))
  obj.set("sequence_name", Json::string(s.sequence_name))
  obj.set("host_record", Json::string(s.host_record))
  obj.set("target_property", Json::string(s.target_property))
  obj.set("scope", s.scope_json)
  obj.set("scope_signature", Json::string(s.scope_signature))
  obj.set("match_exp", opt_json_to_json(s.match_exp_json))
  obj.set("initial_value", Json::number(s.initial_value.to_double()))
  obj.set("step", Json::number(s.step.to_double()))
  obj.set("allow_manual_value", Json::boolean(s.allow_manual_value))
  obj.set("initialize_from", opt_json_to_json(s.initialize_from_json))
  obj.set("allocation_signature", Json::string(s.allocation_signature))
  Json::object(obj)
}

///|
fn storage_column_to_json(c : StorageColumnManifest) -> Json {
  let obj : Map[String, Json] = Map([])
  obj.set("property_name", Json::string(c.property_name))
  obj.set("column_name", Json::string(c.column_name))
  obj.set("sqlite_type", Json::string(c.sqlite_type))
  obj.set("postgres_type", Json::string(c.postgres_type))
  obj.set("logical_kind", Json::string(c.logical_kind))
  obj.set("nullable", Json::boolean(c.nullable))
  obj.set("is_primary_key", Json::boolean(c.is_primary_key))
  obj.set("is_foreign_key", Json::boolean(c.is_foreign_key))
  obj.set("references_table", opt_string_to_json(c.references_table))
  Json::object(obj)
}

///|
fn storage_table_to_json(t : StorageTableManifest) -> Json {
  let obj : Map[String, Json] = Map([])
  obj.set("table_name", Json::string(t.table_name))
  obj.set("kind", Json::string(t.kind))
  obj.set("record_names", string_array_to_json(t.record_names))
  obj.set("has_discriminator", Json::boolean(t.has_discriminator))
  obj.set("columns", Json::array(t.columns.map(storage_column_to_json)))
  Json::object(obj)
}

///|
fn storage_attr_to_json(a : StorageAttributeManifest) -> Json {
  let obj : Map[String, Json] = Map([])
  obj.set("name", Json::string(a.name))
  obj.set("table_name", Json::string(a.table_name))
  obj.set("column_name", Json::string(a.column_name))
  obj.set("sqlite_type", Json::string(a.sqlite_type))
  obj.set("postgres_type", Json::string(a.postgres_type))
  obj.set("logical_kind", Json::string(a.logical_kind))
  obj.set("nullable", Json::boolean(a.nullable))
  obj.set("computed", Json::boolean(a.computed))
  obj.set("is_foreign_key", Json::boolean(a.is_foreign_key))
  obj.set("references_table", opt_string_to_json(a.references_table))
  Json::object(obj)
}

///|
fn storage_record_to_json(r : StorageRecordManifest) -> Json {
  let obj : Map[String, Json] = Map([])
  obj.set("record_name", Json::string(r.record_name))
  obj.set("kind", Json::string(r.kind))
  obj.set("table_name", opt_string_to_json(r.table_name))
  obj.set("is_abstract", Json::boolean(r.is_abstract))
  obj.set("is_synthetic", Json::boolean(r.is_synthetic))
  obj.set("layout_kind", opt_string_to_json(r.layout_kind))
  obj.set("layout_signature", opt_string_to_json(r.layout_signature))
  obj.set("attributes", Json::array(r.attributes.map(storage_attr_to_json)))
  Json::object(obj)
}

///|
fn managed_constraint_to_json(mc : ManagedConstraintManifest) -> Json {
  let obj : Map[String, Json] = Map([])
  obj.set("kind", Json::string(managed_constraint_kind_str(mc.kind)))
  obj.set(
    "object_type",
    Json::string(managed_constraint_object_type_str(mc.object_type)),
  )
  obj.set("record_name", Json::string(mc.record_name))
  obj.set("table_name", Json::string(mc.table_name))
  obj.set("constraint_name", Json::string(mc.constraint_name))
  obj.set("physical_name", Json::string(mc.physical_name))
  obj.set("properties", string_array_to_json(mc.properties))
  obj.set("columns", string_array_to_json(mc.columns))
  obj.set("where_clause", opt_json_to_json(mc.where_clause_json))
  obj.set("violation_code", opt_string_to_json(mc.violation_code))
  Json::object(obj)
}

///|
fn storage_manifest_to_json(s : StorageManifest) -> Json {
  let obj : Map[String, Json] = Map([])
  obj.set("tables", Json::array(s.tables.map(storage_table_to_json)))
  obj.set("records", Json::array(s.records.map(storage_record_to_json)))
  obj.set(
    "managed_constraints",
    Json::array(s.managed_constraints.map(managed_constraint_to_json)),
  )
  Json::object(obj)
}

///|
fn compatibility_to_json(c : MigrationCompatibility) -> Json {
  let obj : Map[String, Json] = Map([])
  obj.set("from_model_hash", Json::string(c.from_model_hash))
  obj.set("compatible", Json::boolean(c.compatible))
  obj.set("reasons", string_array_to_json(c.reasons))
  Json::object(obj)
}

///|
fn manifest_hash_payload_json(
  generator_version : String,
  entities : Array[EntityManifest],
  relations : Array[RelationManifest],
  dictionaries : Array[DictionaryManifest],
  custom_property_types : Array[CustomPropertyTypeManifest],
  computations : Array[ComputationManifest],
  sequences : Array[ScopedSequenceManifest],
  storage : StorageManifest,
) -> Json {
  let obj : Map[String, Json] = Map([])
  obj.set("generator_version", Json::string(generator_version))
  obj.set("entities", Json::array(entities.map(entity_manifest_to_json)))
  obj.set("relations", Json::array(relations.map(relation_manifest_to_json)))
  obj.set(
    "dictionaries",
    Json::array(dictionaries.map(dictionary_manifest_to_json)),
  )
  obj.set(
    "custom_property_types",
    Json::array(custom_property_types.map(custom_type_manifest_to_json)),
  )
  obj.set(
    "computations",
    Json::array(computations.map(computation_manifest_to_json)),
  )
  obj.set("sequences", Json::array(sequences.map(sequence_manifest_to_json)))
  obj.set("storage", storage_manifest_to_json(storage))
  Json::object(obj)
}

///|
/// Builds the canonical `MigrationManifest` and deterministic SHA-256 `model_hash`
/// directly from an immutable `@core.Schema` (and optional per-computation function version labels).
pub fn build_migration_manifest(
  schema : @core.Schema,
  function_versions~ : Map[String, String] = Map([]),
) -> MigrationManifest {
  let table_map = @storage.EntityToTableMap::from_schema(schema)

  let entities : Array[EntityManifest] = []
  for e in schema.entities {
    let constraints_sorted = e.constraints.copy()
    constraints_sorted.sort_by(fn(a, b) { a.name.compare(b.name) })
    let nn_sorted = e.non_null_constraints.copy()
    nn_sorted.sort_by(fn(a, b) { a.name.compare(b.name) })
    let filtered_json : Json? = match e.filtered {
      Some(f) => {
        let fobj : Map[String, Json] = Map([])
        fobj.set("base_entity", Json::string(f.base_entity))
        fobj.set("match_exp", encode_bool_exp(f.match_exp))
        Some(Json::object(fobj))
      }
      None => None
    }
    let merged_json : Json? = match e.merged {
      Some(m) => {
        let mobj : Map[String, Json] = Map([])
        mobj.set(
          "input_entities",
          string_array_to_json(sorted_strings(m.input_entities)),
        )
        mobj.set(
          "common_properties",
          Json::array(
            build_sorted_property_manifests(m.common_properties).map(
              property_manifest_to_json,
            ),
          ),
        )
        Some(Json::object(mobj))
      }
      None => None
    }
    entities.push({
      name: e.name,
      properties: build_sorted_property_manifests(e.declared_properties()),
      is_derived: e.is_derived(),
      identity_json: e.identity.map(encode_entity_identity),
      retention_json: e.retention.map(encode_entity_retention),
      constraints_json: constraints_sorted.map(encode_unique_constraint),
      non_null_constraints_json: nn_sorted.map(encode_non_null_constraint),
      filtered_json,
      merged_json,
    })
  }
  entities.sort_by(fn(a, b) { a.name.compare(b.name) })

  let relations : Array[RelationManifest] = []
  for r in schema.relations {
    let constraints_sorted = r.constraints.copy()
    constraints_sorted.sort_by(fn(a, b) { a.name.compare(b.name) })
    let layout_json : Json? = match table_map.get_relation(r.name) {
      Some(rm) => Some(encode_relation_layout(rm.layout))
      None => None
    }
    let filtered_json : Json? = match r.filtered {
      Some(f) => {
        let fobj : Map[String, Json] = Map([])
        fobj.set("base_relation", Json::string(f.base_relation))
        fobj.set("match_exp", encode_bool_exp(f.match_exp))
        Some(Json::object(fobj))
      }
      None => None
    }
    let merged_json : Json? = match r.merged {
      Some(m) => {
        let mobj : Map[String, Json] = Map([])
        mobj.set(
          "input_relations",
          string_array_to_json(sorted_strings(m.input_relations)),
        )
        mobj.set(
          "common_properties",
          Json::array(
            build_sorted_property_manifests(m.common_properties).map(
              property_manifest_to_json,
            ),
          ),
        )
        Some(Json::object(mobj))
      }
      None => None
    }
    relations.push({
      name: r.name,
      source: r.source,
      source_property: r.source_property,
      target: r.target,
      target_property: r.target_property,
      cardinality: r.cardinality.as_str(),
      is_symmetric: r.is_symmetric,
      is_target_reliance: r.is_target_reliance,
      is_derived: r.is_derived(),
      layout_json,
      properties: build_sorted_property_manifests(r.declared_properties()),
      constraints_json: constraints_sorted.map(encode_unique_constraint),
      filtered_json,
      merged_json,
    })
  }
  relations.sort_by(fn(a, b) { a.name.compare(b.name) })

  let dictionaries : Array[DictionaryManifest] = schema.dictionaries.map(fn(d) {
    {
      name: d.name,
      scalar_type: d.scalar_type.as_str(),
      collection: d.collection,
      default_value_json: d.default_value.map(encode_default_value),
      computed: d.computation is Some(_),
    }
  })
  dictionaries.sort_by(fn(a, b) { a.name.compare(b.name) })

  let custom_property_types : Array[CustomPropertyTypeManifest] = schema.custom_property_types.map(fn(
      ct,
    ) {
      {
        name: ct.name,
        sqlite_type: ct.sqlite_type,
        postgres_type: ct.postgres_type,
        args: ct.args,
      }
    },
  )
  custom_property_types.sort_by(fn(a, b) { a.name.compare(b.name) })

  let computations : Array[ComputationManifest] = []
  let sequences : Array[ScopedSequenceManifest] = []
  for e in schema.entities {
    match e.computation {
      Some(spec) =>
        computations.push(
          build_computation_manifest(
            "entity:" + e.name,
            "entity:" + e.name,
            "entity",
            e.name,
            None,
            spec,
            function_versions,
            sequences,
          ),
        )
      None => ()
    }
    for p in e.declared_properties() {
      match p.computation {
        Some(spec) =>
          computations.push(
            build_computation_manifest(
              e.name + "." + p.name,
              e.name + "." + p.name,
              "property",
              e.name,
              Some(p.name),
              spec,
              function_versions,
              sequences,
            ),
          )
        None => ()
      }
    }
  }
  for r in schema.relations {
    match r.computation {
      Some(spec) =>
        computations.push(
          build_computation_manifest(
            "relation:" + r.name,
            "relation:" + r.name,
            "relation",
            r.name,
            None,
            spec,
            function_versions,
            sequences,
          ),
        )
      None => ()
    }
    for p in r.declared_properties() {
      match p.computation {
        Some(spec) =>
          computations.push(
            build_computation_manifest(
              r.name + "." + p.name,
              r.name + "." + p.name,
              "property",
              r.name,
              Some(p.name),
              spec,
              function_versions,
              sequences,
            ),
          )
        None => ()
      }
    }
  }
  for d in schema.dictionaries {
    match d.computation {
      Some(spec) =>
        computations.push(
          build_computation_manifest(
            "global:" + d.name,
            "global:" + d.name,
            "global",
            d.name,
            None,
            spec,
            function_versions,
            sequences,
          ),
        )
      None => ()
    }
  }
  computations.sort_by(fn(a, b) { a.id.compare(b.id) })
  sequences.sort_by(fn(a, b) { a.data_context.compare(b.data_context) })

  let storage = build_storage_manifest(schema, table_map)
  let payload = manifest_hash_payload_json(
    migration_manifest_generator_version, entities, relations, dictionaries, custom_property_types,
    computations, sequences, storage,
  )
  let model_hash = sha256_canonical_json(payload)

  {
    generator_version: migration_manifest_generator_version,
    model_hash,
    compatible_from: None,
    compatibility: None,
    entities,
    relations,
    dictionaries,
    custom_property_types,
    computations,
    sequences,
    storage,
  }
}

///|
/// Serializes a `MigrationManifest` to a structured `Json` document.
pub fn MigrationManifest::to_json(self : MigrationManifest) -> Json {
  let obj : Map[String, Json] = Map([])
  obj.set("generator_version", Json::string(self.generator_version))
  obj.set("model_hash", Json::string(self.model_hash))
  match self.compatible_from {
    Some(cf) => obj.set("compatible_from", string_array_to_json(cf))
    None => ()
  }
  match self.compatibility {
    Some(comp) => obj.set("compatibility", compatibility_to_json(comp))
    None => ()
  }
  obj.set("entities", Json::array(self.entities.map(entity_manifest_to_json)))
  obj.set(
    "relations",
    Json::array(self.relations.map(relation_manifest_to_json)),
  )
  obj.set(
    "dictionaries",
    Json::array(self.dictionaries.map(dictionary_manifest_to_json)),
  )
  obj.set(
    "custom_property_types",
    Json::array(self.custom_property_types.map(custom_type_manifest_to_json)),
  )
  obj.set(
    "computations",
    Json::array(self.computations.map(computation_manifest_to_json)),
  )
  obj.set(
    "sequences",
    Json::array(self.sequences.map(sequence_manifest_to_json)),
  )
  obj.set("storage", storage_manifest_to_json(self.storage))
  Json::object(obj)
}

///|
/// Serializes a `MigrationManifest` to canonical key-sorted JSON text.
pub fn MigrationManifest::to_canonical_json_string(
  self : MigrationManifest,
) -> String {
  canonical_json_stringify(self.to_json())
}

// ============================================================================
// JSON Deserialization for MigrationManifest
// ============================================================================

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
    computed_expr: opt_str(m, "computed_expr", "PropertyManifest"),
    computed: req_bool(m, "computed", "PropertyManifest"),
  }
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
    violation_code: opt_str(m, "violation_code", "ManagedConstraintManifest"),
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
  { tables, records, managed_constraints: mcs, }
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
/// Parses a `MigrationManifest` from JSON and validates `generator_version == "1"`.
pub fn MigrationManifest::from_json(
  j : Json,
) -> MigrationManifest raise MigrationError {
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
    entities,
    relations,
    dictionaries,
    custom_property_types,
    computations,
    sequences,
    storage,
  }
}

///|
/// Parses a `MigrationManifest` from canonical JSON text and validates `generator_version`.
pub fn MigrationManifest::from_json_string(
  raw : String,
) -> MigrationManifest raise MigrationError {
  let parsed : Json = @json.parse(raw) catch {
    err =>
      raise MigrationError::ManifestCorrupted(
        message="Failed to parse _MigrationManifest_ JSON: " + err.to_string(),
      )
  }
  MigrationManifest::from_json(parsed)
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
  "CREATE TABLE IF NOT EXISTS " +
  dialect.quote_identifier(migration_manifest_table_name) +
  " (" +
  dialect.quote_identifier("key") +
  " TEXT PRIMARY KEY, " +
  dialect.quote_identifier("model_hash") +
  " TEXT NOT NULL, " +
  dialect.quote_identifier("generator_version") +
  " TEXT NOT NULL, " +
  dialect.quote_identifier("manifest_json") +
  " TEXT NOT NULL, " +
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
/// Persists `manifest` under key `"current"` in `_MigrationManifest_` (creating the table if absent).
pub async fn save_migration_manifest(
  driver : &@driver.DatabaseDriver,
  manifest : MigrationManifest,
  updated_at : Int64,
) -> Unit raise MigrationError {
  ensure_migration_manifest_table(driver)
  let sql = compile_manifest_upsert_sql(driver.dialect())
  let json_str = manifest.to_canonical_json_string()
  let _ = driver.execute(sql, [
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
/// Persists `manifest` under key `"current"` in `_MigrationManifest_` inside an active transaction.
async fn save_migration_manifest_in_tx(
  tx : &@driver.TransactionConn,
  manifest : MigrationManifest,
  updated_at : Int64,
) -> Unit raise MigrationError {
  ensure_migration_manifest_table_in_tx(tx)
  let sql = compile_manifest_upsert_sql(tx.dialect())
  let json_str = manifest.to_canonical_json_string()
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
  let manifest = MigrationManifest::from_json_string(raw_json)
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
