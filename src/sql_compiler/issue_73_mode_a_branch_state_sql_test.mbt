///|
/// Pure SQL compiler regression tests (`wasm-gc` + `native` + `js`) for GitHub issue #73:
/// `compile_war_sibling_cte_op` with `valid_from_check_guards` projects per-check `OLD`-row
/// boolean guards (`AS _vf_req_<i>`) into the target member CTE's `RETURNING` list and
/// conditions the `_vf_viol` branch on `u._vf_req_<i> AND (...)`, while preserving
/// backward-compatible unconditional checks when `valid_from_check_guards` is omitted.

///|
priv enum I73SqlA {
  Witness
}

///|
priv enum I73SqlB {
  Witness
}

///|
test "issue_73_sql: compile_war_sibling_cte_op conditions _vf_viol on per-member OLD-row _vf_req guard" {
  let (auth_a, _, _) = @ontology.define_entity(I73SqlA::Witness, "i73_sql_a", fn(
    m,
  ) {
    let status = m.state_col("status", states=["draft", "open", "closed"], initial_states=[
      "draft",
    ])
    let note = m.registered_string("note")
    (status, note)
  })
  let (auth_b, _, _) = @ontology.define_entity(I73SqlB::Witness, "i73_sql_b", fn(
    m,
  ) {
    let status = m.state_col("status", states=["idle", "active", "done"], initial_states=[
      "idle",
    ])
    let note = m.registered_string("note")
    (status, note)
  })
  let spec_a = auth_a.build_spec()
  let spec_b = auth_b.build_spec()

  let members : ReadOnlyArray[@sql_compiler.WarCycleTableUpdate] = ReadOnlyArray::from_array([
      {
        spec: spec_a,
        branches: ReadOnlyArray::from_array([
          {
            predicate_sql: "(t.\"id\" = 'a1' AND (($3::boolean) IS TRUE))",
            col_assignments: ReadOnlyArray::from_array([("status", "'closed'")]),
          },
          {
            predicate_sql: "(t.\"id\" = 'a1' AND (($3::boolean) IS NOT TRUE))",
            col_assignments: ReadOnlyArray::from_array([("note", "($4::text)")]),
          },
        ]),
      },
      {
        spec: spec_b,
        branches: ReadOnlyArray::from_array([
          {
            predicate_sql: "(t.\"id\" = 'b1' AND (($5::boolean) IS TRUE))",
            col_assignments: ReadOnlyArray::from_array([("status", "'done'")]),
          },
          {
            predicate_sql: "(t.\"id\" = 'b1' AND (($5::boolean) IS NOT TRUE))",
            col_assignments: ReadOnlyArray::from_array([("note", "'kept'")]),
          },
        ]),
      },
    ],
  )

  // 1. Guarded checks on both member 0 and member 1
  let op_guarded = @sql_compiler.compile_war_sibling_cte_op(
    members,
    valid_from_checks=ReadOnlyArray::from_array([
      (0, 0, ReadOnlyArray::from_array(["open"])),
      (1, 0, ReadOnlyArray::from_array(["active"])),
    ]),
    valid_from_check_guards=ReadOnlyArray::from_array([
      "((OLD.\"id\" = 'a1' AND (($3::boolean) IS TRUE)))", "((OLD.\"id\" = 'b1' AND (($5::boolean) IS TRUE)))",
    ]),
  )
  let sql_guarded = match op_guarded {
    @sql_compiler.SqlPlanOp::CrossTableWarSiblingCte(sql~, ..) => sql
    _ => fail("expected CrossTableWarSiblingCte")
  }
  assert_true(
    sql_guarded.contains(
      ", ((((OLD.\"id\" = 'a1' AND (($3::boolean) IS TRUE)))) IS TRUE) AS _vf_req_0)",
    ),
  )
  assert_true(
    sql_guarded.contains(
      ", ((((OLD.\"id\" = 'b1' AND (($5::boolean) IS TRUE)))) IS TRUE) AS _vf_req_1)",
    ),
  )
  assert_true(
    sql_guarded.contains(
      "FROM upd_0 AS u WHERE u._vf_req_0 AND (u._old_0 IS NULL OR u._old_0 NOT IN ('open'))",
    ),
  )
  assert_true(
    sql_guarded.contains(
      "FROM upd_1 AS u WHERE u._vf_req_1 AND (u._old_0 IS NULL OR u._old_0 NOT IN ('active'))",
    ),
  )

  // 2. Omitting `valid_from_check_guards` preserves unconditional check SQL
  let op_uncond = @sql_compiler.compile_war_sibling_cte_op(
    members,
    valid_from_checks=ReadOnlyArray::from_array([
      (0, 0, ReadOnlyArray::from_array(["open"])),
    ]),
  )
  let sql_uncond = match op_uncond {
    @sql_compiler.SqlPlanOp::CrossTableWarSiblingCte(sql~, ..) => sql
    _ => fail("expected CrossTableWarSiblingCte")
  }
  assert_false(sql_uncond.contains("_vf_req_0"))
  assert_true(
    sql_uncond.contains(
      "FROM upd_0 AS u WHERE (u._old_0 IS NULL OR u._old_0 NOT IN ('open'))",
    ),
  )
}
