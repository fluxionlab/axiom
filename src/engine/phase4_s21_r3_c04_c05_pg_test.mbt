///|
/// Phase 4 M-02 / S2.1 PostgreSQL 18.7 end-to-end dual-target (`native` + `js`) regression tests
/// for `R3-C-04` and `R3-C-05`:
/// - `R3-C-04`: `KeyedProjection` host first birth (`OLD."id" IS NULL`) in BOTH Mode C and Mode D
///   writes `created_ids_by_ent` (pruned if deleted by `IvmKeyedProjectionDeleteZero` in same tx),
///   firing `OutboxDecl` (`trigger_on_born` & `trigger_pred` rising edge), `ExternalProcessDecl`
///   (`trigger_on_born` & `trigger_pred` rising edge), `TimerDecl`, and `OutcomeSpec::CreatedIds`,
///   while NOT re-firing on subsequent updates to existing KP rows.
/// - `R3-C-05`: Multi-path same-table merged atomic `SubjectEraseTable` `UPDATE` destroys original
///   `NeqCols` `Bool` bits on self-trade rows (both `(true, false)` and `(false, true)` -> `(false, true)`),
///   zero `23514`, single `_version + 1`, preserves counterparty columns & blobs on non-self-trade rows,
///   selectively collects `erased_blob_refs` ONLY for matched paths, and achieves `0 Seq Scan` on 5k rows.

///|
priv enum P4C04Src {
  Witness
}

///|
priv enum P4C04KpHost {
  Witness
}

///|
priv enum P4C05PgUser {
  Witness
}

///|
priv enum P4C05PgDeal {
  Witness
}

///|
fn p4s21_pg_param(
  name : String,
  value_type : @ontology.ColumnValueType,
) -> @ontology.ParamDecl {
  { name, value_type, required: true, }
}

///|
async fn p4s21_query(
  pg : &@driver.DatabaseDriver,
  sql : String,
  params : Array[@driver.SqlValue],
) -> Array[@driver.SqlRow] raise @driver.DriverError {
  pg.query(sql, params)
}

///|
async fn p4s21_exec(
  pg : &@driver.DatabaseDriver,
  sql : String,
  params : Array[@driver.SqlValue],
) -> Unit raise @driver.DriverError {
  let _ = pg.execute(sql, params)
}

///|
async test "phase4_r3_c04_pg: KeyedProjection first birth in Mode C & Mode D fires Outbox/EP/Timer/CreatedIds and prunes DeleteZero" {
  let (auth_src, ent_src, (src_grp, src_amt, src_due, src_st)) = @ontology.define_entity(
    P4C04Src::Witness,
    "p4c04_src",
    fn(m) {
      let grp = m.fact_string("grp_k")
      let amt = m.registered_int("amt")
      let due = m.registered_timestamp("due_at_ms")
      let st = m.state_col("state", states=["active", "dropped"], initial_states=[
        "active", "dropped",
      ])
      (grp, amt, due, st)
    },
  )
  let (auth_kp, ent_kp, (kp_grp, kp_cnt, kp_sum, kp_proj_ts, _kp_due, kp_fired)) = @ontology.define_entity(
    P4C04KpHost::Witness,
    "p4c04_kp",
    fn(m) {
      let grp = m.fact_string("grp_k")
      let cnt = m.derived_int("cnt")
      let sum = m.derived_int("tot_amt")
      let pts = m.derived_timestamp("proj_ts", nullable=true)
      let due = m.registered_timestamp("due_at_ms", nullable=true)
      let fired = m.registered_bool("tm_fired", nullable=true)
      (grp, cnt, sum, pts, due, fired)
    },
  )

  let spec_src = auth_src.build_spec()
  let spec_kp = auth_kp.build_spec(derived=[
    auth_kp.define_derived(
      kp_cnt,
      @ontology.DerivedDef::keyed_projection(
        source_entity="p4c04_src",
        key_cols=["grp_k"],
        value_expr=@ontology.Expr::LitInt(1L),
        reducer=Some(@ontology.ProjectionReducer::Count),
        filter=Some(
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Eq,
            @ontology.Expr::TargetCol(entity="p4c04_src", col="state"),
            @ontology.Expr::LitString("active"),
          ),
        ),
      ),
    ),
    auth_kp.define_derived(
      kp_sum,
      @ontology.DerivedDef::keyed_projection(
        source_entity="p4c04_src",
        key_cols=["grp_k"],
        value_expr=@ontology.Expr::TargetCol(entity="p4c04_src", col="amt"),
        reducer=Some(
          @ontology.ProjectionReducer::Sum(
            @ontology.Expr::TargetCol(entity="p4c04_src", col="amt"),
          ),
        ),
        filter=Some(
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Eq,
            @ontology.Expr::TargetCol(entity="p4c04_src", col="state"),
            @ontology.Expr::LitString("active"),
          ),
        ),
      ),
    ),
    auth_kp.define_derived(
      kp_proj_ts,
      @ontology.DerivedDef::keyed_projection(
        source_entity="p4c04_src",
        key_cols=["grp_k"],
        value_expr=@ontology.Expr::LitInt(5000L),
        filter=Some(
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Eq,
            @ontology.Expr::TargetCol(entity="p4c04_src", col="state"),
            @ontology.Expr::LitString("active"),
          ),
        ),
      ),
    ),
  ])

  // Mode C birth: single pure MatchBorn on p4c04_src
  let b_mode_c = auth_src.export_birth(
    "b_mode_c",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_src, src_grp, @ontology.Expr::Param("grp_k")),
      @ontology.birth_set(auth_src, src_amt, @ontology.Expr::Param("amt")),
      @ontology.birth_set(auth_src, src_due, @ontology.Expr::Param("due_at_ms")),
      @ontology.birth_state(auth_src, src_st, "active"),
    ]),
  )
  let act_mode_c_birth = @ontology.bind_birth_action(
    "act_mode_c_birth",
    b_mode_c,
    id_expr=@ontology.Expr::Param("sid"),
  )

  // Mode D birth: MatchKeyOrBorn routes through Mode D `execute_kp_layer_merge_in_tx`
  let b_mode_d = auth_src.export_birth(
    "b_mode_d",
    is_key_or_born=true,
    body=@ontology.TransitionStmt::KeyOrBornBranch(
      on_born=@ontology.patch_stmt([
        @ontology.birth_set(auth_src, src_grp, @ontology.Expr::Param("grp_k")),
        @ontology.birth_set(auth_src, src_amt, @ontology.Expr::Param("amt")),
        @ontology.birth_set(
          auth_src,
          src_due,
          @ontology.Expr::Param("due_at_ms"),
        ),
        @ontology.birth_state(auth_src, src_st, "active"),
      ]),
      on_existing=@ontology.patch_stmt([
        @ontology.patch_add(auth_src, src_amt, @ontology.Expr::Param("amt")),
      ]),
    ),
  )
  let act_mode_d_birth = @ontology.bind_birth_action(
    "act_mode_d_birth",
    b_mode_d,
    id_expr=@ontology.Expr::Param("sid"),
  )

  // Mode C birth into `dropped` (filtered out of KP) + Mode C `SetUpdateWithChange` activating it
  // so KP host row is born for the FIRST time via `SetUpdateWithChange` (`_kp_born:<host>`)!
  let b_dropped = auth_src.export_birth(
    "b_dropped",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_src, src_grp, @ontology.Expr::Param("grp_k")),
      @ontology.birth_set(auth_src, src_amt, @ontology.Expr::Param("amt")),
      @ontology.birth_set(auth_src, src_due, @ontology.Expr::Param("due_at_ms")),
      @ontology.birth_state(auth_src, src_st, "dropped"),
    ]),
  )
  let act_birth_dropped = @ontology.bind_birth_action(
    "act_birth_dropped",
    b_dropped,
    id_expr=@ontology.Expr::Param("sid"),
  )
  let tr_activate = auth_src.export_transition(
    "tr_activate",
    from_states=Some(["dropped"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_src, src_st, "active"),
    ]),
  )
  let act_activate = @ontology.bind_action(
    "act_activate",
    tr_activate,
    match_spec=@ontology.MatchSpec::MatchByColEq(
      target_col="id",
      scalar=@ontology.ScalarRef::ParamScalar("sid"),
      extra_filter=None,
    ),
  )

  // Same-tx birth + immediate drop in Layer 1 -> KP row born in Layer 0, deleted by DeleteZero in Layer 1!
  let tr_drop_temp = auth_src.export_transition(
    "tr_drop_temp",
    from_states=Some(["active"]),
    body=@ontology.TransitionStmt::Branch(
      cond=@ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.Expr::TargetCol(entity="p4c04_src", col="amt"),
        @ontology.Expr::LitInt(999L),
      ),
      then_branch=@ontology.patch_stmt([
        @ontology.patch_state(auth_src, src_st, "dropped"),
      ]),
      else_branch=@ontology.TransitionStmt::Skip,
    ),
  )
  let rule_drop_temp = @ontology.bind_transition_on_born(
    "rule_drop_temp",
    ent_src,
    tr_drop_temp,
    match_spec=@ontology.MatchSpec::MatchSelf,
  )

  let tr_kp_timer_fire = auth_kp.export_transition(
    "tr_kp_timer_fire",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_kp, kp_fired, @ontology.Expr::LitBool(true)),
    ]),
  )

  let ob_born = @ontology.OutboxDecl::new(
    name="ob_kp_born",
    topic="kp.born",
    source_entity="p4c04_kp",
    trigger_on_born=true,
    payload_cols=[
      @ontology.project_field(kp_grp),
      @ontology.project_field(kp_cnt),
      @ontology.project_field(kp_sum),
    ],
  )
  let ob_pred = @ontology.OutboxDecl::new(
    name="ob_kp_pred",
    topic="kp.pred_rising",
    source_entity="p4c04_kp",
    trigger_on_born=false,
    trigger_state=None,
    trigger_pred=Some(
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Gte,
        @ontology.Expr::TargetCol(entity="p4c04_kp", col="tot_amt"),
        @ontology.Expr::LitInt(10L),
      ),
    ),
    trigger_on_enter_only=true,
    payload_cols=[
      @ontology.project_field(kp_grp),
      @ontology.project_field(kp_sum),
    ],
  )
  let ep_born = @ontology.ExternalProcessDecl::new(
    name="ep_kp_born",
    host_entity="p4c04_kp",
    trigger_on_born=true,
    input_cols=[@ontology.project_field(kp_grp)],
  )
  let ep_pred = @ontology.ExternalProcessDecl::new(
    name="ep_kp_pred",
    host_entity="p4c04_kp",
    trigger_on_born=false,
    trigger_state=None,
    trigger_pred=Some(
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Gte,
        @ontology.Expr::TargetCol(entity="p4c04_kp", col="tot_amt"),
        @ontology.Expr::LitInt(10L),
      ),
    ),
    trigger_on_enter_only=true,
    input_cols=[@ontology.project_field(kp_sum)],
  )
  let tm_kp = @ontology.TimerDecl::on_transition(
    name="tm_kp_due",
    host=ent_kp,
    due_at_col="due_at_ms",
    transition=tr_kp_timer_fire,
    active_states=[],
    schedule=@ontology.TimerSchedule::DelayFromSource(
      source_ts_col="proj_ts",
      delay_ms=1000L,
    ),
  )

  let params = [
    p4s21_pg_param("sid", @ontology.ColumnValueType::Text),
    p4s21_pg_param("grp_k", @ontology.ColumnValueType::Text),
    p4s21_pg_param("amt", @ontology.ColumnValueType::Int64),
    p4s21_pg_param("due_at_ms", @ontology.ColumnValueType::TimestampMs),
  ]

  let plan = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_p4c04",
      entities=[spec_src, spec_kp],
      cascade_rules=[rule_drop_temp],
      interactions=[
        @ontology.InteractionDecl::new(
          "mode_c_birth",
          params~,
          actions=[act_mode_c_birth],
          outcome=@ontology.OutcomeSpec::CreatedIds(entity="p4c04_kp"),
        ),
        @ontology.InteractionDecl::new(
          "mode_d_birth",
          params~,
          actions=[act_mode_d_birth],
          outcome=@ontology.OutcomeSpec::CreatedIds(entity="p4c04_kp"),
        ),
        @ontology.InteractionDecl::new(
          "birth_dropped",
          params~,
          actions=[act_birth_dropped],
          outcome=@ontology.OutcomeSpec::CreatedIds(entity="p4c04_kp"),
        ),
        @ontology.InteractionDecl::new(
          "mode_c_activate",
          params=[p4s21_pg_param("sid", @ontology.ColumnValueType::Text)],
          actions=[act_activate],
          outcome=@ontology.OutcomeSpec::CreatedIds(entity="p4c04_kp"),
        ),
      ],
      outboxes=[ob_born, ob_pred],
      external_processes=[ep_born, ep_pred],
      timers=[tm_kp],
    ),
  ])

  @driver.with_isolated_pg_db("p4_r3_c04_kp_birth", async fn(pg) {
    let eng = @engine.Engine::open(pg, plan)

    // --- 1. Mode C: first birth of KP group "g_mc" with amt=15 (>= 10) ---
    let res_mc1 = eng.dispatch(
      "mode_c_birth",
      input=@engine.DispatchInput::new(
        params=Map([
          ("sid", @driver.SqlValue::Text("s_mc1")),
          ("grp_k", @driver.SqlValue::Text("g_mc")),
          ("amt", @driver.SqlValue::Int(15L)),
          ("due_at_ms", @driver.SqlValue::Int(5000L)),
        ]),
        now_ms=1000L,
      ),
    )
    let kp_mc_id = match res_mc1.outcome {
      @engine.DispatchOutcome::CreatedIds(entity="p4c04_kp", ids~) => {
        assert_eq(ids.length(), 1)
        ids[0]
      }
      _ => fail("Mode C expected CreatedIds(p4c04_kp, [id])")
    }
    let ob_mc1 = p4s21_query(
      pg,
      "SELECT \"topic\" FROM \"_Outbox_\" WHERE \"source_row_id\" = $1::text ORDER BY \"topic\" ASC",
      [@driver.SqlValue::Text(kp_mc_id)],
    )
    assert_eq(ob_mc1.length(), 2)
    assert_eq(ob_mc1[0].get_at(0), Some(@driver.SqlValue::Text("kp.born")))
    assert_eq(
      ob_mc1[1].get_at(0),
      Some(@driver.SqlValue::Text("kp.pred_rising")),
    )
    let ep_mc1 = p4s21_query(
      pg,
      "SELECT \"process_name\" FROM \"_ExternalProcessAttempt_\" WHERE \"host_id\" = $1::text ORDER BY \"process_name\" ASC",
      [@driver.SqlValue::Text(kp_mc_id)],
    )
    assert_eq(ep_mc1.length(), 2)
    assert_eq(ep_mc1[0].get_at(0), Some(@driver.SqlValue::Text("ep_kp_born")))
    assert_eq(ep_mc1[1].get_at(0), Some(@driver.SqlValue::Text("ep_kp_pred")))
    let tm_mc1 = p4s21_query(
      pg,
      "SELECT \"_timer_gen_tm_kp_due\", \"due_at_ms\" FROM \"p4c04_kp\" WHERE \"id\" = $1::text",
      [@driver.SqlValue::Text(kp_mc_id)],
    )
    assert_eq(tm_mc1.length(), 1)
    assert_eq(tm_mc1[0].get_at(0), Some(@driver.SqlValue::Int(1L)))
    assert_eq(tm_mc1[0].get_at(1), Some(@driver.SqlValue::Int(6000L)))

    // --- 2. Mode C: second source row in EXISTING KP group "g_mc" (tot_amt 15 -> 25, true -> true) ---
    // MUST NOT report CreatedIds, MUST NOT re-fire ob_born / ob_pred / ep_born / ep_pred!
    let res_mc2 = eng.dispatch(
      "mode_c_birth",
      input=@engine.DispatchInput::new(
        params=Map([
          ("sid", @driver.SqlValue::Text("s_mc2")),
          ("grp_k", @driver.SqlValue::Text("g_mc")),
          ("amt", @driver.SqlValue::Int(10L)),
          ("due_at_ms", @driver.SqlValue::Int(5000L)),
        ]),
        now_ms=1100L,
      ),
    )
    match res_mc2.outcome {
      @engine.DispatchOutcome::CreatedIds(entity="p4c04_kp", ids~) =>
        assert_eq(ids.length(), 0)
      _ => fail("Mode C update expected CreatedIds(p4c04_kp, [])")
    }
    let ob_mc2 = p4s21_query(
      pg,
      "SELECT COUNT(*) FROM \"_Outbox_\" WHERE \"source_row_id\" = $1::text",
      [@driver.SqlValue::Text(kp_mc_id)],
    )
    assert_eq(ob_mc2[0].get_at(0), Some(@driver.SqlValue::Int(2L)))
    let ep_mc2 = p4s21_query(
      pg,
      "SELECT COUNT(*) FROM \"_ExternalProcessAttempt_\" WHERE \"host_id\" = $1::text",
      [@driver.SqlValue::Text(kp_mc_id)],
    )
    assert_eq(ep_mc2[0].get_at(0), Some(@driver.SqlValue::Int(2L)))

    // --- 3. Mode D: first birth of KP group "g_md" with amt=20 (>= 10) ---
    let res_md1 = eng.dispatch(
      "mode_d_birth",
      input=@engine.DispatchInput::new(
        params=Map([
          ("sid", @driver.SqlValue::Text("s_md1")),
          ("grp_k", @driver.SqlValue::Text("g_md")),
          ("amt", @driver.SqlValue::Int(20L)),
          ("due_at_ms", @driver.SqlValue::Int(6000L)),
        ]),
        now_ms=1200L,
      ),
    )
    let kp_md_id = match res_md1.outcome {
      @engine.DispatchOutcome::CreatedIds(entity="p4c04_kp", ids~) => {
        assert_eq(ids.length(), 1)
        ids[0]
      }
      _ => fail("Mode D expected CreatedIds(p4c04_kp, [id])")
    }
    let ob_md1 = p4s21_query(
      pg,
      "SELECT \"topic\" FROM \"_Outbox_\" WHERE \"source_row_id\" = $1::text ORDER BY \"topic\" ASC",
      [@driver.SqlValue::Text(kp_md_id)],
    )
    assert_eq(ob_md1.length(), 2)
    assert_eq(ob_md1[0].get_at(0), Some(@driver.SqlValue::Text("kp.born")))
    assert_eq(
      ob_md1[1].get_at(0),
      Some(@driver.SqlValue::Text("kp.pred_rising")),
    )
    let ep_md1 = p4s21_query(
      pg,
      "SELECT \"process_name\" FROM \"_ExternalProcessAttempt_\" WHERE \"host_id\" = $1::text ORDER BY \"process_name\" ASC",
      [@driver.SqlValue::Text(kp_md_id)],
    )
    assert_eq(ep_md1.length(), 2)
    assert_eq(ep_md1[0].get_at(0), Some(@driver.SqlValue::Text("ep_kp_born")))
    assert_eq(ep_md1[1].get_at(0), Some(@driver.SqlValue::Text("ep_kp_pred")))
    let tm_md1 = p4s21_query(
      pg,
      "SELECT \"_timer_gen_tm_kp_due\", \"due_at_ms\" FROM \"p4c04_kp\" WHERE \"id\" = $1::text",
      [@driver.SqlValue::Text(kp_md_id)],
    )
    assert_eq(tm_md1[0].get_at(0), Some(@driver.SqlValue::Int(1L)))
    assert_eq(tm_md1[0].get_at(1), Some(@driver.SqlValue::Int(6000L)))

    // --- 4. Mode D: subsequent update on existing KP group "g_md" (tot_amt 20 -> 30) ---
    let res_md2 = eng.dispatch(
      "mode_d_birth",
      input=@engine.DispatchInput::new(
        params=Map([
          ("sid", @driver.SqlValue::Text("s_md1")),
          ("grp_k", @driver.SqlValue::Text("g_md")),
          ("amt", @driver.SqlValue::Int(10L)),
          ("due_at_ms", @driver.SqlValue::Int(6000L)),
        ]),
        now_ms=1300L,
      ),
    )
    match res_md2.outcome {
      @engine.DispatchOutcome::CreatedIds(entity="p4c04_kp", ids~) =>
        assert_eq(ids.length(), 0)
      _ => fail("Mode D update expected CreatedIds(p4c04_kp, [])")
    }
    let ob_md2 = p4s21_query(
      pg,
      "SELECT COUNT(*) FROM \"_Outbox_\" WHERE \"source_row_id\" = $1::text",
      [@driver.SqlValue::Text(kp_md_id)],
    )
    assert_eq(ob_md2[0].get_at(0), Some(@driver.SqlValue::Int(2L)))

    // --- 5. Same-tx KP birth (Layer 0) + DeleteZero (Layer 1) -> pruned from CreatedIds & 0 Outbox/EP ---
    let res_ephem_c = eng.dispatch(
      "mode_c_birth",
      input=@engine.DispatchInput::new(
        params=Map([
          ("sid", @driver.SqlValue::Text("s_ephem_c")),
          ("grp_k", @driver.SqlValue::Text("g_ephem_c")),
          ("amt", @driver.SqlValue::Int(999L)),
          ("due_at_ms", @driver.SqlValue::Int(7000L)),
        ]),
        now_ms=1400L,
      ),
    )
    match res_ephem_c.outcome {
      @engine.DispatchOutcome::CreatedIds(entity="p4c04_kp", ids~) =>
        assert_eq(ids.length(), 0)
      _ => fail("Mode C ephemeral KP birth+DeleteZero expected CreatedIds=[]")
    }
    let res_ephem_d = eng.dispatch(
      "mode_d_birth",
      input=@engine.DispatchInput::new(
        params=Map([
          ("sid", @driver.SqlValue::Text("s_ephem_d")),
          ("grp_k", @driver.SqlValue::Text("g_ephem_d")),
          ("amt", @driver.SqlValue::Int(999L)),
          ("due_at_ms", @driver.SqlValue::Int(7000L)),
        ]),
        now_ms=1450L,
      ),
    )
    match res_ephem_d.outcome {
      @engine.DispatchOutcome::CreatedIds(entity="p4c04_kp", ids~) =>
        assert_eq(ids.length(), 0)
      _ => fail("Mode D ephemeral KP birth+DeleteZero expected CreatedIds=[]")
    }
    let kp_ephem_rows = p4s21_query(
      pg,
      "SELECT COUNT(*) FROM \"p4c04_kp\" WHERE \"grp_k\" IN ('g_ephem_c', 'g_ephem_d')",
      [],
    )
    assert_eq(kp_ephem_rows[0].get_at(0), Some(@driver.SqlValue::Int(0L)))
    let ob_total = p4s21_query(pg, "SELECT COUNT(*) FROM \"_Outbox_\"", [])
    assert_eq(ob_total[0].get_at(0), Some(@driver.SqlValue::Int(4L)))
    let ep_total = p4s21_query(
      pg,
      "SELECT COUNT(*) FROM \"_ExternalProcessAttempt_\"",
      [],
    )
    assert_eq(ep_total[0].get_at(0), Some(@driver.SqlValue::Int(4L)))

    // --- 6. Mode C `SetUpdateWithChange`: source born as `dropped` (0 KP rows), then updated to `active` -> KP born via UPDATE! ---
    let res_drop = eng.dispatch(
      "birth_dropped",
      input=@engine.DispatchInput::new(
        params=Map([
          ("sid", @driver.SqlValue::Text("s_upd_born")),
          ("grp_k", @driver.SqlValue::Text("g_upd_born")),
          ("amt", @driver.SqlValue::Int(25L)),
          ("due_at_ms", @driver.SqlValue::Int(5000L)),
        ]),
        now_ms=1500L,
      ),
    )
    match res_drop.outcome {
      @engine.DispatchOutcome::CreatedIds(entity="p4c04_kp", ids~) =>
        assert_eq(ids.length(), 0)
      _ => fail("birth_dropped expected CreatedIds=[]")
    }
    let res_act = eng.dispatch(
      "mode_c_activate",
      input=@engine.DispatchInput::new(
        params=Map([("sid", @driver.SqlValue::Text("s_upd_born"))]),
        now_ms=1600L,
      ),
    )
    let kp_upd_id = match res_act.outcome {
      @engine.DispatchOutcome::CreatedIds(entity="p4c04_kp", ids~) => {
        assert_eq(ids.length(), 1)
        ids[0]
      }
      _ => fail("Mode C SetUpdateWithChange KP birth expected CreatedIds([id])")
    }
    let ob_upd = p4s21_query(
      pg,
      "SELECT \"topic\" FROM \"_Outbox_\" WHERE \"source_row_id\" = $1::text ORDER BY \"topic\" ASC",
      [@driver.SqlValue::Text(kp_upd_id)],
    )
    assert_eq(ob_upd.length(), 2)
    assert_eq(ob_upd[0].get_at(0), Some(@driver.SqlValue::Text("kp.born")))
    assert_eq(
      ob_upd[1].get_at(0),
      Some(@driver.SqlValue::Text("kp.pred_rising")),
    )
    let ep_upd = p4s21_query(
      pg,
      "SELECT \"process_name\" FROM \"_ExternalProcessAttempt_\" WHERE \"host_id\" = $1::text ORDER BY \"process_name\" ASC",
      [@driver.SqlValue::Text(kp_upd_id)],
    )
    assert_eq(ep_upd.length(), 2)
  })
}

///|
async test "phase4_r3_c05_pg: merged atomic multi-path erasure destroys self-trade NeqCols Bool bits, isolates counterparty columns/blobs, and has 0 Seq Scan on 5k rows" {
  let (auth_u, ent_u, (u_em, _u_st)) = @ontology.define_entity(
    P4C05PgUser::Witness,
    "p4c05_pg_user",
    fn(m) {
      let em = m.registered_personal_string(
        "email",
        subject_entity="p4c05_pg_user",
        subject_path=["id"],
      )
      let st = m.state_col("state", states=["active"], initial_states=["active"])
      (em, st)
    },
  )
  let (auth_d, _ent_d, (d_b, d_s, d_bf, d_sf, d_bn, d_sn, d_bb, d_sb)) = @ontology.define_entity(
    P4C05PgDeal::Witness,
    "p4c05_pg_deal",
    fn(m) {
      let b = m.fact_ref(ent_u, "buyer_id")
      let s = m.fact_ref(ent_u, "seller_id")
      let bf = m.registered_personal_bool(
        "buyer_flag",
        subject_entity="p4c05_pg_user",
        subject_path=["buyer_id"],
        nullable=false,
      )
      let sf = m.registered_personal_bool(
        "seller_flag",
        subject_entity="p4c05_pg_user",
        subject_path=["seller_id"],
        nullable=false,
      )
      let bn = m.registered_personal_string(
        "buyer_note",
        subject_entity="p4c05_pg_user",
        subject_path=["buyer_id"],
        nullable=false,
      )
      let sn = m.registered_personal_string(
        "seller_note",
        subject_entity="p4c05_pg_user",
        subject_path=["seller_id"],
        nullable=false,
      )
      let bb = m.registered_personal_string(
        "buyer_blob",
        subject_entity="p4c05_pg_user",
        subject_path=["buyer_id"],
        nullable=true,
        is_blob_ref=true,
      )
      let sb = m.registered_personal_string(
        "seller_blob",
        subject_entity="p4c05_pg_user",
        subject_path=["seller_id"],
        nullable=true,
        is_blob_ref=true,
      )
      (b, s, bf, sf, bn, sn, bb, sb)
    },
  )
  let _ = (u_em, d_b, d_s, d_bf, d_sf, d_bn, d_sn, d_bb, d_sb)

  let plan = @plan.compile_modules([
    @ontology.SchemaModule::new("m_p4c05_pg", entities=[
      auth_u.build_spec(),
      auth_d.build_spec(checks=[
        @ontology.CheckConstraint::NeqCols(
          name="chk_p4c05_bs",
          col_a="buyer_flag",
          col_b="seller_flag",
        ),
      ]),
    ]),
  ])

  @driver.with_isolated_pg_db("p4_r3_c05_self_trade", async fn(pg) {
    let eng = @engine.Engine::open(pg, plan)

    p4s21_exec(
      pg,
      "INSERT INTO \"p4c05_pg_user\" (\"id\", \"email\", \"state\") VALUES ('u1', 'CANARY_U1_EMAIL', 'active'), ('u2', 'CANARY_U2_EMAIL', 'active')",
      [],
    )
    // Self-trade (true, false), Self-trade (false, true), Non-self (u1, u2), Non-self (u2, u1)
    p4s21_exec(
      pg,
      "INSERT INTO \"p4c05_pg_deal\" (\"id\", \"buyer_id\", \"seller_id\", \"buyer_flag\", \"seller_flag\", \"buyer_note\", \"seller_note\", \"buyer_blob\", \"seller_blob\") VALUES " +
      "('d_self_tf', 'u1', 'u1', TRUE, FALSE, 'CANARY_U1_BTF', 'CANARY_U1_STF', 's3://u1-self-b1', 's3://u1-self-s1'), " +
      "('d_self_ft', 'u1', 'u1', FALSE, TRUE, 'CANARY_U1_BFT', 'CANARY_U1_SFT', 's3://u1-self-b2', 's3://u1-self-s2'), " +
      "('d_u1_u2', 'u1', 'u2', TRUE, FALSE, 'CANARY_U1_B3', 'CANARY_U2_S3', 's3://u1-b3', 's3://u2-s3-KEEP'), " +
      "('d_u2_u1', 'u2', 'u1', TRUE, FALSE, 'CANARY_U2_B4', 'CANARY_U1_S4', 's3://u2-b4-KEEP', 's3://u1-s4')",
      [],
    )

    let erase_res = eng.erase_subject(
      subject_entity="p4c05_pg_user",
      subject_id="u1",
      now_ms=2000L,
    )
    assert_true(erase_res.subject_found)

    // Verify BOTH self-trade orientations `(true, false)` and `(false, true)` collapse to identical `(false, true)`
    // AND `_version` bumped ONCE (`1 -> 2`)!
    let rows = p4s21_query(
      pg,
      "SELECT \"id\", \"buyer_flag\", \"seller_flag\", \"buyer_note\", \"seller_note\", \"buyer_blob\", \"seller_blob\", \"_version\" FROM \"p4c05_pg_deal\" ORDER BY \"id\" COLLATE \"C\" ASC",
      [],
    )
    assert_eq(rows.length(), 4)
    // d_self_tf: MUST ALSO become (false, true) — original (true, false) bit 100% destroyed!
    assert_eq(rows[1].get_at(0), Some(@driver.SqlValue::Text("d_self_tf")))
    assert_eq(rows[1].get_at(1), Some(@driver.SqlValue::Bool(false)))
    assert_eq(rows[1].get_at(2), Some(@driver.SqlValue::Bool(true)))
    assert_eq(rows[1].get_at(3), Some(@driver.SqlValue::Text("[ERASED]")))
    assert_eq(rows[1].get_at(4), Some(@driver.SqlValue::Text("[ERASED]")))
    assert_eq(rows[1].get_at(5), Some(@driver.SqlValue::Null))
    assert_eq(rows[1].get_at(6), Some(@driver.SqlValue::Null))
    assert_eq(rows[1].get_at(7), Some(@driver.SqlValue::Int(2L)))
    // Merged single atomic UPDATE for `p4c05_pg_deal` -> 2 distinct business tables erased (user + deal)
    assert_eq(erase_res.business_tables_erased, 2)
    // d_self_ft
    assert_eq(rows[0].get_at(0), Some(@driver.SqlValue::Text("d_self_ft")))
    assert_eq(rows[0].get_at(1), Some(@driver.SqlValue::Bool(false)))
    assert_eq(rows[0].get_at(2), Some(@driver.SqlValue::Bool(true)))
    assert_eq(rows[0].get_at(3), Some(@driver.SqlValue::Text("[ERASED]")))
    assert_eq(rows[0].get_at(4), Some(@driver.SqlValue::Text("[ERASED]")))
    assert_eq(rows[0].get_at(5), Some(@driver.SqlValue::Null))
    assert_eq(rows[0].get_at(6), Some(@driver.SqlValue::Null))
    assert_eq(rows[0].get_at(7), Some(@driver.SqlValue::Int(2L)))
    // d_u1_u2: buyer erased (buyer_flag = NOT seller_flag = true), seller (u2) 100% preserved!
    assert_eq(rows[2].get_at(0), Some(@driver.SqlValue::Text("d_u1_u2")))
    assert_eq(rows[2].get_at(1), Some(@driver.SqlValue::Bool(true)))
    assert_eq(rows[2].get_at(2), Some(@driver.SqlValue::Bool(false)))
    assert_eq(rows[2].get_at(3), Some(@driver.SqlValue::Text("[ERASED]")))
    assert_eq(rows[2].get_at(4), Some(@driver.SqlValue::Text("CANARY_U2_S3")))
    assert_eq(rows[2].get_at(5), Some(@driver.SqlValue::Null))
    assert_eq(
      rows[2].get_at(6),
      Some(@driver.SqlValue::Text("s3://u2-s3-KEEP")),
    )
    assert_eq(rows[2].get_at(7), Some(@driver.SqlValue::Int(2L)))
    // d_u2_u1: buyer (u2) 100% preserved, seller erased (seller_flag = NOT buyer_flag = false)!
    assert_eq(rows[3].get_at(0), Some(@driver.SqlValue::Text("d_u2_u1")))
    assert_eq(rows[3].get_at(1), Some(@driver.SqlValue::Bool(true)))
    assert_eq(rows[3].get_at(2), Some(@driver.SqlValue::Bool(false)))
    assert_eq(rows[3].get_at(3), Some(@driver.SqlValue::Text("CANARY_U2_B4")))
    assert_eq(rows[3].get_at(4), Some(@driver.SqlValue::Text("[ERASED]")))
    assert_eq(
      rows[3].get_at(5),
      Some(@driver.SqlValue::Text("s3://u2-b4-KEEP")),
    )
    assert_eq(rows[3].get_at(6), Some(@driver.SqlValue::Null))
    assert_eq(rows[3].get_at(7), Some(@driver.SqlValue::Int(2L)))

    // Verify `erased_blob_refs` contains ALL 6 of `u1`'s blobs and ZERO of `u2`'s blobs!
    let expected_blobs : Array[String] = [
      "s3://u1-b3", "s3://u1-s4", "s3://u1-self-b1", "s3://u1-self-b2", "s3://u1-self-s1",
      "s3://u1-self-s2",
    ]
    assert_eq(erase_res.erased_blob_refs.length(), expected_blobs.length())
    for i = 0; i < expected_blobs.length(); i = i + 1 {
      assert_eq(erase_res.erased_blob_refs[i], expected_blobs[i])
    }

    // Dynamic `pg_catalog` canary check: 0 hits for u1, >0 hits preserved for u2
    let scan_u1 = eng.scan_canary_across_public_schema("CANARY_U1")
    assert_eq(scan_u1.total_hits, 0)
    let scan_u2 = eng.scan_canary_across_public_schema("CANARY_U2")
    assert_true(scan_u2.total_hits >= 3)

    // 5,000-row EXPLAIN (COSTS OFF) under force_generic_plan: 0 Seq Scan across ALL business + internal tables!
    p4s21_exec(
      pg,
      "INSERT INTO \"p4c05_pg_user\" (\"id\", \"email\", \"state\") SELECT 'bg_u_' || lpad(g::text, 5, '0'), 'e_' || g::text, 'active' FROM generate_series(1, 5000) AS g",
      [],
    )
    p4s21_exec(
      pg,
      "INSERT INTO \"p4c05_pg_deal\" (\"id\", \"buyer_id\", \"seller_id\", \"buyer_flag\", \"seller_flag\", \"buyer_note\", \"seller_note\") SELECT 'bg_d_' || lpad(g::text, 5, '0'), 'bg_u_' || lpad(g::text, 5, '0'), 'bg_u_' || lpad(((g % 5000) + 1)::text, 5, '0'), TRUE, FALSE, 'bn', 'sn' FROM generate_series(1, 5000) AS g",
      [],
    )
    p4s21_exec(
      pg,
      "INSERT INTO \"_Change_\" (\"tx_id\", \"layer\", \"entity\", \"row_id\", \"col_name\", \"new_val\", \"subject_id\") SELECT g, 0, 'p4c05_pg_deal', 'bg_d_' || lpad(g::text, 5, '0'), 'buyer_note', 'v', 'bg_u_' || lpad(g::text, 5, '0') FROM generate_series(1, 5000) AS g",
      [],
    )
    p4s21_exec(
      pg,
      "INSERT INTO \"_Idempotency_\" (\"interaction_name\", \"idempotency_key\", \"caller_id\", \"payload_sha256\", \"subject_id\", \"subject_refs\", \"outcome_json\", \"created_at_ms\") SELECT 'd', 'ik_' || lpad(g::text, 5, '0'), 'admin_' || g::text, 'sha', 'bg_u_' || lpad(g::text, 5, '0'), ARRAY['p4c05_pg_user:bg_u_' || lpad(g::text, 5, '0')]::text[], '{}', 0 FROM generate_series(1, 5000) AS g",
      [],
    )
    p4s21_exec(
      pg,
      "INSERT INTO \"_CausalRoot_\" (\"causal_root_key\") SELECT 'p4c05_pg_deal:bg_d_' || lpad(g::text, 5, '0') FROM generate_series(1, 5000) AS g",
      [],
    )
    p4s21_exec(
      pg,
      "INSERT INTO \"_ExternalReceipt_\" (\"port_name\", \"correlation_key\", \"causal_root_key\", \"receipt_seq\", \"received_at_ms\", \"payload_json\", \"subject_entity\", \"subject_id\", \"created_at_ms\", \"updated_at_ms\") SELECT 'p1', 'ck_' || g::text, 'p4c05_pg_deal:bg_d_' || lpad(g::text, 5, '0'), g, 0, '{}', 'p4c05_pg_user', 'bg_u_' || lpad(g::text, 5, '0'), 0, 0 FROM generate_series(1, 5000) AS g",
      [],
    )
    p4s21_exec(pg, "ANALYZE", [])
    let erase_ops = eng.compile_erase_subject_sql("p4c05_pg_user")
    let gtx = @driver.DatabaseDriver::begin_transaction(
      pg,
      @driver.IsolationLevel::ReadCommitted,
    )
    let _ = gtx.execute("SET LOCAL plan_cache_mode = force_generic_plan", [])
    for op in erase_ops {
      let sql = match op {
        @sql_compiler.SqlPlanOp::SubjectTombstoneLock(sql~, ..)
        | @sql_compiler.SqlPlanOp::SubjectEraseTable(sql~, ..) => sql
        _ => ""
      }
      if sql.length() > 0 {
        let ex_rows = gtx.query("EXPLAIN (COSTS OFF) " + sql, [
          @driver.SqlValue::Text("bg_u_00001"),
        ])
        let pbuf = StringBuilder()
        for r in ex_rows {
          match r.get_at(0) {
            Some(@driver.SqlValue::Text(line)) => pbuf.write_string(line + "\n")
            _ => ()
          }
        }
        let plan_text = pbuf.to_string()
        if plan_text.contains("Seq Scan") {
          fail(
            "Seq Scan detected in EXPLAIN!\nSQL: \{sql}\nPLAN:\n\{plan_text}",
          )
        }
      }
    }
    @driver.DatabaseDriver::rollback(pg, gtx)
  })
}

///|
priv enum P4C05NbUser {
  Witness
}

///|
priv enum P4C05NbDeal {
  Witness
}

///|
async test "phase4_r3_c05_pg_def_c4_01: cross-path nullable+non-null NeqCols/Predicate self-trade & 3-path (u1, u1, u2) partial self-trade destroy bits with 0 Seq Scan" {
  let (auth_u, ent_u, (u_em, _u_st)) = @ontology.define_entity(
    P4C05NbUser::Witness,
    "p4c05_nb_user",
    fn(m) {
      let em = m.registered_personal_string(
        "email",
        subject_entity="p4c05_nb_user",
        subject_path=["id"],
      )
      let st = m.state_col("state", states=["active"], initial_states=["active"])
      (em, st)
    },
  )
  let (auth_d, _ent_d, (d_b, d_s, d_a, d_bf, d_sf, d_af)) = @ontology.define_entity(
    P4C05NbDeal::Witness,
    "p4c05_nb_deal",
    fn(m) {
      let b = m.fact_ref(ent_u, "buyer_id")
      let s = m.fact_ref(ent_u, "seller_id")
      let a = m.fact_ref(ent_u, "arbiter_id")
      // Nullable buyer_flag bridges two distinct non-null Bool columns (seller_flag on seller_id, arbiter_flag on arbiter_id)
      let bf = m.registered_personal_bool(
        "buyer_flag",
        subject_entity="p4c05_nb_user",
        subject_path=["buyer_id"],
        nullable=true,
      )
      let sf = m.registered_personal_bool(
        "seller_flag",
        subject_entity="p4c05_nb_user",
        subject_path=["seller_id"],
        nullable=false,
      )
      let af = m.registered_personal_bool(
        "arbiter_flag",
        subject_entity="p4c05_nb_user",
        subject_path=["arbiter_id"],
        nullable=false,
      )
      (b, s, a, bf, sf, af)
    },
  )
  let _ = (u_em, d_b, d_s, d_a, d_bf, d_sf, d_af)

  // Cover BOTH CheckConstraint::NeqCols AND CheckConstraint::Predicate (`Not(Eq(...))`)
  let plan = @plan.compile_modules([
    @ontology.SchemaModule::new("m_p4c05_nb_pg", entities=[
      auth_u.build_spec(),
      auth_d.build_spec(checks=[
        @ontology.CheckConstraint::NeqCols(
          name="chk_p4c05_nb_bs",
          col_a="buyer_flag",
          col_b="seller_flag",
        ),
        @ontology.CheckConstraint::Predicate(
          name="chk_p4c05_nb_ba_pred",
          expr=@ontology.Expr::Unary(
            @ontology.UnaryOp::Not,
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.Expr::TargetCol(
                entity="p4c05_nb_deal",
                col="buyer_flag",
              ),
              @ontology.Expr::TargetCol(
                entity="p4c05_nb_deal",
                col="arbiter_flag",
              ),
            ),
          ),
        ),
      ]),
    ]),
  ])

  @driver.with_isolated_pg_db("p4_r3_c05_def_c4_01", async fn(pg) {
    let eng = @engine.Engine::open(pg, plan)

    p4s21_exec(
      pg,
      "INSERT INTO \"p4c05_nb_user\" (\"id\", \"email\", \"state\") VALUES ('u1', 'u1@test', 'active'), ('u2', 'u2@test', 'active')",
      [],
    )
    // Rows covering:
    // 1. 2-of-3 partial self-trade (u1, u1, u2) orientation (TRUE, FALSE, FALSE) -> buyer=NULL, seller=FALSE, arbiter=FALSE (u2 preserved)
    // 2. 2-of-3 partial self-trade (u1, u1, u2) orientation (FALSE, TRUE, TRUE)  -> buyer=NULL, seller=FALSE (bit destroyed!), arbiter=TRUE (u2 preserved!)
    // 3. 3-of-3 full self-trade (u1, u1, u1) orientation (FALSE, TRUE, TRUE)     -> buyer=NULL, seller=FALSE, arbiter=FALSE (both Predicate & NeqCols bits destroyed!)
    // 4. 2-of-3 Predicate partial self-trade (u1, u2, u1) orientation (FALSE, TRUE, TRUE) -> buyer=NULL, seller=TRUE (u2 preserved), arbiter=FALSE (Predicate bit destroyed!)
    // 5. Non-self-trade (u2, u1, u2) orientation (FALSE, TRUE, TRUE)             -> buyer=FALSE (u2 preserved), seller=TRUE (NOT FALSE), arbiter=TRUE (u2 preserved)
    // 6. Non-self-trade (u1, u2, u2) orientation (TRUE, FALSE, FALSE)            -> buyer=NULL, seller=FALSE (u2 preserved), arbiter=FALSE (u2 preserved)
    p4s21_exec(
      pg,
      "INSERT INTO \"p4c05_nb_deal\" (\"id\", \"buyer_id\", \"seller_id\", \"arbiter_id\", \"buyer_flag\", \"seller_flag\", \"arbiter_flag\") VALUES " +
      "('r1_part_tf', 'u1', 'u1', 'u2', TRUE, FALSE, FALSE), " +
      "('r2_part_ft', 'u1', 'u1', 'u2', FALSE, TRUE, TRUE), " +
      "('r3_full_ft', 'u1', 'u1', 'u1', FALSE, TRUE, TRUE), " +
      "('r4_pred_ft', 'u1', 'u2', 'u1', FALSE, TRUE, TRUE), " +
      "('r5_cpty_s',  'u2', 'u1', 'u2', FALSE, TRUE, TRUE), " +
      "('r6_cpty_b',  'u1', 'u2', 'u2', TRUE, FALSE, FALSE)",
      [],
    )

    let erase_res = eng.erase_subject(
      subject_entity="p4c05_nb_user",
      subject_id="u1",
      now_ms=2000L,
    )
    assert_true(erase_res.subject_found)
    assert_eq(erase_res.business_tables_erased, 2)

    let rows = p4s21_query(
      pg,
      "SELECT \"id\", \"buyer_flag\", \"seller_flag\", \"arbiter_flag\", \"_version\" FROM \"p4c05_nb_deal\" ORDER BY \"id\" COLLATE \"C\" ASC",
      [],
    )
    assert_eq(rows.length(), 6)

    // r1_part_tf: (u1, u1, u2) (T, F, F) -> (NULL, FALSE, FALSE), _version=2
    assert_eq(rows[0].get_at(0), Some(@driver.SqlValue::Text("r1_part_tf")))
    assert_eq(rows[0].get_at(1), Some(@driver.SqlValue::Null))
    assert_eq(rows[0].get_at(2), Some(@driver.SqlValue::Bool(false)))
    assert_eq(rows[0].get_at(3), Some(@driver.SqlValue::Bool(false)))
    assert_eq(rows[0].get_at(4), Some(@driver.SqlValue::Int(2L)))

    // r2_part_ft: (u1, u1, u2) (F, T, T) -> (NULL, FALSE [bit destroyed!], TRUE [u2 preserved!]), _version=2
    assert_eq(rows[1].get_at(0), Some(@driver.SqlValue::Text("r2_part_ft")))
    assert_eq(rows[1].get_at(1), Some(@driver.SqlValue::Null))
    assert_eq(rows[1].get_at(2), Some(@driver.SqlValue::Bool(false)))
    assert_eq(rows[1].get_at(3), Some(@driver.SqlValue::Bool(true)))
    assert_eq(rows[1].get_at(4), Some(@driver.SqlValue::Int(2L)))

    // r3_full_ft: (u1, u1, u1) (F, T, T) -> (NULL, FALSE, FALSE), _version=2
    assert_eq(rows[2].get_at(0), Some(@driver.SqlValue::Text("r3_full_ft")))
    assert_eq(rows[2].get_at(1), Some(@driver.SqlValue::Null))
    assert_eq(rows[2].get_at(2), Some(@driver.SqlValue::Bool(false)))
    assert_eq(rows[2].get_at(3), Some(@driver.SqlValue::Bool(false)))
    assert_eq(rows[2].get_at(4), Some(@driver.SqlValue::Int(2L)))

    // r4_pred_ft: (u1, u2, u1) (F, T, T) -> (NULL, TRUE [u2 preserved!], FALSE [Predicate bit destroyed!]), _version=2
    assert_eq(rows[3].get_at(0), Some(@driver.SqlValue::Text("r4_pred_ft")))
    assert_eq(rows[3].get_at(1), Some(@driver.SqlValue::Null))
    assert_eq(rows[3].get_at(2), Some(@driver.SqlValue::Bool(true)))
    assert_eq(rows[3].get_at(3), Some(@driver.SqlValue::Bool(false)))
    assert_eq(rows[3].get_at(4), Some(@driver.SqlValue::Int(2L)))

    // r5_cpty_s: (u2, u1, u2) (F, T, T) -> (FALSE [u2 preserved], TRUE [NOT u2's FALSE], TRUE [u2 preserved]), _version=2
    assert_eq(rows[4].get_at(0), Some(@driver.SqlValue::Text("r5_cpty_s")))
    assert_eq(rows[4].get_at(1), Some(@driver.SqlValue::Bool(false)))
    assert_eq(rows[4].get_at(2), Some(@driver.SqlValue::Bool(true)))
    assert_eq(rows[4].get_at(3), Some(@driver.SqlValue::Bool(true)))
    assert_eq(rows[4].get_at(4), Some(@driver.SqlValue::Int(2L)))

    // r6_cpty_b: (u1, u2, u2) (T, F, F) -> (NULL, FALSE [u2 preserved], FALSE [u2 preserved]), _version=2
    assert_eq(rows[5].get_at(0), Some(@driver.SqlValue::Text("r6_cpty_b")))
    assert_eq(rows[5].get_at(1), Some(@driver.SqlValue::Null))
    assert_eq(rows[5].get_at(2), Some(@driver.SqlValue::Bool(false)))
    assert_eq(rows[5].get_at(3), Some(@driver.SqlValue::Bool(false)))
    assert_eq(rows[5].get_at(4), Some(@driver.SqlValue::Int(2L)))

    // 5,000-row EXPLAIN (COSTS OFF) under force_generic_plan: 0 Seq Scan on business table!
    p4s21_exec(
      pg,
      "INSERT INTO \"p4c05_nb_user\" (\"id\", \"email\", \"state\") SELECT 'bg_u_' || lpad(g::text, 5, '0'), 'e_' || g::text, 'active' FROM generate_series(1, 5000) AS g",
      [],
    )
    p4s21_exec(
      pg,
      "INSERT INTO \"p4c05_nb_deal\" (\"id\", \"buyer_id\", \"seller_id\", \"arbiter_id\", \"buyer_flag\", \"seller_flag\", \"arbiter_flag\") SELECT 'bg_d_' || lpad(g::text, 5, '0'), 'bg_u_' || lpad(g::text, 5, '0'), 'bg_u_' || lpad(((g % 5000) + 1)::text, 5, '0'), 'bg_u_' || lpad((((g + 1) % 5000) + 1)::text, 5, '0'), TRUE, FALSE, FALSE FROM generate_series(1, 5000) AS g",
      [],
    )
    p4s21_exec(pg, "ANALYZE", [])
    let erase_ops = eng.compile_erase_subject_sql("p4c05_nb_user")
    let gtx = @driver.DatabaseDriver::begin_transaction(
      pg,
      @driver.IsolationLevel::ReadCommitted,
    )
    let _ = gtx.execute("SET LOCAL plan_cache_mode = force_generic_plan", [])
    for op in erase_ops {
      match op {
        @sql_compiler.SqlPlanOp::SubjectEraseTable(entity="p4c05_nb_deal", sql~) => {
          let ex_rows = gtx.query("EXPLAIN (COSTS OFF) " + sql, [
            @driver.SqlValue::Text("bg_u_00001"),
          ])
          let pbuf = StringBuilder()
          for r in ex_rows {
            match r.get_at(0) {
              Some(@driver.SqlValue::Text(line)) =>
                pbuf.write_string(line + "\n")
              _ => ()
            }
          }
          let plan_text = pbuf.to_string()
          if plan_text.contains("Seq Scan") {
            fail(
              "Seq Scan detected in EXPLAIN on p4c05_nb_deal!\nSQL: \{sql}\nPLAN:\n\{plan_text}",
            )
          }
        }
        _ => ()
      }
    }
    @driver.DatabaseDriver::rollback(pg, gtx)
  })
}
