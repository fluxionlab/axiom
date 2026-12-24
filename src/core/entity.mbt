///|
/// Hard-deletion computed property name reserved for host hard-delete semantics.
pub let hard_deletion_property_name : String = "_isDeleted_"

///|
/// Declarative integrity unique constraint on an `Entity` or `Relation`.
/// Conflicts return typed violation errors and roll back the transaction.
#derive(Eq, Debug)
pub(all) struct UniqueConstraint {
  name : String
  properties : ReadOnlyArray[String]
  where_clause : BoolExp?
  violation_code : String?
}

///|
pub fn UniqueConstraint::new(
  name : String,
  properties : ArrayView[String],
  where_clause~ : BoolExp? = None,
  violation_code~ : String? = None,
) -> UniqueConstraint {
  {
    name,
    properties: ReadOnlyArray::from_array(properties),
    where_clause,
    violation_code,
  }
}

///|
/// Declarative non-null integrity constraint on a property.
#derive(Eq, Debug)
pub(all) struct NonNullConstraint {
  name : String
  property : String
  violation_code : String?
}

///|
pub fn NonNullConstraint::new(
  name : String,
  property : String,
  violation_code~ : String? = None,
) -> NonNullConstraint {
  { name, property, violation_code, }
}

///|
/// Natural-key set-semantic application identity for an ordinary physical entity.
/// Concurrent duplicate creates converge via `ON CONFLICT DO NOTHING` + re-select.
#derive(Eq, Debug)
pub(all) struct EntityIdentity {
  name : String
  properties : ReadOnlyArray[String]
}

///|
pub fn EntityIdentity::new(
  name : String,
  properties : ArrayView[String],
) -> EntityIdentity {
  { name, properties: ReadOnlyArray::from_array(properties), }
}

///|
/// TTL specification inside `EntityRetention`.
#derive(Eq, Debug)
pub(all) struct RetentionTtl {
  timestamp_property : String
  max_age_ms : Int64
}

///|
pub fn RetentionTtl::new(
  timestamp_property~ : String,
  max_age_ms~ : Int64,
) -> RetentionTtl {
  { timestamp_property, max_age_ms, }
}

///|
/// Declarative row retention policy for ordinary physical entities.
#derive(Eq, Debug)
pub(all) enum EntityRetention {
  Forever
  Cap(
    partition_by~ : ReadOnlyArray[String],
    retain_latest~ : Int32,
    order_by~ : ReadOnlyArray[String],
    ttl~ : RetentionTtl?,
  )
  Ttl(partition_by~ : ReadOnlyArray[String], ttl~ : RetentionTtl)
}

///|
/// Filtered entity projection specification (dynamic predicate view over a base entity).
#derive(Eq, Debug)
pub(all) struct FilteredEntitySpec {
  base_entity : String
  match_exp : BoolExp
}

///|
pub fn FilteredEntitySpec::new(
  base_entity~ : String,
  match_exp~ : BoolExp,
) -> FilteredEntitySpec {
  { base_entity, match_exp, }
}

///|
/// Merged entity union specification across multiple input entities.
#derive(Eq, Debug)
pub(all) struct MergedEntitySpec {
  input_entities : ReadOnlyArray[String]
  common_properties : ReadOnlyArray[Property]
}

///|
pub fn MergedEntitySpec::new(
  input_entities~ : ArrayView[String],
  common_properties~ : ArrayView[Property] = [],
) -> MergedEntitySpec {
  {
    input_entities: ReadOnlyArray::from_array(input_entities),
    common_properties: ReadOnlyArray::from_array(common_properties),
  }
}

///|
/// Declarative entity model (fact entity, computed entity, filtered view, or merged union).
#derive(Eq, Debug)
pub(all) struct Entity {
  name : String
  properties : ReadOnlyArray[Property]
  computation : ComputationSpec?
  identity : EntityIdentity?
  retention : EntityRetention?
  constraints : ReadOnlyArray[UniqueConstraint]
  non_null_constraints : ReadOnlyArray[NonNullConstraint]
  check_constraints : ReadOnlyArray[CheckConstraint]
  indexes : ReadOnlyArray[IndexSpec]
  computation_version : String?
  filtered : FilteredEntitySpec?
  merged : MergedEntitySpec?
}

///|
pub fn Entity::new(
  name : String,
  properties~ : ArrayView[Property] = [],
  computation~ : ComputationSpec? = None,
  identity~ : EntityIdentity? = None,
  retention~ : EntityRetention? = None,
  constraints~ : ArrayView[UniqueConstraint] = [],
  non_null_constraints~ : ArrayView[NonNullConstraint] = [],
  check_constraints~ : ArrayView[CheckConstraint] = [],
  indexes~ : ArrayView[IndexSpec] = [],
  computation_version~ : String? = None,
  filtered~ : FilteredEntitySpec? = None,
  merged~ : MergedEntitySpec? = None,
) -> Entity {
  {
    name,
    properties: ReadOnlyArray::from_array(properties),
    computation,
    identity,
    retention,
    constraints: ReadOnlyArray::from_array(constraints),
    non_null_constraints: ReadOnlyArray::from_array(non_null_constraints),
    check_constraints: ReadOnlyArray::from_array(check_constraints),
    indexes: ReadOnlyArray::from_array(indexes),
    computation_version,
    filtered,
    merged,
  }
}

///|
pub fn Entity::filtered(
  name : String,
  base_entity~ : String,
  match_exp~ : BoolExp,
  properties~ : ArrayView[Property] = [],
) -> Entity {
  Entity::new(
    name,
    properties~,
    filtered=Some(FilteredEntitySpec::new(base_entity~, match_exp~)),
  )
}

///|
pub fn Entity::merged(
  name : String,
  input_entities~ : ArrayView[String],
  common_properties~ : ArrayView[Property] = [],
) -> Entity {
  Entity::new(
    name,
    merged=Some(MergedEntitySpec::new(input_entities~, common_properties~)),
  )
}

///|
/// Returns true if this entity is a derived/virtual entity (computed, filtered, or merged).
pub fn Entity::is_derived(self : Entity) -> Bool {
  self.computation is Some(_) ||
  self.filtered is Some(_) ||
  self.merged is Some(_)
}

///|
/// Returns all properties declared directly on this entity, including `merged.common_properties`
/// (deduplicated by property name, preserving declaration order).
pub fn Entity::declared_properties(self : Entity) -> Array[Property] {
  let out : Array[Property] = []
  let seen : Map[String, Bool] = Map([])
  for p in self.properties {
    if !seen.contains(p.name) {
      seen.set(p.name, true)
      out.push(p)
    }
  }
  match self.merged {
    Some(mspec) =>
      for p in mspec.common_properties {
        if !seen.contains(p.name) {
          seen.set(p.name, true)
          out.push(p)
        }
      }
    None => ()
  }
  out
}

///|
/// Looks up a declared property on this entity by name (including `merged.common_properties`).
pub fn Entity::find_property(self : Entity, prop_name : String) -> Property? {
  for p in self.declared_properties() {
    if p.name == prop_name {
      return Some(p)
    }
  }
  None
}
