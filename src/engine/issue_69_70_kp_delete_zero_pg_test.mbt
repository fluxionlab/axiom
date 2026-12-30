///|
/// Regression tests for GitHub issues #69 and #70 on real PostgreSQL 18.7 (`native` + `js`):
/// - `#69`: `IvmKeyedProjectionDeleteZero` in BOTH Mode C and Mode D must populate
///   `deleted_ids_by_ent[host_ent]` for physically deleted KP rows so R3-B-01 host-delete
///   cleanup terminates active (`pending` / `processing`) `_ExternalProcessAttempt_` rows
///   (`status = 'settled'`, `settled_outcome = 'host_deleted'`, leases cleared), while
///   leaving attempts on surviving KP rows untouched.
/// - `#70`: `IvmKeyedProjectionDeleteZero` in BOTH Mode C and Mode D must invalidate
///   `updated_max_version_by_ent[host_ent]` whenever `>= 1` KP row is physically deleted,
///   so `OutcomeSpec::UpdatedVersion(kp_ent)` returns `0L` when all touched KP rows are
///   deleted, and returns the exact maximum `_version` across surviving touched KP rows
///   (even when a later cascade layer births another KP row with a smaller `_version`).

///|
priv enum Issue69Src {
  Witness
}

///|
priv enum Issue69Kp {
  Witness
}

///|
priv enum Issue70Src {
  Witness
}

///|
priv enum Issue70Kp {
  Witness
}

///|
fn i69_70_param(
  name : String,
  value_type : @ontology.ColumnValueType,
) -> @ontology.ParamDecl {
  { name, value_type, required: true, }
}

///|
fn i69_70_has_tag(
  tags : ReadOnlyArray[@sql_compiler.PlanOpTag],
  target : @sql_compiler.PlanOpTag,
) -> Bool {
  for t in tags {
    if t == target {
      return true
    }
  }
  false
}

///|
async test "issue_69_kp_delete_zero_ep_orphan_pg: Mode C and Mode D DeleteZero terminate active EP attempts" {
  let (auth_src, _ent_src, (src_grp, src_amt, src_st)) = @ontology.define_entity(
    Issue69Src::Witness,
    "i69_src",
    fn(m) {
      let grp = m.fact_string("grp_k")
      let amt = m.registered_int("amt")
      let st = m.state_col("state", states=["active", "dropped"], initial_states=[
        "active", "dropped",
      ])
      (grp, amt, st)
    },
  )
  let (auth_kp, _ent_kp, (kp_grp, kp_cnt, kp_sum)) = @ontology.define_entity(
    Issue69Kp::Witness,
    "i69_kp",
    fn(m) {
      let grp = m.fact_string("grp_k")
      let cnt = m.derived_int("cnt")
      let sum = m.derived_int("tot_amt")
      (grp, cnt, sum)
    },
  )

  let active_filter = Some(
    @ontology.Expr::Binary(
      @ontology.BinaryOp::Eq,
      @ontology.Expr::TargetCol(entity="i69_src", col="state"),
      @ontology.Expr::LitString("active"),
    ),
  )

  let spec_src = auth_src.build_spec()
  let spec_kp = auth_kp.build_spec(derived=[
    auth_kp.define_derived(
      kp_cnt,
      @ontology.DerivedDef::keyed_projection(
        source_entity="i69_src",
        key_cols=["grp_k"],
        value_expr=@ontology.Expr::LitInt(1L),
        reducer=Some(@ontology.ProjectionReducer::Count),
        filter=active_filter,
      ),
    ),
    auth_kp.define_derived(
      kp_sum,
      @ontology.DerivedDef::keyed_projection(
        source_entity="i69_src",
        key_cols=["grp_k"],
        value_expr=@ontology.Expr::TargetCol(entity="i69_src", col="amt"),
        reducer=Some(
          @ontology.ProjectionReducer::Sum(
            @ontology.Expr::TargetCol(entity="i69_src", col="amt"),
          ),
        ),
        filter=active_filter,
      ),
    ),
  ])

  let b_src = auth_src.export_birth(
    "b_i69_src",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_src, src_grp, @ontology.Expr::Param("grp_k")),
      @ontology.birth_set(auth_src, src_amt, @ontology.Expr::Param("amt")),
      @ontology.birth_state(auth_src, src_st, "active"),
    ]),
  )
  let tr_drop_c_upd = auth_src.export_transition(
    "tr_i69_drop_c_upd",
    from_states=Some(["active"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_src, src_st, "dropped"),
    ]),
  )
  let tr_drop_c_del = auth_src.export_transition(
    "tr_i69_drop_c_del",
    body=@ontology.delete_stmt(auth_src),
  )
  let tr_drop_d = auth_src.export_transition(
    "tr_i69_drop_d",
    from_states=Some(["active"]),
    body=@ontology.TransitionStmt::Branch(
      cond=@ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.Expr::Param("do_drop"),
        @ontology.Expr::LitBool(true),
      ),
      then_branch=@ontology.patch_stmt([
        @ontology.patch_state(auth_src, src_st, "dropped"),
      ]),
      else_branch=@ontology.TransitionStmt::Skip,
    ),
  )

  let match_sid = @ontology.MatchSpec::MatchByColEq(
    target_col="id",
    scalar=@ontology.ScalarRef::ParamScalar("sid"),
    extra_filter=None,
  )

  let ep_kp = @ontology.ExternalProcessDecl::new(
    name="ep_i69_kp",
    host_entity="i69_kp",
    trigger_on_born=true,
    input_cols=[@ontology.project_field(kp_grp)],
    idempotency_contract=@ontology.AdapterIdempotencyContract::AtomicIdempotent,
    timeout_ms=10000L,
    max_attempts=3,
    base_backoff_ms=500L,
    max_backoff_ms=5000L,
  )

  let plan = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_i69",
      entities=[spec_src, spec_kp],
      interactions=[
        @ontology.InteractionDecl::new(
          "birth_src",
          params=[
            i69_70_param("sid", @ontology.ColumnValueType::Text),
            i69_70_param("grp_k", @ontology.ColumnValueType::Text),
            i69_70_param("amt", @ontology.ColumnValueType::Int64),
          ],
          actions=[
            @ontology.bind_birth_action(
              "a_birth_src",
              b_src,
              id_expr=@ontology.Expr::Param("sid"),
            ),
          ],
          outcome=@ontology.OutcomeSpec::CreatedIds(entity="i69_kp"),
        ),
        @ontology.InteractionDecl::new(
          "drop_src_c_upd",
          params=[i69_70_param("sid", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action(
              "a_drop_c_upd",
              tr_drop_c_upd,
              match_spec=match_sid,
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "drop_src_c_del",
          params=[i69_70_param("sid", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action(
              "a_drop_c_del",
              tr_drop_c_del,
              match_spec=match_sid,
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "drop_src_d",
          params=[
            i69_70_param("sid", @ontology.ColumnValueType::Text),
            i69_70_param("do_drop", @ontology.ColumnValueType::Bool),
          ],
          actions=[
            @ontology.bind_action(
              "a_drop_d",
              tr_drop_d,
              match_spec=match_sid,
              on_zero_match_refuse=Some("NO_ROW"),
            ),
          ],
        ),
      ],
      external_processes=[ep_kp],
    ),
  ])

  @driver.with_isolated_pg_db("i69_kp_del_ep", async fn(pg_raw) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let eng = @engine.Engine::open(pg, plan)

    // --- A. Mode C SetUpdateWithChange + IvmKeyedProjectionDeleteZero on `pending` EP attempt ---
    let res_c1 = eng.dispatch(
      "birth_src",
      input=@engine.DispatchInput::new(
        params=Map([
          ("sid", @driver.SqlValue::Text("s_c1")),
          ("grp_k", @driver.SqlValue::Text("g_c1")),
          ("amt", @driver.SqlValue::Int(10L)),
        ]),
        now_ms=1000L,
      ),
    )
    let kp_c1 = match res_c1.outcome {
      @engine.DispatchOutcome::CreatedIds(entity="i69_kp", ids~) => {
        assert_eq(ids.length(), 1)
        ids[0]
      }
      _ => fail("expected CreatedIds(i69_kp, [id]) for g_c1")
    }
    eng.reset_executed_op_tags()
    let _ = eng.dispatch(
      "drop_src_c_upd",
      input=@engine.DispatchInput::new(
        params=Map([("sid", @driver.SqlValue::Text("s_c1"))]),
        now_ms=1100L,
      ),
    )
    let tags_c1 = eng.executed_op_tags()
    assert_true(
      i69_70_has_tag(tags_c1, @sql_compiler.PlanOpTag::SetUpdateWithChangeTag),
    )
    assert_true(
      i69_70_has_tag(
        tags_c1,
        @sql_compiler.PlanOpTag::IvmKeyedProjectionDeleteZeroTag,
      ),
    )
    assert_false(
      i69_70_has_tag(
        tags_c1,
        @sql_compiler.PlanOpTag::FoldWriteBackWithChangeTag,
      ),
    )
    let kp_c1_cnt = pg.query(
      "SELECT COUNT(*) FROM \"i69_kp\" WHERE \"id\" = $1::text",
      [@driver.SqlValue::Text(kp_c1)],
    )
    assert_eq(kp_c1_cnt[0].get_at(0), Some(@driver.SqlValue::Int(0L)))
    let att_c1 = pg.query(
      "SELECT \"status\", \"settled_outcome\", \"claim_lease_token\", \"lease_owner\", \"lease_until_ms\" FROM \"_ExternalProcessAttempt_\" WHERE \"host_entity\" = 'i69_kp' AND \"host_id\" = $1::text",
      [@driver.SqlValue::Text(kp_c1)],
    )
    assert_eq(att_c1.length(), 1)
    assert_eq(att_c1[0].get_at(0), Some(@driver.SqlValue::Text("settled")))
    assert_eq(att_c1[0].get_at(1), Some(@driver.SqlValue::Text("host_deleted")))
    assert_eq(att_c1[0].get_at(2), Some(@driver.SqlValue::Null))
    assert_eq(att_c1[0].get_at(3), Some(@driver.SqlValue::Null))
    assert_eq(att_c1[0].get_at(4), Some(@driver.SqlValue::Null))

    // Claiming pending attempts MUST return 0 (no orphaned pending row!)
    let claimed_after_c1 = eng.claim_external_process_batch(
      process_names=["ep_i69_kp"],
      limit=10,
      claim_lease_token="tok_after_c1",
      lease_owner="w1",
      now_ms=1200L,
    )
    assert_eq(claimed_after_c1.length(), 0)

    // --- B. Mode C SetDeleteWithChange + IvmKeyedProjectionDeleteZero on `processing` (claimed) EP attempt ---
    let res_c2 = eng.dispatch(
      "birth_src",
      input=@engine.DispatchInput::new(
        params=Map([
          ("sid", @driver.SqlValue::Text("s_c2")),
          ("grp_k", @driver.SqlValue::Text("g_c2")),
          ("amt", @driver.SqlValue::Int(20L)),
        ]),
        now_ms=1300L,
      ),
    )
    let kp_c2 = match res_c2.outcome {
      @engine.DispatchOutcome::CreatedIds(entity="i69_kp", ids~) => {
        assert_eq(ids.length(), 1)
        ids[0]
      }
      _ => fail("expected CreatedIds(i69_kp, [id]) for g_c2")
    }
    let claimed_c2 = eng.claim_external_process_batch(
      process_names=["ep_i69_kp"],
      limit=10,
      claim_lease_token="tok_c2",
      lease_owner="w1",
      now_ms=1350L,
    )
    assert_eq(claimed_c2.length(), 1)
    assert_eq(claimed_c2[0].host_id, kp_c2)
    eng.reset_executed_op_tags()
    let _ = eng.dispatch(
      "drop_src_c_del",
      input=@engine.DispatchInput::new(
        params=Map([("sid", @driver.SqlValue::Text("s_c2"))]),
        now_ms=1400L,
      ),
    )
    let tags_c2 = eng.executed_op_tags()
    assert_true(
      i69_70_has_tag(tags_c2, @sql_compiler.PlanOpTag::SetDeleteWithChangeTag),
    )
    assert_true(
      i69_70_has_tag(
        tags_c2,
        @sql_compiler.PlanOpTag::IvmKeyedProjectionDeleteZeroTag,
      ),
    )
    assert_false(
      i69_70_has_tag(
        tags_c2,
        @sql_compiler.PlanOpTag::FoldWriteBackWithChangeTag,
      ),
    )
    let att_c2 = pg.query(
      "SELECT \"status\", \"settled_outcome\", \"claim_lease_token\", \"lease_owner\", \"lease_until_ms\" FROM \"_ExternalProcessAttempt_\" WHERE \"host_entity\" = 'i69_kp' AND \"host_id\" = $1::text",
      [@driver.SqlValue::Text(kp_c2)],
    )
    assert_eq(att_c2.length(), 1)
    assert_eq(att_c2[0].get_at(0), Some(@driver.SqlValue::Text("settled")))
    assert_eq(att_c2[0].get_at(1), Some(@driver.SqlValue::Text("host_deleted")))
    assert_eq(att_c2[0].get_at(2), Some(@driver.SqlValue::Null))
    assert_eq(att_c2[0].get_at(3), Some(@driver.SqlValue::Null))
    assert_eq(att_c2[0].get_at(4), Some(@driver.SqlValue::Null))

    // --- C. Mode D FoldWriteBackWithChange + IvmKeyedProjectionDeleteZero on `pending` & `processing` ---
    let res_d1 = eng.dispatch(
      "birth_src",
      input=@engine.DispatchInput::new(
        params=Map([
          ("sid", @driver.SqlValue::Text("s_d1")),
          ("grp_k", @driver.SqlValue::Text("g_d1")),
          ("amt", @driver.SqlValue::Int(30L)),
        ]),
        now_ms=2000L,
      ),
    )
    let kp_d1 = match res_d1.outcome {
      @engine.DispatchOutcome::CreatedIds(entity="i69_kp", ids~) => {
        assert_eq(ids.length(), 1)
        ids[0]
      }
      _ => fail("expected CreatedIds(i69_kp, [id]) for g_d1")
    }
    eng.reset_executed_op_tags()
    let _ = eng.dispatch(
      "drop_src_d",
      input=@engine.DispatchInput::new(
        params=Map([
          ("sid", @driver.SqlValue::Text("s_d1")),
          ("do_drop", @driver.SqlValue::Bool(true)),
        ]),
        now_ms=2100L,
      ),
    )
    let tags_d1 = eng.executed_op_tags()
    assert_true(
      i69_70_has_tag(
        tags_d1,
        @sql_compiler.PlanOpTag::FoldWriteBackWithChangeTag,
      ),
    )
    assert_true(
      i69_70_has_tag(
        tags_d1,
        @sql_compiler.PlanOpTag::IvmKeyedProjectionMergeTag,
      ),
    )
    assert_true(
      i69_70_has_tag(
        tags_d1,
        @sql_compiler.PlanOpTag::IvmKeyedProjectionDeleteZeroTag,
      ),
    )
    let att_d1 = pg.query(
      "SELECT \"status\", \"settled_outcome\", \"claim_lease_token\", \"lease_owner\" FROM \"_ExternalProcessAttempt_\" WHERE \"host_entity\" = 'i69_kp' AND \"host_id\" = $1::text",
      [@driver.SqlValue::Text(kp_d1)],
    )
    assert_eq(att_d1.length(), 1)
    assert_eq(att_d1[0].get_at(0), Some(@driver.SqlValue::Text("settled")))
    assert_eq(att_d1[0].get_at(1), Some(@driver.SqlValue::Text("host_deleted")))
    assert_eq(att_d1[0].get_at(2), Some(@driver.SqlValue::Null))
    assert_eq(att_d1[0].get_at(3), Some(@driver.SqlValue::Null))

    // Mode D on `processing` (claimed) attempt
    let res_d2 = eng.dispatch(
      "birth_src",
      input=@engine.DispatchInput::new(
        params=Map([
          ("sid", @driver.SqlValue::Text("s_d2")),
          ("grp_k", @driver.SqlValue::Text("g_d2")),
          ("amt", @driver.SqlValue::Int(40L)),
        ]),
        now_ms=2200L,
      ),
    )
    let kp_d2 = match res_d2.outcome {
      @engine.DispatchOutcome::CreatedIds(entity="i69_kp", ids~) => {
        assert_eq(ids.length(), 1)
        ids[0]
      }
      _ => fail("expected CreatedIds(i69_kp, [id]) for g_d2")
    }
    let claimed_d2 = eng.claim_external_process_batch(
      process_names=["ep_i69_kp"],
      limit=10,
      claim_lease_token="tok_d2",
      lease_owner="w1",
      now_ms=2250L,
    )
    assert_eq(claimed_d2.length(), 1)
    assert_eq(claimed_d2[0].host_id, kp_d2)
    let _ = eng.dispatch(
      "drop_src_d",
      input=@engine.DispatchInput::new(
        params=Map([
          ("sid", @driver.SqlValue::Text("s_d2")),
          ("do_drop", @driver.SqlValue::Bool(true)),
        ]),
        now_ms=2300L,
      ),
    )
    let att_d2 = pg.query(
      "SELECT \"status\", \"settled_outcome\", \"claim_lease_token\", \"lease_owner\", \"lease_until_ms\" FROM \"_ExternalProcessAttempt_\" WHERE \"host_entity\" = 'i69_kp' AND \"host_id\" = $1::text",
      [@driver.SqlValue::Text(kp_d2)],
    )
    assert_eq(att_d2.length(), 1)
    assert_eq(att_d2[0].get_at(0), Some(@driver.SqlValue::Text("settled")))
    assert_eq(att_d2[0].get_at(1), Some(@driver.SqlValue::Text("host_deleted")))
    assert_eq(att_d2[0].get_at(2), Some(@driver.SqlValue::Null))
    assert_eq(att_d2[0].get_at(3), Some(@driver.SqlValue::Null))
    assert_eq(att_d2[0].get_at(4), Some(@driver.SqlValue::Null))

    // --- D. Surviving KP row (multiplicity 2 -> 1) MUST keep EP `pending`; only 1 -> 0 terminates it ---
    let res_m1 = eng.dispatch(
      "birth_src",
      input=@engine.DispatchInput::new(
        params=Map([
          ("sid", @driver.SqlValue::Text("s_m1")),
          ("grp_k", @driver.SqlValue::Text("g_multi")),
          ("amt", @driver.SqlValue::Int(5L)),
        ]),
        now_ms=3000L,
      ),
    )
    let kp_multi = match res_m1.outcome {
      @engine.DispatchOutcome::CreatedIds(entity="i69_kp", ids~) => {
        assert_eq(ids.length(), 1)
        ids[0]
      }
      _ => fail("expected CreatedIds(i69_kp, [id]) for g_multi")
    }
    let _ = eng.dispatch(
      "birth_src",
      input=@engine.DispatchInput::new(
        params=Map([
          ("sid", @driver.SqlValue::Text("s_m2")),
          ("grp_k", @driver.SqlValue::Text("g_multi")),
          ("amt", @driver.SqlValue::Int(7L)),
        ]),
        now_ms=3050L,
      ),
    )
    // Dropping s_m1 leaves s_m2 active (multiplicity = 1) -> KP row survives -> EP stays `pending`!
    let _ = eng.dispatch(
      "drop_src_c_upd",
      input=@engine.DispatchInput::new(
        params=Map([("sid", @driver.SqlValue::Text("s_m1"))]),
        now_ms=3100L,
      ),
    )
    let att_m_mid = pg.query(
      "SELECT \"status\", \"settled_outcome\" FROM \"_ExternalProcessAttempt_\" WHERE \"host_entity\" = 'i69_kp' AND \"host_id\" = $1::text",
      [@driver.SqlValue::Text(kp_multi)],
    )
    assert_eq(att_m_mid.length(), 1)
    assert_eq(att_m_mid[0].get_at(0), Some(@driver.SqlValue::Text("pending")))
    assert_eq(att_m_mid[0].get_at(1), Some(@driver.SqlValue::Null))

    // Dropping final source row s_m2 (Mode D) drops multiplicity to 0 -> EP becomes `host_deleted`!
    let _ = eng.dispatch(
      "drop_src_d",
      input=@engine.DispatchInput::new(
        params=Map([
          ("sid", @driver.SqlValue::Text("s_m2")),
          ("do_drop", @driver.SqlValue::Bool(true)),
        ]),
        now_ms=3200L,
      ),
    )
    let att_m_end = pg.query(
      "SELECT \"status\", \"settled_outcome\" FROM \"_ExternalProcessAttempt_\" WHERE \"host_entity\" = 'i69_kp' AND \"host_id\" = $1::text",
      [@driver.SqlValue::Text(kp_multi)],
    )
    assert_eq(att_m_end.length(), 1)
    assert_eq(att_m_end[0].get_at(0), Some(@driver.SqlValue::Text("settled")))
    assert_eq(
      att_m_end[0].get_at(1),
      Some(@driver.SqlValue::Text("host_deleted")),
    )
  })
}

///|
async test "issue_70_kp_delete_zero_updated_version_pg: Mode C and Mode D invalidate ghost version and preserve surviving max version" {
  let (auth_src, ent_src, (src_grp, src_amt, src_st)) = @ontology.define_entity(
    Issue70Src::Witness,
    "i70_src",
    fn(m) {
      let grp = m.fact_string("grp_k")
      let amt = m.registered_int("amt")
      let st = m.state_col(
        "state",
        states=[
          "active", "active_hi", "active_lo", "ephem_c", "ephem_d", "ephem_l2", "dropped",
          "dropped_l2",
        ],
        initial_states=[
          "active", "active_hi", "active_lo", "ephem_c", "ephem_d", "ephem_l2",
        ],
      )
      (grp, amt, st)
    },
  )
  let (auth_kp, _ent_kp, (_kp_grp, kp_cnt, kp_sum)) = @ontology.define_entity(
    Issue70Kp::Witness,
    "i70_kp",
    fn(m) {
      let grp = m.fact_string("grp_k")
      let cnt = m.derived_int("cnt")
      let sum = m.derived_int("tot_amt")
      (grp, cnt, sum)
    },
  )

  // KP filter includes active / ephem_c / ephem_d / ephem_l2 and excludes dropped / dropped_l2
  let kp_filter = Some(
    @ontology.Expr::Binary(
      @ontology.BinaryOp::And,
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Neq,
        @ontology.Expr::TargetCol(entity="i70_src", col="state"),
        @ontology.Expr::LitString("dropped"),
      ),
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Neq,
        @ontology.Expr::TargetCol(entity="i70_src", col="state"),
        @ontology.Expr::LitString("dropped_l2"),
      ),
    ),
  )

  let spec_src = auth_src.build_spec()
  let spec_kp = auth_kp.build_spec(derived=[
    auth_kp.define_derived(
      kp_cnt,
      @ontology.DerivedDef::keyed_projection(
        source_entity="i70_src",
        key_cols=["grp_k"],
        value_expr=@ontology.Expr::LitInt(1L),
        reducer=Some(@ontology.ProjectionReducer::Count),
        filter=kp_filter,
      ),
    ),
    auth_kp.define_derived(
      kp_sum,
      @ontology.DerivedDef::keyed_projection(
        source_entity="i70_src",
        key_cols=["grp_k"],
        value_expr=@ontology.Expr::TargetCol(entity="i70_src", col="amt"),
        reducer=Some(
          @ontology.ProjectionReducer::Sum(
            @ontology.Expr::TargetCol(entity="i70_src", col="amt"),
          ),
        ),
        filter=kp_filter,
      ),
    ),
  ])

  // Seed active source rows (distinct `active_hi` / `active_lo` states guarantee static disjointness for Mode C)
  let b_active_hi = auth_src.export_birth(
    "b_i70_active_hi",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_src, src_grp, @ontology.Expr::Param("grp_k")),
      @ontology.birth_set(auth_src, src_amt, @ontology.Expr::Param("amt")),
      @ontology.birth_state(auth_src, src_st, "active_hi"),
    ]),
  )
  let b_active_lo = auth_src.export_birth(
    "b_i70_active_lo",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_src, src_grp, @ontology.Expr::Param("grp_k")),
      @ontology.birth_set(auth_src, src_amt, @ontology.Expr::Param("amt")),
      @ontology.birth_state(auth_src, src_st, "active_lo"),
    ]),
  )
  let tr_bump_hi = auth_src.export_transition(
    "tr_i70_bump_hi",
    from_states=Some(["active_hi"]),
    body=@ontology.patch_stmt([
      @ontology.patch_add(auth_src, src_amt, @ontology.Expr::LitInt(1L)),
    ]),
  )
  let tr_bump_lo = auth_src.export_transition(
    "tr_i70_bump_lo",
    from_states=Some(["active_lo"]),
    body=@ontology.patch_stmt([
      @ontology.patch_add(auth_src, src_amt, @ontology.Expr::LitInt(1L)),
    ]),
  )

  // Mode C ephemeral birth (Layer 0 Mode C -> Layer 1 Mode C DeleteZero)
  let b_ephem_c = auth_src.export_birth(
    "b_i70_ephem_c",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_src, src_grp, @ontology.Expr::Param("grp_k")),
      @ontology.birth_set(auth_src, src_amt, @ontology.Expr::Param("amt")),
      @ontology.birth_state(auth_src, src_st, "ephem_c"),
    ]),
  )

  // Mode D ephemeral birth (Layer 0 Mode D MatchKeyOrBorn -> Layer 1 Mode D Branch DeleteZero)
  let b_ephem_d = auth_src.export_birth(
    "b_i70_ephem_d",
    is_key_or_born=true,
    body=@ontology.TransitionStmt::KeyOrBornBranch(
      on_born=@ontology.patch_stmt([
        @ontology.birth_set(auth_src, src_grp, @ontology.Expr::Param("grp_k")),
        @ontology.birth_set(auth_src, src_amt, @ontology.Expr::Param("amt")),
        @ontology.birth_state(auth_src, src_st, "ephem_d"),
      ]),
      on_existing=@ontology.patch_stmt([
        @ontology.patch_add(auth_src, src_amt, @ontology.Expr::Param("amt")),
      ]),
    ),
  )

  // Mixed surviving row transitions (Layer 0 bumps both hi & lo, Layer 1 deletes hi only)
  let tr_mark_ephem_c = auth_src.export_transition(
    "tr_i70_mark_ephem_c",
    from_states=Some(["active_hi"]),
    body=@ontology.patch_stmt([
      @ontology.patch_add(auth_src, src_amt, @ontology.Expr::LitInt(1L)),
      @ontology.patch_state(auth_src, src_st, "ephem_c"),
    ]),
  )
  let tr_mark_ephem_d = auth_src.export_transition(
    "tr_i70_mark_ephem_d",
    from_states=Some(["active_hi"]),
    body=@ontology.TransitionStmt::Branch(
      cond=@ontology.Expr::LitBool(true),
      then_branch=@ontology.patch_stmt([
        @ontology.patch_add(auth_src, src_amt, @ontology.Expr::LitInt(1L)),
        @ontology.patch_state(auth_src, src_st, "ephem_d"),
      ]),
      else_branch=@ontology.TransitionStmt::Skip,
    ),
  )
  let tr_bump_lo_d = auth_src.export_transition(
    "tr_i70_bump_lo_d",
    from_states=Some(["active_lo"]),
    body=@ontology.TransitionStmt::Branch(
      cond=@ontology.Expr::LitBool(true),
      then_branch=@ontology.patch_stmt([
        @ontology.patch_add(auth_src, src_amt, @ontology.Expr::LitInt(1L)),
      ]),
      else_branch=@ontology.TransitionStmt::Skip,
    ),
  )
  let tr_mark_ephem_l2 = auth_src.export_transition(
    "tr_i70_mark_ephem_l2",
    from_states=Some(["active_hi"]),
    body=@ontology.patch_stmt([
      @ontology.patch_add(auth_src, src_amt, @ontology.Expr::LitInt(1L)),
      @ontology.patch_state(auth_src, src_st, "ephem_l2"),
    ]),
  )

  // Cascade rules:
  // 1) Layer 1 Mode C: `ephem_c` -> `dropped`
  let tr_cascade_drop_c = auth_src.export_transition(
    "tr_i70_cascade_drop_c",
    from_states=Some(["ephem_c"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_src, src_st, "dropped"),
    ]),
  )
  let match_cause_self = @ontology.MatchSpec::MatchByColEq(
    target_col="id",
    scalar=@ontology.ScalarRef::CausePkScalar,
    extra_filter=None,
  )
  let rule_drop_c = @ontology.bind_transition_on_enter(
    "rule_i70_drop_c",
    ent_src,
    cause_state="ephem_c",
    tr_cascade_drop_c,
    match_spec=match_cause_self,
  )

  // 2) Layer 1 Mode D: `ephem_d` -> `dropped` (Branch forces Mode D)
  let tr_cascade_drop_d = auth_src.export_transition(
    "tr_i70_cascade_drop_d",
    from_states=Some(["ephem_d"]),
    body=@ontology.TransitionStmt::Branch(
      cond=@ontology.Expr::LitBool(true),
      then_branch=@ontology.patch_stmt([
        @ontology.patch_state(auth_src, src_st, "dropped"),
      ]),
      else_branch=@ontology.TransitionStmt::Skip,
    ),
  )
  let rule_drop_d = @ontology.bind_transition_on_enter(
    "rule_i70_drop_d",
    ent_src,
    cause_state="ephem_d",
    tr_cascade_drop_d,
    match_spec=@ontology.MatchSpec::MatchSelf,
  )

  // 3) Layer 1 Mode C (`ephem_l2` -> `dropped_l2`) + Layer 2 Mode C (births `s_l2_new` in `g_l2_new` at version 1)
  let tr_cascade_drop_l2 = auth_src.export_transition(
    "tr_i70_cascade_drop_l2",
    from_states=Some(["ephem_l2"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_src, src_st, "dropped_l2"),
    ]),
  )
  let rule_drop_l2 = @ontology.bind_transition_on_enter(
    "rule_i70_drop_l2",
    ent_src,
    cause_state="ephem_l2",
    tr_cascade_drop_l2,
    match_spec=match_cause_self,
  )
  let b_spawn_l2 = auth_src.export_birth(
    "b_i70_spawn_l2",
    body=@ontology.patch_stmt([
      @ontology.birth_set(
        auth_src,
        src_grp,
        @ontology.Expr::LitString("g_l2_new"),
      ),
      @ontology.birth_set(auth_src, src_amt, @ontology.Expr::LitInt(10L)),
      @ontology.birth_state(auth_src, src_st, "active"),
    ]),
  )
  let rule_spawn_l2 = @ontology.bind_birth_on_enter(
    "rule_i70_spawn_l2",
    ent_src,
    cause_state="dropped_l2",
    b_spawn_l2,
    id_expr=@ontology.Expr::LitString("s_l2_new"),
  )

  let match_sid = @ontology.MatchSpec::MatchByColEq(
    target_col="id",
    scalar=@ontology.ScalarRef::ParamScalar("sid"),
    extra_filter=None,
  )
  let match_hi = @ontology.MatchSpec::MatchByColEq(
    target_col="id",
    scalar=@ontology.ScalarRef::ParamScalar("hi_sid"),
    extra_filter=None,
  )
  let match_lo = @ontology.MatchSpec::MatchByColEq(
    target_col="id",
    scalar=@ontology.ScalarRef::ParamScalar("lo_sid"),
    extra_filter=None,
  )

  let birth_params = [
    i69_70_param("sid", @ontology.ColumnValueType::Text),
    i69_70_param("grp_k", @ontology.ColumnValueType::Text),
    i69_70_param("amt", @ontology.ColumnValueType::Int64),
  ]
  let mixed_params = [
    i69_70_param("hi_sid", @ontology.ColumnValueType::Text),
    i69_70_param("lo_sid", @ontology.ColumnValueType::Text),
  ]

  let plan = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_i70",
      entities=[spec_src, spec_kp],
      cascade_rules=[rule_drop_c, rule_drop_d, rule_drop_l2, rule_spawn_l2],
      interactions=[
        @ontology.InteractionDecl::new(
          "seed_active_hi",
          params=birth_params,
          actions=[
            @ontology.bind_birth_action(
              "a_seed_active_hi",
              b_active_hi,
              id_expr=@ontology.Expr::Param("sid"),
            ),
          ],
          outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="i70_kp"),
        ),
        @ontology.InteractionDecl::new(
          "seed_active_lo",
          params=birth_params,
          actions=[
            @ontology.bind_birth_action(
              "a_seed_active_lo",
              b_active_lo,
              id_expr=@ontology.Expr::Param("sid"),
            ),
          ],
          outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="i70_kp"),
        ),
        @ontology.InteractionDecl::new(
          "bump_active_hi",
          params=[i69_70_param("sid", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action("a_bump_hi", tr_bump_hi, match_spec=match_sid),
          ],
          outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="i70_kp"),
        ),
        @ontology.InteractionDecl::new(
          "birth_ephem_c",
          params=birth_params,
          actions=[
            @ontology.bind_birth_action(
              "a_birth_ephem_c",
              b_ephem_c,
              id_expr=@ontology.Expr::Param("sid"),
            ),
          ],
          outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="i70_kp"),
        ),
        @ontology.InteractionDecl::new(
          "birth_ephem_d",
          params=birth_params,
          actions=[
            @ontology.bind_birth_action(
              "a_birth_ephem_d",
              b_ephem_d,
              id_expr=@ontology.Expr::Param("sid"),
            ),
          ],
          outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="i70_kp"),
        ),
        @ontology.InteractionDecl::new(
          "mixed_c",
          params=mixed_params,
          actions=[
            @ontology.bind_action(
              "a_mc_hi",
              tr_mark_ephem_c,
              match_spec=match_hi,
            ),
            @ontology.bind_action("a_mc_lo", tr_bump_lo, match_spec=match_lo),
          ],
          outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="i70_kp"),
        ),
        @ontology.InteractionDecl::new(
          "mixed_d",
          params=mixed_params,
          actions=[
            @ontology.bind_action(
              "a_md_hi",
              tr_mark_ephem_d,
              match_spec=match_hi,
            ),
            @ontology.bind_action("a_md_lo", tr_bump_lo_d, match_spec=match_lo),
          ],
          outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="i70_kp"),
        ),
        @ontology.InteractionDecl::new(
          "mixed_l2_c",
          params=mixed_params,
          actions=[
            @ontology.bind_action(
              "a_l2_hi",
              tr_mark_ephem_l2,
              match_spec=match_hi,
            ),
            @ontology.bind_action("a_l2_lo", tr_bump_lo, match_spec=match_lo),
          ],
          outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="i70_kp"),
        ),
      ],
    ),
  ])

  @driver.with_isolated_pg_db("i70_kp_del_ver", async fn(pg_raw) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let eng = @engine.Engine::open(pg, plan)

    // --- A. Mode C Layer 0 birth + Mode C Layer 1 DeleteZero -> UpdatedVersion == 0L ---
    eng.reset_executed_op_tags()
    let res_ec = eng.dispatch(
      "birth_ephem_c",
      input=@engine.DispatchInput::new(
        params=Map([
          ("sid", @driver.SqlValue::Text("s_ec")),
          ("grp_k", @driver.SqlValue::Text("g_ec")),
          ("amt", @driver.SqlValue::Int(10L)),
        ]),
        now_ms=1000L,
      ),
    )
    let tags_ec = eng.executed_op_tags()
    assert_true(
      i69_70_has_tag(tags_ec, @sql_compiler.PlanOpTag::SetBirthWithChangeTag),
    )
    assert_true(
      i69_70_has_tag(tags_ec, @sql_compiler.PlanOpTag::SetUpdateWithChangeTag),
    )
    assert_true(
      i69_70_has_tag(
        tags_ec,
        @sql_compiler.PlanOpTag::IvmKeyedProjectionDeleteZeroTag,
      ),
    )
    assert_false(
      i69_70_has_tag(
        tags_ec,
        @sql_compiler.PlanOpTag::FoldWriteBackWithChangeTag,
      ),
    )
    assert_eq(
      res_ec.outcome,
      @engine.DispatchOutcome::UpdatedVersion(entity="i70_kp", version=0L),
    )
    let ec_cnt = pg.query(
      "SELECT COUNT(*) FROM \"i70_kp\" WHERE \"grp_k\" = 'g_ec'",
      [],
    )
    assert_eq(ec_cnt[0].get_at(0), Some(@driver.SqlValue::Int(0L)))

    // --- B. Mode D Layer 0 birth + Mode D Layer 1 DeleteZero -> UpdatedVersion == 0L ---
    eng.reset_executed_op_tags()
    let res_ed = eng.dispatch(
      "birth_ephem_d",
      input=@engine.DispatchInput::new(
        params=Map([
          ("sid", @driver.SqlValue::Text("s_ed")),
          ("grp_k", @driver.SqlValue::Text("g_ed")),
          ("amt", @driver.SqlValue::Int(10L)),
        ]),
        now_ms=1100L,
      ),
    )
    let tags_ed = eng.executed_op_tags()
    assert_true(
      i69_70_has_tag(
        tags_ed,
        @sql_compiler.PlanOpTag::FoldWriteBackWithChangeTag,
      ),
    )
    assert_true(
      i69_70_has_tag(
        tags_ed,
        @sql_compiler.PlanOpTag::IvmKeyedProjectionMergeTag,
      ),
    )
    assert_true(
      i69_70_has_tag(
        tags_ed,
        @sql_compiler.PlanOpTag::IvmKeyedProjectionDeleteZeroTag,
      ),
    )
    assert_eq(
      res_ed.outcome,
      @engine.DispatchOutcome::UpdatedVersion(entity="i70_kp", version=0L),
    )
    let ed_cnt = pg.query(
      "SELECT COUNT(*) FROM \"i70_kp\" WHERE \"grp_k\" = 'g_ed'",
      [],
    )
    assert_eq(ed_cnt[0].get_at(0), Some(@driver.SqlValue::Int(0L)))

    // --- C. Mixed surviving row in Mode C: g_mc_hi (ver 6) deleted, g_mc_lo (ver 2) survives -> 2L ---
    let _ = eng.dispatch(
      "seed_active_hi",
      input=@engine.DispatchInput::new(
        params=Map([
          ("sid", @driver.SqlValue::Text("s_mc_hi")),
          ("grp_k", @driver.SqlValue::Text("g_mc_hi")),
          ("amt", @driver.SqlValue::Int(10L)),
        ]),
        now_ms=2000L,
      ),
    )
    for step = 0; step < 4; step = step + 1 {
      let _ = eng.dispatch(
        "bump_active_hi",
        input=@engine.DispatchInput::new(
          params=Map([("sid", @driver.SqlValue::Text("s_mc_hi"))]),
          now_ms=2010L + step.to_int64(),
        ),
      )
    }
    let _ = eng.dispatch(
      "seed_active_lo",
      input=@engine.DispatchInput::new(
        params=Map([
          ("sid", @driver.SqlValue::Text("s_mc_lo")),
          ("grp_k", @driver.SqlValue::Text("g_mc_lo")),
          ("amt", @driver.SqlValue::Int(10L)),
        ]),
        now_ms=2050L,
      ),
    )
    eng.reset_executed_op_tags()
    let res_mc = eng.dispatch(
      "mixed_c",
      input=@engine.DispatchInput::new(
        params=Map([
          ("hi_sid", @driver.SqlValue::Text("s_mc_hi")),
          ("lo_sid", @driver.SqlValue::Text("s_mc_lo")),
        ]),
        now_ms=2100L,
      ),
    )
    let tags_mc = eng.executed_op_tags()
    assert_true(
      i69_70_has_tag(tags_mc, @sql_compiler.PlanOpTag::SetUpdateWithChangeTag),
    )
    assert_true(
      i69_70_has_tag(
        tags_mc,
        @sql_compiler.PlanOpTag::IvmKeyedProjectionDeleteZeroTag,
      ),
    )
    assert_false(
      i69_70_has_tag(
        tags_mc,
        @sql_compiler.PlanOpTag::FoldWriteBackWithChangeTag,
      ),
    )
    assert_eq(
      res_mc.outcome,
      @engine.DispatchOutcome::UpdatedVersion(entity="i70_kp", version=2L),
    )
    let mc_check = pg.query(
      "SELECT \"grp_k\", \"_version\" FROM \"i70_kp\" WHERE \"grp_k\" IN ('g_mc_hi', 'g_mc_lo') ORDER BY \"grp_k\" ASC",
      [],
    )
    assert_eq(mc_check.length(), 1)
    assert_eq(mc_check[0].get_at(0), Some(@driver.SqlValue::Text("g_mc_lo")))
    assert_eq(mc_check[0].get_at(1), Some(@driver.SqlValue::Int(2L)))

    // --- D. Mixed surviving row in Mode D: g_md_hi (ver 6) deleted, g_md_lo (ver 2) survives -> 2L ---
    let _ = eng.dispatch(
      "seed_active_hi",
      input=@engine.DispatchInput::new(
        params=Map([
          ("sid", @driver.SqlValue::Text("s_md_hi")),
          ("grp_k", @driver.SqlValue::Text("g_md_hi")),
          ("amt", @driver.SqlValue::Int(10L)),
        ]),
        now_ms=3000L,
      ),
    )
    for step = 0; step < 4; step = step + 1 {
      let _ = eng.dispatch(
        "bump_active_hi",
        input=@engine.DispatchInput::new(
          params=Map([("sid", @driver.SqlValue::Text("s_md_hi"))]),
          now_ms=3010L + step.to_int64(),
        ),
      )
    }
    let _ = eng.dispatch(
      "seed_active_lo",
      input=@engine.DispatchInput::new(
        params=Map([
          ("sid", @driver.SqlValue::Text("s_md_lo")),
          ("grp_k", @driver.SqlValue::Text("g_md_lo")),
          ("amt", @driver.SqlValue::Int(10L)),
        ]),
        now_ms=3050L,
      ),
    )
    eng.reset_executed_op_tags()
    let res_md = eng.dispatch(
      "mixed_d",
      input=@engine.DispatchInput::new(
        params=Map([
          ("hi_sid", @driver.SqlValue::Text("s_md_hi")),
          ("lo_sid", @driver.SqlValue::Text("s_md_lo")),
        ]),
        now_ms=3100L,
      ),
    )
    let tags_md = eng.executed_op_tags()
    assert_true(
      i69_70_has_tag(
        tags_md,
        @sql_compiler.PlanOpTag::FoldWriteBackWithChangeTag,
      ),
    )
    assert_true(
      i69_70_has_tag(
        tags_md,
        @sql_compiler.PlanOpTag::IvmKeyedProjectionMergeTag,
      ),
    )
    assert_true(
      i69_70_has_tag(
        tags_md,
        @sql_compiler.PlanOpTag::IvmKeyedProjectionDeleteZeroTag,
      ),
    )
    assert_eq(
      res_md.outcome,
      @engine.DispatchOutcome::UpdatedVersion(entity="i70_kp", version=2L),
    )
    let md_check = pg.query(
      "SELECT \"grp_k\", \"_version\" FROM \"i70_kp\" WHERE \"grp_k\" IN ('g_md_hi', 'g_md_lo') ORDER BY \"grp_k\" ASC",
      [],
    )
    assert_eq(md_check.length(), 1)
    assert_eq(md_check[0].get_at(0), Some(@driver.SqlValue::Text("g_md_lo")))
    assert_eq(md_check[0].get_at(1), Some(@driver.SqlValue::Int(2L)))

    // --- E. Mixed surviving row + Layer 2 birth of lower-version KP row (ver 1 < surviving ver 2) ---
    let _ = eng.dispatch(
      "seed_active_hi",
      input=@engine.DispatchInput::new(
        params=Map([
          ("sid", @driver.SqlValue::Text("s_l2_hi")),
          ("grp_k", @driver.SqlValue::Text("g_l2_hi")),
          ("amt", @driver.SqlValue::Int(10L)),
        ]),
        now_ms=4000L,
      ),
    )
    for step = 0; step < 4; step = step + 1 {
      let _ = eng.dispatch(
        "bump_active_hi",
        input=@engine.DispatchInput::new(
          params=Map([("sid", @driver.SqlValue::Text("s_l2_hi"))]),
          now_ms=4010L + step.to_int64(),
        ),
      )
    }
    let _ = eng.dispatch(
      "seed_active_lo",
      input=@engine.DispatchInput::new(
        params=Map([
          ("sid", @driver.SqlValue::Text("s_l2_lo")),
          ("grp_k", @driver.SqlValue::Text("g_l2_lo")),
          ("amt", @driver.SqlValue::Int(10L)),
        ]),
        now_ms=4050L,
      ),
    )
    let res_l2 = eng.dispatch(
      "mixed_l2_c",
      input=@engine.DispatchInput::new(
        params=Map([
          ("hi_sid", @driver.SqlValue::Text("s_l2_hi")),
          ("lo_sid", @driver.SqlValue::Text("s_l2_lo")),
        ]),
        now_ms=4100L,
      ),
    )
    assert_eq(
      res_l2.outcome,
      @engine.DispatchOutcome::UpdatedVersion(entity="i70_kp", version=2L),
    )
    let l2_check = pg.query(
      "SELECT \"grp_k\", \"_version\" FROM \"i70_kp\" WHERE \"grp_k\" IN ('g_l2_hi', 'g_l2_lo', 'g_l2_new') ORDER BY \"grp_k\" ASC",
      [],
    )
    assert_eq(l2_check.length(), 2)
    assert_eq(l2_check[0].get_at(0), Some(@driver.SqlValue::Text("g_l2_lo")))
    assert_eq(l2_check[0].get_at(1), Some(@driver.SqlValue::Int(2L)))
    assert_eq(l2_check[1].get_at(0), Some(@driver.SqlValue::Text("g_l2_new")))
    assert_eq(l2_check[1].get_at(1), Some(@driver.SqlValue::Int(1L)))
  })
}
