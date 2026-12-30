///|
/// White-box test for `verify_erasure_gate_isolation_for_nodes` (`D-06.2`):
/// verifies that the mechanical verifier accepts full `_Gate_Erasure_` coverage
/// and rejects (Fail-Closed) any node touching or reading a covered entity without
/// the matching `erasure_gate_id`.
test "m03_s1_wb: D-06.2 verify_erasure_gate_isolation_for_nodes positive and negative gap detection" {
  let ep : SubjectErasurePlan = {
    subject_entity: "wb_user",
    erasure_gate_id: 1L,
    targets: ReadOnlyArray::from_array([]),
    guarded_child_refs: ReadOnlyArray::from_array([]),
    guarded_descendant_paths: ReadOnlyArray::from_array([]),
    covered_entities: ReadOnlyArray::from_array(["wb_user", "wb_profile"]),
  }
  let r0 : Map[@ontology.ColRef, Bool] = Map([
    (@ontology.ColRef::new("wb_user", "id"), true),
  ])
  let w0 : Map[@ontology.ColRef, Bool] = Map([
    (@ontology.ColRef::new("wb_doc", "val"), true),
  ])
  let r1 : Map[@ontology.ColRef, Bool] = Map([
    (@ontology.ColRef::new("wb_other", "k"), true),
  ])
  let w1 : Map[@ontology.ColRef, Bool] = Map([
    (@ontology.ColRef::new("wb_other", "k"), true),
  ])

  // Positive: node 0 reads `wb_user` and carries `erasure_gate_id = 1L`; node 1 is unrelated -> 0 gaps!
  let ok_res = verify_erasure_gate_isolation_for_nodes(
    [ep],
    [r0, r1],
    [w0, w1],
    [[1L], []],
  )
  assert_eq(ok_res.length(), 0)

  // Negative: strip `1L` from node 0 (which reads `wb_user` via e.g. IsLive) -> verifier catches gap!
  let gap_res = verify_erasure_gate_isolation_for_nodes(
    [ep],
    [r0, r1],
    [w0, w1],
    [[], []],
  )
  assert_eq(gap_res.length(), 1)
  assert_eq(gap_res[0].subject_entity, "wb_user")
}
