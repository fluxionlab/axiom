// What the caller of a `Get` may filter and order by. Rows that come back, how
// many, and in which order tell the value of a column that a condition or an
// order names, so naming a secret one is refused, wherever in the query it is.
// The conditions of the declaration are the application's own.

///|
/// Where a relation of a record, or an end of a link, leads.
fn Controller::record_behind(
  self : Controller,
  record_name : String,
  segment : String,
) -> @storage.RelationEndpoint? {
  let table_map = self.storage.table_map(@kernel.Cap::mint())
  if !table_map.is_relation_or_relation_view(record_name) {
    return table_map.get_relation_endpoint(record_name, segment)
  }
  guard self.schema.find_relation(record_name) is Some(relation) else {
    return None
  }
  let (direction, target_entity) : (@storage.RelationDirection, String) = match
    segment {
    "source" => (TargetToSource, relation.source)
    "target" => (SourceToTarget, relation.target)
    _ => return None
  }
  Some({
    relation_name: relation.name,
    direction,
    property_name: segment,
    target_entity,
    is_to_many: false,
  })
}

///|
priv struct SecretCheck {
  controller : Controller
  interaction : String
}

///|
/// Refuses `path` from `record_name` if a column on it is secret.
fn SecretCheck::path(
  self : SecretCheck,
  record_name : String,
  path : String,
) -> Unit raise RuntimeError {
  let _ = self.walk(record_name, path, true)
}

///|
/// Follows `path` as far as there are relations. What the storage cannot
/// resolve it refuses itself.
fn SecretCheck::walk(
  self : SecretCheck,
  record_name : String,
  path : String,
  ends_in_column : Bool,
) -> @storage.RelationEndpoint? raise RuntimeError {
  let segments = path.split(".").map(segment => segment.to_owned()).to_array()
  let mut record = record_name
  let mut endpoint : @storage.RelationEndpoint? = None
  for i, segment in segments {
    if ends_in_column && i == segments.length() - 1 {
      let secrets = collect_secret_columns(
        self.controller.schema.plan(),
        self.controller.storage.table_map(@kernel.Cap::mint()),
        record,
      )
      if secrets.contains(segment) {
        raise RuntimeError::admission_denied(
          interaction=self.interaction,
          condition="FieldSensitivity::Secret",
          reason="a query cannot filter or order by the secret property '\{path}'",
        )
      }
      return None
    }
    endpoint = self.controller.record_behind(record, segment)
    guard endpoint is Some(next) else { return None }
    record = next.target_entity
  }
  endpoint
}

///|
fn SecretCheck::match_exp(
  self : SecretCheck,
  record_name : String,
  exp : @storage.MatchExp,
) -> Unit raise RuntimeError {
  match exp {
    All => ()
    Eq(path, _)
    | Ne(path, _)
    | Gt(path, _)
    | Gte(path, _)
    | Lt(path, _)
    | Lte(path, _)
    | IsNull(path)
    | IsNotNull(path)
    | In(path, _)
    | NotIn(path, _)
    | Like(path, _)
    | NotLike(path, _)
    | Contains(path, _)
    | StartsWith(path, _)
    | EndsWith(path, _)
    | Between(path, _, _)
    | CustomOp(path, _, _)
    | HierarchyMatch(parent_key=path, ..) => self.path(record_name, path)
    FieldRef(left, _, right) => {
      self.path(record_name, left)
      self.path(record_name, right)
    }
    RelationMatch(path, of_target) =>
      if self.walk(record_name, path, false) is Some(endpoint) {
        self.match_exp(endpoint.target_entity, of_target)
      }
    RelationLinkMatch(path, of_link, of_target) =>
      if self.walk(record_name, path, false) is Some(endpoint) {
        self.match_exp(endpoint.relation_name, of_link)
        self.match_exp(endpoint.target_entity, of_target)
      }
    Exists(target_entity~, join_pairs~, filter~)
    | NotExists(target_entity~, join_pairs~, filter~) => {
      for pair in join_pairs {
        self.path(record_name, pair.host_property)
        self.path(target_entity, pair.source_property)
      }
      self.match_exp(target_entity, filter)
    }
    And(left, right) | Or(left, right) => {
      self.match_exp(record_name, left)
      self.match_exp(record_name, right)
    }
    Not(inner) => self.match_exp(record_name, inner)
  }
}

///|
fn SecretCheck::modifier(
  self : SecretCheck,
  record_name : String,
  modifier : @storage.Modifier?,
) -> Unit raise RuntimeError {
  guard modifier is Some(modifier) else { return }
  for order in modifier.order_by {
    match order.expr {
      Property(path) | Distance(property=path, ..) =>
        self.path(record_name, path)
    }
  }
}

///|
fn SecretCheck::attribute_query(
  self : SecretCheck,
  record_name : String,
  query : @storage.AttributeQuery,
) -> Unit raise RuntimeError {
  guard query is Tree(relations~, ..) else { return }
  for relation in relations {
    guard self.controller.record_behind(record_name, relation.property)
      is Some(endpoint) else {
      continue
    }
    self.match_exp(endpoint.target_entity, relation.match_exp)
    self.modifier(endpoint.target_entity, relation.modifier)
    // A node may be reached from more than one record
    let seen : Map[(Int32, String), Bool] = Map([])
    let pending = relation.child_indices.map(index => {
      (index, endpoint.target_entity)
    })
    while pending.pop() is Some((index, owner)) {
      guard !seen.contains((index, owner)) &&
        relation.sub_nodes.get(index) is Some(node) &&
        self.controller.record_behind(owner, node.property) is Some(endpoint) else {
        continue
      }
      seen[(index, owner)] = true
      self.match_exp(endpoint.target_entity, node.match_exp)
      self.modifier(endpoint.target_entity, node.modifier)
      for child in node.child_indices {
        pending.push((child, endpoint.target_entity))
      }
    }
  }
}

///|
fn detached_modifier(modifier : @storage.Modifier) -> @storage.Modifier {
  {
    ..modifier,
    order_by: modifier.order_by.map(order => {
      match order.expr {
        Property(_) => order
        Distance(property~, vector~, metric~) =>
          { ..order, expr: Distance(property~, vector=vector.copy(), metric~), }
      }
    }),
  }
}

///|
fn detached_attribute_query(
  query : @storage.AttributeQuery,
) -> @storage.AttributeQuery {
  match query {
    All => All
    Fields(fields) => Fields(fields.copy())
    Tree(fields~, relations~) =>
      Tree(
        fields=fields.copy(),
        relations=relations.map(relation => {
          ..relation,
          fields: relation.fields.copy(),
          match_exp: detached_match(relation.match_exp),
          modifier: relation.modifier.map(detached_modifier),
          sub_nodes: relation.sub_nodes.map(node => {
            ..node,
            fields: node.fields.copy(),
            match_exp: detached_match(node.match_exp),
            modifier: node.modifier.map(detached_modifier),
            child_indices: node.child_indices.copy(),
          }),
          child_indices: relation.child_indices.copy(),
        }),
      )
  }
}

///|
/// The query of the caller of `interaction`, a `Get` of `record_name`, if it
/// names no secret column. It is a copy: what is checked here is what is
/// executed, whatever the caller does to its own query in between.
fn Controller::admit_get_query(
  self : Controller,
  interaction : String,
  record_name : String,
  query : GetQueryOptions,
) -> GetQueryOptions raise RuntimeError {
  let admitted = {
    ..query,
    match_exp: query.match_exp.map(detached_match),
    attribute_query: query.attribute_query.map(detached_attribute_query),
    modifier: query.modifier.map(detached_modifier),
  }
  let check : SecretCheck = { controller: self, interaction, }
  if admitted.match_exp is Some(exp) {
    check.match_exp(record_name, exp)
  }
  if admitted.attribute_query is Some(attributes) {
    check.attribute_query(record_name, attributes)
  }
  check.modifier(record_name, admitted.modifier)
  admitted
}
