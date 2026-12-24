// What a row is in, or fulfils, can be up to other rows: whether another row
// exists, or what the rows above it are. A write of those rows is an event of
// theirs, and none of this row, so nothing that is kept up to date by events
// may depend on it. What is read each time, may: a view, a policy, a lock.

///|
/// Why nothing may depend on `what`, which `cause` describes.
fn untold_changes(what : String, cause : String) -> String {
  // No computation can: the column would depend on itself, in the row above
  let by = if cause.contains("HierarchyMatch") {
    "written by the interactions that move rows"
  } else {
    "computed from those rows, as Count and Max do"
  }
  "\{what} depends on other rows: \{cause}. When they change, there is no event of the row that is let in or out, so nothing can follow it. Keep the answer in a column of the row, \{by}, and ask for that column"
}

///|
/// What makes it up to other rows whether a row is one of `record_name`, if
/// something does.
fn RecordPaths::decided_by_others(
  self : RecordPaths,
  record_name : String,
) -> String? {
  self.membership_decided_by_others(record_name, Map([]))
}

///|
/// What makes it up to other rows whether a row of `record_name` fulfils `exp`,
/// if something does.
fn RecordPaths::condition_decided_by_others(
  self : RecordPaths,
  record_name : String,
  exp : BoolExp,
) -> String? {
  self.asks_other_rows(record_name, exp, Map([]))
}

///|
/// `seen` are the records that are looked at already.
fn RecordPaths::membership_decided_by_others(
  self : RecordPaths,
  record_name : String,
  seen : Map[String, Bool],
) -> String? {
  if seen.contains(record_name) {
    return None
  }
  seen[record_name] = true
  let of_view = (base : String, exp : BoolExp) => {
    match self.asks_other_rows(record_name, exp, seen) {
      Some(cause) if cause.has_prefix("the view ") => Some(cause)
      Some(cause) => Some("the view '\{record_name}' asks \{cause}")
      None => self.membership_decided_by_others(base, seen)
    }
  }
  let of_any = (names : Iter[String]) => {
    names
    .filter_map(name => self.membership_decided_by_others(name, seen))
    .head()
  }
  match (self.entities.get(record_name), self.relations.get(record_name)) {
    (Some(entity), _) =>
      match (entity.filtered, entity.merged) {
        (Some(view), _) => of_view(view.base_entity, view.match_exp)
        (_, Some(merged)) => of_any(merged.input_entities.iter())
        _ => None
      }
    (None, Some(relation)) => {
      let found = match (relation.filtered, relation.merged) {
        (Some(view), _) => of_view(view.base_relation, view.match_exp)
        (_, Some(merged)) => of_any(merged.input_relations.iter())
        _ => None
      }
      match found {
        None => of_any([relation.source, relation.target].iter())
        cause => cause
      }
    }
    (None, None) => None
  }
}

///|
fn RecordPaths::asks_other_rows(
  self : RecordPaths,
  record_name : String,
  exp : BoolExp,
  seen : Map[String, Bool],
) -> String? {
  match exp {
    HierarchyMatch(parent_key~, ..) => Some("HierarchyMatch by '\{parent_key}'")
    Exists(target_entity~, ..) => Some("Exists of '\{target_entity}'")
    NotExists(target_entity~, ..) => Some("NotExists of '\{target_entity}'")
    And(left, right) | Or(left, right) =>
      match self.asks_other_rows(record_name, left, seen) {
        None => self.asks_other_rows(record_name, right, seen)
        cause => cause
      }
    Not(inner) => self.asks_other_rows(record_name, inner, seen)
    Atom(atom) => self.path_decided_by_others(record_name, atom.key, seen)
    FieldRef(lhs~, rhs~, ..) =>
      match self.path_decided_by_others(record_name, lhs, seen) {
        None => self.path_decided_by_others(record_name, rhs, seen)
        cause => cause
      }
    True | False => None
  }
}

///|
/// Like `asks_other_rows`, but only what `exp` asks by the views it names.
fn RecordPaths::views_decided_by_others(
  self : RecordPaths,
  record_name : String,
  exp : BoolExp,
  seen : Map[String, Bool],
) -> String? {
  let first = (causes : Array[() -> String?]) => {
    causes.iter().filter_map(cause => cause()).head()
  }
  match exp {
    HierarchyMatch(parent_key~, ..) =>
      self.path_decided_by_others(record_name, parent_key, seen)
    Exists(target_entity~, join_pairs~, filter~)
    | NotExists(target_entity~, join_pairs~, filter~) =>
      first(
        [
          () => self.membership_decided_by_others(target_entity, seen),
          () => self.views_decided_by_others(target_entity, filter, seen),
          ..join_pairs
          .iter()
          .map(pair => {
            () => {
              self.path_decided_by_others(record_name, pair.host_property, seen)
            }
          }),
          ..join_pairs
          .iter()
          .map(pair => {
            () => {
              self.path_decided_by_others(
                target_entity,
                pair.source_property,
                seen,
              )
            }
          }),
        ],
      )
    And(left, right) | Or(left, right) =>
      first([
        () => self.views_decided_by_others(record_name, left, seen),
        () => self.views_decided_by_others(record_name, right, seen),
      ])
    Not(inner) => self.views_decided_by_others(record_name, inner, seen)
    Atom(_) | FieldRef(_) | True | False =>
      self.asks_other_rows(record_name, exp, seen)
  }
}

///|
/// What makes it up to other rows where `path` leads from a row of
/// `record_name`: a relation on the way that is a view, or is one of a view.
fn RecordPaths::path_decided_by_others(
  self : RecordPaths,
  record_name : String,
  path : String,
  seen : Map[String, Bool],
) -> String? {
  let segments = path.split(".").map(segment => segment.to_owned()).to_array()
  let mut entity = record_name
  for at, segment in segments {
    if at == 0 && self.relations.get(record_name) is Some(relation) {
      match segment {
        "source" => entity = relation.source
        "target" => entity = relation.target
        _ => return None
      }
      continue
    }
    let root = self.root_of(entity)
    for name, relation in self.relations {
      if (
          relation.source_property == segment &&
          self.root_of(relation.source) == root
        ) ||
        (
          relation.target_property == segment &&
          self.root_of(relation.target) == root
        ) {
        if self.membership_decided_by_others(name, seen) is Some(cause) {
          return Some(cause)
        }
      }
    }
    guard self.hops.get(root) is Some(hops) &&
      hops.get(segment) is Some((next, _)) else {
      return None
    }
    entity = next
  }
  None
}

///|
/// Refuses, by `refuse`, what follows the rows of `record_name` that fulfil
/// `exp`, if other rows decide which they are.
fn RecordPaths::validate_tells(
  self : RecordPaths,
  record_name : String,
  exp : BoolExp?,
  refuse : (String) -> SchemaError,
) -> Unit raise SchemaError {
  if self.decided_by_others(record_name) is Some(cause) {
    raise refuse(untold_changes("'\{record_name}'", cause))
  }
  if exp is Some(exp) &&
    self.condition_decided_by_others(record_name, exp) is Some(cause) {
    raise refuse(untold_changes("the condition on '\{record_name}'", cause))
  }
}

///|
/// Refuses a computation that depends on rows, or on links to them, that others
/// decide.
fn RecordPaths::validate_sources_tell(
  self : RecordPaths,
  binding : ComputationBinding,
) -> Unit raise SchemaError {
  let refuse = (detail : String) => {
    SchemaError::InvalidComputation(
      owner=binding_owner_display(binding.target),
      detail~,
    )
  }
  let host = binding_owner_record(binding.target)
  let check = fn(record_name : String, exp : BoolExp?) raise SchemaError {
    self.validate_tells(record_name, exp, refuse)
  }
  let check_path = fn(record_name : String, path : String) raise SchemaError {
    if self.path_decided_by_others(record_name, path, Map([])) is Some(cause) {
      raise refuse(
        untold_changes("the path '\{path}' of '\{record_name}'", cause),
      )
    }
  }
  let check_links = fn(
    property_name : String?,
    join_key : JoinKeySpec?,
  ) raise SchemaError {
    if join_key is Some(RelationPath(relation_name~, ..)) {
      check(relation_name, None)
    } else if (host, property_name) is (Some(host), Some(property_name)) {
      check_path(host, property_name)
    }
  }
  let check_deps = fn(deps : ReadOnlyArray[DataDepSpec]) raise SchemaError {
    for dep in deps {
      match dep.dep {
        RecordDep(record_name~, attribute_query~, match_exp~) => {
          check(record_name, match_exp)
          for path in attribute_query {
            check_path(record_name, path)
          }
        }
        PropertyDep(property_path~) =>
          if host is Some(host) {
            check_path(host, property_path)
          }
        DictionaryDep(_) => ()
      }
    }
  }
  if binding.target is (Property(record~, ..) | Properties(record~, ..)) {
    check(record, None)
  }
  match binding.spec {
    Count({ record_name, property_name, match_exp, .. })
    | Summation({ record_name, property_name, match_exp, .. })
    | WeightedSummation({ record_name, property_name, match_exp, .. })
    | Average({ record_name, property_name, match_exp, .. })
    | Any({ record_name, property_name, match_exp, .. })
    | Every({ record_name, property_name, match_exp, .. }) => {
      check(record_name, match_exp)
      check_links(property_name, None)
    }
    Min({ record_name, property_name, join_key, match_exp, .. })
    | Max({ record_name, property_name, join_key, match_exp, .. })
    | LatestBy({ record_name, property_name, join_key, match_exp, .. }) => {
      check(record_name, match_exp)
      check_links(property_name, join_key)
    }
    KeyedProjection(spec) => {
      for source in spec.sources {
        check(source.record_name, source.match_exp)
        for path in source.attribute_query {
          check_path(source.record_name, path)
        }
      }
      check_deps(spec.data_deps)
    }
    // The rows to begin after are read once
    ScopedSequence(spec) =>
      if host is Some(host) {
        check(host, spec.match_exp)
      }
    Lookup(spec) => {
      check(spec.target_entity, None)
      check_links(Some(spec.pointer_property), spec.join_key)
    }
    StateMachine(spec) =>
      for transfer in spec.transfers {
        check(transfer.trigger_record, transfer.trigger_match)
      }
    RecordStateMachine(spec) =>
      for transfer in spec.transfers {
        check(transfer.trigger_record, transfer.trigger_match)
        if host is Some(host) {
          check(host, transfer.host_match)
        }
      }
    Transform(spec) =>
      match spec.track {
        DataTrack(record_name~, attribute_query~) => {
          check(record_name, None)
          for path in attribute_query {
            check_path(record_name, path)
          }
        }
        EventTrack(event_deps~) =>
          for dep in event_deps {
            check(dep.record_name, None)
          }
      }
    RealTime(spec) => check_deps(spec.data_deps)
    RealDictionary(spec) => check_deps(spec.data_deps)
    Custom(spec) => {
      check_deps(spec.data_deps)
      for dep in spec.event_deps {
        check(dep.record_name, None)
      }
    }
  }
}

///|
/// Why nothing that follows the events of `record_name` can follow which rows
/// are of it, if nothing can: other rows decide it. `Schema::compile` refuses
/// what is declared to depend on such a record.
pub fn Schema::untold_changes_of(
  self : Schema,
  record_name : String,
) -> String? {
  let entities : Map[String, Entity] = Map([])
  for entity in self.entities {
    entities[entity.name] = entity
  }
  let relations : Map[String, Relation] = Map([])
  for relation in self.relations {
    relations[relation.name] = relation
  }
  RecordPaths::new(entities, relations)
  .decided_by_others(record_name)
  .map(cause => untold_changes("'\{record_name}'", cause))
}
