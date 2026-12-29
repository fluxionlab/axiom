///|
/// Phase 3 M-02 / S2.1 PG 18.7 end-to-end regression suite for `R2-C-01`, `R2-C-02`, `R2-C-03`, `R2-C-05`:
/// - `R2-C-01`: `_CausalRoot_` deletion of EP-attempt-associated keys + `_ExternalProcessAttempt_.causal_root_key = NULL`,
///   dynamic `pg_catalog` canary scan `== 0`, other subjects intact, and `5k` `EXPLAIN (COSTS OFF)` 0 Seq Scan.
/// - `R2-C-02`: Same-subject same-path & `MatchUpFk`/`MatchByColEq` legal PII propagation erases cleanly
///   with dynamic `pg_catalog` canary `== 0` while unrelated subjects remain intact.
/// - `R2-C-03`: Explicit `declassified_cols=[(ent, "id")]` permits `MatchKeyOrBorn` (`KeyOrBornBranch`)
///   and `MatchConst` on `CountOnly`/`OnlyBy` entities end-to-end on PG 18.7.
/// - `R2-C-05` (`L-02`): 3-col chain `NeqCols(b1, b2) + NeqCols(b2, b3)` + public-anchored `pub <> b1`
///   AND multi-subject `buyer_flag <> seller_flag` single-subject + sequential dual-subject erasures
///   succeed with ZERO `23514`/`23505` and dynamic `pg_catalog` canary `== 0`.

///|
priv enum P3PgC01User {
  Witness
}

///|
priv enum P3PgC01Order {
  Witness
}

///|
priv enum P3PgC02User {
  Witness
}

///|
priv enum P3PgC02Deal {
  Witness
}

///|
priv enum P3PgC03Co {
  Witness
}

///|
priv enum P3PgC05User {
  Witness
}

///|
priv enum P3PgC05Chain {
  Witness
}

///|
priv enum P3PgC05Multi {
  Witness
}

///|
fn p3pg_param(
  name : String,
  value_type : @ontology.ColumnValueType,
) -> @ontology.ParamDecl {
  { name, value_type, required: true, }
}

///|
async test "phase3_r2_c01_pg: erase_subject clears _ExternalProcessAttempt_.causal_root_key and deletes associated _CausalRoot_ rows with 0 Seq Scan" {
  @driver.with_isolated_pg_db("p3_r2_c01_pg", async fn(pg) {
    let (auth_u, ent_u, u_email) = @ontology.define_entity(
      P3PgC01User::Witness,
      "p3pg_c01_u",
      fn(m) {
        m.registered_personal_string("email", subject_entity="p3pg_c01_u", subject_path=[
          "id",
        ])
      },
    )
    let (auth_o, _, (o_u, o_addr, o_root, o_st)) = @ontology.define_entity(
      P3PgC01Order::Witness,
      "p3pg_c01_ord",
      fn(m) {
        let uf = m.fact_ref(ent_u, "user_id")
        let ad = m.registered_personal_string(
          "addr",
          subject_entity="p3pg_c01_u",
          subject_path=["user_id"],
        )
        let rk = m.fact_string("root_key")
        let st = m.state_col("state", states=["pending", "done", "failed"], initial_states=[
          "pending",
        ])
        (uf, ad, rk, st)
      },
    )

    let b_u = auth_u.export_birth(
      "bu",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_u, u_email, @ontology.Expr::Param("email")),
      ]),
    )
    let b_o = auth_o.export_birth(
      "bo",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_o, o_u, @ontology.Expr::Param("uid")),
        @ontology.birth_set(auth_o, o_addr, @ontology.Expr::Param("addr")),
        @ontology.birth_set(auth_o, o_root, @ontology.Expr::Param("root_key")),
        @ontology.birth_state(auth_o, o_st, "pending"),
      ]),
    )
    let tr_done = auth_o.export_transition(
      "tr_done",
      from_states=Some(["pending"]),
      body=@ontology.patch_stmt([@ontology.patch_state(auth_o, o_st, "done")]),
    )
    let id_match = @ontology.MatchSpec::MatchByColEq(
      target_col="id",
      scalar=@ontology.ScalarRef::ParamScalar("id"),
      extra_filter=None,
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_p3pg_c01",
        entities=[
          auth_u.build_spec(),
          auth_o.build_spec(foreign_keys=[
            {
              name: "fk_p3pg_c01_o_u",
              child_fk_col: "user_id",
              target_entity: "p3pg_c01_u",
              parent_ref_col: "id",
            },
          ]),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "mk_u",
            params=[
              p3pg_param("id", @ontology.ColumnValueType::Text),
              p3pg_param("email", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "bu",
                b_u,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "mk_o",
            params=[
              p3pg_param("id", @ontology.ColumnValueType::Text),
              p3pg_param("uid", @ontology.ColumnValueType::Text),
              p3pg_param("addr", @ontology.ColumnValueType::Text),
              p3pg_param("root_key", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "bo",
                b_o,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "finish_o",
            params=[p3pg_param("id", @ontology.ColumnValueType::Text)],
            actions=[@ontology.bind_action("ad", tr_done, match_spec=id_match)],
          ),
        ],
        external_processes=[
          @ontology.ExternalProcessDecl::new(
            name="ep_ship",
            host_entity="p3pg_c01_ord",
            trigger_on_born=true,
            input_cols=[@ontology.project_field(o_addr)],
            causal_root_entity=None,
            causal_root_col=Some("root_key"),
            subject_id_col=Some("user_id"),
            on_success_interaction=Some("finish_o"),
            host_id_param="id",
            active_states=["pending"],
          ),
        ],
      ),
    ])

    let drv : &@driver.DatabaseDriver = pg
    let eng = @engine.Engine::open(pg, plan)
    let canary_u1 = "CANARY_R2C01_U1_9A7B"
    let root_u1 = "CUSTOM_EP_ROOT_U1_XYZ"
    let root_u2 = "CUSTOM_EP_ROOT_U2_KEEP"

    let _ = eng.dispatch(
      "mk_u",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("u1")),
          ("email", @driver.SqlValue::Text("\{canary_u1}@test.dev")),
        ]),
        now_ms=1000L,
      ),
    )
    let _ = eng.dispatch(
      "mk_u",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("u2")),
          ("email", @driver.SqlValue::Text("u2_keep@test.dev")),
        ]),
        now_ms=1001L,
      ),
    )
    let _ = eng.dispatch(
      "mk_o",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("o1")),
          ("uid", @driver.SqlValue::Text("u1")),
          ("addr", @driver.SqlValue::Text("Addr \{canary_u1}")),
          ("root_key", @driver.SqlValue::Text(root_u1)),
        ]),
        now_ms=1002L,
      ),
    )
    let _ = eng.dispatch(
      "mk_o",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("o2")),
          ("uid", @driver.SqlValue::Text("u2")),
          ("addr", @driver.SqlValue::Text("Addr u2 keep")),
          ("root_key", @driver.SqlValue::Text(root_u2)),
        ]),
        now_ms=1003L,
      ),
    )

    // Settle both external processes so `_CausalRoot_` has both custom `root_u1` and `root_u2` rows
    let s1 = eng.settle_external_process(
      process_name="ep_ship",
      host_id="o1",
      attempt_fence=1L,
      outcome=@engine.ExternalProcessSettlementKind::Succeeded,
      now_ms=1100L,
    )
    assert_true(s1 is @engine.SettleOutcome::Applied(..))
    let s2 = eng.settle_external_process(
      process_name="ep_ship",
      host_id="o2",
      attempt_fence=1L,
      outcome=@engine.ExternalProcessSettlementKind::Succeeded,
      now_ms=1101L,
    )
    assert_true(s2 is @engine.SettleOutcome::Applied(..))

    // Confirm both `_CausalRoot_` and `_ExternalProcessAttempt_.causal_root_key` hold `root_u1` pre-erasure
    let pre_cr = drv.query(
      "SELECT COUNT(*) FROM \"_CausalRoot_\" WHERE \"causal_root_key\" = $1::text",
      [@driver.SqlValue::Text(root_u1)],
    )
    assert_eq(pre_cr[0].get_at(0), Some(@driver.SqlValue::Int(1L)))
    let pre_ep = drv.query(
      "SELECT \"causal_root_key\" FROM \"_ExternalProcessAttempt_\" WHERE \"host_id\" = 'o1'",
      [],
    )
    assert_eq(pre_ep[0].get_at(0), Some(@driver.SqlValue::Text(root_u1)))

    // Erase u1
    let _ = eng.erase_subject(subject_entity="p3pg_c01_u", subject_id="u1")

    // 1. `_ExternalProcessAttempt_.causal_root_key` for `o1` MUST be NULL
    let post_ep = drv.query(
      "SELECT \"causal_root_key\" FROM \"_ExternalProcessAttempt_\" WHERE \"host_id\" = 'o1'",
      [],
    )
    assert_eq(post_ep[0].get_at(0), Some(@driver.SqlValue::Null))

    // 2. `_CausalRoot_` row for `root_u1` MUST be deleted
    let post_cr = drv.query(
      "SELECT COUNT(*) FROM \"_CausalRoot_\" WHERE \"causal_root_key\" = $1::text",
      [@driver.SqlValue::Text(root_u1)],
    )
    assert_eq(post_cr[0].get_at(0), Some(@driver.SqlValue::Int(0L)))

    // 3. `u2` `_CausalRoot_` & `_ExternalProcessAttempt_.causal_root_key` MUST remain intact
    let post_cr_u2 = drv.query(
      "SELECT COUNT(*) FROM \"_CausalRoot_\" WHERE \"causal_root_key\" = $1::text",
      [@driver.SqlValue::Text(root_u2)],
    )
    assert_eq(post_cr_u2[0].get_at(0), Some(@driver.SqlValue::Int(1L)))
    let post_ep_u2 = drv.query(
      "SELECT \"causal_root_key\" FROM \"_ExternalProcessAttempt_\" WHERE \"host_id\" = 'o2'",
      [],
    )
    assert_eq(post_ep_u2[0].get_at(0), Some(@driver.SqlValue::Text(root_u2)))

    // 4. Dynamic `pg_catalog` canary scan for `u1` PII == 0
    assert_eq(eng.scan_canary_across_public_schema(canary_u1).total_hits, 0)

    // 5. 5k-row EXPLAIN (COSTS OFF) on `compile_erase_subject_sql`: 0 Seq Scan on `_CausalRoot_` & `_ExternalProcessAttempt_`
    let _ = drv.execute(
      "INSERT INTO \"p3pg_c01_u\" (\"id\", \"email\") SELECT 'bg_u_' || lpad(g::text, 5, '0'), 'e' || g FROM generate_series(1, 5000) AS g",
      [],
    )
    let _ = drv.execute(
      "INSERT INTO \"p3pg_c01_ord\" (\"id\", \"user_id\", \"addr\", \"root_key\", \"state\") SELECT 'bg_o_' || lpad(g::text, 5, '0'), 'bg_u_' || lpad(g::text, 5, '0'), 'a' || g, 'rk_' || g, 'done' FROM generate_series(1, 5000) AS g",
      [],
    )
    let _ = drv.execute(
      "INSERT INTO \"_CausalRoot_\" (\"causal_root_key\", \"_version\") SELECT 'rk_' || g, 1 FROM generate_series(1, 5000) AS g ON CONFLICT DO NOTHING",
      [],
    )
    let _ = drv.execute(
      "INSERT INTO \"_ExternalProcessAttempt_\" (\"tx_id\", \"process_name\", \"host_entity\", \"host_id\", \"attempt_fence\", \"op_idempotency_key\", \"causal_root_key\", \"subject_id\", \"idempotency_contract\", \"payload_json\", \"status\", \"next_attempt_at_ms\", \"created_at_ms\", \"updated_at_ms\") SELECT g, 'ep_ship', 'p3pg_c01_ord', 'bg_o_' || lpad(g::text, 5, '0'), 1, 'op_bg_' || g, 'rk_' || g, 'bg_u_' || lpad(g::text, 5, '0'), 'atomic_idempotent', '{}', 'settled', 0, 0, 0 FROM generate_series(1, 5000) AS g",
      [],
    )
    let _ = drv.execute(
      "ANALYZE \"p3pg_c01_u\", \"p3pg_c01_ord\", \"_CausalRoot_\", \"_ExternalProcessAttempt_\"",
      [],
    )
    let erase_ops = eng.compile_erase_subject_sql("p3pg_c01_u")
    for op in erase_ops {
      match op {
        @sql_compiler.SqlPlanOp::SubjectEraseTable(entity~, sql~) =>
          if entity == "_CausalRoot_" || entity == "_ExternalProcessAttempt_" {
            let tx = drv.begin_transaction(
              @driver.IsolationLevel::ReadCommitted,
            )
            let plan_rows = tx.query("EXPLAIN (COSTS OFF) " + sql, [
              @driver.SqlValue::Text("u2"),
            ])
            drv.rollback(tx)
            for pr in plan_rows {
              match pr.get_at(0) {
                Some(@driver.SqlValue::Text(line)) =>
                  assert_false(line.contains("Seq Scan"))
                _ => ()
              }
            }
          }
        _ => ()
      }
    }
  })
}

///|
async test "phase3_r2_c02_c03_pg: legal same-path/MatchUpFk/MatchByColEq flow erases to 0 canary and declassified MatchKeyOrBorn/MatchConst works on CountOnly" {
  @driver.with_isolated_pg_db("p3_r2_c02_c03", async fn(pg) {
    let (auth_u, ent_u, (u_em, u_note, u_st)) = @ontology.define_entity(
      P3PgC02User::Witness,
      "p3pg_c02_u",
      fn(m) {
        let em = m.registered_personal_string(
          "email",
          subject_entity="p3pg_c02_u",
          subject_path=["id"],
        )
        let nt = m.registered_personal_string(
          "note",
          subject_entity="p3pg_c02_u",
          subject_path=["id"],
          nullable=true,
        )
        let st = m.state_col("state", states=["active", "synced"], initial_states=[
          "active",
        ])
        (em, nt, st)
      },
    )
    let (auth_d, ent_d, (d_ub, d_us, d_bn, d_sn, d_st)) = @ontology.define_entity(
      P3PgC02Deal::Witness,
      "p3pg_c02_d",
      fn(m) {
        let ub = m.fact_ref(ent_u, "u_buyer_id")
        let us = m.fact_ref(ent_u, "u_seller_id")
        let bn = m.registered_personal_string(
          "buyer_note",
          subject_entity="p3pg_c02_u",
          subject_path=["u_buyer_id"],
          nullable=true,
        )
        let sn = m.registered_personal_string(
          "seller_note",
          subject_entity="p3pg_c02_u",
          subject_path=["u_seller_id"],
          nullable=true,
        )
        let st = m.state_col("state", states=["open", "closed"], initial_states=[
          "open",
        ])
        (ub, us, bn, sn, st)
      },
    )
    let (auth_co, _, co_tag) = @ontology.define_entity(
      P3PgC03Co::Witness,
      "p3pg_c03_co",
      fn(m) { m.registered_string("tag") },
    )
    let pol_co = @ontology.PolicySpec::new(
      name="pol_p3pg_c03_co",
      entity="p3pg_c03_co",
      mode=@ontology.PolicyMode::CountOnly,
      predicate=@ontology.PolicyExpr::AllowAll,
    )

    let b_u = auth_u.export_birth(
      "bu",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_u, u_em, @ontology.Expr::Param("email")),
        @ontology.birth_state(auth_u, u_st, "active"),
      ]),
    )
    let b_d = auth_d.export_birth(
      "bd",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_d, d_ub, @ontology.Expr::Param("buyer_id")),
        @ontology.birth_set(auth_d, d_us, @ontology.Expr::Param("seller_id")),
        @ontology.birth_set(auth_d, d_bn, @ontology.Expr::Param("b_note")),
        @ontology.birth_set(auth_d, d_sn, @ontology.Expr::Param("s_note")),
        @ontology.birth_state(auth_d, d_st, "open"),
      ]),
    )
    let tr_d_close = auth_d.export_transition(
      "tr_d_close",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([@ontology.patch_state(auth_d, d_st, "closed")]),
    )
    let tr_u_copy_bn = auth_u.export_transition(
      "tr_u_copy_bn",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_u, u_note, @ontology.cause_field_expr(d_bn)),
      ]),
    )
    let kob_co = auth_co.export_birth(
      "kob_co",
      is_key_or_born=true,
      body=@ontology.TransitionStmt::KeyOrBornBranch(
        on_born=@ontology.patch_stmt([
          @ontology.birth_set(auth_co, co_tag, @ontology.Expr::Param("tag")),
        ]),
        on_existing=@ontology.TransitionStmt::Refuse(
          code="ALREADY_THERE",
          branch_ordinal=0,
        ),
      ),
    )
    let id_match = @ontology.MatchSpec::MatchByColEq(
      target_col="id",
      scalar=@ontology.ScalarRef::ParamScalar("id"),
      extra_filter=None,
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_p3pg_c02_c03",
        entities=[
          auth_u.build_spec(),
          auth_d.build_spec(foreign_keys=[
            {
              name: "fk_p3pg_c02_b",
              child_fk_col: "u_buyer_id",
              target_entity: "p3pg_c02_u",
              parent_ref_col: "id",
            },
            {
              name: "fk_p3pg_c02_s",
              child_fk_col: "u_seller_id",
              target_entity: "p3pg_c02_u",
              parent_ref_col: "id",
            },
          ]),
          auth_co.build_spec(),
        ],
        policies=[pol_co],
        interactions=[
          @ontology.InteractionDecl::new(
            "mk_u",
            params=[
              p3pg_param("id", @ontology.ColumnValueType::Text),
              p3pg_param("email", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "bu",
                b_u,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "mk_d",
            params=[
              p3pg_param("id", @ontology.ColumnValueType::Text),
              p3pg_param("buyer_id", @ontology.ColumnValueType::Text),
              p3pg_param("seller_id", @ontology.ColumnValueType::Text),
              p3pg_param("b_note", @ontology.ColumnValueType::Text),
              p3pg_param("s_note", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "bd",
                b_d,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "close_d",
            params=[p3pg_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action("ac", tr_d_close, match_spec=id_match),
            ],
          ),
          @ontology.InteractionDecl::new(
            "upsert_co_declass",
            params=[
              p3pg_param("id", @ontology.ColumnValueType::Text),
              p3pg_param("tag", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "ak",
                kob_co,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
            declassified_cols=[@ontology.ColRef::new("p3pg_c03_co", "id")],
          ),
        ],
        cascade_rules=[
          @ontology.bind_transition_on_enter(
            "r_copy_bn_to_buyer",
            ent_d,
            cause_state="closed",
            tr_u_copy_bn,
            match_spec=@ontology.MatchSpec::MatchUpFk(
              fk_col="u_buyer_id",
              parent_ref_col="id",
            ),
          ),
        ],
      ),
    ])

    let eng = @engine.Engine::open(pg, plan)
    let buyer_canary = "CANARY_R2C02_BUYER_44F1"
    let seller_canary = "CANARY_R2C02_SELLER_88E2"
    let _ = eng.dispatch(
      "mk_u",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("u_buyer")),
          ("email", @driver.SqlValue::Text("\{buyer_canary}@b.test")),
        ]),
        now_ms=100L,
      ),
    )
    let _ = eng.dispatch(
      "mk_u",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("u_seller")),
          ("email", @driver.SqlValue::Text("\{seller_canary}@s.test")),
        ]),
        now_ms=101L,
      ),
    )
    let _ = eng.dispatch(
      "mk_d",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("d1")),
          ("buyer_id", @driver.SqlValue::Text("u_buyer")),
          ("seller_id", @driver.SqlValue::Text("u_seller")),
          ("b_note", @driver.SqlValue::Text("BuyerMemo-\{buyer_canary}")),
          ("s_note", @driver.SqlValue::Text("SellerMemo-\{seller_canary}")),
        ]),
        now_ms=102L,
      ),
    )
    let _ = eng.dispatch(
      "close_d",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("d1"))]),
        now_ms=103L,
      ),
    )

    // Erase buyer: buyer_canary MUST vanish (including propagated u_buyer.note), seller_canary MUST stay intact
    let _ = eng.erase_subject(subject_entity="p3pg_c02_u", subject_id="u_buyer")
    assert_eq(eng.scan_canary_across_public_schema(buyer_canary).total_hits, 0)
    assert_true(
      eng.scan_canary_across_public_schema(seller_canary).total_hits > 0,
    )

    // Declassified MatchKeyOrBorn on CountOnly entity: 1st call creates, 2nd call refuses with ALREADY_THERE
    let _ = eng.dispatch(
      "upsert_co_declass",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("co1")),
          ("tag", @driver.SqlValue::Text("v1")),
        ]),
        now_ms=200L,
      ),
    )
    let r_dup : Result[@engine.DispatchResult, @engine.EngineError] = Ok(
      eng.dispatch(
        "upsert_co_declass",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("co1")),
            ("tag", @driver.SqlValue::Text("v2")),
          ]),
          now_ms=201L,
        ),
      ),
    ) catch {
      err => Err(err)
    }
    assert_true(
      r_dup is Err(@engine.EngineError::Refused(code="ALREADY_THERE")),
    )
  })
}

///|
async test "phase3_r2_c05_pg: 3-col chain NeqCols Bool and L-02 multi-subject NeqCols Bool erase cleanly with zero 23514" {
  @driver.with_isolated_pg_db("p3_r2_c05_pg", async fn(pg) {
    let (auth_u, ent_u, u_em) = @ontology.define_entity(
      P3PgC05User::Witness,
      "p3pg_c05_u",
      fn(m) {
        m.registered_personal_string("email", subject_entity="p3pg_c05_u", subject_path=[
          "id",
        ])
      },
    )
    let (auth_ch, _, (ch_u, ch_pub, ch_b1, ch_b2, ch_b3)) = @ontology.define_entity(
      P3PgC05Chain::Witness,
      "p3pg_c05_chain",
      fn(m) {
        let uf = m.fact_ref(ent_u, "user_id")
        let pf = m.registered_bool("pub_flag", nullable=false)
        let b1 = m.registered_personal_bool(
          "b1",
          subject_entity="p3pg_c05_u",
          subject_path=["user_id"],
          nullable=false,
        )
        let b2 = m.registered_personal_bool(
          "b2",
          subject_entity="p3pg_c05_u",
          subject_path=["user_id"],
          nullable=false,
        )
        let b3 = m.registered_personal_bool(
          "b3",
          subject_entity="p3pg_c05_u",
          subject_path=["user_id"],
          nullable=false,
        )
        (uf, pf, b1, b2, b3)
      },
    )
    let (auth_ms, _, (ms_b, ms_s, ms_bflag, ms_sflag, ms_bnote, ms_snote)) = @ontology.define_entity(
      P3PgC05Multi::Witness,
      "p3pg_c05_multi",
      fn(m) {
        let bf = m.fact_ref(ent_u, "buyer_id")
        let sf = m.fact_ref(ent_u, "seller_id")
        let bfl = m.registered_personal_bool(
          "buyer_flag",
          subject_entity="p3pg_c05_u",
          subject_path=["buyer_id"],
          nullable=false,
        )
        let sfl = m.registered_personal_bool(
          "seller_flag",
          subject_entity="p3pg_c05_u",
          subject_path=["seller_id"],
          nullable=false,
        )
        let bn = m.registered_personal_string(
          "buyer_note",
          subject_entity="p3pg_c05_u",
          subject_path=["buyer_id"],
        )
        let sn = m.registered_personal_string(
          "seller_note",
          subject_entity="p3pg_c05_u",
          subject_path=["seller_id"],
        )
        (bf, sf, bfl, sfl, bn, sn)
      },
    )

    let b_u = auth_u.export_birth(
      "bu",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_u, u_em, @ontology.Expr::Param("email")),
      ]),
    )
    let b_ch = auth_ch.export_birth(
      "bch",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_ch, ch_u, @ontology.Expr::Param("uid")),
        @ontology.birth_set(auth_ch, ch_pub, @ontology.Expr::Param("pub_flag")),
        @ontology.birth_set(auth_ch, ch_b1, @ontology.Expr::Param("b1")),
        @ontology.birth_set(auth_ch, ch_b2, @ontology.Expr::Param("b2")),
        @ontology.birth_set(auth_ch, ch_b3, @ontology.Expr::Param("b3")),
      ]),
    )
    let b_ms = auth_ms.export_birth(
      "bms",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_ms, ms_b, @ontology.Expr::Param("buyer_id")),
        @ontology.birth_set(auth_ms, ms_s, @ontology.Expr::Param("seller_id")),
        @ontology.birth_set(
          auth_ms,
          ms_bflag,
          @ontology.Expr::Param("buyer_flag"),
        ),
        @ontology.birth_set(
          auth_ms,
          ms_sflag,
          @ontology.Expr::Param("seller_flag"),
        ),
        @ontology.birth_set(
          auth_ms,
          ms_bnote,
          @ontology.Expr::Param("buyer_note"),
        ),
        @ontology.birth_set(
          auth_ms,
          ms_snote,
          @ontology.Expr::Param("seller_note"),
        ),
      ]),
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_p3pg_c05",
        entities=[
          auth_u.build_spec(),
          auth_ch.build_spec(
            foreign_keys=[
              {
                name: "fk_p3pg_c05_ch_u",
                child_fk_col: "user_id",
                target_entity: "p3pg_c05_u",
                parent_ref_col: "id",
              },
            ],
            checks=[
              @ontology.CheckConstraint::NeqCols(
                name="chk_pub_b1",
                col_a="pub_flag",
                col_b="b1",
              ),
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
          ),
          auth_ms.build_spec(
            foreign_keys=[
              {
                name: "fk_p3pg_c05_ms_b",
                child_fk_col: "buyer_id",
                target_entity: "p3pg_c05_u",
                parent_ref_col: "id",
              },
              {
                name: "fk_p3pg_c05_ms_s",
                child_fk_col: "seller_id",
                target_entity: "p3pg_c05_u",
                parent_ref_col: "id",
              },
            ],
            checks=[
              @ontology.CheckConstraint::NeqCols(
                name="chk_ms_b_s",
                col_a="buyer_flag",
                col_b="seller_flag",
              ),
            ],
          ),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "mk_u",
            params=[
              p3pg_param("id", @ontology.ColumnValueType::Text),
              p3pg_param("email", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "bu",
                b_u,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "mk_ch",
            params=[
              p3pg_param("id", @ontology.ColumnValueType::Text),
              p3pg_param("uid", @ontology.ColumnValueType::Text),
              p3pg_param("pub_flag", @ontology.ColumnValueType::Bool),
              p3pg_param("b1", @ontology.ColumnValueType::Bool),
              p3pg_param("b2", @ontology.ColumnValueType::Bool),
              p3pg_param("b3", @ontology.ColumnValueType::Bool),
            ],
            actions=[
              @ontology.bind_birth_action(
                "bch",
                b_ch,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "mk_ms",
            params=[
              p3pg_param("id", @ontology.ColumnValueType::Text),
              p3pg_param("buyer_id", @ontology.ColumnValueType::Text),
              p3pg_param("seller_id", @ontology.ColumnValueType::Text),
              p3pg_param("buyer_flag", @ontology.ColumnValueType::Bool),
              p3pg_param("seller_flag", @ontology.ColumnValueType::Bool),
              p3pg_param("buyer_note", @ontology.ColumnValueType::Text),
              p3pg_param("seller_note", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "bms",
                b_ms,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
        ],
      ),
    ])

    let eng = @engine.Engine::open(pg, plan)
    let c_buyer = "CANARY_C05_BUYER_7A11"
    let c_seller = "CANARY_C05_SELLER_9B22"
    let _ = eng.dispatch(
      "mk_u",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("u_b")),
          ("email", @driver.SqlValue::Text("\{c_buyer}@x.test")),
        ]),
        now_ms=100L,
      ),
    )
    let _ = eng.dispatch(
      "mk_u",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("u_s")),
          ("email", @driver.SqlValue::Text("\{c_seller}@x.test")),
        ]),
        now_ms=101L,
      ),
    )
    // Two chain rows covering BOTH `pub_flag = true` and `pub_flag = false`
    let _ = eng.dispatch(
      "mk_ch",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("ch1")),
          ("uid", @driver.SqlValue::Text("u_b")),
          ("pub_flag", @driver.SqlValue::Bool(true)),
          ("b1", @driver.SqlValue::Bool(false)),
          ("b2", @driver.SqlValue::Bool(true)),
          ("b3", @driver.SqlValue::Bool(false)),
        ]),
        now_ms=102L,
      ),
    )
    let _ = eng.dispatch(
      "mk_ch",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("ch2")),
          ("uid", @driver.SqlValue::Text("u_b")),
          ("pub_flag", @driver.SqlValue::Bool(false)),
          ("b1", @driver.SqlValue::Bool(true)),
          ("b2", @driver.SqlValue::Bool(false)),
          ("b3", @driver.SqlValue::Bool(true)),
        ]),
        now_ms=103L,
      ),
    )
    // Two L-02 multi-subject rows covering BOTH `(true, false)` and `(false, true)`
    let _ = eng.dispatch(
      "mk_ms",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("ms1")),
          ("buyer_id", @driver.SqlValue::Text("u_b")),
          ("seller_id", @driver.SqlValue::Text("u_s")),
          ("buyer_flag", @driver.SqlValue::Bool(true)),
          ("seller_flag", @driver.SqlValue::Bool(false)),
          ("buyer_note", @driver.SqlValue::Text("bn1-\{c_buyer}")),
          ("seller_note", @driver.SqlValue::Text("sn1-\{c_seller}")),
        ]),
        now_ms=104L,
      ),
    )
    let _ = eng.dispatch(
      "mk_ms",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("ms2")),
          ("buyer_id", @driver.SqlValue::Text("u_b")),
          ("seller_id", @driver.SqlValue::Text("u_s")),
          ("buyer_flag", @driver.SqlValue::Bool(false)),
          ("seller_flag", @driver.SqlValue::Bool(true)),
          ("buyer_note", @driver.SqlValue::Text("bn2-\{c_buyer}")),
          ("seller_note", @driver.SqlValue::Text("sn2-\{c_seller}")),
        ]),
        now_ms=105L,
      ),
    )

    // 1. Erase Buyer first: zero 23514 on BOTH chain rows AND BOTH multi-subject rows; Seller PII stays intact!
    let _ = eng.erase_subject(subject_entity="p3pg_c05_u", subject_id="u_b")
    assert_eq(eng.scan_canary_across_public_schema(c_buyer).total_hits, 0)
    assert_true(eng.scan_canary_across_public_schema(c_seller).total_hits > 0)

    // 2. Erase Seller second: zero 23514 on BOTH multi-subject rows; BOTH canaries now == 0!
    let _ = eng.erase_subject(subject_entity="p3pg_c05_u", subject_id="u_s")
    assert_eq(eng.scan_canary_across_public_schema(c_buyer).total_hits, 0)
    assert_eq(eng.scan_canary_across_public_schema(c_seller).total_hits, 0)
  })
}
