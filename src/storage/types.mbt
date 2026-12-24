///|
/// Structured errors raised by `ERStorage` mapping, compilation, and execution.
#derive(Eq, Debug)
pub(all) suberror StorageError {
  UnknownEntity(String)
  UnknownProperty(entity~ : String, property~ : String)
  UnknownRelation(owner~ : String, relation~ : String)
  RecordNotFound(entity~ : String, id~ : String)
  UniqueConstraintViolation(
    entity~ : String,
    constraint~ : String,
    violation_code~ : String?,
    message~ : String,
  )
  NonNullConstraintViolation(
    entity~ : String,
    constraint~ : String,
    property~ : String,
    violation_code~ : String?,
    message~ : String,
  )
  CheckConstraintViolation(
    entity~ : String,
    constraint~ : String,
    violation_code~ : String?,
    message~ : String,
  )
  Driver(@driver.DriverError)
  /// State a computation keeps between events is stored under `key`, in the
  /// format of an older version. It is neither read nor taken for absent.
  OlderInternalState(key~ : String, message~ : String)
  InvalidRecord(String)
  InvalidQuery(String)
  Unsupported(String)
}

///|
/// Arena link target from a hydrated node to descendant nodes in the enclosing `RelatedRecord.nested_nodes`.
#derive(Eq, Debug)
pub(all) enum HydratedNodeLinks {
  One(Int32?)
  Many(Array[Int32])
}

///|
/// A single descendant record stored inside `RelatedRecord.nested_nodes` (acyclic Arena tree).
#derive(Eq, Debug)
pub(all) struct HydratedNode {
  fields : Map[String, @driver.SqlValue]
  links : Map[String, HydratedNodeLinks]
}

///|
pub fn HydratedNode::new(
  fields~ : Map[String, @driver.SqlValue] = Map([]),
  links~ : Map[String, HydratedNodeLinks] = Map([]),
) -> HydratedNode {
  { fields, links, }
}

///|
pub fn HydratedNode::get(
  self : HydratedNode,
  key : String,
) -> @driver.SqlValue? {
  self.fields.get(key)
}

///|
pub fn HydratedNode::id(self : HydratedNode) -> String? {
  match self.fields.get("id") {
    Some(@driver.SqlValue::Text(s)) => Some(s)
    Some(@driver.SqlValue::Int(i)) => Some(i.to_string())
    _ => None
  }
}

///|
fn clone_hydrated_node_links(links : HydratedNodeLinks) -> HydratedNodeLinks {
  match links {
    HydratedNodeLinks::One(opt) => HydratedNodeLinks::One(opt)
    HydratedNodeLinks::Many(arr) => HydratedNodeLinks::Many(arr.copy())
  }
}

///|
pub fn HydratedNode::clone(self : HydratedNode) -> HydratedNode {
  let copy_fields : Map[String, @driver.SqlValue] = Map([])
  self.fields.each(fn(k, v) { copy_fields.set(k, v) })
  let copy_links : Map[String, HydratedNodeLinks] = Map([])
  self.links.each(fn(k, v) { copy_links.set(k, clone_hydrated_node_links(v)) })
  { fields: copy_fields, links: copy_links, }
}

///|
/// Hydrated related entity record with optional arbitrary-depth Arena-encoded descendant nodes
/// (acyclic by construction for Perceus reference-counting safety).
#derive(Eq, Debug)
pub(all) struct RelatedRecord {
  fields : Map[String, @driver.SqlValue]
  nested_nodes : Array[HydratedNode]
  nested_links : Map[String, HydratedNodeLinks]
}

///|
pub fn RelatedRecord::new(
  fields~ : Map[String, @driver.SqlValue] = Map([]),
  nested_nodes~ : Array[HydratedNode] = [],
  nested_links~ : Map[String, HydratedNodeLinks] = Map([]),
) -> RelatedRecord {
  { fields, nested_nodes, nested_links, }
}

///|
pub fn RelatedRecord::get(
  self : RelatedRecord,
  key : String,
) -> @driver.SqlValue? {
  self.fields.get(key)
}

///|
pub fn RelatedRecord::id(self : RelatedRecord) -> String? {
  match self.fields.get("id") {
    Some(@driver.SqlValue::Text(s)) => Some(s)
    Some(@driver.SqlValue::Int(i)) => Some(i.to_string())
    _ => None
  }
}

///|
pub fn RelatedRecord::get_nested_node(
  self : RelatedRecord,
  index : Int32,
) -> HydratedNode? {
  if index >= 0 && index < self.nested_nodes.length() {
    Some(self.nested_nodes[index])
  } else {
    None
  }
}

///|
pub fn RelatedRecord::get_nested_one(
  self : RelatedRecord,
  key : String,
) -> HydratedNode? {
  match self.nested_links.get(key) {
    Some(HydratedNodeLinks::One(Some(idx))) => self.get_nested_node(idx)
    _ => None
  }
}

///|
pub fn RelatedRecord::get_nested_many(
  self : RelatedRecord,
  key : String,
) -> Array[HydratedNode]? {
  match self.nested_links.get(key) {
    Some(HydratedNodeLinks::Many(indices)) => {
      let out : Array[HydratedNode] = []
      for idx in indices {
        match self.get_nested_node(idx) {
          Some(node) => out.push(node)
          None => ()
        }
      }
      Some(out)
    }
    _ => None
  }
}

///|
pub fn RelatedRecord::get_child_one(
  self : RelatedRecord,
  parent : HydratedNode,
  key : String,
) -> HydratedNode? {
  match parent.links.get(key) {
    Some(HydratedNodeLinks::One(Some(idx))) => self.get_nested_node(idx)
    _ => None
  }
}

///|
pub fn RelatedRecord::get_child_many(
  self : RelatedRecord,
  parent : HydratedNode,
  key : String,
) -> Array[HydratedNode]? {
  match parent.links.get(key) {
    Some(HydratedNodeLinks::Many(indices)) => {
      let out : Array[HydratedNode] = []
      for idx in indices {
        match self.get_nested_node(idx) {
          Some(node) => out.push(node)
          None => ()
        }
      }
      Some(out)
    }
    _ => None
  }
}

///|
pub fn RelatedRecord::clone(self : RelatedRecord) -> RelatedRecord {
  let copy : Map[String, @driver.SqlValue] = Map([])
  self.fields.each(fn(k, v) { copy.set(k, v) })
  let copy_nodes = self.nested_nodes.map(fn(n) { n.clone() })
  let copy_links : Map[String, HydratedNodeLinks] = Map([])
  self.nested_links.each(fn(k, v) {
    copy_links.set(k, clone_hydrated_node_links(v))
  })
  { fields: copy, nested_nodes: copy_nodes, nested_links: copy_links, }
}

///|
/// Hydrated relation payload attached to a queried `Record`.
#derive(Eq, Debug)
pub(all) enum HydratedRelation {
  One(RelatedRecord?)
  Many(Array[RelatedRecord])
}

///|
fn clone_hydrated_relation(rel : HydratedRelation) -> HydratedRelation {
  match rel {
    HydratedRelation::One(opt) =>
      HydratedRelation::One(opt.map(fn(r) { r.clone() }))
    HydratedRelation::Many(items) =>
      HydratedRelation::Many(items.map(fn(r) { r.clone() }))
  }
}

///|
/// Logical entity record represented as scalar field values plus optional hydrated relations.
#derive(Eq, Debug)
pub(all) struct Record {
  fields : Map[String, @driver.SqlValue]
  relations : Map[String, HydratedRelation]
}

///|
pub fn Record::new(
  fields~ : Map[String, @driver.SqlValue] = Map([]),
  relations~ : Map[String, HydratedRelation] = Map([]),
) -> Record {
  { fields, relations, }
}

///|
pub fn Record::get(self : Record, key : String) -> @driver.SqlValue? {
  self.fields.get(key)
}

///|
pub fn Record::get_relation(self : Record, key : String) -> HydratedRelation? {
  self.relations.get(key)
}

///|
pub fn Record::get_related_one(self : Record, key : String) -> RelatedRecord? {
  match self.relations.get(key) {
    Some(HydratedRelation::One(rec)) => rec
    _ => None
  }
}

///|
pub fn Record::get_related_many(
  self : Record,
  key : String,
) -> Array[RelatedRecord]? {
  match self.relations.get(key) {
    Some(HydratedRelation::Many(recs)) => Some(recs)
    _ => None
  }
}

///|
pub fn Record::id(self : Record) -> String? {
  match self.fields.get("id") {
    Some(@driver.SqlValue::Text(s)) => Some(s)
    Some(@driver.SqlValue::Int(i)) => Some(i.to_string())
    _ => None
  }
}

///|
pub fn Record::clone(self : Record) -> Record {
  let copy_fields : Map[String, @driver.SqlValue] = Map([])
  self.fields.each(fn(k, v) { copy_fields.set(k, v) })
  let copy_rels : Map[String, HydratedRelation] = Map([])
  self.relations.each(fn(k, v) { copy_rels.set(k, clone_hydrated_relation(v)) })
  { fields: copy_fields, relations: copy_rels, }
}

///|
/// Mutation event emitted by `ERStorage` write operations with exact before/after snapshots.
#derive(Eq, Debug)
pub(all) struct RecordMutationEvent {
  kind : @core.MutationEventKind
  record_name : String
  record_id : String
  record : Record?
  old_record : Record?
  changed_keys : Array[String]
}

///|
pub fn RecordMutationEvent::new(
  kind~ : @core.MutationEventKind,
  record_name~ : String,
  record_id~ : String,
  record~ : Record? = None,
  old_record~ : Record? = None,
  changed_keys~ : Array[String] = [],
) -> RecordMutationEvent {
  { kind, record_name, record_id, record, old_record, changed_keys, }
}

///|
/// Comparison operator for column-to-column `MatchExp::FieldRef` predicates.
#derive(Eq, Debug)
pub(all) enum FieldRefOp {
  Eq
  Ne
  Gt
  Gte
  Lt
  Lte
}

///|
/// Sort direction for `OrderBy`.
#derive(Eq, Debug)
pub(all) enum SortDirection {
  Asc
  Desc
}

///|
/// Explicit cross-dialect `NULLS` ordering for `OrderBy`.
#derive(Eq, Debug)
pub(all) enum NullsOrder {
  NullsFirst
  NullsLast
}

///|
/// Vector distance metric for PostgreSQL `pgvector` distance ordering (`OrderByExpr::Distance`),
/// unified as a type alias to `@core.VectorMetric`.
pub type DistanceMetric = @core.VectorMetric

///|
/// PostgreSQL `pgvector` HNSW iterative scan mode (`SET LOCAL hnsw.iterative_scan = ...`)
/// to prevent post-filtering recall cliffs on low-selectivity `WHERE` predicates.
/// Safely ignored on SQLite.
#derive(Eq, Debug)
pub(all) enum HnswIterativeScan {
  Off
  RelaxedOrder
  StrictOrder
}

///|
/// Ordering expression supporting standard scalar/to-one property paths and
/// PostgreSQL parameterized vector distance expressions.
#derive(Eq, Debug)
pub(all) enum OrderByExpr {
  Property(String)
  Distance(
    property~ : String,
    vector~ : Array[Double],
    metric~ : DistanceMetric,
  )
}

///|
/// Single ordering clause for `Modifier.order_by`.
#derive(Eq, Debug)
pub(all) struct OrderBy {
  property : String
  expr : OrderByExpr
  direction : SortDirection
  nulls : NullsOrder?
}

///|
pub fn OrderBy::asc(property : String, nulls~ : NullsOrder? = None) -> OrderBy {
  {
    property,
    expr: OrderByExpr::Property(property),
    direction: SortDirection::Asc,
    nulls,
  }
}

///|
pub fn OrderBy::desc(property : String, nulls~ : NullsOrder? = None) -> OrderBy {
  {
    property,
    expr: OrderByExpr::Property(property),
    direction: SortDirection::Desc,
    nulls,
  }
}

///|
pub fn OrderBy::by_expr(
  expr : OrderByExpr,
  direction~ : SortDirection = SortDirection::Asc,
  nulls~ : NullsOrder? = None,
) -> OrderBy {
  let property = match expr {
    OrderByExpr::Property(p) => p
    OrderByExpr::Distance(property~, ..) => property
  }
  { property, expr, direction, nulls, }
}

///|
pub fn OrderBy::distance(
  property : String,
  vector : Array[Double],
  metric~ : DistanceMetric = @core.VectorMetric::Cosine,
  direction~ : SortDirection = SortDirection::Asc,
  nulls~ : NullsOrder? = None,
) -> OrderBy {
  {
    property,
    expr: OrderByExpr::Distance(property~, vector~, metric~),
    direction,
    nulls,
  }
}

///|
/// Cross-dialect sorting and pagination modifier pushed down to SQL (`ORDER BY`, `LIMIT`, `OFFSET`).
#derive(Eq, Debug)
pub(all) struct Modifier {
  order_by : Array[OrderBy]
  limit : Int32?
  offset : Int32?
}

///|
pub fn Modifier::new(
  order_by~ : Array[OrderBy] = [],
  limit~ : Int32? = None,
  offset~ : Int32? = None,
) -> Modifier {
  { order_by, limit, offset, }
}

///|
/// Parameterized filter expression compiled to SQL `WHERE` clauses with strict Kleene 3-valued `NULL` semantics,
/// multi-hop dotted paths, column references, correlated `EXISTS`, relation link filters, and custom operators.
#derive(Debug)
pub(all) enum MatchExp {
  All
  Eq(String, @driver.SqlValue)
  Ne(String, @driver.SqlValue)
  Gt(String, @driver.SqlValue)
  Gte(String, @driver.SqlValue)
  Lt(String, @driver.SqlValue)
  Lte(String, @driver.SqlValue)
  IsNull(String)
  IsNotNull(String)
  In(String, Array[@driver.SqlValue])
  NotIn(String, Array[@driver.SqlValue])
  Like(String, String)
  NotLike(String, String)
  Contains(String, String)
  StartsWith(String, String)
  EndsWith(String, String)
  Between(String, @driver.SqlValue, @driver.SqlValue)
  FieldRef(String, FieldRefOp, String)
  RelationMatch(String, MatchExp)
  RelationLinkMatch(String, MatchExp, MatchExp)
  HierarchyMatch(
    parent_key~ : String,
    root_id~ : @driver.SqlValue,
    direction~ : @core.HierarchyDirection,
    include_self~ : Bool,
    max_depth~ : Int32,
  )
  Exists(
    target_entity~ : String,
    join_pairs~ : Array[@core.KeyEquiJoinPair],
    filter~ : MatchExp,
  )
  NotExists(
    target_entity~ : String,
    join_pairs~ : Array[@core.KeyEquiJoinPair],
    filter~ : MatchExp,
  )
  CustomOp(String, String, @driver.SqlValue)
  And(MatchExp, MatchExp)
  Or(MatchExp, MatchExp)
  Not(MatchExp)
}

///|
/// Lists of any length are compared, so not by going into both sides.
pub impl Eq for MatchExp with fn equal(self, other) {
  @joined.same(self, other, (left, right) => {
    match (left, right) {
      (All, All) => Some([])
      (Eq(a, b), Eq(c, d)) if a == c && b == d => Some([])
      (Ne(a, b), Ne(c, d)) if a == c && b == d => Some([])
      (Gt(a, b), Gt(c, d)) if a == c && b == d => Some([])
      (Gte(a, b), Gte(c, d)) if a == c && b == d => Some([])
      (Lt(a, b), Lt(c, d)) if a == c && b == d => Some([])
      (Lte(a, b), Lte(c, d)) if a == c && b == d => Some([])
      (In(a, b), In(c, d)) if a == c && b == d => Some([])
      (NotIn(a, b), NotIn(c, d)) if a == c && b == d => Some([])
      (Like(a, b), Like(c, d)) if a == c && b == d => Some([])
      (NotLike(a, b), NotLike(c, d)) if a == c && b == d => Some([])
      (Contains(a, b), Contains(c, d)) if a == c && b == d => Some([])
      (StartsWith(a, b), StartsWith(c, d)) if a == c && b == d => Some([])
      (EndsWith(a, b), EndsWith(c, d)) if a == c && b == d => Some([])
      (IsNull(a), IsNull(b)) if a == b => Some([])
      (IsNotNull(a), IsNotNull(b)) if a == b => Some([])
      (Between(a, b, c), Between(d, e, f)) if a == d && b == e && c == f =>
        Some([])
      (FieldRef(a, b, c), FieldRef(d, e, f)) if a == d && b == e && c == f =>
        Some([])
      (CustomOp(a, b, c), CustomOp(d, e, f)) if a == d && b == e && c == f =>
        Some([])
      (
        HierarchyMatch(
          parent_key=a,
          root_id=b,
          direction=c,
          include_self=d,
          max_depth=e,
        ),
        HierarchyMatch(
          parent_key=f,
          root_id=g,
          direction=h,
          include_self=i,
          max_depth=j,
        ),
      ) if a == f && b == g && c == h && d == i && e == j => Some([])
      (RelationMatch(a, b), RelationMatch(c, d)) if a == c => Some([(b, d)])
      (RelationLinkMatch(a, b, c), RelationLinkMatch(d, e, f)) if a == d =>
        Some([(c, f), (b, e)])
      (And(a, b), And(c, d)) => Some([(b, d), (a, c)])
      (Or(a, b), Or(c, d)) => Some([(b, d), (a, c)])
      (Not(a), Not(b)) => Some([(a, b)])
      (
        Exists(target_entity=a, join_pairs=b, filter=c),
        Exists(target_entity=d, join_pairs=e, filter=f),
      ) if a == d && b == e => Some([(c, f)])
      (
        NotExists(target_entity=a, join_pairs=b, filter=c),
        NotExists(target_entity=d, join_pairs=e, filter=f),
      ) if a == d && b == e => Some([(c, f)])
      _ => None
    }
  })
}

///|
/// The two sides of what is joined as `self` is, by `And` or by `Or`.
fn MatchExp::sides(self : MatchExp) -> (MatchExp) -> (MatchExp, MatchExp)? {
  match self {
    And(_, _) =>
      exp => if exp is And(left, right) { Some((left, right)) } else { None }
    Or(_, _) =>
      exp => if exp is Or(left, right) { Some((left, right)) } else { None }
    _ => _ => None
  }
}

///|
/// The conditions that `self` joins by its `And` or its `Or`, from the first to the
/// last, however long they are: a walk goes over them instead of into both sides.
/// Of any other it is `self` alone.
pub fn MatchExp::terms(self : MatchExp) -> Array[MatchExp] {
  @joined.terms(self, self.sides())
}

///|
/// What `term` makes of each of `terms`, put together by `join` in the shape
/// `self` has.
pub fn[T] MatchExp::fold_terms(
  self : MatchExp,
  term : (MatchExp) -> T raise?,
  join : (T, T) -> T raise?,
) -> T raise? {
  @joined.fold(self, self.sides(), term, join)
}

///|
/// `self`, with `terms` put together by halves if they are more than a database
/// goes into. It means the same.
pub fn MatchExp::leveled(self : MatchExp) -> MatchExp {
  let join = if self is And(_, _) {
    (left, right) => MatchExp::And(left, right)
  } else {
    (left, right) => MatchExp::Or(left, right)
  }
  @joined.leveled(self, self.sides(), join)
}

///|
pub fn MatchExp::hierarchy(
  parent_key~ : String,
  root_id~ : @driver.SqlValue,
  direction~ : @core.HierarchyDirection = @core.HierarchyDirection::Descendants,
  include_self~ : Bool = true,
  max_depth~ : Int32 = 64,
) -> MatchExp {
  MatchExp::HierarchyMatch(
    parent_key~,
    root_id~,
    direction~,
    include_self~,
    max_depth~,
  )
}

///|
pub fn MatchExp::exists(
  target_entity~ : String,
  join_pairs~ : Array[@core.KeyEquiJoinPair],
  filter~ : MatchExp = MatchExp::All,
) -> MatchExp {
  MatchExp::Exists(target_entity~, join_pairs~, filter~)
}

///|
pub fn MatchExp::not_exists(
  target_entity~ : String,
  join_pairs~ : Array[@core.KeyEquiJoinPair],
  filter~ : MatchExp = MatchExp::All,
) -> MatchExp {
  MatchExp::NotExists(target_entity~, join_pairs~, filter~)
}

///|
/// Arena node describing a nested (2nd-hop or deeper) relation query inside `RelationQuery.sub_nodes`.
#derive(Eq, Debug)
pub(all) struct NestedRelationQueryNode {
  property : String
  fields : Array[String]
  match_exp : MatchExp
  modifier : Modifier?
  child_indices : Array[Int32]
}

///|
pub fn NestedRelationQueryNode::new(
  property : String,
  fields~ : Array[String] = ["*"],
  match_exp~ : MatchExp = MatchExp::All,
  modifier~ : Modifier? = None,
  child_indices~ : Array[Int32] = [],
) -> NestedRelationQueryNode {
  { property, fields, match_exp, modifier, child_indices, }
}

///|
/// Relation hydration descriptor inside `AttributeQuery::Tree`, supporting arbitrary-depth
/// nested queries via an acyclic Arena (`sub_nodes` + `child_indices`) and per-parent `Modifier`.
#derive(Eq, Debug)
pub(all) struct RelationQuery {
  property : String
  fields : Array[String]
  match_exp : MatchExp
  modifier : Modifier?
  sub_nodes : Array[NestedRelationQueryNode]
  child_indices : Array[Int32]
}

///|
pub fn RelationQuery::new(
  property : String,
  fields~ : Array[String] = ["*"],
  match_exp~ : MatchExp = MatchExp::All,
  modifier~ : Modifier? = None,
  sub_nodes~ : Array[NestedRelationQueryNode] = [],
  child_indices~ : Array[Int32] = [],
) -> RelationQuery {
  { property, fields, match_exp, modifier, sub_nodes, child_indices, }
}

///|
/// Appends a nested node to `self.sub_nodes` without attaching it to the root `child_indices`,
/// returning its Arena index for bottom-up tree construction.
pub fn RelationQuery::add_sub_node(
  self : RelationQuery,
  node : NestedRelationQueryNode,
) -> Int32 {
  let idx = self.sub_nodes.length()
  self.sub_nodes.push(node)
  idx
}

///|
/// Appends a 2nd-hop child relation node directly under this `RelationQuery`, returning its Arena index.
pub fn RelationQuery::add_child(
  self : RelationQuery,
  node : NestedRelationQueryNode,
) -> Int32 {
  let idx = self.sub_nodes.length()
  self.sub_nodes.push(node)
  self.child_indices.push(idx)
  idx
}

///|
/// Appends a deeper child relation node under `self.sub_nodes[parent_index]`, returning its Arena index.
pub fn RelationQuery::add_nested_child(
  self : RelationQuery,
  parent_index : Int32,
  node : NestedRelationQueryNode,
) -> Int32 raise StorageError {
  if parent_index < 0 || parent_index >= self.sub_nodes.length() {
    raise StorageError::InvalidQuery(
      "RelationQuery::add_nested_child invalid parent_index " +
      parent_index.to_string(),
    )
  }
  let idx = self.sub_nodes.length()
  self.sub_nodes.push(node)
  self.sub_nodes[parent_index].child_indices.push(idx)
  idx
}

///|
/// Projection and multi-level relation hydration selector for entity queries.
#derive(Eq, Debug)
pub(all) enum AttributeQuery {
  All
  Fields(Array[String])
  Tree(fields~ : Array[String], relations~ : Array[RelationQuery])
}

///|
/// Specifies how a single relation endpoint is bound, created, rebound, or unlinked
/// during `create_with_relations*` or `update_with_relations*`.
#derive(Eq, Debug)
pub(all) enum RelationWriteOp {
  LinkId(id~ : String, properties~ : Map[String, @driver.SqlValue])
  LinkManyIds(Array[(String, Map[String, @driver.SqlValue])])
  CreateNested(node_index~ : Int32, properties~ : Map[String, @driver.SqlValue])
  CreateNestedMany(Array[(Int32, Map[String, @driver.SqlValue])])
  Unlink
}

///|
pub fn RelationWriteOp::link(
  id : String,
  properties~ : Map[String, @driver.SqlValue] = Map([]),
) -> RelationWriteOp {
  RelationWriteOp::LinkId(id~, properties~)
}

///|
pub fn RelationWriteOp::link_many(ids : Array[String]) -> RelationWriteOp {
  RelationWriteOp::LinkManyIds(ids.map(fn(id) { (id, Map([])) }))
}

///|
pub fn RelationWriteOp::link_many_with_props(
  entries : Array[(String, Map[String, @driver.SqlValue])],
) -> RelationWriteOp {
  RelationWriteOp::LinkManyIds(entries)
}

///|
pub fn RelationWriteOp::create_nested(
  node_index : Int32,
  properties~ : Map[String, @driver.SqlValue] = Map([]),
) -> RelationWriteOp {
  RelationWriteOp::CreateNested(node_index~, properties~)
}

///|
pub fn RelationWriteOp::create_nested_many(
  entries : Array[(Int32, Map[String, @driver.SqlValue])],
) -> RelationWriteOp {
  RelationWriteOp::CreateNestedMany(entries)
}

///|
/// A single node in an acyclic Arena-encoded nested entity write tree.
#derive(Eq, Debug)
pub(all) struct NestedWriteNode {
  fields : Map[String, @driver.SqlValue]
  relations : Map[String, RelationWriteOp]
}

///|
pub fn NestedWriteNode::new(
  fields~ : Map[String, @driver.SqlValue] = Map([]),
  relations~ : Map[String, RelationWriteOp] = Map([]),
) -> NestedWriteNode {
  { fields, relations, }
}

///|
/// Acyclic Arena representation of an entity create/update payload with arbitrary-depth nested relations.
#derive(Eq, Debug)
pub(all) struct WriteWithRelations {
  fields : Map[String, @driver.SqlValue]
  relations : Map[String, RelationWriteOp]
  nested_nodes : Array[NestedWriteNode]
}

///|
pub fn WriteWithRelations::new(
  fields~ : Map[String, @driver.SqlValue] = Map([]),
  relations~ : Map[String, RelationWriteOp] = Map([]),
  nested_nodes~ : Array[NestedWriteNode] = [],
) -> WriteWithRelations {
  { fields, relations, nested_nodes, }
}

///|
pub fn WriteWithRelations::add_nested(
  self : WriteWithRelations,
  node : NestedWriteNode,
) -> Int32 {
  let idx = self.nested_nodes.length()
  self.nested_nodes.push(node)
  idx
}

///|
/// Controls how `ERStorage::update*` reads pre-mutation row state (`old_record`):
/// - `FullSnapshot`: always pre-selects full rows and computes exact diff `changed_keys`
///   and full `old_record` (the default of `ERStorage::update` and `update_in_tx`).
/// - `PlanDriven`: consults `CompiledSchemaPlan` Pass 3 (`live_old_columns` and
///   `requires_full_old_record_snapshot`) to push down a single blind set-level
///   `UPDATE ... RETURNING` (0 pre-SELECTs) whenever safe, or project only the minimal
///   live column set when partial old values are needed.
#derive(Eq, Debug)
pub(all) enum UpdateOldRecordPolicy {
  FullSnapshot
  PlanDriven
}

///|
/// Row-level locking mode for transactional reads (`find_in_tx` / `find_one_in_tx`).
/// Compiles to `FOR UPDATE`, `FOR SHARE`, or `FOR UPDATE SKIP LOCKED` on PostgreSQL,
/// and is safely ignored on SQLite per `DriverCapability`.
#derive(Eq, Debug)
pub(all) enum RowLockMode {
  None
  ForUpdate
  ForShare
  ForUpdateSkipLocked
}

///|
/// Outcome of an atomic conditional multi-column compare-and-set update (`compare_and_set_record_in_tx`).
#derive(Eq, Debug)
pub(all) enum CasUpdateOutcome {
  Applied(Record)
  NotFound
  StateMismatch(actual~ : @driver.SqlValue)
  VersionMismatch(actual~ : @driver.SqlValue)
  FenceMismatch(actual~ : @driver.SqlValue)
}

///|
/// Outcome of a natural-key atomic upsert (`upsert_by_key_in_tx`).
#derive(Eq, Debug)
pub(all) enum UpsertOutcome {
  Inserted(Record)
  Updated(Record)
  Unchanged(Record)
}

///|
/// Aggregate function applied to a column or group in `AggregateMetric`.
#derive(Eq, Debug)
pub(all) enum AggregateOp {
  CountAll
  Count(String)
  CountDistinct(String)
  Sum(String)
  Min(String)
  Max(String)
  Avg(String)
}

///|
/// Named aggregate output metric for `AggregateRequest`.
#derive(Eq, Debug)
pub(all) struct AggregateMetric {
  alias_name : String
  op : AggregateOp
}

///|
pub fn AggregateMetric::count_all(
  alias_name~ : String = "count",
) -> AggregateMetric {
  { alias_name, op: AggregateOp::CountAll, }
}

///|
pub fn AggregateMetric::count(
  alias_name : String,
  property : String,
) -> AggregateMetric {
  { alias_name, op: AggregateOp::Count(property), }
}

///|
pub fn AggregateMetric::count_distinct(
  alias_name : String,
  property : String,
) -> AggregateMetric {
  { alias_name, op: AggregateOp::CountDistinct(property), }
}

///|
pub fn AggregateMetric::sum(
  alias_name : String,
  property : String,
) -> AggregateMetric {
  { alias_name, op: AggregateOp::Sum(property), }
}

///|
pub fn AggregateMetric::min(
  alias_name : String,
  property : String,
) -> AggregateMetric {
  { alias_name, op: AggregateOp::Min(property), }
}

///|
pub fn AggregateMetric::max(
  alias_name : String,
  property : String,
) -> AggregateMetric {
  { alias_name, op: AggregateOp::Max(property), }
}

///|
pub fn AggregateMetric::avg(
  alias_name : String,
  property : String,
) -> AggregateMetric {
  { alias_name, op: AggregateOp::Avg(property), }
}

///|
/// Predicate over aggregate output aliases or grouped columns compiled to SQL `HAVING`.
#derive(Debug)
pub(all) enum HavingExp {
  Eq(String, @driver.SqlValue)
  Ne(String, @driver.SqlValue)
  Gt(String, @driver.SqlValue)
  Gte(String, @driver.SqlValue)
  Lt(String, @driver.SqlValue)
  Lte(String, @driver.SqlValue)
  IsNull(String)
  IsNotNull(String)
  And(HavingExp, HavingExp)
  Or(HavingExp, HavingExp)
  Not(HavingExp)
}

///|
/// Lists of any length are compared, so not by going into both sides.
pub impl Eq for HavingExp with fn equal(self, other) {
  @joined.same(self, other, (left, right) => {
    match (left, right) {
      (Eq(a, b), Eq(c, d)) if a == c && b == d => Some([])
      (Ne(a, b), Ne(c, d)) if a == c && b == d => Some([])
      (Gt(a, b), Gt(c, d)) if a == c && b == d => Some([])
      (Gte(a, b), Gte(c, d)) if a == c && b == d => Some([])
      (Lt(a, b), Lt(c, d)) if a == c && b == d => Some([])
      (Lte(a, b), Lte(c, d)) if a == c && b == d => Some([])
      (IsNull(a), IsNull(b)) if a == b => Some([])
      (IsNotNull(a), IsNotNull(b)) if a == b => Some([])
      (And(a, b), And(c, d)) => Some([(b, d), (a, c)])
      (Or(a, b), Or(c, d)) => Some([(b, d), (a, c)])
      (Not(a), Not(b)) => Some([(a, b)])
      _ => None
    }
  })
}

///|
/// The two sides of what is joined as `self` is, by `And` or by `Or`.
fn HavingExp::sides(self : HavingExp) -> (HavingExp) -> (HavingExp, HavingExp)? {
  match self {
    And(_, _) =>
      exp => if exp is And(left, right) { Some((left, right)) } else { None }
    Or(_, _) =>
      exp => if exp is Or(left, right) { Some((left, right)) } else { None }
    _ => _ => None
  }
}

///|
/// What `term` makes of each condition that `self` joins, put together by `join`
/// in the shape `self` has.
fn[T] HavingExp::fold_terms(
  self : HavingExp,
  term : (HavingExp) -> T raise?,
  join : (T, T) -> T raise?,
) -> T raise? {
  @joined.fold(self, self.sides(), term, join)
}

///|
/// `self`, with `terms` put together by halves if they are more than a database
/// goes into. It means the same.
fn HavingExp::leveled(self : HavingExp) -> HavingExp {
  let join = if self is And(_, _) {
    (left, right) => HavingExp::And(left, right)
  } else {
    (left, right) => HavingExp::Or(left, right)
  }
  @joined.leveled(self, self.sides(), join)
}

///|
/// Declarative SQL `GROUP BY` + aggregate query request executed by `ERStorage::aggregate*`.
#derive(Eq, Debug)
pub(all) struct AggregateRequest {
  match_exp : MatchExp
  group_by : Array[String]
  metrics : Array[AggregateMetric]
  having : HavingExp?
  order_by : Array[OrderBy]
  limit : Int32?
  offset : Int32?
}

///|
pub fn AggregateRequest::new(
  match_exp~ : MatchExp = MatchExp::All,
  group_by~ : Array[String] = [],
  metrics~ : Array[AggregateMetric],
  having~ : HavingExp? = None,
  order_by~ : Array[OrderBy] = [],
  limit~ : Int32? = None,
  offset~ : Int32? = None,
) -> AggregateRequest {
  { match_exp, group_by, metrics, having, order_by, limit, offset, }
}

///|
/// Single grouped result row returned by `ERStorage::aggregate*`.
#derive(Eq, Debug)
pub(all) struct AggregateRow {
  group_keys : Map[String, @driver.SqlValue]
  metrics : Map[String, @driver.SqlValue]
}

///|
/// Pagination request mode for `ERStorage::find_page*`.
#derive(Eq, Debug)
pub(all) enum PageRequest {
  Offset(limit~ : Int32, offset~ : Int32)
  Keyset(limit~ : Int32, cursor~ : String?)
}

///|
/// Paginated query result returned by `ERStorage::find_page*`.
#derive(Eq, Debug)
pub(all) struct PageResult {
  items : Array[Record]
  total_count : Int64?
  next_cursor : String?
  has_more : Bool
}

///|
/// Declarative specification for cross-entity batch equi-join lookup hydration
/// (`ERStorage::hydrate_equi_joins` / `Controller::hydrate_lookups`), attaching
/// matched target records to each parent record's `relations[alias_name]` without
/// requiring a pre-declared physical `Relation`.
#derive(Eq, Debug)
pub(all) struct EquiJoinLookupSpec {
  alias_name : String
  target_entity : String
  join_pairs : Array[@core.KeyEquiJoinPair]
  fields : Array[String]
  filter : MatchExp
  many : Bool
  order_by : Array[OrderBy]
}

///|
pub fn EquiJoinLookupSpec::new(
  alias_name~ : String,
  target_entity~ : String,
  join_pairs~ : Array[@core.KeyEquiJoinPair],
  fields~ : Array[String] = ["*"],
  filter~ : MatchExp = MatchExp::All,
  many~ : Bool = false,
  order_by~ : Array[OrderBy] = [],
) -> EquiJoinLookupSpec {
  { alias_name, target_entity, join_pairs, fields, filter, many, order_by, }
}
