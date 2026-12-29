///|
/// Whitebox positive & negative control tests for the mechanical fail-closed
/// static-vs-runtime lock footprint inclusion verifier (`D-03.4`, `DEF-C5-01`).
fn mk_wb_runtime_decl(
  name : String,
  cause_ent : String,
  target_ent : String,
) -> RuntimeDecl {
  {
    name,
    cause_ent,
    cause_state: "",
    cause_on_born: false,
    target_ent,
    match_spec: @ontology.MatchSpec::MatchConst(const_pk="t1"),
    from_states: None,
    from_state_col: "state",
    valid_from_states: None,
    valid_from_state_col: "state",
    to_states: ReadOnlyArray::from_array([]),
    transition_tag: None,
    reached_state: None,
    reached_state_col: "state",
    shared_handle_id: None,
    w_cols: Map([]),
    fact_init_cols: Map([]),
    all_w_cols: Map([]),
    f_cols: Map([]),
    r_cols: Map([]),
    pure_add: false,
    deletes_row: false,
    pure_born: false,
    key_or_born: false,
    order: None,
    binding_ordinal: 0,
    decl_ordinal: 0,
    is_batch: false,
    on_zero_match_refuse: None,
    body: @ontology.TransitionStmt::Skip,
  }
}

///|
fn mk_wb_layer_plan(
  layer_index : Int32,
  lock_footprint : Array[String],
) -> @plan.CompiledLayerPlan {
  {
    layer_index,
    active_decl_names: ReadOnlyArray::from_array([]),
    collision_groups: ReadOnlyArray::from_array([]),
    fold_entities: ReadOnlyArray::from_array([]),
    set_entities: ReadOnlyArray::from_array([]),
    mixed_fold_set_entities: ReadOnlyArray::from_array([]),
    has_cross_table_war_cycle: false,
    war_entity_order: ReadOnlyArray::from_array([]),
    lock_footprint: ReadOnlyArray::from_array(lock_footprint),
  }
}

///|
fn check_footprint_violation_kind(
  layer : Int32,
  lp_opt : @plan.CompiledLayerPlan?,
  active_decls : Array[ActiveLayerDecl],
  needed_ents : Array[String],
  scopes : Map[String, (String, Array[@driver.SqlValue])],
) -> String? {
  try {
    verify_runtime_layer_lock_footprint(
      layer, lp_opt, active_decls, needed_ents, scopes,
    )
    None
  } catch {
    EngineError::SafetyViolation(kind~, ..) => Some(kind)
    err => Some("UNEXPECTED:\{Show::to_string(err)}")
  }
}

///|
test "lock_footprint_invariant_wbtest: positive & negative controls prove fail-closed discriminative power" {
  // Round-trip sanity of strict PG text array decoder (including quotes & backslashes)
  let special_pks = ["a1", "a\"2\\x", "row,3"]
  assert_eq(
    decode_pg_text_array(encode_pg_text_array(special_pks)),
    Some(special_pks),
  )
  assert_eq(decode_pg_text_array("{}"), Some([]))
  assert_eq(decode_pg_text_array("bad"), None)
  assert_eq(decode_pg_text_array("{\"unterminated}"), None)

  let lp0 = mk_wb_layer_plan(0, ["ent_a", "ent_z"])
  let lp1 = mk_wb_layer_plan(1, ["ent_b"])
  let d_l1 = mk_wb_runtime_decl("r_a_to_b", "ent_a", "ent_b")
  let active_l1 : Array[ActiveLayerDecl] = [
    { decl: d_l1, cause_pks: ["a1", "a\"2\\x"], },
  ]

  // --- Positive Controls ---
  // P1: Layer 0 entity in F_0 with full-table load (omitted from scopes) -> Ok (None)
  assert_eq(
    check_footprint_violation_kind(
      0,
      Some(lp0),
      [],
      ["ent_a", "ent_z"],
      Map([]),
    ),
    None,
  )

  // P2: Layer 1 entity in F_1 with arbitrary extra WHERE predicate -> Ok (None)
  assert_eq(
    check_footprint_violation_kind(
      1,
      Some(lp1),
      active_l1,
      ["ent_b"],
      Map([
        (
          "ent_b",
          (
            "\"id\" = ANY($1::text[]) OR (\"a_id\" = ANY($2::text[]))",
            [@driver.SqlValue::Text("{}"), @driver.SqlValue::Text("{\"a1\"}")],
          ),
        ),
      ]),
    ),
    None,
  )

  // P3: Layer 1 read-only cause_ent (not in F_1) strictly scoped to cause_pks -> Ok (None)
  assert_eq(
    check_footprint_violation_kind(
      1,
      Some(lp1),
      active_l1,
      ["ent_a", "ent_b"],
      Map([
        (
          "ent_a",
          (
            "\"id\" = ANY($1::text[])",
            [@driver.SqlValue::Text(encode_pg_text_array(["a1", "a\"2\\x"]))],
          ),
        ),
      ]),
    ),
    None,
  )

  // P4: Layer 1 read-only cause_ent with empty PK subset -> Ok (None)
  assert_eq(
    check_footprint_violation_kind(
      1,
      Some(lp1),
      active_l1,
      ["ent_a"],
      Map([
        ("ent_a", ("\"id\" = ANY($1::text[])", [@driver.SqlValue::Text("{}")])),
      ]),
    ),
    None,
  )

  // --- Negative Controls (MUST fail closed with SafetyViolation("LOCK_FOOTPRINT_VIOLATION")) ---
  // N1: Layer 0 entity not in F_0 -> SafetyViolation
  assert_eq(
    check_footprint_violation_kind(0, Some(lp0), [], ["ent_leak"], Map([])),
    Some("LOCK_FOOTPRINT_VIOLATION"),
  )

  // N2: Layer 1 entity not in F_1 and not an active cause_ent -> SafetyViolation
  assert_eq(
    check_footprint_violation_kind(
      1,
      Some(lp1),
      active_l1,
      ["ent_other"],
      Map([
        (
          "ent_other",
          ("\"id\" = ANY($1::text[])", [@driver.SqlValue::Text("{\"a1\"}")]),
        ),
      ]),
    ),
    Some("LOCK_FOOTPRINT_VIOLATION"),
  )

  // N3: Simulated DEF-C5-01 drift — Layer 1 read-only cause_ent omitted from scopes (full-table lock) -> SafetyViolation
  assert_eq(
    check_footprint_violation_kind(1, Some(lp1), active_l1, ["ent_a"], Map([])),
    Some("LOCK_FOOTPRINT_VIOLATION"),
  )

  // N4: Layer 1 read-only cause_ent with extra OR predicate -> SafetyViolation
  assert_eq(
    check_footprint_violation_kind(
      1,
      Some(lp1),
      active_l1,
      ["ent_a"],
      Map([
        (
          "ent_a",
          (
            "\"id\" = ANY($1::text[]) OR (\"val\" = $2)",
            [@driver.SqlValue::Text("{\"a1\"}"), @driver.SqlValue::Int(10L)],
          ),
        ),
      ]),
    ),
    Some("LOCK_FOOTPRINT_VIOLATION"),
  )

  // N5: Layer 1 read-only cause_ent locking PK outside ad.cause_pks ("a_rogue") -> SafetyViolation
  assert_eq(
    check_footprint_violation_kind(
      1,
      Some(lp1),
      active_l1,
      ["ent_a"],
      Map([
        (
          "ent_a",
          (
            "\"id\" = ANY($1::text[])",
            [@driver.SqlValue::Text(encode_pg_text_array(["a1", "a_rogue"]))],
          ),
        ),
      ]),
    ),
    Some("LOCK_FOOTPRINT_VIOLATION"),
  )

  // N6: Layer 1 read-only cause_ent with malformed PG text array parameter -> SafetyViolation
  assert_eq(
    check_footprint_violation_kind(
      1,
      Some(lp1),
      active_l1,
      ["ent_a"],
      Map([
        (
          "ent_a",
          ("\"id\" = ANY($1::text[])", [@driver.SqlValue::Text("not-an-array")]),
        ),
      ]),
    ),
    Some("LOCK_FOOTPRINT_VIOLATION"),
  )

  // N7: Missing CompiledLayerPlan (`None`) with non-empty needed_ents -> SafetyViolation
  assert_eq(
    check_footprint_violation_kind(1, None, active_l1, ["ent_b"], Map([])),
    Some("LOCK_FOOTPRINT_VIOLATION"),
  )
}
