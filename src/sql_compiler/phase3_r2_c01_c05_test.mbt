///|
/// Phase 3 M-02 / S2.1 SQL compiler regression tests for `R2-C-01` & `R2-C-05` (`L-02`):
/// - `R2-C-01`: `compile_subject_erase_ep_attempt_table_op` clears `"causal_root_key" = NULL`.
/// - `R2-C-05` + `L-02`: `compile_subject_erase_business_table_op` performs deterministic BFS
///   2-coloring scoped to each `SubjectErasureTarget.personal_cols`:
///   - 3-col chain `b1 <> b2 <> b3` gets alternating `FALSE` / `TRUE` / `FALSE`;
///   - Multi-subject `buyer_flag <> seller_flag` erases Buyer as `COALESCE(NOT t."seller_flag", FALSE)`
///     and Seller as `COALESCE(NOT t."buyer_flag", FALSE)`.

///|
priv enum ScP3C05User {
  Witness
}

///|
priv enum ScP3C05Chain {
  Witness
}

///|
priv enum ScP3C05Multi {
  Witness
}

///|
test "phase3_r2_c01_c05_sql_compiler: EP attempt clears causal_root_key and BFS 2-coloring handles 3-col chain & L-02 multi-subject NeqCols Bool" {
  let (auth_u, ent_u, _) = @ontology.define_entity(
    ScP3C05User::Witness,
    "sc_p3c05_u",
    fn(m) {
      m.registered_personal_string("email", subject_entity="sc_p3c05_u", subject_path=[
        "id",
      ])
    },
  )
  let (auth_ch, _, _) = @ontology.define_entity(
    ScP3C05Chain::Witness,
    "sc_p3c05_chain",
    fn(m) {
      let uf = m.fact_ref(ent_u, "user_id")
      let b1 = m.registered_personal_bool(
        "b1",
        subject_entity="sc_p3c05_u",
        subject_path=["user_id"],
        nullable=false,
      )
      let b2 = m.registered_personal_bool(
        "b2",
        subject_entity="sc_p3c05_u",
        subject_path=["user_id"],
        nullable=false,
      )
      let b3 = m.registered_personal_bool(
        "b3",
        subject_entity="sc_p3c05_u",
        subject_path=["user_id"],
        nullable=false,
      )
      (uf, b1, b2, b3)
    },
  )
  let (auth_ms, _, _) = @ontology.define_entity(
    ScP3C05Multi::Witness,
    "sc_p3c05_multi",
    fn(m) {
      let bf = m.fact_ref(ent_u, "buyer_id")
      let sf = m.fact_ref(ent_u, "seller_id")
      let bflag = m.registered_personal_bool(
        "buyer_flag",
        subject_entity="sc_p3c05_u",
        subject_path=["buyer_id"],
        nullable=false,
      )
      let sflag = m.registered_personal_bool(
        "seller_flag",
        subject_entity="sc_p3c05_u",
        subject_path=["seller_id"],
        nullable=false,
      )
      (bf, sf, bflag, sflag)
    },
  )

  let ch_spec = auth_ch.build_spec(
    foreign_keys=[
      {
        name: "fk_sc_p3c05_ch_u",
        child_fk_col: "user_id",
        target_entity: "sc_p3c05_u",
        parent_ref_col: "id",
      },
    ],
    checks=[
      @ontology.CheckConstraint::NeqCols(
        name="chk_b1_b2",
        col_a="b1",
        col_b="b2",
      ),
      @ontology.CheckConstraint::NeqCols(
        name="chk_b2_b3",
        col_a="b2",
        col_b="b3",
      ),
    ],
  )
  let ms_spec = auth_ms.build_spec(
    foreign_keys=[
      {
        name: "fk_sc_p3c05_ms_b",
        child_fk_col: "buyer_id",
        target_entity: "sc_p3c05_u",
        parent_ref_col: "id",
      },
      {
        name: "fk_sc_p3c05_ms_s",
        child_fk_col: "seller_id",
        target_entity: "sc_p3c05_u",
        parent_ref_col: "id",
      },
    ],
    checks=[
      @ontology.CheckConstraint::NeqCols(
        name="chk_buyer_seller_flag",
        col_a="buyer_flag",
        col_b="seller_flag",
      ),
    ],
  )
  let plan = @plan.compile_modules([
    @ontology.SchemaModule::new("m_sc_p3c05", entities=[
      auth_u.build_spec(),
      ch_spec,
      ms_spec,
    ]),
  ])
  let ep = plan.erasure_plan("sc_p3c05_u").unwrap()

  // 1. R2-C-01: `_ExternalProcessAttempt_` erasure SQL MUST clear `"causal_root_key" = NULL`
  //    and `_CausalRoot_` erasure SQL with `has_external_processes=true` deletes attempt causal roots
  //    (while `has_external_processes=false` omits `_ExternalProcessAttempt_` so schemas without EPs never fail).
  let ep_op = @sql_compiler.compile_subject_erase_ep_attempt_table_op(ep)
  let ep_sql = match ep_op {
    @sql_compiler.SqlPlanOp::SubjectEraseTable(sql~, ..) => sql
    _ => ""
  }
  assert_true(ep_sql.contains("\"causal_root_key\" = NULL"))
  let cr_no_ep_sql = match
    @sql_compiler.compile_subject_erase_causal_root_table_op(ep) {
    @sql_compiler.SqlPlanOp::SubjectEraseTable(sql~, ..) => sql
    _ => ""
  }
  assert_false(cr_no_ep_sql.contains("\"_ExternalProcessAttempt_\""))
  let cr_with_ep_sql = match
    @sql_compiler.compile_subject_erase_causal_root_table_op(
      ep,
      has_external_processes=true,
    ) {
    @sql_compiler.SqlPlanOp::SubjectEraseTable(sql~, ..) => sql
    _ => ""
  }
  assert_true(cr_with_ep_sql.contains("\"_ExternalProcessAttempt_\""))
  assert_true(cr_with_ep_sql.contains("a.\"causal_root_key\""))

  // 2. R2-C-05: 3-column chain `b1 <> b2 <> b3` gets alternating FALSE / TRUE / FALSE (never b2=TRUE & b3=TRUE)
  let mut checked_chain = false
  let mut checked_buyer = false
  let mut checked_seller = false
  for tgt in ep.targets {
    if tgt.entity == "sc_p3c05_chain" {
      checked_chain = true
      let op = @sql_compiler.compile_subject_erase_business_table_op(
        ch_spec, tgt,
      )
      let sql = match op {
        @sql_compiler.SqlPlanOp::SubjectEraseTable(sql~, ..) => sql
        _ => ""
      }
      assert_true(sql.contains("\"b1\" = FALSE"))
      assert_true(sql.contains("\"b2\" = TRUE"))
      assert_true(sql.contains("\"b3\" = FALSE"))
    } else if tgt.entity == "sc_p3c05_multi" {
      let op = @sql_compiler.compile_subject_erase_business_table_op(
        ms_spec, tgt,
      )
      let sql = match op {
        @sql_compiler.SqlPlanOp::SubjectEraseTable(sql~, ..) => sql
        _ => ""
      }
      if tgt.personal_cols.contains("buyer_flag") {
        checked_buyer = true
        assert_true(sql.contains("NOT t.\"seller_flag\""))
      } else if tgt.personal_cols.contains("seller_flag") {
        checked_seller = true
        assert_true(sql.contains("NOT t.\"buyer_flag\""))
      }
    }
  }
  assert_true(checked_chain)
  assert_true(checked_buyer)
  assert_true(checked_seller)
}
