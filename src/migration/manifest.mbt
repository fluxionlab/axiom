///|
/// System table name storing the canonical `_MigrationManifest_` document independently
/// of user `_RealDictionary_` keys.
pub let migration_manifest_table_name : String = "_MigrationManifest_"

///|
/// Primary key of the active manifest row inside `_MigrationManifest_`.
let migration_manifest_current_key : String = "current"

///|
/// Authoritative manifest generator version enforced on load.
let migration_manifest_generator_version : String = "1"

///|
/// Read-compatibility classification attached to a manifest written by a migration.
#derive(Eq, Debug)
pub(all) struct MigrationCompatibility {
  from_model_hash : String
  compatible : Bool
  reasons : Array[String]
}

///|
/// StateMachine state-graph topology summary captured for state-graph diffing and mapping.
#derive(Eq, Debug)
pub(all) struct StateGraphManifest {
  node_names : Array[String]
  initial_state_name : String
}

///|
/// Canonical manifest entry for a declared `ScopedSequence` property computation.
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
/// Canonical manifest entry for any of the 18 sync/async `ComputationSpec` kinds.
#derive(Eq, Debug)
pub(all) struct ComputationManifest {
  id : String
  data_context : String
  target_kind : String
  target_record : String
  target_property : String?
  target_properties : Array[String]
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
  backfill_generator : String?
  computed : Bool
  sensitivity_json : Json?
  /// Whether its contents are kept outside the database (`ExternalBlobRef`)
  external_blob : Bool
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
  check_constraints_json : Array[Json]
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
  check_constraints_json : Array[Json]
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
  check_expr_json : Json?
  violation_code : String?
}

///|
/// Canonical managed secondary index descriptor (explicit, Pass 5 inferred, or KeyedProjection).
#derive(Eq, Debug)
pub(all) struct ManagedIndexManifest {
  record_name : String
  table_name : String
  index_name : String
  physical_name : String
  properties : Array[String]
  columns : Array[String]
  unique : Bool
  where_clause_json : Json?
  index_method_json : Json
  source_json : Json
  skip_if_unsupported : Bool
}

///|
/// Canonical manifest descriptor for an external `PolicyBinding` (module-name independent).
#derive(Eq, Debug)
pub(all) struct PolicyBindingManifest {
  interaction_name : String
  conditions_json : Json
  signature : String
}

///|
/// Canonical manifest descriptor for a declared transactional `OutboxSpec`.
#derive(Eq, Debug)
pub(all) struct OutboxManifest {
  name : String
  topic : String
  source_record : String
  spec_json : Json
  signature : String
}

///|
/// Canonical manifest descriptor for a declared persistent `ScheduledTriggerSpec`.
#derive(Eq, Debug)
pub(all) struct ScheduledTriggerManifest {
  name : String
  host_entity : String
  due_at_property : String
  fence_property : String?
  spec_json : Json
  signature : String
}

///|
/// Canonical manifest descriptor for a declared `ExternalProcessSpec` port.
#derive(Eq, Debug)
pub(all) struct ExternalProcessManifest {
  name : String
  host_entity : String
  state_property : String?
  attempt_fence_property : String
  outbox_topic : String
  spec_json : Json
  signature : String
}

///|
/// Compiled storage layout snapshot persisted inside `_MigrationManifest_`.
#derive(Eq, Debug)
pub(all) struct StorageManifest {
  tables : Array[StorageTableManifest]
  records : Array[StorageRecordManifest]
  managed_constraints : Array[ManagedConstraintManifest]
  managed_indexes : Array[ManagedIndexManifest]
}

///|
/// Non-default v2.1 interaction metadata entry persisted in `_MigrationManifest_`
/// when an interaction declares `InteractionVisibility::Internal` or `auto_erase_subject`.
/// Omitted completely from manifest JSON and `model_hash` when no interaction uses these
/// non-default attributes (guaranteeing zero hash drift for existing schemas).
#derive(Eq, Debug)
pub(all) struct InteractionManifest {
  name : String
  visibility : String?
  auto_erase_subject_json : Json?
  signature : String
}

///|
/// Complete canonical `_MigrationManifest_` document.
/// `compatible_from` and `compatibility` are migration-time annotations excluded from `model_hash`.
#derive(Eq, Debug)
pub(all) struct MigrationManifest {
  generator_version : String
  model_hash : String
  compatible_from : Array[String]?
  compatibility : MigrationCompatibility?
  /// The collation of the columns for text on PostgreSQL. `None`: written by a
  /// version that left it to the database. It is not in `model_hash`: a database
  /// that has the collation needs no migration to say so.
  text_collation : String?
  entities : Array[EntityManifest]
  relations : Array[RelationManifest]
  dictionaries : Array[DictionaryManifest]
  custom_property_types : Array[CustomPropertyTypeManifest]
  computations : Array[ComputationManifest]
  sequences : Array[ScopedSequenceManifest]
  policy_bindings : Array[PolicyBindingManifest]
  interactions : Array[InteractionManifest]
  outboxes : Array[OutboxManifest]
  scheduled_triggers : Array[ScheduledTriggerManifest]
  external_processes : Array[ExternalProcessManifest]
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
fn string_array_to_json(arr : ArrayView[String]) -> Json {
  Json::array(arr.map(Json::string))
}

///|
fn sorted_strings(arr : ArrayView[String]) -> Array[String] {
  let out = [..arr]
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
      obj.set("value", v.to_json())
    }
    @core.MatchOp::Ne(v) => {
      obj.set("tag", Json::string("Ne"))
      obj.set("value", v.to_json())
    }
    @core.MatchOp::Gt(v) => {
      obj.set("tag", Json::string("Gt"))
      obj.set("value", v.to_json())
    }
    @core.MatchOp::Gte(v) => {
      obj.set("tag", Json::string("Gte"))
      obj.set("value", v.to_json())
    }
    @core.MatchOp::Lt(v) => {
      obj.set("tag", Json::string("Lt"))
      obj.set("value", v.to_json())
    }
    @core.MatchOp::Lte(v) => {
      obj.set("tag", Json::string("Lte"))
      obj.set("value", v.to_json())
    }
    @core.MatchOp::In(vs) => {
      obj.set("tag", Json::string("In"))
      obj.set("values", Json::array([ for v in vs => v.to_json() ]))
    }
    @core.MatchOp::NotIn(vs) => {
      obj.set("tag", Json::string("NotIn"))
      obj.set("values", Json::array([ for v in vs => v.to_json() ]))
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
    @core.BoolExp::And(_, _) | @core.BoolExp::Or(_, _) => {
      let joined = JoinedJson::new(if exp is And(_, _) { "And" } else { "Or" })
      let levels = exp.fold_terms(term => joined.term(encode_bool_exp(term)), (
        left,
        right,
      ) => joined.join(left, right))
      return joined.to_json(levels)
    }
    @core.BoolExp::Not(inner) => {
      obj.set("tag", Json::string("Not"))
      obj.set("inner", encode_bool_exp(inner))
    }
    @core.BoolExp::FieldRef(lhs~, op~, rhs~) => {
      obj.set("tag", Json::string("FieldRef"))
      obj.set("lhs", Json::string(lhs))
      obj.set("op", Json::string(encode_scalar_compare_op(op)))
      obj.set("rhs", Json::string(rhs))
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
      obj.set("root_id", root_id.to_json())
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
    @core.BoolExp::Exists(target_entity~, join_pairs~, filter~) => {
      obj.set("tag", Json::string("Exists"))
      obj.set("target_entity", Json::string(target_entity))
      obj.set(
        "join_pairs",
        Json::array(
          [
            ..join_pairs.map(fn(p) {
              let pobj : Map[String, Json] = Map([])
              pobj.set("host_property", Json::string(p.host_property))
              pobj.set("source_property", Json::string(p.source_property))
              Json::object(pobj)
            }),
          ],
        ),
      )
      obj.set("filter", encode_bool_exp(filter))
    }
    @core.BoolExp::NotExists(target_entity~, join_pairs~, filter~) => {
      obj.set("tag", Json::string("NotExists"))
      obj.set("target_entity", Json::string(target_entity))
      obj.set(
        "join_pairs",
        Json::array(
          [
            ..join_pairs.map(fn(p) {
              let pobj : Map[String, Json] = Map([])
              pobj.set("host_property", Json::string(p.host_property))
              pobj.set("source_property", Json::string(p.source_property))
              Json::object(pobj)
            }),
          ],
        ),
      )
      obj.set("filter", encode_bool_exp(filter))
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
      obj.set("value", j.to_json())
    }
    @core.DefaultValueSpec::NowMs => obj.set("tag", Json::string("NowMs"))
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
fn encode_data_deps_sorted(deps : ArrayView[@core.DataDepSpec]) -> Json {
  let encoded : Array[(String, Json)] = deps.map(fn(d) {
    let j = encode_data_dep_spec(d)
    (d.alias_name + "|" + signed_text(j), j)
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
  if dep.interaction_names.length() > 0 {
    obj.set(
      "interaction_names",
      string_array_to_json(sorted_strings(dep.interaction_names)),
    )
  }
  Json::object(obj)
}

///|
fn encode_event_deps_sorted(deps : ArrayView[@core.EventDepSpec]) -> Json {
  let encoded : Array[(String, Json)] = deps.map(fn(d) {
    let j = encode_event_dep_spec(d)
    (d.alias_name + "|" + signed_text(j), j)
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
  let sp = [..init.scope_paths]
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
fn encode_scalar_binary_op(op : @core.ScalarBinaryOp) -> String {
  match op {
    @core.ScalarBinaryOp::Add => "Add"
    @core.ScalarBinaryOp::Sub => "Sub"
    @core.ScalarBinaryOp::Mul => "Mul"
    @core.ScalarBinaryOp::Div => "Div"
    @core.ScalarBinaryOp::Mod => "Mod"
  }
}

///|
fn encode_scalar_compare_op(op : @core.ScalarCompareOp) -> String {
  match op {
    @core.ScalarCompareOp::Eq => "Eq"
    @core.ScalarCompareOp::Ne => "Ne"
    @core.ScalarCompareOp::Gt => "Gt"
    @core.ScalarCompareOp::Gte => "Gte"
    @core.ScalarCompareOp::Lt => "Lt"
    @core.ScalarCompareOp::Lte => "Lte"
  }
}

///|
fn encode_scalar_expr(expr : @core.ScalarExpr) -> Json {
  let obj : Map[String, Json] = Map([])
  match expr {
    @core.ScalarExpr::Column(col) => {
      obj.set("tag", Json::string("Column"))
      obj.set("column", Json::string(col))
    }
    @core.ScalarExpr::IntLit(v) => {
      obj.set("tag", Json::string("IntLit"))
      obj.set("value", Json::string(v.to_string()))
    }
    @core.ScalarExpr::FloatLit(v) => {
      obj.set("tag", Json::string("FloatLit"))
      obj.set("value", Json::number(v))
    }
    @core.ScalarExpr::DecimalLit(d) => {
      obj.set("tag", Json::string("DecimalLit"))
      obj.set("value", Json::string(d.to_string()))
    }
    @core.ScalarExpr::StringLit(s) => {
      obj.set("tag", Json::string("StringLit"))
      obj.set("value", Json::string(s))
    }
    @core.ScalarExpr::BoolLit(b) => {
      obj.set("tag", Json::string("BoolLit"))
      obj.set("value", Json::boolean(b))
    }
    @core.ScalarExpr::NullLit => obj.set("tag", Json::string("NullLit"))
    @core.ScalarExpr::Neg(inner) => {
      obj.set("tag", Json::string("Neg"))
      obj.set("inner", encode_scalar_expr(inner))
    }
    @core.ScalarExpr::Abs(inner) => {
      obj.set("tag", Json::string("Abs"))
      obj.set("inner", encode_scalar_expr(inner))
    }
    @core.ScalarExpr::Binary(op~, lhs~, rhs~) => {
      obj.set("tag", Json::string("Binary"))
      obj.set("op", Json::string(encode_scalar_binary_op(op)))
      obj.set("lhs", encode_scalar_expr(lhs))
      obj.set("rhs", encode_scalar_expr(rhs))
    }
    @core.ScalarExpr::Coalesce(args) => {
      obj.set("tag", Json::string("Coalesce"))
      obj.set("args", Json::array([..args.map(encode_scalar_expr)]))
    }
    @core.ScalarExpr::Compare(op~, lhs~, rhs~) => {
      obj.set("tag", Json::string("Compare"))
      obj.set("op", Json::string(encode_scalar_compare_op(op)))
      obj.set("lhs", encode_scalar_expr(lhs))
      obj.set("rhs", encode_scalar_expr(rhs))
    }
    @core.ScalarExpr::And(_, _) | @core.ScalarExpr::Or(_, _) => {
      let joined = JoinedJson::new(if expr is And(_, _) { "And" } else { "Or" })
      let levels = expr.fold_terms(
        term => joined.term(encode_scalar_expr(term)),
        (left, right) => joined.join(left, right),
      )
      return joined.to_json(levels)
    }
    @core.ScalarExpr::Not(inner) => {
      obj.set("tag", Json::string("Not"))
      obj.set("inner", encode_scalar_expr(inner))
    }
    @core.ScalarExpr::IsNull(inner) => {
      obj.set("tag", Json::string("IsNull"))
      obj.set("inner", encode_scalar_expr(inner))
    }
    @core.ScalarExpr::IsNotNull(inner) => {
      obj.set("tag", Json::string("IsNotNull"))
      obj.set("inner", encode_scalar_expr(inner))
    }
    @core.ScalarExpr::If(cond~, then_expr~, else_expr~) => {
      obj.set("tag", Json::string("If"))
      obj.set("cond", encode_scalar_expr(cond))
      obj.set("then_expr", encode_scalar_expr(then_expr))
      obj.set("else_expr", encode_scalar_expr(else_expr))
    }
  }
  Json::object(obj)
}

///|
fn encode_check_constraint(c : @core.CheckConstraint) -> Json {
  let obj : Map[String, Json] = Map([])
  obj.set("name", Json::string(c.name))
  obj.set("expr", encode_scalar_expr(c.expr))
  obj.set("violation_code", opt_string_to_json(c.violation_code))
  Json::object(obj)
}

///|
fn encode_join_key(jk : @core.JoinKeySpec) -> Json {
  let obj : Map[String, Json] = Map([])
  match jk {
    @core.JoinKeySpec::RelationPath(relation_name~, direction~) => {
      obj.set("tag", Json::string("RelationPath"))
      obj.set("relation_name", Json::string(relation_name))
      obj.set(
        "direction",
        Json::string(
          match direction {
            @core.JoinDirection::FromSource => "FromSource"
            @core.JoinDirection::FromTarget => "FromTarget"
          },
        ),
      )
    }
    @core.JoinKeySpec::KeyEquiJoin(pairs~) => {
      obj.set("tag", Json::string("KeyEquiJoin"))
      let sorted_pairs = [..pairs]
      sorted_pairs.sort_by(fn(a, b) {
        let c1 = a.host_property.compare(b.host_property)
        if c1 != 0 {
          c1
        } else {
          a.source_property.compare(b.source_property)
        }
      })
      obj.set(
        "pairs",
        Json::array(
          sorted_pairs.map(fn(p) {
            let pobj : Map[String, Json] = Map([])
            pobj.set("host_property", Json::string(p.host_property))
            pobj.set("source_property", Json::string(p.source_property))
            Json::object(pobj)
          }),
        ),
      )
    }
  }
  Json::object(obj)
}

///|
fn encode_field_patch_expr(expr : @core.FieldPatchExpr) -> Json {
  let obj : Map[String, Json] = Map([])
  match expr {
    @core.FieldPatchExpr::Literal(j) => {
      obj.set("tag", Json::string("Literal"))
      obj.set("value", j.to_json())
    }
    @core.FieldPatchExpr::DecimalLiteral(d) => {
      obj.set("tag", Json::string("DecimalLiteral"))
      obj.set("value", Json::string(d.to_string()))
    }
    @core.FieldPatchExpr::Null => obj.set("tag", Json::string("Null"))
    @core.FieldPatchExpr::NowMs => obj.set("tag", Json::string("NowMs"))
    @core.FieldPatchExpr::OutcomePath(p) => {
      obj.set("tag", Json::string("OutcomePath"))
      obj.set("path", Json::string(p))
    }
    @core.FieldPatchExpr::HostField(f) => {
      obj.set("tag", Json::string("HostField"))
      obj.set("field", Json::string(f))
    }
    @core.FieldPatchExpr::EventPath(p) => {
      obj.set("tag", Json::string("EventPath"))
      obj.set("path", Json::string(p))
    }
    @core.FieldPatchExpr::IncrementInt(field~, delta~) => {
      obj.set("tag", Json::string("IncrementInt"))
      obj.set("field", Json::string(field))
      obj.set("delta", Json::string(delta.to_string()))
    }
    @core.FieldPatchExpr::AddInt(field~, delta_expr~) => {
      obj.set("tag", Json::string("AddInt"))
      obj.set("field", Json::string(field))
      obj.set("delta_expr", encode_field_patch_expr(delta_expr))
    }
    @core.FieldPatchExpr::SubInt(field~, delta_expr~) => {
      obj.set("tag", Json::string("SubInt"))
      obj.set("field", Json::string(field))
      obj.set("delta_expr", encode_field_patch_expr(delta_expr))
    }
    @core.FieldPatchExpr::AddDecimal(field~, delta_expr~) => {
      obj.set("tag", Json::string("AddDecimal"))
      obj.set("field", Json::string(field))
      obj.set("delta_expr", encode_field_patch_expr(delta_expr))
    }
    @core.FieldPatchExpr::SubDecimal(field~, delta_expr~) => {
      obj.set("tag", Json::string("SubDecimal"))
      obj.set("field", Json::string(field))
      obj.set("delta_expr", encode_field_patch_expr(delta_expr))
    }
    @core.FieldPatchExpr::If(cond~, then_expr~, else_expr~) => {
      obj.set("tag", Json::string("If"))
      obj.set("cond", encode_scalar_expr(cond))
      obj.set("then_expr", encode_field_patch_expr(then_expr))
      obj.set("else_expr", encode_field_patch_expr(else_expr))
    }
    @core.FieldPatchExpr::Scalar(se) => {
      obj.set("tag", Json::string("Scalar"))
      obj.set("expr", encode_scalar_expr(se))
    }
  }
  Json::object(obj)
}

///|
fn encode_field_patch_spec(spec : @core.FieldPatchSpec) -> Json {
  let obj : Map[String, Json] = Map([])
  obj.set("property", Json::string(spec.property))
  obj.set("expr", encode_field_patch_expr(spec.expr))
  Json::object(obj)
}

///|
fn encode_transfer_cas_guard(guard_spec : @core.TransferCasGuard) -> Json {
  let obj : Map[String, Json] = Map([])
  match guard_spec {
    @core.TransferCasGuard::Inherit => obj.set("tag", Json::string("Inherit"))
    @core.TransferCasGuard::HostSnapshot =>
      obj.set("tag", Json::string("HostSnapshot"))
    @core.TransferCasGuard::RequirePath(path) => {
      obj.set("tag", Json::string("RequirePath"))
      obj.set("path", Json::string(path))
    }
  }
  Json::object(obj)
}

///|
fn encode_field_patches_sorted(
  patches : ArrayView[@core.FieldPatchSpec],
) -> Json {
  let encoded : Array[(String, Json)] = patches.map(fn(p) {
    let j = encode_field_patch_spec(p)
    (p.property + "|" + signed_text(j), j)
  })
  encoded.sort_by(fn(a, b) { a.0.compare(b.0) })
  Json::array(encoded.map(fn(p) { p.1 }))
}

///|
fn encode_admission_snapshot(snap : @core.AdmissionSnapshot) -> Json {
  let obj : Map[String, Json] = Map([])
  obj.set("seal_before_conditions", Json::boolean(snap.seal_before_conditions))
  let locks : Array[(String, Json)] = [
    ..snap.locks.map(fn(lk) {
      let lobj : Map[String, Json] = Map([])
      match lk {
        @core.AdmissionLockMode::RecordLock(
          record_name~,
          id_path~,
          attribute_query~,
        ) => {
          lobj.set("tag", Json::string("RecordLock"))
          lobj.set("record_name", Json::string(record_name))
          lobj.set("id_path", Json::string(id_path))
          lobj.set(
            "attribute_query",
            string_array_to_json(sorted_strings(attribute_query)),
          )
        }
        @core.AdmissionLockMode::MatchLock(
          record_name~,
          match_exp~,
          attribute_query~,
        ) => {
          lobj.set("tag", Json::string("MatchLock"))
          lobj.set("record_name", Json::string(record_name))
          lobj.set("match_exp", encode_bool_exp(match_exp))
          lobj.set(
            "attribute_query",
            string_array_to_json(sorted_strings(attribute_query)),
          )
        }
        @core.AdmissionLockMode::HierarchyLock(
          record_name~,
          parent_key~,
          root_id_path~,
          direction~,
          include_self~,
          max_depth~,
          attribute_query~,
        ) => {
          lobj.set("tag", Json::string("HierarchyLock"))
          lobj.set("record_name", Json::string(record_name))
          lobj.set("parent_key", Json::string(parent_key))
          lobj.set("root_id_path", Json::string(root_id_path))
          lobj.set(
            "direction",
            Json::string(
              match direction {
                @core.HierarchyDirection::Descendants => "Descendants"
                @core.HierarchyDirection::Ancestors => "Ancestors"
              },
            ),
          )
          lobj.set("include_self", Json::boolean(include_self))
          lobj.set("max_depth", Json::number(max_depth.to_double()))
          lobj.set(
            "attribute_query",
            string_array_to_json(sorted_strings(attribute_query)),
          )
        }
        @core.AdmissionLockMode::RelatedRecordLock(
          child_record_name~,
          child_id_path~,
          foreign_key_field~,
          parent_record_name~,
          child_attribute_query~,
          parent_attribute_query~,
        ) => {
          lobj.set("tag", Json::string("RelatedRecordLock"))
          lobj.set("child_record_name", Json::string(child_record_name))
          lobj.set("child_id_path", Json::string(child_id_path))
          lobj.set("foreign_key_field", Json::string(foreign_key_field))
          lobj.set("parent_record_name", Json::string(parent_record_name))
          lobj.set(
            "child_attribute_query",
            string_array_to_json(sorted_strings(child_attribute_query)),
          )
          lobj.set(
            "parent_attribute_query",
            string_array_to_json(sorted_strings(parent_attribute_query)),
          )
        }
      }
      let lj = Json::object(lobj)
      (signed_text(lj), lj)
    }),
  ]
  locks.sort_by(fn(a, b) { a.0.compare(b.0) })
  obj.set("locks", Json::array(locks.map(fn(p) { p.1 })))
  Json::object(obj)
}

///|
fn encode_record_guard_spec(rg : @core.RecordGuardSpec) -> Json {
  let obj : Map[String, Json] = Map([])
  obj.set("record_name", Json::string(rg.record_name))
  obj.set("id_path", Json::string(rg.id_path))
  obj.set("not_found_code", opt_string_to_json(rg.not_found_code))
  obj.set("owner_field", opt_string_to_json(rg.owner_field))
  obj.set("forbidden_code", opt_string_to_json(rg.forbidden_code))
  Json::object(obj)
}

///|
fn encode_conditions(conds : @core.Conditions) -> Json {
  let obj : Map[String, Json] = Map([])
  match conds {
    @core.Conditions::Single(c) => {
      obj.set("tag", Json::string("Single"))
      obj.set("name", Json::string(c.name))
      obj.set(
        "predicate",
        match c.predicate {
          Some(p) => encode_bool_exp(p)
          None => Json::null()
        },
      )
      obj.set("handler_name", opt_string_to_json(c.handler_name))
      obj.set(
        "admission_snapshot",
        match c.admission_snapshot {
          Some(s) => encode_admission_snapshot(s)
          None => Json::null()
        },
      )
      match c.violation_code {
        Some(vc) => obj.set("violation_code", Json::string(vc))
        None => ()
      }
      match c.record_guard {
        Some(rg) => obj.set("record_guard", encode_record_guard_spec(rg))
        None => ()
      }
      match c.status_hint {
        Some(sh) => obj.set("status_hint", Json::number(sh.to_double()))
        None => ()
      }
    }
    @core.Conditions::And(_, _) | @core.Conditions::Or(_, _) => {
      let joined = JoinedJson::new(
        if conds is And(_, _) {
          "And"
        } else {
          "Or"
        },
      )
      let levels = conds.fold_terms(
        term => joined.term(encode_conditions(term)),
        (left, right) => joined.join(left, right),
      )
      return joined.to_json(levels)
    }
    @core.Conditions::Not(inner) => {
      obj.set("tag", Json::string("Not"))
      obj.set("inner", encode_conditions(inner))
    }
  }
  Json::object(obj)
}

///|
fn encode_index_method(im : @core.IndexMethod) -> Json {
  let obj : Map[String, Json] = Map([])
  match im {
    @core.IndexMethod::BTree => obj.set("tag", Json::string("BTree"))
    @core.IndexMethod::Gin => obj.set("tag", Json::string("Gin"))
    @core.IndexMethod::Hnsw(metric~, m~, ef_construction~) => {
      obj.set("tag", Json::string("Hnsw"))
      obj.set(
        "metric",
        Json::string(
          match metric {
            @core.VectorMetric::L2 => "L2"
            @core.VectorMetric::Cosine => "Cosine"
            @core.VectorMetric::InnerProduct => "InnerProduct"
          },
        ),
      )
      obj.set("m", Json::number(m.to_double()))
      obj.set("ef_construction", Json::number(ef_construction.to_double()))
    }
  }
  Json::object(obj)
}

///|
fn encode_managed_index_source(src : @storage.ManagedIndexSource) -> Json {
  let obj : Map[String, Json] = Map([])
  match src {
    @storage.ManagedIndexSource::Explicit =>
      obj.set("tag", Json::string("Explicit"))
    @storage.ManagedIndexSource::Inferred(reason~) => {
      obj.set("tag", Json::string("Inferred"))
      obj.set("reason", Json::string(reason))
    }
    @storage.ManagedIndexSource::KeyedProjection(binding_id~) => {
      obj.set("tag", Json::string("KeyedProjection"))
      obj.set("binding_id", Json::string(binding_id))
    }
  }
  Json::object(obj)
}

///|
fn encode_outbox_spec(ob : @core.OutboxSpec) -> Json {
  let obj : Map[String, Json] = Map([])
  obj.set("name", Json::string(ob.name))
  obj.set("topic", Json::string(ob.topic))
  obj.set("source_record", Json::string(ob.source_record))
  let muts = sorted_strings([..ob.mutation_types.map(mutation_event_kind_str)])
  obj.set("mutation_types", string_array_to_json(muts))
  obj.set(
    "interaction_names",
    string_array_to_json(sorted_strings(ob.interaction_names)),
  )
  obj.set(
    "match_exp",
    match ob.match_exp {
      Some(m) => encode_bool_exp(m)
      None => Json::null()
    },
  )
  obj.set(
    "payload_fields",
    string_array_to_json(sorted_strings(ob.payload_fields)),
  )
  obj.set("include_old_record", Json::boolean(ob.include_old_record))
  obj.set("max_retries", Json::number(ob.max_retries.to_double()))
  obj.set("retry_backoff_ms", Json::string(ob.retry_backoff_ms.to_string()))
  obj.set("lease_timeout_ms", Json::string(ob.lease_timeout_ms.to_string()))
  if ob.trigger_on_enter_match {
    obj.set("trigger_on_enter_match", Json::boolean(true))
  }
  Json::object(obj)
}

///|
fn encode_scheduled_trigger_spec(st : @core.ScheduledTriggerSpec) -> Json {
  let obj : Map[String, Json] = Map([])
  obj.set("name", Json::string(st.name))
  obj.set("host_entity", Json::string(st.host_entity))
  obj.set("due_at_property", Json::string(st.due_at_property))
  obj.set("fence_property", opt_string_to_json(st.fence_property))
  obj.set(
    "match_exp",
    match st.match_exp {
      Some(m) => encode_bool_exp(m)
      None => Json::null()
    },
  )
  obj.set("target_interaction", opt_string_to_json(st.target_interaction))
  obj.set("target_event_source", opt_string_to_json(st.target_event_source))
  obj.set("on_due_patches", encode_field_patches_sorted(st.on_due_patches))
  obj.set(
    "payload_fields",
    string_array_to_json(sorted_strings(st.payload_fields)),
  )
  Json::object(obj)
}

///|
fn encode_external_process_spec(ep : @core.ExternalProcessSpec) -> Json {
  let obj : Map[String, Json] = Map([])
  obj.set("name", Json::string(ep.name))
  obj.set("host_entity", Json::string(ep.host_entity))
  obj.set("state_property", opt_string_to_json(ep.state_property))
  obj.set("trigger_state", opt_string_to_json(ep.trigger_state))
  obj.set(
    "trigger_match",
    match ep.trigger_match {
      Some(m) => encode_bool_exp(m)
      None => Json::null()
    },
  )
  obj.set(
    "trigger_interaction_names",
    string_array_to_json(sorted_strings(ep.trigger_interaction_names)),
  )
  obj.set("attempt_fence_property", Json::string(ep.attempt_fence_property))
  obj.set("outbox_topic", Json::string(ep.outbox_topic))
  obj.set(
    "input_projection",
    string_array_to_json(sorted_strings(ep.input_projection)),
  )
  obj.set(
    "timeout_ms",
    match ep.timeout_ms {
      Some(t) => Json::string(t.to_string())
      None => Json::null()
    },
  )
  obj.set("on_started", encode_field_patches_sorted(ep.on_started))
  obj.set("on_completed", encode_field_patches_sorted(ep.on_completed))
  obj.set("on_failed", encode_field_patches_sorted(ep.on_failed))
  obj.set("on_cancelled", encode_field_patches_sorted(ep.on_cancelled))
  obj.set("on_expired", encode_field_patches_sorted(ep.on_expired))
  if ep.co_owned_properties.length() > 0 {
    let deduped : Array[String] = []
    for p in sorted_strings(ep.co_owned_properties) {
      if deduped.length() == 0 || deduped[deduped.length() - 1] != p {
        deduped.push(p)
      }
    }
    obj.set("co_owned_properties", string_array_to_json(deduped))
  }
  match ep.settle_host_match {
    Some(m) => obj.set("settle_host_match", encode_bool_exp(m))
    None => ()
  }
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
fn encode_field_sensitivity(s : @core.FieldSensitivity) -> Json? {
  match s {
    @core.FieldSensitivity::Public => None
    @core.FieldSensitivity::Secret =>
      Some(Json::object(Map([("kind", Json::string("Secret"))])))
    @core.FieldSensitivity::Pii(subject_kind~, subject_key_path~) =>
      Some(
        Json::object(
          Map([
            ("kind", Json::string("Pii")),
            ("subject_kind", Json::string(subject_kind)),
            ("subject_key_path", Json::string(subject_key_path)),
          ]),
        ),
      )
    @core.FieldSensitivity::SecretPii(subject_kind~, subject_key_path~) =>
      Some(
        Json::object(
          Map([
            ("kind", Json::string("SecretPii")),
            ("subject_kind", Json::string(subject_kind)),
            ("subject_key_path", Json::string(subject_key_path)),
          ]),
        ),
      )
  }
}

///|
fn build_property_manifest(
  prop : @core.Property,
  computed_override~ : Bool? = None,
) -> PropertyManifest {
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
        desc.args.map(args => args.to_json()),
      )
  }
  let computed = match computed_override {
    Some(b) => b
    None => prop.is_derived()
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
    backfill_generator: prop.backfill_generator,
    computed,
    sensitivity_json: encode_field_sensitivity(prop.sensitivity),
    external_blob: prop.storage_mode is ExternalBlobRef(_),
  }
}

///|
fn build_sorted_property_manifests(
  props : ArrayView[@core.Property],
) -> Array[PropertyManifest] {
  let out = props.map(fn(p) { build_property_manifest(p) })
  out.sort_by(fn(a, b) { a.name.compare(b.name) })
  out
}

///|
/// The columns that have an owner, by the names the declarations give, as `record.column`. A
/// manifest records these, and not that the same column has other names too
/// (`Schema::is_derived_field`): databases have manifests that were made so.
fn columns_owned_by_name(schema : @core.Schema) -> Map[String, Bool] {
  let out : Map[String, Bool] = Map([])
  for pair in schema.derived_fields() {
    out.set(pair.0 + "." + pair.1, true)
  }
  out
}

///|
fn build_sorted_record_property_manifests(
  owned : Map[String, Bool],
  record_name : String,
  props : ArrayView[@core.Property],
) -> Array[PropertyManifest] {
  let out = props.map(fn(p) {
    let is_comp = owned.contains(record_name + "." + p.name) || p.is_derived()
    build_property_manifest(p, computed_override=Some(is_comp))
  })
  out.sort_by(fn(a, b) { a.name.compare(b.name) })
  out
}

///|
fn computation_spec_version_opt(spec : @core.ComputationSpec) -> String? {
  match spec {
    @core.ComputationSpec::Min(s) => s.version
    @core.ComputationSpec::Max(s) => s.version
    @core.ComputationSpec::LatestBy(s) => s.version
    @core.ComputationSpec::Lookup(s) => s.version
    @core.ComputationSpec::KeyedProjection(s) => s.version
    @core.ComputationSpec::RecordStateMachine(s) => s.version
    _ => None
  }
}

///|
fn runtime_target_for_manifest_binding(
  target_kind : String,
  target_record : String,
  target_property : String?,
  target_properties : Array[String],
) -> @runtime.ComputationTarget {
  match target_kind {
    "global" => @runtime.ComputationTarget::Global(target_record)
    "entity" => @runtime.ComputationTarget::Entity(target_record)
    "relation" => @runtime.ComputationTarget::Relation(target_record)
    "properties" =>
      @runtime.ComputationTarget::Properties(
        record=target_record,
        properties=ReadOnlyArray::from_array(target_properties),
      )
    _ =>
      @runtime.ComputationTarget::Property(
        entity=target_record,
        property=target_property.unwrap_or(""),
      )
  }
}

///|
fn encode_async_config_with_task_table(
  ac : @core.AsyncConfig?,
  target_kind : String,
  target_record : String,
  target_property : String?,
  target_properties : Array[String],
) -> Json {
  match ac {
    Some(cfg) => {
      let target = runtime_target_for_manifest_binding(
        target_kind, target_record, target_property, target_properties,
      )
      let ac_obj : Map[String, Json] = Map([])
      ac_obj.set("config", encode_async_config(cfg))
      ac_obj.set(
        "task_table_name",
        Json::string(@async_computations.resolve_task_table_name(target, cfg)),
      )
      Json::object(ac_obj)
    }
    None => Json::null()
  }
}

///|
fn resolve_effective_join_key(
  binding_join_key : @core.JoinKeySpec?,
  spec_join_key : @core.JoinKeySpec?,
) -> @core.JoinKeySpec? {
  match binding_join_key {
    Some(_) => binding_join_key
    None => spec_join_key
  }
}

///|
fn build_computation_manifest(
  id : String,
  data_context : String,
  target_kind : String,
  target_record : String,
  target_property : String?,
  target_properties : Array[String],
  spec : @core.ComputationSpec,
  binding_join_key : @core.JoinKeySpec?,
  binding_version : String?,
  requires_serializable : Bool,
  function_versions : Map[String, String],
  sequences_out : Array[ScopedSequenceManifest],
  auto_create_host~ : Bool = false,
) -> ComputationManifest {
  let comp_type = @runtime.computation_spec_kind_key(spec)
  let is_event_based = spec.is_event_based()
  let is_async = spec.async_config() is Some(_)
  let effective_version : String? = match binding_version {
    Some(v) => Some(v)
    None =>
      match computation_spec_version_opt(spec) {
        Some(v) => Some(v)
        None => function_versions.get(id)
      }
  }

  let data_deps_obj : Map[String, Json] = Map([])
  let event_deps_obj : Map[String, Json] = Map([])
  let args_obj : Map[String, Json] = Map([])
  let state_obj : Map[String, Json] = Map([])
  let fn_obj : Map[String, Json] = Map([])
  let spec_obj : Map[String, Json] = Map([])
  spec_obj.set("type", Json::string(comp_type))
  match effective_version {
    Some(v) => fn_obj.set("version", Json::string(v))
    None => ()
  }
  if requires_serializable {
    args_obj.set("requires_serializable", Json::boolean(true))
  }
  if auto_create_host {
    args_obj.set("auto_create_host", Json::boolean(true))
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
      match binding_join_key {
        Some(jk) => data_deps_obj.set("join_key", encode_join_key(jk))
        None => ()
      }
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
      match binding_join_key {
        Some(jk) => data_deps_obj.set("join_key", encode_join_key(jk))
        None => ()
      }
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
      match binding_join_key {
        Some(jk) => data_deps_obj.set("join_key", encode_join_key(jk))
        None => ()
      }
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
      match binding_join_key {
        Some(jk) => data_deps_obj.set("join_key", encode_join_key(jk))
        None => ()
      }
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
      match binding_join_key {
        Some(jk) => data_deps_obj.set("join_key", encode_join_key(jk))
        None => ()
      }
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
      match binding_join_key {
        Some(jk) => data_deps_obj.set("join_key", encode_join_key(jk))
        None => ()
      }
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
        encode_async_config_with_task_table(
          s.async_config,
          target_kind,
          target_record,
          target_property,
          target_properties,
        ),
      )
    }
    @core.ComputationSpec::StateMachine(s) => {
      let sorted_nodes = [..s.states]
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
      let encoded_transfers : Array[(String, Json)] = [
        ..s.transfers.map(fn(tr) {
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
          (signed_text(tj), tj)
        }),
      ]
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
            transfer_cbs.push((signed_text(tcj), tcj))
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
        [..s.scope.map(encode_scoped_sequence_scope_item)],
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
        encode_async_config_with_task_table(
          s.async_config,
          target_kind,
          target_record,
          target_property,
          target_properties,
        ),
      )
      args_obj.set(
        "config",
        opt_json_to_json(s.config.map(config => config.to_json())),
      )
      fn_obj.set("custom_name", Json::string(s.name))
    }
    @core.ComputationSpec::Min(s) => {
      data_deps_obj.set("record_name", Json::string(s.record_name))
      data_deps_obj.set("property_name", opt_string_to_json(s.property_name))
      data_deps_obj.set(
        "attribute_query",
        string_array_to_json(sorted_strings(s.attribute_query)),
      )
      match resolve_effective_join_key(binding_join_key, s.join_key) {
        Some(jk) => data_deps_obj.set("join_key", encode_join_key(jk))
        None => ()
      }
      args_obj.set("value_field", Json::string(s.value_field))
      args_obj.set(
        "match_exp",
        match s.match_exp {
          Some(m) => encode_bool_exp(m)
          None => Json::null()
        },
      )
    }
    @core.ComputationSpec::Max(s) => {
      data_deps_obj.set("record_name", Json::string(s.record_name))
      data_deps_obj.set("property_name", opt_string_to_json(s.property_name))
      data_deps_obj.set(
        "attribute_query",
        string_array_to_json(sorted_strings(s.attribute_query)),
      )
      match resolve_effective_join_key(binding_join_key, s.join_key) {
        Some(jk) => data_deps_obj.set("join_key", encode_join_key(jk))
        None => ()
      }
      args_obj.set("value_field", Json::string(s.value_field))
      args_obj.set(
        "match_exp",
        match s.match_exp {
          Some(m) => encode_bool_exp(m)
          None => Json::null()
        },
      )
    }
    @core.ComputationSpec::LatestBy(s) => {
      data_deps_obj.set("record_name", Json::string(s.record_name))
      data_deps_obj.set("property_name", opt_string_to_json(s.property_name))
      data_deps_obj.set(
        "attribute_query",
        string_array_to_json(sorted_strings(s.attribute_query)),
      )
      match resolve_effective_join_key(binding_join_key, s.join_key) {
        Some(jk) => data_deps_obj.set("join_key", encode_join_key(jk))
        None => ()
      }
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
    }
    @core.ComputationSpec::Lookup(s) => {
      data_deps_obj.set("pointer_property", Json::string(s.pointer_property))
      data_deps_obj.set("target_entity", Json::string(s.target_entity))
      data_deps_obj.set("target_key", Json::string(s.target_key))
      match resolve_effective_join_key(binding_join_key, s.join_key) {
        Some(jk) => data_deps_obj.set("join_key", encode_join_key(jk))
        None => ()
      }
      let sorted_projs = [..s.projections]
      sorted_projs.sort_by(fn(a, b) { a.host_property.compare(b.host_property) })
      let encoded_projs = sorted_projs.map(fn(pr) {
        let pobj : Map[String, Json] = Map([])
        pobj.set("host_property", Json::string(pr.host_property))
        pobj.set("target_property", Json::string(pr.target_property))
        pobj.set(
          "default_value",
          opt_json_to_json(pr.default_value.map(value => value.to_json())),
        )
        Json::object(pobj)
      })
      args_obj.set("pointer_property", Json::string(s.pointer_property))
      args_obj.set("projections", Json::array(encoded_projs))
      args_obj.set(
        "owned_properties",
        string_array_to_json(sorted_strings(s.owned_properties())),
      )
    }
    @core.ComputationSpec::KeyedProjection(s) => {
      let encoded_sources : Array[(String, Json)] = [
        ..s.sources.map(fn(src) {
          let sobj : Map[String, Json] = Map([])
          sobj.set("alias_name", Json::string(src.alias_name))
          sobj.set("record_name", Json::string(src.record_name))
          sobj.set(
            "attribute_query",
            string_array_to_json(sorted_strings(src.attribute_query)),
          )
          sobj.set(
            "match_exp",
            match src.match_exp {
              Some(m) => encode_bool_exp(m)
              None => Json::null()
            },
          )
          let sj = Json::object(sobj)
          (src.alias_name + "|" + src.record_name + "|" + signed_text(sj), sj)
        }),
      ]
      encoded_sources.sort_by(fn(a, b) { a.0.compare(b.0) })
      data_deps_obj.set(
        "sources",
        Json::array(encoded_sources.map(fn(p) { p.1 })),
      )
      data_deps_obj.set("data_deps", encode_data_deps_sorted(s.data_deps))
      args_obj.set("key_properties", string_array_to_json(s.key_properties))
      args_obj.set(
        "async_config",
        encode_async_config_with_task_table(
          s.async_config,
          target_kind,
          target_record,
          target_property,
          target_properties,
        ),
      )
      fn_obj.set("callback_name", Json::string(s.callback_name))
    }
    @core.ComputationSpec::RecordStateMachine(s) => {
      let sorted_nodes = [..s.states]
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
      let encoded_transfers : Array[(String, Json)] = [
        ..s.transfers.map(fn(tr) {
          let tobj : Map[String, Json] = Map([])
          tobj.set("current", Json::string(tr.current))
          if tr.from_states.length() > 0 {
            tobj.set(
              "from_states",
              string_array_to_json(sorted_strings(tr.from_states)),
            )
          }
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
          match tr.host_match {
            Some(hm) => tobj.set("host_match", encode_bool_exp(hm))
            None => ()
          }
          tobj.set(
            "trigger_keys",
            string_array_to_json(sorted_strings(tr.trigger_keys)),
          )
          tobj.set("target_id_path", Json::string(tr.target_id_path))
          tobj.set(
            "compute_target_name",
            opt_string_to_json(tr.compute_target_name),
          )
          tobj.set(
            "compute_patch_name",
            opt_string_to_json(tr.compute_patch_name),
          )
          tobj.set("patch_fields", encode_field_patches_sorted(tr.patch_fields))
          if tr.version_guard != @core.TransferCasGuard::Inherit {
            tobj.set(
              "version_guard",
              encode_transfer_cas_guard(tr.version_guard),
            )
          }
          if tr.fence_guard != @core.TransferCasGuard::Inherit {
            tobj.set("fence_guard", encode_transfer_cas_guard(tr.fence_guard))
          }
          let tj = Json::object(tobj)
          (signed_text(tj), tj)
        }),
      ]
      encoded_transfers.sort_by(fn(a, b) { a.0.compare(b.0) })
      let transfers_json = Json::array(encoded_transfers.map(fn(p) { p.1 }))
      let owned = sorted_strings(s.all_owned_properties())
      let cas_str = match s.cas_conflict_policy {
        @core.CasConflictPolicy::FailWithConflict => "FailWithConflict"
        @core.CasConflictPolicy::IgnoreStale => "IgnoreStale"
      }

      state_obj.set("state_property", Json::string(s.state_property))
      state_obj.set("initial_state", Json::string(s.initial_state))
      state_obj.set("node_names", string_array_to_json(node_names))
      state_obj.set("owned_properties", string_array_to_json(owned))
      state_obj.set("version_property", opt_string_to_json(s.version_property))
      state_obj.set("fence_property", opt_string_to_json(s.fence_property))

      args_obj.set("state_property", Json::string(s.state_property))
      args_obj.set("initial_state", Json::string(s.initial_state))
      args_obj.set("owned_properties", string_array_to_json(owned))
      args_obj.set("states", Json::array(encoded_nodes))
      args_obj.set("transfers", transfers_json)
      args_obj.set("target_lookup_key", opt_string_to_json(s.target_lookup_key))
      args_obj.set("version_property", opt_string_to_json(s.version_property))
      args_obj.set(
        "expected_version_path",
        opt_string_to_json(s.expected_version_path),
      )
      args_obj.set("fence_property", opt_string_to_json(s.fence_property))
      args_obj.set(
        "expected_fence_path",
        opt_string_to_json(s.expected_fence_path),
      )
      args_obj.set("cas_conflict_policy", Json::string(cas_str))
      if s.allow_implicit_cas_paths {
        args_obj.set("allow_implicit_cas_paths", Json::boolean(true))
      }
      if s.initial_state_rules.length() > 0 {
        let rules_json = Json::array(
          [
            ..s.initial_state_rules.map(fn(rule) {
              let robj : Map[String, Json] = Map([])
              robj.set("match_exp", encode_bool_exp(rule.0))
              robj.set("state", Json::string(rule.1))
              Json::object(robj)
            }),
          ],
        )
        state_obj.set("initial_state_rules", rules_json)
        args_obj.set("initial_state_rules", rules_json)
      }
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
        if tr.compute_target_name is Some(_) || tr.compute_patch_name is Some(_) {
          let tc : Map[String, Json] = Map([])
          tc.set("current", Json::string(tr.current))
          if tr.from_states.length() > 0 {
            tc.set(
              "from_states",
              string_array_to_json(sorted_strings(tr.from_states)),
            )
          }
          tc.set("next", Json::string(tr.next))
          tc.set("trigger_record", Json::string(tr.trigger_record))
          match tr.host_match {
            Some(hm) => tc.set("host_match", encode_bool_exp(hm))
            None => ()
          }
          tc.set(
            "compute_target_name",
            opt_string_to_json(tr.compute_target_name),
          )
          tc.set(
            "compute_patch_name",
            opt_string_to_json(tr.compute_patch_name),
          )
          let tcj = Json::object(tc)
          transfer_cbs.push((signed_text(tcj), tcj))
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
  }

  let output_obj : Map[String, Json] = Map([])
  output_obj.set("target_kind", Json::string(target_kind))
  output_obj.set("target_record", Json::string(target_record))
  output_obj.set("target_property", opt_string_to_json(target_property))
  if target_properties.length() > 0 {
    output_obj.set("target_properties", string_array_to_json(target_properties))
  }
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
    target_properties,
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
  // Build lookup of computed property flags per logical record (both inline & external bindings)
  let computed_prop_keys = columns_owned_by_name(schema)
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
        check_expr_json: mc.check_expr.map(encode_scalar_expr),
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

  let managed_indexes : Array[ManagedIndexManifest] = table_map
    .managed_indexes()
    .map(fn(mi) {
      {
        record_name: mi.record_name,
        table_name: mi.table_name,
        index_name: mi.index_name,
        physical_name: mi.physical_name,
        properties: mi.properties.copy(),
        columns: mi.columns.copy(),
        unique: mi.unique,
        where_clause_json: mi.where_clause.map(encode_bool_exp),
        index_method_json: encode_index_method(mi.index_method),
        source_json: encode_managed_index_source(mi.source),
        skip_if_unsupported: mi.skip_if_unsupported,
      }
    })
  managed_indexes.sort_by(fn(a, b) {
    let c1 = a.table_name.compare(b.table_name)
    if c1 != 0 {
      c1
    } else {
      a.physical_name.compare(b.physical_name)
    }
  })

  { tables, records, managed_constraints, managed_indexes, }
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
  if p.backfill_generator is Some(generator) {
    obj.set("backfill_generator", Json::string(generator))
  }
  obj.set("computed", Json::boolean(p.computed))
  match p.sensitivity_json {
    Some(sj) => obj.set("sensitivity", sj)
    None => ()
  }
  if p.external_blob {
    obj.set("external_blob", Json::boolean(true))
  }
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
  obj.set("check_constraints", Json::array(e.check_constraints_json))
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
  obj.set("check_constraints", Json::array(r.check_constraints_json))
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
  obj.set("target_properties", string_array_to_json(c.target_properties))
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
  obj.set("check_expr", opt_json_to_json(mc.check_expr_json))
  obj.set("violation_code", opt_string_to_json(mc.violation_code))
  Json::object(obj)
}

///|
fn managed_index_to_json(mi : ManagedIndexManifest) -> Json {
  let obj : Map[String, Json] = Map([])
  obj.set("record_name", Json::string(mi.record_name))
  obj.set("table_name", Json::string(mi.table_name))
  obj.set("index_name", Json::string(mi.index_name))
  obj.set("physical_name", Json::string(mi.physical_name))
  obj.set("properties", string_array_to_json(mi.properties))
  obj.set("columns", string_array_to_json(mi.columns))
  obj.set("unique", Json::boolean(mi.unique))
  obj.set("where_clause", opt_json_to_json(mi.where_clause_json))
  obj.set("index_method", mi.index_method_json)
  obj.set("source", mi.source_json)
  if mi.skip_if_unsupported {
    obj.set("skip_if_unsupported", Json::boolean(true))
  }
  Json::object(obj)
}

///|
fn policy_binding_manifest_to_json(p : PolicyBindingManifest) -> Json {
  let obj : Map[String, Json] = Map([])
  obj.set("interaction_name", Json::string(p.interaction_name))
  obj.set("conditions", p.conditions_json)
  obj.set("signature", Json::string(p.signature))
  Json::object(obj)
}

///|
fn outbox_manifest_to_json(ob : OutboxManifest) -> Json {
  let obj : Map[String, Json] = Map([])
  obj.set("name", Json::string(ob.name))
  obj.set("topic", Json::string(ob.topic))
  obj.set("source_record", Json::string(ob.source_record))
  obj.set("spec", ob.spec_json)
  obj.set("signature", Json::string(ob.signature))
  Json::object(obj)
}

///|
fn scheduled_trigger_manifest_to_json(st : ScheduledTriggerManifest) -> Json {
  let obj : Map[String, Json] = Map([])
  obj.set("name", Json::string(st.name))
  obj.set("host_entity", Json::string(st.host_entity))
  obj.set("due_at_property", Json::string(st.due_at_property))
  obj.set("fence_property", opt_string_to_json(st.fence_property))
  obj.set("spec", st.spec_json)
  obj.set("signature", Json::string(st.signature))
  Json::object(obj)
}

///|
fn external_process_manifest_to_json(ep : ExternalProcessManifest) -> Json {
  let obj : Map[String, Json] = Map([])
  obj.set("name", Json::string(ep.name))
  obj.set("host_entity", Json::string(ep.host_entity))
  obj.set("state_property", opt_string_to_json(ep.state_property))
  obj.set("attempt_fence_property", Json::string(ep.attempt_fence_property))
  obj.set("outbox_topic", Json::string(ep.outbox_topic))
  obj.set("spec", ep.spec_json)
  obj.set("signature", Json::string(ep.signature))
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
  obj.set(
    "managed_indexes",
    Json::array(s.managed_indexes.map(managed_index_to_json)),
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
fn encode_auto_erase_subject_spec(spec : @core.AutoEraseSubjectSpec) -> Json {
  let obj : Map[String, Json] = Map([])
  obj.set("subject_kind", Json::string(spec.subject_kind))
  obj.set("subject_id_path", Json::string(spec.subject_id_path))
  let mode_obj : Map[String, Json] = Map([])
  match spec.mode {
    @core.AutoEraseMode::Erase => mode_obj.set("tag", Json::string("Erase"))
    @core.AutoEraseMode::Pseudonymize(tok) => {
      mode_obj.set("tag", Json::string("Pseudonymize"))
      mode_obj.set("token", Json::string(tok))
    }
  }
  obj.set("mode", Json::object(mode_obj))
  Json::object(obj)
}

///|
fn interaction_manifest_to_json(im : InteractionManifest) -> Json {
  let obj : Map[String, Json] = Map([])
  obj.set("name", Json::string(im.name))
  match im.visibility {
    Some(v) => obj.set("visibility", Json::string(v))
    None => ()
  }
  match im.auto_erase_subject_json {
    Some(ae) => obj.set("auto_erase_subject", ae)
    None => ()
  }
  obj.set("signature", Json::string(im.signature))
  Json::object(obj)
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
fn manifest_hash_payload_json(
  generator_version : String,
  entities : Array[EntityManifest],
  relations : Array[RelationManifest],
  dictionaries : Array[DictionaryManifest],
  custom_property_types : Array[CustomPropertyTypeManifest],
  computations : Array[ComputationManifest],
  sequences : Array[ScopedSequenceManifest],
  policy_bindings : Array[PolicyBindingManifest],
  interactions : Array[InteractionManifest],
  outboxes : Array[OutboxManifest],
  scheduled_triggers : Array[ScheduledTriggerManifest],
  external_processes : Array[ExternalProcessManifest],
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
  obj.set(
    "policy_bindings",
    Json::array(policy_bindings.map(policy_binding_manifest_to_json)),
  )
  if interactions.length() > 0 {
    obj.set(
      "interactions",
      Json::array(interactions.map(interaction_manifest_to_json)),
    )
  }
  obj.set("outboxes", Json::array(outboxes.map(outbox_manifest_to_json)))
  obj.set(
    "scheduled_triggers",
    Json::array(scheduled_triggers.map(scheduled_trigger_manifest_to_json)),
  )
  obj.set(
    "external_processes",
    Json::array(external_processes.map(external_process_manifest_to_json)),
  )
  obj.set("storage", storage_manifest_to_json(storage))
  Json::object(obj)
}

///|
/// Normalizes a `ComputationBinding` to its canonical `(id, data_context, target_kind,
/// target_record, target_property, target_properties)` tuple. The id is the one
/// the runtime resolves the computation under.
fn normalize_binding_target_identity(
  binding : @core.ComputationBinding,
) -> (String, String, String, String, String?, Array[String]) {
  let id = binding.computation_id()
  match binding.target {
    @core.BindingTarget::Global(name) =>
      (id, "global:" + name, "global", name, None, [])
    @core.BindingTarget::Entity(name) =>
      (id, "entity:" + name, "entity", name, None, [])
    @core.BindingTarget::Relation(name) =>
      (id, "relation:" + name, "relation", name, None, [])
    @core.BindingTarget::Property(record~, property~) =>
      (id, record + "." + property, "property", record, Some(property), [])
    @core.BindingTarget::Properties(record~, properties~) => {
      let sorted_props = sorted_strings(properties)
      let dc = "properties:" + record + ":" + sorted_props.join(",")
      (id, dc, "properties", record, None, sorted_props)
    }
  }
}

///|
/// Builds the canonical `MigrationManifest` and deterministic SHA-256 `model_hash`
/// directly from a `@core.Schema` (and optional per-computation function version labels).
pub fn build_migration_manifest(
  schema : @core.Schema,
  function_versions~ : Map[String, String] = Map([]),
) -> MigrationManifest {
  let table_map = @storage.EntityToTableMap::from_schema(schema)
  let owned = columns_owned_by_name(schema)

  let entities : Array[EntityManifest] = []
  for e in schema.entities {
    let constraints_sorted = [..e.constraints]
    constraints_sorted.sort_by(fn(a, b) { a.name.compare(b.name) })
    let nn_sorted = [..e.non_null_constraints]
    nn_sorted.sort_by(fn(a, b) { a.name.compare(b.name) })
    let chk_sorted = [..e.check_constraints]
    chk_sorted.sort_by(fn(a, b) { a.name.compare(b.name) })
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
      properties: build_sorted_record_property_manifests(
        owned,
        e.name,
        e.declared_properties(),
      ),
      is_derived: schema.is_derived_entity(e.name),
      identity_json: e.identity.map(encode_entity_identity),
      retention_json: e.retention.map(encode_entity_retention),
      constraints_json: constraints_sorted.map(encode_unique_constraint),
      non_null_constraints_json: nn_sorted.map(encode_non_null_constraint),
      check_constraints_json: chk_sorted.map(encode_check_constraint),
      filtered_json,
      merged_json,
    })
  }
  entities.sort_by(fn(a, b) { a.name.compare(b.name) })

  let relations : Array[RelationManifest] = []
  for r in schema.relations {
    let constraints_sorted = [..r.constraints]
    constraints_sorted.sort_by(fn(a, b) { a.name.compare(b.name) })
    let chk_sorted = [..r.check_constraints]
    chk_sorted.sort_by(fn(a, b) { a.name.compare(b.name) })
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
      is_derived: schema.is_derived_relation(r.name),
      layout_json,
      properties: build_sorted_record_property_manifests(
        owned,
        r.name,
        r.declared_properties(),
      ),
      constraints_json: constraints_sorted.map(encode_unique_constraint),
      check_constraints_json: chk_sorted.map(encode_check_constraint),
      filtered_json,
      merged_json,
    })
  }
  relations.sort_by(fn(a, b) { a.name.compare(b.name) })

  let derived_globals : Map[String, Bool] = Map([])
  for b in schema.resolved_bindings() {
    match b.target {
      @core.BindingTarget::Global(name) => derived_globals.set(name, true)
      _ => ()
    }
  }
  let dictionaries : Array[DictionaryManifest] = [
    ..schema.dictionaries.map(fn(d) {
      {
        name: d.name,
        scalar_type: d.scalar_type.as_str(),
        collection: d.collection,
        default_value_json: d.default_value.map(encode_default_value),
        computed: d.computation is Some(_) || derived_globals.contains(d.name),
      }
    }),
  ]
  dictionaries.sort_by(fn(a, b) { a.name.compare(b.name) })

  let custom_property_types : Array[CustomPropertyTypeManifest] = [
    ..schema.custom_property_types.map(fn(ct) {
      {
        name: ct.name,
        sqlite_type: ct.sqlite_type,
        postgres_type: ct.postgres_type,
        args: ct.args.map(args => args.to_json()),
      }
    }),
  ]
  custom_property_types.sort_by(fn(a, b) { a.name.compare(b.name) })

  // Build computations from `schema.resolved_bindings()` (authoritative desugared + external source)
  let computations : Array[ComputationManifest] = []
  let sequences : Array[ScopedSequenceManifest] = []
  for binding in schema.resolved_bindings() {
    let (id, dc, tkind, trec, tprop, tprops) = normalize_binding_target_identity(
      binding,
    )
    computations.push(
      build_computation_manifest(
        id,
        dc,
        tkind,
        trec,
        tprop,
        tprops,
        binding.spec,
        binding.join_key,
        binding.version,
        binding.requires_serializable,
        function_versions,
        sequences,
        auto_create_host=binding.auto_create_host,
      ),
    )
  }
  computations.sort_by(fn(a, b) { a.id.compare(b.id) })
  sequences.sort_by(fn(a, b) { a.data_context.compare(b.data_context) })

  // Policy bindings (module_name deliberately excluded for cross-module move stability)
  let policy_bindings : Array[PolicyBindingManifest] = [
    ..schema.policy_bindings.map(fn(pb) {
      let cond_json = encode_conditions(pb.conditions)
      let sig_obj : Map[String, Json] = Map([])
      sig_obj.set("interaction_name", Json::string(pb.interaction_name))
      sig_obj.set("conditions", cond_json)
      {
        interaction_name: pb.interaction_name,
        conditions_json: cond_json,
        signature: sha256_canonical_json(Json::object(sig_obj)),
      }
    }),
  ]
  policy_bindings.sort_by(fn(a, b) {
    let c1 = a.interaction_name.compare(b.interaction_name)
    if c1 != 0 {
      c1
    } else {
      a.signature.compare(b.signature)
    }
  })

  // Non-default interaction metadata (`visibility == Internal` or `auto_erase_subject != None`)
  let interactions : Array[InteractionManifest] = []
  for it in schema.interactions {
    let vis_opt : String? = match it.visibility {
      @core.InteractionVisibility::Internal => Some("Internal")
      @core.InteractionVisibility::Public
      | @core.InteractionVisibility::Protected => None
    }
    let ae_opt : Json? = match it.auto_erase_subject {
      Some(spec) => Some(encode_auto_erase_subject_spec(spec))
      None => None
    }
    if vis_opt is Some(_) || ae_opt is Some(_) {
      let sig_obj : Map[String, Json] = Map([])
      sig_obj.set("name", Json::string(it.name))
      match vis_opt {
        Some(v) => sig_obj.set("visibility", Json::string(v))
        None => ()
      }
      match ae_opt {
        Some(ae) => sig_obj.set("auto_erase_subject", ae)
        None => ()
      }
      interactions.push({
        name: it.name,
        visibility: vis_opt,
        auto_erase_subject_json: ae_opt,
        signature: sha256_canonical_json(Json::object(sig_obj)),
      })
    }
  }
  interactions.sort_by(fn(a, b) { a.name.compare(b.name) })

  // Outbox specs
  let outboxes : Array[OutboxManifest] = [
    ..schema.outboxes.map(fn(ob) {
      let sj = encode_outbox_spec(ob)
      {
        name: ob.name,
        topic: ob.topic,
        source_record: ob.source_record,
        spec_json: sj,
        signature: sha256_canonical_json(sj),
      }
    }),
  ]
  outboxes.sort_by(fn(a, b) { a.name.compare(b.name) })

  // Scheduled trigger specs
  let scheduled_triggers : Array[ScheduledTriggerManifest] = [
    ..schema.scheduled_triggers.map(fn(st) {
      let sj = encode_scheduled_trigger_spec(st)
      {
        name: st.name,
        host_entity: st.host_entity,
        due_at_property: st.due_at_property,
        fence_property: st.fence_property,
        spec_json: sj,
        signature: sha256_canonical_json(sj),
      }
    }),
  ]
  scheduled_triggers.sort_by(fn(a, b) { a.name.compare(b.name) })

  // External process specs
  let external_processes : Array[ExternalProcessManifest] = [
    ..schema.external_processes.map(fn(ep) {
      let sj = encode_external_process_spec(ep)
      {
        name: ep.name,
        host_entity: ep.host_entity,
        state_property: ep.state_property,
        attempt_fence_property: ep.attempt_fence_property,
        outbox_topic: ep.outbox_topic,
        spec_json: sj,
        signature: sha256_canonical_json(sj),
      }
    }),
  ]
  external_processes.sort_by(fn(a, b) { a.name.compare(b.name) })

  let storage = build_storage_manifest(schema, table_map)
  let payload = manifest_hash_payload_json(
    migration_manifest_generator_version, entities, relations, dictionaries, custom_property_types,
    computations, sequences, policy_bindings, interactions, outboxes, scheduled_triggers,
    external_processes, storage,
  )
  let model_hash = sha256_canonical_json(payload)

  {
    generator_version: migration_manifest_generator_version,
    model_hash,
    compatible_from: None,
    compatibility: None,
    text_collation: Some(@storage.text_collation),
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
/// Serializes a `MigrationManifest` to a structured `Json` document.
pub fn MigrationManifest::to_json(self : MigrationManifest) -> Json {
  let obj : Map[String, Json] = Map([])
  obj.set("generator_version", Json::string(self.generator_version))
  obj.set("model_hash", Json::string(self.model_hash))
  match self.compatible_from {
    Some(cf) => obj.set("compatible_from", string_array_to_json(cf))
    None => ()
  }
  if self.text_collation is Some(collation) {
    obj.set("text_collation", Json::string(collation))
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
  obj.set(
    "policy_bindings",
    Json::array(self.policy_bindings.map(policy_binding_manifest_to_json)),
  )
  if self.interactions.length() > 0 {
    obj.set(
      "interactions",
      Json::array(self.interactions.map(interaction_manifest_to_json)),
    )
  }
  obj.set("outboxes", Json::array(self.outboxes.map(outbox_manifest_to_json)))
  obj.set(
    "scheduled_triggers",
    Json::array(self.scheduled_triggers.map(scheduled_trigger_manifest_to_json)),
  )
  obj.set(
    "external_processes",
    Json::array(self.external_processes.map(external_process_manifest_to_json)),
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
pub fn MigrationManifest::from_json(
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
pub fn MigrationManifest::from_json_string(
  raw : String,
) -> MigrationManifest raise MigrationError {
  let parsed : Json = @text.parse_json_of_any_depth(raw) catch {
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
