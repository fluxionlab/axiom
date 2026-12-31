///|
/// PostgreSQL 18 + `RefOracleDb` end-to-end regression tests for `M-01-S2` (`F-03`, `F-04`, `F-06`):
/// - `F-03` (`PROBE_4A`): Multi-segment pure Mode C layers split by `flat_plan_has_kp_delete_risk`
///   with competing `on_zero_match_refuse` across entities must obey Issue #63 `RefusalKey` order.
/// - `F-04` (`PROBE_4B1`, `PROBE_4B2`, `fold.mbt:1639`): Same-table & cross-table `MatchBorn`
///   `DUPLICATE_PRIMARY_KEY` vs `TransitionStmt::Refuse` (direct, `Branch`, `KeyOrBornBranch`)
///   arbitration in both engine and `RefOracleDb`, `s0`-existing unordered duplicate `MatchBorn`,
///   explicit `lexical_compare` tie-breaking in `unordered_dup_born_pairs`, and zero Mode C
///   degradation when `refusable_ent_count <= 1`.
/// - `F-06` (`PROBE_3`): `RefOracleDb::query` `OnlyBy` alias parameter binding from `q.filter`
///   conjunctive equalities (`PolicyMode::OnlyBy` & nested `PolicyExpr::OnlyBy`) and empty
///   `onlyby_param_map` isolation inside `RelExists` / `RelCountCmp` predicates.

///|
priv enum Sp4aA {
  W
}

///|
priv enum Sp4aKp {
  W
}

///|
priv enum Sp4aZ {
  W
}

///|
priv enum Sp4b1T {
  W
}

///|
priv enum Sp4b2A {
  W
}

///|
priv enum Sp4b2Z {
  W
}

///|
priv enum SpLexT {
  W
}

///|
priv enum SpObDoc {
  W
}

///|
priv enum SpObChild {
  W
}

///|
priv enum SpObNested {
  W
}

///|
fn sp_s2_param(
  name : String,
  value_type : @ontology.ColumnValueType,
  required~ : Bool = true,
) -> @ontology.ParamDecl {
  { name, value_type, required, }
}

///|
fn sp_s2_tag_count(
  eng : @engine.Engine,
  tag : @sql_compiler.PlanOpTag,
) -> Int32 {
  for pair in eng.executed_op_tag_counts() {
    if pair.0 == tag {
      return pair.1
    }
  }
  0
}

///|
async fn sp_s2_expect_both_refused(
  label : String,
  eng : @engine.Engine,
  oracle : RefOracleDb,
  inter : String,
  input : @engine.DispatchInput,
  expected_code : String,
) -> Unit {
  let eng_err : @engine.EngineError? = try {
    let _ = eng.dispatch(inter, input~)
    None
  } catch {
    err => Some(err)
  }
  let ora_res : Result[RefDispatchResult, RefOracleError] = Ok(
    oracle.dispatch(inter, input~),
  ) catch {
    err => Err(err)
  }
  match eng_err {
    Some(@engine.EngineError::Refused(code~)) =>
      if code != expected_code {
        fail(
          "[\{label}] engine refused with code=\{code}, expected=\{expected_code}",
        )
      }
    Some(other) =>
      fail(
        "[\{label}] engine failed with unexpected error=\{other}, expected Refused(\{expected_code})",
      )
    None =>
      fail(
        "[\{label}] engine unexpectedly succeeded, expected Refused(\{expected_code})",
      )
  }
  match ora_res {
    Ok(res) =>
      match res.status {
        RefOutcomeStatus::Refused(code) =>
          if code != expected_code {
            fail(
              "[\{label}] oracle refused with code=\{code}, expected=\{expected_code}",
            )
          }
        _ =>
          fail(
            "[\{label}] oracle returned non-refused status, expected Refused(\{expected_code})",
          )
      }
    Err(other) =>
      fail(
        "[\{label}] oracle failed with unexpected error=\{ref_oracle_err_str(other)}, expected Refused(\{expected_code})",
      )
  }
}

///|
async fn sp_s2_assert_query_parity(
  label : String,
  eng : @engine.Engine,
  oracle : RefOracleDb,
  query_name : String,
  input : @engine.QueryInput,
  expected_ids : Array[String],
) -> Unit {
  let got = eng.query(query_name, input~)
  let exp = oracle.query(query_name, input~) catch {
    err => fail("[\{label}] oracle.query failed: \{ref_oracle_err_str(err)}")
  }
  let got_arr : Array[Array[(String, @driver.SqlValue)]] = []
  let got_ids : Array[String] = []
  for row in got.rows {
    let r : Array[(String, @driver.SqlValue)] = []
    for kv in row {
      r.push(kv)
      if kv.0 == "id" {
        match kv.1 {
          @driver.SqlValue::Text(s) => got_ids.push(s)
          _ => ()
        }
      }
    }
    got_arr.push(r)
  }
  if got_ids != expected_ids {
    let got_s = got_ids.join(",")
    let exp_s = expected_ids.join(",")
    fail("[\{label}] engine ids mismatch: got=[\{got_s}] expected=[\{exp_s}]")
  }
  if got_arr != exp {
    fail(
      "[\{label}] engine vs oracle query mismatch: eng_rows=\{got_arr.length()} oracle_rows=\{exp.length()}",
    )
  }
}

///|
async test "m01_s2_f03_probe_4a_multi_seg_mode_c_zero_match_refuse" {
  @driver.with_isolated_pg_db("m01_s2_f03_p4a", max_connections=2, async fn(
    driver,
  ) {
    let (auth_a, _ent_a, (a_grp, a_st, a_val)) = @ontology.define_entity(
      Sp4aA::W,
      "sp_4a_a",
      fn(m) {
        (
          m.fact_string("grp_k"),
          m.state_col("state", states=["active", "dropped"], initial_states=[
            "active",
          ]),
          m.registered_int("val"),
        )
      },
    )
    let (auth_kp, _ent_kp, (_kp_grp, kp_cnt)) = @ontology.define_entity(
      Sp4aKp::W,
      "sp_4a_kp",
      fn(m) { (m.fact_string("grp_k"), m.derived_int("cnt")) },
    )
    let (auth_z, _ent_z, z_val) = @ontology.define_entity(Sp4aZ::W, "sp_4a_z", fn(
      m,
    ) {
      m.registered_int("val")
    })

    let active_flt = Some(
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.field_expr(a_st),
        @ontology.Expr::LitString("active"),
      ),
    )

    let spec_a = auth_a.build_spec()
    let spec_kp = auth_kp.build_spec(derived=[
      auth_kp.define_derived(
        kp_cnt,
        @ontology.DerivedDef::keyed_projection(
          source_entity="sp_4a_a",
          key_cols=["grp_k"],
          value_expr=@ontology.Expr::LitInt(1L),
          reducer=Some(@ontology.ProjectionReducer::Count),
          filter=active_flt,
        ),
      ),
    ])
    let spec_z = auth_z.build_spec()

    let b_a = auth_a.export_birth(
      "b_sp_4a_a",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_a, a_grp, @ontology.Expr::Param("grp_k")),
        @ontology.birth_state(auth_a, a_st, "active"),
        @ontology.birth_set(auth_a, a_val, @ontology.Expr::Param("val")),
      ]),
    )
    let b_z = auth_z.export_birth(
      "b_sp_4a_z",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_z, z_val, @ontology.Expr::Param("val")),
      ]),
    )
    let tr_a_del = auth_a.export_transition(
      "tr_sp_4a_a_del",
      body=@ontology.delete_stmt(auth_a),
    )
    let tr_a_drop = auth_a.export_transition(
      "tr_sp_4a_a_drop",
      from_states=Some(["active"]),
      body=@ontology.patch_stmt([@ontology.patch_state(auth_a, a_st, "dropped")]),
    )
    let tr_z_upd = auth_z.export_transition(
      "tr_sp_4a_z_upd",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_z, z_val, @ontology.Expr::LitInt(99L)),
      ]),
    )

    let mod_p4a = @ontology.SchemaModule::new(
      "sp_f03_probe_4a",
      entities=[spec_a, spec_kp, spec_z],
      interactions=[
        @ontology.InteractionDecl::new(
          "seed_a",
          params=[
            sp_s2_param("id", @ontology.ColumnValueType::Text),
            sp_s2_param("grp_k", @ontology.ColumnValueType::Text),
            sp_s2_param("val", @ontology.ColumnValueType::Int64),
          ],
          actions=[
            @ontology.bind_birth_action(
              "a_seed_a",
              b_a,
              id_expr=@ontology.Expr::Param("id"),
              decl_ordinal=1,
            ),
          ],
          outcome=@ontology.OutcomeSpec::CreatedIds(entity="sp_4a_a"),
        ),
        @ontology.InteractionDecl::new(
          "seed_z",
          params=[
            sp_s2_param("id", @ontology.ColumnValueType::Text),
            sp_s2_param("val", @ontology.ColumnValueType::Int64),
          ],
          actions=[
            @ontology.bind_birth_action(
              "a_seed_z",
              b_z,
              id_expr=@ontology.Expr::Param("id"),
              decl_ordinal=1,
            ),
          ],
          outcome=@ontology.OutcomeSpec::CreatedIds(entity="sp_4a_z"),
        ),
        // Multi-segment Mode C split via KP delete-risk (Delete on sp_4a_a):
        // sp_4a_a has lower G_tbl rank than sp_4a_z, but higher decl_ordinal (2 > 1).
        @ontology.InteractionDecl::new(
          "probe_4a_delete_kp_split",
          params=[],
          actions=[
            @ontology.bind_action(
              "a_z_early_zero",
              tr_z_upd,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="missing_z"),
              on_zero_match_refuse=Some("ERR_Z_EARLY_ZERO"),
              decl_ordinal=1,
            ),
            @ontology.bind_action(
              "a_a_late_del_zero",
              tr_a_del,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="missing_a"),
              on_zero_match_refuse=Some("ERR_A_LATE_DEL_ZERO"),
              decl_ordinal=2,
            ),
          ],
          outcome=@ontology.OutcomeSpec::Unit,
        ),
        // Multi-segment Mode C split via KP delete-risk (filtered Update on sp_4a_a):
        @ontology.InteractionDecl::new(
          "probe_4a_update_kp_split",
          params=[],
          actions=[
            @ontology.bind_action(
              "a_z_early_zero_u",
              tr_z_upd,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="missing_z"),
              on_zero_match_refuse=Some("ERR_Z_EARLY_UPD_ZERO"),
              decl_ordinal=1,
            ),
            @ontology.bind_action(
              "a_a_late_upd_zero",
              tr_a_drop,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="missing_a"),
              on_zero_match_refuse=Some("ERR_A_LATE_UPD_ZERO"),
              decl_ordinal=2,
            ),
          ],
          outcome=@ontology.OutcomeSpec::Unit,
        ),
        // Single-entity Mode C with on_zero_match_refuse must remain Mode C (zero regression)
        @ontology.InteractionDecl::new(
          "single_ent_mode_c_upd",
          params=[sp_s2_param("id", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action(
              "a_z_single_upd",
              tr_z_upd,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("id"),
                extra_filter=None,
              ),
              on_zero_match_refuse=Some("ERR_Z_SINGLE_MISSING"),
              decl_ordinal=1,
            ),
          ],
          outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="sp_4a_z"),
        ),
      ],
    )

    let plan = @plan.compile_modules([mod_p4a])
    let eng = @engine.Engine::open(driver, plan)
    let oracle = RefOracleDb::new([mod_p4a])

    ref_run_and_verify_step(
      1,
      1,
      eng,
      oracle,
      "seed_a",
      @engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("a1")),
          ("grp_k", @driver.SqlValue::Text("g1")),
          ("val", @driver.SqlValue::Int(10L)),
        ]),
      ),
      [],
    )
    ref_run_and_verify_step(
      1,
      2,
      eng,
      oracle,
      "seed_z",
      @engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("z1")),
          ("val", @driver.SqlValue::Int(20L)),
        ]),
      ),
      [],
    )

    // PROBE_4A (Delete KP split): decl_ordinal=1 (sp_4a_z) MUST beat decl_ordinal=2 (sp_4a_a)
    sp_s2_expect_both_refused(
      "probe_4a_delete_kp_split",
      eng,
      oracle,
      "probe_4a_delete_kp_split",
      @engine.DispatchInput::new(),
      "ERR_Z_EARLY_ZERO",
    )

    // PROBE_4A (filtered Update KP split): decl_ordinal=1 (sp_4a_z) MUST beat decl_ordinal=2 (sp_4a_a)
    sp_s2_expect_both_refused(
      "probe_4a_update_kp_split",
      eng,
      oracle,
      "probe_4a_update_kp_split",
      @engine.DispatchInput::new(),
      "ERR_Z_EARLY_UPD_ZERO",
    )

    // Verify single-entity on_zero_match_refuse still runs Mode C (`SetUpdateWithChangeTag`)
    let before_upd = sp_s2_tag_count(
      eng,
      @sql_compiler.PlanOpTag::SetUpdateWithChangeTag,
    )
    ref_run_and_verify_step(
      1,
      3,
      eng,
      oracle,
      "single_ent_mode_c_upd",
      @engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("z1"))]),
      ),
      [],
    )
    let after_upd = sp_s2_tag_count(
      eng,
      @sql_compiler.PlanOpTag::SetUpdateWithChangeTag,
    )
    assert_true(
      after_upd > before_upd,
      msg="single-entity on_zero_match_refuse should stay Mode C SetUpdateWithChangeTag",
    )
  })
}

///|
async test "m01_s2_f04_probe_4b1_same_table_refuse_vs_matchborn_dup_pk" {
  @driver.with_isolated_pg_db("m01_s2_f04_p4b1", max_connections=2, async fn(
    driver,
  ) {
    let (auth_t, _ent_t, t_v) = @ontology.define_entity(Sp4b1T::W, "sp_4b1_t", fn(
      m,
    ) {
      m.registered_int("v")
    })
    let spec_t = auth_t.build_spec()

    let b_t = auth_t.export_birth(
      "b_sp_4b1_t",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_t, t_v, @ontology.Expr::Param("v")),
      ]),
    )
    let b_t_const = auth_t.export_birth(
      "b_sp_4b1_t_const",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_t, t_v, @ontology.Expr::LitInt(1L)),
      ]),
    )
    let tr_ref_early = auth_t.export_transition(
      "tr_sp_4b1_ref_early",
      body=@ontology.TransitionStmt::Refuse(
        code="ERR_4B1_EARLY",
        branch_ordinal=1,
      ),
    )
    let tr_ref_early2 = auth_t.export_transition(
      "tr_sp_4b1_ref_early2",
      body=@ontology.TransitionStmt::Refuse(
        code="ERR_4B1_EARLY_2",
        branch_ordinal=1,
      ),
    )
    let tr_ref_mid = auth_t.export_transition(
      "tr_sp_4b1_ref_mid",
      body=@ontology.TransitionStmt::Refuse(
        code="ERR_4B1_MID",
        branch_ordinal=1,
      ),
    )
    let tr_ref_late = auth_t.export_transition(
      "tr_sp_4b1_ref_late",
      body=@ontology.TransitionStmt::Refuse(
        code="ERR_4B1_LATE",
        branch_ordinal=1,
      ),
    )

    let mod_4b1 = @ontology.SchemaModule::new(
      "sp_f04_probe_4b1",
      entities=[spec_t],
      interactions=[
        @ontology.InteractionDecl::new(
          "seed_t",
          params=[
            sp_s2_param("id", @ontology.ColumnValueType::Text),
            sp_s2_param("v", @ontology.ColumnValueType::Int64),
          ],
          actions=[
            @ontology.bind_birth_action(
              "a_seed_t",
              b_t,
              id_expr=@ontology.Expr::Param("id"),
              decl_ordinal=1,
            ),
          ],
          outcome=@ontology.OutcomeSpec::CreatedIds(entity="sp_4b1_t"),
        ),
        // Sub-case 1: Existing PK r1 in s0: early Refuse (ord=1) MUST beat late MatchBorn(r1) (ord=2)
        @ontology.InteractionDecl::new(
          "p4b1_existing_pk_vs_early_refuse",
          params=[],
          actions=[
            @ontology.bind_action(
              "a_early_ref",
              tr_ref_early,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="r1"),
              order=Some(@ontology.OrderSpec::ConstOrder(1L)),
              binding_ordinal=1,
              decl_ordinal=1,
            ),
            @ontology.bind_birth_action(
              "a_late_born_r1",
              b_t_const,
              id_expr=@ontology.Expr::LitString("r1"),
              order=Some(@ontology.OrderSpec::ConstOrder(2L)),
              binding_ordinal=2,
              decl_ordinal=2,
            ),
          ],
          outcome=@ontology.OutcomeSpec::Unit,
        ),
        // Sub-case 2: Same-layer unordered duplicate birth on fresh PK r_new:
        // early Refuse (ord=1) MUST beat duplicate birth (ord=2 & ord=3)
        @ontology.InteractionDecl::new(
          "p4b1_same_layer_dup_born_vs_early_refuse",
          params=[],
          actions=[
            @ontology.bind_action(
              "a_early_ref2",
              tr_ref_early2,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="r1"),
              decl_ordinal=1,
            ),
            @ontology.bind_birth_action(
              "a_dup_born_a",
              b_t_const,
              id_expr=@ontology.Expr::LitString("r_new"),
              decl_ordinal=2,
            ),
            @ontology.bind_birth_action(
              "a_dup_born_b",
              b_t_const,
              id_expr=@ontology.Expr::LitString("r_new"),
              decl_ordinal=3,
            ),
          ],
          outcome=@ontology.OutcomeSpec::Unit,
        ),
        // Sub-case 3: Existing PK r1 in s0 with TWO unordered MatchBorn(r1) (ord=1 & ord=3)
        // competing with mid Refuse (ord=2): ord=1 MatchBorn already collides with s0, so
        // DUPLICATE_PRIMARY_KEY:sp_4b1_t (ord=1) MUST beat ERR_4B1_MID (ord=2)!
        @ontology.InteractionDecl::new(
          "p4b1_s0_existing_two_unordered_borns_vs_mid_refuse",
          params=[],
          actions=[
            @ontology.bind_birth_action(
              "a_born_s0_ord1",
              b_t_const,
              id_expr=@ontology.Expr::LitString("r1"),
              decl_ordinal=1,
            ),
            @ontology.bind_action(
              "a_mid_ref",
              tr_ref_mid,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="r1"),
              decl_ordinal=2,
            ),
            @ontology.bind_birth_action(
              "a_born_s0_ord3",
              b_t_const,
              id_expr=@ontology.Expr::LitString("r1"),
              decl_ordinal=3,
            ),
          ],
          outcome=@ontology.OutcomeSpec::Unit,
        ),
        // Sub-case 4a: Ordered duplicate birth on fresh PK r_ord1:
        // ord=2 has order=1 (wins birth), ord=1 has order=2 (fails with DUPLICATE_PRIMARY_KEY at ord=1)
        // vs ord=3 Refuse -> ord=1 DUPLICATE_PRIMARY_KEY MUST beat ord=3 ERR_4B1_LATE!
        @ontology.InteractionDecl::new(
          "p4b1_ordered_dup_born_wins_over_late_refuse",
          params=[],
          actions=[
            @ontology.bind_birth_action(
              "a_ord_born_first",
              b_t_const,
              id_expr=@ontology.Expr::LitString("r_ord1"),
              order=Some(@ontology.OrderSpec::ConstOrder(1L)),
              binding_ordinal=1,
              decl_ordinal=2,
            ),
            @ontology.bind_birth_action(
              "a_ord_born_second",
              b_t_const,
              id_expr=@ontology.Expr::LitString("r_ord1"),
              order=Some(@ontology.OrderSpec::ConstOrder(2L)),
              binding_ordinal=2,
              decl_ordinal=1,
            ),
            @ontology.bind_action(
              "a_late_ref",
              tr_ref_late,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="r1"),
              order=Some(@ontology.OrderSpec::ConstOrder(3L)),
              binding_ordinal=3,
              decl_ordinal=3,
            ),
          ],
          outcome=@ontology.OutcomeSpec::Unit,
        ),
        // Sub-case 4b: Ordered duplicate birth on fresh PK r_ord2:
        // ord=1 has order=1 (wins birth), ord=3 has order=2 (fails with DUPLICATE_PRIMARY_KEY at ord=3)
        // vs ord=2 Refuse -> ord=2 ERR_4B1_MID MUST beat ord=3 DUPLICATE_PRIMARY_KEY!
        @ontology.InteractionDecl::new(
          "p4b1_mid_refuse_wins_over_ordered_dup_born",
          params=[],
          actions=[
            @ontology.bind_birth_action(
              "a_ord2_born_first",
              b_t_const,
              id_expr=@ontology.Expr::LitString("r_ord2"),
              order=Some(@ontology.OrderSpec::ConstOrder(1L)),
              binding_ordinal=1,
              decl_ordinal=1,
            ),
            @ontology.bind_action(
              "a_ord2_mid_ref",
              tr_ref_mid,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="r1"),
              order=Some(@ontology.OrderSpec::ConstOrder(2L)),
              binding_ordinal=2,
              decl_ordinal=2,
            ),
            @ontology.bind_birth_action(
              "a_ord2_born_second",
              b_t_const,
              id_expr=@ontology.Expr::LitString("r_ord2"),
              order=Some(@ontology.OrderSpec::ConstOrder(3L)),
              binding_ordinal=3,
              decl_ordinal=3,
            ),
          ],
          outcome=@ontology.OutcomeSpec::Unit,
        ),
      ],
    )

    let plan = @plan.compile_modules([mod_4b1])
    let eng = @engine.Engine::open(driver, plan)
    let oracle = RefOracleDb::new([mod_4b1])

    ref_run_and_verify_step(
      2,
      1,
      eng,
      oracle,
      "seed_t",
      @engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("r1")),
          ("v", @driver.SqlValue::Int(10L)),
        ]),
      ),
      [],
    )

    sp_s2_expect_both_refused(
      "p4b1_existing_pk_vs_early_refuse",
      eng,
      oracle,
      "p4b1_existing_pk_vs_early_refuse",
      @engine.DispatchInput::new(),
      "ERR_4B1_EARLY",
    )
    sp_s2_expect_both_refused(
      "p4b1_same_layer_dup_born_vs_early_refuse",
      eng,
      oracle,
      "p4b1_same_layer_dup_born_vs_early_refuse",
      @engine.DispatchInput::new(),
      "ERR_4B1_EARLY_2",
    )
    sp_s2_expect_both_refused(
      "p4b1_s0_existing_two_unordered_borns_vs_mid_refuse",
      eng,
      oracle,
      "p4b1_s0_existing_two_unordered_borns_vs_mid_refuse",
      @engine.DispatchInput::new(),
      "DUPLICATE_PRIMARY_KEY:sp_4b1_t",
    )
    sp_s2_expect_both_refused(
      "p4b1_ordered_dup_born_wins_over_late_refuse",
      eng,
      oracle,
      "p4b1_ordered_dup_born_wins_over_late_refuse",
      @engine.DispatchInput::new(),
      "DUPLICATE_PRIMARY_KEY:sp_4b1_t",
    )
    sp_s2_expect_both_refused(
      "p4b1_mid_refuse_wins_over_ordered_dup_born",
      eng,
      oracle,
      "p4b1_mid_refuse_wins_over_ordered_dup_born",
      @engine.DispatchInput::new(),
      "ERR_4B1_MID",
    )
  })
}

///|
async test "m01_s2_f04_probe_4b2_cross_table_mode_d_refuse_vs_mode_c_matchborn" {
  @driver.with_isolated_pg_db("m01_s2_f04_p4b2", max_connections=2, async fn(
    driver,
  ) {
    let (auth_a, _ent_a, a_v) = @ontology.define_entity(Sp4b2A::W, "sp_4b2_a", fn(
      m,
    ) {
      m.registered_int("v")
    })
    let (auth_z, _ent_z, z_v) = @ontology.define_entity(Sp4b2Z::W, "sp_4b2_z", fn(
      m,
    ) {
      m.registered_int("v")
    })

    let spec_a = auth_a.build_spec()
    let spec_z = auth_z.build_spec()

    let b_a = auth_a.export_birth(
      "b_sp_4b2_a",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_a, a_v, @ontology.Expr::Param("v")),
      ]),
    )
    let b_a_const = auth_a.export_birth(
      "b_sp_4b2_a_const",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_a, a_v, @ontology.Expr::LitInt(5L)),
      ]),
    )
    let b_z = auth_z.export_birth(
      "b_sp_4b2_z",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_z, z_v, @ontology.Expr::Param("v")),
      ]),
    )
    let b_z_const = auth_z.export_birth(
      "b_sp_4b2_z_const",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_z, z_v, @ontology.Expr::LitInt(8L)),
      ]),
    )
    let tr_z_ref_direct = auth_z.export_transition(
      "tr_sp_4b2_z_ref_direct",
      body=@ontology.TransitionStmt::Refuse(
        code="ERR_4B2_DIRECT",
        branch_ordinal=1,
      ),
    )
    let tr_z_ref_branch = auth_z.export_transition(
      "tr_sp_4b2_z_ref_branch",
      body=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.field_expr(z_v),
          @ontology.Expr::LitInt(10L),
        ),
        then_branch=@ontology.TransitionStmt::Refuse(
          code="ERR_4B2_BRANCH",
          branch_ordinal=1,
        ),
        else_branch=@ontology.patch_stmt([
          @ontology.patch_set(auth_z, z_v, @ontology.Expr::LitInt(20L)),
        ]),
      ),
    )
    let b_z_ref_kob = auth_z.export_birth(
      "b_sp_4b2_z_ref_kob",
      is_key_or_born=true,
      body=@ontology.TransitionStmt::KeyOrBornBranch(
        on_born=@ontology.patch_stmt([
          @ontology.birth_set(auth_z, z_v, @ontology.Expr::LitInt(1L)),
        ]),
        on_existing=@ontology.TransitionStmt::Refuse(
          code="ERR_4B2_KOB",
          branch_ordinal=1,
        ),
      ),
    )
    let tr_z_plain_upd = auth_z.export_transition(
      "tr_sp_4b2_z_plain_upd",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_z, z_v, @ontology.Expr::LitInt(77L)),
      ]),
    )

    let mod_4b2 = @ontology.SchemaModule::new(
      "sp_f04_probe_4b2",
      entities=[spec_a, spec_z],
      interactions=[
        @ontology.InteractionDecl::new(
          "seed_az",
          params=[],
          actions=[
            @ontology.bind_birth_action(
              "a_seed_a",
              b_a_const,
              id_expr=@ontology.Expr::LitString("a1"),
              decl_ordinal=1,
            ),
            @ontology.bind_birth_action(
              "a_seed_z",
              b_z,
              id_expr=@ontology.Expr::LitString("z1"),
              decl_ordinal=2,
            ),
          ],
          outcome=@ontology.OutcomeSpec::Unit,
        ),
        @ontology.InteractionDecl::new(
          "seed_z_one",
          params=[
            sp_s2_param("id", @ontology.ColumnValueType::Text),
            sp_s2_param("v", @ontology.ColumnValueType::Int64),
          ],
          actions=[
            @ontology.bind_birth_action(
              "a_seed_z_one",
              b_z,
              id_expr=@ontology.Expr::Param("id"),
              decl_ordinal=1,
            ),
          ],
          outcome=@ontology.OutcomeSpec::CreatedIds(entity="sp_4b2_z"),
        ),
        @ontology.InteractionDecl::new(
          "seed_a_one",
          params=[
            sp_s2_param("id", @ontology.ColumnValueType::Text),
            sp_s2_param("v", @ontology.ColumnValueType::Int64),
          ],
          actions=[
            @ontology.bind_birth_action(
              "a_seed_a_one",
              b_a,
              id_expr=@ontology.Expr::Param("id"),
              decl_ordinal=1,
            ),
          ],
          outcome=@ontology.OutcomeSpec::CreatedIds(entity="sp_4b2_a"),
        ),
        // Case 1: Cross-table direct Refuse on sp_4b2_z (ord=1, higher G_tbl rank)
        // vs Mode C candidate MatchBorn(a1) on sp_4b2_a (ord=2, lower G_tbl rank)
        @ontology.InteractionDecl::new(
          "p4b2_xtable_direct_refuse_vs_matchborn",
          params=[],
          actions=[
            @ontology.bind_action(
              "a_z_direct_ref",
              tr_z_ref_direct,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="z1"),
              decl_ordinal=1,
            ),
            @ontology.bind_birth_action(
              "a_a_dup_born",
              b_a_const,
              id_expr=@ontology.Expr::LitString("a1"),
              decl_ordinal=2,
            ),
          ],
          outcome=@ontology.OutcomeSpec::Unit,
        ),
        // Case 2 (N-02): Nested Refuse inside Branch on sp_4b2_z (ord=1)
        // vs Mode C candidate MatchBorn(a1) on sp_4b2_a (ord=2)
        @ontology.InteractionDecl::new(
          "p4b2_xtable_branch_refuse_vs_matchborn",
          params=[],
          actions=[
            @ontology.bind_action(
              "a_z_branch_ref",
              tr_z_ref_branch,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="z1"),
              decl_ordinal=1,
            ),
            @ontology.bind_birth_action(
              "a_a_dup_born_br",
              b_a_const,
              id_expr=@ontology.Expr::LitString("a1"),
              decl_ordinal=2,
            ),
          ],
          outcome=@ontology.OutcomeSpec::Unit,
        ),
        // Case 3 (N-02): Nested Refuse inside KeyOrBornBranch on sp_4b2_z (ord=1)
        // vs Mode C candidate MatchBorn(a1) on sp_4b2_a (ord=2)
        @ontology.InteractionDecl::new(
          "p4b2_xtable_kob_refuse_vs_matchborn",
          params=[],
          actions=[
            @ontology.bind_birth_action(
              "a_z_kob_ref",
              b_z_ref_kob,
              id_expr=@ontology.Expr::LitString("z1"),
              decl_ordinal=1,
            ),
            @ontology.bind_birth_action(
              "a_a_dup_born_kob",
              b_a_const,
              id_expr=@ontology.Expr::LitString("a1"),
              decl_ordinal=2,
            ),
          ],
          outcome=@ontology.OutcomeSpec::Unit,
        ),
        // Case 4: Reverse order: early MatchBorn(a1) (ord=1) vs late Refuse (ord=2)
        @ontology.InteractionDecl::new(
          "p4b2_xtable_early_matchborn_vs_late_refuse",
          params=[],
          actions=[
            @ontology.bind_birth_action(
              "a_a_dup_born_early",
              b_a_const,
              id_expr=@ontology.Expr::LitString("a1"),
              decl_ordinal=1,
            ),
            @ontology.bind_action(
              "a_z_late_ref",
              tr_z_ref_direct,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="z1"),
              decl_ordinal=2,
            ),
          ],
          outcome=@ontology.OutcomeSpec::Unit,
        ),
        // Case 5: Zero Mode C degradation when refusable_ent_count <= 1:
        // sp_4b2_a does MatchBorn (only refusable entity) + sp_4b2_z does plain non-refusing Update
        @ontology.InteractionDecl::new(
          "p4b2_single_refusable_stays_mode_c",
          params=[],
          actions=[
            @ontology.bind_birth_action(
              "a_a_fresh_born",
              b_a_const,
              id_expr=@ontology.Expr::LitString("a_fresh"),
              decl_ordinal=1,
            ),
            @ontology.bind_action(
              "a_z_plain_upd",
              tr_z_plain_upd,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="z1"),
              decl_ordinal=2,
            ),
          ],
          outcome=@ontology.OutcomeSpec::CreatedIds(entity="sp_4b2_a"),
        ),
        // Case 6 (`D-03` condition b — inverted pure_born pair):
        // Earlier G_tbl rank sp_4b2_a has decl_ordinal=20; later G_tbl rank sp_4b2_z has decl_ordinal=10.
        // Both collide with existing PKs -> MUST demote to Mode D and return DUPLICATE_PRIMARY_KEY:sp_4b2_z!
        @ontology.InteractionDecl::new(
          "p4b2_xtable_inverted_pure_born_pair",
          params=[],
          actions=[
            @ontology.bind_birth_action(
              "a_a_inv_born_20",
              b_a_const,
              id_expr=@ontology.Expr::LitString("a1"),
              decl_ordinal=20,
            ),
            @ontology.bind_birth_action(
              "a_z_inv_born_10",
              b_z_const,
              id_expr=@ontology.Expr::LitString("z1"),
              decl_ordinal=10,
            ),
          ],
          outcome=@ontology.OutcomeSpec::Unit,
        ),
        // Case 7 (`D-03` condition b positive control — monotonic pure_born pair):
        // Earlier G_tbl rank sp_4b2_a has decl_ordinal=10 < later G_tbl rank sp_4b2_z decl_ordinal=20.
        // Zero explicit_refuse & strictly monotonic -> BOTH entities MUST retain Mode C SetBirthWithChangeTag!
        @ontology.InteractionDecl::new(
          "p4b2_xtable_monotonic_pure_born_stays_mode_c",
          params=[],
          actions=[
            @ontology.bind_birth_action(
              "a_a_mono_born_10",
              b_a_const,
              id_expr=@ontology.Expr::LitString("a_mono"),
              decl_ordinal=10,
            ),
            @ontology.bind_birth_action(
              "a_z_mono_born_20",
              b_z_const,
              id_expr=@ontology.Expr::LitString("z_mono"),
              decl_ordinal=20,
            ),
          ],
          outcome=@ontology.OutcomeSpec::CreatedIds(entity="sp_4b2_a"),
        ),
      ],
    )

    let plan = @plan.compile_modules([mod_4b2])
    let eng = @engine.Engine::open(driver, plan)
    let oracle = RefOracleDb::new([mod_4b2])

    ref_run_and_verify_step(
      3,
      1,
      eng,
      oracle,
      "seed_a_one",
      @engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("a1")),
          ("v", @driver.SqlValue::Int(5L)),
        ]),
      ),
      [],
    )
    ref_run_and_verify_step(
      3,
      2,
      eng,
      oracle,
      "seed_z_one",
      @engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("z1")),
          ("v", @driver.SqlValue::Int(10L)),
        ]),
      ),
      [],
    )

    sp_s2_expect_both_refused(
      "p4b2_xtable_direct_refuse_vs_matchborn",
      eng,
      oracle,
      "p4b2_xtable_direct_refuse_vs_matchborn",
      @engine.DispatchInput::new(),
      "ERR_4B2_DIRECT",
    )
    sp_s2_expect_both_refused(
      "p4b2_xtable_branch_refuse_vs_matchborn",
      eng,
      oracle,
      "p4b2_xtable_branch_refuse_vs_matchborn",
      @engine.DispatchInput::new(),
      "ERR_4B2_BRANCH",
    )
    sp_s2_expect_both_refused(
      "p4b2_xtable_kob_refuse_vs_matchborn",
      eng,
      oracle,
      "p4b2_xtable_kob_refuse_vs_matchborn",
      @engine.DispatchInput::new(),
      "ERR_4B2_KOB",
    )
    sp_s2_expect_both_refused(
      "p4b2_xtable_early_matchborn_vs_late_refuse",
      eng,
      oracle,
      "p4b2_xtable_early_matchborn_vs_late_refuse",
      @engine.DispatchInput::new(),
      "DUPLICATE_PRIMARY_KEY:sp_4b2_a",
    )

    // Verify zero Mode C degradation when only 1 entity in layer can refuse (`refusable_ent_count == 1`)
    let birth_before = sp_s2_tag_count(
      eng,
      @sql_compiler.PlanOpTag::SetBirthWithChangeTag,
    )
    let upd_before = sp_s2_tag_count(
      eng,
      @sql_compiler.PlanOpTag::SetUpdateWithChangeTag,
    )
    ref_run_and_verify_step(
      3,
      3,
      eng,
      oracle,
      "p4b2_single_refusable_stays_mode_c",
      @engine.DispatchInput::new(),
      [],
    )
    let birth_after = sp_s2_tag_count(
      eng,
      @sql_compiler.PlanOpTag::SetBirthWithChangeTag,
    )
    let upd_after = sp_s2_tag_count(
      eng,
      @sql_compiler.PlanOpTag::SetUpdateWithChangeTag,
    )
    assert_true(
      birth_after > birth_before,
      msg="single refusable entity MatchBorn must retain Mode C SetBirthWithChangeTag",
    )
    assert_true(
      upd_after > upd_before,
      msg="non-refusing sibling Update must retain Mode C SetUpdateWithChangeTag",
    )

    // Case 6: Cross-table inverted pure_born pair (G_tbl early ord=20 vs G_tbl late ord=10)
    sp_s2_expect_both_refused(
      "p4b2_xtable_inverted_pure_born_pair",
      eng,
      oracle,
      "p4b2_xtable_inverted_pure_born_pair",
      @engine.DispatchInput::new(),
      "DUPLICATE_PRIMARY_KEY:sp_4b2_z",
    )

    // Case 7: Cross-table strictly monotonic pure_born pair (G_tbl early ord=10 < G_tbl late ord=20) stays Mode C
    let mono_birth_before = sp_s2_tag_count(
      eng,
      @sql_compiler.PlanOpTag::SetBirthWithChangeTag,
    )
    ref_run_and_verify_step(
      3,
      4,
      eng,
      oracle,
      "p4b2_xtable_monotonic_pure_born_stays_mode_c",
      @engine.DispatchInput::new(),
      [],
    )
    let mono_birth_after = sp_s2_tag_count(
      eng,
      @sql_compiler.PlanOpTag::SetBirthWithChangeTag,
    )
    assert_true(
      mono_birth_after >= mono_birth_before + 2,
      msg="monotonic cross-table pure_born pair must keep both entities in Mode C SetBirthWithChangeTag",
    )
  })
}

///|
async test "m01_s2_f04_fold_unordered_dup_born_lexical_order" {
  @driver.with_isolated_pg_db("m01_s2_f04_lex", max_connections=2, async fn(
    driver,
  ) {
    let (auth_t, _ent_t, t_v) = @ontology.define_entity(SpLexT::W, "sp_lex_t", fn(
      m,
    ) {
      m.registered_int("v")
    })
    let spec_t = auth_t.build_spec()
    let b_t = auth_t.export_birth(
      "b_sp_lex_t",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_t, t_v, @ontology.Expr::LitInt(1L)),
      ]),
    )
    let tr_ref_m = auth_t.export_transition(
      "tr_sp_lex_ref_m",
      body=@ontology.TransitionStmt::Refuse(code="ERR_LEX_M", branch_ordinal=1),
    )
    let tr_ref_mid = auth_t.export_transition(
      "tr_sp_lex_ref_mid",
      body=@ontology.TransitionStmt::Refuse(
        code="ERR_LEX_MID",
        branch_ordinal=1,
      ),
    )

    let mod_lex = @ontology.SchemaModule::new(
      "sp_f04_lex_order",
      entities=[spec_t],
      interactions=[
        @ontology.InteractionDecl::new(
          "seed_r1",
          params=[],
          actions=[
            @ontology.bind_birth_action(
              "a_seed_r1",
              b_t,
              id_expr=@ontology.Expr::LitString("r1"),
              decl_ordinal=1,
            ),
          ],
          outcome=@ontology.OutcomeSpec::CreatedIds(entity="sp_lex_t"),
        ),
        // Case 1 (`fold.mbt:1604, 1639` unordered dup birth + lexical_compare):
        // Same decl_ordinal=1 across all three declarations:
        // In UTF-8/C lexical order: "aa" < "m" < "z".
        // "z" has order=Some(1) and "aa" has order=None on fresh PK "dup_new" ->
        // unordered pair ("aa", "z") must pick inv_hi = "z" by lexical_compare, so Refuse("m") wins!
        @ontology.InteractionDecl::new(
          "compete_lexical_dup_born_mixed_order",
          params=[],
          actions=[
            @ontology.bind_birth_action(
              "z",
              b_t,
              id_expr=@ontology.Expr::LitString("dup_new"),
              order=Some(@ontology.OrderSpec::ConstOrder(1L)),
              decl_ordinal=1,
            ),
            @ontology.bind_birth_action(
              "aa",
              b_t,
              id_expr=@ontology.Expr::LitString("dup_new"),
              decl_ordinal=1,
            ),
            @ontology.bind_action(
              "m",
              tr_ref_m,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="r1"),
              decl_ordinal=1,
            ),
          ],
          outcome=@ontology.OutcomeSpec::Unit,
        ),
        // Case 2: Both MatchBorn unordered (order=None) on fresh PK "dup_new2"
        @ontology.InteractionDecl::new(
          "compete_lexical_dup_born_both_none",
          params=[],
          actions=[
            @ontology.bind_birth_action(
              "z",
              b_t,
              id_expr=@ontology.Expr::LitString("dup_new2"),
              decl_ordinal=1,
            ),
            @ontology.bind_birth_action(
              "aa",
              b_t,
              id_expr=@ontology.Expr::LitString("dup_new2"),
              decl_ordinal=1,
            ),
            @ontology.bind_action(
              "m",
              tr_ref_m,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="r1"),
              decl_ordinal=1,
            ),
          ],
          outcome=@ontology.OutcomeSpec::Unit,
        ),
        // Case 3 (`fold.mbt:1604` s0-existing guard):
        // PK "r1" ALREADY exists in s0. Two unordered MatchBorn("r1") at ord=1 & ord=3
        // compete with Refuse("r1") at ord=2: ord=1 already collides with s0, so
        // DUPLICATE_PRIMARY_KEY:sp_lex_t (ord=1) MUST beat ERR_LEX_MID (ord=2)!
        @ontology.InteractionDecl::new(
          "compete_s0_existing_dup_born",
          params=[],
          actions=[
            @ontology.bind_birth_action(
              "a_born_ord1",
              b_t,
              id_expr=@ontology.Expr::LitString("r1"),
              decl_ordinal=1,
            ),
            @ontology.bind_action(
              "a_mid_ref",
              tr_ref_mid,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="r1"),
              decl_ordinal=2,
            ),
            @ontology.bind_birth_action(
              "a_born_ord3",
              b_t,
              id_expr=@ontology.Expr::LitString("r1"),
              decl_ordinal=3,
            ),
          ],
          outcome=@ontology.OutcomeSpec::Unit,
        ),
      ],
    )

    let plan = @plan.compile_modules([mod_lex])
    let eng = @engine.Engine::open(driver, plan)
    let oracle = RefOracleDb::new([mod_lex])

    ref_run_and_verify_step(
      4,
      1,
      eng,
      oracle,
      "seed_r1",
      @engine.DispatchInput::new(),
      [],
    )

    sp_s2_expect_both_refused(
      "compete_lexical_dup_born_mixed_order",
      eng,
      oracle,
      "compete_lexical_dup_born_mixed_order",
      @engine.DispatchInput::new(),
      "ERR_LEX_M",
    )
    sp_s2_expect_both_refused(
      "compete_lexical_dup_born_both_none",
      eng,
      oracle,
      "compete_lexical_dup_born_both_none",
      @engine.DispatchInput::new(),
      "ERR_LEX_M",
    )
    sp_s2_expect_both_refused(
      "compete_s0_existing_dup_born",
      eng,
      oracle,
      "compete_s0_existing_dup_born",
      @engine.DispatchInput::new(),
      "DUPLICATE_PRIMARY_KEY:sp_lex_t",
    )
  })
}

///|
async test "m01_s2_f06_probe_3_onlyby_alias_and_rel_context_parity" {
  @driver.with_isolated_pg_db("m01_s2_f06_p3", max_connections=2, async fn(
    driver,
  ) {
    let (auth_d, ent_d, (d_tok, d_title, d_tag)) = @ontology.define_entity(
      SpObDoc::W,
      "sp_ob_doc",
      fn(m) {
        (
          m.registered_string("access_token", nullable=true),
          m.registered_string("title"),
          m.registered_string("tag"),
        )
      },
    )
    let (auth_c, _ent_c, (c_doc_id, c_tok, c_label, c_secret_note)) = @ontology.define_entity(
      SpObChild::W,
      "sp_ob_child",
      fn(m) {
        (
          m.fact_ref(ent_d, "doc_id"),
          m.registered_string("access_token", nullable=true),
          m.registered_string("label"),
          m.registered_string("hidden_note"),
        )
      },
    )
    let (auth_n, _ent_n, (n_key, n_title)) = @ontology.define_entity(
      SpObNested::W,
      "sp_ob_nested",
      fn(m) {
        (
          m.registered_string("secret_key", nullable=true),
          m.registered_string("title"),
        )
      },
    )

    let spec_d = auth_d.build_spec()
    let spec_c = auth_c.build_spec(foreign_keys=[
      {
        name: "fk_sp_ob_child_doc",
        child_fk_col: "doc_id",
        target_entity: "sp_ob_doc",
        parent_ref_col: "id",
      },
    ])
    let spec_n = auth_n.build_spec()

    let b_d = auth_d.export_birth(
      "b_sp_ob_doc",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_d, d_tok, @ontology.Expr::Param("tok")),
        @ontology.birth_set(auth_d, d_title, @ontology.Expr::Param("title")),
        @ontology.birth_set(auth_d, d_tag, @ontology.Expr::Param("tag")),
      ]),
    )
    let b_c = auth_c.export_birth(
      "b_sp_ob_child",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_c, c_doc_id, @ontology.Expr::Param("doc_id")),
        @ontology.birth_set(auth_c, c_tok, @ontology.Expr::Param("tok")),
        @ontology.birth_set(auth_c, c_label, @ontology.Expr::Param("label")),
        @ontology.birth_set(
          auth_c,
          c_secret_note,
          @ontology.Expr::Param("hidden_note"),
        ),
      ]),
    )
    let b_n = auth_n.export_birth(
      "b_sp_ob_nested",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_n, n_key, @ontology.Expr::Param("skey")),
        @ontology.birth_set(auth_n, n_title, @ontology.Expr::Param("title")),
      ]),
    )

    let mod_ob = @ontology.SchemaModule::new(
      "sp_f06_probe_3",
      entities=[spec_d, spec_c, spec_n],
      interactions=[
        @ontology.InteractionDecl::new(
          "seed_doc",
          params=[
            sp_s2_param("id", @ontology.ColumnValueType::Text),
            sp_s2_param("tok", @ontology.ColumnValueType::Text, required=false),
            sp_s2_param("title", @ontology.ColumnValueType::Text),
            sp_s2_param("tag", @ontology.ColumnValueType::Text),
          ],
          actions=[
            @ontology.bind_birth_action(
              "a_seed_doc",
              b_d,
              id_expr=@ontology.Expr::Param("id"),
              decl_ordinal=1,
            ),
          ],
          outcome=@ontology.OutcomeSpec::CreatedIds(entity="sp_ob_doc"),
        ),
        @ontology.InteractionDecl::new(
          "seed_child",
          params=[
            sp_s2_param("id", @ontology.ColumnValueType::Text),
            sp_s2_param("doc_id", @ontology.ColumnValueType::Text),
            sp_s2_param("tok", @ontology.ColumnValueType::Text, required=false),
            sp_s2_param("label", @ontology.ColumnValueType::Text),
            sp_s2_param("hidden_note", @ontology.ColumnValueType::Text),
          ],
          actions=[
            @ontology.bind_birth_action(
              "a_seed_child",
              b_c,
              id_expr=@ontology.Expr::Param("id"),
              decl_ordinal=1,
            ),
          ],
          outcome=@ontology.OutcomeSpec::CreatedIds(entity="sp_ob_child"),
        ),
        @ontology.InteractionDecl::new(
          "seed_nested",
          params=[
            sp_s2_param("id", @ontology.ColumnValueType::Text),
            sp_s2_param("skey", @ontology.ColumnValueType::Text, required=false),
            sp_s2_param("title", @ontology.ColumnValueType::Text),
          ],
          actions=[
            @ontology.bind_birth_action(
              "a_seed_nested",
              b_n,
              id_expr=@ontology.Expr::Param("id"),
              decl_ordinal=1,
            ),
          ],
          outcome=@ontology.OutcomeSpec::CreatedIds(entity="sp_ob_nested"),
        ),
      ],
      policies=[
        // PolicyMode::OnlyBy on sp_ob_doc
        @ontology.PolicySpec::new(
          name="pol_doc_onlyby",
          entity="sp_ob_doc",
          mode=@ontology.PolicyMode::OnlyBy(col="access_token"),
          predicate=@ontology.PolicyExpr::AllowAll,
        ),
        // Child has unconditional Allow(shows_cols=["label"]) + OnlyBy(col="access_token", shows_cols=["hidden_note"]).
        // Inside RelExists/RelCountCmp, child's pctx MUST NOT inherit root's access_token binding!
        @ontology.PolicySpec::new(
          name="pol_child_pub",
          entity="sp_ob_child",
          mode=@ontology.PolicyMode::Allow,
          shows_cols=["label", "doc_id"],
          predicate=@ontology.PolicyExpr::AllowAll,
        ),
        @ontology.PolicySpec::new(
          name="pol_child_onlyby",
          entity="sp_ob_child",
          mode=@ontology.PolicyMode::OnlyBy(col="access_token"),
          shows_cols=["doc_id", "hidden_note"],
          predicate=@ontology.PolicyExpr::AllowAll,
        ),
        // Nested PolicyExpr::OnlyBy inside PolicyMode::Allow on sp_ob_nested
        @ontology.PolicySpec::new(
          name="pol_nested_onlyby",
          entity="sp_ob_nested",
          mode=@ontology.PolicyMode::Allow,
          predicate=@ontology.PolicyExpr::OnlyBy(col="secret_key"),
        ),
      ],
      queries=[
        // Case 1: PolicyMode::OnlyBy alias param in top-level conjunctive AND filter (`TargetCol == Param("tok")`)
        @ontology.QuerySpec::new(
          name="q_doc_by_alias",
          entity="sp_ob_doc",
          params=[
            sp_s2_param("tok", @ontology.ColumnValueType::Text),
            sp_s2_param("tag_f", @ontology.ColumnValueType::Text),
          ],
          projections=[
            @ontology.project_field(d_title),
            @ontology.project_field(d_tag),
          ],
          filter=Some(
            @ontology.query_where(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::And,
                @ontology.Expr::Binary(
                  @ontology.BinaryOp::Eq,
                  @ontology.field_expr(d_tag),
                  @ontology.Expr::Param("tag_f"),
                ),
                @ontology.Expr::Binary(
                  @ontology.BinaryOp::Eq,
                  @ontology.field_expr(d_tok),
                  @ontology.Expr::Param("tok"),
                ),
              ),
            ),
          ),
        ),
        // Case 2: Reversed equality `Param("tok_rev") == TargetCol`
        @ontology.QuerySpec::new(
          name="q_doc_by_alias_rev",
          entity="sp_ob_doc",
          params=[sp_s2_param("tok_rev", @ontology.ColumnValueType::Text)],
          projections=[@ontology.project_field(d_title)],
          filter=Some(
            @ontology.query_where(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.Expr::Param("tok_rev"),
                @ontology.field_expr(d_tok),
              ),
            ),
          ),
        ),
        // Case 3: Nested PolicyExpr::OnlyBy(col="secret_key") bound via alias Param("k_alias")
        @ontology.QuerySpec::new(
          name="q_nested_by_alias",
          entity="sp_ob_nested",
          params=[sp_s2_param("k_alias", @ontology.ColumnValueType::Text)],
          projections=[@ontology.project_field(n_title)],
          filter=Some(
            @ontology.query_where(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.field_expr(n_key),
                @ontology.Expr::Param("k_alias"),
              ),
            ),
          ),
        ),
        // Case 4: RelExists predicate context isolation (child's OnlyBy("access_token") MUST NOT inherit root's binding!)
        @ontology.QuerySpec::new(
          name="q_doc_rel_exists_iso",
          entity="sp_ob_doc",
          params=[sp_s2_param("tok", @ontology.ColumnValueType::Text)],
          projections=[@ontology.project_field(d_title)],
          filter=Some(
            @ontology.query_where(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.field_expr(d_tok),
                @ontology.Expr::Param("tok"),
              ),
            ),
          ),
          rel_filters=[
            @ontology.QueryRelFilter::RelExists(
              target_entity="sp_ob_child",
              target_fk_col="doc_id",
              root_ref_col="id",
              predicate=Some(
                @ontology.Expr::Binary(
                  @ontology.BinaryOp::Eq,
                  @ontology.Expr::VisibleOr(
                    col_expr=@ontology.field_expr(c_secret_note),
                    fallback=@ontology.Expr::LitString("MASKED"),
                  ),
                  @ontology.Expr::LitString("MASKED"),
                ),
              ),
            ),
          ],
        ),
        // Case 5: RelCountCmp predicate context isolation (same invariant with count == 1)
        @ontology.QuerySpec::new(
          name="q_doc_rel_count_iso",
          entity="sp_ob_doc",
          params=[sp_s2_param("tok", @ontology.ColumnValueType::Text)],
          projections=[@ontology.project_field(d_title)],
          filter=Some(
            @ontology.query_where(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.field_expr(d_tok),
                @ontology.Expr::Param("tok"),
              ),
            ),
          ),
          rel_filters=[
            @ontology.QueryRelFilter::RelCountCmp(
              target_entity="sp_ob_child",
              target_fk_col="doc_id",
              root_ref_col="id",
              predicate=Some(
                @ontology.Expr::Binary(
                  @ontology.BinaryOp::Eq,
                  @ontology.Expr::VisibleOr(
                    col_expr=@ontology.field_expr(c_secret_note),
                    fallback=@ontology.Expr::LitString("MASKED"),
                  ),
                  @ontology.Expr::LitString("MASKED"),
                ),
              ),
              op=@ontology.BinaryOp::Eq,
              rhs=@ontology.Expr::LitInt(1L),
            ),
          ],
        ),
      ],
    )

    let plan = @plan.compile_modules([mod_ob])
    let eng = @engine.Engine::open(driver, plan)
    let oracle = RefOracleDb::new([mod_ob])

    ref_run_and_verify_step(
      5,
      1,
      eng,
      oracle,
      "seed_doc",
      @engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("d1")),
          ("tok", @driver.SqlValue::Text("tok_secret_1")),
          ("title", @driver.SqlValue::Text("Alpha")),
          ("tag", @driver.SqlValue::Text("pub")),
        ]),
      ),
      [],
    )
    ref_run_and_verify_step(
      5,
      2,
      eng,
      oracle,
      "seed_doc",
      @engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("d2")),
          ("tok", @driver.SqlValue::Text("tok_secret_2")),
          ("title", @driver.SqlValue::Text("Beta")),
          ("tag", @driver.SqlValue::Text("pub")),
        ]),
      ),
      [],
    )
    ref_run_and_verify_step(
      5,
      3,
      eng,
      oracle,
      "seed_child",
      @engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("c1")),
          ("doc_id", @driver.SqlValue::Text("d1")),
          ("tok", @driver.SqlValue::Text("tok_secret_1")),
          ("label", @driver.SqlValue::Text("L1")),
          ("hidden_note", @driver.SqlValue::Text("TOP_SECRET")),
        ]),
      ),
      [],
    )
    ref_run_and_verify_step(
      5,
      4,
      eng,
      oracle,
      "seed_nested",
      @engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("n1")),
          ("skey", @driver.SqlValue::Text("k_42")),
          ("title", @driver.SqlValue::Text("NestedOne")),
        ]),
      ),
      [],
    )

    // Case 1: PolicyMode::OnlyBy alias binding in conjunctive AND
    sp_s2_assert_query_parity(
      "q_doc_by_alias_hit",
      eng,
      oracle,
      "q_doc_by_alias",
      @engine.QueryInput::new(
        params=Map([
          ("tok", @driver.SqlValue::Text("tok_secret_1")),
          ("tag_f", @driver.SqlValue::Text("pub")),
        ]),
      ),
      ["d1"],
    )
    sp_s2_assert_query_parity(
      "q_doc_by_alias_miss",
      eng,
      oracle,
      "q_doc_by_alias",
      @engine.QueryInput::new(
        params=Map([
          ("tok", @driver.SqlValue::Text("wrong_tok")),
          ("tag_f", @driver.SqlValue::Text("pub")),
        ]),
      ),
      [],
    )

    // Case 2: Reversed `Param == TargetCol` alias
    sp_s2_assert_query_parity(
      "q_doc_by_alias_rev",
      eng,
      oracle,
      "q_doc_by_alias_rev",
      @engine.QueryInput::new(
        params=Map([("tok_rev", @driver.SqlValue::Text("tok_secret_2"))]),
      ),
      ["d2"],
    )

    // Case 3: Nested PolicyExpr::OnlyBy alias
    sp_s2_assert_query_parity(
      "q_nested_by_alias",
      eng,
      oracle,
      "q_nested_by_alias",
      @engine.QueryInput::new(
        params=Map([("k_alias", @driver.SqlValue::Text("k_42"))]),
      ),
      ["n1"],
    )

    // Case 4 & 5: RelExists & RelCountCmp predicate isolation (child hidden_note MUST be MASKED)
    sp_s2_assert_query_parity(
      "q_doc_rel_exists_iso",
      eng,
      oracle,
      "q_doc_rel_exists_iso",
      @engine.QueryInput::new(
        params=Map([("tok", @driver.SqlValue::Text("tok_secret_1"))]),
      ),
      ["d1"],
    )
    sp_s2_assert_query_parity(
      "q_doc_rel_count_iso",
      eng,
      oracle,
      "q_doc_rel_count_iso",
      @engine.QueryInput::new(
        params=Map([("tok", @driver.SqlValue::Text("tok_secret_1"))]),
      ),
      ["d1"],
    )
  })
}
