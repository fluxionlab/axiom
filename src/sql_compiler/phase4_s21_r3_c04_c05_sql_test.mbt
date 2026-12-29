///|
/// Phase 4 M-02 / S2.1 SQL compiler unit tests (`wasm-gc` + `native` + `js`) for `R3-C-04` and `R3-C-05`:
/// - `R3-C-04`: `compile_keyed_projection_merge_op` and `compile_set_kp_delta_cte` emit
///   `(OLD."id" IS NULL) AS _is_born`, Mode C `SetBirthWithChange`/`SetUpdateWithChange`/`SetDeleteWithChange`
///   emit `_kp_born:<host>`, and `compile_keyed_projection_delete_zero_op` emits `RETURNING "id"`.
/// - `R3-C-05`: `compile_subject_erase_business_table_merged_op` merges multi-path targets on the
///   same business table into ONE atomic `SubjectEraseTable` `UPDATE` with indexed `UNION ALL`,
///   `ORDER BY _e."id" COLLATE "C" ASC FOR UPDATE OF _e`, 2-colored `NeqCols` `Bool` `CASE`,
///   conditional erasure for non-NeqCols columns, and conditional `RETURNING OLD` blob refs.

///|
priv enum P4SqlKpSrc {
  Witness
}

///|
priv enum P4SqlKpHost {
  Witness
}

///|
priv enum P4SqlUser {
  Witness
}

///|
priv enum P4SqlDeal {
  Witness
}

///|
test "phase4_r3_c04_sql: KP merge, Mode C CTE, DML _kp_born tag, and DeleteZero RETURNING id" {
  let (auth_src, _ent_src, (_sg, _sa)) = @ontology.define_entity(
    P4SqlKpSrc::Witness,
    "p4sql_kp_src",
    fn(m) {
      let g = m.fact_string("grp_k")
      let a = m.registered_int("amt")
      (g, a)
    },
  )
  let (auth_kp, _ent_kp, (_kg, kc)) = @ontology.define_entity(
    P4SqlKpHost::Witness,
    "p4sql_kp_host",
    fn(m) {
      let g = m.fact_string("grp_k")
      let c = m.derived_int("cnt")
      (g, c)
    },
  )
  let src_spec = auth_src.build_spec()
  let kp_spec = auth_kp.build_spec(derived=[
    auth_kp.define_derived(
      kc,
      @ontology.DerivedDef::keyed_projection(
        source_entity="p4sql_kp_src",
        key_cols=["grp_k"],
        value_expr=@ontology.Expr::LitInt(1L),
        reducer=Some(@ontology.ProjectionReducer::Count),
      ),
    ),
  ])
  let plan = @plan.compile_modules([
    @ontology.SchemaModule::new("m_p4sql_c04", entities=[src_spec, kp_spec]),
  ])
  let col_types : Map[@ontology.ColRef, @ontology.ColumnValueType] = Map([])
  for e in plan.entities() {
    for c in e.columns() {
      col_types[@ontology.ColRef::new(e.name(), c.name)] = c.value_type
    }
  }

  // 1) Mode D `compile_keyed_projection_merge_op` returns `(OLD."id" IS NULL) AS _is_born`
  let merge_op = @sql_compiler.compile_keyed_projection_merge_op(
    kp_spec, col_types,
  )
  match merge_op {
    @sql_compiler.SqlPlanOp::IvmKeyedProjectionMerge(sql~, ..) => {
      assert_true(sql.contains("(OLD.\"id\" IS NULL) AS _is_born"))
      assert_true(sql.contains("SELECT _row_id, _new_ver, _kp_mult, _is_born"))
    }
    _ => fail("expected IvmKeyedProjectionMerge")
  }

  // 2) `compile_keyed_projection_delete_zero_op` emits `RETURNING "id"`
  let del_zero_op = @sql_compiler.compile_keyed_projection_delete_zero_op(
    "p4sql_kp_host",
  )
  match del_zero_op {
    @sql_compiler.SqlPlanOp::IvmKeyedProjectionDeleteZero(sql~, ..) =>
      assert_true(sql.contains("RETURNING \"id\""))
    _ => fail("expected IvmKeyedProjectionDeleteZero")
  }

  // 3) Mode C `compile_set_kp_delta_cte` returns `(OLD."id" IS NULL) AS _is_born` and DML emits `_kp_born:<host>`
  let cte = match
    @sql_compiler.compile_set_kp_delta_cte(
      0, true, src_spec, kp_spec, col_types, plan,
    ) {
    Some(s) => s
    None => fail("expected Some KP delta CTE")
  }
  assert_true(cte.contains("(OLD.\"id\" IS NULL) AS _is_born"))

  let birth_op = @sql_compiler.compile_set_birth_with_change_op(
    src_spec,
    kp_ctes=ReadOnlyArray::from_array([cte]),
    kp_host_entities=ReadOnlyArray::from_array(["p4sql_kp_host"]),
  )
  match birth_op {
    @sql_compiler.SqlPlanOp::SetBirthWithChange(sql~, ..) => {
      assert_true(sql.contains("'_kp_born:p4sql_kp_host'"))
      assert_true(sql.contains("WHEN _kp._is_born THEN"))
    }
    _ => fail("expected SetBirthWithChange")
  }
}

///|
test "phase4_r3_c05_sql: merged multi-path SubjectEraseTable emits atomic 2-colored NeqCols CASE and per-path conditional blob RETURNING" {
  let (auth_u, ent_u, _u_em) = @ontology.define_entity(
    P4SqlUser::Witness,
    "p4sql_u",
    fn(m) {
      m.registered_personal_string("email", subject_entity="p4sql_u", subject_path=[
        "id",
      ])
    },
  )
  let (auth_d, _ent_d, (_b, _s, _bf, _sf, _bn, _sn, _bb, _sb)) = @ontology.define_entity(
    P4SqlDeal::Witness,
    "p4sql_deal",
    fn(m) {
      let b = m.fact_ref(ent_u, "buyer_id")
      let s = m.fact_ref(ent_u, "seller_id")
      let bf = m.registered_personal_bool(
        "buyer_flag",
        subject_entity="p4sql_u",
        subject_path=["buyer_id"],
        nullable=false,
      )
      let sf = m.registered_personal_bool(
        "seller_flag",
        subject_entity="p4sql_u",
        subject_path=["seller_id"],
        nullable=false,
      )
      let bn = m.registered_personal_string(
        "buyer_note",
        subject_entity="p4sql_u",
        subject_path=["buyer_id"],
        nullable=false,
      )
      let sn = m.registered_personal_string(
        "seller_note",
        subject_entity="p4sql_u",
        subject_path=["seller_id"],
        nullable=false,
      )
      let bb = m.registered_personal_string(
        "buyer_blob",
        subject_entity="p4sql_u",
        subject_path=["buyer_id"],
        nullable=true,
        is_blob_ref=true,
      )
      let sb = m.registered_personal_string(
        "seller_blob",
        subject_entity="p4sql_u",
        subject_path=["seller_id"],
        nullable=true,
        is_blob_ref=true,
      )
      (b, s, bf, sf, bn, sn, bb, sb)
    },
  )
  let deal_spec = auth_d.build_spec(checks=[
    @ontology.CheckConstraint::NeqCols(
      name="chk_p4sql_bs",
      col_a="buyer_flag",
      col_b="seller_flag",
    ),
  ])
  let plan = @plan.compile_modules([
    @ontology.SchemaModule::new("m_p4sql_c05", entities=[
      auth_u.build_spec(),
      deal_spec,
    ]),
  ])
  let ep = plan.erasure_plans()[0]
  let deal_targets : Array[@plan.SubjectErasureTarget] = []
  for tgt in ep.targets {
    if tgt.entity == "p4sql_deal" {
      deal_targets.push(tgt)
    }
  }
  assert_eq(deal_targets.length(), 2)

  let op = @sql_compiler.compile_subject_erase_business_table_merged_op(
    deal_spec,
    ReadOnlyArray::from_array(deal_targets),
  )
  match op {
    @sql_compiler.SqlPlanOp::SubjectEraseTable(entity="p4sql_deal", sql~) => {
      assert_true(sql.contains("\"_erase_match\" AS MATERIALIZED"))
      assert_true(sql.contains("UNION ALL"))
      assert_true(
        sql.contains("ORDER BY _e.\"id\" COLLATE \"C\" ASC FOR UPDATE OF _e"),
      )
      assert_true(sql.contains("WHEN (_k._m0 AND _k._m1) THEN FALSE"))
      assert_true(sql.contains("WHEN (_k._m0 AND _k._m1) THEN TRUE"))
      assert_true(
        sql.contains(
          "CASE WHEN _k._m0 THEN '[ERASED]'::text ELSE t.\"buyer_note\" END",
        ),
      )
      assert_true(
        sql.contains(
          "CASE WHEN _k._m1 THEN '[ERASED]'::text ELSE t.\"seller_note\" END",
        ),
      )
      assert_true(
        sql.contains(
          "CASE WHEN _k._m0 THEN OLD.\"buyer_blob\"::text ELSE NULL::text END",
        ),
      )
      assert_true(
        sql.contains(
          "CASE WHEN _k._m1 THEN OLD.\"seller_blob\"::text ELSE NULL::text END",
        ),
      )
    }
    _ => fail("expected SubjectEraseTable(p4sql_deal)")
  }
}

///|
priv enum P4SqlNullableBridgeDeal {
  Witness
}

///|
test "phase4_r3_c05_sql_def_c4_01: cross-path nullable+non-null NeqCols and 3-path nullable bridge with Predicate emit exact constant-folding CASE" {
  let (auth_u, ent_u, _u_em) = @ontology.define_entity(
    P4SqlUser::Witness,
    "p4sql_nb_u",
    fn(m) {
      m.registered_personal_string("email", subject_entity="p4sql_nb_u", subject_path=[
        "id",
      ])
    },
  )
  let (auth_d, _ent_d, (_b, _s, _a, _bf, _sf, _af)) = @ontology.define_entity(
    P4SqlNullableBridgeDeal::Witness,
    "p4sql_nb_deal",
    fn(m) {
      let b = m.fact_ref(ent_u, "buyer_id")
      let s = m.fact_ref(ent_u, "seller_id")
      let a = m.fact_ref(ent_u, "arbiter_id")
      let bf = m.registered_personal_bool(
        "buyer_flag",
        subject_entity="p4sql_nb_u",
        subject_path=["buyer_id"],
        nullable=true,
      )
      let sf = m.registered_personal_bool(
        "seller_flag",
        subject_entity="p4sql_nb_u",
        subject_path=["seller_id"],
        nullable=false,
      )
      let af = m.registered_personal_bool(
        "arbiter_flag",
        subject_entity="p4sql_nb_u",
        subject_path=["arbiter_id"],
        nullable=false,
      )
      (b, s, a, bf, sf, af)
    },
  )
  let deal_spec = auth_d.build_spec(checks=[
    @ontology.CheckConstraint::NeqCols(
      name="chk_nb_bs",
      col_a="buyer_flag",
      col_b="seller_flag",
    ),
    @ontology.CheckConstraint::Predicate(
      name="chk_nb_ba_pred",
      expr=@ontology.Expr::Unary(
        @ontology.UnaryOp::Not,
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.Expr::TargetCol(entity="p4sql_nb_deal", col="buyer_flag"),
          @ontology.Expr::TargetCol(entity="p4sql_nb_deal", col="arbiter_flag"),
        ),
      ),
    ),
  ])
  let plan = @plan.compile_modules([
    @ontology.SchemaModule::new("m_p4sql_nb", entities=[
      auth_u.build_spec(),
      deal_spec,
    ]),
  ])
  let ep = plan.erasure_plans()[0]
  let deal_targets : Array[@plan.SubjectErasureTarget] = []
  for tgt in ep.targets {
    if tgt.entity == "p4sql_nb_deal" {
      deal_targets.push(tgt)
    }
  }
  assert_eq(deal_targets.length(), 3)
  let mut idx_a : Int32 = -1
  let mut idx_b : Int32 = -1
  let mut idx_s : Int32 = -1
  for i = 0; i < deal_targets.length(); i = i + 1 {
    if deal_targets[i].personal_cols.contains("arbiter_flag") {
      idx_a = i
    }
    if deal_targets[i].personal_cols.contains("buyer_flag") {
      idx_b = i
    }
    if deal_targets[i].personal_cols.contains("seller_flag") {
      idx_s = i
    }
  }
  assert_true(idx_a >= 0 && idx_b >= 0 && idx_s >= 0)
  let (s_lo, s_hi) = if idx_b < idx_s { (idx_b, idx_s) } else { (idx_s, idx_b) }
  let (a_lo, a_hi) = if idx_a < idx_b { (idx_a, idx_b) } else { (idx_b, idx_a) }

  let op = @sql_compiler.compile_subject_erase_business_table_merged_op(
    deal_spec,
    ReadOnlyArray::from_array(deal_targets),
  )
  match op {
    @sql_compiler.SqlPlanOp::SubjectEraseTable(entity="p4sql_nb_deal", sql~) => {
      assert_true(
        sql.contains(
          "\"seller_flag\" = CASE WHEN (_k._m\{s_lo} AND _k._m\{s_hi}) THEN FALSE WHEN _k._m\{idx_s} THEN COALESCE(NOT t.\"buyer_flag\", FALSE) ELSE t.\"seller_flag\" END",
        ),
      )
      assert_true(
        sql.contains(
          "\"arbiter_flag\" = CASE WHEN (_k._m\{a_lo} AND _k._m\{a_hi}) THEN FALSE WHEN _k._m\{idx_a} THEN COALESCE(NOT t.\"buyer_flag\", FALSE) ELSE t.\"arbiter_flag\" END",
        ),
      )
      assert_true(
        sql.contains(
          "\"buyer_flag\" = CASE WHEN _k._m\{idx_b} THEN NULL ELSE t.\"buyer_flag\" END",
        ),
      )
    }
    _ => fail("expected SubjectEraseTable(p4sql_nb_deal)")
  }
}
