///|
/// Declarative mounting target for an external or desugared `ComputationBinding`.
#derive(Eq, Debug)
pub(all) enum BindingTarget {
  Global(String)
  Entity(String)
  Relation(String)
  Property(record~ : String, property~ : String)
  Properties(record~ : String, properties~ : ReadOnlyArray[String])
}

///|
/// The canonical form of the column list of a `Properties` target: each column
/// once, in lexical order (`String::lexical_compare`). A `Properties` target
/// is a set of columns of one record, so a quantity that names the target (the
/// runtime target's `source_key`, the default name of an asynchronous
/// computation's task table, its `ByComputationGlobal` freshness key) is built
/// from this list and never from the list as it was written. Returns a new
/// array; `properties` is not changed.
pub fn canonical_target_properties(
  properties : ArrayView[String],
) -> Array[String] {
  let uniq : Array[String] = []
  let seen : Map[String, Bool] = Map([])
  for p in properties {
    if !seen.contains(p) {
      seen.set(p, true)
      uniq.push(p)
    }
  }
  uniq.sort_by(fn(a, b) { a.lexical_compare(b) })
  uniq
}

///|
/// The canonical key of this binding target. Targets are compared by this key,
/// and it is encoded here only: the runtime target's `source_key` is this
/// function. For any strings, two targets have one key exactly when they are
/// the same target: the same kind, the same record and property or name and,
/// for `Properties`, the same set of columns (`canonical_target_properties`).
/// A target made of identifiers, which is what `Schema::compile` accepts, is
/// written without any escape.
pub fn BindingTarget::canonical_key(self : BindingTarget) -> String {
  match self {
    Global(name) => "global:" + name
    Entity(name) => "entity:" + name
    Relation(name) => "relation:" + name
    Property(record~, property~) =>
      "property:" + target_key_part(record) + "." + target_key_part(property)
    Properties(record~, properties~) =>
      "properties:" +
      target_key_part(record) +
      ".[" +
      canonical_target_properties(properties).map(target_key_part).join(",") +
      "]"
  }
}

///|
/// The table that holds the tasks of the asynchronous computation of this target: the one
/// `config` names, otherwise one named after the target, in which the columns of `Properties`
/// are in their canonical order.
pub fn BindingTarget::async_task_table_name(
  self : BindingTarget,
  config : AsyncConfig,
) -> String {
  if config.task_record_name != "" {
    return config.task_record_name
  }
  match self {
    Property(record~, property~) => "_AsyncTask_\{record}_\{property}"
    Properties(record~, properties~) =>
      "_AsyncTask_\{record}_\{canonical_target_properties(properties).join("_")}"
    Global(name) => "_AsyncTask_\{name}"
    Entity(name) => "_AsyncTask_entity_\{name}"
    Relation(name) => "_AsyncTask_relation_\{name}"
  }
}

///|
/// `name` as one part of a canonical key made of several parts. The key
/// separates its parts with `.` and `,`, so inside a part these are written
/// `\.` and `\,`, and the escape character itself `\\`. The empty name is
/// written `\e`: a part is never empty, which keeps a list of one empty column
/// apart from the empty list. An identifier is returned unchanged.
fn target_key_part(name : String) -> String {
  if name.is_empty() {
    return "\\e"
  }
  name
  .replace_all(old="\\", new="\\\\")
  .replace_all(old=".", new="\\.")
  .replace_all(old=",", new="\\,")
}

///|
/// Declarative external (or inline-desugared) computation binding in Open Schema.
#derive(Eq, Debug)
pub(all) struct ComputationBinding {
  id : String
  target : BindingTarget
  spec : ComputationSpec
  join_key : JoinKeySpec?
  version : String?
  requires_serializable : Bool
  module_name : String?
  auto_create_host : Bool
}

///|
pub fn ComputationBinding::new(
  target~ : BindingTarget,
  spec~ : ComputationSpec,
  id~ : String? = None,
  join_key~ : JoinKeySpec? = None,
  version~ : String? = None,
  requires_serializable~ : Bool = false,
  module_name~ : String? = None,
  auto_create_host~ : Bool = false,
) -> ComputationBinding {
  let resolved_id = match id {
    Some(explicit_id) => explicit_id
    None => target.canonical_key()
  }
  {
    id: resolved_id,
    target,
    spec,
    join_key,
    version,
    requires_serializable,
    module_name,
    auto_create_host,
  }
}

///|
/// The id the computation of this binding goes by: its state, its timers, its
/// handle and its entry in the migration manifest are found under it. It is
/// `id`, unless that is the canonical key of the target, as it is when no id was
/// given; then it is the default name of the target. The two differ on one
/// column, whose default name is `Record.column`.
///
/// `Schema::compile` accepts no two bindings that give the same one. This is
/// the only place it is derived.
pub fn ComputationBinding::computation_id(self : ComputationBinding) -> String {
  match self.target {
    Property(record~, property~) if self.id == self.target.canonical_key() =>
      record + "." + property
    _ => self.id
  }
}

///|
/// Declarative external admission policy binding attached to an `Interaction`.
/// Multiple `PolicyBinding`s on the same interaction compose monotonically via logical `AND`.
#derive(Eq, Debug)
pub(all) struct PolicyBinding {
  interaction_name : String
  conditions : Conditions
  module_name : String?
}

///|
pub fn PolicyBinding::new(
  interaction_name~ : String,
  conditions~ : Conditions,
  module_name~ : String? = None,
) -> PolicyBinding {
  { interaction_name, conditions, module_name, }
}

///|
/// Composable Open Schema module unit separating pure vocabulary from external rule bindings.
#derive(Eq, Debug)
pub(all) struct SchemaModule {
  name : String
  entities : ReadOnlyArray[Entity]
  relations : ReadOnlyArray[Relation]
  dictionaries : ReadOnlyArray[RealDictionary]
  event_sources : ReadOnlyArray[EventSource]
  interactions : ReadOnlyArray[Interaction]
  side_effects : ReadOnlyArray[RecordMutationSideEffect]
  custom_property_types : ReadOnlyArray[CustomPropertyTypeDesc]
  computation_bindings : ReadOnlyArray[ComputationBinding]
  policy_bindings : ReadOnlyArray[PolicyBinding]
  outboxes : ReadOnlyArray[OutboxSpec]
  scheduled_triggers : ReadOnlyArray[ScheduledTriggerSpec]
  external_processes : ReadOnlyArray[ExternalProcessSpec]
}

///|
pub fn SchemaModule::new(
  name : String,
  entities~ : ArrayView[Entity] = [],
  relations~ : ArrayView[Relation] = [],
  dictionaries~ : ArrayView[RealDictionary] = [],
  event_sources~ : ArrayView[EventSource] = [],
  interactions~ : ArrayView[Interaction] = [],
  side_effects~ : ArrayView[RecordMutationSideEffect] = [],
  custom_property_types~ : ArrayView[CustomPropertyTypeDesc] = [],
  computation_bindings~ : ArrayView[ComputationBinding] = [],
  policy_bindings~ : ArrayView[PolicyBinding] = [],
  outboxes~ : ArrayView[OutboxSpec] = [],
  scheduled_triggers~ : ArrayView[ScheduledTriggerSpec] = [],
  external_processes~ : ArrayView[ExternalProcessSpec] = [],
) -> SchemaModule {
  {
    name,
    entities: ReadOnlyArray::from_array(entities),
    relations: ReadOnlyArray::from_array(relations),
    dictionaries: ReadOnlyArray::from_array(dictionaries),
    event_sources: ReadOnlyArray::from_array(event_sources),
    interactions: ReadOnlyArray::from_array(interactions),
    side_effects: ReadOnlyArray::from_array(side_effects),
    custom_property_types: ReadOnlyArray::from_array(custom_property_types),
    computation_bindings: ReadOnlyArray::from_array(computation_bindings),
    policy_bindings: ReadOnlyArray::from_array(policy_bindings),
    outboxes: ReadOnlyArray::from_array(outboxes),
    scheduled_triggers: ReadOnlyArray::from_array(scheduled_triggers),
    external_processes: ReadOnlyArray::from_array(external_processes),
  }
}

///|
/// Compilation options controlling Open Schema policy, dependency-graph, CAS, and compliance enforcement.
#derive(Eq, Debug)
pub(all) struct CompileOptions {
  enforce_fail_closed_policies : Bool
  enforce_acyclic_dependencies : Bool
  enforce_pii_subject_entities : Bool
  enforce_explicit_rsm_cas_paths : Bool
}

///|
/// Constructs `CompileOptions` with backward-compatible defaults.
pub fn CompileOptions::new(
  enforce_fail_closed_policies~ : Bool = true,
  enforce_acyclic_dependencies~ : Bool = true,
  enforce_pii_subject_entities~ : Bool = false,
  enforce_explicit_rsm_cas_paths~ : Bool = false,
) -> CompileOptions {
  {
    enforce_fail_closed_policies,
    enforce_acyclic_dependencies,
    enforce_pii_subject_entities,
    enforce_explicit_rsm_cas_paths,
  }
}

///|
/// Default Open Schema compile options (`enforce_fail_closed_policies = true`,
/// `enforce_acyclic_dependencies = true`, `enforce_pii_subject_entities = false`,
/// `enforce_explicit_rsm_cas_paths = false`).
pub fn CompileOptions::default() -> CompileOptions {
  CompileOptions::new()
}

///|
/// Strict Open Schema compile options enabling all compile-time safety checks.
pub fn CompileOptions::strict() -> CompileOptions {
  {
    enforce_fail_closed_policies: true,
    enforce_acyclic_dependencies: true,
    enforce_pii_subject_entities: true,
    enforce_explicit_rsm_cas_paths: true,
  }
}

///|
/// Legacy compatibility options used by `Schema::new` (all strict guards disabled).
pub fn CompileOptions::legacy_compat() -> CompileOptions {
  {
    enforce_fail_closed_policies: false,
    enforce_acyclic_dependencies: false,
    enforce_pii_subject_entities: false,
    enforce_explicit_rsm_cas_paths: false,
  }
}
