///|
/// `M-03-S2` SQL compiler unit tests (`wasm-gc` + `native` + `js`):
/// - Zero-column conflict group gate table DDL (`CREATE TABLE IF NOT EXISTS "_Gate_Group_<gid>" ()`);
/// - 3-tier ascending `TableGateLock` ordering (`_Gate_Erasure_ < _Gate_Scc_ < _Gate_Group_`);
/// - Lock-free `O(1)` primary-key `compile_child_fk_reverse_lookup_sql`;
/// - `compile_plan` emitting two-level `_Gate_Group_` SHARE/EXCLUSIVE ops for `ReadCommitted`
///   interactions instead of exclusive `_Gate_Scc_*` ops.

///|
priv enum ScM3S2Parent {
  Witness
}

///|
priv enum ScM3S2Child {
  Witness
}

///|
test "m03_s2_sql_compiler_group_gates_and_reverse_lookup: zero-column _Gate_Group_ DDL, 3-tier lock order, ChildFkReverseLookup SQL, and compile_plan ops" {
  // 1. 3-tier canonical ordering: Erasure (0) < SCC (1) < Group (2)
  match
    @sql_compiler.compile_table_gate_lock_op(
      ReadOnlyArray::from_array([
        @sql_compiler.group_gate_table_name(20002L),
        @sql_compiler.scc_gate_table_name(10001L),
        @sql_compiler.erasure_gate_table_name(1L),
        @sql_compiler.group_gate_table_name(20001L),
        @sql_compiler.group_gate_table_name(20001L),
      ]),
      exclusive=false,
    ) {
    @sql_compiler.SqlPlanOp::TableGateLock(gate_tables~, exclusive~, sql~) => {
      assert_eq(exclusive, false)
      assert_eq(
        gate_tables,
        ReadOnlyArray::from_array([
          "_Gate_Erasure_1", "_Gate_Scc_10001", "_Gate_Group_20001", "_Gate_Group_20002",
        ]),
      )
      assert_eq(
        sql, "LOCK TABLE \"_Gate_Erasure_1\", \"_Gate_Scc_10001\", \"_Gate_Group_20001\", \"_Gate_Group_20002\" IN SHARE MODE",
      )
    }
    _ => fail("expected TableGateLock")
  }

  // 2. Lock-free PK-indexed ChildFkReverseLookup SQL (single & multi-FK)
  let rev_sql = @sql_compiler.compile_child_fk_reverse_lookup_sql(
    "deact_deal",
    ReadOnlyArray::from_array(["buyer_id", "seller_id"]),
  )
  assert_eq(
    rev_sql, "SELECT \"id\", \"buyer_id\", \"seller_id\" FROM \"deact_deal\" WHERE \"id\" = ANY($1::text[])",
  )

  // 3. End-to-end DDL + compile_plan for a ReadCommitted two-level conflict group
  let (p_auth, p_ent, (p_st, p_cnt)) = @ontology.define_entity(
    ScM3S2Parent::Witness,
    "scm3_parent",
    fn(m) {
      let st = m.state_col("state", states=["open", "closed"], initial_states=[
        "open",
      ])
      let cnt = m.derived_int("cnt")
      (st, cnt)
    },
  )
  let (c_auth, _c_ent, (c_pid, c_st)) = @ontology.define_entity(
    ScM3S2Child::Witness,
    "scm3_child",
    fn(m) {
      let pid = m.fact_ref(p_ent, "parent_id")
      let st = m.state_col("state", states=["active", "cancelled"], initial_states=[
        "active",
      ])
      (pid, st)
    },
  )
  let p_cnt_def = p_auth.define_derived(
    p_cnt,
    @ontology.DerivedDef::GroupAggregate(
      source_entity="scm3_child",
      group_by_fks=ReadOnlyArray::from_array([
        @ontology.FkPair::new("parent_id"),
      ]),
      agg=@ontology.AggOp::Count,
      filter=Some(
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.field_expr(c_st),
          @ontology.Expr::LitString("active"),
        ),
      ),
    ),
  )
  let b_p = p_auth.export_birth(
    "b_p",
    body=@ontology.patch_stmt([@ontology.birth_state(p_auth, p_st, "open")]),
  )
  let b_c = c_auth.export_birth(
    "b_c",
    body=@ontology.patch_stmt([
      @ontology.birth_set(c_auth, c_pid, @ontology.Expr::Param("pid")),
      @ontology.birth_state(c_auth, c_st, "active"),
    ]),
  )
  let t_close_all = p_auth.export_transition(
    "t_close_all",
    body=@ontology.patch_stmt([@ontology.patch_state(p_auth, p_st, "closed")]),
  )
  let plan = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "scm3_mod",
      entities=[p_auth.build_spec(derived=[p_cnt_def]), c_auth.build_spec()],
      interactions=[
        @ontology.InteractionDecl::new(
          "mk_p",
          params=[
            {
              name: "id",
              value_type: @ontology.ColumnValueType::Text,
              required: true,
            },
          ],
          actions=[
            @ontology.bind_birth_action(
              "abp",
              b_p,
              id_expr=@ontology.Expr::Param("id"),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "add_c",
          params=[
            {
              name: "id",
              value_type: @ontology.ColumnValueType::Text,
              required: true,
            },
            {
              name: "pid",
              value_type: @ontology.ColumnValueType::Text,
              required: true,
            },
          ],
          actions=[
            @ontology.bind_birth_action(
              "abc",
              b_c,
              id_expr=@ontology.Expr::Param("id"),
            ),
          ],
        ),
        @ontology.InteractionDecl::new("close_open_parents", actions=[
          @ontology.bind_action(
            "aclp",
            t_close_all,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="state",
              scalar=@ontology.ScalarRef::ConstScalar("open"),
              extra_filter=None,
            ),
          ),
        ]),
      ],
    ),
  ])

  let cg = plan.conflict_groups()[0]
  let gid = match cg.gate_id {
    Some(g) => g
    None => fail("expected conflict group gate_id = Some(_)")
  }
  let expected_ddl = "CREATE TABLE IF NOT EXISTS \"_Gate_Group_\{gid}\" ()"
  let ddl = @sql_compiler.compile_all_ddl(plan)
  let mut found_group_ddl = false
  for s in ddl {
    if s == expected_ddl {
      found_group_ddl = true
    }
  }
  assert_true(found_group_ddl)

  let bundle = @sql_compiler.compile_plan(plan)
  let mut add_c_saw_share_group = false
  let mut add_c_saw_scc = false
  let mut close_saw_excl_group = false
  for pair in bundle.interaction_ops {
    if pair.0 == "add_c" {
      for op in pair.1 {
        match op {
          @sql_compiler.SqlPlanOp::TableGateLock(gate_tables~, exclusive~, ..) =>
            for gt in gate_tables {
              if gt == "_Gate_Group_\{gid}" && !exclusive {
                add_c_saw_share_group = true
              }
              if gt.has_prefix("_Gate_Scc_") {
                add_c_saw_scc = true
              }
            }
          _ => ()
        }
      }
    } else if pair.0 == "close_open_parents" {
      for op in pair.1 {
        match op {
          @sql_compiler.SqlPlanOp::TableGateLock(gate_tables~, exclusive~, ..) =>
            for gt in gate_tables {
              if gt == "_Gate_Group_\{gid}" && exclusive {
                close_saw_excl_group = true
              }
            }
          _ => ()
        }
      }
    }
  }
  assert_true(add_c_saw_share_group)
  assert_false(add_c_saw_scc)
  assert_true(close_saw_excl_group)
}
