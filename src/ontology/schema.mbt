///|
/// Foreign-key column pair `(child_fk_col, parent_ref_col)` where `parent_ref_col`
/// defaults to `"id"` or an immediate-immutable non-null unique column on the parent entity.
#derive(Eq, Hash, Debug)
pub(all) struct FkPair {
  child_fk_col : String
  parent_ref_col : String
}

///|
pub fn FkPair::new(
  child_fk_col : String,
  parent_ref_col~ : String = "id",
) -> FkPair {
  { child_fk_col, parent_ref_col, }
}

///|
/// Supported incremental aggregation operators.
#derive(Eq, Debug)
pub(all) enum AggOp {
  Count
  Sum(Expr)
  Average(
    expr~ : Expr,
    rounding~ : RoundingMode,
    out_precision~ : Int32,
    out_scale~ : Int32,
  )
  WeightedSum(value~ : Expr, weight~ : Expr)
  Any(Expr)
  Every(Expr)
}

///|
/// Extremum selection kind for indexed `LIMIT 1` IVM.
#derive(Eq, Debug)
pub(all) enum ExtremumKind {
  Latest
  Earliest
}

///|
/// Optional reversible reducer for `KeyedProjection` non-key attributes.
#derive(Eq, Debug)
pub(all) enum ProjectionReducer {
  Count
  Sum(Expr)
}

///|
/// Additional source stream specification for multi-source confluence `KeyedProjection`.
#derive(Eq, Debug)
pub(all) struct KeyedProjectionSource {
  source_entity : String
  key_cols : ReadOnlyArray[String]
  value_expr : Expr
  reducer : ProjectionReducer?
  filter : Expr?
}

///|
pub fn KeyedProjectionSource::new(
  source_entity~ : String,
  key_cols~ : ReadOnlyArray[String],
  value_expr~ : Expr,
  reducer~ : ProjectionReducer? = None,
  filter~ : Expr? = None,
) -> KeyedProjectionSource {
  { source_entity, key_cols, value_expr, reducer, filter, }
}

///|
/// Closed definition of a derived column: single source of truth for Graph 1 dependencies.
#derive(Eq, Debug)
pub(all) enum DerivedDef {
  SameRowScalar(expr~ : Expr)
  GroupAggregate(
    source_entity~ : String,
    group_by_fks~ : ReadOnlyArray[FkPair],
    agg~ : AggOp,
    filter~ : Expr?,
  )
  Extremum(
    source_entity~ : String,
    group_by_fks~ : ReadOnlyArray[FkPair],
    kind~ : ExtremumKind,
    order_col~ : String,
    value_col~ : String,
    filter~ : Expr?,
  )
  Lookup(pointer_fk~ : FkPair, target_entity~ : String, target_col~ : String)
  KeyedProjection(
    source_entity~ : String,
    key_cols~ : ReadOnlyArray[String],
    value_expr~ : Expr,
    reducer~ : ProjectionReducer?,
    filter~ : Expr?,
    extra_sources~ : ReadOnlyArray[KeyedProjectionSource],
  )
}

///|
/// Convenience constructor for `DerivedDef::KeyedProjection` with optional filter and extra sources.
pub fn DerivedDef::keyed_projection(
  source_entity~ : String,
  key_cols~ : ReadOnlyArray[String],
  value_expr~ : Expr,
  reducer~ : ProjectionReducer? = None,
  filter~ : Expr? = None,
  extra_sources~ : ReadOnlyArray[KeyedProjectionSource] = ReadOnlyArray::from_array([],
  ),
) -> DerivedDef {
  DerivedDef::KeyedProjection(
    source_entity~,
    key_cols~,
    value_expr~,
    reducer~,
    filter~,
    extra_sources~,
  )
}

///|
/// Target-owned derived column binding (constructed exclusively via `EntityAuthority::define_derived`).
#derive(Eq, Debug)
pub struct DerivedColumnDecl {
  priv owner_id : Int32
  priv entity : String
  priv col : String
  priv def : DerivedDef
}

///|
pub fn DerivedColumnDecl::owner_id(self : DerivedColumnDecl) -> Int32 {
  self.owner_id
}

///|
pub fn DerivedColumnDecl::entity(self : DerivedColumnDecl) -> String {
  self.entity
}

///|
pub fn DerivedColumnDecl::col(self : DerivedColumnDecl) -> String {
  self.col
}

///|
pub fn DerivedColumnDecl::def(self : DerivedColumnDecl) -> DerivedDef {
  self.def
}

///|
/// Mints a target-owned derived column definition on a `DerivedRole` field.
pub fn[E, V, Vis] EntityAuthority::define_derived(
  self : EntityAuthority[E],
  field : Field[E, V, DerivedRole, Vis],
  def : DerivedDef,
) -> DerivedColumnDecl {
  {
    owner_id: self.owner_id,
    entity: field.entity_name,
    col: field.col_name,
    def,
  }
}

///|
/// Entity-level row invariant check constraint (`CHECK`).
#derive(Eq, Debug)
pub(all) enum CheckConstraint {
  NeqCols(name~ : String, col_a~ : String, col_b~ : String)
  Predicate(name~ : String, expr~ : Expr)
}

///|
/// Entity-level unique constraint (including `SymmetricUnique` for unordered pairs
/// and `PartialUnique` for PG 18 `CREATE UNIQUE INDEX ... WHERE (...)`).
#derive(Eq, Debug)
pub(all) enum UniqueConstraint {
  UniqueCols(name~ : String, cols~ : ReadOnlyArray[String])
  SymmetricUnique(name~ : String, col_a~ : String, col_b~ : String)
  PartialUnique(
    name~ : String,
    cols~ : ReadOnlyArray[String],
    where_expr~ : Expr,
  )
}

///|
/// Convenience constructor for `UniqueConstraint::PartialUnique` taking an `Array[String]`.
pub fn UniqueConstraint::partial_unique(
  name~ : String,
  cols~ : Array[String],
  where_expr~ : Expr,
) -> UniqueConstraint {
  UniqueConstraint::PartialUnique(
    name~,
    cols=ReadOnlyArray::from_array(cols),
    where_expr~,
  )
}

///|
/// Foreign-key constraint explicitly carrying `(child_fk_col, parent_ref_col)`.
#derive(Eq, Debug)
pub(all) struct ForeignKeyConstraint {
  name : String
  child_fk_col : String
  target_entity : String
  parent_ref_col : String
}

///|
/// Layer-end Fail-Closed `gate` invariant evaluated after IVM refresh
/// (constructed exclusively via `EntityAuthority::define_gate`).
#derive(Eq, Debug)
pub struct GateDecl {
  priv owner_id : Int32
  priv name : String
  priv entity : String
  priv entered_state : String
  priv refusal_code : String
  priv predicate : Expr
  priv decl_ordinal : Int32
}

///|
pub fn GateDecl::owner_id(self : GateDecl) -> Int32 {
  self.owner_id
}

///|
pub fn GateDecl::name(self : GateDecl) -> String {
  self.name
}

///|
pub fn GateDecl::entity(self : GateDecl) -> String {
  self.entity
}

///|
pub fn GateDecl::entered_state(self : GateDecl) -> String {
  self.entered_state
}

///|
pub fn GateDecl::refusal_code(self : GateDecl) -> String {
  self.refusal_code
}

///|
pub fn GateDecl::predicate(self : GateDecl) -> Expr {
  self.predicate
}

///|
pub fn GateDecl::decl_ordinal(self : GateDecl) -> Int32 {
  self.decl_ordinal
}

///|
/// Mints a target-owned layer-end `gate` invariant.
pub fn[E] EntityAuthority::define_gate(
  self : EntityAuthority[E],
  name : String,
  entered_state~ : String,
  refusal_code~ : String,
  predicate~ : Expr,
  decl_ordinal~ : Int32 = 0,
) -> GateDecl {
  {
    owner_id: self.owner_id,
    name,
    entity: self.entity_name,
    entered_state,
    refusal_code,
    predicate,
    decl_ordinal,
  }
}

///|
/// Declarative physical PostgreSQL `pgvector` HNSW index specification on an entity.
/// `partition_pred: Some((col, literal))` declares a physically isolated per-partition
/// partial HNSW index (`WHERE "col" = 'literal'`).
/// `partition_pred: None` declares a shared global HNSW index.
#derive(Eq, Debug)
pub(all) struct VectorIndexDecl {
  name : String
  vector_col : String
  metric : VectorMetric
  partition_pred : (String, String)?
}

///|
pub fn VectorIndexDecl::new(
  name~ : String,
  vector_col~ : String,
  metric~ : VectorMetric,
  partition_pred~ : (String, String)? = None,
) -> VectorIndexDecl {
  { name, vector_col, metric, partition_pred, }
}

///|
/// Immutable target-owned specification of an entity for `SchemaModule` assembly
/// (constructed exclusively via `EntityAuthority::build_spec`).
#derive(Eq, Debug)
pub struct EntitySpec {
  priv owner_id : Int32
  priv name : String
  priv record_changes : Bool
  priv columns : ReadOnlyArray[ColumnDecl]
  priv checks : ReadOnlyArray[CheckConstraint]
  priv uniques : ReadOnlyArray[UniqueConstraint]
  priv foreign_keys : ReadOnlyArray[ForeignKeyConstraint]
  priv derived : ReadOnlyArray[DerivedColumnDecl]
  priv gates : ReadOnlyArray[GateDecl]
  priv vector_indexes : ReadOnlyArray[VectorIndexDecl]
}

///|
pub fn EntitySpec::owner_id(self : EntitySpec) -> Int32 {
  self.owner_id
}

///|
pub fn EntitySpec::name(self : EntitySpec) -> String {
  self.name
}

///|
pub fn EntitySpec::record_changes(self : EntitySpec) -> Bool {
  self.record_changes
}

///|
pub fn EntitySpec::columns(self : EntitySpec) -> ReadOnlyArray[ColumnDecl] {
  self.columns
}

///|
pub fn EntitySpec::checks(self : EntitySpec) -> ReadOnlyArray[CheckConstraint] {
  self.checks
}

///|
pub fn EntitySpec::uniques(
  self : EntitySpec,
) -> ReadOnlyArray[UniqueConstraint] {
  self.uniques
}

///|
pub fn EntitySpec::foreign_keys(
  self : EntitySpec,
) -> ReadOnlyArray[ForeignKeyConstraint] {
  self.foreign_keys
}

///|
pub fn EntitySpec::derived(
  self : EntitySpec,
) -> ReadOnlyArray[DerivedColumnDecl] {
  self.derived
}

///|
pub fn EntitySpec::gates(self : EntitySpec) -> ReadOnlyArray[GateDecl] {
  self.gates
}

///|
pub fn EntitySpec::vector_indexes(
  self : EntitySpec,
) -> ReadOnlyArray[VectorIndexDecl] {
  self.vector_indexes
}

///|
/// Freezes an entity's complete immutable specification from its `EntityAuthority[E]`.
pub fn[E] EntityAuthority::build_spec(
  self : EntityAuthority[E],
  record_changes~ : Bool = true,
  checks~ : Array[CheckConstraint] = [],
  uniques~ : Array[UniqueConstraint] = [],
  foreign_keys~ : Array[ForeignKeyConstraint] = [],
  derived~ : Array[DerivedColumnDecl] = [],
  gates~ : Array[GateDecl] = [],
  vector_indexes~ : Array[VectorIndexDecl] = [],
) -> EntitySpec {
  // Automatically collect FKs declared via ImmutableRefRole / mutable_ref_target if not duplicated
  let fk_list : Array[ForeignKeyConstraint] = foreign_keys.copy()
  let fk_seen : Map[(String, String, String), Bool] = Map([])
  for fk in fk_list {
    fk_seen[(fk.child_fk_col, fk.target_entity, fk.parent_ref_col)] = true
  }
  for c in self.columns {
    match c.role {
      ColumnRoleKind::ImmutableRef(target_entity~, parent_ref_col~) => {
        let key = (c.name, target_entity, parent_ref_col)
        if !fk_seen.contains(key) {
          fk_seen[key] = true
          fk_list.push({
            name: "fk_\{self.entity_name}_\{c.name}",
            child_fk_col: c.name,
            target_entity,
            parent_ref_col,
          })
        }
      }
      _ =>
        match c.mutable_ref_target {
          Some((target_entity, parent_ref_col)) => {
            let key = (c.name, target_entity, parent_ref_col)
            if !fk_seen.contains(key) {
              fk_seen[key] = true
              fk_list.push({
                name: "fk_\{self.entity_name}_\{c.name}",
                child_fk_col: c.name,
                target_entity,
                parent_ref_col,
              })
            }
          }
          None => ()
        }
    }
  }
  {
    owner_id: self.owner_id,
    name: self.entity_name,
    record_changes,
    columns: self.columns,
    checks: ReadOnlyArray::from_array(checks),
    uniques: ReadOnlyArray::from_array(uniques),
    foreign_keys: ReadOnlyArray::from_array(fk_list),
    derived: ReadOnlyArray::from_array(derived),
    gates: ReadOnlyArray::from_array(gates),
    vector_indexes: ReadOnlyArray::from_array(vector_indexes),
  }
}

///|
/// Optional explicit claim overrides checked fail-closed against `SharedTransitionSpec` in `src/plan`.
#derive(Eq, Debug)
pub(all) struct SharedBindingClaims {
  from_states : ReadOnlyArray[String]?
  valid_from_states : ReadOnlyArray[String]?
  transition_tag : String?
  reached_state : String?
  claimed_pure_add : Bool?
  has_custom_override_body : Bool
}

///|
/// Root action declaration bound inside an interaction
/// (constructed exclusively via `bind_action`, `bind_shared_action`, or `bind_birth_action`).
#derive(Eq, Debug)
pub struct ActionDecl {
  priv name : String
  priv owner_id : Int32
  priv target_ent : String
  priv match_spec : MatchSpec
  priv from_states : ReadOnlyArray[String]?
  priv valid_from_states : ReadOnlyArray[String]?
  priv transition_tag : String?
  priv reached_state : String?
  priv shared_transition : SharedTransitionSpec?
  priv shared_claims : SharedBindingClaims?
  priv body : TransitionStmt
  priv order : OrderSpec?
  priv binding_ordinal : Int32
  priv decl_ordinal : Int32
  priv is_batch : Bool
  priv param_expr : Expr?
  priv from_birth_handle : Bool
  priv on_zero_match_refuse : String?
}

///|
pub fn ActionDecl::name(self : ActionDecl) -> String {
  self.name
}

///|
pub fn ActionDecl::owner_id(self : ActionDecl) -> Int32 {
  self.owner_id
}

///|
pub fn ActionDecl::target_ent(self : ActionDecl) -> String {
  self.target_ent
}

///|
pub fn ActionDecl::match_spec(self : ActionDecl) -> MatchSpec {
  self.match_spec
}

///|
pub fn ActionDecl::from_states(self : ActionDecl) -> ReadOnlyArray[String]? {
  self.from_states
}

///|
pub fn ActionDecl::valid_from_states(
  self : ActionDecl,
) -> ReadOnlyArray[String]? {
  self.valid_from_states
}

///|
pub fn ActionDecl::transition_tag(self : ActionDecl) -> String? {
  self.transition_tag
}

///|
pub fn ActionDecl::reached_state(self : ActionDecl) -> String? {
  self.reached_state
}

///|
pub fn ActionDecl::shared_transition(
  self : ActionDecl,
) -> SharedTransitionSpec? {
  self.shared_transition
}

///|
pub fn ActionDecl::shared_claims(self : ActionDecl) -> SharedBindingClaims? {
  self.shared_claims
}

///|
pub fn ActionDecl::body(self : ActionDecl) -> TransitionStmt {
  self.body
}

///|
pub fn ActionDecl::order(self : ActionDecl) -> OrderSpec? {
  self.order
}

///|
pub fn ActionDecl::binding_ordinal(self : ActionDecl) -> Int32 {
  self.binding_ordinal
}

///|
pub fn ActionDecl::decl_ordinal(self : ActionDecl) -> Int32 {
  self.decl_ordinal
}

///|
pub fn ActionDecl::is_batch(self : ActionDecl) -> Bool {
  self.is_batch
}

///|
pub fn ActionDecl::param_expr(self : ActionDecl) -> Expr? {
  self.param_expr
}

///|
pub fn ActionDecl::from_birth_handle(self : ActionDecl) -> Bool {
  self.from_birth_handle
}

///|
pub fn ActionDecl::on_zero_match_refuse(self : ActionDecl) -> String? {
  self.on_zero_match_refuse
}

///|
/// Cascade rule declaration triggered by `Born(cause_ent)` or `Enters(cause_ent, cause_state)`
/// (constructed exclusively via `bind_transition_*`, `bind_shared_transition_*`, or `bind_birth_*`).
#derive(Eq, Debug)
pub struct CascadeRuleDecl {
  priv name : String
  priv cause_ent : String
  priv cause_state : String
  priv cause_on_born : Bool
  priv owner_id : Int32
  priv target_ent : String
  priv match_spec : MatchSpec
  priv from_states : ReadOnlyArray[String]?
  priv valid_from_states : ReadOnlyArray[String]?
  priv transition_tag : String?
  priv reached_state : String?
  priv shared_transition : SharedTransitionSpec?
  priv shared_claims : SharedBindingClaims?
  priv body : TransitionStmt
  priv order : OrderSpec?
  priv binding_ordinal : Int32
  priv decl_ordinal : Int32
  priv param_expr : Expr?
  priv from_birth_handle : Bool
}

///|
pub fn CascadeRuleDecl::name(self : CascadeRuleDecl) -> String {
  self.name
}

///|
pub fn CascadeRuleDecl::cause_ent(self : CascadeRuleDecl) -> String {
  self.cause_ent
}

///|
pub fn CascadeRuleDecl::cause_state(self : CascadeRuleDecl) -> String {
  self.cause_state
}

///|
pub fn CascadeRuleDecl::cause_on_born(self : CascadeRuleDecl) -> Bool {
  self.cause_on_born
}

///|
pub fn CascadeRuleDecl::owner_id(self : CascadeRuleDecl) -> Int32 {
  self.owner_id
}

///|
pub fn CascadeRuleDecl::target_ent(self : CascadeRuleDecl) -> String {
  self.target_ent
}

///|
pub fn CascadeRuleDecl::match_spec(self : CascadeRuleDecl) -> MatchSpec {
  self.match_spec
}

///|
pub fn CascadeRuleDecl::from_states(
  self : CascadeRuleDecl,
) -> ReadOnlyArray[String]? {
  self.from_states
}

///|
pub fn CascadeRuleDecl::valid_from_states(
  self : CascadeRuleDecl,
) -> ReadOnlyArray[String]? {
  self.valid_from_states
}

///|
pub fn CascadeRuleDecl::transition_tag(self : CascadeRuleDecl) -> String? {
  self.transition_tag
}

///|
pub fn CascadeRuleDecl::reached_state(self : CascadeRuleDecl) -> String? {
  self.reached_state
}

///|
pub fn CascadeRuleDecl::shared_transition(
  self : CascadeRuleDecl,
) -> SharedTransitionSpec? {
  self.shared_transition
}

///|
pub fn CascadeRuleDecl::shared_claims(
  self : CascadeRuleDecl,
) -> SharedBindingClaims? {
  self.shared_claims
}

///|
pub fn CascadeRuleDecl::body(self : CascadeRuleDecl) -> TransitionStmt {
  self.body
}

///|
pub fn CascadeRuleDecl::order(self : CascadeRuleDecl) -> OrderSpec? {
  self.order
}

///|
pub fn CascadeRuleDecl::binding_ordinal(self : CascadeRuleDecl) -> Int32 {
  self.binding_ordinal
}

///|
pub fn CascadeRuleDecl::decl_ordinal(self : CascadeRuleDecl) -> Int32 {
  self.decl_ordinal
}

///|
pub fn CascadeRuleDecl::param_expr(self : CascadeRuleDecl) -> Expr? {
  self.param_expr
}

///|
pub fn CascadeRuleDecl::from_birth_handle(self : CascadeRuleDecl) -> Bool {
  self.from_birth_handle
}

///|
/// Binds an interaction action to a target-owned `NamedTransition[E, P]`.
pub fn[E, P] bind_action(
  name : String,
  transition : NamedTransition[E, P],
  match_spec~ : MatchSpec,
  param_expr~ : Expr? = None,
  order~ : OrderSpec? = None,
  binding_ordinal~ : Int32 = 0,
  decl_ordinal~ : Int32 = 0,
  is_batch~ : Bool = false,
  on_zero_match_refuse~ : String? = None,
) -> ActionDecl {
  {
    name,
    owner_id: transition.owner_id,
    target_ent: transition.target_ent,
    match_spec,
    from_states: transition.from_states,
    valid_from_states: transition.valid_from_states,
    transition_tag: transition.transition_tag,
    reached_state: transition.reached_state,
    shared_transition: None,
    shared_claims: None,
    body: transition.body,
    order,
    binding_ordinal,
    decl_ordinal,
    is_batch,
    param_expr,
    from_birth_handle: false,
    on_zero_match_refuse,
  }
}

///|
/// Binds an interaction action to a target-owned parameterless `SharedTransition[E]`.
pub fn[E] bind_shared_action(
  name : String,
  transition : SharedTransition[E],
  match_spec~ : MatchSpec,
  order~ : OrderSpec? = None,
  binding_ordinal~ : Int32 = 0,
  decl_ordinal~ : Int32 = 0,
  is_batch~ : Bool = false,
  shared_claims~ : SharedBindingClaims? = None,
  on_zero_match_refuse~ : String? = None,
) -> ActionDecl {
  let st = transition.spec
  {
    name,
    owner_id: st.owner_id,
    target_ent: st.target_ent,
    match_spec,
    from_states: st.from_states,
    valid_from_states: st.valid_from_states,
    transition_tag: st.transition_tag,
    reached_state: st.reached_state,
    shared_transition: Some(st),
    shared_claims,
    body: st.body,
    order,
    binding_ordinal,
    decl_ordinal,
    is_batch,
    param_expr: None,
    from_birth_handle: false,
    on_zero_match_refuse,
  }
}

///|
/// Binds an interaction action to a target-owned `NamedBirth[E, P]`.
pub fn[E, P] bind_birth_action(
  name : String,
  birth : NamedBirth[E, P],
  id_expr~ : Expr,
  param_expr~ : Expr? = None,
  order~ : OrderSpec? = None,
  binding_ordinal~ : Int32 = 0,
  decl_ordinal~ : Int32 = 0,
  is_batch~ : Bool = false,
  on_zero_match_refuse~ : String? = None,
) -> ActionDecl {
  let match_spec = if birth.is_key_or_born {
    MatchSpec::MatchKeyOrBorn(id_expr~)
  } else {
    MatchSpec::MatchBorn(id_expr~)
  }
  {
    name,
    owner_id: birth.owner_id,
    target_ent: birth.target_ent,
    match_spec,
    from_states: None,
    valid_from_states: None,
    transition_tag: None,
    reached_state: None,
    shared_transition: None,
    shared_claims: None,
    body: birth.body,
    order,
    binding_ordinal,
    decl_ordinal,
    is_batch,
    param_expr,
    from_birth_handle: true,
    on_zero_match_refuse,
  }
}

///|
/// Binds a cascade rule triggered when `cause` enters `cause_state` to `transition`.
pub fn[Cause, Target, P] bind_transition_on_enter(
  name : String,
  cause : Entity[Cause],
  cause_state~ : String,
  transition : NamedTransition[Target, P],
  match_spec~ : MatchSpec,
  param_expr~ : Expr? = None,
  order~ : OrderSpec? = None,
  binding_ordinal~ : Int32 = 0,
  decl_ordinal~ : Int32 = 0,
) -> CascadeRuleDecl {
  {
    name,
    cause_ent: cause.entity_name,
    cause_state,
    cause_on_born: false,
    owner_id: transition.owner_id,
    target_ent: transition.target_ent,
    match_spec,
    from_states: transition.from_states,
    valid_from_states: transition.valid_from_states,
    transition_tag: transition.transition_tag,
    reached_state: transition.reached_state,
    shared_transition: None,
    shared_claims: None,
    body: transition.body,
    order,
    binding_ordinal,
    decl_ordinal,
    param_expr,
    from_birth_handle: false,
  }
}

///|
/// Binds a cascade rule triggered when `cause` is born (`Born(cause)`) to `transition`.
pub fn[Cause, Target, P] bind_transition_on_born(
  name : String,
  cause : Entity[Cause],
  transition : NamedTransition[Target, P],
  match_spec~ : MatchSpec,
  param_expr~ : Expr? = None,
  order~ : OrderSpec? = None,
  binding_ordinal~ : Int32 = 0,
  decl_ordinal~ : Int32 = 0,
) -> CascadeRuleDecl {
  {
    name,
    cause_ent: cause.entity_name,
    cause_state: "",
    cause_on_born: true,
    owner_id: transition.owner_id,
    target_ent: transition.target_ent,
    match_spec,
    from_states: transition.from_states,
    valid_from_states: transition.valid_from_states,
    transition_tag: transition.transition_tag,
    reached_state: transition.reached_state,
    shared_transition: None,
    shared_claims: None,
    body: transition.body,
    order,
    binding_ordinal,
    decl_ordinal,
    param_expr,
    from_birth_handle: false,
  }
}

///|
/// Binds a cascade rule triggered on `Enters(cause, cause_state)` to a `SharedTransition[Target]`.
pub fn[Cause, Target] bind_shared_transition_on_enter(
  name : String,
  cause : Entity[Cause],
  cause_state~ : String,
  transition : SharedTransition[Target],
  match_spec~ : MatchSpec,
  order~ : OrderSpec? = None,
  binding_ordinal~ : Int32 = 0,
  decl_ordinal~ : Int32 = 0,
  shared_claims~ : SharedBindingClaims? = None,
) -> CascadeRuleDecl {
  let st = transition.spec
  {
    name,
    cause_ent: cause.entity_name,
    cause_state,
    cause_on_born: false,
    owner_id: st.owner_id,
    target_ent: st.target_ent,
    match_spec,
    from_states: st.from_states,
    valid_from_states: st.valid_from_states,
    transition_tag: st.transition_tag,
    reached_state: st.reached_state,
    shared_transition: Some(st),
    shared_claims,
    body: st.body,
    order,
    binding_ordinal,
    decl_ordinal,
    param_expr: None,
    from_birth_handle: false,
  }
}

///|
/// Binds a cascade rule triggered on `Born(cause)` to a `SharedTransition[Target]`.
pub fn[Cause, Target] bind_shared_transition_on_born(
  name : String,
  cause : Entity[Cause],
  transition : SharedTransition[Target],
  match_spec~ : MatchSpec,
  order~ : OrderSpec? = None,
  binding_ordinal~ : Int32 = 0,
  decl_ordinal~ : Int32 = 0,
  shared_claims~ : SharedBindingClaims? = None,
) -> CascadeRuleDecl {
  let st = transition.spec
  {
    name,
    cause_ent: cause.entity_name,
    cause_state: "",
    cause_on_born: true,
    owner_id: st.owner_id,
    target_ent: st.target_ent,
    match_spec,
    from_states: st.from_states,
    valid_from_states: st.valid_from_states,
    transition_tag: st.transition_tag,
    reached_state: st.reached_state,
    shared_transition: Some(st),
    shared_claims,
    body: st.body,
    order,
    binding_ordinal,
    decl_ordinal,
    param_expr: None,
    from_birth_handle: false,
  }
}

///|
/// Binds a cascade rule triggered on `Enters(cause, cause_state)` to `NamedBirth[Target, P]`.
pub fn[Cause, Target, P] bind_birth_on_enter(
  name : String,
  cause : Entity[Cause],
  cause_state~ : String,
  birth : NamedBirth[Target, P],
  id_expr~ : Expr,
  param_expr~ : Expr? = None,
  order~ : OrderSpec? = None,
  binding_ordinal~ : Int32 = 0,
  decl_ordinal~ : Int32 = 0,
) -> CascadeRuleDecl {
  let match_spec = if birth.is_key_or_born {
    MatchSpec::MatchKeyOrBorn(id_expr~)
  } else {
    MatchSpec::MatchBorn(id_expr~)
  }
  {
    name,
    cause_ent: cause.entity_name,
    cause_state,
    cause_on_born: false,
    owner_id: birth.owner_id,
    target_ent: birth.target_ent,
    match_spec,
    from_states: None,
    valid_from_states: None,
    transition_tag: None,
    reached_state: None,
    shared_transition: None,
    shared_claims: None,
    body: birth.body,
    order,
    binding_ordinal,
    decl_ordinal,
    param_expr,
    from_birth_handle: true,
  }
}

///|
/// Binds a cascade rule triggered on `Born(cause)` to `NamedBirth[Target, P]`.
pub fn[Cause, Target, P] bind_birth_on_born(
  name : String,
  cause : Entity[Cause],
  birth : NamedBirth[Target, P],
  id_expr~ : Expr,
  param_expr~ : Expr? = None,
  order~ : OrderSpec? = None,
  binding_ordinal~ : Int32 = 0,
  decl_ordinal~ : Int32 = 0,
) -> CascadeRuleDecl {
  let match_spec = if birth.is_key_or_born {
    MatchSpec::MatchKeyOrBorn(id_expr~)
  } else {
    MatchSpec::MatchBorn(id_expr~)
  }
  {
    name,
    cause_ent: cause.entity_name,
    cause_state: "",
    cause_on_born: true,
    owner_id: birth.owner_id,
    target_ent: birth.target_ent,
    match_spec,
    from_states: None,
    valid_from_states: None,
    transition_tag: None,
    reached_state: None,
    shared_transition: None,
    shared_claims: None,
    body: birth.body,
    order,
    binding_ordinal,
    decl_ordinal,
    param_expr,
    from_birth_handle: true,
  }
}

///|
/// Parameter specification for an interaction.
#derive(Eq, Debug)
pub(all) struct ParamDecl {
  name : String
  value_type : ColumnValueType
  required : Bool
}

///|
/// Structured interaction output specification.
#derive(Eq, Debug)
pub(all) enum OutcomeSpec {
  Unit
  CreatedIds(entity~ : String)
  UpdatedVersion(entity~ : String)
  Projected(entity~ : String, cols~ : ReadOnlyArray[ProjectedCol])
}

///|
/// Declarative write interaction: carries payload schema, caller admission,
/// in-tx caller re-verification flag, bound actions, optional declassification
/// columns, and structured outcome.
/// Contains zero imperative callbacks, zero cross-table `does` blocks, and zero HTTP status codes.
#derive(Eq, Debug)
pub(all) struct InteractionDecl {
  name : String
  params : ReadOnlyArray[ParamDecl]
  reverify_caller_in_tx : Bool
  allow_external_receipt : Bool
  caller_policy : PolicyExpr?
  caller_guards : ReadOnlyArray[(String, PolicyExpr)]
  actions : ReadOnlyArray[ActionDecl]
  outcome : OutcomeSpec
  declassified_cols : ReadOnlyArray[ColRef]
}

///|
pub fn InteractionDecl::new(
  name : String,
  params~ : Array[ParamDecl] = [],
  reverify_caller_in_tx~ : Bool = false,
  allow_external_receipt~ : Bool = false,
  caller_policy~ : PolicyExpr? = None,
  caller_guards~ : Array[(String, PolicyExpr)] = [],
  actions~ : Array[ActionDecl],
  outcome~ : OutcomeSpec = OutcomeSpec::Unit,
  declassified_cols~ : Array[ColRef] = [],
) -> InteractionDecl {
  {
    name,
    params: ReadOnlyArray::from_array(params),
    reverify_caller_in_tx,
    allow_external_receipt,
    caller_policy,
    caller_guards: ReadOnlyArray::from_array(caller_guards),
    actions: ReadOnlyArray::from_array(actions),
    outcome,
    declassified_cols: ReadOnlyArray::from_array(declassified_cols),
  }
}

///|
/// Policy mode for query visibility enforcement.
#derive(Eq, Debug)
pub(all) enum PolicyMode {
  Allow
  OnlyBy(col~ : String)
  OnlyToExclude
  CountOnly
}

///|
/// Row and column visibility policy specification.
#derive(Eq, Debug)
pub(all) struct PolicySpec {
  name : String
  entity : String
  mode : PolicyMode
  shows_cols : ReadOnlyArray[String]
  predicate : PolicyExpr
}

///|
pub fn PolicySpec::new(
  name~ : String,
  entity~ : String,
  mode~ : PolicyMode = PolicyMode::Allow,
  shows_cols~ : Array[String] = [],
  predicate~ : PolicyExpr,
) -> PolicySpec {
  {
    name,
    entity,
    mode,
    shows_cols: ReadOnlyArray::from_array(shows_cols),
    predicate,
  }
}

///|
/// Single left-join hop in a multi-hop read query path:
/// `LEFT JOIN "<target_entity>" AS "<alias>" ON "<from_alias>"."<from_fk_col>" = "<alias>"."<target_ref_col>"`.
/// `from_alias == ""` or `"t"` references the root query entity table.
#derive(Eq, Debug)
pub(all) struct QueryJoinHop {
  join_alias : String
  from_alias : String
  from_fk_col : String
  target_entity : String
  target_ref_col : String
}

///|
pub fn QueryJoinHop::new(
  join_alias~ : String,
  from_alias~ : String = "",
  from_fk_col~ : String,
  target_entity~ : String,
  target_ref_col~ : String = "id",
) -> QueryJoinHop {
  { join_alias, from_alias, from_fk_col, target_entity, target_ref_col, }
}

///|
/// Supported read-side `GROUP BY` aggregate operators.
#derive(Eq, Debug)
pub(all) enum QueryAggOp {
  CountAll
  CountCol(col~ : String)
  Sum(col~ : String, out_precision~ : Int32?, out_scale~ : Int32?)
  Min(col~ : String)
  Max(col~ : String)
  Avg(
    col~ : String,
    rounding~ : RoundingMode,
    out_precision~ : Int32,
    out_scale~ : Int32,
  )
}

///|
/// Named aggregate output column in a `GROUP BY` / aggregate read query.
#derive(Eq, Debug)
pub(all) struct QueryAggCol {
  output_name : String
  op : QueryAggOp
}

///|
pub fn QueryAggCol::new(output_name~ : String, op~ : QueryAggOp) -> QueryAggCol {
  { output_name, op, }
}

///|
/// Vector nearest-neighbor query ordering descriptor (Mode A exact vs Mode B HNSW).
#derive(Eq, Debug)
pub(all) struct NearestSpec {
  vector_col : String
  metric : VectorMetric
  param_name : String
  limit : Int32
  ann_k : Int32
  partition_literal : (String, String)?
  force_exact : Bool
}

///|
pub fn NearestSpec::new(
  vector_col~ : String,
  metric~ : VectorMetric,
  param_name~ : String = "query_vec",
  limit~ : Int32,
  ann_k~ : Int32 = 0,
  partition_literal~ : (String, String)? = None,
  force_exact~ : Bool = false,
) -> NearestSpec {
  let eff_ann_k : Int32 = if ann_k > 0 {
    ann_k
  } else if limit > 0 {
    let doubled = limit.to_int64() * 2L
    if doubled > 2_147_483_647L {
      2_147_483_647
    } else {
      doubled.to_int()
    }
  } else {
    limit * 2
  }
  {
    vector_col,
    metric,
    param_name,
    limit,
    ann_k: eff_ann_k,
    partition_literal,
    force_exact,
  }
}

///|
/// Policy-respecting related-table existence or count filter for read queries (`D-09.2` Q4).
/// Unlike policy-only `PolicyExpr::Has` (which bypasses visibility policies and is statically
/// barred from `Expr` by Q10), `QueryRelFilter` always enforces `target_entity`'s policies and
/// validates every referenced column against `target_entity`'s visible column set.
#derive(Eq, Debug)
pub(all) enum QueryRelFilter {
  RelExists(
    target_entity~ : String,
    target_fk_col~ : String,
    root_ref_col~ : String,
    predicate~ : Expr?,
  )
  RelCountCmp(
    target_entity~ : String,
    target_fk_col~ : String,
    root_ref_col~ : String,
    predicate~ : Expr?,
    op~ : BinaryOp,
    rhs~ : Expr,
  )
}

///|
/// Declarative read-only query specification compiled to a single `WITH ... SELECT` statement.
#derive(Eq, Debug)
pub(all) struct QuerySpec {
  name : String
  entity : String
  params : ReadOnlyArray[ParamDecl]
  joins : ReadOnlyArray[QueryJoinHop]
  filter : QueryFilter?
  rel_filters : ReadOnlyArray[QueryRelFilter]
  projections : ReadOnlyArray[ProjectedCol]
  join_projections : ReadOnlyArray[(String, String, String)]
  computed_projections : ReadOnlyArray[(String, Expr)]
  order_by : ReadOnlyArray[(String, SortDir)]
  group_by : ReadOnlyArray[String]
  aggregates : ReadOnlyArray[QueryAggCol]
  nearest : NearestSpec?
  limit : Int32?
}

///|
pub fn QuerySpec::new(
  name~ : String,
  entity~ : String,
  params~ : Array[ParamDecl] = [],
  joins~ : Array[QueryJoinHop] = [],
  filter~ : QueryFilter? = None,
  rel_filters~ : Array[QueryRelFilter] = [],
  projections~ : Array[ProjectedCol] = [],
  join_projections~ : Array[(String, String, String)] = [],
  computed_projections~ : Array[(String, Expr)] = [],
  order_by~ : Array[(String, SortDir)] = [],
  group_by~ : Array[String] = [],
  aggregates~ : Array[QueryAggCol] = [],
  nearest~ : NearestSpec? = None,
  limit~ : Int32? = None,
) -> QuerySpec {
  {
    name,
    entity,
    params: ReadOnlyArray::from_array(params),
    joins: ReadOnlyArray::from_array(joins),
    filter,
    rel_filters: ReadOnlyArray::from_array(rel_filters),
    projections: ReadOnlyArray::from_array(projections),
    join_projections: ReadOnlyArray::from_array(join_projections),
    computed_projections: ReadOnlyArray::from_array(computed_projections),
    order_by: ReadOnlyArray::from_array(order_by),
    group_by: ReadOnlyArray::from_array(group_by),
    aggregates: ReadOnlyArray::from_array(aggregates),
    nearest,
    limit,
  }
}

///|
/// Declarative transactional outbox specification.
#derive(Eq, Debug)
pub(all) struct OutboxDecl {
  name : String
  topic : String
  source_entity : String
  trigger_on_born : Bool
  trigger_state : String?
  trigger_on_enter_only : Bool
  trigger_interactions : ReadOnlyArray[String]
  trigger_pred : Expr?
  declassified_cols : ReadOnlyArray[ColRef]
  payload_cols : ReadOnlyArray[ProjectedCol]
  dedup_key_cols : ReadOnlyArray[String]
  subject_id_col : String?
  max_attempts : Int32
  base_backoff_ms : Int64
  max_backoff_ms : Int64
}

///|
pub fn OutboxDecl::new(
  name~ : String,
  topic~ : String,
  source_entity~ : String,
  trigger_on_born~ : Bool = false,
  trigger_state~ : String? = None,
  trigger_on_enter_only~ : Bool = true,
  trigger_interactions~ : Array[String] = [],
  trigger_pred~ : Expr? = None,
  declassified_cols~ : Array[ColRef] = [],
  payload_cols~ : Array[ProjectedCol] = [],
  dedup_key_cols~ : Array[String] = [],
  subject_id_col~ : String? = None,
  max_attempts~ : Int32 = 5,
  base_backoff_ms~ : Int64 = 1000L,
  max_backoff_ms~ : Int64 = 60000L,
) -> OutboxDecl {
  {
    name,
    topic,
    source_entity,
    trigger_on_born,
    trigger_state,
    trigger_on_enter_only,
    trigger_interactions: ReadOnlyArray::from_array(trigger_interactions),
    trigger_pred,
    declassified_cols: ReadOnlyArray::from_array(declassified_cols),
    payload_cols: ReadOnlyArray::from_array(payload_cols),
    dedup_key_cols: ReadOnlyArray::from_array(dedup_key_cols),
    subject_id_col,
    max_attempts,
    base_backoff_ms,
    max_backoff_ms,
  }
}

///|
/// Declarative schedule mode for computing a timer's `due_at_ms`.
#derive(Eq, Debug)
pub(all) enum TimerSchedule {
  /// Transitions on the host entity write `due_at_col` directly (`TimestampMs` / `Int64`).
  DirectDueCol
  /// Computes `due_at_ms = host[source_ts_col] + delay_ms`.
  DelayFromSource(source_ts_col~ : String, delay_ms~ : Int64)
  /// Computes a natural calendar day cutover using `@calendar` TZif v2:
  /// `due_at_ms = timestamp_ms_at(add_days(epoch_day_at(host[source_ts_col], tz), day_offset), cutover_minute, tz)`.
  /// `tz` resolves from `timezone_col` (when present and non-null) falling back to `fixed_timezone`.
  CalendarDayCutover(
    source_ts_col~ : String,
    fixed_timezone~ : String?,
    timezone_col~ : String?,
    day_offset~ : Int64,
    cutover_minute~ : Int64,
  )
}

///|
/// Declarative deadline timer specification anchored on a host entity's `due_at_col`
/// and per-timer monotonic column fence `"_timer_gen_<name>"`.
#derive(Eq, Debug)
pub(all) struct TimerDecl {
  name : String
  host_entity : String
  due_at_col : String
  active_states : ReadOnlyArray[String]
  schedule : TimerSchedule
  target_transition_name : String
  target_interaction : String?
  host_id_param : String
  target_action : ActionDecl?
  timezone : String?
  causal_root_entity : String?
  causal_root_col : String?
  declassified_cols : ReadOnlyArray[ColRef]
}

///|
pub fn TimerDecl::new(
  name~ : String,
  host_entity~ : String,
  due_at_col~ : String,
  active_states~ : Array[String] = [],
  schedule~ : TimerSchedule = TimerSchedule::DirectDueCol,
  target_transition_name~ : String,
  target_interaction~ : String? = None,
  host_id_param~ : String = "id",
  target_action~ : ActionDecl? = None,
  timezone~ : String? = None,
  causal_root_entity~ : String? = None,
  causal_root_col~ : String? = None,
  declassified_cols~ : Array[ColRef] = [],
) -> TimerDecl {
  {
    name,
    host_entity,
    due_at_col,
    active_states: ReadOnlyArray::from_array(active_states),
    schedule,
    target_transition_name,
    target_interaction,
    host_id_param,
    target_action,
    timezone,
    causal_root_entity,
    causal_root_col,
    declassified_cols: ReadOnlyArray::from_array(declassified_cols),
  }
}

///|
/// Binds a deadline timer directly to a target-owned `NamedTransition[E, P]` on host entity `E`.
pub fn[E, P] TimerDecl::on_transition(
  name~ : String,
  host~ : Entity[E],
  due_at_col~ : String,
  transition~ : NamedTransition[E, P],
  active_states~ : Array[String] = [],
  schedule~ : TimerSchedule = TimerSchedule::DirectDueCol,
  host_id_param~ : String = "id",
  param_expr~ : Expr? = None,
  timezone~ : String? = None,
  causal_root_entity~ : String? = None,
  causal_root_col~ : String? = None,
  declassified_cols~ : Array[ColRef] = [],
) -> TimerDecl {
  let act = bind_action(
    transition.name(),
    transition,
    match_spec=MatchSpec::MatchByColEq(
      target_col="id",
      scalar=ScalarRef::ParamScalar(host_id_param),
      extra_filter=None,
    ),
    param_expr~,
  )
  {
    name,
    host_entity: host.name(),
    due_at_col,
    active_states: ReadOnlyArray::from_array(active_states),
    schedule,
    target_transition_name: transition.name(),
    target_interaction: None,
    host_id_param,
    target_action: Some(act),
    timezone,
    causal_root_entity,
    causal_root_col,
    declassified_cols: ReadOnlyArray::from_array(declassified_cols),
  }
}

///|
/// Binds a deadline timer directly to a target-owned parameterless `SharedTransition[E]` on host entity `E`.
pub fn[E] TimerDecl::on_shared_transition(
  name~ : String,
  host~ : Entity[E],
  due_at_col~ : String,
  transition~ : SharedTransition[E],
  active_states~ : Array[String] = [],
  schedule~ : TimerSchedule = TimerSchedule::DirectDueCol,
  host_id_param~ : String = "id",
  timezone~ : String? = None,
  causal_root_entity~ : String? = None,
  causal_root_col~ : String? = None,
  declassified_cols~ : Array[ColRef] = [],
) -> TimerDecl {
  let act = bind_shared_action(
    transition.name(),
    transition,
    match_spec=MatchSpec::MatchByColEq(
      target_col="id",
      scalar=ScalarRef::ParamScalar(host_id_param),
      extra_filter=None,
    ),
  )
  {
    name,
    host_entity: host.name(),
    due_at_col,
    active_states: ReadOnlyArray::from_array(active_states),
    schedule,
    target_transition_name: transition.name(),
    target_interaction: None,
    host_id_param,
    target_action: Some(act),
    timezone,
    causal_root_entity,
    causal_root_col,
    declassified_cols: ReadOnlyArray::from_array(declassified_cols),
  }
}

///|
/// Declares whether an external adapter supports atomic idempotency deduplication by
/// `op_idempotency_key` across the full retry window (`D-08.3`, `R-06`).
#derive(Eq, Debug)
pub(all) enum AdapterIdempotencyContract {
  /// Downstream gateway atomically deduplicates requests sharing `op_idempotency_key`.
  AtomicIdempotent
  /// Downstream gateway does NOT guarantee atomic deduplication: once `dispatch_started_at_ms`
  /// is recorded, lease expiration MUST NOT blindly re-dispatch and transitions to
  /// `awaiting_reconciliation`.
  NonIdempotent
}

///|
/// Declarative fenced external process specification (`D-08.3`, `R-06`).
#derive(Eq, Debug)
pub(all) struct ExternalProcessDecl {
  name : String
  host_entity : String
  trigger_on_born : Bool
  trigger_state : String?
  trigger_on_enter_only : Bool
  trigger_interactions : ReadOnlyArray[String]
  trigger_pred : Expr?
  declassified_cols : ReadOnlyArray[ColRef]
  input_cols : ReadOnlyArray[ProjectedCol]
  idempotency_contract : AdapterIdempotencyContract
  timeout_ms : Int64
  max_attempts : Int32
  base_backoff_ms : Int64
  max_backoff_ms : Int64
  causal_root_entity : String?
  causal_root_col : String?
  subject_id_col : String?
  on_success_interaction : String?
  on_failure_interaction : String?
  host_id_param : String
  active_states : ReadOnlyArray[String]
  late_success_host_states : ReadOnlyArray[String]
  compensation_kind : String?
  compensation_process_name : String?
  on_late_success_interaction : String?
}

///|
pub fn ExternalProcessDecl::new(
  name~ : String,
  host_entity~ : String,
  trigger_on_born~ : Bool = false,
  trigger_state~ : String? = None,
  trigger_on_enter_only~ : Bool = true,
  trigger_interactions~ : Array[String] = [],
  trigger_pred~ : Expr? = None,
  declassified_cols~ : Array[ColRef] = [],
  input_cols~ : Array[ProjectedCol] = [],
  idempotency_contract~ : AdapterIdempotencyContract = AdapterIdempotencyContract::AtomicIdempotent,
  timeout_ms~ : Int64 = 30000L,
  max_attempts~ : Int32 = 5,
  base_backoff_ms~ : Int64 = 1000L,
  max_backoff_ms~ : Int64 = 60000L,
  causal_root_entity~ : String? = None,
  causal_root_col~ : String? = None,
  subject_id_col~ : String? = None,
  on_success_interaction~ : String? = None,
  on_failure_interaction~ : String? = None,
  host_id_param~ : String = "id",
  active_states~ : Array[String] = [],
  late_success_host_states~ : Array[String] = [],
  compensation_kind~ : String? = None,
  compensation_process_name~ : String? = None,
  on_late_success_interaction~ : String? = None,
) -> ExternalProcessDecl {
  {
    name,
    host_entity,
    trigger_on_born,
    trigger_state,
    trigger_on_enter_only,
    trigger_interactions: ReadOnlyArray::from_array(trigger_interactions),
    trigger_pred,
    declassified_cols: ReadOnlyArray::from_array(declassified_cols),
    input_cols: ReadOnlyArray::from_array(input_cols),
    idempotency_contract,
    timeout_ms,
    max_attempts,
    base_backoff_ms,
    max_backoff_ms,
    causal_root_entity,
    causal_root_col,
    subject_id_col,
    on_success_interaction,
    on_failure_interaction,
    host_id_param,
    active_states: ReadOnlyArray::from_array(active_states),
    late_success_host_states: ReadOnlyArray::from_array(
      late_success_host_states,
    ),
    compensation_kind,
    compensation_process_name,
    on_late_success_interaction,
  }
}

///|
/// Open immutable domain schema module assembled by `src/plan::compile_modules`.
#derive(Eq, Debug)
pub(all) struct SchemaModule {
  name : String
  entities : ReadOnlyArray[EntitySpec]
  interactions : ReadOnlyArray[InteractionDecl]
  cascade_rules : ReadOnlyArray[CascadeRuleDecl]
  policies : ReadOnlyArray[PolicySpec]
  queries : ReadOnlyArray[QuerySpec]
  outboxes : ReadOnlyArray[OutboxDecl]
  timers : ReadOnlyArray[TimerDecl]
  external_processes : ReadOnlyArray[ExternalProcessDecl]
}

///|
pub fn SchemaModule::new(
  name : String,
  entities~ : Array[EntitySpec] = [],
  interactions~ : Array[InteractionDecl] = [],
  cascade_rules~ : Array[CascadeRuleDecl] = [],
  policies~ : Array[PolicySpec] = [],
  queries~ : Array[QuerySpec] = [],
  outboxes~ : Array[OutboxDecl] = [],
  timers~ : Array[TimerDecl] = [],
  external_processes~ : Array[ExternalProcessDecl] = [],
) -> SchemaModule {
  {
    name,
    entities: ReadOnlyArray::from_array(entities),
    interactions: ReadOnlyArray::from_array(interactions),
    cascade_rules: ReadOnlyArray::from_array(cascade_rules),
    policies: ReadOnlyArray::from_array(policies),
    queries: ReadOnlyArray::from_array(queries),
    outboxes: ReadOnlyArray::from_array(outboxes),
    timers: ReadOnlyArray::from_array(timers),
    external_processes: ReadOnlyArray::from_array(external_processes),
  }
}
