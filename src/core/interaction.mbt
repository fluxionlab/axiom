///|
/// System entity name used by `Controller` to persist dispatched interaction events.
pub let interaction_event_entity_name : String = "_InteractionEvent_"

///|
/// Action kind performed by an `Interaction`.
#derive(Eq, Debug)
pub(all) enum ActionKind {
  Create
  Update
  Delete
  Get
  Custom(String)
}

///|
/// Declarative action descriptor on an `Interaction`.
#derive(Eq, Debug)
pub(all) struct Action {
  name : String
  kind : ActionKind
}

///|
pub fn Action::new(
  name : String,
  kind~ : ActionKind = ActionKind::Custom("action"),
) -> Action {
  { name, kind, }
}

///|
/// Allowed logical type for a `PayloadItem`.
#derive(Eq, Debug)
pub(all) enum PayloadItemType {
  Scalar(ScalarType)
  EntityRef(String)
  RelationRef(String)
}

///|
/// Single field declaration inside an `Interaction`'s `Payload`.
#derive(Eq, Debug)
pub(all) struct PayloadItem {
  name : String
  item_type : PayloadItemType
  is_ref : Bool
  required : Bool
  is_collection : Bool
  sensitivity : FieldSensitivity
  storage_mode : StorageMode
}

///|
pub fn PayloadItem::new(
  name : String,
  item_type : PayloadItemType,
  is_ref~ : Bool = false,
  required~ : Bool = false,
  is_collection~ : Bool = false,
  sensitivity~ : FieldSensitivity = FieldSensitivity::Public,
  storage_mode~ : StorageMode = StorageMode::Inline,
) -> PayloadItem {
  {
    name,
    item_type,
    is_ref,
    required,
    is_collection,
    sensitivity,
    storage_mode,
  }
}

///|
/// Declarative payload schema for an `Interaction`.
#derive(Eq, Debug)
pub(all) struct Payload {
  items : ReadOnlyArray[PayloadItem]
}

///|
pub fn Payload::new(items : ArrayView[PayloadItem]) -> Payload {
  { items: ReadOnlyArray::from_array(items), }
}

///|
/// Lock acquisition mode for `AdmissionSnapshot`.
#derive(Eq, Debug)
pub(all) enum AdmissionLockMode {
  RecordLock(
    record_name~ : String,
    id_path~ : String,
    attribute_query~ : ReadOnlyArray[String],
  )
  MatchLock(
    record_name~ : String,
    match_exp~ : BoolExp,
    attribute_query~ : ReadOnlyArray[String],
  )
  HierarchyLock(
    record_name~ : String,
    parent_key~ : String,
    root_id_path~ : String,
    direction~ : HierarchyDirection,
    include_self~ : Bool,
    max_depth~ : Int32,
    attribute_query~ : ReadOnlyArray[String],
  )
  RelatedRecordLock(
    child_record_name~ : String,
    child_id_path~ : String,
    foreign_key_field~ : String,
    parent_record_name~ : String,
    child_attribute_query~ : ReadOnlyArray[String],
    parent_attribute_query~ : ReadOnlyArray[String],
  )
}

///|
/// Convenience constructor for runtime-dynamic recursive hierarchy subtree locking.
pub fn AdmissionLockMode::hierarchy_lock(
  record_name~ : String,
  parent_key~ : String,
  root_id_path~ : String,
  direction~ : HierarchyDirection = HierarchyDirection::Descendants,
  include_self~ : Bool = true,
  max_depth~ : Int32 = 64,
  attribute_query~ : ArrayView[String] = [],
) -> AdmissionLockMode {
  AdmissionLockMode::HierarchyLock(
    record_name~,
    parent_key~,
    root_id_path~,
    direction~,
    include_self~,
    max_depth~,
    attribute_query=ReadOnlyArray::from_array(attribute_query),
  )
}

///|
/// Convenience constructor for deadlock-free foreign-key related parent/child admission locking.
pub fn AdmissionLockMode::related_record_lock(
  child_record_name~ : String,
  child_id_path~ : String,
  foreign_key_field~ : String,
  parent_record_name~ : String,
  child_attribute_query~ : ArrayView[String] = [],
  parent_attribute_query~ : ArrayView[String] = [],
) -> AdmissionLockMode {
  AdmissionLockMode::RelatedRecordLock(
    child_record_name~,
    child_id_path~,
    foreign_key_field~,
    parent_record_name~,
    child_attribute_query=ReadOnlyArray::from_array(child_attribute_query),
    parent_attribute_query=ReadOnlyArray::from_array(parent_attribute_query),
  )
}

///|
/// Declarative admission snapshot locking policy executed before condition guards run.
#derive(Eq, Debug)
pub(all) struct AdmissionSnapshot {
  locks : ReadOnlyArray[AdmissionLockMode]
  seal_before_conditions : Bool
}

///|
pub fn AdmissionSnapshot::new(
  locks : ArrayView[AdmissionLockMode],
  seal_before_conditions~ : Bool = true,
) -> AdmissionSnapshot {
  { locks: ReadOnlyArray::from_array(locks), seal_before_conditions, }
}

///|
/// Declarative single-row existence and ownership guard evaluated against the
/// sealed `AdmissionSnapshotView` prior to predicate and custom handler checks.
#derive(Eq, Debug)
pub(all) struct RecordGuardSpec {
  record_name : String
  id_path : String
  not_found_code : String?
  owner_field : String?
  forbidden_code : String?
}

///|
pub fn RecordGuardSpec::new(
  record_name~ : String,
  id_path~ : String,
  not_found_code~ : String? = None,
  owner_field~ : String? = None,
  forbidden_code~ : String? = None,
) -> RecordGuardSpec {
  { record_name, id_path, not_found_code, owner_field, forbidden_code, }
}

///|
/// Single declarative admission guard condition.
#derive(Eq, Debug)
pub(all) struct Condition {
  name : String
  predicate : BoolExp?
  handler_name : String?
  admission_snapshot : AdmissionSnapshot?
  violation_code : String?
  record_guard : RecordGuardSpec?
  status_hint : Int32?
}

///|
pub fn Condition::new(
  name : String,
  predicate~ : BoolExp? = None,
  handler_name~ : String? = None,
  admission_snapshot~ : AdmissionSnapshot? = None,
  violation_code~ : String? = None,
  record_guard~ : RecordGuardSpec? = None,
  status_hint~ : Int32? = None,
) -> Condition {
  {
    name,
    predicate,
    handler_name,
    admission_snapshot,
    violation_code,
    record_guard,
    status_hint,
  }
}

///|
/// Convenience constructor for a declarative single-row existence/ownership guard
/// condition with an auto-generated covering `AdmissionLockMode::RecordLock`.
pub fn Condition::record_guard(
  name~ : String,
  record_name~ : String,
  id_path~ : String,
  not_found_code~ : String? = None,
  owner_field~ : String? = None,
  forbidden_code~ : String? = None,
  status_hint~ : Int32? = None,
  extra_locks~ : ArrayView[AdmissionLockMode] = [],
) -> Condition {
  let attrs : Array[String] = ["id"]
  match owner_field {
    Some(f) if f.length() > 0 && f != "id" => attrs.push(f)
    _ => ()
  }
  let locks : Array[AdmissionLockMode] = [
    AdmissionLockMode::RecordLock(
      record_name~,
      id_path~,
      attribute_query=ReadOnlyArray::from_array(attrs),
    ),
  ]
  for lock in extra_locks {
    locks.push(lock)
  }
  Condition::new(
    name,
    admission_snapshot=Some(AdmissionSnapshot::new(locks)),
    record_guard=Some(
      RecordGuardSpec::new(
        record_name~,
        id_path~,
        not_found_code~,
        owner_field~,
        forbidden_code~,
      ),
    ),
    status_hint~,
  )
}

///|
/// Composable boolean tree of admission guard `Condition`s.
#derive(Debug)
pub(all) enum Conditions {
  Single(Condition)
  And(Conditions, Conditions)
  Or(Conditions, Conditions)
  Not(Conditions)
}

///|
/// Lists of any length are compared, so not by going into both sides.
pub impl Eq for Conditions with fn equal(self, other) {
  @joined.same(self, other, (left, right) => {
    match (left, right) {
      (Single(a), Single(b)) if a == b => Some([])
      (And(a, b), And(c, d)) => Some([(b, d), (a, c)])
      (Or(a, b), Or(c, d)) => Some([(b, d), (a, c)])
      (Not(a), Not(b)) => Some([(a, b)])
      _ => None
    }
  })
}

///|
/// The two sides of what is joined as `self` is, by `And` or by `Or`.
fn Conditions::sides(
  self : Conditions,
) -> (Conditions) -> (Conditions, Conditions)? {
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
pub fn Conditions::terms(self : Conditions) -> Array[Conditions] {
  @joined.terms(self, self.sides())
}

///|
/// What `term` makes of each of `terms`, put together by `join` in the shape
/// `self` has.
pub fn[T] Conditions::fold_terms(
  self : Conditions,
  term : (Conditions) -> T raise?,
  join : (T, T) -> T raise?,
) -> T raise? {
  @joined.fold(self, self.sides(), term, join)
}

///|
pub fn Conditions::single(condition : Condition) -> Conditions {
  Conditions::Single(condition)
}

///|
pub fn Conditions::and_(lhs : Conditions, rhs : Conditions) -> Conditions {
  Conditions::And(lhs, rhs)
}

///|
pub fn Conditions::or_(lhs : Conditions, rhs : Conditions) -> Conditions {
  Conditions::Or(lhs, rhs)
}

///|
pub fn Conditions::not_(inner : Conditions) -> Conditions {
  Conditions::Not(inner)
}

///|
/// Declarative read policy attached to `Data` on a read interaction. It applies
/// alike to an entity, a relation and a view of either. `Schema::compile`
/// refuses a policy that no read can apply.
///
/// Which rows a caller may see is for `match_exp` alone to say. The policy is
/// one of the rows of `Data`: what a caller reaches from them by the relations
/// of a `Tree` query is not kept to it, even where that is the same record.
#derive(Eq, Debug)
pub(all) struct DataPolicy {
  /// The rows that are returned. On a relation a path is one of its own
  /// columns, `source_id`, `target_id`, or `source.…` and `target.…` for the
  /// records at its ends.
  match_exp : BoolExp?
  /// The columns that are returned; none, `*` and `<record>.*` stand for all.
  /// It does not keep a caller from filtering or ordering by the others, and so
  /// from inferring them. A column that is not to be inferred is `Secret`.
  attribute_query : ReadOnlyArray[String]
  /// The order and how many rows; see `DataPolicy::read_modifier`. None of it
  /// is a permission: a caller can ask for another `orderBy` or `offset`, and
  /// so read in turn all rows that `match_exp` lets through.
  modifier : JsonLiteral?
}

///|
pub fn DataPolicy::new(
  match_exp~ : BoolExp? = None,
  attribute_query~ : ArrayView[String] = [],
  modifier~ : Json? = None,
) -> DataPolicy {
  {
    match_exp,
    attribute_query: ReadOnlyArray::from_array(attribute_query),
    modifier: modifier.map(JsonLiteral::new),
  }
}

///|
/// Declarative data target and read guard specification for an `Interaction`.
#derive(Eq, Debug)
pub(all) struct Data {
  record_name : String
  policy : DataPolicy?
}

///|
pub fn Data::new(record_name : String, policy~ : DataPolicy? = None) -> Data {
  { record_name, policy, }
}

///|
/// What `Interaction.auto_erase_subject` does with the rows of the subject: they are deleted.
#derive(Eq, Debug)
pub(all) enum AutoEraseMode {
  Erase
}

///|
/// Declarative same-transaction tail-phase subject PII erasure specification attached to an `Interaction`.
/// Executes atomically in the interaction's database transaction after action writes and reactive
/// propagation, while external blob deletion stays strictly post-commit.
#derive(Eq, Debug)
pub(all) struct AutoEraseSubjectSpec {
  subject_kind : String
  subject_id_path : String
  mode : AutoEraseMode
}

///|
pub fn AutoEraseSubjectSpec::new(
  subject_kind~ : String,
  subject_id_path~ : String,
  mode~ : AutoEraseMode = AutoEraseMode::Erase,
) -> AutoEraseSubjectSpec {
  { subject_kind, subject_id_path, mode, }
}

///|
/// Declarative user/system interaction specification.
#derive(Eq, Debug)
pub(all) struct Interaction {
  name : String
  action : Action
  payload : Payload?
  conditions : Conditions?
  data : Data?
  admission_snapshot : AdmissionSnapshot?
  idempotency : IdempotencySpec?
  event_entity_name : String
  visibility : InteractionVisibility
  persistence : EventPersistence
  read_consistency : ReadConsistency
  auto_erase_subject : AutoEraseSubjectSpec?
}

///|
pub fn Interaction::new(
  name~ : String,
  action~ : Action,
  payload~ : Payload? = None,
  conditions~ : Conditions? = None,
  data~ : Data? = None,
  admission_snapshot~ : AdmissionSnapshot? = None,
  idempotency~ : IdempotencySpec? = None,
  event_entity_name~ : String = interaction_event_entity_name,
  visibility~ : InteractionVisibility = InteractionVisibility::Protected,
  persistence~ : EventPersistence = EventPersistence::Auto,
  read_consistency~ : ReadConsistency = ReadConsistency::Primary,
  auto_erase_subject~ : AutoEraseSubjectSpec? = None,
) -> Interaction {
  {
    name,
    action,
    payload,
    conditions,
    data,
    admission_snapshot,
    idempotency,
    event_entity_name,
    visibility,
    persistence,
    read_consistency,
    auto_erase_subject,
  }
}

///|
/// Convenience constructor for an explicitly `Public` interaction that requires no admission guard.
pub fn Interaction::public(
  name~ : String,
  action~ : Action,
  payload~ : Payload? = None,
  conditions~ : Conditions? = None,
  data~ : Data? = None,
  admission_snapshot~ : AdmissionSnapshot? = None,
  idempotency~ : IdempotencySpec? = None,
  event_entity_name~ : String = interaction_event_entity_name,
  persistence~ : EventPersistence = EventPersistence::Auto,
  read_consistency~ : ReadConsistency = ReadConsistency::Primary,
  auto_erase_subject~ : AutoEraseSubjectSpec? = None,
) -> Interaction {
  Interaction::new(
    name~,
    action~,
    payload~,
    conditions~,
    data~,
    admission_snapshot~,
    idempotency~,
    event_entity_name~,
    visibility=InteractionVisibility::Public,
    persistence~,
    read_consistency~,
    auto_erase_subject~,
  )
}

///|
/// Convenience constructor for an `Internal` interaction restricted to internal framework subsystems
/// (such as `_ScheduledTrigger_`) or callers presenting an explicit internal dispatch credential.
pub fn Interaction::internal(
  name~ : String,
  action~ : Action,
  payload~ : Payload? = None,
  conditions~ : Conditions? = None,
  data~ : Data? = None,
  admission_snapshot~ : AdmissionSnapshot? = None,
  idempotency~ : IdempotencySpec? = None,
  event_entity_name~ : String = interaction_event_entity_name,
  persistence~ : EventPersistence = EventPersistence::Auto,
  read_consistency~ : ReadConsistency = ReadConsistency::Primary,
  auto_erase_subject~ : AutoEraseSubjectSpec? = None,
) -> Interaction {
  Interaction::new(
    name~,
    action~,
    payload~,
    conditions~,
    data~,
    admission_snapshot~,
    idempotency~,
    event_entity_name~,
    visibility=InteractionVisibility::Internal,
    persistence~,
    read_consistency~,
    auto_erase_subject~,
  )
}
