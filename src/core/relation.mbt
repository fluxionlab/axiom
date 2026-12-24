///|
/// Cardinality of a relation between `source` and `target`.
#derive(Eq, Debug)
pub(all) enum Cardinality {
  OneToOne
  OneToMany
  ManyToOne
  ManyToMany
}

///|
pub fn Cardinality::as_str(self : Cardinality) -> String {
  match self {
    OneToOne => "1:1"
    OneToMany => "1:n"
    ManyToOne => "n:1"
    ManyToMany => "n:n"
  }
}

///|
/// Returns true if each target belongs to at most one source (`1:1` or `1:n`).
pub fn Cardinality::source_is_one(self : Cardinality) -> Bool {
  match self {
    OneToOne | OneToMany => true
    ManyToOne | ManyToMany => false
  }
}

///|
/// Filtered relation view specification over a base relation.
#derive(Eq, Debug)
pub(all) struct FilteredRelationSpec {
  base_relation : String
  match_exp : BoolExp
}

///|
pub fn FilteredRelationSpec::new(
  base_relation~ : String,
  match_exp~ : BoolExp,
) -> FilteredRelationSpec {
  { base_relation, match_exp, }
}

///|
/// Merged relation union specification across multiple input relations.
#derive(Eq, Debug)
pub(all) struct MergedRelationSpec {
  input_relations : ReadOnlyArray[String]
  common_properties : ReadOnlyArray[Property]
}

///|
pub fn MergedRelationSpec::new(
  input_relations~ : ArrayView[String],
  common_properties~ : ArrayView[Property] = [],
) -> MergedRelationSpec {
  {
    input_relations: ReadOnlyArray::from_array(input_relations),
    common_properties: ReadOnlyArray::from_array(common_properties),
  }
}

///|
/// Declarative relation connecting two entities (or relations) by name.
#derive(Eq, Debug)
pub(all) struct Relation {
  name : String
  source : String
  source_property : String
  target : String
  target_property : String
  cardinality : Cardinality
  is_symmetric : Bool
  is_target_reliance : Bool
  properties : ReadOnlyArray[Property]
  constraints : ReadOnlyArray[UniqueConstraint]
  check_constraints : ReadOnlyArray[CheckConstraint]
  indexes : ReadOnlyArray[IndexSpec]
  computation : ComputationSpec?
  computation_version : String?
  filtered : FilteredRelationSpec?
  merged : MergedRelationSpec?
}

///|
/// Canonical default relation name derived from endpoints and property names.
pub fn Relation::default_name(
  source : String,
  source_property : String,
  target_property : String,
  target : String,
) -> String {
  "\{source}_\{source_property}_\{target_property}_\{target}"
}

///|
pub fn Relation::new(
  source~ : String,
  source_property~ : String,
  target~ : String,
  target_property~ : String,
  cardinality~ : Cardinality,
  name~ : String? = None,
  is_symmetric~ : Bool = false,
  is_target_reliance~ : Bool = false,
  properties~ : ArrayView[Property] = [],
  constraints~ : ArrayView[UniqueConstraint] = [],
  check_constraints~ : ArrayView[CheckConstraint] = [],
  indexes~ : ArrayView[IndexSpec] = [],
  computation~ : ComputationSpec? = None,
  computation_version~ : String? = None,
  filtered~ : FilteredRelationSpec? = None,
  merged~ : MergedRelationSpec? = None,
) -> Relation {
  let resolved_name = match name {
    Some(n) => n
    None =>
      Relation::default_name(source, source_property, target_property, target)
  }
  {
    name: resolved_name,
    source,
    source_property,
    target,
    target_property,
    cardinality,
    is_symmetric,
    is_target_reliance,
    properties: ReadOnlyArray::from_array(properties),
    constraints: ReadOnlyArray::from_array(constraints),
    check_constraints: ReadOnlyArray::from_array(check_constraints),
    indexes: ReadOnlyArray::from_array(indexes),
    computation,
    computation_version,
    filtered,
    merged,
  }
}

///|
pub fn Relation::filtered(
  name~ : String,
  base_relation~ : String,
  source~ : String,
  source_property~ : String,
  target~ : String,
  target_property~ : String,
  cardinality~ : Cardinality,
  match_exp~ : BoolExp,
  is_target_reliance~ : Bool = false,
) -> Relation {
  Relation::new(
    name=Some(name),
    source~,
    source_property~,
    target~,
    target_property~,
    cardinality~,
    is_target_reliance~,
    filtered=Some(FilteredRelationSpec::new(base_relation~, match_exp~)),
  )
}

///|
pub fn Relation::merged(
  name~ : String,
  input_relations~ : ArrayView[String],
  source~ : String,
  source_property~ : String,
  target~ : String,
  target_property~ : String,
  cardinality~ : Cardinality,
  common_properties~ : ArrayView[Property] = [],
  is_symmetric~ : Bool = false,
  is_target_reliance~ : Bool = false,
) -> Relation {
  Relation::new(
    name=Some(name),
    source~,
    source_property~,
    target~,
    target_property~,
    cardinality~,
    is_symmetric~,
    is_target_reliance~,
    merged=Some(MergedRelationSpec::new(input_relations~, common_properties~)),
  )
}

///|
/// Returns true if this relation is derived (computed, filtered, or merged).
pub fn Relation::is_derived(self : Relation) -> Bool {
  self.computation is Some(_) ||
  self.filtered is Some(_) ||
  self.merged is Some(_)
}

///|
/// Returns all properties declared directly on this relation, including `merged.common_properties`
/// (deduplicated by property name, preserving declaration order).
pub fn Relation::declared_properties(self : Relation) -> Array[Property] {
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
/// Looks up a declared property on this relation by name (including `merged.common_properties`).
pub fn Relation::find_property(
  self : Relation,
  prop_name : String,
) -> Property? {
  for p in self.declared_properties() {
    if p.name == prop_name {
      return Some(p)
    }
  }
  None
}
