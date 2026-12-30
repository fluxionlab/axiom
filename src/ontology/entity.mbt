///|
let next_owner_id : Ref[Int32] = Ref(1)

///|
fn alloc_owner_id() -> Int32 {
  let id = next_owner_id.val
  next_owner_id.val = id + 1
  id
}

///|
/// Immutable metadata declaration of a single column on an entity.
#derive(Eq, Debug)
pub(all) struct ColumnDecl {
  name : String
  value_type : ColumnValueType
  role : ColumnRoleKind
  nullable : Bool
  sensitivity : FieldSensitivity
  mutable_ref_target : (String, String)?
  is_blob_ref : Bool
}

///|
/// Target-owned write authority handle for entity witness type `E`.
/// Private fields guarantee external modules cannot forge or construct `EntityAuthority[E]`;
/// `define_entity` requires passing a value of witness type `E` (whose constructor is kept
/// private to the owning module) to prevent external re-issuance.
pub struct EntityAuthority[E] {
  priv owner_id : Int32
  priv entity_name : String
  priv columns : ReadOnlyArray[ColumnDecl]
}

///|
/// Public read-only handle to entity `E`, safe to export across domain modules.
pub struct Entity[E] {
  priv owner_id : Int32
  priv entity_name : String
  priv columns : ReadOnlyArray[ColumnDecl]
}

///|
/// Phantom-typed column handle carrying entity witness `E`, value type `V`,
/// column role `R`, and sensitivity visibility `Vis`.
pub struct Field[E, V, R, Vis] {
  priv owner_id : Int32
  priv entity_name : String
  priv col_name : String
  priv decl : ColumnDecl
}

///|
/// Scoped column minter passed exclusively inside the `define_entity` builder closure.
pub struct FieldMinter[E] {
  priv owner_id : Int32
  priv entity_name : String
  priv cols : Array[ColumnDecl]
}

///|
/// Projected column reference produced only from `ProjectableVis` fields.
#derive(Eq, Debug)
pub struct ProjectedCol {
  priv entity : String
  priv col : String
  priv sensitivity : FieldSensitivity
}

///|
pub fn ProjectedCol::entity(self : ProjectedCol) -> String {
  self.entity
}

///|
pub fn ProjectedCol::col(self : ProjectedCol) -> String {
  self.col
}

///|
pub fn ProjectedCol::sensitivity(self : ProjectedCol) -> FieldSensitivity {
  self.sensitivity
}

///|
/// Defines a new entity bound to the caller's private single-variant witness value `witness : E`.
/// Allocates a monotonic `owner_id` provenance token embedded into `EntityAuthority[E]`,
/// `Entity[E]`, and every minted `Field[E, V, R, Vis]`.
pub fn[E, Cols] define_entity(
  witness : E,
  name : String,
  build : (FieldMinter[E]) -> Cols,
) -> (EntityAuthority[E], Entity[E], Cols) {
  let _ = witness
  let owner_id = alloc_owner_id()
  let minter : FieldMinter[E] = { owner_id, entity_name: name, cols: [], }
  let minted = build(minter)
  let frozen_cols = ReadOnlyArray::from_array(minter.cols)
  let auth : EntityAuthority[E] = {
    owner_id,
    entity_name: name,
    columns: frozen_cols,
  }
  let ent : Entity[E] = { owner_id, entity_name: name, columns: frozen_cols, }
  (auth, ent, minted)
}

///|
/// Internal module-only provenance extractor requiring `@kernel.Cap`.
pub fn[E] authority_owner_id_internal(
  _cap : @kernel.Cap,
  auth : EntityAuthority[E],
) -> Int32 {
  auth.owner_id
}

///|
pub fn[E] EntityAuthority::name(self : EntityAuthority[E]) -> String {
  self.entity_name
}

///|
pub fn[E] EntityAuthority::owner_id(self : EntityAuthority[E]) -> Int32 {
  self.owner_id
}

///|
pub fn[E] EntityAuthority::columns(
  self : EntityAuthority[E],
) -> ReadOnlyArray[ColumnDecl] {
  self.columns
}

///|
pub fn[E] Entity::name(self : Entity[E]) -> String {
  self.entity_name
}

///|
pub fn[E] Entity::owner_id(self : Entity[E]) -> Int32 {
  self.owner_id
}

///|
pub fn[E] Entity::columns(self : Entity[E]) -> ReadOnlyArray[ColumnDecl] {
  self.columns
}

///|
pub fn[E, V, R, Vis] Field::entity_name(self : Field[E, V, R, Vis]) -> String {
  self.entity_name
}

///|
pub fn[E, V, R, Vis] Field::col_name(self : Field[E, V, R, Vis]) -> String {
  self.col_name
}

///|
pub fn[E, V, R, Vis] Field::owner_id(self : Field[E, V, R, Vis]) -> Int32 {
  self.owner_id
}

///|
pub fn[E, V, R, Vis] Field::decl(self : Field[E, V, R, Vis]) -> ColumnDecl {
  self.decl
}

///|
pub fn[E, V, R, Vis] Field::col_ref(self : Field[E, V, R, Vis]) -> ColRef {
  ColRef::new(self.entity_name, self.col_name)
}

///|
/// Reads a target entity column inside a closed `Expr`.
pub fn[E, V, R, Vis] field_expr(field : Field[E, V, R, Vis]) -> Expr {
  Expr::TargetCol(entity=field.entity_name, col=field.col_name)
}

///|
/// Reads a cause entity column inside a closed `Expr`.
pub fn[E, V, R, Vis] cause_field_expr(field : Field[E, V, R, Vis]) -> Expr {
  Expr::CauseCol(entity=field.entity_name, col=field.col_name)
}

///|
/// Reads a column on an explicitly addressed row inside a closed `Expr`.
pub fn[E, V, R, Vis] row_field_expr(
  field : Field[E, V, R, Vis],
  row_id : Expr,
) -> Expr {
  Expr::EntityCol(
    entity=field.entity_name,
    row_id_expr=row_id,
    col=field.col_name,
  )
}

///|
/// Projects a column into an `OutcomeSpec` or `QuerySpec` projection list.
/// Statically rejects `SecretVis` fields via the sealed `ProjectableVis` bound.
pub fn[E, V, R, Vis : ProjectableVis] project_field(
  field : Field[E, V, R, Vis],
) -> ProjectedCol {
  {
    entity: field.entity_name,
    col: field.col_name,
    sensitivity: field.decl.sensitivity,
  }
}

///|
fn[E, V, R, Vis] FieldMinter::mint(
  self : FieldMinter[E],
  name : String,
  value_type : ColumnValueType,
  role : ColumnRoleKind,
  nullable : Bool,
  sensitivity : FieldSensitivity,
  mutable_ref_target : (String, String)?,
  is_blob_ref~ : Bool = false,
) -> Field[E, V, R, Vis] {
  let decl : ColumnDecl = {
    name,
    value_type,
    role,
    nullable,
    sensitivity,
    mutable_ref_target,
    is_blob_ref,
  }
  self.cols.push(decl)
  {
    owner_id: self.owner_id,
    entity_name: self.entity_name,
    col_name: name,
    decl,
  }
}

///|
pub fn[E] FieldMinter::fact_string(
  self : FieldMinter[E],
  name : String,
  nullable~ : Bool = false,
  is_blob_ref~ : Bool = false,
) -> Field[E, String, FactRole, PublicVis] {
  self.mint(
    name,
    ColumnValueType::Text,
    ColumnRoleKind::Fact,
    nullable,
    FieldSensitivity::Public,
    None,
    is_blob_ref~,
  )
}

///|
pub fn[E] FieldMinter::fact_int(
  self : FieldMinter[E],
  name : String,
  nullable~ : Bool = false,
) -> Field[E, Int64, FactRole, PublicVis] {
  self.mint(
    name,
    ColumnValueType::Int64,
    ColumnRoleKind::Fact,
    nullable,
    FieldSensitivity::Public,
    None,
  )
}

///|
pub fn[E] FieldMinter::fact_bool(
  self : FieldMinter[E],
  name : String,
  nullable~ : Bool = false,
) -> Field[E, Bool, FactRole, PublicVis] {
  self.mint(
    name,
    ColumnValueType::Bool,
    ColumnRoleKind::Fact,
    nullable,
    FieldSensitivity::Public,
    None,
  )
}

///|
pub fn[E] FieldMinter::fact_decimal(
  self : FieldMinter[E],
  name : String,
  precision~ : Int32,
  scale~ : Int32,
  nullable~ : Bool = false,
) -> Field[E, DecimalVal, FactRole, PublicVis] {
  self.mint(
    name,
    ColumnValueType::Decimal(precision~, scale~),
    ColumnRoleKind::Fact,
    nullable,
    FieldSensitivity::Public,
    None,
  )
}

///|
pub fn[E] FieldMinter::fact_timestamp(
  self : FieldMinter[E],
  name : String,
  nullable~ : Bool = false,
) -> Field[E, TimestampMs, FactRole, PublicVis] {
  self.mint(
    name,
    ColumnValueType::TimestampMs,
    ColumnRoleKind::Fact,
    nullable,
    FieldSensitivity::Public,
    None,
  )
}

///|
pub fn[E] FieldMinter::fact_json(
  self : FieldMinter[E],
  name : String,
  nullable~ : Bool = false,
) -> Field[E, JsonVal, FactRole, PublicVis] {
  self.mint(
    name,
    ColumnValueType::Json,
    ColumnRoleKind::Fact,
    nullable,
    FieldSensitivity::Public,
    None,
  )
}

///|
pub fn[E] FieldMinter::fact_bytes(
  self : FieldMinter[E],
  name : String,
  nullable~ : Bool = false,
) -> Field[E, Bytes, FactRole, PublicVis] {
  self.mint(
    name,
    ColumnValueType::Bytes,
    ColumnRoleKind::Fact,
    nullable,
    FieldSensitivity::Public,
    None,
  )
}

///|
pub fn[E] FieldMinter::fact_vector(
  self : FieldMinter[E],
  name : String,
  dims~ : Int32,
  nullable~ : Bool = false,
) -> Field[E, VectorVal, FactRole, PublicVis] {
  self.mint(
    name,
    ColumnValueType::Vector(dims~),
    ColumnRoleKind::Fact,
    nullable,
    FieldSensitivity::Public,
    None,
  )
}

///|
pub fn[E] FieldMinter::fact_secret_string(
  self : FieldMinter[E],
  name : String,
  nullable~ : Bool = false,
  is_blob_ref~ : Bool = false,
) -> Field[E, String, FactRole, SecretVis] {
  self.mint(
    name,
    ColumnValueType::Text,
    ColumnRoleKind::Fact,
    nullable,
    FieldSensitivity::Secret,
    None,
    is_blob_ref~,
  )
}

///|
pub fn[E] FieldMinter::fact_secret_int(
  self : FieldMinter[E],
  name : String,
  nullable~ : Bool = false,
) -> Field[E, Int64, FactRole, SecretVis] {
  self.mint(
    name,
    ColumnValueType::Int64,
    ColumnRoleKind::Fact,
    nullable,
    FieldSensitivity::Secret,
    None,
  )
}

///|
pub fn[E] FieldMinter::fact_secret_bool(
  self : FieldMinter[E],
  name : String,
  nullable~ : Bool = false,
) -> Field[E, Bool, FactRole, SecretVis] {
  self.mint(
    name,
    ColumnValueType::Bool,
    ColumnRoleKind::Fact,
    nullable,
    FieldSensitivity::Secret,
    None,
  )
}

///|
pub fn[E] FieldMinter::fact_secret_decimal(
  self : FieldMinter[E],
  name : String,
  precision~ : Int32,
  scale~ : Int32,
  nullable~ : Bool = false,
) -> Field[E, DecimalVal, FactRole, SecretVis] {
  self.mint(
    name,
    ColumnValueType::Decimal(precision~, scale~),
    ColumnRoleKind::Fact,
    nullable,
    FieldSensitivity::Secret,
    None,
  )
}

///|
pub fn[E] FieldMinter::fact_secret_timestamp(
  self : FieldMinter[E],
  name : String,
  nullable~ : Bool = false,
) -> Field[E, TimestampMs, FactRole, SecretVis] {
  self.mint(
    name,
    ColumnValueType::TimestampMs,
    ColumnRoleKind::Fact,
    nullable,
    FieldSensitivity::Secret,
    None,
  )
}

///|
pub fn[E] FieldMinter::fact_secret_json(
  self : FieldMinter[E],
  name : String,
  nullable~ : Bool = false,
) -> Field[E, JsonVal, FactRole, SecretVis] {
  self.mint(
    name,
    ColumnValueType::Json,
    ColumnRoleKind::Fact,
    nullable,
    FieldSensitivity::Secret,
    None,
  )
}

///|
pub fn[E] FieldMinter::fact_secret_bytes(
  self : FieldMinter[E],
  name : String,
  nullable~ : Bool = false,
) -> Field[E, Bytes, FactRole, SecretVis] {
  self.mint(
    name,
    ColumnValueType::Bytes,
    ColumnRoleKind::Fact,
    nullable,
    FieldSensitivity::Secret,
    None,
  )
}

///|
pub fn[E] FieldMinter::fact_secret_vector(
  self : FieldMinter[E],
  name : String,
  dims~ : Int32,
  nullable~ : Bool = false,
) -> Field[E, VectorVal, FactRole, SecretVis] {
  self.mint(
    name,
    ColumnValueType::Vector(dims~),
    ColumnRoleKind::Fact,
    nullable,
    FieldSensitivity::Secret,
    None,
  )
}

///|
pub fn[E] FieldMinter::fact_personal_string(
  self : FieldMinter[E],
  name : String,
  subject_entity~ : String,
  subject_path~ : Array[String],
  nullable~ : Bool = false,
  is_blob_ref~ : Bool = false,
) -> Field[E, String, FactRole, PersonalVis] {
  self.mint(
    name,
    ColumnValueType::Text,
    ColumnRoleKind::Fact,
    nullable,
    FieldSensitivity::Personal(
      subject_entity~,
      subject_path=ReadOnlyArray::from_array(subject_path),
    ),
    None,
    is_blob_ref~,
  )
}

///|
pub fn[E, Target] FieldMinter::fact_ref(
  self : FieldMinter[E],
  target : Entity[Target],
  name : String,
  parent_ref_col~ : String = "id",
  nullable~ : Bool = false,
) -> Field[E, String, ImmutableRefRole[Target], PublicVis] {
  self.mint(
    name,
    ColumnValueType::Text,
    ColumnRoleKind::ImmutableRef(
      target_entity=target.entity_name,
      parent_ref_col~,
    ),
    nullable,
    FieldSensitivity::Public,
    None,
  )
}

///|
pub fn[E] FieldMinter::registered_string(
  self : FieldMinter[E],
  name : String,
  nullable~ : Bool = false,
  is_blob_ref~ : Bool = false,
) -> Field[E, String, RegisteredRole, PublicVis] {
  self.mint(
    name,
    ColumnValueType::Text,
    ColumnRoleKind::Registered,
    nullable,
    FieldSensitivity::Public,
    None,
    is_blob_ref~,
  )
}

///|
pub fn[E] FieldMinter::registered_int(
  self : FieldMinter[E],
  name : String,
  nullable~ : Bool = false,
) -> Field[E, Int64, RegisteredRole, PublicVis] {
  self.mint(
    name,
    ColumnValueType::Int64,
    ColumnRoleKind::Registered,
    nullable,
    FieldSensitivity::Public,
    None,
  )
}

///|
pub fn[E] FieldMinter::registered_bool(
  self : FieldMinter[E],
  name : String,
  nullable~ : Bool = false,
) -> Field[E, Bool, RegisteredRole, PublicVis] {
  self.mint(
    name,
    ColumnValueType::Bool,
    ColumnRoleKind::Registered,
    nullable,
    FieldSensitivity::Public,
    None,
  )
}

///|
pub fn[E] FieldMinter::registered_decimal(
  self : FieldMinter[E],
  name : String,
  precision~ : Int32,
  scale~ : Int32,
  nullable~ : Bool = false,
) -> Field[E, DecimalVal, RegisteredRole, PublicVis] {
  self.mint(
    name,
    ColumnValueType::Decimal(precision~, scale~),
    ColumnRoleKind::Registered,
    nullable,
    FieldSensitivity::Public,
    None,
  )
}

///|
pub fn[E] FieldMinter::registered_timestamp(
  self : FieldMinter[E],
  name : String,
  nullable~ : Bool = true,
) -> Field[E, TimestampMs, RegisteredRole, PublicVis] {
  self.mint(
    name,
    ColumnValueType::TimestampMs,
    ColumnRoleKind::Registered,
    nullable,
    FieldSensitivity::Public,
    None,
  )
}

///|
pub fn[E] FieldMinter::registered_vector(
  self : FieldMinter[E],
  name : String,
  dims~ : Int32,
  nullable~ : Bool = true,
) -> Field[E, VectorVal, RegisteredRole, PublicVis] {
  self.mint(
    name,
    ColumnValueType::Vector(dims~),
    ColumnRoleKind::Registered,
    nullable,
    FieldSensitivity::Public,
    None,
  )
}

///|
pub fn[E] FieldMinter::registered_json(
  self : FieldMinter[E],
  name : String,
  nullable~ : Bool = true,
) -> Field[E, JsonVal, RegisteredRole, PublicVis] {
  self.mint(
    name,
    ColumnValueType::Json,
    ColumnRoleKind::Registered,
    nullable,
    FieldSensitivity::Public,
    None,
  )
}

///|
pub fn[E] FieldMinter::registered_bytes(
  self : FieldMinter[E],
  name : String,
  nullable~ : Bool = true,
) -> Field[E, Bytes, RegisteredRole, PublicVis] {
  self.mint(
    name,
    ColumnValueType::Bytes,
    ColumnRoleKind::Registered,
    nullable,
    FieldSensitivity::Public,
    None,
  )
}

///|
pub fn[E] FieldMinter::registered_secret_string(
  self : FieldMinter[E],
  name : String,
  nullable~ : Bool = false,
  is_blob_ref~ : Bool = false,
) -> Field[E, String, RegisteredRole, SecretVis] {
  self.mint(
    name,
    ColumnValueType::Text,
    ColumnRoleKind::Registered,
    nullable,
    FieldSensitivity::Secret,
    None,
    is_blob_ref~,
  )
}

///|
pub fn[E] FieldMinter::registered_secret_int(
  self : FieldMinter[E],
  name : String,
  nullable~ : Bool = false,
) -> Field[E, Int64, RegisteredRole, SecretVis] {
  self.mint(
    name,
    ColumnValueType::Int64,
    ColumnRoleKind::Registered,
    nullable,
    FieldSensitivity::Secret,
    None,
  )
}

///|
pub fn[E] FieldMinter::registered_secret_bool(
  self : FieldMinter[E],
  name : String,
  nullable~ : Bool = false,
) -> Field[E, Bool, RegisteredRole, SecretVis] {
  self.mint(
    name,
    ColumnValueType::Bool,
    ColumnRoleKind::Registered,
    nullable,
    FieldSensitivity::Secret,
    None,
  )
}

///|
pub fn[E] FieldMinter::registered_secret_decimal(
  self : FieldMinter[E],
  name : String,
  precision~ : Int32,
  scale~ : Int32,
  nullable~ : Bool = false,
) -> Field[E, DecimalVal, RegisteredRole, SecretVis] {
  self.mint(
    name,
    ColumnValueType::Decimal(precision~, scale~),
    ColumnRoleKind::Registered,
    nullable,
    FieldSensitivity::Secret,
    None,
  )
}

///|
pub fn[E] FieldMinter::registered_secret_timestamp(
  self : FieldMinter[E],
  name : String,
  nullable~ : Bool = true,
) -> Field[E, TimestampMs, RegisteredRole, SecretVis] {
  self.mint(
    name,
    ColumnValueType::TimestampMs,
    ColumnRoleKind::Registered,
    nullable,
    FieldSensitivity::Secret,
    None,
  )
}

///|
pub fn[E] FieldMinter::registered_secret_json(
  self : FieldMinter[E],
  name : String,
  nullable~ : Bool = true,
) -> Field[E, JsonVal, RegisteredRole, SecretVis] {
  self.mint(
    name,
    ColumnValueType::Json,
    ColumnRoleKind::Registered,
    nullable,
    FieldSensitivity::Secret,
    None,
  )
}

///|
pub fn[E] FieldMinter::registered_secret_bytes(
  self : FieldMinter[E],
  name : String,
  nullable~ : Bool = true,
) -> Field[E, Bytes, RegisteredRole, SecretVis] {
  self.mint(
    name,
    ColumnValueType::Bytes,
    ColumnRoleKind::Registered,
    nullable,
    FieldSensitivity::Secret,
    None,
  )
}

///|
pub fn[E] FieldMinter::registered_secret_vector(
  self : FieldMinter[E],
  name : String,
  dims~ : Int32,
  nullable~ : Bool = true,
) -> Field[E, VectorVal, RegisteredRole, SecretVis] {
  self.mint(
    name,
    ColumnValueType::Vector(dims~),
    ColumnRoleKind::Registered,
    nullable,
    FieldSensitivity::Secret,
    None,
  )
}

///|
pub fn[E] FieldMinter::registered_personal_string(
  self : FieldMinter[E],
  name : String,
  subject_entity~ : String,
  subject_path~ : Array[String],
  nullable~ : Bool = true,
  is_blob_ref~ : Bool = false,
) -> Field[E, String, RegisteredRole, PersonalVis] {
  self.mint(
    name,
    ColumnValueType::Text,
    ColumnRoleKind::Registered,
    nullable,
    FieldSensitivity::Personal(
      subject_entity~,
      subject_path=ReadOnlyArray::from_array(subject_path),
    ),
    None,
    is_blob_ref~,
  )
}

///|
/// Mints a mutable pointer foreign key (for Lookup / mutable references).
pub fn[E, Target] FieldMinter::registered_ref(
  self : FieldMinter[E],
  target : Entity[Target],
  name : String,
  parent_ref_col~ : String = "id",
  nullable~ : Bool = true,
) -> Field[E, String, RegisteredRole, PublicVis] {
  self.mint(
    name,
    ColumnValueType::Text,
    ColumnRoleKind::Registered,
    nullable,
    FieldSensitivity::Public,
    Some((target.entity_name, parent_ref_col)),
  )
}

///|
/// Mints a mutable self-referential pointer foreign key (e.g. `emp.mgr_id -> emp.id`).
pub fn[E] FieldMinter::registered_self_ref(
  self : FieldMinter[E],
  name : String,
  parent_ref_col~ : String = "id",
  nullable~ : Bool = true,
) -> Field[E, String, RegisteredRole, PublicVis] {
  self.mint(
    name,
    ColumnValueType::Text,
    ColumnRoleKind::Registered,
    nullable,
    FieldSensitivity::Public,
    Some((self.entity_name, parent_ref_col)),
  )
}

///|
/// Mints a finite state-machine column (`StateRole[String]`).
pub fn[E] FieldMinter::state_col(
  self : FieldMinter[E],
  name : String,
  states~ : Array[String],
  initial_states~ : Array[String],
) -> Field[E, String, StateRole[String], PublicVis] {
  self.mint(
    name,
    ColumnValueType::Text,
    ColumnRoleKind::State(
      states=ReadOnlyArray::from_array(states),
      initial_states=ReadOnlyArray::from_array(initial_states),
    ),
    false,
    FieldSensitivity::Public,
    None,
  )
}

///|
/// Mints a finite state-machine column tagged with a domain state enum marker (`StateRole[S]`).
pub fn[E, S] FieldMinter::typed_state_col(
  self : FieldMinter[E],
  state_marker : S,
  name : String,
  states~ : Array[String],
  initial_states~ : Array[String],
) -> Field[E, String, StateRole[S], PublicVis] {
  let _ = state_marker
  self.mint(
    name,
    ColumnValueType::Text,
    ColumnRoleKind::State(
      states=ReadOnlyArray::from_array(states),
      initial_states=ReadOnlyArray::from_array(initial_states),
    ),
    false,
    FieldSensitivity::Public,
    None,
  )
}

///|
pub fn[E] FieldMinter::derived_int(
  self : FieldMinter[E],
  name : String,
  nullable~ : Bool = false,
) -> Field[E, Int64, DerivedRole, PublicVis] {
  self.mint(
    name,
    ColumnValueType::Int64,
    ColumnRoleKind::Derived,
    nullable,
    FieldSensitivity::Public,
    None,
  )
}

///|
pub fn[E] FieldMinter::derived_string(
  self : FieldMinter[E],
  name : String,
  nullable~ : Bool = true,
) -> Field[E, String, DerivedRole, PublicVis] {
  self.mint(
    name,
    ColumnValueType::Text,
    ColumnRoleKind::Derived,
    nullable,
    FieldSensitivity::Public,
    None,
  )
}

///|
pub fn[E] FieldMinter::derived_bool(
  self : FieldMinter[E],
  name : String,
  nullable~ : Bool = false,
) -> Field[E, Bool, DerivedRole, PublicVis] {
  self.mint(
    name,
    ColumnValueType::Bool,
    ColumnRoleKind::Derived,
    nullable,
    FieldSensitivity::Public,
    None,
  )
}

///|
pub fn[E] FieldMinter::derived_decimal(
  self : FieldMinter[E],
  name : String,
  precision~ : Int32,
  scale~ : Int32,
  nullable~ : Bool = true,
) -> Field[E, DecimalVal, DerivedRole, PublicVis] {
  self.mint(
    name,
    ColumnValueType::Decimal(precision~, scale~),
    ColumnRoleKind::Derived,
    nullable,
    FieldSensitivity::Public,
    None,
  )
}

///|
pub fn[E] FieldMinter::derived_timestamp(
  self : FieldMinter[E],
  name : String,
  nullable~ : Bool = true,
) -> Field[E, TimestampMs, DerivedRole, PublicVis] {
  self.mint(
    name,
    ColumnValueType::TimestampMs,
    ColumnRoleKind::Derived,
    nullable,
    FieldSensitivity::Public,
    None,
  )
}

///|
pub fn[E] FieldMinter::derived_json(
  self : FieldMinter[E],
  name : String,
  nullable~ : Bool = true,
) -> Field[E, JsonVal, DerivedRole, PublicVis] {
  self.mint(
    name,
    ColumnValueType::Json,
    ColumnRoleKind::Derived,
    nullable,
    FieldSensitivity::Public,
    None,
  )
}

///|
pub fn[E] FieldMinter::derived_bytes(
  self : FieldMinter[E],
  name : String,
  nullable~ : Bool = true,
) -> Field[E, Bytes, DerivedRole, PublicVis] {
  self.mint(
    name,
    ColumnValueType::Bytes,
    ColumnRoleKind::Derived,
    nullable,
    FieldSensitivity::Public,
    None,
  )
}

///|
pub fn[E] FieldMinter::derived_vector(
  self : FieldMinter[E],
  name : String,
  dims~ : Int32,
  nullable~ : Bool = true,
) -> Field[E, VectorVal, DerivedRole, PublicVis] {
  self.mint(
    name,
    ColumnValueType::Vector(dims~),
    ColumnRoleKind::Derived,
    nullable,
    FieldSensitivity::Public,
    None,
  )
}

///|
pub fn[E] FieldMinter::derived_personal_string(
  self : FieldMinter[E],
  name : String,
  subject_entity~ : String,
  subject_path~ : Array[String],
  nullable~ : Bool = true,
  is_blob_ref~ : Bool = false,
) -> Field[E, String, DerivedRole, PersonalVis] {
  self.mint(
    name,
    ColumnValueType::Text,
    ColumnRoleKind::Derived,
    nullable,
    FieldSensitivity::Personal(
      subject_entity~,
      subject_path=ReadOnlyArray::from_array(subject_path),
    ),
    None,
    is_blob_ref~,
  )
}

///|
pub fn[E] FieldMinter::derived_secret_string(
  self : FieldMinter[E],
  name : String,
  nullable~ : Bool = true,
) -> Field[E, String, DerivedRole, SecretVis] {
  self.mint(
    name,
    ColumnValueType::Text,
    ColumnRoleKind::Derived,
    nullable,
    FieldSensitivity::Secret,
    None,
  )
}

///|
pub fn[E] FieldMinter::fact_personal_int(
  self : FieldMinter[E],
  name : String,
  subject_entity~ : String,
  subject_path~ : Array[String],
  nullable~ : Bool = false,
) -> Field[E, Int64, FactRole, PersonalVis] {
  self.mint(
    name,
    ColumnValueType::Int64,
    ColumnRoleKind::Fact,
    nullable,
    FieldSensitivity::Personal(
      subject_entity~,
      subject_path=ReadOnlyArray::from_array(subject_path),
    ),
    None,
  )
}

///|
pub fn[E] FieldMinter::fact_personal_bool(
  self : FieldMinter[E],
  name : String,
  subject_entity~ : String,
  subject_path~ : Array[String],
  nullable~ : Bool = false,
) -> Field[E, Bool, FactRole, PersonalVis] {
  self.mint(
    name,
    ColumnValueType::Bool,
    ColumnRoleKind::Fact,
    nullable,
    FieldSensitivity::Personal(
      subject_entity~,
      subject_path=ReadOnlyArray::from_array(subject_path),
    ),
    None,
  )
}

///|
pub fn[E] FieldMinter::fact_personal_decimal(
  self : FieldMinter[E],
  name : String,
  precision~ : Int32,
  scale~ : Int32,
  subject_entity~ : String,
  subject_path~ : Array[String],
  nullable~ : Bool = false,
) -> Field[E, DecimalVal, FactRole, PersonalVis] {
  self.mint(
    name,
    ColumnValueType::Decimal(precision~, scale~),
    ColumnRoleKind::Fact,
    nullable,
    FieldSensitivity::Personal(
      subject_entity~,
      subject_path=ReadOnlyArray::from_array(subject_path),
    ),
    None,
  )
}

///|
pub fn[E] FieldMinter::fact_personal_bytes(
  self : FieldMinter[E],
  name : String,
  subject_entity~ : String,
  subject_path~ : Array[String],
  nullable~ : Bool = false,
) -> Field[E, Bytes, FactRole, PersonalVis] {
  self.mint(
    name,
    ColumnValueType::Bytes,
    ColumnRoleKind::Fact,
    nullable,
    FieldSensitivity::Personal(
      subject_entity~,
      subject_path=ReadOnlyArray::from_array(subject_path),
    ),
    None,
  )
}

///|
pub fn[E] FieldMinter::fact_personal_timestamp(
  self : FieldMinter[E],
  name : String,
  subject_entity~ : String,
  subject_path~ : Array[String],
  nullable~ : Bool = false,
) -> Field[E, TimestampMs, FactRole, PersonalVis] {
  self.mint(
    name,
    ColumnValueType::TimestampMs,
    ColumnRoleKind::Fact,
    nullable,
    FieldSensitivity::Personal(
      subject_entity~,
      subject_path=ReadOnlyArray::from_array(subject_path),
    ),
    None,
  )
}

///|
pub fn[E] FieldMinter::fact_personal_json(
  self : FieldMinter[E],
  name : String,
  subject_entity~ : String,
  subject_path~ : Array[String],
  nullable~ : Bool = false,
) -> Field[E, JsonVal, FactRole, PersonalVis] {
  self.mint(
    name,
    ColumnValueType::Json,
    ColumnRoleKind::Fact,
    nullable,
    FieldSensitivity::Personal(
      subject_entity~,
      subject_path=ReadOnlyArray::from_array(subject_path),
    ),
    None,
  )
}

///|
pub fn[E] FieldMinter::fact_personal_vector(
  self : FieldMinter[E],
  name : String,
  dims~ : Int32,
  subject_entity~ : String,
  subject_path~ : Array[String],
  nullable~ : Bool = false,
) -> Field[E, VectorVal, FactRole, PersonalVis] {
  self.mint(
    name,
    ColumnValueType::Vector(dims~),
    ColumnRoleKind::Fact,
    nullable,
    FieldSensitivity::Personal(
      subject_entity~,
      subject_path=ReadOnlyArray::from_array(subject_path),
    ),
    None,
  )
}

///|
pub fn[E] FieldMinter::registered_personal_int(
  self : FieldMinter[E],
  name : String,
  subject_entity~ : String,
  subject_path~ : Array[String],
  nullable~ : Bool = true,
) -> Field[E, Int64, RegisteredRole, PersonalVis] {
  self.mint(
    name,
    ColumnValueType::Int64,
    ColumnRoleKind::Registered,
    nullable,
    FieldSensitivity::Personal(
      subject_entity~,
      subject_path=ReadOnlyArray::from_array(subject_path),
    ),
    None,
  )
}

///|
pub fn[E] FieldMinter::registered_personal_bool(
  self : FieldMinter[E],
  name : String,
  subject_entity~ : String,
  subject_path~ : Array[String],
  nullable~ : Bool = true,
) -> Field[E, Bool, RegisteredRole, PersonalVis] {
  self.mint(
    name,
    ColumnValueType::Bool,
    ColumnRoleKind::Registered,
    nullable,
    FieldSensitivity::Personal(
      subject_entity~,
      subject_path=ReadOnlyArray::from_array(subject_path),
    ),
    None,
  )
}

///|
pub fn[E] FieldMinter::registered_personal_decimal(
  self : FieldMinter[E],
  name : String,
  precision~ : Int32,
  scale~ : Int32,
  subject_entity~ : String,
  subject_path~ : Array[String],
  nullable~ : Bool = true,
) -> Field[E, DecimalVal, RegisteredRole, PersonalVis] {
  self.mint(
    name,
    ColumnValueType::Decimal(precision~, scale~),
    ColumnRoleKind::Registered,
    nullable,
    FieldSensitivity::Personal(
      subject_entity~,
      subject_path=ReadOnlyArray::from_array(subject_path),
    ),
    None,
  )
}

///|
pub fn[E] FieldMinter::registered_personal_bytes(
  self : FieldMinter[E],
  name : String,
  subject_entity~ : String,
  subject_path~ : Array[String],
  nullable~ : Bool = true,
) -> Field[E, Bytes, RegisteredRole, PersonalVis] {
  self.mint(
    name,
    ColumnValueType::Bytes,
    ColumnRoleKind::Registered,
    nullable,
    FieldSensitivity::Personal(
      subject_entity~,
      subject_path=ReadOnlyArray::from_array(subject_path),
    ),
    None,
  )
}

///|
pub fn[E] FieldMinter::registered_personal_timestamp(
  self : FieldMinter[E],
  name : String,
  subject_entity~ : String,
  subject_path~ : Array[String],
  nullable~ : Bool = true,
) -> Field[E, TimestampMs, RegisteredRole, PersonalVis] {
  self.mint(
    name,
    ColumnValueType::TimestampMs,
    ColumnRoleKind::Registered,
    nullable,
    FieldSensitivity::Personal(
      subject_entity~,
      subject_path=ReadOnlyArray::from_array(subject_path),
    ),
    None,
  )
}

///|
pub fn[E] FieldMinter::registered_personal_json(
  self : FieldMinter[E],
  name : String,
  subject_entity~ : String,
  subject_path~ : Array[String],
  nullable~ : Bool = true,
) -> Field[E, JsonVal, RegisteredRole, PersonalVis] {
  self.mint(
    name,
    ColumnValueType::Json,
    ColumnRoleKind::Registered,
    nullable,
    FieldSensitivity::Personal(
      subject_entity~,
      subject_path=ReadOnlyArray::from_array(subject_path),
    ),
    None,
  )
}

///|
pub fn[E] FieldMinter::registered_personal_vector(
  self : FieldMinter[E],
  name : String,
  dims~ : Int32,
  subject_entity~ : String,
  subject_path~ : Array[String],
  nullable~ : Bool = true,
) -> Field[E, VectorVal, RegisteredRole, PersonalVis] {
  self.mint(
    name,
    ColumnValueType::Vector(dims~),
    ColumnRoleKind::Registered,
    nullable,
    FieldSensitivity::Personal(
      subject_entity~,
      subject_path=ReadOnlyArray::from_array(subject_path),
    ),
    None,
  )
}

///|
pub fn[E] FieldMinter::derived_personal_int(
  self : FieldMinter[E],
  name : String,
  subject_entity~ : String,
  subject_path~ : Array[String],
  nullable~ : Bool = false,
) -> Field[E, Int64, DerivedRole, PersonalVis] {
  self.mint(
    name,
    ColumnValueType::Int64,
    ColumnRoleKind::Derived,
    nullable,
    FieldSensitivity::Personal(
      subject_entity~,
      subject_path=ReadOnlyArray::from_array(subject_path),
    ),
    None,
  )
}

///|
pub fn[E] FieldMinter::derived_personal_bool(
  self : FieldMinter[E],
  name : String,
  subject_entity~ : String,
  subject_path~ : Array[String],
  nullable~ : Bool = false,
) -> Field[E, Bool, DerivedRole, PersonalVis] {
  self.mint(
    name,
    ColumnValueType::Bool,
    ColumnRoleKind::Derived,
    nullable,
    FieldSensitivity::Personal(
      subject_entity~,
      subject_path=ReadOnlyArray::from_array(subject_path),
    ),
    None,
  )
}

///|
pub fn[E] FieldMinter::derived_personal_decimal(
  self : FieldMinter[E],
  name : String,
  precision~ : Int32,
  scale~ : Int32,
  subject_entity~ : String,
  subject_path~ : Array[String],
  nullable~ : Bool = true,
) -> Field[E, DecimalVal, DerivedRole, PersonalVis] {
  self.mint(
    name,
    ColumnValueType::Decimal(precision~, scale~),
    ColumnRoleKind::Derived,
    nullable,
    FieldSensitivity::Personal(
      subject_entity~,
      subject_path=ReadOnlyArray::from_array(subject_path),
    ),
    None,
  )
}

///|
pub fn[E] FieldMinter::derived_personal_timestamp(
  self : FieldMinter[E],
  name : String,
  subject_entity~ : String,
  subject_path~ : Array[String],
  nullable~ : Bool = true,
) -> Field[E, TimestampMs, DerivedRole, PersonalVis] {
  self.mint(
    name,
    ColumnValueType::TimestampMs,
    ColumnRoleKind::Derived,
    nullable,
    FieldSensitivity::Personal(
      subject_entity~,
      subject_path=ReadOnlyArray::from_array(subject_path),
    ),
    None,
  )
}

///|
pub fn[E] FieldMinter::derived_personal_json(
  self : FieldMinter[E],
  name : String,
  subject_entity~ : String,
  subject_path~ : Array[String],
  nullable~ : Bool = true,
) -> Field[E, JsonVal, DerivedRole, PersonalVis] {
  self.mint(
    name,
    ColumnValueType::Json,
    ColumnRoleKind::Derived,
    nullable,
    FieldSensitivity::Personal(
      subject_entity~,
      subject_path=ReadOnlyArray::from_array(subject_path),
    ),
    None,
  )
}

///|
pub fn[E] FieldMinter::derived_personal_bytes(
  self : FieldMinter[E],
  name : String,
  subject_entity~ : String,
  subject_path~ : Array[String],
  nullable~ : Bool = true,
) -> Field[E, Bytes, DerivedRole, PersonalVis] {
  self.mint(
    name,
    ColumnValueType::Bytes,
    ColumnRoleKind::Derived,
    nullable,
    FieldSensitivity::Personal(
      subject_entity~,
      subject_path=ReadOnlyArray::from_array(subject_path),
    ),
    None,
  )
}

///|
pub fn[E] FieldMinter::derived_personal_vector(
  self : FieldMinter[E],
  name : String,
  dims~ : Int32,
  subject_entity~ : String,
  subject_path~ : Array[String],
  nullable~ : Bool = true,
) -> Field[E, VectorVal, DerivedRole, PersonalVis] {
  self.mint(
    name,
    ColumnValueType::Vector(dims~),
    ColumnRoleKind::Derived,
    nullable,
    FieldSensitivity::Personal(
      subject_entity~,
      subject_path=ReadOnlyArray::from_array(subject_path),
    ),
    None,
  )
}

///|
pub fn[E] FieldMinter::derived_secret_int(
  self : FieldMinter[E],
  name : String,
  nullable~ : Bool = false,
) -> Field[E, Int64, DerivedRole, SecretVis] {
  self.mint(
    name,
    ColumnValueType::Int64,
    ColumnRoleKind::Derived,
    nullable,
    FieldSensitivity::Secret,
    None,
  )
}

///|
pub fn[E] FieldMinter::derived_secret_bool(
  self : FieldMinter[E],
  name : String,
  nullable~ : Bool = false,
) -> Field[E, Bool, DerivedRole, SecretVis] {
  self.mint(
    name,
    ColumnValueType::Bool,
    ColumnRoleKind::Derived,
    nullable,
    FieldSensitivity::Secret,
    None,
  )
}

///|
pub fn[E] FieldMinter::derived_secret_decimal(
  self : FieldMinter[E],
  name : String,
  precision~ : Int32,
  scale~ : Int32,
  nullable~ : Bool = true,
) -> Field[E, DecimalVal, DerivedRole, SecretVis] {
  self.mint(
    name,
    ColumnValueType::Decimal(precision~, scale~),
    ColumnRoleKind::Derived,
    nullable,
    FieldSensitivity::Secret,
    None,
  )
}

///|
pub fn[E] FieldMinter::derived_secret_timestamp(
  self : FieldMinter[E],
  name : String,
  nullable~ : Bool = true,
) -> Field[E, TimestampMs, DerivedRole, SecretVis] {
  self.mint(
    name,
    ColumnValueType::TimestampMs,
    ColumnRoleKind::Derived,
    nullable,
    FieldSensitivity::Secret,
    None,
  )
}

///|
pub fn[E] FieldMinter::derived_secret_json(
  self : FieldMinter[E],
  name : String,
  nullable~ : Bool = true,
) -> Field[E, JsonVal, DerivedRole, SecretVis] {
  self.mint(
    name,
    ColumnValueType::Json,
    ColumnRoleKind::Derived,
    nullable,
    FieldSensitivity::Secret,
    None,
  )
}

///|
pub fn[E] FieldMinter::derived_secret_bytes(
  self : FieldMinter[E],
  name : String,
  nullable~ : Bool = true,
) -> Field[E, Bytes, DerivedRole, SecretVis] {
  self.mint(
    name,
    ColumnValueType::Bytes,
    ColumnRoleKind::Derived,
    nullable,
    FieldSensitivity::Secret,
    None,
  )
}

///|
pub fn[E] FieldMinter::derived_secret_vector(
  self : FieldMinter[E],
  name : String,
  dims~ : Int32,
  nullable~ : Bool = true,
) -> Field[E, VectorVal, DerivedRole, SecretVis] {
  self.mint(
    name,
    ColumnValueType::Vector(dims~),
    ColumnRoleKind::Derived,
    nullable,
    FieldSensitivity::Secret,
    None,
  )
}

///|
pub fn[E] FieldMinter::fact_secret_personal_string(
  self : FieldMinter[E],
  name : String,
  subject_entity~ : String,
  subject_path~ : Array[String],
  nullable~ : Bool = false,
  is_blob_ref~ : Bool = false,
) -> Field[E, String, FactRole, SecretVis] {
  self.mint(
    name,
    ColumnValueType::Text,
    ColumnRoleKind::Fact,
    nullable,
    FieldSensitivity::SecretPersonal(
      subject_entity~,
      subject_path=ReadOnlyArray::from_array(subject_path),
    ),
    None,
    is_blob_ref~,
  )
}

///|
pub fn[E] FieldMinter::fact_secret_personal_int(
  self : FieldMinter[E],
  name : String,
  subject_entity~ : String,
  subject_path~ : Array[String],
  nullable~ : Bool = false,
) -> Field[E, Int64, FactRole, SecretVis] {
  self.mint(
    name,
    ColumnValueType::Int64,
    ColumnRoleKind::Fact,
    nullable,
    FieldSensitivity::SecretPersonal(
      subject_entity~,
      subject_path=ReadOnlyArray::from_array(subject_path),
    ),
    None,
  )
}

///|
pub fn[E] FieldMinter::fact_secret_personal_bool(
  self : FieldMinter[E],
  name : String,
  subject_entity~ : String,
  subject_path~ : Array[String],
  nullable~ : Bool = false,
) -> Field[E, Bool, FactRole, SecretVis] {
  self.mint(
    name,
    ColumnValueType::Bool,
    ColumnRoleKind::Fact,
    nullable,
    FieldSensitivity::SecretPersonal(
      subject_entity~,
      subject_path=ReadOnlyArray::from_array(subject_path),
    ),
    None,
  )
}

///|
pub fn[E] FieldMinter::fact_secret_personal_decimal(
  self : FieldMinter[E],
  name : String,
  precision~ : Int32,
  scale~ : Int32,
  subject_entity~ : String,
  subject_path~ : Array[String],
  nullable~ : Bool = false,
) -> Field[E, DecimalVal, FactRole, SecretVis] {
  self.mint(
    name,
    ColumnValueType::Decimal(precision~, scale~),
    ColumnRoleKind::Fact,
    nullable,
    FieldSensitivity::SecretPersonal(
      subject_entity~,
      subject_path=ReadOnlyArray::from_array(subject_path),
    ),
    None,
  )
}

///|
pub fn[E] FieldMinter::fact_secret_personal_bytes(
  self : FieldMinter[E],
  name : String,
  subject_entity~ : String,
  subject_path~ : Array[String],
  nullable~ : Bool = false,
) -> Field[E, Bytes, FactRole, SecretVis] {
  self.mint(
    name,
    ColumnValueType::Bytes,
    ColumnRoleKind::Fact,
    nullable,
    FieldSensitivity::SecretPersonal(
      subject_entity~,
      subject_path=ReadOnlyArray::from_array(subject_path),
    ),
    None,
  )
}

///|
pub fn[E] FieldMinter::fact_secret_personal_timestamp(
  self : FieldMinter[E],
  name : String,
  subject_entity~ : String,
  subject_path~ : Array[String],
  nullable~ : Bool = false,
) -> Field[E, TimestampMs, FactRole, SecretVis] {
  self.mint(
    name,
    ColumnValueType::TimestampMs,
    ColumnRoleKind::Fact,
    nullable,
    FieldSensitivity::SecretPersonal(
      subject_entity~,
      subject_path=ReadOnlyArray::from_array(subject_path),
    ),
    None,
  )
}

///|
pub fn[E] FieldMinter::fact_secret_personal_json(
  self : FieldMinter[E],
  name : String,
  subject_entity~ : String,
  subject_path~ : Array[String],
  nullable~ : Bool = false,
) -> Field[E, JsonVal, FactRole, SecretVis] {
  self.mint(
    name,
    ColumnValueType::Json,
    ColumnRoleKind::Fact,
    nullable,
    FieldSensitivity::SecretPersonal(
      subject_entity~,
      subject_path=ReadOnlyArray::from_array(subject_path),
    ),
    None,
  )
}

///|
pub fn[E] FieldMinter::fact_secret_personal_vector(
  self : FieldMinter[E],
  name : String,
  dims~ : Int32,
  subject_entity~ : String,
  subject_path~ : Array[String],
  nullable~ : Bool = false,
) -> Field[E, VectorVal, FactRole, SecretVis] {
  self.mint(
    name,
    ColumnValueType::Vector(dims~),
    ColumnRoleKind::Fact,
    nullable,
    FieldSensitivity::SecretPersonal(
      subject_entity~,
      subject_path=ReadOnlyArray::from_array(subject_path),
    ),
    None,
  )
}

///|
pub fn[E] FieldMinter::registered_secret_personal_string(
  self : FieldMinter[E],
  name : String,
  subject_entity~ : String,
  subject_path~ : Array[String],
  nullable~ : Bool = true,
  is_blob_ref~ : Bool = false,
) -> Field[E, String, RegisteredRole, SecretVis] {
  self.mint(
    name,
    ColumnValueType::Text,
    ColumnRoleKind::Registered,
    nullable,
    FieldSensitivity::SecretPersonal(
      subject_entity~,
      subject_path=ReadOnlyArray::from_array(subject_path),
    ),
    None,
    is_blob_ref~,
  )
}

///|
pub fn[E] FieldMinter::registered_secret_personal_int(
  self : FieldMinter[E],
  name : String,
  subject_entity~ : String,
  subject_path~ : Array[String],
  nullable~ : Bool = true,
) -> Field[E, Int64, RegisteredRole, SecretVis] {
  self.mint(
    name,
    ColumnValueType::Int64,
    ColumnRoleKind::Registered,
    nullable,
    FieldSensitivity::SecretPersonal(
      subject_entity~,
      subject_path=ReadOnlyArray::from_array(subject_path),
    ),
    None,
  )
}

///|
pub fn[E] FieldMinter::registered_secret_personal_bool(
  self : FieldMinter[E],
  name : String,
  subject_entity~ : String,
  subject_path~ : Array[String],
  nullable~ : Bool = true,
) -> Field[E, Bool, RegisteredRole, SecretVis] {
  self.mint(
    name,
    ColumnValueType::Bool,
    ColumnRoleKind::Registered,
    nullable,
    FieldSensitivity::SecretPersonal(
      subject_entity~,
      subject_path=ReadOnlyArray::from_array(subject_path),
    ),
    None,
  )
}

///|
pub fn[E] FieldMinter::registered_secret_personal_decimal(
  self : FieldMinter[E],
  name : String,
  precision~ : Int32,
  scale~ : Int32,
  subject_entity~ : String,
  subject_path~ : Array[String],
  nullable~ : Bool = true,
) -> Field[E, DecimalVal, RegisteredRole, SecretVis] {
  self.mint(
    name,
    ColumnValueType::Decimal(precision~, scale~),
    ColumnRoleKind::Registered,
    nullable,
    FieldSensitivity::SecretPersonal(
      subject_entity~,
      subject_path=ReadOnlyArray::from_array(subject_path),
    ),
    None,
  )
}

///|
pub fn[E] FieldMinter::registered_secret_personal_bytes(
  self : FieldMinter[E],
  name : String,
  subject_entity~ : String,
  subject_path~ : Array[String],
  nullable~ : Bool = true,
) -> Field[E, Bytes, RegisteredRole, SecretVis] {
  self.mint(
    name,
    ColumnValueType::Bytes,
    ColumnRoleKind::Registered,
    nullable,
    FieldSensitivity::SecretPersonal(
      subject_entity~,
      subject_path=ReadOnlyArray::from_array(subject_path),
    ),
    None,
  )
}

///|
pub fn[E] FieldMinter::registered_secret_personal_timestamp(
  self : FieldMinter[E],
  name : String,
  subject_entity~ : String,
  subject_path~ : Array[String],
  nullable~ : Bool = true,
) -> Field[E, TimestampMs, RegisteredRole, SecretVis] {
  self.mint(
    name,
    ColumnValueType::TimestampMs,
    ColumnRoleKind::Registered,
    nullable,
    FieldSensitivity::SecretPersonal(
      subject_entity~,
      subject_path=ReadOnlyArray::from_array(subject_path),
    ),
    None,
  )
}

///|
pub fn[E] FieldMinter::registered_secret_personal_json(
  self : FieldMinter[E],
  name : String,
  subject_entity~ : String,
  subject_path~ : Array[String],
  nullable~ : Bool = true,
) -> Field[E, JsonVal, RegisteredRole, SecretVis] {
  self.mint(
    name,
    ColumnValueType::Json,
    ColumnRoleKind::Registered,
    nullable,
    FieldSensitivity::SecretPersonal(
      subject_entity~,
      subject_path=ReadOnlyArray::from_array(subject_path),
    ),
    None,
  )
}

///|
pub fn[E] FieldMinter::registered_secret_personal_vector(
  self : FieldMinter[E],
  name : String,
  dims~ : Int32,
  subject_entity~ : String,
  subject_path~ : Array[String],
  nullable~ : Bool = true,
) -> Field[E, VectorVal, RegisteredRole, SecretVis] {
  self.mint(
    name,
    ColumnValueType::Vector(dims~),
    ColumnRoleKind::Registered,
    nullable,
    FieldSensitivity::SecretPersonal(
      subject_entity~,
      subject_path=ReadOnlyArray::from_array(subject_path),
    ),
    None,
  )
}

///|
pub fn[E] FieldMinter::derived_secret_personal_string(
  self : FieldMinter[E],
  name : String,
  subject_entity~ : String,
  subject_path~ : Array[String],
  nullable~ : Bool = true,
  is_blob_ref~ : Bool = false,
) -> Field[E, String, DerivedRole, SecretVis] {
  self.mint(
    name,
    ColumnValueType::Text,
    ColumnRoleKind::Derived,
    nullable,
    FieldSensitivity::SecretPersonal(
      subject_entity~,
      subject_path=ReadOnlyArray::from_array(subject_path),
    ),
    None,
    is_blob_ref~,
  )
}

///|
pub fn[E] FieldMinter::derived_secret_personal_int(
  self : FieldMinter[E],
  name : String,
  subject_entity~ : String,
  subject_path~ : Array[String],
  nullable~ : Bool = false,
) -> Field[E, Int64, DerivedRole, SecretVis] {
  self.mint(
    name,
    ColumnValueType::Int64,
    ColumnRoleKind::Derived,
    nullable,
    FieldSensitivity::SecretPersonal(
      subject_entity~,
      subject_path=ReadOnlyArray::from_array(subject_path),
    ),
    None,
  )
}

///|
pub fn[E] FieldMinter::derived_secret_personal_bool(
  self : FieldMinter[E],
  name : String,
  subject_entity~ : String,
  subject_path~ : Array[String],
  nullable~ : Bool = false,
) -> Field[E, Bool, DerivedRole, SecretVis] {
  self.mint(
    name,
    ColumnValueType::Bool,
    ColumnRoleKind::Derived,
    nullable,
    FieldSensitivity::SecretPersonal(
      subject_entity~,
      subject_path=ReadOnlyArray::from_array(subject_path),
    ),
    None,
  )
}

///|
pub fn[E] FieldMinter::derived_secret_personal_decimal(
  self : FieldMinter[E],
  name : String,
  precision~ : Int32,
  scale~ : Int32,
  subject_entity~ : String,
  subject_path~ : Array[String],
  nullable~ : Bool = true,
) -> Field[E, DecimalVal, DerivedRole, SecretVis] {
  self.mint(
    name,
    ColumnValueType::Decimal(precision~, scale~),
    ColumnRoleKind::Derived,
    nullable,
    FieldSensitivity::SecretPersonal(
      subject_entity~,
      subject_path=ReadOnlyArray::from_array(subject_path),
    ),
    None,
  )
}

///|
pub fn[E] FieldMinter::derived_secret_personal_timestamp(
  self : FieldMinter[E],
  name : String,
  subject_entity~ : String,
  subject_path~ : Array[String],
  nullable~ : Bool = true,
) -> Field[E, TimestampMs, DerivedRole, SecretVis] {
  self.mint(
    name,
    ColumnValueType::TimestampMs,
    ColumnRoleKind::Derived,
    nullable,
    FieldSensitivity::SecretPersonal(
      subject_entity~,
      subject_path=ReadOnlyArray::from_array(subject_path),
    ),
    None,
  )
}

///|
pub fn[E] FieldMinter::derived_secret_personal_json(
  self : FieldMinter[E],
  name : String,
  subject_entity~ : String,
  subject_path~ : Array[String],
  nullable~ : Bool = true,
) -> Field[E, JsonVal, DerivedRole, SecretVis] {
  self.mint(
    name,
    ColumnValueType::Json,
    ColumnRoleKind::Derived,
    nullable,
    FieldSensitivity::SecretPersonal(
      subject_entity~,
      subject_path=ReadOnlyArray::from_array(subject_path),
    ),
    None,
  )
}

///|
pub fn[E] FieldMinter::derived_secret_personal_bytes(
  self : FieldMinter[E],
  name : String,
  subject_entity~ : String,
  subject_path~ : Array[String],
  nullable~ : Bool = true,
) -> Field[E, Bytes, DerivedRole, SecretVis] {
  self.mint(
    name,
    ColumnValueType::Bytes,
    ColumnRoleKind::Derived,
    nullable,
    FieldSensitivity::SecretPersonal(
      subject_entity~,
      subject_path=ReadOnlyArray::from_array(subject_path),
    ),
    None,
  )
}

///|
pub fn[E] FieldMinter::derived_secret_personal_vector(
  self : FieldMinter[E],
  name : String,
  dims~ : Int32,
  subject_entity~ : String,
  subject_path~ : Array[String],
  nullable~ : Bool = true,
) -> Field[E, VectorVal, DerivedRole, SecretVis] {
  self.mint(
    name,
    ColumnValueType::Vector(dims~),
    ColumnRoleKind::Derived,
    nullable,
    FieldSensitivity::SecretPersonal(
      subject_entity~,
      subject_path=ReadOnlyArray::from_array(subject_path),
    ),
    None,
  )
}
