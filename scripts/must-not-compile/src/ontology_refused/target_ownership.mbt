///|
enum LocalBox {
  BoxWitness
}

///|
struct LocalCols {
  fact_id : @ontology.Field[
    LocalBox,
    String,
    @ontology.FactRole,
    @ontology.PublicVis,
  ]
  fact_num : @ontology.Field[
    LocalBox,
    Int64,
    @ontology.FactRole,
    @ontology.PublicVis,
  ]
  reg_note : @ontology.Field[
    LocalBox,
    String,
    @ontology.RegisteredRole,
    @ontology.PublicVis,
  ]
  derived_total : @ontology.Field[
    LocalBox,
    Int64,
    @ontology.DerivedRole,
    @ontology.PublicVis,
  ]
}

///|
let local_bundle : (
  @ontology.EntityAuthority[LocalBox],
  @ontology.Entity[LocalBox],
  LocalCols,
) = @ontology.define_entity(BoxWitness, "LocalBox", fn(m) {
  {
    fact_id: m.fact_string("id"),
    fact_num: m.fact_int("fact_num"),
    reg_note: m.registered_string("note"),
    derived_total: m.derived_int("derived_total"),
  }
})

///|
let local_auth : @ontology.EntityAuthority[LocalBox] = local_bundle.0

///|
let local_cols : LocalCols = local_bundle.2

///|
/// N1: Cannot patch an immutable FactRole column (`patch_set[R : PatchableRole]`).
fn n1_cannot_patch_fact_col() -> @ontology.FieldPatch {
  @ontology.patch_set(local_auth, local_cols.fact_id, @ontology.Expr::LitString("x")) //! 4018
}

///|
/// N2: Cannot patch a DerivedRole column (`patch_set[R : PatchableRole]`).
fn n2_cannot_patch_derived_col() -> @ontology.FieldPatch {
  @ontology.patch_set(local_auth, local_cols.derived_total, @ontology.Expr::LitInt(1L)) //! 4018
}

///|
/// N2b: Cannot assign a DerivedRole column at entity birth (`birth_set[R : BirthAssignableRole]`).
fn n2b_cannot_birth_assign_derived_col() -> @ontology.FieldPatch {
  @ontology.birth_set(local_auth, local_cols.derived_total, @ontology.Expr::LitInt(1L)) //! 4018
}

///|
/// N1b: Cannot delta-add an immutable FactRole numeric column (`patch_add[R : PatchableRole]`).
fn n1b_cannot_patch_add_fact_col() -> @ontology.FieldPatch {
  @ontology.patch_add(local_auth, local_cols.fact_num, @ontology.Expr::LitInt(1L)) //! 4018
}

///|
/// N1c: Cannot delta-add a non-numeric String column (`patch_add[V : NumericValue]`).
fn n1c_cannot_patch_add_non_numeric_col() -> @ontology.FieldPatch {
  @ontology.patch_add(local_auth, local_cols.reg_note, @ontology.Expr::LitInt(1L)) //! 4018
}

///|
/// N3: Cannot project a SecretVis column (`project_field[Vis : ProjectableVis]`).
fn n3_cannot_project_secret_col() -> @ontology.ProjectedCol {
  @ontology.project_field(@domain_fixture.order_cols.secret_token) //! 4018
}

///|
/// N3b: Cannot project a SecretPersonal (`SecretVis`) column (`project_field[Vis : ProjectableVis]`, `F-04`).
fn n3b_cannot_project_secret_personal_col() -> @ontology.ProjectedCol {
  @ontology.project_field(@domain_fixture.order_cols.secret_personal_token) //! 4018
}

///|
/// N3c: Cannot project symmetric `fact_secret_int` (`SecretVis`) column (`R3-D-03`).
fn n3c_cannot_project_fact_secret_int_col() -> @ontology.ProjectedCol {
  @ontology.project_field(@domain_fixture.order_cols.secret_pin) //! 4018
}

///|
/// N3d: Cannot project symmetric `registered_secret_json` (`SecretVis`) column (`R3-D-03`).
fn n3d_cannot_project_registered_secret_json_col() -> @ontology.ProjectedCol {
  @ontology.project_field(@domain_fixture.order_cols.secret_meta) //! 4018
}

///|
/// N3e: Cannot project symmetric `derived_secret_bytes` (`SecretVis`) column (`R3-D-03`).
fn n3e_cannot_project_derived_secret_bytes_col() -> @ontology.ProjectedCol {
  @ontology.project_field(@domain_fixture.order_cols.derived_secret_digest) //! 4018
}

///|
/// N4a: External module cannot patch `@domain_fixture.Order` fields with its own `EntityAuthority[LocalBox]`.
fn n4a_cannot_cross_module_forge_patch() -> @ontology.FieldPatch {
  @ontology.patch_set(local_auth, @domain_fixture.order_cols.amount, @ontology.Expr::LitInt(0L)) //! 4014 4018
}

///|
/// N4b: External module cannot construct abstract `FieldPatch` literal directly.
fn n4b_cannot_construct_field_patch_literal() -> @ontology.FieldPatch {
  @ontology.FieldPatch::{ owner_id: 1, entity: "Order", col: "amount", kind: @ontology.FieldPatchKind::Set(expr=@ontology.Expr::LitInt(0L), is_fact_init=false) } //! 4033 4036
}

///|
/// N4c: External module cannot construct abstract `EntityAuthority` literal directly.
fn n4c_cannot_construct_entity_authority_literal() -> @ontology.EntityAuthority[@domain_fixture.Order] {
  @ontology.EntityAuthority::{ owner_id: 1, entity_name: "Order", columns: ReadOnlyArray::from_array([]) } //! 4033 4036
}

///|
/// N4d: External module cannot construct abstract `RowDelete` literal directly (`F-06`).
fn n4d_cannot_construct_row_delete_literal() -> @ontology.RowDelete {
  @ontology.RowDelete::{ owner_id: 1, entity: "Order" } //! 4033 4036
}

///|
/// N5a: External module cannot invoke `@kernel.Cap`-gated ontology internal extractor.
fn n5a_cannot_call_ontology_internal_without_cap() -> Int32 {
  @ontology.authority_owner_id_internal(0, local_auth) //! 4014
}

///|
/// N5b: External module cannot invoke `@kernel.Cap`-gated plan internal seal extractor.
fn n5b_cannot_call_plan_internal_without_cap(p : @plan.CompiledPlan) -> Int32 {
  @plan.compiled_plan_internal_seal(0, p) //! 4014
}

///|
/// N6a: External module cannot implement sealed `PatchableRole` trait.
struct ForgedPatchRole {}

///|
impl @ontology.PatchableRole for ForgedPatchRole //! 4145

///|
/// N6b: External module cannot implement sealed `BirthAssignableRole` trait.
struct ForgedBirthRole {}

///|
impl @ontology.BirthAssignableRole for ForgedBirthRole //! 4145

///|
/// N6c: External module cannot implement sealed `ProjectableVis` trait.
struct ForgedVis {}

///|
impl @ontology.ProjectableVis for ForgedVis //! 4145

///|
/// N6d: External module cannot implement sealed `NumericValue` trait.
struct ForgedNum {}

///|
impl @ontology.NumericValue for ForgedNum //! 4145

///|
/// N7: External module cannot construct private `@domain_fixture.Order::Witness` to re-issue `EntityAuthority[Order]`.
fn n7_cannot_reissue_external_entity_authority() -> (
  @ontology.EntityAuthority[@domain_fixture.Order],
  @ontology.Entity[@domain_fixture.Order],
  Unit,
) {
  @ontology.define_entity(@domain_fixture.Order::Witness, "Order", fn(_m) { () }) //! 4029
}

///|
/// Q10: Policy-only `has(..)` (`PolicyExpr`) cannot be used inside a query filter (`Expr`).
fn q10_query_cannot_use_policy_has() -> @ontology.QueryFilter {
  @ontology.query_where(@ontology.policy_has("Order", @ontology.PolicyExpr::AllowAll)) //! 4014
}
