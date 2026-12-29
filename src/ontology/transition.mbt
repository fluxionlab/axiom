///|
let next_transition_handle_id : Ref[Int32] = Ref(1)

///|
fn alloc_transition_handle_id() -> Int32 {
  let id = next_transition_handle_id.val
  next_transition_handle_id.val = id + 1
  id
}

///|
/// Operation kind inside an atomic target-owned field patch.
#derive(Eq, Debug)
pub(all) enum FieldPatchKind {
  Set(expr~ : Expr, is_fact_init~ : Bool)
  AddDelta(delta~ : Expr)
  SetState(state~ : String)
}

///|
/// Abstract target-owned field patch. Private fields ensure patches can ONLY be
/// minted by the owning module holding `EntityAuthority[E]`.
#derive(Eq, Debug)
pub struct FieldPatch {
  priv owner_id : Int32
  priv entity : String
  priv col : String
  priv kind : FieldPatchKind
}

///|
pub fn FieldPatch::owner_id(self : FieldPatch) -> Int32 {
  self.owner_id
}

///|
pub fn FieldPatch::entity(self : FieldPatch) -> String {
  self.entity
}

///|
pub fn FieldPatch::col(self : FieldPatch) -> String {
  self.col
}

///|
pub fn FieldPatch::kind(self : FieldPatch) -> FieldPatchKind {
  self.kind
}

///|
/// Mints a field assignment patch on a `PatchableRole` column (`RegisteredRole` or `StateRole[S]`).
/// Statically rejects `FactRole`, `ImmutableRefRole`, and `DerivedRole` columns.
pub fn[E, V, R : PatchableRole, Vis] patch_set(
  auth : EntityAuthority[E],
  field : Field[E, V, R, Vis],
  expr : Expr,
) -> FieldPatch {
  {
    owner_id: auth.owner_id,
    entity: field.entity_name,
    col: field.col_name,
    kind: FieldPatchKind::Set(expr~, is_fact_init=false),
  }
}

///|
/// Mints a blind numeric delta addition (`col := col + delta`) on a `NumericValue` + `PatchableRole` column.
pub fn[E, V : NumericValue, R : PatchableRole, Vis] patch_add(
  auth : EntityAuthority[E],
  field : Field[E, V, R, Vis],
  delta : Expr,
) -> FieldPatch {
  {
    owner_id: auth.owner_id,
    entity: field.entity_name,
    col: field.col_name,
    kind: FieldPatchKind::AddDelta(delta~),
  }
}

///|
/// Mints an initial field assignment for entity birth on any `BirthAssignableRole` column.
/// Statically rejects `DerivedRole` columns.
pub fn[E, V, R : BirthAssignableRole, Vis] birth_set(
  auth : EntityAuthority[E],
  field : Field[E, V, R, Vis],
  expr : Expr,
) -> FieldPatch {
  let is_fact_init = match field.decl.role {
    ColumnRoleKind::Fact | ColumnRoleKind::ImmutableRef(..) => true
    _ => false
  }
  {
    owner_id: auth.owner_id,
    entity: field.entity_name,
    col: field.col_name,
    kind: FieldPatchKind::Set(expr~, is_fact_init~),
  }
}

///|
/// Mints an explicit literal state transition patch on a `StateRole[S]` column.
pub fn[E, S, Vis] patch_state(
  auth : EntityAuthority[E],
  field : Field[E, String, StateRole[S], Vis],
  next_state : String,
) -> FieldPatch {
  {
    owner_id: auth.owner_id,
    entity: field.entity_name,
    col: field.col_name,
    kind: FieldPatchKind::SetState(state=next_state),
  }
}

///|
/// Mints an explicit literal initial state assignment at entity birth.
pub fn[E, S, Vis] birth_state(
  auth : EntityAuthority[E],
  field : Field[E, String, StateRole[S], Vis],
  initial_state : String,
) -> FieldPatch {
  {
    owner_id: auth.owner_id,
    entity: field.entity_name,
    col: field.col_name,
    kind: FieldPatchKind::SetState(state=initial_state),
  }
}

///|
/// Abstract target-owned row deletion token. Private fields ensure deletion tokens
/// can ONLY be minted by the owning module holding `EntityAuthority[E]` (`F-06`).
#derive(Eq, Debug)
pub struct RowDelete {
  priv owner_id : Int32
  priv entity : String
}

///|
pub fn RowDelete::owner_id(self : RowDelete) -> Int32 {
  self.owner_id
}

///|
pub fn RowDelete::entity(self : RowDelete) -> String {
  self.entity
}

///|
/// Mints a target-owned physical row deletion token for entity `E` (`F-06`).
pub fn[E] delete_row(auth : EntityAuthority[E]) -> RowDelete {
  { owner_id: auth.owner_id, entity: auth.entity_name, }
}

///|
/// Mints a target-owned physical row deletion statement `TransitionStmt::Delete` (`F-06`).
pub fn[E] delete_stmt(auth : EntityAuthority[E]) -> TransitionStmt {
  TransitionStmt::Delete(delete_row(auth))
}

///|
/// Closed transition body AST: single source of truth for static `W`, `R`, `fact_init_cols`,
/// `to_states`, `pure_add`, `deletes_row`, and conditional refusal/birth branches.
#derive(Eq, Debug)
pub(all) enum TransitionStmt {
  Skip
  Refuse(code~ : String, branch_ordinal~ : Int32)
  Patch(ReadOnlyArray[FieldPatch])
  Delete(RowDelete)
  Branch(
    cond~ : Expr,
    then_branch~ : TransitionStmt,
    else_branch~ : TransitionStmt,
  )
  KeyOrBornBranch(on_born~ : TransitionStmt, on_existing~ : TransitionStmt)
}

///|
pub fn patch_stmt(patches : Array[FieldPatch]) -> TransitionStmt {
  TransitionStmt::Patch(ReadOnlyArray::from_array(patches))
}

///|
/// Mechanically extracted static read/write/state-transition effects from a `TransitionStmt`.
#derive(Eq, Debug)
pub(all) struct BodyEffects {
  w_cols : ReadOnlyArray[ColRef]
  fact_init_cols : ReadOnlyArray[ColRef]
  fact_writes_on_existing : ReadOnlyArray[ColRef]
  r_cols : ReadOnlyArray[ColRef]
  to_states : ReadOnlyArray[String]
  born_to_states : ReadOnlyArray[String]
  existing_to_states : ReadOnlyArray[String]
  pure_add : Bool
  writes_state : Bool
  has_dynamic_state_write : Bool
  deletes_row : Bool
  foreign_owner_writes : ReadOnlyArray[(String, Int32)]
  uses_external_input : Bool
}

///|
priv struct EffectAcc {
  w_seen : Map[ColRef, Bool]
  w_list : Array[ColRef]
  f_seen : Map[ColRef, Bool]
  f_list : Array[ColRef]
  bad_f_seen : Map[ColRef, Bool]
  bad_f_list : Array[ColRef]
  r_seen : Map[ColRef, Bool]
  r_list : Array[ColRef]
  s_seen : Map[String, Bool]
  s_list : Array[String]
  born_s_seen : Map[String, Bool]
  born_s_list : Array[String]
  existing_s_seen : Map[String, Bool]
  existing_s_list : Array[String]
  mut saw_patch : Bool
  mut all_pure_add : Bool
  mut writes_state : Bool
  mut has_dynamic_state_write : Bool
  mut deletes_row : Bool
  foreign_owners : Array[(String, Int32)]
  mut uses_external_input : Bool
}

///|
fn EffectAcc::add_read_expr(
  self : EffectAcc,
  target_ent : String,
  expr : Expr,
) -> Unit {
  if expr_uses_external_input(expr) {
    self.uses_external_input = true
  }
  for c in extract_expr_reads(expr) {
    if !self.r_seen.contains(c) {
      self.r_seen[c] = true
      self.r_list.push(c)
    }
  }
  if expr_uses_target_version(expr) {
    let vc = ColRef::new(target_ent, "_version")
    if !self.r_seen.contains(vc) {
      self.r_seen[vc] = true
      self.r_list.push(vc)
    }
  }
}

///|

///|
fn is_state_col_name(col : String, state_cols : Array[String]) -> Bool {
  for sc in state_cols {
    if col == sc {
      return true
    }
  }
  false
}

///|
fn EffectAcc::record_to_state(
  self : EffectAcc,
  st : String,
  can_run_on_born : Bool,
  can_run_on_existing : Bool,
) -> Unit {
  if !self.s_seen.contains(st) {
    self.s_seen[st] = true
    self.s_list.push(st)
  }
  if can_run_on_born && !self.born_s_seen.contains(st) {
    self.born_s_seen[st] = true
    self.born_s_list.push(st)
  }
  if can_run_on_existing && !self.existing_s_seen.contains(st) {
    self.existing_s_seen[st] = true
    self.existing_s_list.push(st)
  }
}

///|
fn EffectAcc::walk(
  self : EffectAcc,
  expected_owner_id : Int32,
  target_ent : String,
  stmt : TransitionStmt,
  is_pure_born : Bool,
  allow_fact_init : Bool,
  can_run_on_born : Bool,
  can_run_on_existing : Bool,
  state_cols : Array[String],
) -> Unit {
  match stmt {
    Skip | Refuse(..) => ()
    Patch(patches) =>
      for p in patches {
        self.saw_patch = true
        if p.owner_id != expected_owner_id || p.entity != target_ent {
          self.foreign_owners.push((p.entity, p.owner_id))
        }
        let col_ref = ColRef::new(p.entity, p.col)
        match p.kind {
          FieldPatchKind::Set(expr~, is_fact_init~) => {
            self.all_pure_add = false
            self.add_read_expr(target_ent, expr)
            if is_fact_init {
              if is_pure_born {
                if !self.w_seen.contains(col_ref) {
                  self.w_seen[col_ref] = true
                  self.w_list.push(col_ref)
                }
              } else if allow_fact_init {
                if !self.f_seen.contains(col_ref) {
                  self.f_seen[col_ref] = true
                  self.f_list.push(col_ref)
                }
              } else if !self.bad_f_seen.contains(col_ref) {
                self.bad_f_seen[col_ref] = true
                self.bad_f_list.push(col_ref)
              }
            } else if !self.w_seen.contains(col_ref) {
              self.w_seen[col_ref] = true
              self.w_list.push(col_ref)
            }
            if is_state_col_name(p.col, state_cols) {
              self.writes_state = true
              match expr {
                Expr::LitString(st) =>
                  self.record_to_state(st, can_run_on_born, can_run_on_existing)
                _ => self.has_dynamic_state_write = true
              }
            }
          }
          FieldPatchKind::AddDelta(delta~) => {
            self.add_read_expr(target_ent, delta)
            if !self.w_seen.contains(col_ref) {
              self.w_seen[col_ref] = true
              self.w_list.push(col_ref)
            }
            if is_state_col_name(p.col, state_cols) {
              self.writes_state = true
              self.has_dynamic_state_write = true
            }
          }
          FieldPatchKind::SetState(state~) => {
            self.all_pure_add = false
            self.writes_state = true
            if !self.w_seen.contains(col_ref) {
              self.w_seen[col_ref] = true
              self.w_list.push(col_ref)
            }
            self.record_to_state(state, can_run_on_born, can_run_on_existing)
          }
        }
      }
    Delete(del) => {
      self.all_pure_add = false
      self.deletes_row = true
      if del.owner_id != expected_owner_id || del.entity != target_ent {
        self.foreign_owners.push((del.entity, del.owner_id))
      }
    }
    Branch(cond~, then_branch~, else_branch~) => {
      self.add_read_expr(target_ent, cond)
      self.walk(
        expected_owner_id, target_ent, then_branch, is_pure_born, allow_fact_init,
        can_run_on_born, can_run_on_existing, state_cols,
      )
      self.walk(
        expected_owner_id, target_ent, else_branch, is_pure_born, allow_fact_init,
        can_run_on_born, can_run_on_existing, state_cols,
      )
    }
    KeyOrBornBranch(on_born~, on_existing~) => {
      self.all_pure_add = false
      self.walk(
        expected_owner_id, target_ent, on_born, is_pure_born, true, true, false,
        state_cols,
      )
      self.walk(
        expected_owner_id, target_ent, on_existing, false, false, false, true, state_cols,
      )
    }
  }
}

///|
/// Single-source mechanical extraction of static read/write/state-transition metadata
/// directly from a closed `TransitionStmt` AST.
pub fn extract_body_effects(
  expected_owner_id : Int32,
  target_ent : String,
  stmt : TransitionStmt,
  is_pure_born~ : Bool = false,
  is_key_or_born~ : Bool = false,
  state_cols~ : Array[String] = ["state"],
) -> BodyEffects {
  let acc : EffectAcc = {
    w_seen: Map([]),
    w_list: [],
    f_seen: Map([]),
    f_list: [],
    bad_f_seen: Map([]),
    bad_f_list: [],
    r_seen: Map([]),
    r_list: [],
    s_seen: Map([]),
    s_list: [],
    born_s_seen: Map([]),
    born_s_list: [],
    existing_s_seen: Map([]),
    existing_s_list: [],
    saw_patch: false,
    all_pure_add: true,
    writes_state: false,
    has_dynamic_state_write: false,
    deletes_row: false,
    foreign_owners: [],
    uses_external_input: false,
  }
  acc.walk(
    expected_owner_id,
    target_ent,
    stmt,
    is_pure_born,
    is_pure_born,
    is_pure_born || is_key_or_born,
    !is_pure_born,
    state_cols,
  )
  acc.w_list.sort()
  acc.f_list.sort()
  acc.bad_f_list.sort()
  acc.r_list.sort()
  acc.s_list.sort_by(String::lexical_compare)
  acc.born_s_list.sort_by(String::lexical_compare)
  acc.existing_s_list.sort_by(String::lexical_compare)
  {
    w_cols: ReadOnlyArray::from_array(acc.w_list),
    fact_init_cols: ReadOnlyArray::from_array(acc.f_list),
    fact_writes_on_existing: ReadOnlyArray::from_array(acc.bad_f_list),
    r_cols: ReadOnlyArray::from_array(acc.r_list),
    to_states: ReadOnlyArray::from_array(acc.s_list),
    born_to_states: ReadOnlyArray::from_array(acc.born_s_list),
    existing_to_states: ReadOnlyArray::from_array(acc.existing_s_list),
    pure_add: acc.saw_patch && acc.all_pure_add,
    writes_state: acc.writes_state,
    has_dynamic_state_write: acc.has_dynamic_state_write,
    deletes_row: acc.deletes_row,
    foreign_owner_writes: ReadOnlyArray::from_array(acc.foreign_owners),
    uses_external_input: acc.uses_external_input,
  }
}

///|
/// Explicit scalar provenance token for `MatchByColEq` and non-null `Check(c1 != c2)` disambiguation.
#derive(Eq, Hash, Debug)
pub(all) enum ScalarRef {
  ParamScalar(String)
  ConstScalar(String)
  CausePkScalar
}

///|
/// Target row matching specification for actions and cascade rules.
#derive(Eq, Debug)
pub(all) enum MatchSpec {
  MatchBorn(id_expr~ : Expr)
  MatchKeyOrBorn(id_expr~ : Expr)
  MatchConst(const_pk~ : String)
  MatchSelf
  MatchUpFk(fk_col~ : String, parent_ref_col~ : String)
  MatchByColEq(target_col~ : String, scalar~ : ScalarRef, extra_filter~ : Expr?)
}

///|
/// Closed 4-category priority ordering algebra for deterministic collision folding.
#derive(Eq, Debug)
pub(all) enum OrderSpec {
  ConstOrder(Int64)
  TargetColOrder(col~ : String)
  CauseColOrder(col~ : String)
  ArgOrder(expr~ : Expr)
}

///|
/// Immutable runtime/compiler descriptor of a target-owned parameterless `SharedTransition`.
#derive(Eq, Debug)
pub(all) struct SharedTransitionSpec {
  handle_id : Int32
  owner_id : Int32
  name : String
  target_ent : String
  from_states : ReadOnlyArray[String]?
  valid_from_states : ReadOnlyArray[String]?
  transition_tag : String?
  reached_state : String?
  body : TransitionStmt
}

///|
/// Target-owned parameterized transition handle (`NamedTransition[E, P]`).
/// Exported by the entity's owning module; external modules can only bind causes
/// and supply typed parameter expressions without mutating the transition body.
pub struct NamedTransition[E, P] {
  priv handle_id : Int32
  priv owner_id : Int32
  priv name : String
  priv target_ent : String
  priv from_states : ReadOnlyArray[String]?
  priv valid_from_states : ReadOnlyArray[String]?
  priv transition_tag : String?
  priv reached_state : String?
  priv body : TransitionStmt
}

///|
/// Target-owned parameterless closed transition handle (`SharedTransition[E]`).
/// Structurally takes zero external parameter or cause identity and exclusively owns
/// its gating, `transition_tag`, `reached_state`, and `pure_add` semantics.
pub struct SharedTransition[E] {
  priv spec : SharedTransitionSpec
}

///|
/// Target-owned entity birth handle (`NamedBirth[E, P]`).
pub struct NamedBirth[E, P] {
  priv handle_id : Int32
  priv owner_id : Int32
  priv name : String
  priv target_ent : String
  priv is_key_or_born : Bool
  priv body : TransitionStmt
}

///|
fn opt_sorted_array(xs : Array[String]?) -> ReadOnlyArray[String]? {
  match xs {
    None => None
    Some(arr) => {
      let copy = arr.copy()
      copy.sort()
      Some(ReadOnlyArray::from_array(copy))
    }
  }
}

///|
/// Exports a named transition owned by entity `E` (unit parameter type).
pub fn[E] EntityAuthority::export_transition(
  self : EntityAuthority[E],
  name : String,
  body~ : TransitionStmt,
  from_states~ : Array[String]? = None,
  valid_from_states~ : Array[String]? = None,
  transition_tag~ : String? = None,
  reached_state~ : String? = None,
) -> NamedTransition[E, Unit] {
  {
    handle_id: alloc_transition_handle_id(),
    owner_id: self.owner_id,
    name,
    target_ent: self.entity_name,
    from_states: opt_sorted_array(from_states),
    valid_from_states: opt_sorted_array(valid_from_states),
    transition_tag,
    reached_state,
    body,
  }
}

///|
/// Exports a named parameterized transition owned by entity `E` with explicit parameter witness `P`.
pub fn[E, P] EntityAuthority::export_param_transition(
  self : EntityAuthority[E],
  param_marker : P,
  name : String,
  body~ : TransitionStmt,
  from_states~ : Array[String]? = None,
  valid_from_states~ : Array[String]? = None,
  transition_tag~ : String? = None,
  reached_state~ : String? = None,
) -> NamedTransition[E, P] {
  let _ = param_marker
  {
    handle_id: alloc_transition_handle_id(),
    owner_id: self.owner_id,
    name,
    target_ent: self.entity_name,
    from_states: opt_sorted_array(from_states),
    valid_from_states: opt_sorted_array(valid_from_states),
    transition_tag,
    reached_state,
    body,
  }
}

///|
/// Exports a target-owned parameterless closed `SharedTransition[E]`.
pub fn[E] EntityAuthority::export_shared_transition(
  self : EntityAuthority[E],
  name : String,
  body~ : TransitionStmt,
  from_states~ : Array[String]? = None,
  valid_from_states~ : Array[String]? = None,
  transition_tag~ : String? = None,
  reached_state~ : String? = None,
) -> SharedTransition[E] {
  {
    spec: {
      handle_id: alloc_transition_handle_id(),
      owner_id: self.owner_id,
      name,
      target_ent: self.entity_name,
      from_states: opt_sorted_array(from_states),
      valid_from_states: opt_sorted_array(valid_from_states),
      transition_tag,
      reached_state,
      body,
    },
  }
}

///|
/// Exports a target-owned entity birth handle (`MatchBorn` or `MatchKeyOrBorn`).
pub fn[E] EntityAuthority::export_birth(
  self : EntityAuthority[E],
  name : String,
  body~ : TransitionStmt,
  is_key_or_born~ : Bool = false,
) -> NamedBirth[E, Unit] {
  {
    handle_id: alloc_transition_handle_id(),
    owner_id: self.owner_id,
    name,
    target_ent: self.entity_name,
    is_key_or_born,
    body,
  }
}

///|
/// Exports a target-owned parameterized entity birth handle (`NamedBirth[E, P]`).
pub fn[E, P] EntityAuthority::export_param_birth(
  self : EntityAuthority[E],
  param_marker : P,
  name : String,
  body~ : TransitionStmt,
  is_key_or_born~ : Bool = false,
) -> NamedBirth[E, P] {
  let _ = param_marker
  {
    handle_id: alloc_transition_handle_id(),
    owner_id: self.owner_id,
    name,
    target_ent: self.entity_name,
    is_key_or_born,
    body,
  }
}

///|
pub fn[E, P] NamedTransition::handle_id(self : NamedTransition[E, P]) -> Int32 {
  self.handle_id
}

///|
pub fn[E, P] NamedTransition::name(self : NamedTransition[E, P]) -> String {
  self.name
}

///|
pub fn[E, P] NamedTransition::target_entity(
  self : NamedTransition[E, P],
) -> String {
  self.target_ent
}

///|
pub fn[E] SharedTransition::spec(
  self : SharedTransition[E],
) -> SharedTransitionSpec {
  self.spec
}

///|
pub fn[E] SharedTransition::name(self : SharedTransition[E]) -> String {
  self.spec.name
}

///|
pub fn[E, P] NamedBirth::handle_id(self : NamedBirth[E, P]) -> Int32 {
  self.handle_id
}

///|
pub fn[E, P] NamedBirth::name(self : NamedBirth[E, P]) -> String {
  self.name
}
