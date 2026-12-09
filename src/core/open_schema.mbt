///|
/// Declarative mounting target for an external or desugared `ComputationBinding`.
#derive(Eq, Debug)
pub(all) enum BindingTarget {
  Global(String)
  Entity(String)
  Relation(String)
  Property(record~ : String, property~ : String)
  Properties(record~ : String, properties~ : Array[String])
}

///|
/// Returns a deterministic canonical identifier for this binding target.
pub fn BindingTarget::canonical_key(self : BindingTarget) -> String {
  match self {
    Global(name) => "global:" + name
    Entity(name) => "entity:" + name
    Relation(name) => "relation:" + name
    Property(record~, property~) => "property:" + record + "." + property
    Properties(record~, properties~) => {
      let sorted = properties.copy()
      sorted.sort_by(fn(a, b) { a.lexical_compare(b) })
      "properties:" + record + ".[" + sorted.join(",") + "]"
    }
  }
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
  entities : Array[Entity]
  relations : Array[Relation]
  dictionaries : Array[RealDictionary]
  event_sources : Array[EventSource]
  interactions : Array[Interaction]
  side_effects : Array[RecordMutationSideEffect]
  custom_property_types : Array[CustomPropertyTypeDesc]
  computation_bindings : Array[ComputationBinding]
  policy_bindings : Array[PolicyBinding]
  outboxes : Array[OutboxSpec]
  scheduled_triggers : Array[ScheduledTriggerSpec]
  external_processes : Array[ExternalProcessSpec]
}

///|
pub fn SchemaModule::new(
  name : String,
  entities~ : Array[Entity] = [],
  relations~ : Array[Relation] = [],
  dictionaries~ : Array[RealDictionary] = [],
  event_sources~ : Array[EventSource] = [],
  interactions~ : Array[Interaction] = [],
  side_effects~ : Array[RecordMutationSideEffect] = [],
  custom_property_types~ : Array[CustomPropertyTypeDesc] = [],
  computation_bindings~ : Array[ComputationBinding] = [],
  policy_bindings~ : Array[PolicyBinding] = [],
  outboxes~ : Array[OutboxSpec] = [],
  scheduled_triggers~ : Array[ScheduledTriggerSpec] = [],
  external_processes~ : Array[ExternalProcessSpec] = [],
) -> SchemaModule {
  {
    name,
    entities,
    relations,
    dictionaries,
    event_sources,
    interactions,
    side_effects,
    custom_property_types,
    computation_bindings,
    policy_bindings,
    outboxes,
    scheduled_triggers,
    external_processes,
  }
}

///|
/// Compilation options controlling Open Schema policy & dependency-graph enforcement.
#derive(Eq, Debug)
pub(all) struct CompileOptions {
  enforce_fail_closed_policies : Bool
  enforce_acyclic_dependencies : Bool
}

///|
/// Default Open Schema compile options (`enforce_fail_closed_policies = true`, `enforce_acyclic_dependencies = true`).
pub fn CompileOptions::default() -> CompileOptions {
  { enforce_fail_closed_policies: true, enforce_acyclic_dependencies: true, }
}

///|
/// Legacy compatibility options used by `Schema::new` (`enforce_fail_closed_policies = false`, `enforce_acyclic_dependencies = false`).
pub fn CompileOptions::legacy_compat() -> CompileOptions {
  { enforce_fail_closed_policies: false, enforce_acyclic_dependencies: false, }
}
