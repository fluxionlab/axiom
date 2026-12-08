///|
/// Arena node index in a compiled `ActivityCall` graph (Perceus-safe, zero reference cycles).
#derive(Eq, Debug, Hash)
pub(all) struct NodeId {
  index : Int32
}

///|
/// Arena sequence index in a compiled `ActivityCall` graph.
#derive(Eq, Debug, Hash)
pub(all) struct SeqId {
  index : Int32
}

///|
/// Arena transfer edge index in a compiled `ActivityCall` graph.
#derive(Eq, Debug, Hash)
pub(all) struct TransferId {
  index : Int32
}

///|
/// Semantics for an `ActivityGroup` containing one or more child branch activities.
#derive(Eq, Debug)
pub(all) enum GroupKind {
  Any
  Every
  Race
}

///|
/// Returns the canonical lowercase string name of a `GroupKind`.
pub fn GroupKind::as_str(self : GroupKind) -> String {
  match self {
    Any => "any"
    Every => "every"
    Race => "race"
  }
}

///|
/// Control-flow gateway kinds supported by `Activity` workflows.
/// `Unconfigured` is rejected fail-fast during compilation.
#derive(Eq, Debug)
pub(all) enum GatewayKind {
  ExclusiveSplit
  ExclusiveJoin
  ParallelSplit
  ParallelJoin
  Unconfigured
}

///|
/// Returns the canonical lowercase string name of a `GatewayKind`.
pub fn GatewayKind::as_str(self : GatewayKind) -> String {
  match self {
    ExclusiveSplit => "exclusive_split"
    ExclusiveJoin => "exclusive_join"
    ParallelSplit => "parallel_split"
    ParallelJoin => "parallel_join"
    Unconfigured => "unconfigured"
  }
}

///|
/// Routing condition attached to a `Transfer` edge.
#derive(Eq, Debug)
pub(all) enum TransferCondition {
  Unconditional
  Predicate(@core.BoolExp)
  NamedGuard(String)
  DefaultBranch
}

///|
/// Immutable declarative gateway node inside an `Activity`.
#derive(Eq, Debug)
pub(all) struct Gateway {
  name : String
  kind : GatewayKind
}

///|
/// Constructs a `Gateway` declaration (defaults to `GatewayKind::Unconfigured`).
pub fn Gateway::new(
  name : String,
  kind~ : GatewayKind = GatewayKind::Unconfigured,
) -> Gateway {
  { name, kind, }
}

///|
/// Constructs an `ExclusiveSplit` gateway declaration.
pub fn Gateway::exclusive_split(name : String) -> Gateway {
  { name, kind: GatewayKind::ExclusiveSplit, }
}

///|
/// Constructs an `ExclusiveJoin` gateway declaration.
pub fn Gateway::exclusive_join(name : String) -> Gateway {
  { name, kind: GatewayKind::ExclusiveJoin, }
}

///|
/// Constructs a `ParallelSplit` gateway declaration.
pub fn Gateway::parallel_split(name : String) -> Gateway {
  { name, kind: GatewayKind::ParallelSplit, }
}

///|
/// Constructs a `ParallelJoin` gateway declaration.
pub fn Gateway::parallel_join(name : String) -> Gateway {
  { name, kind: GatewayKind::ParallelJoin, }
}

///|
/// Constructs an explicitly unconfigured `Gateway` (rejected at compile time).
pub fn Gateway::unconfigured(name : String) -> Gateway {
  { name, kind: GatewayKind::Unconfigured, }
}

///|
/// Immutable directed control-flow transfer edge between two peer nodes in an `Activity`.
#derive(Eq, Debug)
pub(all) struct Transfer {
  name : String
  source : String
  target : String
  condition : TransferCondition
}

///|
/// Constructs a `Transfer` edge declaration.
pub fn Transfer::new(
  name : String,
  source~ : String,
  target~ : String,
  condition~ : TransferCondition = TransferCondition::Unconditional,
) -> Transfer {
  { name, source, target, condition, }
}

///|
/// Constructs a conditional `Transfer` edge evaluated against `InteractionContext`.
pub fn Transfer::conditional(
  name : String,
  source~ : String,
  target~ : String,
  predicate~ : @core.BoolExp,
) -> Transfer {
  { name, source, target, condition: TransferCondition::Predicate(predicate), }
}

///|
/// Constructs a `Transfer` edge evaluated by a named guard callback registered on `ActivityManager`.
pub fn Transfer::guarded(
  name : String,
  source~ : String,
  target~ : String,
  guard_name~ : String,
) -> Transfer {
  {
    name,
    source,
    target,
    condition: TransferCondition::NamedGuard(guard_name),
  }
}

///|
/// Constructs a fallback default branch `Transfer` edge for an `ExclusiveSplit` gateway.
pub fn Transfer::default_branch(
  name : String,
  source~ : String,
  target~ : String,
) -> Transfer {
  { name, source, target, condition: TransferCondition::DefaultBranch, }
}

///|
/// Immutable declarative milestone/domain event descriptor attached to an `Activity`.
#derive(Eq, Debug)
pub(all) struct ActivityEvent {
  name : String
  description : String?
}

///|
/// Constructs an `ActivityEvent` declaration.
pub fn ActivityEvent::new(
  name : String,
  description~ : String? = None,
) -> ActivityEvent {
  { name, description, }
}

///|
/// Immutable declarative group node combining branch sub-activities with
/// `Any`, `Every`, or `Race` completion semantics.
#derive(Eq, Debug)
pub(all) struct ActivityGroup {
  name : String
  kind : GroupKind
  activities : Array[Activity]
}

///|
/// Constructs an `ActivityGroup` declaration.
pub fn ActivityGroup::new(
  name : String,
  kind~ : GroupKind,
  activities~ : Array[Activity],
) -> ActivityGroup {
  { name, kind, activities, }
}

///|
/// Constructs an `Any` (exclusive-choice pruning) `ActivityGroup`.
pub fn ActivityGroup::any(
  name : String,
  activities : Array[Activity],
) -> ActivityGroup {
  { name, kind: GroupKind::Any, activities, }
}

///|
/// Constructs an `Every` (all-branches join) `ActivityGroup`.
pub fn ActivityGroup::every(
  name : String,
  activities : Array[Activity],
) -> ActivityGroup {
  { name, kind: GroupKind::Every, activities, }
}

///|
/// Constructs a `Race` (first-branch-to-finish wins) `ActivityGroup`.
pub fn ActivityGroup::race(
  name : String,
  activities : Array[Activity],
) -> ActivityGroup {
  { name, kind: GroupKind::Race, activities, }
}

///|
/// Immutable declarative multi-step workflow definition.
/// Pure value type with no global mutable registry.
#derive(Eq, Debug)
pub(all) struct Activity {
  name : String
  uuid : String
  interactions : Array[@core.Interaction]
  groups : Array[ActivityGroup]
  gateways : Array[Gateway]
  transfers : Array[Transfer]
  events : Array[ActivityEvent]
}

///|
/// Constructs an immutable `Activity` declaration.
/// When `uuid` is omitted, a deterministic identifier `"activity:" + name` is assigned.
pub fn Activity::new(
  name : String,
  uuid~ : String? = None,
  interactions~ : Array[@core.Interaction] = [],
  groups~ : Array[ActivityGroup] = [],
  gateways~ : Array[Gateway] = [],
  transfers~ : Array[Transfer] = [],
  events~ : Array[ActivityEvent] = [],
) -> Activity {
  let resolved_uuid = match uuid {
    Some(u) => u
    None => "activity:" + name
  }
  {
    name,
    uuid: resolved_uuid,
    interactions,
    groups,
    gateways,
    transfers,
    events,
  }
}

///|
fn collect_interactions_rec(
  act : Activity,
  out : Array[@core.Interaction],
) -> Unit {
  for inter in act.interactions {
    out.push(inter)
  }
  for group in act.groups {
    for sub in group.activities {
      collect_interactions_rec(sub, out)
    }
  }
}

///|
/// Collects all `@core.Interaction` declarations across this `Activity` and any
/// nested `ActivityGroup` sub-activities in deterministic declaration order.
pub fn Activity::all_interactions(self : Activity) -> Array[@core.Interaction] {
  let out : Array[@core.Interaction] = []
  collect_interactions_rec(self, out)
  out
}
