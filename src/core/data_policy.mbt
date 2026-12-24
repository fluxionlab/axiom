// What a `DataPolicy` and the condition of a view may say. A policy is applied
// to every read of its interaction, a view to every read and write of what it
// is a view of, so one that the storage can apply to no row does not compile.

///|
/// One entry of the order of a `DataPolicy.modifier`.
#derive(Eq, Debug)
pub(all) struct DataPolicyOrder {
  path : String
  descending : Bool
  /// Where rows without a value go; `None` leaves it to the default.
  nulls_first : Bool?
}

///|
/// What a `DataPolicy.modifier` says.
#derive(Eq, Debug)
pub(all) struct DataPolicyModifier {
  order_by : ReadOnlyArray[DataPolicyOrder]
  limit : Int32?
  offset : Int32?
}

///|
/// Reads `modifier`, the only place where its JSON is interpreted. The object
/// may have:
///
/// - `limit` and `offset`, integers that are not negative;
/// - `orderBy` or `order_by`, an entry or an array of them. An entry is
///   `[path, direction]`, or an object with `property` (or `field`), and
///   optionally `direction` (or `dir`) and `nulls`. A direction is `asc` or
///   `desc`, `nulls` is `first` or `last`.
///
/// Anything else is an error that says what is wrong. `Schema::compile` refuses
/// such a policy.
pub fn DataPolicy::read_modifier(
  self : DataPolicy,
) -> Result[DataPolicyModifier, String] {
  let mut limit : Int32? = None
  let mut offset : Int32? = None
  let mut order_by : Array[DataPolicyOrder]? = None
  let fields = match self.modifier.map(literal => literal.to_json()) {
    None => Map([])
    Some(Object(fields)) => fields
    Some(_) => return Err("must be a JSON object")
  }
  for key, value in fields {
    match key {
      "limit" | "offset" => {
        guard value is Number(n, ..) &&
          n >= 0.0 &&
          n <= 2147483647.0 &&
          n.floor() == n else {
          return Err("'\{key}' must be an integer that is not negative")
        }
        if key == "limit" {
          limit = Some(n.to_int())
        } else {
          offset = Some(n.to_int())
        }
      }
      "orderBy" | "order_by" => {
        guard order_by is None else {
          return Err("has both 'orderBy' and 'order_by'")
        }
        let items = match value {
          Array(items) => items
          Object(_) => [value]
          _ => return Err("'\{key}' must be an array of orders")
        }
        let orders : Array[DataPolicyOrder] = []
        for item in items {
          match read_policy_order(item) {
            Ok(order) => orders.push(order)
            Err(detail) => return Err("'\{key}' \{detail}")
          }
        }
        order_by = Some(orders)
      }
      _ => return Err("has no '\{key}'")
    }
  }
  Ok({
    order_by: ReadOnlyArray::from_array(order_by.unwrap_or([])),
    limit,
    offset,
  })
}

///|
fn read_policy_order(item : Json) -> Result[DataPolicyOrder, String] {
  let mut path : String? = None
  let mut direction : String? = None
  let mut nulls_first : Bool? = None
  match item {
    [String(name), String(dir)] => {
      path = Some(name)
      direction = Some(dir)
    }
    Object(fields) =>
      for key, value in fields {
        match (key, value) {
          ("property" | "field", String(name)) if path is None =>
            path = Some(name)
          ("direction" | "dir", String(dir)) if direction is None =>
            direction = Some(dir)
          ("nulls", String("first" | "FIRST" | "NullsFirst")) =>
            nulls_first = Some(true)
          ("nulls", String("last" | "LAST" | "NullsLast")) =>
            nulls_first = Some(false)
          _ => return Err("has an order whose '\{key}' is not understood")
        }
      }
    _ =>
      return Err(
        "needs each order as [property, direction] or as an object with 'property'",
      )
  }
  let descending = match direction {
    None | Some("asc" | "ASC") => false
    Some("desc" | "DESC") => true
    Some(other) =>
      return Err("has the direction '\{other}', not 'asc' or 'desc'")
  }
  match path {
    Some(path) if path != "" => Ok({ path, descending, nulls_first, })
    _ => Err("has an order without a property")
  }
}

///|
/// What a path of a condition or an order can name on the records of a schema,
/// as the storage resolves it. The views and inputs of a record share its
/// table, so they resolve alike.
priv struct RecordPaths {
  entities : Map[String, Entity]
  relations : Map[String, Relation]
  entity_roots : Map[String, String]
  relation_roots : Map[String, String]
  /// By the root of an entity: its columns, and where its relations lead and
  /// whether to many records.
  columns : Map[String, Map[String, PropertyKind]]
  hops : Map[String, Map[String, (String, Bool)]]
}

///|
/// What each record is a part of: a view, of what it is a view of, and what is
/// merged, of all that merge it. `bases` gives what each view is a view of,
/// `inputs` pairs what is merged with what merges it. A view that is merged
/// brings in the table of what it is a view of, so it is that which is a part.
fn record_wholes(
  bases : Map[String, String],
  inputs : Array[(String, String)],
) -> Map[String, Array[String]] {
  let wholes : Map[String, Array[String]] = Map([])
  for view, base in bases {
    wholes[view] = [base]
  }
  for pair in inputs {
    let seen : Map[String, Bool] = Map([])
    let mut part = pair.0
    while bases.get(part) is Some(base) && !seen.contains(part) {
      seen[part] = true
      part = base
    }
    wholes.get_or_init(part, () => []).push(pair.1)
  }
  wholes
}

///|
/// `name` and all it is a part of. They are in one table.
fn record_and_wholes(
  name : String,
  wholes : Map[String, Array[String]],
) -> Array[String] {
  let found = [name]
  for at = 0; at < found.length(); at = at + 1 {
    for whole in wholes.get_or_default(found[at], []) {
      if !found.contains(whole) {
        found.push(whole)
      }
    }
  }
  found
}

///|
/// The record whose table each record is in: what it is a part of that is a
/// part of nothing.
fn record_roots(
  names : Iter[String],
  wholes : Map[String, Array[String]],
) -> Map[String, String] {
  let roots : Map[String, String] = Map([])
  for name in names {
    roots[name] = record_and_wholes(name, wholes)
      .iter()
      .find_first(whole => !wholes.contains(whole))
      .unwrap_or(name)
  }
  roots
}

///|
/// The records, all entities or all relations, by the table they are in. It is
/// told here alone, for `Schema::entity_tables` too.
priv struct RecordTables {
  wholes : Map[String, Array[String]]
  roots : Map[String, String]
  /// By the root: the records that are in its table.
  members : Map[String, Array[String]]
}

///|
fn RecordTables::new(
  names : Array[String],
  wholes : Map[String, Array[String]],
) -> RecordTables {
  let roots = record_roots(names.iter(), wholes)
  let members : Map[String, Array[String]] = Map([])
  for name, root in roots {
    members.get_or_init(root, () => []).push(name)
  }
  { wholes, roots, members, }
}

///|
/// The records that are in the table of `name`, itself among them.
fn RecordTables::beside(self : RecordTables, name : String) -> Array[String] {
  match self.roots.get(name) {
    Some(root) => self.members[root]
    None => [name]
  }
}

///|
/// `record_wholes` of the entities.
fn entity_wholes(entities : Map[String, Entity]) -> Map[String, Array[String]] {
  let bases : Map[String, String] = Map([])
  let inputs : Array[(String, String)] = []
  for name, entity in entities {
    if entity.filtered is Some(view) {
      bases[name] = view.base_entity
    }
    if entity.merged is Some(merged) {
      for input in merged.input_entities {
        inputs.push((input, name))
      }
    }
  }
  record_wholes(bases, inputs)
}

///|
/// `record_wholes` of the relations.
fn relation_wholes(
  relations : Map[String, Relation],
) -> Map[String, Array[String]] {
  let bases : Map[String, String] = Map([])
  let inputs : Array[(String, String)] = []
  for name, relation in relations {
    if relation.filtered is Some(view) {
      bases[name] = view.base_relation
    }
    if relation.merged is Some(merged) {
      for input in merged.input_relations {
        inputs.push((input, name))
      }
    }
  }
  record_wholes(bases, inputs)
}

///|
fn RecordPaths::new(
  entities : Map[String, Entity],
  relations : Map[String, Relation],
) -> RecordPaths {
  let entity_roots = record_roots(entities.keys(), entity_wholes(entities))
  let relation_roots = record_roots(
    relations.keys(),
    relation_wholes(relations),
  )
  let columns : Map[String, Map[String, PropertyKind]] = Map([])
  let hops : Map[String, Map[String, (String, Bool)]] = Map([])
  for name, entity in entities {
    let root = entity_roots[name]
    let known = columns.get_or_init(root, () => {
      Map([("id", PropertyKind::Scalar(ScalarType::String))])
    })
    for property in entity.declared_properties() {
      known[property.name] = property.kind
    }
    if entity.merged is Some(_) {
      known["__type"] = PropertyKind::Scalar(ScalarType::String)
    }
  }
  let paths = {
    entities,
    relations,
    entity_roots,
    relation_roots,
    columns,
    hops,
  }
  for name, relation in relations {
    let source_root = entity_roots.get_or_default(
      relation.source,
      relation.source,
    )
    let target_root = entity_roots.get_or_default(
      relation.target,
      relation.target,
    )
    hops.get_or_init(target_root, () => Map([]))[relation.target_property] = (
      relation.source,
      relation.cardinality is (ManyToOne | ManyToMany),
    )
    hops.get_or_init(source_root, () => Map([]))[relation.source_property] = (
      relation.target,
      relation.cardinality is (OneToMany | ManyToMany),
    )
    if relation_roots[name] == name && paths.is_foreign_key(name) {
      let (host, property) = if relation.cardinality is OneToMany {
        (target_root, relation.target_property)
      } else {
        (source_root, relation.source_property)
      }
      columns
      .get_or_init(host, () => Map([]))
      .set(property, PropertyKind::Scalar(ScalarType::String))
    }
  }
  paths
}

///|
/// Whether the links of a relation are a foreign key, not rows of their own.
fn RecordPaths::is_foreign_key(
  self : RecordPaths,
  relation_name : String,
) -> Bool {
  guard self.relations.get(self.relation_roots[relation_name]) is Some(root) else {
    return false
  }
  root.merged is None &&
  root.properties.is_empty() &&
  !(root.cardinality is ManyToMany)
}

///|
/// The columns that the links of a relation are read with, of whatever input.
fn RecordPaths::link_columns(
  self : RecordPaths,
  relation_name : String,
) -> Map[String, PropertyKind] {
  let text = PropertyKind::Scalar(ScalarType::String)
  let columns : Map[String, PropertyKind] = Map([
    ("source_id", text),
    ("target_id", text),
  ])
  if self.is_foreign_key(relation_name) {
    return columns
  }
  columns["id"] = text
  let root = self.relation_roots[relation_name]
  for name, relation in self.relations {
    if self.relation_roots[name] == root {
      for property in relation.declared_properties() {
        columns[property.name] = property.kind
      }
      if relation.merged is Some(_) {
        columns["__type"] = text
      }
    }
  }
  columns
}

///|
/// The kind of the column that `path` leads to from `record_name`. With
/// `to_one`, no relation on the way may lead to many records.
fn RecordPaths::column(
  self : RecordPaths,
  record_name : String,
  path : String,
  to_one : Bool,
) -> Result[PropertyKind, String] {
  let segments = path.split(".").map(segment => segment.to_owned()).to_array()
  let mut entity = record_name
  let mut at = 0
  if self.relations.get(record_name) is Some(relation) {
    match segments {
      ["source", _, ..] => {
        entity = relation.source
        at = 1
      }
      ["target", _, ..] => {
        entity = relation.target
        at = 1
      }
      _ =>
        return match self.link_columns(record_name).get(path) {
          Some(kind) => Ok(kind)
          None =>
            Err("'\{path}' is not a column of the relation '\{record_name}'")
        }
    }
  }
  while at < segments.length() - 1 {
    let root = self.entity_roots.get_or_default(entity, entity)
    guard self.hops.get(root) is Some(hops) &&
      hops.get(segments[at]) is Some((next, to_many)) else {
      return Err(
        "'\{path}' needs a relation '\{segments[at]}', which '\{entity}' does not have",
      )
    }
    if to_one && to_many {
      return Err("'\{path}' leads to many records, by '\{segments[at]}'")
    }
    entity = next
    at = at + 1
  }
  let root = self.entity_roots.get_or_default(entity, entity)
  match self.columns.get(root) {
    Some(columns) if columns.get(segments[at]) is Some(kind) => Ok(kind)
    _ => Err("'\{path}' is not a column: '\{entity}' has no '\{segments[at]}'")
  }
}

///|
/// How a condition is asked, which decides what it may ask.
priv enum ConditionUse {
  /// By the database, of the records that are read.
  Read
  /// Like `Read`, of the records to lock, which are not looked for by a pattern.
  Locked
  /// Of rows that are read already. A path may go on into a column of JSON. The
  /// database is asked only for what a relation leads to, and a column is
  /// compared with one of another record only if `joined`.
  InMemory(joined~ : Bool)
  /// By an index or a unique constraint, of the row alone.
  Indexed
}

///|
/// Why the column `path`, of `kind`, cannot be asked `op` by the database,
/// whatever its value is. Which other operators a custom type has is known only
/// to its codec.
fn operator_problem(
  path : String,
  kind : PropertyKind,
  op : MatchOp,
  used : ConditionUse,
) -> String? {
  let literals = match op {
    Gt(literal) | Gte(literal) | Lt(literal) | Lte(literal) => {
      if literal.is_null() && !(used is InMemory(..)) {
        return Some("'\{path}' cannot be more or less than null")
      }
      [literal]
    }
    Eq(literal) | Ne(literal) => [literal]
    In(literals) | NotIn(literals) => {
      if kind is Custom(desc) && !(used is Indexed) {
        return Some(
          "'\{path}' of type '\{desc.name}' cannot be looked for in a list",
        )
      }
      [..literals]
    }
    Contains(_) | StartsWith(_) | EndsWith(_) if used is Locked =>
      return Some("'\{path}' of a lock cannot be asked for a part of its text")
    IsNull | IsNotNull | Contains(_) | StartsWith(_) | EndsWith(_) => []
  }
  if kind is Scalar(Decimal(precision~, scale~)) {
    for literal in literals {
      if !literal.fits_decimal(precision, scale) {
        return Some(
          "'\{path}' is compared with a value that is not a Decimal(\{precision}, \{scale})",
        )
      }
    }
  }
  None
}

///|
/// Whether a column of this precision and scale can be compared with it, as the
/// storage reads it.
fn JsonLiteral::fits_decimal(
  self : JsonLiteral,
  precision : Int32,
  scale : Int32,
) -> Bool {
  try {
    let value = match self.to_json() {
      Null => return true
      String(text) => DecimalValue::from_string(text)
      Number(n, ..) => {
        let whole = n.to_int64()
        if whole.to_double() == n {
          DecimalValue::from_int64(whole)
        } else {
          DecimalValue::from_string(n.to_string())
        }
      }
      _ => return false
    }
    value.fits_precision(precision, scale)
  } catch {
    _ => false
  }
}

///|
/// Like `column`, as `used` reads it.
fn RecordPaths::asked_column(
  self : RecordPaths,
  record_name : String,
  path : String,
  to_one : Bool,
  used : ConditionUse,
) -> Result[PropertyKind, String] {
  match used {
    Indexed if path.contains(".") =>
      Err("'\{path}' is not a column of '\{record_name}' itself")
    InMemory(..) if self.json_column(record_name, path, to_one) is Some(kind) =>
      Ok(kind)
    _ => self.column(record_name, path, to_one)
  }
}

///|
/// The kind of the column of JSON that `path` goes on into, if it does.
fn RecordPaths::json_column(
  self : RecordPaths,
  record_name : String,
  path : String,
  to_one : Bool,
) -> PropertyKind? {
  if self.column(record_name, path, to_one) is Ok(_) {
    return None
  }
  let mut rest = path
  while rest.rev_find(".") is Some(at) {
    rest = rest[:at].to_owned()
    if self.column(record_name, rest, to_one) is Ok(kind) {
      return if kind is (Scalar(Json) | JsonObject) { Some(kind) } else { None }
    }
  }
  None
}

///|
/// Whether `path` leads to a column of the row itself or, if the row is a link,
/// of one of its ends.
fn RecordPaths::is_of_the_row(
  self : RecordPaths,
  record_name : String,
  path : String,
) -> Bool {
  let (entity, path) = match (self.relations.get(record_name), path) {
    (Some(relation), [.. "source.", .. rest]) =>
      (relation.source, rest.to_owned())
    (Some(relation), [.. "target.", .. rest]) =>
      (relation.target, rest.to_owned())
    (Some(_), _) => return true
    (None, _) => (record_name, path)
  }
  let root = self.entity_roots.get_or_default(entity, entity)
  guard path.find(".") is Some(at) && self.hops.get(root) is Some(hops) else {
    return true
  }
  !hops.contains(path[:at].to_owned())
}

///|
/// Like `asked_column`, for the paths that are compared with another column.
fn RecordPaths::comparable_problem(
  self : RecordPaths,
  record_name : String,
  path : String,
  used : ConditionUse,
) -> String? {
  match self.asked_column(record_name, path, true, used) {
    Err(problem) => Some(problem)
    Ok(Custom(kind)) if used is (Read | Locked) =>
      Some("'\{path}' of type '\{kind.name}' cannot be compared with a column")
    Ok(_) if used is InMemory(joined=false) &&
      !self.is_of_the_row(record_name, path) =>
      Some(
        "'\{path}' of another record cannot be compared with a column here, where the condition is not asked of the database",
      )
    Ok(_) => None
  }
}

///|
/// Why no read of `record_name` can apply a `HierarchyMatch` by `parent_key`.
fn RecordPaths::hierarchy_problem(
  self : RecordPaths,
  record_name : String,
  parent_key : String,
) -> String? {
  let (entity, key) = match self.relations.get(record_name) {
    None => (record_name, parent_key)
    Some(relation) =>
      match parent_key {
        [.. "source.", .. rest] => (relation.source, rest.to_owned())
        [.. "target.", .. rest] => (relation.target, rest.to_owned())
        _ =>
          return Some(
            "a HierarchyMatch on the relation '\{record_name}' needs a parent_key 'source.<property>' or 'target.<property>', not '\{parent_key}'",
          )
      }
  }
  let root = self.entity_roots.get_or_default(entity, entity)
  if self.columns.get(root) is Some(columns) &&
    columns.get(key) is Some(kind) &&
    !(kind is Custom(_)) {
    // One that is the foreign key of a relation has to be of one between these
    // records
    if self.hops.get(root) is Some(hops) &&
      hops.get(key) is Some((next, _)) &&
      self.entity_roots.get_or_default(next, next) != root {
      return Some(
        "the parent_key '\{parent_key}' of a HierarchyMatch leads to '\{next}', not to '\{entity}'",
      )
    }
    None
  } else {
    Some(
      "the parent_key '\{parent_key}' of a HierarchyMatch is not a column of '\{entity}' that can hold its parent",
    )
  }
}

///|
/// Why no record of `record_name` can be asked `exp`, if none can.
fn RecordPaths::match_problem(
  self : RecordPaths,
  record_name : String,
  exp : BoolExp,
  used : ConditionUse,
) -> String? {
  match exp {
    True | False => None
    Atom(atom) =>
      match self.asked_column(record_name, atom.key, false, used) {
        Err(problem) => Some(problem)
        // In memory every column of the row can be asked anything
        Ok(_) if used is InMemory(..) &&
          self.is_of_the_row(record_name, atom.key) => None
        Ok(kind) => operator_problem(atom.key, kind, atom.op, used)
      }
    And(_, _) | Or(_, _) => {
      for term in exp.terms() {
        if self.match_problem(record_name, term, used) is Some(problem) {
          return Some(problem)
        }
      }
      None
    }
    Not(inner) => self.match_problem(record_name, inner, used)
    FieldRef(lhs~, rhs~, ..) =>
      match self.comparable_problem(record_name, lhs, used) {
        None => self.comparable_problem(record_name, rhs, used)
        problem => problem
      }
    HierarchyMatch(..) | Exists(..) | NotExists(..) if !(used is (Read | Locked)) =>
      Some(
        "HierarchyMatch, Exists and NotExists cannot be asked here, where the condition is not asked of the database",
      )
    HierarchyMatch(parent_key~, ..) =>
      self.hierarchy_problem(record_name, parent_key)
    Exists(target_entity~, join_pairs~, filter~)
    | NotExists(target_entity~, join_pairs~, filter~) => {
      if self.relations.contains(record_name) {
        return Some(
          "Exists/NotExists cannot be applied to the relation '\{record_name}'",
        )
      }
      for pair in join_pairs {
        if self.comparable_problem(record_name, pair.host_property, used)
          is Some(problem) {
          return Some(problem)
        }
        if self.comparable_problem(target_entity, pair.source_property, used)
          is Some(problem) {
          return Some(problem)
        }
      }
      self.match_problem(target_entity, filter, used)
    }
  }
}

///|
/// Refuses a policy that no read of `record_name` can apply, by what is wrong
/// in it. `known` are the names that the record is declared to have.
fn RecordPaths::validate_policy(
  self : RecordPaths,
  interaction : String,
  record_name : String,
  policy : DataPolicy,
  known : Map[String, Bool],
) -> Unit raise SchemaError {
  let refuse = fn(part : String, problem : String) raise SchemaError {
    raise SchemaError::InvalidInteraction(
      interaction~,
      detail="DataPolicy.\{part}: \{problem}",
    )
  }
  if policy.match_exp is Some(exp) &&
    self.match_problem(record_name, exp, Read) is Some(problem) {
    refuse("match_exp", problem)
  }
  let link_columns = if self.relations.contains(record_name) {
    Some(self.link_columns(record_name))
  } else {
    None
  }
  for name in policy.attribute_query {
    if name == "*" {
      continue
    }
    if name is [.. owner, .. ".*"] {
      guard self.is_self_or_base(record_name, owner.to_owned()) else {
        refuse(
          "attribute_query",
          "'\{name}' is not all columns of '\{record_name}'; write '*' for them",
        )
      }
      continue
    }
    let is_column = match link_columns {
      None => known.contains(name)
      Some(columns) =>
        columns.contains(name) &&
        (known.contains(name) || name is ("source_id" | "target_id" | "__type"))
    }
    if !is_column {
      refuse("attribute_query", "'\{record_name}' has no '\{name}'")
    }
  }
  match policy.read_modifier() {
    Err(problem) => refuse("modifier", problem)
    Ok(modifier) =>
      for order in modifier.order_by {
        if self.column(record_name, order.path, true) is Err(problem) {
          refuse("modifier", problem)
        }
      }
  }
}

///|
/// Whether `name` is the record, or one that it is a view of.
fn RecordPaths::is_self_or_base(
  self : RecordPaths,
  record_name : String,
  name : String,
) -> Bool {
  let mut current = record_name
  while current != name {
    if self.entities.get(current) is Some({ filtered: Some(view), .. }) {
      current = view.base_entity
    } else if self.relations.get(current) is Some({ filtered: Some(view), .. }) {
      current = view.base_relation
    } else {
      return false
    }
  }
  true
}

///|
/// Refuses a view, named `name`, by a condition that no record of it can be
/// asked.
fn RecordPaths::validate_view(
  self : RecordPaths,
  kind : String,
  name : String,
  exp : BoolExp,
) -> Unit raise SchemaError {
  if self.match_problem(name, exp, Read) is Some(detail) {
    raise SchemaError::ConflictingDeclaration(kind~, name~, detail~)
  }
}
