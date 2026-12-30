///|
/// Regression tests for GitHub Issue #74 (Item 3):
/// `DerivedRole` `Vector` `FieldMinter` completeness (`32/32` parity with `FactRole` and `RegisteredRole`):
/// - `FieldMinter::derived_vector`
/// - `FieldMinter::derived_secret_vector`
/// - `FieldMinter::derived_personal_vector`
/// - `FieldMinter::derived_secret_personal_vector`

///|
priv enum I74VecOwner {
  W
}

///|
priv enum I74VecHost {
  W
}

///|
test "issue_74_3: DerivedRole Vector FieldMinters cover all 4 visibility classes with exact ColumnDecl metadata" {
  let (_owner_auth, owner_ent, _owner_vec) = @ontology.define_entity(
    I74VecOwner::W,
    "I74VecOwner",
    fn(m) { m.fact_vector("emb", dims=4) },
  )
  let (
    host_auth,
    host_ent,
    (_owner_fk, pub_vec, sec_vec, pii_vec, sec_pii_vec, nonnull_vec),
  ) = @ontology.define_entity(I74VecHost::W, "I74VecHost", fn(m) {
    (
      m.fact_ref(owner_ent, "owner_id"),
      m.derived_vector("pub_vec", dims=4),
      m.derived_secret_vector("sec_vec", dims=8),
      m.derived_personal_vector(
        "pii_vec",
        dims=16,
        subject_entity="I74VecOwner",
        subject_path=["owner_id"],
      ),
      m.derived_secret_personal_vector(
        "sec_pii_vec",
        dims=32,
        subject_entity="I74VecOwner",
        subject_path=["owner_id"],
      ),
      m.derived_vector("nonnull_vec", dims=3, nullable=false),
    )
  })

  assert_eq(host_ent.columns().length(), 6)

  // 1) Public derived vector
  assert_eq(pub_vec.col_name(), "pub_vec")
  assert_eq(
    pub_vec.decl().value_type,
    @ontology.ColumnValueType::Vector(dims=4),
  )
  assert_eq(pub_vec.decl().role, @ontology.ColumnRoleKind::Derived)
  assert_eq(pub_vec.decl().nullable, true)
  assert_eq(pub_vec.decl().sensitivity, @ontology.FieldSensitivity::Public)
  assert_eq(@ontology.project_field(pub_vec).col(), "pub_vec")

  // 2) Secret derived vector
  assert_eq(sec_vec.col_name(), "sec_vec")
  assert_eq(
    sec_vec.decl().value_type,
    @ontology.ColumnValueType::Vector(dims=8),
  )
  assert_eq(sec_vec.decl().role, @ontology.ColumnRoleKind::Derived)
  assert_eq(sec_vec.decl().nullable, true)
  assert_eq(sec_vec.decl().sensitivity, @ontology.FieldSensitivity::Secret)

  // 3) Personal derived vector
  assert_eq(pii_vec.col_name(), "pii_vec")
  assert_eq(
    pii_vec.decl().value_type,
    @ontology.ColumnValueType::Vector(dims=16),
  )
  assert_eq(pii_vec.decl().role, @ontology.ColumnRoleKind::Derived)
  assert_eq(pii_vec.decl().nullable, true)
  assert_eq(
    pii_vec.decl().sensitivity,
    @ontology.FieldSensitivity::Personal(
      subject_entity="I74VecOwner",
      subject_path=ReadOnlyArray::from_array(["owner_id"]),
    ),
  )
  assert_eq(@ontology.project_field(pii_vec).col(), "pii_vec")

  // 4) SecretPersonal derived vector
  assert_eq(sec_pii_vec.col_name(), "sec_pii_vec")
  assert_eq(
    sec_pii_vec.decl().value_type,
    @ontology.ColumnValueType::Vector(dims=32),
  )
  assert_eq(sec_pii_vec.decl().role, @ontology.ColumnRoleKind::Derived)
  assert_eq(sec_pii_vec.decl().nullable, true)
  assert_eq(
    sec_pii_vec.decl().sensitivity,
    @ontology.FieldSensitivity::SecretPersonal(
      subject_entity="I74VecOwner",
      subject_path=ReadOnlyArray::from_array(["owner_id"]),
    ),
  )

  // 5) Explicit nullable=false override and usable in define_derived(Lookup)
  assert_eq(nonnull_vec.decl().nullable, false)
  let d_lkp = host_auth.define_derived(
    pub_vec,
    @ontology.DerivedDef::Lookup(
      pointer_fk=@ontology.FkPair::new("owner_id"),
      target_entity="I74VecOwner",
      target_col="emb",
    ),
  )
  assert_eq(d_lkp.col(), "pub_vec")
}
