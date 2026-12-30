///|
/// Hard compile-time upper bound on total synchronized cascade layers.
pub const MAX_COMPILED_CASCADE_LAYERS : Int32 = 64

///|
/// Static uniqueness cardinality mode distinguishing immediate immutable constraints
/// (`target_mult = One`, valid FK target and KeyedProjection FD key) from deferred
/// mutable constraints (`target_mult = Many`, intermediate duplicates permitted).
#derive(Eq, Debug)
pub(all) enum UniqueMode {
  ImmediateImmutable
  DeferredMutable
}

///|
/// First-class cascade graph trigger node: `Born(E) | Enters(E, state)`.
#derive(Eq, Hash, Compare, Debug)
pub(all) enum TriggerNode {
  Born(entity~ : String)
  Enters(entity~ : String, state~ : String)
}

///|
pub fn TriggerNode::entity(self : TriggerNode) -> String {
  match self {
    Born(entity~) | Enters(entity~, ..) => entity
  }
}

///|
pub fn TriggerNode::label(self : TriggerNode) -> String {
  match self {
    Born(entity~) => "Born(\{entity})"
    Enters(entity~, state~) => "Enters(\{entity}, \{state})"
  }
}

///|
/// Statically inferred PostgreSQL transaction isolation level for an interaction.
#derive(Eq, Debug)
pub(all) enum IsolationLevel {
  ReadCommitted
  Serializable
}

///|
/// Compile-time abstract multiplicity for causes and matched targets.
#derive(Eq, Hash, Compare, Debug)
pub(all) enum Multiplicity {
  One
  Many
}

///|
/// Classified unique constraint on an entity.
#derive(Eq, Debug)
pub(all) struct CompiledUniqueConstraint {
  name : String
  entity : String
  cols : ReadOnlyArray[String]
  is_symmetric : Bool
  partial_where : @ontology.Expr?
  mode : UniqueMode
}

///|
/// Synthesized secondary index specification for PostgreSQL 18 DDL.
#derive(Eq, Debug)
pub(all) struct CompiledIndexSpec {
  name : String
  entity : String
  cols : ReadOnlyArray[(String, @ontology.SortDir)]
  unique : Bool
  partial_where : String?
  vector_metric : @ontology.VectorMetric?
  reason : String
}

///|
/// Compiled Graph 1 (column-level acyclic derived dependency graph and full transitive closure).
#derive(Eq, Debug)
pub(all) struct DerivedGraphPlan {
  topo_order : ReadOnlyArray[@ontology.ColRef]
  direct_deps : ReadOnlyArray[
    (@ontology.ColRef, ReadOnlyArray[@ontology.ColRef]),
  ]
  transitive_closure : ReadOnlyArray[
    (@ontology.ColRef, ReadOnlyArray[@ontology.ColRef]),
  ]
}

///|
/// Returns the full multi-hop transitive derived closure `F(w)` for column `w`.
pub fn DerivedGraphPlan::closure_of(
  self : DerivedGraphPlan,
  col : @ontology.ColRef,
) -> ReadOnlyArray[@ontology.ColRef] {
  for entry in self.transitive_closure {
    if entry.0 == col {
      return entry.1
    }
  }
  ReadOnlyArray::from_array([])
}

///|
/// Compiled Graph 2 SCC metadata (common root, inductive bound `B_0(S)`, internal fan-out flag).
#derive(Eq, Debug)
pub(all) struct CascadeSccInfo {
  scc_id : Int32
  nodes : ReadOnlyArray[TriggerNode]
  is_nontrivial : Bool
  common_root : String?
  layer_bound : Int32
  has_intra_down : Bool
}

///|
/// Compiled Graph 2 cascade plan.
#derive(Eq, Debug)
pub(all) struct CascadeGraphPlan {
  max_layers : Int32
  sccs : ReadOnlyArray[CascadeSccInfo]
  total_static_checks_visited : Int32
}

///|
/// Table-level lock/write precedence graph SCC (covers multi-table cycles AND single-table
/// self-referential reverse Lookup/IVM maintenance self-loops).
#derive(Eq, Debug)
pub(all) struct TableSccInfo {
  scc_id : Int32
  entities : ReadOnlyArray[String]
  has_self_reverse_loop : Bool
  advisory_gate_id : Int64?
}

///|
/// Compiled table-level lock/write precedence graph `G_tbl`.
#derive(Eq, Debug)
pub(all) struct TableWriteGraphPlan {
  entity_lock_order : ReadOnlyArray[(String, Int32)]
  sccs : ReadOnlyArray[TableSccInfo]
}

///|
/// A connected collision component within an abstract cascade layer.
#derive(Eq, Debug)
pub(all) struct LayerCollisionGroup {
  decl_names : ReadOnlyArray[String]
  exempt_pure_add : Bool
  exempt_shared_transition : Bool
  requires_fold : Bool
}

///|
/// Abstract per-layer execution structure consumed by `src/sql_compiler` and `src/engine`.
#derive(Eq, Debug)
pub(all) struct CompiledLayerPlan {
  layer_index : Int32
  active_decl_names : ReadOnlyArray[String]
  collision_groups : ReadOnlyArray[LayerCollisionGroup]
  fold_entities : ReadOnlyArray[String]
  set_entities : ReadOnlyArray[String]
  mixed_fold_set_entities : ReadOnlyArray[String]
  has_cross_table_war_cycle : Bool
  war_entity_order : ReadOnlyArray[String]
  lock_footprint : ReadOnlyArray[String]
}

///|
/// Per-interaction conflict-group table gate lock mode (`D-07.2`).
#derive(Eq, Debug)
pub(all) enum GroupGateMode {
  /// Single-anchor tree closed group with zero `Exclusive` interactions, zero root birth
  /// (`MatchBorn`/`MatchKeyOrBorn`), and zero child-row parent-anchor reverse lookups.
  NoGate
  /// Acquire `LOCK TABLE "_Gate_Group_<gate_id>" IN SHARE MODE` before snapshot.
  Shared(gate_id~ : Int64)
  /// Acquire `LOCK TABLE "_Gate_Group_<gate_id>" IN EXCLUSIVE MODE` before snapshot.
  Exclusive(gate_id~ : Int64)
}

///|
/// Static row-lock strength for an entity in `UnifiedPrelockSpec` (`D-07.4`).
/// `ReadCommitted` conflict groups strictly use exclusive row locks (`ForNoKeyUpdate` / `ForUpdate`),
/// never `FOR SHARE`.
#derive(Eq, Debug)
pub(all) enum PrelockStrength {
  ForNoKeyUpdate
  ForUpdate
}

///|
/// Static row-ID resolution source for a `UnifiedPrelockSpec` entry (`D-07.3`, `D-07.4`).
#derive(Eq, Debug)
pub(all) enum PrelockRowIdSource {
  /// Pure input expression (no dynamic row dependency; evaluated per batch item when `is_batch_arg=true`).
  ExprSource(expr~ : @ontology.Expr, is_batch_arg~ : Bool)
  /// Non-locking reverse lookup along immutable non-null FK hops from `child_entity` (matched by PK
  /// `child_id_expr`) up to the target anchor entity. Zero rows returned triggers `D-07.3` rollback
  /// and single-shot escalation to `EXCLUSIVE` group gate.
  ChildFkReverseLookup(
    child_entity~ : String,
    child_id_expr~ : @ontology.Expr,
    fk_hops~ : ReadOnlyArray[SubjectPathHop],
    is_batch_arg~ : Bool,
  )
}

///|
/// Single entity entry in the Unified Ordered Pre-Lock Phase (`D-07.4`), ordered strictly by
/// `G_tbl.entity_lock_order` ascending.
#derive(Eq, Debug)
pub(all) struct UnifiedPrelockSpec {
  entity : String
  lock_order : Int32
  strength : PrelockStrength
  row_id_sources : ReadOnlyArray[PrelockRowIdSource]
  escalate_on_missing : Bool
}

///|
/// Compiled connected conflict group from the column-level `WW ∪ RW ∪ WR` conflict graph
/// (`D-06`, `D-07`, `D-08`).
#derive(Eq, Debug)
pub(all) struct ConflictGroupPlan {
  group_id : Int32
  gate_id : Int64?
  interactions : ReadOnlyArray[String]
  is_single_anchor_tree : Bool
  anchor_entities : ReadOnlyArray[String]
  whole_group_rc : Bool
  has_blocking_system_entry : Bool
  erasure_isolation_verified : Bool
  fail_closed_reason : String?
}

///|
/// Compiled per-interaction plan including isolation, layered schedule, `G_tbl` SCC gates,
/// shared subject-erasure gate IDs (`D-05.3`, `N-06`), and Step-2 conflict-group two-level
/// lock / unified `G_tbl` pre-lock concurrency plan (`D-06`, `D-07`, `D-08`, `D-11`).
#derive(Eq, Debug)
pub(all) struct CompiledInteractionPlan {
  name : String
  isolation : IsolationLevel
  max_layers : Int32
  static_checks_visited : Int32
  layers : ReadOnlyArray[CompiledLayerPlan]
  touched_entities : ReadOnlyArray[String]
  required_scc_gates : ReadOnlyArray[Int64]
  required_erasure_gates : ReadOnlyArray[Int64]
  conflict_group_id : Int32
  group_gate_mode : GroupGateMode
  unified_prelocks : ReadOnlyArray[UnifiedPrelockSpec]
  requires_step2_runtime_protocol : Bool
}

///|
/// Static execution mode for a `pgvector` `Nearest` query (D-07.2, codex-review-r4 #12).
/// - `AuthorizedExact` (Mode A): `WITH "auth_rows" AS MATERIALIZED (...) ORDER BY dist ASC, id COLLATE "C" ASC LIMIT k`
/// - `HnswApprox` (Mode B): HNSW index scan (strictly public table or exclusive per-partition partial HNSW)
#derive(Eq, Debug)
pub(all) enum NearestExecutionMode {
  AuthorizedExact
  HnswApprox(index_name~ : String, partition_where~ : String?)
}

///|
/// Compiled read-only query plan including resolved policies, cursor anchor fallback,
/// count-only flag, and dual-mode `Nearest` selection.
#derive(Eq, Debug)
pub(all) struct CompiledQueryPlan {
  name : String
  entity : String
  applicable_policies : ReadOnlyArray[@ontology.PolicySpec]
  has_row_excluding_policy : Bool
  is_count_only : Bool
  has_non_onlyby_allow : Bool
  onlyby_param_bindings : ReadOnlyArray[(String, String)]
  has_erasable_sort_col : Bool
  cursor_fallback_to_immutable_anchor : Bool
  nearest_mode : NearestExecutionMode?
  effective_order_by : ReadOnlyArray[(String, @ontology.SortDir)]
}

///|
/// Single foreign-key hop along a `Personal(subject_entity, subject_path)` ownership chain:
/// `from_entity.fk_col -> to_entity.parent_ref_col`.
#derive(Eq, Debug)
pub(all) struct SubjectPathHop {
  from_entity : String
  fk_col : String
  to_entity : String
  parent_ref_col : String
}

///|
/// Compiled per-table erasure specification for one business table holding `Personal` /
/// `SecretPersonal` columns owned by a given `subject_entity` (`D-09.3`, `F-04`).
#derive(Eq, Debug)
pub(all) struct SubjectErasureTarget {
  entity : String
  personal_cols : ReadOnlyArray[String]
  /// Subset of `personal_cols` marked `is_blob_ref = true` whose pre-erasure values are
  /// atomically captured via PG 18 `RETURNING OLD."<col>"::text` (`F-04`, `D-07.2`).
  blob_ref_cols : ReadOnlyArray[String]
  /// Empty when `entity == subject_entity` (match by `id = $subject_id`);
  /// otherwise ordered FK hops from `entity` to `subject_entity`.
  path_hops : ReadOnlyArray[SubjectPathHop]
}

///|
/// Compiled cross-database erasure plan for a single `subject_entity` (`D-09.3`, `D-05.3`).
#derive(Eq, Debug)
pub(all) struct SubjectErasurePlan {
  subject_entity : String
  /// Deterministic positive advisory fairness gate ID in `1..9999` (strictly below
  /// `G_tbl` SCC gates `10001+`, ordered by `subject_entity` lexical order, `D-05.3`).
  erasure_gate_id : Int64
  targets : ReadOnlyArray[SubjectErasureTarget]
  /// Direct (1-hop) child entities referencing `subject_entity` via FK/ImmutableRef/Personal path
  /// that must reject late writes once `subject_entity._erased = TRUE`.
  guarded_child_refs : ReadOnlyArray[(String, String, String)]
  /// All single-hop and multi-hop (k >= 1) simple FK / ImmutableRef / mutable_ref / Personal
  /// descendant paths from any entity to `subject_entity` (covering descendants without own
  /// `Personal` columns and `parent_ref_col != "id"`, `DEF-C45-01`).
  guarded_descendant_paths : ReadOnlyArray[ReadOnlyArray[SubjectPathHop]]
  /// Sorted deduplicated union of `{subject_entity}` plus all target, hop, and guarded
  /// descendant entities covered by this erasure plan (single source of truth for `N-03`/`N-06`).
  covered_entities : ReadOnlyArray[String]
}

///|
/// Structured diagnostic entry included in `CompiledPlan::listing()`.
#derive(Eq, Debug)
pub(all) struct ListingItem {
  category : String
  subject : String
  detail : String
}

///|
/// Compiled transactional outbox plan with resolved `StateRole` column binding (`R4-BLK-02`).
#derive(Eq, Debug)
pub(all) struct CompiledOutboxPlan {
  name : String
  source_entity : String
  state_col : String?
}

///|
/// Compiled column-fenced timer plan with resolved `StateRole` column binding (`R4-BLK-02`).
#derive(Eq, Debug)
pub(all) struct CompiledTimerPlan {
  name : String
  host_entity : String
  state_col : String?
}

///|
/// Compiled fenced external process plan with resolved `StateRole` column binding (`R4-BLK-02`).
#derive(Eq, Debug)
pub(all) struct CompiledExternalProcessPlan {
  name : String
  host_entity : String
  state_col : String?
}

///|
/// Immutable closed-world compiled schema plan (Perceus-acyclic flat representation).
pub struct CompiledPlan {
  priv seal_version : Int32
  priv entities : ReadOnlyArray[@ontology.EntitySpec]
  priv cascade_rules : ReadOnlyArray[@ontology.CascadeRuleDecl]
  priv interaction_decls : ReadOnlyArray[@ontology.InteractionDecl]
  priv policies : ReadOnlyArray[@ontology.PolicySpec]
  priv queries : ReadOnlyArray[@ontology.QuerySpec]
  priv outboxes : ReadOnlyArray[@ontology.OutboxDecl]
  priv timers : ReadOnlyArray[@ontology.TimerDecl]
  priv external_processes : ReadOnlyArray[@ontology.ExternalProcessDecl]
  priv compiled_outboxes : ReadOnlyArray[CompiledOutboxPlan]
  priv compiled_timers : ReadOnlyArray[CompiledTimerPlan]
  priv compiled_external_processes : ReadOnlyArray[CompiledExternalProcessPlan]
  priv unique_constraints : ReadOnlyArray[CompiledUniqueConstraint]
  priv indexes : ReadOnlyArray[CompiledIndexSpec]
  priv derived_graph : DerivedGraphPlan
  priv cascade_graph : CascadeGraphPlan
  priv table_write_graph : TableWriteGraphPlan
  priv conflict_groups : ReadOnlyArray[ConflictGroupPlan]
  priv interactions : ReadOnlyArray[CompiledInteractionPlan]
  priv timer_interaction_decls : ReadOnlyArray[
    (String, @ontology.InteractionDecl),
  ]
  priv timer_interaction_plans : ReadOnlyArray[
    (String, CompiledInteractionPlan),
  ]
  priv compiled_queries : ReadOnlyArray[CompiledQueryPlan]
  priv erasure_plans : ReadOnlyArray[SubjectErasurePlan]
  priv listing_items : ReadOnlyArray[ListingItem]
}

///|
/// Internal capability-gated seal extractor for downstream `src/sql_compiler` & `src/engine`.
pub fn compiled_plan_internal_seal(
  _cap : @kernel.Cap,
  plan : CompiledPlan,
) -> Int32 {
  plan.seal_version
}

///|
pub fn CompiledPlan::entities(
  self : CompiledPlan,
) -> ReadOnlyArray[@ontology.EntitySpec] {
  self.entities
}

///|
pub fn CompiledPlan::entity(
  self : CompiledPlan,
  name : String,
) -> @ontology.EntitySpec? {
  for e in self.entities {
    if e.name() == name {
      return Some(e)
    }
  }
  None
}

///|
pub fn CompiledPlan::cascade_rules(
  self : CompiledPlan,
) -> ReadOnlyArray[@ontology.CascadeRuleDecl] {
  self.cascade_rules
}

///|
pub fn CompiledPlan::interaction_decls(
  self : CompiledPlan,
) -> ReadOnlyArray[@ontology.InteractionDecl] {
  self.interaction_decls
}

///|
pub fn CompiledPlan::interaction_decl(
  self : CompiledPlan,
  name : String,
) -> @ontology.InteractionDecl? {
  for d in self.interaction_decls {
    if d.name == name {
      return Some(d)
    }
  }
  None
}

///|
pub fn CompiledPlan::policies(
  self : CompiledPlan,
) -> ReadOnlyArray[@ontology.PolicySpec] {
  self.policies
}

///|
pub fn CompiledPlan::queries(
  self : CompiledPlan,
) -> ReadOnlyArray[@ontology.QuerySpec] {
  self.queries
}

///|
pub fn CompiledPlan::query_spec(
  self : CompiledPlan,
  name : String,
) -> @ontology.QuerySpec? {
  for q in self.queries {
    if q.name == name {
      return Some(q)
    }
  }
  None
}

///|
pub fn CompiledPlan::compiled_queries(
  self : CompiledPlan,
) -> ReadOnlyArray[CompiledQueryPlan] {
  self.compiled_queries
}

///|
pub fn CompiledPlan::compiled_query(
  self : CompiledPlan,
  name : String,
) -> CompiledQueryPlan? {
  for cq in self.compiled_queries {
    if cq.name == name {
      return Some(cq)
    }
  }
  None
}

///|
pub fn CompiledPlan::outboxes(
  self : CompiledPlan,
) -> ReadOnlyArray[@ontology.OutboxDecl] {
  self.outboxes
}

///|
pub fn CompiledPlan::compiled_outboxes(
  self : CompiledPlan,
) -> ReadOnlyArray[CompiledOutboxPlan] {
  self.compiled_outboxes
}

///|
pub fn CompiledPlan::compiled_outbox(
  self : CompiledPlan,
  name : String,
) -> CompiledOutboxPlan? {
  for ob in self.compiled_outboxes {
    if ob.name == name {
      return Some(ob)
    }
  }
  None
}

///|
pub fn CompiledPlan::timers(
  self : CompiledPlan,
) -> ReadOnlyArray[@ontology.TimerDecl] {
  self.timers
}

///|
pub fn CompiledPlan::compiled_timers(
  self : CompiledPlan,
) -> ReadOnlyArray[CompiledTimerPlan] {
  self.compiled_timers
}

///|
pub fn CompiledPlan::compiled_timer(
  self : CompiledPlan,
  name : String,
) -> CompiledTimerPlan? {
  for tm in self.compiled_timers {
    if tm.name == name {
      return Some(tm)
    }
  }
  None
}

///|
pub fn CompiledPlan::external_processes(
  self : CompiledPlan,
) -> ReadOnlyArray[@ontology.ExternalProcessDecl] {
  self.external_processes
}

///|
pub fn CompiledPlan::compiled_external_processes(
  self : CompiledPlan,
) -> ReadOnlyArray[CompiledExternalProcessPlan] {
  self.compiled_external_processes
}

///|
pub fn CompiledPlan::compiled_external_process(
  self : CompiledPlan,
  name : String,
) -> CompiledExternalProcessPlan? {
  for ep in self.compiled_external_processes {
    if ep.name == name {
      return Some(ep)
    }
  }
  None
}

///|
pub fn CompiledPlan::unique_constraints(
  self : CompiledPlan,
) -> ReadOnlyArray[CompiledUniqueConstraint] {
  self.unique_constraints
}

///|
pub fn CompiledPlan::indexes(
  self : CompiledPlan,
) -> ReadOnlyArray[CompiledIndexSpec] {
  self.indexes
}

///|
pub fn CompiledPlan::derived_graph(self : CompiledPlan) -> DerivedGraphPlan {
  self.derived_graph
}

///|
pub fn CompiledPlan::cascade_graph(self : CompiledPlan) -> CascadeGraphPlan {
  self.cascade_graph
}

///|
pub fn CompiledPlan::table_write_graph(
  self : CompiledPlan,
) -> TableWriteGraphPlan {
  self.table_write_graph
}

///|
pub fn CompiledPlan::conflict_groups(
  self : CompiledPlan,
) -> ReadOnlyArray[ConflictGroupPlan] {
  self.conflict_groups
}

///|
pub fn CompiledPlan::conflict_group(
  self : CompiledPlan,
  group_id : Int32,
) -> ConflictGroupPlan? {
  for cg in self.conflict_groups {
    if cg.group_id == group_id {
      return Some(cg)
    }
  }
  None
}

///|
pub fn CompiledPlan::interactions(
  self : CompiledPlan,
) -> ReadOnlyArray[CompiledInteractionPlan] {
  self.interactions
}

///|
pub fn CompiledPlan::interaction(
  self : CompiledPlan,
  name : String,
) -> CompiledInteractionPlan? {
  for ip in self.interactions {
    if ip.name == name {
      return Some(ip)
    }
  }
  None
}

///|
/// Returns the compiled interaction declaration invoked when timer `timer_name` fires.
pub fn CompiledPlan::timer_interaction_decl(
  self : CompiledPlan,
  timer_name : String,
) -> @ontology.InteractionDecl? {
  for entry in self.timer_interaction_decls {
    if entry.0 == timer_name {
      return Some(entry.1)
    }
  }
  None
}

///|
/// Returns the compiled interaction plan invoked when timer `timer_name` fires.
pub fn CompiledPlan::timer_interaction_plan(
  self : CompiledPlan,
  timer_name : String,
) -> CompiledInteractionPlan? {
  for entry in self.timer_interaction_plans {
    if entry.0 == timer_name {
      return Some(entry.1)
    }
  }
  None
}

///|
pub fn CompiledPlan::erasure_plans(
  self : CompiledPlan,
) -> ReadOnlyArray[SubjectErasurePlan] {
  self.erasure_plans
}

///|
pub fn CompiledPlan::erasure_plan(
  self : CompiledPlan,
  subject_entity : String,
) -> SubjectErasurePlan? {
  for ep in self.erasure_plans {
    if ep.subject_entity == subject_entity {
      return Some(ep)
    }
  }
  None
}

///|
pub fn CompiledPlan::subject_entities(
  self : CompiledPlan,
) -> ReadOnlyArray[String] {
  let out : Array[String] = []
  for ep in self.erasure_plans {
    out.push(ep.subject_entity)
  }
  ReadOnlyArray::from_array(out)
}

///|
pub fn CompiledPlan::listing_items(
  self : CompiledPlan,
) -> ReadOnlyArray[ListingItem] {
  self.listing_items
}

///|
/// Renders a deterministic human-readable diagnostic listing of the compiled schema plan.
pub fn CompiledPlan::listing(self : CompiledPlan) -> String {
  let buf = StringBuilder()
  buf.write_string("CompiledPlan Listing\n")
  buf.write_string("entities: \{self.entities.length()}\n")
  buf.write_string(
    "derived_columns: \{self.derived_graph.topo_order.length()}\n",
  )
  buf.write_string("cascade_max_layers: \{self.cascade_graph.max_layers}\n")
  buf.write_string("synthesized_indexes: \{self.indexes.length()}\n")
  buf.write_string("conflict_groups: \{self.conflict_groups.length()}\n")
  for cg in self.conflict_groups {
    let gid_str = match cg.gate_id {
      Some(g) => "\{g}"
      None => "none"
    }
    let reason_str = match cg.fail_closed_reason {
      Some(r) => r
      None => "none"
    }
    let anchors_str = cg.anchor_entities.join(",")
    buf.write_string(
      "  group \{cg.group_id}: whole_rc=\{cg.whole_group_rc}, single_anchor_tree=\{cg.is_single_anchor_tree}, gate_id=\{gid_str}, blocking_sys=\{cg.has_blocking_system_entry}, erasure_ok=\{cg.erasure_isolation_verified}, anchors=[\{anchors_str}], fail_closed=\{reason_str}\n",
    )
  }
  buf.write_string("interactions: \{self.interactions.length()}\n")
  for ip in self.interactions {
    let iso = match ip.isolation {
      IsolationLevel::ReadCommitted => "ReadCommitted"
      IsolationLevel::Serializable => "Serializable"
    }
    let gate_str = match ip.group_gate_mode {
      GroupGateMode::NoGate => "NoGate"
      GroupGateMode::Shared(gate_id~) => "Shared(\{gate_id})"
      GroupGateMode::Exclusive(gate_id~) => "Exclusive(\{gate_id})"
    }
    let prelock_ents : Array[String] = []
    for pl in ip.unified_prelocks {
      let s = match pl.strength {
        PrelockStrength::ForNoKeyUpdate => "FNKU"
        PrelockStrength::ForUpdate => "FU"
      }
      prelock_ents.push("\{pl.entity}@\{pl.lock_order}:\{s}")
    }
    let prelocks_str = prelock_ents.join(",")
    buf.write_string(
      "  interaction \{ip.name}: isolation=\{iso}, group=\{ip.conflict_group_id}, gate=\{gate_str}, prelocks=[\{prelocks_str}], step2_proto=\{ip.requires_step2_runtime_protocol}, max_layers=\{ip.max_layers}, checks=\{ip.static_checks_visited}, scc_gates=\{ip.required_scc_gates.length()}\n",
    )
  }
  for item in self.listing_items {
    buf.write_string("[\{item.category}] \{item.subject}: \{item.detail}\n")
  }
  buf.to_string()
}
