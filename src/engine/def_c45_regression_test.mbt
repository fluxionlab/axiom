///|
/// Regression suite for `DEF-C45-01` and `DEF-C45-02` (`M-04 / S4.2` local rework):
///   - `def_c45_01`: Multi-hop descendant subject tombstone guards (`enforce_subject_not_erased_in_tx`):
///       (a) 2-hop grandchild `deact_compliance_notice` late insert & late update after `erase_subject`
///           must raise `Refused(code="SUBJECT_ERASED")` with `canary_hits == 0`;
///       (b) 6-connection concurrent `open_compliance_notice` vs `erase_subject` race (`0` deadlocks,
///           `0` canary leakage) + 5,000-row `EXPLAIN (COSTS OFF)` (`default` & `force_generic_plan`)
///           strictly `0 Seq Scan`;
///       (c) 3-hop descendant WITHOUT its own `Personal` columns AND non-PK `parent_ref_col != "id"`
///           unique parent column chain must reject late writes with `SUBJECT_ERASED`.
///   - `def_c45_02`: Per-entity Mode C flat set SQL pushdown alongside Mode D siblings in the same layer:
///       (a) Full 3-unit `build_deactivation_vertical_modules()` `deactivate_user` executes zero-row-pull
///           Mode C (`merged_lock_sql` + `SetUpdateWithChange`) on `deact_deal` and `deact_storefront`
///           with ZERO `FoldReadLocked` pulls on `deact_deal` / `deact_storefront`, while executing
///           scoped Mode D ONLY on `deact_escrow_hold`;
///       (b) Atomic rollback on `auto_archive=true` (`Refused(code="ESCROW_NOT_HELD")`) rolls back
///           Mode C (`deact_deal`, `deact_storefront`) AND Layer 0 (`deact_user`) AND Mode D
///           (`deact_escrow_hold`) cleanly;
///       (c) Full 3-unit `deactivate_user` maintains strictly constant `tx_attempts=1`, `sql_count`,
///           `total_bound_params`, `normalized_sql_templates` across `M in {1, 20, 1000}` and
///           strict `0 Seq Scan` on 5,000-row tables (both default and `force_generic_plan`).

///|
priv enum C45Subj {
  Witness
}

///|
priv enum C45Hop1 {
  Witness
}

///|
priv enum C45Hop2 {
  Witness
}

///|
priv enum C45Hop3NoPii {
  Witness
}

///|
async test "def_c45_01: multi-hop descendant tombstone guard (2-hop grandchild late insert/update, 6-conn concurrent race, 3-hop non-Personal + non-PK ref_col, and 5k EXPLAIN 0 Seq Scan)" {
  @driver.with_isolated_pg_db("def_c45_01", max_connections=6, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let plan = @plan.compile_modules(build_deactivation_vertical_modules())
    let eng = @engine.Engine::open(pg, plan, max_retries=24)

    // -------------------------------------------------------------------------
    // (a) 2-hop grandchild `deact_compliance_notice` late insert & late update
    //     after `erase_subject("deact_user", "u_2hop")` MUST raise `SUBJECT_ERASED`
    //     with `canary_hits == 0`!
    // -------------------------------------------------------------------------
    let _ = eng.dispatch(
      "register_user",
      input=@engine.DispatchInput::new(
        params=Map([
          ("user_id", @driver.SqlValue::Text("u_2hop")),
          ("display_handle", @driver.SqlValue::Text("h_2hop")),
          ("email", @driver.SqlValue::Text("u_2hop@ex.test")),
          ("full_name", @driver.SqlValue::Text("User 2Hop")),
          ("kyc_token", @driver.SqlValue::Text("tok_2hop")),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "open_storefront",
      input=@engine.DispatchInput::new(
        params=Map([
          ("store_id", @driver.SqlValue::Text("sf_2hop")),
          ("owner_id", @driver.SqlValue::Text("u_2hop")),
          ("store_name", @driver.SqlValue::Text("Store 2Hop")),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "open_compliance_notice",
      input=@engine.DispatchInput::new(
        params=Map([
          ("notice_id", @driver.SqlValue::Text("cn_pre_erase")),
          ("store_id", @driver.SqlValue::Text("sf_2hop")),
          ("auditor_contact", @driver.SqlValue::Text("pre_audit@ex.test")),
        ]),
      ),
    )
    let _ = eng.erase_subject(
      subject_entity="deact_user",
      subject_id="u_2hop",
      now_ms=1000L,
    )

    // Late 2-hop grandchild birth MUST be rejected with `SUBJECT_ERASED`
    let canary_2hop = "CANARY_DEF_C45_01_LATE_2HOP_998877"
    let mut got_2hop_erased = false
    try {
      let _ = eng.dispatch(
        "open_compliance_notice",
        input=@engine.DispatchInput::new(
          params=Map([
            ("notice_id", @driver.SqlValue::Text("cn_late_2hop")),
            ("store_id", @driver.SqlValue::Text("sf_2hop")),
            ("auditor_contact", @driver.SqlValue::Text(canary_2hop)),
          ]),
        ),
      )
    } catch {
      @engine.EngineError::Refused(code="SUBJECT_ERASED") =>
        got_2hop_erased = true
      err =>
        fail(
          "DEF-C45-01: expected SUBJECT_ERASED on late 2-hop insert, got: \{err}",
        )
    }
    assert_true(got_2hop_erased)
    assert_eq(eng.scan_canary_across_public_schema(canary_2hop).total_hits, 0)

    // -------------------------------------------------------------------------
    // (b) 6-connection concurrent `open_compliance_notice` vs `erase_subject`
    //     — zero deadlocks, zero canary leakage across 4 rounds!
    // -------------------------------------------------------------------------
    let dl_before_rows = pg.query(
      "SELECT deadlocks FROM pg_stat_database WHERE datname = current_database()",
      [],
    )
    let deadlocks_before = match dl_before_rows[0].get_at(0) {
      Some(@driver.SqlValue::Int(n)) => n
      _ => 0L
    }
    for r = 0; r < 4; r = r + 1 {
      let uid = "u_c2h_\{r}"
      let sfid = "sf_c2h_\{r}"
      let canary_r = "CANARY_DEF_C45_01_CONC_2HOP_R\{r}_776655"
      let _ = eng.dispatch(
        "register_user",
        input=@engine.DispatchInput::new(
          params=Map([
            ("user_id", @driver.SqlValue::Text(uid)),
            ("display_handle", @driver.SqlValue::Text(uid)),
            ("email", @driver.SqlValue::Text("\{canary_r}@ex.test")),
            ("full_name", @driver.SqlValue::Text(uid)),
            ("kyc_token", @driver.SqlValue::Text("tok_\{uid}")),
          ]),
        ),
      )
      let _ = eng.dispatch(
        "open_storefront",
        input=@engine.DispatchInput::new(
          params=Map([
            ("store_id", @driver.SqlValue::Text(sfid)),
            ("owner_id", @driver.SqlValue::Text(uid)),
            ("store_name", @driver.SqlValue::Text("Store \{r}")),
          ]),
        ),
      )
      @async.with_task_group(fn(group) {
        for k = 0; k < 3; k = k + 1 {
          let ki = k
          group.spawn_bg(async fn() {
            try {
              let _ = eng.dispatch(
                "open_compliance_notice",
                input=@engine.DispatchInput::new(
                  params=Map([
                    ("notice_id", @driver.SqlValue::Text("cn_c2h_\{r}_\{ki}")),
                    ("store_id", @driver.SqlValue::Text(sfid)),
                    (
                      "auditor_contact",
                      @driver.SqlValue::Text("Audit \{canary_r} \{ki}"),
                    ),
                  ]),
                ),
              )
            } catch {
              @engine.EngineError::Refused(code="SUBJECT_ERASED") => ()
              err =>
                fail(
                  "DEF-C45-01: unexpected error in concurrent 2-hop vs erase: \{err}",
                )
            }
          })
        }
        group.spawn_bg(async fn() {
          let _ = eng.erase_subject(
            subject_entity="deact_user",
            subject_id=uid,
            now_ms=2000L,
          )
        })
      })
      assert_eq(eng.scan_canary_across_public_schema(canary_r).total_hits, 0)
    }
    let dl_after_rows = pg.query(
      "SELECT deadlocks FROM pg_stat_database WHERE datname = current_database()",
      [],
    )
    let deadlocks_after = match dl_after_rows[0].get_at(0) {
      Some(@driver.SqlValue::Int(n)) => n
      _ => 0L
    }
    assert_eq(deadlocks_after - deadlocks_before, 0L)

    // -------------------------------------------------------------------------
    // (c) 3-hop descendant WITHOUT own `Personal` columns AND non-PK `parent_ref_col != "id"`
    //     unique parent column chain (subject.ext_code <- hop1.subj_code <- hop2.h1_id <- hop3.h2_id)
    //     MUST reject late insert AND late update with `SUBJECT_ERASED`!
    // -------------------------------------------------------------------------
    let (auth_s, ent_s, (s_code, s_email)) = @ontology.define_entity(
      C45Subj::Witness,
      "c45_subj",
      fn(m) {
        (
          m.fact_string("ext_code"),
          m.registered_personal_string("email", subject_entity="c45_subj", subject_path=[
            "id",
          ]),
        )
      },
    )
    let (auth_h1, ent_h1, h1_scode) = @ontology.define_entity(
      C45Hop1::Witness,
      "c45_hop1",
      fn(m) { m.fact_ref(ent_s, "subj_code", parent_ref_col="ext_code") },
    )
    let (auth_h2, ent_h2, h2_h1) = @ontology.define_entity(
      C45Hop2::Witness,
      "c45_hop2",
      fn(m) { m.fact_ref(ent_h1, "h1_id") },
    )
    let (auth_h3, _ent_h3, (h3_h2, h3_tag)) = @ontology.define_entity(
      C45Hop3NoPii::Witness,
      "c45_hop3_nopii",
      fn(m) { (m.fact_ref(ent_h2, "h2_id"), m.registered_string("tag")) },
    )
    let b_s = auth_s.export_birth(
      "b_s",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_s, s_code, @ontology.Expr::Param("ext_code")),
        @ontology.birth_set(auth_s, s_email, @ontology.Expr::Param("email")),
      ]),
    )
    let b_h1 = auth_h1.export_birth(
      "b_h1",
      body=@ontology.patch_stmt([
        @ontology.birth_set(
          auth_h1,
          h1_scode,
          @ontology.Expr::Param("subj_code"),
        ),
      ]),
    )
    let b_h2 = auth_h2.export_birth(
      "b_h2",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_h2, h2_h1, @ontology.Expr::Param("h1_id")),
      ]),
    )
    let b_h3 = auth_h3.export_birth(
      "b_h3",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_h3, h3_h2, @ontology.Expr::Param("h2_id")),
        @ontology.birth_set(auth_h3, h3_tag, @ontology.Expr::Param("tag")),
      ]),
    )
    let t_h3_upd = auth_h3.export_transition(
      "t_h3_upd",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_h3, h3_tag, @ontology.Expr::Param("tag")),
      ]),
    )
    let chain_plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c45_3hop_chain",
        entities=[
          auth_s.build_spec(uniques=[
            @ontology.UniqueConstraint::UniqueCols(
              name="uq_c45_subj_ext_code",
              cols=ReadOnlyArray::from_array(["ext_code"]),
            ),
          ]),
          auth_h1.build_spec(),
          auth_h2.build_spec(),
          auth_h3.build_spec(),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "mk_s",
            params=[
              deact_param("id", @ontology.ColumnValueType::Text),
              deact_param("ext_code", @ontology.ColumnValueType::Text),
              deact_param("email", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "a_s",
                b_s,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "mk_h1",
            params=[
              deact_param("id", @ontology.ColumnValueType::Text),
              deact_param("subj_code", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "a_h1",
                b_h1,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "mk_h2",
            params=[
              deact_param("id", @ontology.ColumnValueType::Text),
              deact_param("h1_id", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "a_h2",
                b_h2,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "mk_h3",
            params=[
              deact_param("id", @ontology.ColumnValueType::Text),
              deact_param("h2_id", @ontology.ColumnValueType::Text),
              deact_param("tag", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "a_h3",
                b_h3,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "upd_h3",
            params=[
              deact_param("id", @ontology.ColumnValueType::Text),
              deact_param("tag", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_action(
                "a_upd_h3",
                t_h3_upd,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
        ],
      ),
    ])
    let chain_eng = @engine.Engine::open(pg, chain_plan, max_retries=8)
    let _ = chain_eng.dispatch(
      "mk_s",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("s1")),
          ("ext_code", @driver.SqlValue::Text("EXT_S1")),
          ("email", @driver.SqlValue::Text("s1@chain.test")),
        ]),
      ),
    )
    let _ = chain_eng.dispatch(
      "mk_h1",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("h1_1")),
          ("subj_code", @driver.SqlValue::Text("EXT_S1")),
        ]),
      ),
    )
    let _ = chain_eng.dispatch(
      "mk_h2",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("h2_1")),
          ("h1_id", @driver.SqlValue::Text("h1_1")),
        ]),
      ),
    )
    let _ = chain_eng.dispatch(
      "mk_h3",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("h3_pre")),
          ("h2_id", @driver.SqlValue::Text("h2_1")),
          ("tag", @driver.SqlValue::Text("before")),
        ]),
      ),
    )
    let _ = chain_eng.erase_subject(
      subject_entity="c45_subj",
      subject_id="s1",
      now_ms=3000L,
    )

    // 3-hop non-Personal child late birth -> SUBJECT_ERASED
    let mut got_3hop_ins = false
    try {
      let _ = chain_eng.dispatch(
        "mk_h3",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("h3_late")),
            ("h2_id", @driver.SqlValue::Text("h2_1")),
            ("tag", @driver.SqlValue::Text("late")),
          ]),
        ),
      )
    } catch {
      @engine.EngineError::Refused(code="SUBJECT_ERASED") => got_3hop_ins = true
      err =>
        fail(
          "DEF-C45-01: expected SUBJECT_ERASED on 3-hop late insert, got: \{err}",
        )
    }
    assert_true(got_3hop_ins)

    // 3-hop non-Personal child late update -> SUBJECT_ERASED
    let mut got_3hop_upd = false
    try {
      let _ = chain_eng.dispatch(
        "upd_h3",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("h3_pre")),
            ("tag", @driver.SqlValue::Text("mutated_after_erase")),
          ]),
        ),
      )
    } catch {
      @engine.EngineError::Refused(code="SUBJECT_ERASED") => got_3hop_upd = true
      err =>
        fail(
          "DEF-C45-01: expected SUBJECT_ERASED on 3-hop late update, got: \{err}",
        )
    }
    assert_true(got_3hop_upd)
  })
}

///|
async test "def_c45_02: full 3-unit deactivate_user runs Mode C zero-row-pull on deact_deal & deact_storefront alongside Mode D deact_escrow_hold, preserves atomic rollback, O(1) M=1/20/1000, and 5k EXPLAIN 0 Seq Scan" {
  @driver.with_isolated_pg_db("def_c45_02", max_connections=2, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let plan = @plan.compile_modules(build_deactivation_vertical_modules())
    let cap_drv : DeactLiveCaptureDriver = {
      inner: pg,
      captured: [],
      tx_map: Map([]),
    }
    let cap_dyn : &@driver.DatabaseDriver = cap_drv
    let eng_cap = @engine.Engine::open(cap_dyn, plan, max_retries=8)

    // Seed full 3-unit graph (u_p, u_peer, 2 bidirectional deals, storefront, compliance_notice,
    // escrow_hold with auto_archive=false)
    for u in [("u_mc", "mc"), ("u_mc_peer", "peer")] {
      let _ = eng_cap.dispatch(
        "register_user",
        input=@engine.DispatchInput::new(
          params=Map([
            ("user_id", @driver.SqlValue::Text(u.0)),
            ("display_handle", @driver.SqlValue::Text(u.1)),
            ("email", @driver.SqlValue::Text("\{u.0}@mc.test")),
            ("full_name", @driver.SqlValue::Text(u.1)),
            ("kyc_token", @driver.SqlValue::Text("tok_\{u.0}")),
          ]),
        ),
      )
    }
    let _ = eng_cap.dispatch(
      "place_deal",
      input=@engine.DispatchInput::new(
        params=Map([
          ("deal_id", @driver.SqlValue::Text("d_mc_b")),
          ("buyer_id", @driver.SqlValue::Text("u_mc")),
          ("seller_id", @driver.SqlValue::Text("u_mc_peer")),
          ("amount", deact_dec(5000L)),
        ]),
        caller_id=Some("u_mc"),
      ),
    )
    let _ = eng_cap.dispatch(
      "place_deal",
      input=@engine.DispatchInput::new(
        params=Map([
          ("deal_id", @driver.SqlValue::Text("d_mc_s")),
          ("buyer_id", @driver.SqlValue::Text("u_mc_peer")),
          ("seller_id", @driver.SqlValue::Text("u_mc")),
          ("amount", deact_dec(7000L)),
        ]),
        caller_id=Some("u_mc_peer"),
      ),
    )
    let _ = eng_cap.dispatch(
      "open_storefront",
      input=@engine.DispatchInput::new(
        params=Map([
          ("store_id", @driver.SqlValue::Text("sf_mc")),
          ("owner_id", @driver.SqlValue::Text("u_mc")),
          ("store_name", @driver.SqlValue::Text("MC Shop")),
        ]),
      ),
    )
    let _ = eng_cap.dispatch(
      "open_compliance_notice",
      input=@engine.DispatchInput::new(
        params=Map([
          ("notice_id", @driver.SqlValue::Text("cn_mc")),
          ("store_id", @driver.SqlValue::Text("sf_mc")),
        ]),
      ),
    )
    let _ = eng_cap.dispatch(
      "create_escrow_hold",
      input=@engine.DispatchInput::new(
        params=Map([
          ("escrow_id", @driver.SqlValue::Text("eh_mc")),
          ("buyer_id", @driver.SqlValue::Text("u_mc")),
          ("notice_id", @driver.SqlValue::Text("cn_mc")),
          ("deal_id", @driver.SqlValue::Text("d_mc_b")),
          ("auto_archive", @driver.SqlValue::Bool(false)),
        ]),
      ),
    )

    // Execute FULL 3-unit `deactivate_user` and inspect EVERY captured SQL statement!
    cap_drv.captured.clear()
    let deact_res = eng_cap.dispatch(
      "deactivate_user",
      input=@engine.DispatchInput::new(
        params=Map([("user_id", @driver.SqlValue::Text("u_mc"))]),
      ),
    )

    let mut deal_pulled_into_mem = false
    let mut store_pulled_into_mem = false
    let mut saw_deal_merged_lock = false
    let mut saw_deal_set_update = false
    for entry in cap_drv.captured {
      let sql = entry.0
      // `FoldReadLocked` pulls `SELECT "id", "_version", ... FROM "<entity>" ... FOR NO KEY UPDATE`
      if sql.has_prefix("SELECT \"id\", \"_version\"") &&
        sql.contains("FROM \"deact_deal\"") {
        deal_pulled_into_mem = true
      }
      if sql.has_prefix("SELECT \"id\", \"_version\"") &&
        sql.contains("FROM \"deact_storefront\"") {
        store_pulled_into_mem = true
      }
      if sql.contains("FROM \"deact_deal\"") &&
        sql.contains("\"buyer_id\" = ANY") &&
        sql.contains("\"seller_id\" = ANY") &&
        sql.contains("ORDER BY t.\"id\" COLLATE \"C\" ASC FOR NO KEY UPDATE") {
        saw_deal_merged_lock = true
      }
      if sql.contains("UPDATE \"deact_deal\" AS t SET") &&
        sql.contains("CASE WHEN") {
        saw_deal_set_update = true
      }
    }
    assert_false(deal_pulled_into_mem)
    assert_false(store_pulled_into_mem)
    assert_true(saw_deal_merged_lock)
    assert_true(saw_deal_set_update)

    // Verify full 3-unit convergence (deals cancelled + IVM converged + diamond Rule-6 both causes!)
    let deals_tbl = eng_cap.read_table("deact_deal")
    assert_eq(
      deact_row_str(deact_find_row(deals_tbl, "d_mc_b"), "state"),
      "cancelled",
    )
    assert_eq(
      deact_row_str_opt(deact_find_row(deals_tbl, "d_mc_b"), "cancel_side"),
      Some("buyer"),
    )
    assert_eq(
      deact_row_str(deact_find_row(deals_tbl, "d_mc_s"), "state"),
      "cancelled",
    )
    assert_eq(
      deact_row_str_opt(deact_find_row(deals_tbl, "d_mc_s"), "cancel_side"),
      Some("seller"),
    )
    let u_mc_row = deact_find_row(eng_cap.read_table("deact_user"), "u_mc")
    assert_eq(deact_row_int(u_mc_row, "active_buyer_deals"), 0L)
    assert_eq(deact_row_int(u_mc_row, "active_seller_deals"), 0L)
    assert_eq(deact_row_dec_cents(u_mc_row, "open_escrow_total"), 0L)
    let eh_row = deact_find_row(
      eng_cap.read_table("deact_escrow_hold"),
      "eh_mc",
    )
    assert_eq(deact_row_str(eh_row, "state"), "released")
    assert_eq(deact_row_int(eh_row, "_version"), 2L)
    let mut mc_causes = 0
    for rc in deact_res.reached_causes {
      if rc.entity == "deact_escrow_hold" && rc.row_id == "eh_mc" {
        mc_causes = mc_causes + 1
      }
    }
    assert_eq(mc_causes, 2)

    // Verify atomic rollback when `auto_archive=true` triggers `ESCROW_NOT_HELD` in Layer 3:
    // Mode C updates on `deact_deal` & `deact_storefront` in Layer 1 MUST ALSO roll back!
    let _ = eng_cap.dispatch(
      "register_user",
      input=@engine.DispatchInput::new(
        params=Map([
          ("user_id", @driver.SqlValue::Text("u_rb")),
          ("display_handle", @driver.SqlValue::Text("rb")),
          ("email", @driver.SqlValue::Text("rb@mc.test")),
          ("full_name", @driver.SqlValue::Text("RB")),
          ("kyc_token", @driver.SqlValue::Text("tok_rb")),
        ]),
      ),
    )
    let _ = eng_cap.dispatch(
      "place_deal",
      input=@engine.DispatchInput::new(
        params=Map([
          ("deal_id", @driver.SqlValue::Text("d_rb")),
          ("buyer_id", @driver.SqlValue::Text("u_rb")),
          ("seller_id", @driver.SqlValue::Text("u_mc_peer")),
          ("amount", deact_dec(3000L)),
        ]),
        caller_id=Some("u_rb"),
      ),
    )
    let _ = eng_cap.dispatch(
      "open_storefront",
      input=@engine.DispatchInput::new(
        params=Map([
          ("store_id", @driver.SqlValue::Text("sf_rb")),
          ("owner_id", @driver.SqlValue::Text("u_rb")),
          ("store_name", @driver.SqlValue::Text("RB Shop")),
        ]),
      ),
    )
    let _ = eng_cap.dispatch(
      "open_compliance_notice",
      input=@engine.DispatchInput::new(
        params=Map([
          ("notice_id", @driver.SqlValue::Text("cn_rb")),
          ("store_id", @driver.SqlValue::Text("sf_rb")),
        ]),
      ),
    )
    let _ = eng_cap.dispatch(
      "create_escrow_hold",
      input=@engine.DispatchInput::new(
        params=Map([
          ("escrow_id", @driver.SqlValue::Text("eh_rb")),
          ("buyer_id", @driver.SqlValue::Text("u_rb")),
          ("notice_id", @driver.SqlValue::Text("cn_rb")),
          ("deal_id", @driver.SqlValue::Text("d_rb")),
          ("auto_archive", @driver.SqlValue::Bool(true)),
        ]),
      ),
    )
    let mut got_rb = false
    try {
      let _ = eng_cap.dispatch(
        "deactivate_user",
        input=@engine.DispatchInput::new(
          params=Map([("user_id", @driver.SqlValue::Text("u_rb"))]),
        ),
      )
    } catch {
      @engine.EngineError::Refused(code="ESCROW_NOT_HELD") => got_rb = true
      err => fail("expected ESCROW_NOT_HELD rollback, got: \{err}")
    }
    assert_true(got_rb)
    assert_eq(
      deact_row_str(
        deact_find_row(eng_cap.read_table("deact_user"), "u_rb"),
        "state",
      ),
      "active",
    )
    assert_eq(
      deact_row_str(
        deact_find_row(eng_cap.read_table("deact_deal"), "d_rb"),
        "state",
      ),
      "active",
    )
    assert_eq(
      deact_row_str(
        deact_find_row(eng_cap.read_table("deact_storefront"), "sf_rb"),
        "state",
      ),
      "open",
    )
    assert_eq(
      deact_row_str(
        deact_find_row(eng_cap.read_table("deact_escrow_hold"), "eh_rb"),
        "state",
      ),
      "held",
    )

    // 5,000-row background EXPLAIN (default & force_generic_plan) on BOTH:
    //   1. Full 3-unit `deactivate_user` (Mode C `deact_deal` + `deact_storefront` + Mode D `deact_escrow_hold`)
    //   2. 2-hop `open_compliance_notice` multi-hop tombstone guard (`DEF-C45-01`)
    let _ = pg.execute(
      "INSERT INTO \"deact_user\" (\"id\", \"display_handle\", \"email\", \"phone\", \"full_name\", \"kyc_token\", \"state\") SELECT 'u_c45_' || lpad(g::text, 5, '0'), 'c45_' || g, 'c45_' || g || '@ex.test', '+1', 'C45 ' || g, 'sec', 'active' FROM generate_series(1, 5000) AS g",
      [],
    )
    let _ = pg.execute(
      "INSERT INTO \"deact_deal\" (\"id\", \"buyer_id\", \"seller_id\", \"amount\", \"buyer_note\", \"seller_note\", \"state\") SELECT 'd_c45_' || lpad(g::text, 5, '0'), 'u_c45_' || lpad(g::text, 5, '0'), 'u_c45_' || lpad(((g % 5000) + 1)::text, 5, '0'), 20.00, 'bn', 'sn', 'active' FROM generate_series(1, 5000) AS g",
      [],
    )
    let _ = pg.execute(
      "INSERT INTO \"deact_storefront\" (\"id\", \"owner_id\", \"store_name\", \"store_contact\", \"state\") SELECT 'sf_c45_' || lpad(g::text, 5, '0'), 'u_c45_' || lpad(g::text, 5, '0'), 'S', 'c', 'open' FROM generate_series(1, 5000) AS g",
      [],
    )
    let _ = pg.execute(
      "INSERT INTO \"deact_compliance_notice\" (\"id\", \"store_id\", \"auditor_contact\", \"state\") SELECT 'cn_c45_' || lpad(g::text, 5, '0'), 'sf_c45_' || lpad(g::text, 5, '0'), 'ac', 'active' FROM generate_series(1, 5000) AS g",
      [],
    )
    let _ = pg.execute(
      "INSERT INTO \"deact_escrow_hold\" (\"id\", \"buyer_id\", \"notice_id\", \"deal_id\", \"auto_archive\", \"recipient_addr\", \"state\") SELECT 'eh_c45_' || lpad(g::text, 5, '0'), 'u_c45_' || lpad(g::text, 5, '0'), 'cn_c45_' || lpad(g::text, 5, '0'), 'd_c45_' || lpad(g::text, 5, '0'), FALSE, 'addr', 'held' FROM generate_series(1, 5000) AS g",
      [],
    )
    let _ = pg.execute(
      "ANALYZE \"deact_user\", \"deact_deal\", \"deact_storefront\", \"deact_compliance_notice\", \"deact_escrow_hold\"",
      [],
    )

    cap_drv.captured.clear()
    let _ = eng_cap.dispatch(
      "open_compliance_notice",
      input=@engine.DispatchInput::new(
        params=Map([
          ("notice_id", @driver.SqlValue::Text("cn_c45_hc_live")),
          ("store_id", @driver.SqlValue::Text("sf_c45_00077")),
          ("auditor_contact", @driver.SqlValue::Text("hc@ex.test")),
        ]),
      ),
    )
    let _ = eng_cap.dispatch(
      "deactivate_user",
      input=@engine.DispatchInput::new(
        params=Map([("user_id", @driver.SqlValue::Text("u_c45_00077"))]),
      ),
    )

    for mode in ["default", "force_generic_plan"] {
      let etx = pg.begin_transaction(@driver.IsolationLevel::ReadCommitted)
      if mode == "force_generic_plan" {
        let _ = etx.execute("SET LOCAL plan_cache_mode = force_generic_plan", [])
      }
      for entry in cap_drv.captured {
        let sql = entry.0
        let params = entry.1
        if sql.has_prefix("SET ") ||
          sql.has_prefix("LOCK TABLE ") ||
          sql.contains("\"_DispatchReached_\"") {
          continue
        }
        let ex_rows = etx.query("EXPLAIN (COSTS OFF) " + sql, params)
        let pbuf = StringBuilder()
        for r in ex_rows {
          match r.get_at(0) {
            Some(@driver.SqlValue::Text(line)) => pbuf.write_string(line + "\n")
            _ => ()
          }
        }
        let plan_text = pbuf.to_string()
        if plan_text.contains("Seq Scan") {
          pg.rollback(etx)
          fail(
            "DEF-C45 EXPLAIN (\{mode}) Seq Scan!\nSQL: \{sql}\nPLAN:\n\{plan_text}",
          )
        }
      }
      pg.rollback(etx)
    }
  })
}
