///|
/// Phase 3 `M-01 / S1.1` real PostgreSQL 18.7 concurrent deadlock & lock-footprint regression tests:
/// - `R2-B-01`: Step 1c `reverify_caller_in_tx && caller_policy` locking entity `E[CallerId]` while
///   Layer 0 updates `E[Param("dst")]` (`p == t`); concurrent `u2->u1` vs `u1->u2` MUST yield `deadlocks == 0`.
/// - `R2-B-02` (Case 1): Layer 0 updates `Acct[src]` and Layer 1 cascades via `MatchUpFk(peer_id)`
///   to `Acct[peer]`; concurrent `a2->a1` vs `a1->a2` MUST yield `deadlocks == 0`.
/// - `R2-B-02` (Case 2): Layer 0 reads `EntityCol(Acct2, acct_id)` (locked in Mode D `load_s0_snapshot_in_tx`)
///   and Layer 1 births `Entry(peer_acct_id)` triggering IVM on `Acct2[peer_acct_id]`; concurrent
///   `j1(a2->a1)` vs `j2(a1->a2)` MUST yield `deadlocks == 0`.
/// - `R2-A-04`: `GateDecl.predicate` reading `EntityCol("r2a04_vault", ...)` with Step 1c `caller_policy`
///   locking `"r2a04_vault"` uses `FOR NO KEY UPDATE` (never `FOR SHARE` upgrade) and enforces gate + erasure gate.

///|
priv enum P3R2B01User {
  Witness
}

///|
priv enum P3R2B02Acct {
  Witness
}

///|
priv enum P3R2B02Acct2 {
  Witness
}

///|
priv enum P3R2B02Job {
  Witness
}

///|
priv enum P3R2B02Entry {
  Witness
}

///|
priv enum P3R2A04Subj {
  Witness
}

///|
priv enum P3R2A04Vault {
  Witness
}

///|
priv enum P3R2A04Item {
  Witness
}

///|
async test "phase3_r2_b01_pg: Step 1c caller_policy same-table lock (p == t) concurrent u2->u1 vs u1->u2 yields 0 deadlocks" {
  @driver.with_isolated_pg_db("p3_r2_b01", max_connections=6, async fn(pg_raw) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let (auth_u, _ent_u, (u_active, u_bal)) = @ontology.define_entity(
      P3R2B01User::Witness,
      "r2b01_user",
      fn(m) { (m.registered_bool("active"), m.registered_int("bal")) },
    )
    let b_u = auth_u.export_birth(
      "b_u",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_u, u_active, @ontology.Expr::LitBool(true)),
        @ontology.birth_set(auth_u, u_bal, @ontology.Expr::LitInt(100L)),
      ]),
    )
    let t_credit = auth_u.export_transition(
      "t_credit",
      body=@ontology.patch_stmt([
        @ontology.patch_add(auth_u, u_bal, @ontology.Expr::LitInt(10L)),
      ]),
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new("p3_r2_b01", entities=[auth_u.build_spec()], interactions=[
        @ontology.InteractionDecl::new(
          "seed_u",
          params=[deact_param("uid", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_birth_action(
              "mk_u",
              b_u,
              id_expr=@ontology.Expr::Param("uid"),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "credit_peer",
          reverify_caller_in_tx=true,
          params=[deact_param("dst_id", @ontology.ColumnValueType::Text)],
          caller_policy=Some(
            @ontology.PolicyExpr::Predicate(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.Expr::EntityCol(
                  entity="r2b01_user",
                  row_id_expr=@ontology.Expr::CallerId,
                  col="active",
                ),
                @ontology.Expr::LitBool(true),
              ),
            ),
          ),
          actions=[
            @ontology.bind_action(
              "do_credit",
              t_credit,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("dst_id"),
                extra_filter=None,
              ),
            ),
          ],
        ),
      ]),
    ])

    assert_eq(
      plan.interaction("credit_peer").unwrap().required_scc_gates.length(),
      1,
    )
    let eng = @engine.Engine::open(pg, plan, max_retries=1)
    for uid in ["u1", "u2"] {
      let _ = eng.dispatch(
        "seed_u",
        input=@engine.DispatchInput::new(
          params=Map([("uid", @driver.SqlValue::Text(uid))]),
        ),
      )
    }

    // Both transactions pause right after Step 1c OrderedLateralLock locks CallerId (`u2` / `u1`),
    // before Layer 0 updates the peer (`u1` / `u2`). Without an AdvisorySccGate on `r2b01_user`,
    // PG 18.7 deterministically hits 40P01 deadlock.
    let delay_drv : B06DelayDriver = {
      inner: pg,
      trigger_substr: "FOR NO KEY UPDATE",
      sleep_sec: "0.20",
      tx_fired: Map([]),
    }
    let delay_as_drv : &@driver.DatabaseDriver = delay_drv
    let eng_conc = @engine.Engine::new(delay_as_drv, plan, max_retries=8)

    let dl_before = c46_pg_deadlocks(pg)
    let mut err1 : String? = None
    let mut err2 : String? = None

    @async.with_task_group(fn(group) {
      group.spawn_bg(async fn() {
        let r : Result[@engine.DispatchResult, @engine.EngineError] = Ok(
          eng_conc.dispatch(
            "credit_peer",
            input=@engine.DispatchInput::new(
              caller_id=Some("u2"),
              params=Map([("dst_id", @driver.SqlValue::Text("u1"))]),
            ),
          ),
        ) catch {
          e => Err(e)
        }
        match r {
          Ok(_) => ()
          Err(e) => err1 = Some(Show::to_string(e))
        }
      })
      group.spawn_bg(async fn() {
        let r : Result[@engine.DispatchResult, @engine.EngineError] = Ok(
          eng_conc.dispatch(
            "credit_peer",
            input=@engine.DispatchInput::new(
              caller_id=Some("u1"),
              params=Map([("dst_id", @driver.SqlValue::Text("u2"))]),
            ),
          ),
        ) catch {
          e => Err(e)
        }
        match r {
          Ok(_) => ()
          Err(e) => err2 = Some(Show::to_string(e))
        }
      })
    })

    let dl_delta = c46_pg_deadlocks(pg) - dl_before
    if err1 is Some(e) {
      fail("R2-B-01 u2->u1 failed (deadlocks_delta=\{dl_delta}): \{e}")
    }
    if err2 is Some(e) {
      fail("R2-B-01 u1->u2 failed (deadlocks_delta=\{dl_delta}): \{e}")
    }
    assert_eq(dl_delta, 0L)
    let rows = eng.read_table("r2b01_user")
    assert_eq(deact_row_int(deact_find_row(rows, "u1"), "bal"), 110L)
    assert_eq(deact_row_int(deact_find_row(rows, "u2"), "bal"), 110L)
  })
}

///|
async test "phase3_r2_b02_pg_self_cascade: Layer 0 Acct[src] -> Layer 1 MatchUpFk(peer_id) Acct[peer] concurrent a2->a1 vs a1->a2 yields 0 deadlocks" {
  @driver.with_isolated_pg_db("p3_r2_b02_a", max_connections=6, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let (auth_a, ent_a, (a_peer, a_st, a_bal)) = @ontology.define_entity(
      P3R2B02Acct::Witness,
      "r2b02_acct",
      fn(m) {
        (
          m.fact_string("peer_id"),
          m.state_col("state", states=["idle", "sending"], initial_states=[
            "idle",
          ]),
          m.registered_int("bal"),
        )
      },
    )
    let b_a = auth_a.export_birth(
      "b_a",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_a, a_peer, @ontology.Expr::Param("peer_id")),
        @ontology.birth_state(auth_a, a_st, "idle"),
        @ontology.birth_set(auth_a, a_bal, @ontology.Expr::LitInt(100L)),
      ]),
    )
    let t_send = auth_a.export_transition(
      "t_send",
      from_states=Some(["idle"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_a, a_st, "sending"),
        @ontology.patch_add(auth_a, a_bal, @ontology.Expr::LitInt(-10L)),
      ]),
    )
    let t_recv = auth_a.export_transition(
      "t_recv",
      body=@ontology.patch_stmt([
        @ontology.patch_add(auth_a, a_bal, @ontology.Expr::LitInt(10L)),
      ]),
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "p3_r2_b02_a",
        entities=[auth_a.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new(
            "seed_a",
            params=[
              deact_param("aid", @ontology.ColumnValueType::Text),
              deact_param("peer_id", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "mk_a",
                b_a,
                id_expr=@ontology.Expr::Param("aid"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "send_peer",
            params=[deact_param("src_id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "do_send",
                t_send,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("src_id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
        ],
        cascade_rules=[
          @ontology.bind_transition_on_enter(
            "r_credit_peer",
            ent_a,
            cause_state="sending",
            t_recv,
            match_spec=@ontology.MatchSpec::MatchUpFk(
              fk_col="peer_id",
              parent_ref_col="id",
            ),
          ),
        ],
      ),
    ])

    assert_eq(
      plan.interaction("send_peer").unwrap().required_scc_gates.length(),
      1,
    )
    let eng = @engine.Engine::open(pg, plan, max_retries=1)
    let _ = eng.dispatch(
      "seed_a",
      input=@engine.DispatchInput::new(
        params=Map([
          ("aid", @driver.SqlValue::Text("a1")),
          ("peer_id", @driver.SqlValue::Text("a2")),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "seed_a",
      input=@engine.DispatchInput::new(
        params=Map([
          ("aid", @driver.SqlValue::Text("a2")),
          ("peer_id", @driver.SqlValue::Text("a1")),
        ]),
      ),
    )

    // Both transactions pause right after Layer 0 UPDATE locks `a2` / `a1`, before Layer 1
    // cascades to `a1` / `a2` via MatchUpFk(peer_id). Without AdvisorySccGate, PG hits 40P01!
    let delay_drv : B06DelayDriver = {
      inner: pg,
      trigger_substr: "UPDATE \"r2b02_acct\"",
      sleep_sec: "0.20",
      tx_fired: Map([]),
    }
    let delay_as_drv : &@driver.DatabaseDriver = delay_drv
    let eng_conc = @engine.Engine::new(delay_as_drv, plan, max_retries=8)

    let dl_before = c46_pg_deadlocks(pg)
    let mut err1 : String? = None
    let mut err2 : String? = None

    @async.with_task_group(fn(group) {
      group.spawn_bg(async fn() {
        let r : Result[@engine.DispatchResult, @engine.EngineError] = Ok(
          eng_conc.dispatch(
            "send_peer",
            input=@engine.DispatchInput::new(
              params=Map([("src_id", @driver.SqlValue::Text("a2"))]),
            ),
          ),
        ) catch {
          e => Err(e)
        }
        match r {
          Ok(_) => ()
          Err(e) => err1 = Some(Show::to_string(e))
        }
      })
      group.spawn_bg(async fn() {
        let r : Result[@engine.DispatchResult, @engine.EngineError] = Ok(
          eng_conc.dispatch(
            "send_peer",
            input=@engine.DispatchInput::new(
              params=Map([("src_id", @driver.SqlValue::Text("a1"))]),
            ),
          ),
        ) catch {
          e => Err(e)
        }
        match r {
          Ok(_) => ()
          Err(e) => err2 = Some(Show::to_string(e))
        }
      })
    })

    let dl_delta = c46_pg_deadlocks(pg) - dl_before
    if err1 is Some(e) {
      fail("R2-B-02 a2->a1 failed (deadlocks_delta=\{dl_delta}): \{e}")
    }
    if err2 is Some(e) {
      fail("R2-B-02 a1->a2 failed (deadlocks_delta=\{dl_delta}): \{e}")
    }
    assert_eq(dl_delta, 0L)
    let rows = eng.read_table("r2b02_acct")
    assert_eq(deact_row_int(deact_find_row(rows, "a1"), "bal"), 100L)
    assert_eq(deact_row_int(deact_find_row(rows, "a2"), "bal"), 100L)
  })
}

///|
async test "phase3_r2_b02_pg_cross_layer_ivm: Layer 0 EntityCol(Acct2[a]) + Layer 1 Entry->IVM(Acct2[b]) concurrent j1(a2->a1) vs j2(a1->a2) yields 0 deadlocks" {
  @driver.with_isolated_pg_db("p3_r2_b02_b", max_connections=6, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let (auth_ac, ent_ac, ac_bal) = @ontology.define_entity(
      P3R2B02Acct2::Witness,
      "r2b02_acct2",
      fn(m) { m.derived_int("bal") },
    )
    let (auth_job, ent_job, (job_a1, job_a2, job_st, job_snap)) = @ontology.define_entity(
      P3R2B02Job::Witness,
      "r2b02_job",
      fn(m) {
        (
          m.fact_ref(ent_ac, "acct_id"),
          m.fact_ref(ent_ac, "peer_acct_id"),
          m.state_col("state", states=["open", "run"], initial_states=["open"]),
          m.registered_int("snap_bal"),
        )
      },
    )
    let (auth_ent, _ent_ent, (ent_acct, ent_amt)) = @ontology.define_entity(
      P3R2B02Entry::Witness,
      "r2b02_entry",
      fn(m) { (m.fact_ref(ent_ac, "acct_id"), m.fact_int("amt")) },
    )
    let b_ac = auth_ac.export_birth("b_ac", body=@ontology.patch_stmt([]))
    let b_job = auth_job.export_birth(
      "b_job",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_job, job_a1, @ontology.Expr::Param("a1")),
        @ontology.birth_set(auth_job, job_a2, @ontology.Expr::Param("a2")),
        @ontology.birth_state(auth_job, job_st, "open"),
        @ontology.birth_set(auth_job, job_snap, @ontology.Expr::LitInt(0L)),
      ]),
    )
    let t_run = auth_job.export_transition(
      "t_run",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_job, job_st, "run"),
        @ontology.patch_set(
          auth_job,
          job_snap,
          @ontology.Expr::EntityCol(
            entity="r2b02_acct2",
            row_id_expr=@ontology.field_expr(job_a1),
            col="bal",
          ),
        ),
      ]),
    )
    let t_run_bump = auth_job.export_transition(
      "t_run_bump",
      body=@ontology.patch_stmt([
        @ontology.patch_add(auth_job, job_snap, @ontology.Expr::LitInt(1L)),
      ]),
    )
    let b_entry = auth_ent.export_birth(
      "b_entry",
      body=@ontology.patch_stmt([
        @ontology.birth_set(
          auth_ent,
          ent_acct,
          @ontology.Expr::CauseCol(entity="r2b02_job", col="peer_acct_id"),
        ),
        @ontology.birth_set(auth_ent, ent_amt, @ontology.Expr::LitInt(10L)),
      ]),
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "p3_r2_b02_b",
        entities=[
          auth_ac.build_spec(derived=[
            auth_ac.define_derived(
              ac_bal,
              @ontology.DerivedDef::GroupAggregate(
                source_entity="r2b02_entry",
                group_by_fks=ReadOnlyArray::from_array([
                  @ontology.FkPair::new("acct_id"),
                ]),
                agg=@ontology.AggOp::Sum(@ontology.field_expr(ent_amt)),
                filter=None,
              ),
            ),
          ]),
          auth_job.build_spec(),
          auth_ent.build_spec(),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "seed_ac",
            params=[deact_param("aid", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_birth_action(
                "mk_ac",
                b_ac,
                id_expr=@ontology.Expr::Param("aid"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "seed_job",
            params=[
              deact_param("jid", @ontology.ColumnValueType::Text),
              deact_param("a1", @ontology.ColumnValueType::Text),
              deact_param("a2", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "mk_job",
                b_job,
                id_expr=@ontology.Expr::Param("jid"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "run_job",
            params=[deact_param("jid", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "do_run",
                t_run,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("jid"),
                  extra_filter=None,
                ),
                order=Some(@ontology.OrderSpec::ConstOrder(1L)),
                binding_ordinal=1,
              ),
              @ontology.bind_action(
                "do_run_bump",
                t_run_bump,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("jid"),
                  extra_filter=None,
                ),
                order=Some(@ontology.OrderSpec::ConstOrder(2L)),
                binding_ordinal=2,
              ),
            ],
          ),
        ],
        cascade_rules=[
          @ontology.bind_birth_on_enter(
            "r_job_to_entry",
            ent_job,
            cause_state="run",
            b_entry,
            id_expr=@ontology.Expr::CausePk,
          ),
        ],
      ),
    ])

    assert_eq(
      plan.interaction("run_job").unwrap().required_scc_gates.length(),
      1,
    )
    let eng = @engine.Engine::open(pg, plan, max_retries=1)
    for aid in ["a1", "a2"] {
      let _ = eng.dispatch(
        "seed_ac",
        input=@engine.DispatchInput::new(
          params=Map([("aid", @driver.SqlValue::Text(aid))]),
        ),
      )
    }
    let _ = eng.dispatch(
      "seed_job",
      input=@engine.DispatchInput::new(
        params=Map([
          ("jid", @driver.SqlValue::Text("j1")),
          ("a1", @driver.SqlValue::Text("a2")),
          ("a2", @driver.SqlValue::Text("a1")),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "seed_job",
      input=@engine.DispatchInput::new(
        params=Map([
          ("jid", @driver.SqlValue::Text("j2")),
          ("a1", @driver.SqlValue::Text("a1")),
          ("a2", @driver.SqlValue::Text("a2")),
        ]),
      ),
    )

    // Layer 0 Mode D locks `r2b02_acct2` (`a2` for j1, `a1` for j2) via `FOR NO KEY UPDATE`.
    // Pause right after that lock before Layer 1 Entry IVM updates `r2b02_acct2` (`a1` for j1, `a2` for j2).
    let delay_drv : B06DelayDriver = {
      inner: pg,
      trigger_substr: "FROM \"r2b02_acct2\"",
      sleep_sec: "0.20",
      tx_fired: Map([]),
    }
    let delay_as_drv : &@driver.DatabaseDriver = delay_drv
    let eng_conc = @engine.Engine::new(delay_as_drv, plan, max_retries=8)

    let dl_before = c46_pg_deadlocks(pg)
    let mut err1 : String? = None
    let mut err2 : String? = None

    @async.with_task_group(fn(group) {
      group.spawn_bg(async fn() {
        let r : Result[@engine.DispatchResult, @engine.EngineError] = Ok(
          eng_conc.dispatch(
            "run_job",
            input=@engine.DispatchInput::new(
              params=Map([("jid", @driver.SqlValue::Text("j1"))]),
            ),
          ),
        ) catch {
          e => Err(e)
        }
        match r {
          Ok(_) => ()
          Err(e) => err1 = Some(Show::to_string(e))
        }
      })
      group.spawn_bg(async fn() {
        let r : Result[@engine.DispatchResult, @engine.EngineError] = Ok(
          eng_conc.dispatch(
            "run_job",
            input=@engine.DispatchInput::new(
              params=Map([("jid", @driver.SqlValue::Text("j2"))]),
            ),
          ),
        ) catch {
          e => Err(e)
        }
        match r {
          Ok(_) => ()
          Err(e) => err2 = Some(Show::to_string(e))
        }
      })
    })

    let dl_delta = c46_pg_deadlocks(pg) - dl_before
    if err1 is Some(e) {
      fail(
        "R2-B-02 cross-layer IVM j1 failed (deadlocks_delta=\{dl_delta}): \{e}",
      )
    }
    if err2 is Some(e) {
      fail(
        "R2-B-02 cross-layer IVM j2 failed (deadlocks_delta=\{dl_delta}): \{e}",
      )
    }
    assert_eq(dl_delta, 0L)
    let rows = eng.read_table("r2b02_acct2")
    assert_eq(deact_row_int(deact_find_row(rows, "a1"), "bal"), 10L)
    assert_eq(deact_row_int(deact_find_row(rows, "a2"), "bal"), 10L)
  })
}

///|
async test "phase3_r2_a04_pg: GateDecl EntityCol target in lock_footprint, Step 1c FOR NO KEY UPDATE, and erasure fairness gate" {
  @driver.with_isolated_pg_db("p3_r2_a04", max_connections=4, async fn(pg_raw) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let (auth_s, ent_s, s_name) = @ontology.define_entity(
      P3R2A04Subj::Witness,
      "r2a04_subj",
      fn(m) {
        m.fact_personal_string("name", subject_entity="r2a04_subj", subject_path=[
          "id",
        ])
      },
    )
    let (auth_v, _ent_v, (v_owner, v_ok, v_note)) = @ontology.define_entity(
      P3R2A04Vault::Witness,
      "r2a04_vault",
      fn(m) {
        (
          m.fact_ref(ent_s, "owner_id"),
          m.registered_bool("ok"),
          m.registered_personal_string("note", subject_entity="r2a04_subj", subject_path=[
            "owner_id",
          ]),
        )
      },
    )
    let (auth_i, _ent_i, (i_st, i_vid)) = @ontology.define_entity(
      P3R2A04Item::Witness,
      "r2a04_item",
      fn(m) {
        (
          m.state_col("state", states=["open", "closed"], initial_states=[
            "open",
          ]),
          m.fact_string("vault_id"),
        )
      },
    )

    let b_s = auth_s.export_birth(
      "b_s",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_s, s_name, @ontology.Expr::LitString("alice")),
      ]),
    )
    let b_v = auth_v.export_birth(
      "b_v",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_v, v_owner, @ontology.Expr::Param("sid")),
        @ontology.birth_set(auth_v, v_ok, @ontology.Expr::Param("ok")),
        @ontology.birth_set(
          auth_v,
          v_note,
          @ontology.Expr::LitString("secret-note"),
        ),
      ]),
    )
    let b_i = auth_i.export_birth(
      "b_i",
      body=@ontology.patch_stmt([
        @ontology.birth_state(auth_i, i_st, "open"),
        @ontology.birth_set(auth_i, i_vid, @ontology.Expr::Param("vid")),
      ]),
    )
    let t_close = auth_i.export_transition(
      "t_close",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([@ontology.patch_state(auth_i, i_st, "closed")]),
    )
    let g_vault = auth_i.define_gate(
      "g_vault_ok",
      entered_state="closed",
      refusal_code="VAULT_NOT_OK",
      predicate=@ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.Expr::EntityCol(
          entity="r2a04_vault",
          row_id_expr=@ontology.field_expr(i_vid),
          col="ok",
        ),
        @ontology.Expr::LitBool(true),
      ),
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "p3_r2_a04",
        entities=[
          auth_s.build_spec(),
          auth_v.build_spec(),
          auth_i.build_spec(gates=[g_vault]),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "seed",
            params=[
              deact_param("sid", @ontology.ColumnValueType::Text),
              deact_param("vid", @ontology.ColumnValueType::Text),
              deact_param("iid", @ontology.ColumnValueType::Text),
              deact_param("ok", @ontology.ColumnValueType::Bool),
            ],
            actions=[
              @ontology.bind_birth_action(
                "mk_s",
                b_s,
                id_expr=@ontology.Expr::Param("sid"),
              ),
              @ontology.bind_birth_action(
                "mk_v",
                b_v,
                id_expr=@ontology.Expr::Param("vid"),
              ),
              @ontology.bind_birth_action(
                "mk_i",
                b_i,
                id_expr=@ontology.Expr::Param("iid"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "close_i",
            reverify_caller_in_tx=true,
            params=[
              deact_param("iid", @ontology.ColumnValueType::Text),
              deact_param("vid", @ontology.ColumnValueType::Text),
            ],
            caller_policy=Some(
              @ontology.PolicyExpr::Predicate(
                @ontology.Expr::Binary(
                  @ontology.BinaryOp::Eq,
                  @ontology.Expr::EntityCol(
                    entity="r2a04_vault",
                    row_id_expr=@ontology.Expr::Param("vid"),
                    col="ok",
                  ),
                  @ontology.Expr::LitBool(true),
                ),
              ),
            ),
            actions=[
              @ontology.bind_action(
                "do_close",
                t_close,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("iid"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
        ],
      ),
    ])

    let ip = plan.interaction("close_i").unwrap()
    assert_true(ip.layers[0].lock_footprint.contains("r2a04_vault"))
    let ep_s = plan.erasure_plan("r2a04_subj").unwrap()
    assert_true(ip.required_erasure_gates.contains(ep_s.erasure_gate_id))

    let eng = @engine.Engine::open(pg, plan, max_retries=1)
    let _ = eng.dispatch(
      "seed",
      input=@engine.DispatchInput::new(
        params=Map([
          ("sid", @driver.SqlValue::Text("s1")),
          ("vid", @driver.SqlValue::Text("v1")),
          ("iid", @driver.SqlValue::Text("i1")),
          ("ok", @driver.SqlValue::Bool(true)),
        ]),
      ),
    )

    // Spy Step 1c SQL to verify `r2a04_vault` is locked directly with `FOR NO KEY UPDATE` (NOT `FOR SHARE`)
    let cap_drv : DeactLiveCaptureDriver = {
      inner: pg,
      captured: [],
      tx_map: Map([]),
    }
    let spy_drv : &@driver.DatabaseDriver = cap_drv
    let eng_spy = @engine.Engine::new(spy_drv, plan, max_retries=1)
    let _ = eng_spy.dispatch(
      "close_i",
      input=@engine.DispatchInput::new(
        caller_id=Some("s1"),
        params=Map([
          ("iid", @driver.SqlValue::Text("i1")),
          ("vid", @driver.SqlValue::Text("v1")),
        ]),
      ),
    )
    let mut saw_no_key_upd = false
    let mut saw_for_share_vault = false
    for entry in cap_drv.captured {
      let s = entry.0
      if s.contains("\"r2a04_vault\"") && s.contains("FOR NO KEY UPDATE") {
        saw_no_key_upd = true
      }
      if s.contains("\"r2a04_vault\"") && s.contains("FOR SHARE") {
        saw_for_share_vault = true
      }
    }
    assert_true(saw_no_key_upd)
    assert_false(saw_for_share_vault)
  })
}
