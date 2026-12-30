///|
/// Hardening regression tests for `M-02 / S2.2` (`C-06`, `C-07`, `N-02`, `N-03`, `N-06`):
///   1. `hardening_c07_1_multi_subject_unique_sym_neq_erasure`: multi-subject erasure across
///      `NOT NULL` `Personal` columns with `UniqueCols`, `SymmetricUnique`, and `NeqCols`
///      (fails on `ab4d25ea` with PG `23505` on the 2nd subject; passes after fix with 0
///      errors and 0 dynamic `pg_catalog` canary hits).
///   2. `hardening_c07_2_concurrent_erase_vs_dispatch_and_timer_zero_deadlock`: deterministic
///      PG 18.7 multi-connection interleaving of `erase_subject` vs `dispatch` and
///      `erase_subject` vs `fire_due_timer` (triggers `40P01` / `deadlocks_delta > 0` on
///      `ab4d25ea`; passes after `AdvisoryFairnessGate` fix with `deadlocks_delta == 0`).

///|
priv enum C07U1 {
  Witness
}

///|
priv enum C07Pair {
  Witness
}

///|
priv enum C07RaceU {
  Witness
}

///|
priv enum C07RaceO {
  Witness
}

///|
priv struct C07DelayDriver {
  inner : &@driver.DatabaseDriver
  trigger_substr : String
  sleep_sec : String
  tx_fired : Map[Int64, Bool]
}

///|
priv struct C07DelayTx {
  inner : &@driver.TransactionConn
  trigger_substr : String
  sleep_sec : String
  tx_fired : Map[Int64, Bool]
}

///|
impl @driver.TransactionConn for C07DelayTx with fn tx_id(self) {
  self.inner.tx_id()
}

///|
impl @driver.TransactionConn for C07DelayTx with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.TransactionConn for C07DelayTx with fn isolation(self) {
  self.inner.isolation()
}

///|
impl @driver.TransactionConn for C07DelayTx with fn query(self, sql, params) {
  let rows = self.inner.query(sql, params)
  let tid = self.inner.tx_id()
  if !self.tx_fired.contains(tid) && sql.contains(self.trigger_substr) {
    self.tx_fired[tid] = true
    let _ = self.inner.query("SELECT pg_sleep(\{self.sleep_sec})", [])
  }
  rows
}

///|
impl @driver.TransactionConn for C07DelayTx with fn execute(self, sql, params) {
  let n = self.inner.execute(sql, params)
  let tid = self.inner.tx_id()
  if !self.tx_fired.contains(tid) && sql.contains(self.trigger_substr) {
    self.tx_fired[tid] = true
    let _ = self.inner.query("SELECT pg_sleep(\{self.sleep_sec})", [])
  }
  n
}

///|
impl @driver.TransactionConn for C07DelayTx with fn savepoint(self, name) {
  self.inner.savepoint(name)
}

///|
impl @driver.TransactionConn for C07DelayTx with fn release_savepoint(
  self,
  name,
) {
  self.inner.release_savepoint(name)
}

///|
impl @driver.TransactionConn for C07DelayTx with fn rollback_to_savepoint(
  self,
  name,
) {
  self.inner.rollback_to_savepoint(name)
}

///|
impl @driver.DatabaseDriver for C07DelayDriver with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.DatabaseDriver for C07DelayDriver with fn capabilities(self) {
  self.inner.capabilities()
}

///|
impl @driver.DatabaseDriver for C07DelayDriver with fn query(self, sql, params) {
  self.inner.query(sql, params)
}

///|
impl @driver.DatabaseDriver for C07DelayDriver with fn execute(
  self,
  sql,
  params,
) {
  self.inner.execute(sql, params)
}

///|
impl @driver.DatabaseDriver for C07DelayDriver with fn begin_transaction(
  self,
  isolation,
) {
  let inner = self.inner.begin_transaction(isolation)
  C07DelayTx::{
    inner,
    trigger_substr: self.trigger_substr,
    sleep_sec: self.sleep_sec,
    tx_fired: self.tx_fired,
  }
}

///|
impl @driver.DatabaseDriver for C07DelayDriver with fn commit(self, tx) {
  self.inner.commit(tx)
}

///|
impl @driver.DatabaseDriver for C07DelayDriver with fn rollback(self, tx) {
  self.inner.rollback(tx)
}

///|
impl @driver.DatabaseDriver for C07DelayDriver with fn close(self) {
  self.inner.close()
}

///|
async test "hardening_c07_1_multi_subject_unique_sym_neq_erasure" {
  @driver.with_isolated_pg_db("hardening_c07_1_uq", async fn(pg) {
    let (auth_u, ent_u, (u_email, u_handle)) = @ontology.define_entity(
      C07U1::Witness,
      "c07_u1",
      fn(m) {
        let em = m.registered_personal_string(
          "email",
          subject_entity="c07_u1",
          subject_path=["id"],
          nullable=false,
        )
        let hd = m.registered_personal_string(
          "handle",
          subject_entity="c07_u1",
          subject_path=["id"],
          nullable=false,
        )
        (em, hd)
      },
    )
    let (auth_p, _, (p_uid, p_a, p_b)) = @ontology.define_entity(
      C07Pair::Witness,
      "c07_pair",
      fn(m) {
        let uf = m.fact_ref(ent_u, "user_id")
        let ca = m.registered_personal_string(
          "alias_a",
          subject_entity="c07_u1",
          subject_path=["user_id"],
          nullable=false,
        )
        let cb = m.registered_personal_string(
          "alias_b",
          subject_entity="c07_u1",
          subject_path=["user_id"],
          nullable=false,
        )
        (uf, ca, cb)
      },
    )
    let b_u = auth_u.export_birth(
      "bu",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_u, u_email, @ontology.Expr::Param("email")),
        @ontology.birth_set(auth_u, u_handle, @ontology.Expr::Param("handle")),
      ]),
    )
    let b_p = auth_p.export_birth(
      "bp",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_p, p_uid, @ontology.Expr::Param("uid")),
        @ontology.birth_set(auth_p, p_a, @ontology.Expr::Param("a")),
        @ontology.birth_set(auth_p, p_b, @ontology.Expr::Param("b")),
      ]),
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c07_1",
        entities=[
          auth_u.build_spec(uniques=[
            @ontology.UniqueConstraint::UniqueCols(
              name="uq_c07_u1_email",
              cols=ReadOnlyArray::from_array(["email"]),
            ),
          ]),
          auth_p.build_spec(
            uniques=[
              @ontology.UniqueConstraint::SymmetricUnique(
                name="sym_c07_pair_ab",
                col_a="alias_a",
                col_b="alias_b",
              ),
            ],
            checks=[
              @ontology.CheckConstraint::NeqCols(
                name="neq_c07_pair_ab",
                col_a="alias_a",
                col_b="alias_b",
              ),
            ],
            foreign_keys=[
              {
                name: "fk_c07_p_u",
                child_fk_col: "user_id",
                target_entity: "c07_u1",
                parent_ref_col: "id",
              },
            ],
          ),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "mk_u",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "email",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "handle",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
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
            "mk_p",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "uid",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "a",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "b",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_birth_action(
                "bp",
                b_p,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
        ],
      ),
    ])

    let eng = @engine.Engine::open(pg, plan)

    for i = 1; i <= 5; i = i + 1 {
      let uid = "u_\{i}"
      let _ = eng.dispatch(
        "mk_u",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text(uid)),
            ("email", @driver.SqlValue::Text("CANARY_UQ_\{i}@secret.test")),
            ("handle", @driver.SqlValue::Text("CANARY_HD_\{i}")),
          ]),
        ),
      )
      let _ = eng.dispatch(
        "mk_p",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("p_\{i}")),
            ("uid", @driver.SqlValue::Text(uid)),
            ("a", @driver.SqlValue::Text("CANARY_A_\{i}")),
            ("b", @driver.SqlValue::Text("CANARY_B_\{i}")),
          ]),
        ),
      )
    }

    let pre = eng.scan_canary_across_public_schema("CANARY_")
    assert_true(pre.total_hits > 0)

    // Sequentially erase all 5 subjects: must never hit 23505 or 23514!
    for i = 1; i <= 5; i = i + 1 {
      let res = eng.erase_subject(subject_entity="c07_u1", subject_id="u_\{i}")
      assert_true(res.subject_found)
    }

    let post = eng.scan_canary_across_public_schema("CANARY_")
    assert_eq(post.total_hits, 0)
  })
}

///|
async test "hardening_c07_2_concurrent_erase_vs_dispatch_and_timer_zero_deadlock" {
  @driver.with_isolated_pg_db("hardening_c07_2_race", async fn(pg) {
    let (auth_u, ent_u, (u_email, u_st)) = @ontology.define_entity(
      C07RaceU::Witness,
      "c07_race_u",
      fn(m) {
        let em = m.registered_personal_string(
          "email",
          subject_entity="c07_race_u",
          subject_path=["id"],
        )
        let st = m.state_col("state", states=["active", "closed"], initial_states=[
          "active",
        ])
        (em, st)
      },
    )
    let (auth_o, ent_o, (o_u, o_note, o_st, o_due)) = @ontology.define_entity(
      C07RaceO::Witness,
      "c07_race_o",
      fn(m) {
        let uf = m.fact_ref(ent_u, "user_id")
        let nt = m.registered_personal_string(
          "note",
          subject_entity="c07_race_u",
          subject_path=["user_id"],
        )
        let st = m.state_col("state", states=["open", "expired"], initial_states=[
          "open",
        ])
        let due = m.registered_timestamp("due_ms", nullable=true)
        (uf, nt, st, due)
      },
    )
    let b_u = auth_u.export_birth(
      "bu",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_u, u_email, @ontology.Expr::Param("email")),
        @ontology.birth_state(auth_u, u_st, "active"),
      ]),
    )
    let b_o = auth_o.export_birth(
      "bo",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_o, o_u, @ontology.Expr::Param("uid")),
        @ontology.birth_set(auth_o, o_note, @ontology.Expr::Param("note")),
        @ontology.birth_set(auth_o, o_due, @ontology.Expr::Param("due_ms")),
        @ontology.birth_state(auth_o, o_st, "open"),
      ]),
    )
    let tr_upd_o = auth_o.export_transition(
      "upd_o",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_o, o_note, @ontology.Expr::Param("note")),
      ]),
    )
    let tr_exp_o = auth_o.export_transition(
      "exp_o",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([@ontology.patch_state(auth_o, o_st, "expired")]),
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c07_2",
        entities=[
          auth_u.build_spec(),
          auth_o.build_spec(foreign_keys=[
            {
              name: "fk_c07_ro_u",
              child_fk_col: "user_id",
              target_entity: "c07_race_u",
              parent_ref_col: "id",
            },
          ]),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "mk_u",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "email",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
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
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "uid",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "note",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "due_ms",
                value_type: @ontology.ColumnValueType::TimestampMs,
                required: true,
              },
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
            "upd_o",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "note",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_action(
                "a_upd",
                tr_upd_o,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
        ],
        timers=[
          @ontology.TimerDecl::on_transition(
            name="tm_c07_exp",
            host=ent_o,
            due_at_col="due_ms",
            transition=tr_exp_o,
            active_states=["open"],
            causal_root_entity=Some("c07_race_o"),
          ),
        ],
      ),
    ])

    let eng = @engine.Engine::open(pg, plan)

    // Seed two users & orders (one for erase vs dispatch, one for erase vs fire_due_timer)
    for pair in [("u_disp", "o_disp"), ("u_tm", "o_tm")] {
      let (uid, oid) = pair
      let _ = eng.dispatch(
        "mk_u",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text(uid)),
            ("email", @driver.SqlValue::Text("CANARY_R_\{uid}@ex.test")),
          ]),
        ),
      )
      let _ = eng.dispatch(
        "mk_o",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text(oid)),
            ("uid", @driver.SqlValue::Text(uid)),
            ("note", @driver.SqlValue::Text("CANARY_R_\{oid}")),
            ("due_ms", @driver.SqlValue::Int(1000L)),
          ]),
        ),
      )
    }

    // Sub-case A: Deterministic lock-inversion race `erase_subject("c07_race_u", "u_disp")`
    // vs `dispatch("upd_o", id="o_disp")`:
    //   - On unfixed `ab4d25ea`, triggers PG `40P01` (`deadlocks_delta >= 1`)!
    //   - After `AdvisoryFairnessGate` fix, `deadlocks_delta == 0` (serializable retry handles
    //     any `40001` snapshot overlap cleanly -> `Ok` or `Refused("SUBJECT_ERASED")`).
    let dl_before_a = c46_pg_deadlocks(pg)
    let drv_erase_a : C07DelayDriver = {
      inner: pg,
      trigger_substr: "SET \"_erased\" = TRUE",
      sleep_sec: "0.18",
      tx_fired: Map([]),
    }
    let drv_disp_a : C07DelayDriver = {
      inner: pg,
      trigger_substr: "\"c07_race_o\"",
      sleep_sec: "0.18",
      tx_fired: Map([]),
    }
    let eng_erase_a = @engine.Engine::open(drv_erase_a, plan)
    let eng_disp_a = @engine.Engine::open(drv_disp_a, plan)
    @async.with_task_group(async fn(group) {
      let t1 = group.spawn(async fn() {
        let res = eng_erase_a.erase_subject(
          subject_entity="c07_race_u",
          subject_id="u_disp",
        )
        assert_true(res.subject_found)
      })
      let t2 = group.spawn(async fn() {
        let r : Result[@engine.DispatchResult, @engine.EngineError] = Ok(
          eng_disp_a.dispatch(
            "upd_o",
            input=@engine.DispatchInput::new(
              params=Map([
                ("id", @driver.SqlValue::Text("o_disp")),
                ("note", @driver.SqlValue::Text("CANARY_R_LATE_DISP")),
              ]),
            ),
          ),
        ) catch {
          err => Err(err)
        }
        match r {
          Ok(_) => ()
          Err(@engine.EngineError::Refused(code="SUBJECT_ERASED")) => ()
          Err(other) =>
            fail("unexpected error in concurrent dispatch vs erase: \{other}")
        }
      })
      t1.wait()
      t2.wait()
    })
    assert_eq(c46_pg_deadlocks(pg) - dl_before_a, 0L)
    let post_a = eng.scan_canary_across_public_schema("CANARY_R_u_disp")
    assert_eq(post_a.total_hits, 0)
    let post_a2 = eng.scan_canary_across_public_schema("CANARY_R_LATE_DISP")
    assert_eq(post_a2.total_hits, 0)

    // Sub-case B: Deterministic lock-inversion race `erase_subject("c07_race_u", "u_tm")`
    // vs `fire_due_timer("tm_c07_exp", host_id="o_tm")`
    let due_list = eng.scan_due_timers(timer_name="tm_c07_exp", now_ms=2000L)
    let mut o_tm_gen = 0L
    for d in due_list {
      if d.host_id == "o_tm" {
        o_tm_gen = d.timer_gen
      }
    }
    assert_true(o_tm_gen > 0L)
    let dl_before_b = c46_pg_deadlocks(pg)
    let drv_erase_b : C07DelayDriver = {
      inner: pg,
      trigger_substr: "SET \"_erased\" = TRUE",
      sleep_sec: "0.18",
      tx_fired: Map([]),
    }
    let drv_tm_b : C07DelayDriver = {
      inner: pg,
      trigger_substr: "INSERT INTO \"_CausalRoot_\"",
      sleep_sec: "0.18",
      tx_fired: Map([]),
    }
    let eng_erase_b = @engine.Engine::open(drv_erase_b, plan)
    let eng_tm_b = @engine.Engine::open(drv_tm_b, plan)
    @async.with_task_group(async fn(group) {
      let t1 = group.spawn(async fn() {
        let res = eng_erase_b.erase_subject(
          subject_entity="c07_race_u",
          subject_id="u_tm",
        )
        assert_true(res.subject_found)
      })
      let t2 = group.spawn(async fn() {
        let r : Result[@engine.TimerFireOutcome, @engine.EngineError] = Ok(
          eng_tm_b.fire_due_timer(
            timer_name="tm_c07_exp",
            host_id="o_tm",
            expected_gen=o_tm_gen,
            now_ms=2000L,
          ),
        ) catch {
          err => Err(err)
        }
        match r {
          Ok(_) => ()
          Err(@engine.EngineError::Refused(code="SUBJECT_ERASED")) => ()
          Err(other) =>
            fail(
              "unexpected error in concurrent fire_due_timer vs erase: \{other}",
            )
        }
      })
      t1.wait()
      t2.wait()
    })
    assert_eq(c46_pg_deadlocks(pg) - dl_before_b, 0L)
    let post_b = eng.scan_canary_across_public_schema("CANARY_R_u_tm")
    assert_eq(post_b.total_hits, 0)
  })
}

///|
priv enum C06AccUser {
  Witness
}

///|
priv enum C06AccItem {
  Witness
}

///|
priv enum C06AccKpHost {
  Witness
}

///|
priv enum C07AllTypesSubj {
  Witness
}

///|
async test "hardening_c06_derived_personal_hidden_accumulators_and_kp_multiplicity_n02" {
  @driver.with_isolated_pg_db("hardening_c06_acc", async fn(pg) {
    // Subject entity holding derived Personal GroupAggregate columns with hidden accumulators:
    // - `sum_dec` -> `_acc_sum_sum_dec`
    // - `avg_dec` -> `_acc_sum_avg_dec`, `_acc_cnt_avg_dec`
    // - `wsum_dec` -> `_acc_sum_wsum_dec`
    // - `any_flag` -> `_acc_true_any_flag`
    // - `all_flag` -> `_acc_false_all_flag`
    let (auth_u, ent_u, (u_em, u_sum, u_avg, u_wsum, u_any, u_all)) = @ontology.define_entity(
      C06AccUser::Witness,
      "c06_acc_u",
      fn(m) {
        let em = m.registered_personal_string(
          "email",
          subject_entity="c06_acc_u",
          subject_path=["id"],
        )
        let sd = m.derived_personal_decimal(
          "sum_dec",
          precision=12,
          scale=2,
          subject_entity="c06_acc_u",
          subject_path=["id"],
          nullable=false,
        )
        let ad = m.derived_personal_decimal(
          "avg_dec",
          precision=12,
          scale=2,
          subject_entity="c06_acc_u",
          subject_path=["id"],
          nullable=true,
        )
        let ws = m.derived_personal_decimal(
          "wsum_dec",
          precision=12,
          scale=2,
          subject_entity="c06_acc_u",
          subject_path=["id"],
          nullable=false,
        )
        let af = m.derived_personal_bool(
          "any_flag",
          subject_entity="c06_acc_u",
          subject_path=["id"],
          nullable=false,
        )
        let ef = m.derived_personal_bool(
          "all_flag",
          subject_entity="c06_acc_u",
          subject_path=["id"],
          nullable=false,
        )
        (em, sd, ad, ws, af, ef)
      },
    )
    let (auth_it, _, (it_u, it_amt, it_w, it_ok, it_bucket)) = @ontology.define_entity(
      C06AccItem::Witness,
      "c06_acc_item",
      fn(m) {
        let uf = m.fact_ref(ent_u, "user_id")
        let amt = m.registered_personal_decimal(
          "amt",
          precision=10,
          scale=2,
          subject_entity="c06_acc_u",
          subject_path=["user_id"],
          nullable=false,
        )
        let wt = m.registered_int("weight")
        let ok = m.registered_personal_bool(
          "ok",
          subject_entity="c06_acc_u",
          subject_path=["user_id"],
          nullable=false,
        )
        let bk = m.fact_string("bucket")
        (uf, amt, wt, ok, bk)
      },
    )
    // Shared multi-subject KeyedProjection host (`N-02`): keyed by shared `bucket` (Public),
    // with a derived Personal column scoped to `owner_uid`? Wait: a KP host with multiple
    // subjects sharing one `bucket` row: erasing one subject MUST NOT zero `_kp_multiplicity`!
    let (auth_kp, _, (_kp_bk, kp_cnt)) = @ontology.define_entity(
      C06AccKpHost::Witness,
      "c06_acc_kp",
      fn(m) {
        let bk = m.fact_string("bucket")
        let cnt = m.derived_int("item_cnt")
        (bk, cnt)
      },
    )

    let b_u = auth_u.export_birth(
      "bu",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_u, u_em, @ontology.Expr::Param("email")),
      ]),
    )
    let b_it = auth_it.export_birth(
      "bi",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_it, it_u, @ontology.Expr::Param("uid")),
        @ontology.birth_set(auth_it, it_amt, @ontology.Expr::Param("amt")),
        @ontology.birth_set(auth_it, it_w, @ontology.Expr::Param("w")),
        @ontology.birth_set(auth_it, it_ok, @ontology.Expr::Param("ok")),
        @ontology.birth_set(auth_it, it_bucket, @ontology.Expr::Param("bucket")),
      ]),
    )
    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c06_acc",
        entities=[
          auth_u.build_spec(derived=[
            auth_u.define_derived(
              u_sum,
              @ontology.DerivedDef::GroupAggregate(
                source_entity="c06_acc_item",
                group_by_fks=ReadOnlyArray::from_array([
                  @ontology.FkPair::new("user_id"),
                ]),
                agg=@ontology.AggOp::Sum(@ontology.field_expr(it_amt)),
                filter=None,
              ),
            ),
            auth_u.define_derived(
              u_avg,
              @ontology.DerivedDef::GroupAggregate(
                source_entity="c06_acc_item",
                group_by_fks=ReadOnlyArray::from_array([
                  @ontology.FkPair::new("user_id"),
                ]),
                agg=@ontology.AggOp::Average(
                  expr=@ontology.field_expr(it_amt),
                  out_precision=12,
                  out_scale=2,
                  rounding=@ontology.RoundingMode::HalfUp,
                ),
                filter=None,
              ),
            ),
            auth_u.define_derived(
              u_wsum,
              @ontology.DerivedDef::GroupAggregate(
                source_entity="c06_acc_item",
                group_by_fks=ReadOnlyArray::from_array([
                  @ontology.FkPair::new("user_id"),
                ]),
                agg=@ontology.AggOp::WeightedSum(
                  value=@ontology.field_expr(it_amt),
                  weight=@ontology.field_expr(it_w),
                ),
                filter=None,
              ),
            ),
            auth_u.define_derived(
              u_any,
              @ontology.DerivedDef::GroupAggregate(
                source_entity="c06_acc_item",
                group_by_fks=ReadOnlyArray::from_array([
                  @ontology.FkPair::new("user_id"),
                ]),
                agg=@ontology.AggOp::Any(@ontology.field_expr(it_ok)),
                filter=None,
              ),
            ),
            auth_u.define_derived(
              u_all,
              @ontology.DerivedDef::GroupAggregate(
                source_entity="c06_acc_item",
                group_by_fks=ReadOnlyArray::from_array([
                  @ontology.FkPair::new("user_id"),
                ]),
                agg=@ontology.AggOp::Every(@ontology.field_expr(it_ok)),
                filter=None,
              ),
            ),
          ]),
          auth_it.build_spec(foreign_keys=[
            {
              name: "fk_c06_it_u",
              child_fk_col: "user_id",
              target_entity: "c06_acc_u",
              parent_ref_col: "id",
            },
          ]),
          auth_kp.build_spec(derived=[
            auth_kp.define_derived(
              kp_cnt,
              @ontology.DerivedDef::keyed_projection(
                source_entity="c06_acc_item",
                key_cols=["bucket"],
                value_expr=@ontology.Expr::LitInt(1L),
                reducer=Some(@ontology.ProjectionReducer::Count),
              ),
            ),
          ]),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "mk_u",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "email",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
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
            "mk_it",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "uid",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "amt",
                value_type: @ontology.ColumnValueType::Decimal(
                  precision=10,
                  scale=2,
                ),
                required: true,
              },
              {
                name: "w",
                value_type: @ontology.ColumnValueType::Int64,
                required: true,
              },
              {
                name: "ok",
                value_type: @ontology.ColumnValueType::Bool,
                required: true,
              },
              {
                name: "bucket",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_birth_action(
                "bi",
                b_it,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
        ],
      ),
    ])

    let eng = @engine.Engine::open(pg, plan)
    let drv : &@driver.DatabaseDriver = pg
    let _ = eng.dispatch(
      "mk_u",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("u_del")),
          ("email", @driver.SqlValue::Text("del@acc.test")),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "mk_u",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("u_keep")),
          ("email", @driver.SqlValue::Text("keep@acc.test")),
        ]),
      ),
    )
    // Unique numeric canary `77319.42` for `u_del`
    let _ = eng.dispatch(
      "mk_it",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("it_del_1")),
          ("uid", @driver.SqlValue::Text("u_del")),
          (
            "amt",
            @driver.SqlValue::decimal_from_unscaled(
              @bigint.BigInt::from_int64(7731942L),
              scale=2,
            ),
          ),
          ("w", @driver.SqlValue::Int(2L)),
          ("ok", @driver.SqlValue::Bool(true)),
          ("bucket", @driver.SqlValue::Text("shared_b")),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "mk_it",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("it_del_2")),
          ("uid", @driver.SqlValue::Text("u_del")),
          (
            "amt",
            @driver.SqlValue::decimal_from_unscaled(
              @bigint.BigInt::from_int64(10000L),
              scale=2,
            ),
          ),
          ("w", @driver.SqlValue::Int(1L)),
          ("ok", @driver.SqlValue::Bool(false)),
          ("bucket", @driver.SqlValue::Text("shared_b")),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "mk_it",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("it_keep_1")),
          ("uid", @driver.SqlValue::Text("u_keep")),
          (
            "amt",
            @driver.SqlValue::decimal_from_unscaled(
              @bigint.BigInt::from_int64(500L),
              scale=2,
            ),
          ),
          ("w", @driver.SqlValue::Int(1L)),
          ("ok", @driver.SqlValue::Bool(true)),
          ("bucket", @driver.SqlValue::Text("shared_b")),
        ]),
      ),
    )

    // Pre-erasure positive control: numeric canary `77419` (77319.42 + 100.00 = 77419.42) is present in hidden `_acc_sum_*`
    let pre = eng.scan_canary_across_public_schema("77419")
    assert_true(pre.total_hits > 0)

    let res = eng.erase_subject(subject_entity="c06_acc_u", subject_id="u_del")
    assert_true(res.subject_found)

    // Post-erasure: ALL hidden `_acc_*` columns MUST be reset to 0, ZERO canary residue!
    let post = eng.scan_canary_across_public_schema("77419")
    assert_eq(post.total_hits, 0)
    let acc_rows = drv.query(
      "SELECT \"_acc_sum_sum_dec\"::text, \"_acc_sum_avg_dec\"::text, \"_acc_cnt_avg_dec\", \"_acc_sum_wsum_dec\"::text, \"_acc_true_any_flag\", \"_acc_false_all_flag\" FROM \"c06_acc_u\" WHERE \"id\" = 'u_del'",
      [],
    )
    assert_eq(acc_rows[0].get_at(0), Some(@driver.SqlValue::Text("0.00")))
    assert_eq(acc_rows[0].get_at(1), Some(@driver.SqlValue::Text("0.00")))
    assert_eq(acc_rows[0].get_at(2), Some(@driver.SqlValue::Int(0L)))
    assert_eq(acc_rows[0].get_at(3), Some(@driver.SqlValue::Text("0.00")))
    assert_eq(acc_rows[0].get_at(4), Some(@driver.SqlValue::Int(0L)))
    assert_eq(acc_rows[0].get_at(5), Some(@driver.SqlValue::Int(0L)))

    // N-02: Shared KP host row `shared_b` retains its `_kp_multiplicity > 0` for surviving subject `u_keep`
    let kp_rows = drv.query(
      "SELECT \"_kp_multiplicity\", \"item_cnt\" FROM \"c06_acc_kp\" WHERE \"bucket\" = 'shared_b'",
      [],
    )
    assert_eq(kp_rows.length(), 1)
    assert_eq(kp_rows[0].get_at(0), Some(@driver.SqlValue::Int(3L)))
    assert_eq(kp_rows[0].get_at(1), Some(@driver.SqlValue::Int(3L)))

    // Post-erasure IVM non-resurrection & N-02 KP survival check:
    // Adding a new item for surviving `u_keep` in `shared_b` increments `_kp_multiplicity`
    // without deleting `shared_b` AND without resurrecting `u_del`'s erased hidden accumulators!
    let _ = eng.dispatch(
      "mk_it",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("it_keep_2")),
          ("uid", @driver.SqlValue::Text("u_keep")),
          (
            "amt",
            @driver.SqlValue::decimal_from_unscaled(
              @bigint.BigInt::from_int64(250L),
              scale=2,
            ),
          ),
          ("w", @driver.SqlValue::Int(1L)),
          ("ok", @driver.SqlValue::Bool(true)),
          ("bucket", @driver.SqlValue::Text("shared_b")),
        ]),
      ),
    )
    let kp_after = drv.query(
      "SELECT \"_kp_multiplicity\", \"item_cnt\" FROM \"c06_acc_kp\" WHERE \"bucket\" = 'shared_b'",
      [],
    )
    assert_eq(kp_after.length(), 1)
    assert_eq(kp_after[0].get_at(0), Some(@driver.SqlValue::Int(4L)))
    assert_eq(kp_after[0].get_at(1), Some(@driver.SqlValue::Int(4L)))
    assert_eq(eng.scan_canary_across_public_schema("77419").total_hits, 0)
  })
}

///|
async test "hardening_c07_all_8_column_value_types_and_vector_not_null_erasure" {
  @driver.with_isolated_pg_db("hardening_c07_8types", async fn(pg) {
    let (auth_s, _, (c_txt, c_i64, c_bool, c_dec, c_bytes, c_ts, c_json, c_vec)) = @ontology.define_entity(
      C07AllTypesSubj::Witness,
      "c07_8t_subj",
      fn(m) {
        let t = m.registered_personal_string(
          "p_text",
          subject_entity="c07_8t_subj",
          subject_path=["id"],
          nullable=false,
        )
        let i = m.registered_personal_int(
          "p_i64",
          subject_entity="c07_8t_subj",
          subject_path=["id"],
          nullable=false,
        )
        let b = m.registered_personal_bool(
          "p_bool",
          subject_entity="c07_8t_subj",
          subject_path=["id"],
          nullable=false,
        )
        let d = m.registered_personal_decimal(
          "p_dec",
          precision=10,
          scale=2,
          subject_entity="c07_8t_subj",
          subject_path=["id"],
          nullable=false,
        )
        let by = m.registered_personal_bytes(
          "p_bytes",
          subject_entity="c07_8t_subj",
          subject_path=["id"],
          nullable=false,
        )
        let ts = m.registered_personal_timestamp(
          "p_ts",
          subject_entity="c07_8t_subj",
          subject_path=["id"],
          nullable=false,
        )
        let js = m.registered_personal_json(
          "p_json",
          subject_entity="c07_8t_subj",
          subject_path=["id"],
          nullable=false,
        )
        let vc = m.registered_personal_vector(
          "p_vec",
          dims=4,
          subject_entity="c07_8t_subj",
          subject_path=["id"],
          nullable=false,
        )
        (t, i, b, d, by, ts, js, vc)
      },
    )
    let _ = (c_txt, c_i64, c_bool, c_dec, c_bytes, c_ts, c_json, c_vec)
    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new("m_c07_8t", entities=[
        auth_s.build_spec(uniques=[
          @ontology.UniqueConstraint::UniqueCols(
            name="uq_8t_text",
            cols=ReadOnlyArray::from_array(["p_text"]),
          ),
          @ontology.UniqueConstraint::UniqueCols(
            name="uq_8t_i64",
            cols=ReadOnlyArray::from_array(["p_i64"]),
          ),
          @ontology.UniqueConstraint::UniqueCols(
            name="uq_8t_dec",
            cols=ReadOnlyArray::from_array(["p_dec"]),
          ),
          @ontology.UniqueConstraint::UniqueCols(
            name="uq_8t_bytes",
            cols=ReadOnlyArray::from_array(["p_bytes"]),
          ),
          @ontology.UniqueConstraint::UniqueCols(
            name="uq_8t_ts",
            cols=ReadOnlyArray::from_array(["p_ts"]),
          ),
          @ontology.UniqueConstraint::UniqueCols(
            name="uq_8t_json",
            cols=ReadOnlyArray::from_array(["p_json"]),
          ),
        ]),
      ]),
    ])

    let eng = @engine.Engine::open(pg, plan)
    let drv : &@driver.DatabaseDriver = pg
    // Seed 5 subjects covering ALL 8 ColumnValueType variants
    for i = 1; i <= 5; i = i + 1 {
      let _ = drv.execute(
        "INSERT INTO \"c07_8t_subj\" (\"id\", \"p_text\", \"p_i64\", \"p_bool\", \"p_dec\", \"p_bytes\", \"p_ts\", \"p_json\", \"p_vec\") VALUES ($1::text, $2::text, $3::bigint, TRUE, $4::numeric, convert_to($5::text, 'UTF8'), $6::bigint, jsonb_build_object('secret', $7::text), $8::vector)",
        [
          @driver.SqlValue::Text("s8_\{i}"),
          @driver.SqlValue::Text("CANARY8T_TXT_\{i}"),
          @driver.SqlValue::Int(910000L + i.to_int64()),
          @driver.SqlValue::decimal_from_unscaled(
            @bigint.BigInt::from_int64(82000L + i.to_int64()),
            scale=2,
          ),
          @driver.SqlValue::Text("CANARY8T_BIN_\{i}"),
          @driver.SqlValue::Int(1700000000000L + i.to_int64()),
          @driver.SqlValue::Text("CANARY8T_JS_\{i}"),
          @driver.SqlValue::Text("[0.\{i},0.2,0.3,0.4]"),
        ],
      )
    }

    let pre = eng.scan_canary_across_public_schema("CANARY8T_")
    assert_true(pre.total_hits > 0)

    // Erase all 5 subjects sequentially:
    // - Subject 1 fails with PG 23502 on `p_vec` (`Vector(4) NOT NULL`) before fix!
    // - Subject 2 fails with PG 23505 on UNIQUE columns before fix!
    for i = 1; i <= 5; i = i + 1 {
      let res = eng.erase_subject(
        subject_entity="c07_8t_subj",
        subject_id="s8_\{i}",
      )
      assert_true(res.subject_found)
    }

    let post = eng.scan_canary_across_public_schema("CANARY8T_")
    assert_eq(post.total_hits, 0)

    // Verify `p_vec` is zero-vector `[0,0,0,0]` and `p_bool` is `FALSE`
    let vrows = drv.query(
      "SELECT \"p_vec\"::text, \"p_bool\" FROM \"c07_8t_subj\" WHERE \"id\" = 's8_1'",
      [],
    )
    assert_eq(vrows[0].get_at(0), Some(@driver.SqlValue::Text("[0,0,0,0]")))
    assert_eq(vrows[0].get_at(1), Some(@driver.SqlValue::Bool(false)))
  })
}

///|
priv enum C07CrossS1 {
  Witness
}

///|
priv enum C07CrossS2 {
  Witness
}

///|
priv enum C07CrossOrd {
  Witness
}

///|
async test "hardening_c07_3_cross_subject_nested_erasure_ep_receipt_zero_deadlock_and_5k_explain" {
  @driver.with_isolated_pg_db("hardening_c07_3_xsubj", async fn(pg) {
    // Two subjects `c07x_buyer` (S1) and `c07x_merchant` (S2) sharing `c07x_order`,
    // which holds Personal columns for BOTH subjects + an ExternalProcess & ExternalReceipt!
    let (auth_s1, ent_s1, s1_em) = @ontology.define_entity(
      C07CrossS1::Witness,
      "c07x_buyer",
      fn(m) {
        m.registered_personal_string(
          "email",
          subject_entity="c07x_buyer",
          subject_path=["id"],
          nullable=false,
        )
      },
    )
    let (auth_s2, ent_s2, s2_em) = @ontology.define_entity(
      C07CrossS2::Witness,
      "c07x_merchant",
      fn(m) {
        m.registered_personal_string(
          "email",
          subject_entity="c07x_merchant",
          subject_path=["id"],
          nullable=false,
        )
      },
    )
    let (auth_ord, _, (o_b, o_m, o_b_addr, o_m_note, o_st)) = @ontology.define_entity(
      C07CrossOrd::Witness,
      "c07x_order",
      fn(m) {
        let fb = m.fact_ref(ent_s1, "buyer_id")
        let fm = m.fact_ref(ent_s2, "merchant_id")
        let ba = m.registered_personal_string(
          "buyer_addr",
          subject_entity="c07x_buyer",
          subject_path=["buyer_id"],
          nullable=false,
        )
        let mn = m.registered_personal_string(
          "merchant_note",
          subject_entity="c07x_merchant",
          subject_path=["merchant_id"],
          nullable=false,
        )
        let st = m.state_col("state", states=["pending", "paid", "failed"], initial_states=[
          "pending",
        ])
        (fb, fm, ba, mn, st)
      },
    )
    let b_s1 = auth_s1.export_birth(
      "bs1",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_s1, s1_em, @ontology.Expr::Param("email")),
      ]),
    )
    let b_s2 = auth_s2.export_birth(
      "bs2",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_s2, s2_em, @ontology.Expr::Param("email")),
      ]),
    )
    let b_ord = auth_ord.export_birth(
      "bo",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_ord, o_b, @ontology.Expr::Param("buyer_id")),
        @ontology.birth_set(auth_ord, o_m, @ontology.Expr::Param("merchant_id")),
        @ontology.birth_set(auth_ord, o_b_addr, @ontology.Expr::Param("b_addr")),
        @ontology.birth_set(auth_ord, o_m_note, @ontology.Expr::Param("m_note")),
        @ontology.birth_state(auth_ord, o_st, "pending"),
      ]),
    )
    let tr_paid = auth_ord.export_transition(
      "t_paid",
      from_states=Some(["pending"]),
      body=@ontology.patch_stmt([@ontology.patch_state(auth_ord, o_st, "paid")]),
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c07x",
        entities=[
          auth_s1.build_spec(uniques=[
            @ontology.UniqueConstraint::UniqueCols(
              name="uq_c07x_s1_em",
              cols=ReadOnlyArray::from_array(["email"]),
            ),
          ]),
          auth_s2.build_spec(uniques=[
            @ontology.UniqueConstraint::UniqueCols(
              name="uq_c07x_s2_em",
              cols=ReadOnlyArray::from_array(["email"]),
            ),
          ]),
          auth_ord.build_spec(foreign_keys=[
            {
              name: "fk_c07x_o_b",
              child_fk_col: "buyer_id",
              target_entity: "c07x_buyer",
              parent_ref_col: "id",
            },
            {
              name: "fk_c07x_o_m",
              child_fk_col: "merchant_id",
              target_entity: "c07x_merchant",
              parent_ref_col: "id",
            },
          ]),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "mk_s1",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "email",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_birth_action(
                "bs1",
                b_s1,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "mk_s2",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "email",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_birth_action(
                "bs2",
                b_s2,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "mk_ord",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "buyer_id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "merchant_id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "b_addr",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "m_note",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_birth_action(
                "bo",
                b_ord,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "mark_paid",
            params=[
              {
                name: "host_id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_action(
                "ap",
                tr_paid,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("host_id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
        ],
        external_processes=[
          @ontology.ExternalProcessDecl::new(
            name="ep_c07x_pay",
            host_entity="c07x_order",
            trigger_on_born=true,
            active_states=["pending"],
            causal_root_entity=Some("c07x_order"),
            subject_id_col=Some("buyer_id"),
            on_success_interaction=Some("mark_paid"),
            host_id_param="host_id",
          ),
        ],
      ),
    ])

    let eng = @engine.Engine::open(pg, plan)
    let drv : &@driver.DatabaseDriver = pg
    for pair in [("b_1", "m_1", "ord_1"), ("b_2", "m_2", "ord_2")] {
      let (bid, mid, oid) = pair
      let _ = eng.dispatch(
        "mk_s1",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text(bid)),
            ("email", @driver.SqlValue::Text("CANARYX_B_\{bid}@ex.test")),
          ]),
        ),
      )
      let _ = eng.dispatch(
        "mk_s2",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text(mid)),
            ("email", @driver.SqlValue::Text("CANARYX_M_\{mid}@ex.test")),
          ]),
        ),
      )
      let _ = eng.dispatch(
        "mk_ord",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text(oid)),
            ("buyer_id", @driver.SqlValue::Text(bid)),
            ("merchant_id", @driver.SqlValue::Text(mid)),
            ("b_addr", @driver.SqlValue::Text("CANARYX_ADDR_\{oid}")),
            ("m_note", @driver.SqlValue::Text("CANARYX_NOTE_\{oid}")),
          ]),
        ),
      )
    }

    // 1. Concurrent cross-subject erasure: `erase_subject(c07x_buyer, b_1)` vs
    //    `erase_subject(c07x_merchant, m_1)` sharing `ord_1` (`N-03`) -> 0 deadlocks!
    let dl1 = c46_pg_deadlocks(pg)
    let drv_b1 : C07DelayDriver = {
      inner: pg,
      trigger_substr: "SET \"_erased\" = TRUE",
      sleep_sec: "0.15",
      tx_fired: Map([]),
    }
    let drv_m1 : C07DelayDriver = {
      inner: pg,
      trigger_substr: "SET \"_erased\" = TRUE",
      sleep_sec: "0.15",
      tx_fired: Map([]),
    }
    let eng_b1 = @engine.Engine::open(drv_b1, plan)
    let eng_m1 = @engine.Engine::open(drv_m1, plan)
    @async.with_task_group(async fn(group) {
      let t1 = group.spawn(async fn() {
        let r = eng_b1.erase_subject(
          subject_entity="c07x_buyer",
          subject_id="b_1",
        )
        assert_true(r.subject_found)
      })
      let t2 = group.spawn(async fn() {
        let r = eng_m1.erase_subject(
          subject_entity="c07x_merchant",
          subject_id="m_1",
        )
        assert_true(r.subject_found)
      })
      t1.wait()
      t2.wait()
    })
    assert_eq(c46_pg_deadlocks(pg) - dl1, 0L)
    assert_eq(
      eng.scan_canary_across_public_schema("CANARYX_B_b_1").total_hits,
      0,
    )
    assert_eq(
      eng.scan_canary_across_public_schema("CANARYX_M_m_1").total_hits,
      0,
    )
    assert_eq(
      eng.scan_canary_across_public_schema("CANARYX_ADDR_ord_1").total_hits,
      0,
    )
    assert_eq(
      eng.scan_canary_across_public_schema("CANARYX_NOTE_ord_1").total_hits,
      0,
    )

    // 2. Concurrent `erase_subject(c07x_buyer, b_2)` vs `settle_external_receipt` +
    //    `settle_external_process` on `ord_2` -> 0 deadlocks, 0 canary residue!
    let rcpt = eng.ingest_external_receipt(
      port_name="pay_gw",
      correlation_key="ord_2",
      causal_root_key="c07x_order:ord_2",
      received_at_ms=100L,
      payload_json="{\"buyer\":\"CANARYX_B_b_2\"}",
      subject_entity=Some("c07x_buyer"),
      subject_id=Some("b_2"),
    )
    let dl2 = c46_pg_deadlocks(pg)
    let drv_er2 : C07DelayDriver = {
      inner: pg,
      trigger_substr: "SET \"_erased\" = TRUE",
      sleep_sec: "0.15",
      tx_fired: Map([]),
    }
    let drv_rc2 : C07DelayDriver = {
      inner: pg,
      trigger_substr: "INSERT INTO \"_CausalRoot_\"",
      sleep_sec: "0.15",
      tx_fired: Map([]),
    }
    let eng_er2 = @engine.Engine::open(drv_er2, plan)
    let eng_rc2 = @engine.Engine::open(drv_rc2, plan)
    @async.with_task_group(async fn(group) {
      let t1 = group.spawn(async fn() {
        let r = eng_er2.erase_subject(
          subject_entity="c07x_buyer",
          subject_id="b_2",
        )
        assert_true(r.subject_found)
      })
      let t2 = group.spawn(async fn() {
        let r : Result[@engine.ReceiptSettleOutcome, @engine.EngineError] = Ok(
          eng_rc2.settle_external_receipt(
            receipt_id=rcpt.id,
            now_ms=150L,
            external_process_settlement=Some(
              @engine.ExternalProcessReceiptBinding::new(
                process_name="ep_c07x_pay",
                host_id="ord_2",
                attempt_fence=1L,
                outcome=@engine.ExternalProcessSettlementKind::Succeeded,
              ),
            ),
          ),
        ) catch {
          err => Err(err)
        }
        match r {
          Ok(_) => ()
          Err(@engine.EngineError::Refused(code="SUBJECT_ERASED")) => ()
          Err(other) =>
            fail(
              "unexpected error in concurrent settle_receipt vs erase: \{other}",
            )
        }
      })
      t1.wait()
      t2.wait()
    })
    assert_eq(c46_pg_deadlocks(pg) - dl2, 0L)
    assert_eq(
      eng.scan_canary_across_public_schema("CANARYX_B_b_2").total_hits,
      0,
    )
    assert_eq(
      eng.scan_canary_across_public_schema("CANARYX_ADDR_ord_2").total_hits,
      0,
    )

    // 3. 5,000-row EXPLAIN (COSTS OFF) 0 Seq Scan on ALL compiled erasure SQL ops
    //    (both default plan AND force_generic_plan) verifying ASC FOR UPDATE CTEs (`N-03`)
    let _ = drv.execute(
      "INSERT INTO \"c07x_buyer\" (\"id\", \"email\") SELECT 'bg_b_' || lpad(g::text, 5, '0'), 'bgb_' || g || '@ex.test' FROM generate_series(1, 5000) AS g",
      [],
    )
    let _ = drv.execute(
      "INSERT INTO \"c07x_merchant\" (\"id\", \"email\") SELECT 'bg_m_' || lpad(g::text, 5, '0'), 'bgm_' || g || '@ex.test' FROM generate_series(1, 5000) AS g",
      [],
    )
    let _ = drv.execute(
      "INSERT INTO \"c07x_order\" (\"id\", \"buyer_id\", \"merchant_id\", \"buyer_addr\", \"merchant_note\", \"state\") SELECT 'bg_o_' || lpad(g::text, 5, '0'), 'bg_b_' || lpad(g::text, 5, '0'), 'bg_m_' || lpad(g::text, 5, '0'), 'addr', 'note', 'pending' FROM generate_series(1, 5000) AS g",
      [],
    )
    let _ = drv.execute(
      "INSERT INTO \"_Change_\" (\"tx_id\", \"layer\", \"entity\", \"row_id\", \"col_name\", \"old_val\", \"new_val\", \"subject_id\") SELECT 1, 0, 'c07x_order', 'bg_o_' || lpad(g::text, 5, '0'), 'buyer_addr', NULL, 'addr', 'bg_b_' || lpad(g::text, 5, '0') FROM generate_series(1, 5000) AS g",
      [],
    )
    let _ = drv.execute(
      "INSERT INTO \"_Idempotency_\" (\"interaction_name\", \"idempotency_key\", \"caller_id\", \"payload_sha256\", \"subject_id\", \"outcome_json\", \"created_at_ms\") SELECT 'mk_ord', 'ik_' || g, 'bg_b_' || lpad(g::text, 5, '0'), 'abc', 'bg_b_' || lpad(g::text, 5, '0'), '{}', 0 FROM generate_series(1, 5000) AS g",
      [],
    )
    let _ = drv.execute(
      "INSERT INTO \"_ExternalReceipt_\" (\"port_name\", \"correlation_key\", \"causal_root_key\", \"receipt_seq\", \"received_at_ms\", \"payload_json\", \"subject_entity\", \"subject_id\", \"created_at_ms\", \"updated_at_ms\") SELECT 'pay_gw', 'c_' || g, 'c07x_order:bg_o_' || lpad(g::text, 5, '0'), g, 0, '{}', 'c07x_buyer', 'bg_b_' || lpad(g::text, 5, '0'), 0, 0 FROM generate_series(1, 5000) AS g",
      [],
    )
    let _ = drv.execute(
      "INSERT INTO \"_CausalRoot_\" (\"causal_root_key\", \"_version\") SELECT 'c07x_order:bg_o_' || lpad(g::text, 5, '0'), 1 FROM generate_series(1, 5000) AS g ON CONFLICT DO NOTHING",
      [],
    )
    let _ = drv.execute(
      "INSERT INTO \"_ExternalProcessAttempt_\" (\"id\", \"tx_id\", \"process_name\", \"host_entity\", \"host_id\", \"attempt_fence\", \"op_idempotency_key\", \"idempotency_contract\", \"payload_json\", \"status\", \"attempts\", \"max_attempts\", \"base_backoff_ms\", \"max_backoff_ms\", \"timeout_ms\", \"next_attempt_at_ms\", \"subject_id\", \"created_at_ms\", \"updated_at_ms\") SELECT 'bg_ep_' || lpad(g::text, 5, '0'), 1, 'ep_c07x_pay', 'c07x_order', 'bg_o_' || lpad(g::text, 5, '0'), 1, 'bg_ok_' || g, 'atomic_idempotent', '{}', 'settled', 1, 3, 100, 1000, 5000, 0, 'bg_b_' || lpad(g::text, 5, '0'), 0, 0 FROM generate_series(1, 5000) AS g",
      [],
    )
    let _ = drv.execute("ANALYZE", [])

    let erase_ops = eng.compile_erase_subject_sql("c07x_buyer")
    assert_true(erase_ops.length() >= 7)
    for use_generic in [false, true] {
      let etx = drv.begin_transaction(@driver.IsolationLevel::ReadCommitted)
      if use_generic {
        let _ = etx.execute("SET LOCAL plan_cache_mode = force_generic_plan", [])
      }
      for op in erase_ops {
        let esql = match op {
          @sql_compiler.SqlPlanOp::SubjectTombstoneLock(sql~, ..) => sql
          @sql_compiler.SqlPlanOp::SubjectEraseTable(sql~, ..) => sql
          _ => fail("unexpected op in compile_erase_subject_sql")
        }
        let ex_rows = etx.query("EXPLAIN (COSTS OFF) " + esql, [
          @driver.SqlValue::Text("bg_b_00010"),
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
            "5k EXPLAIN Seq Scan (generic=\{use_generic}):\nSQL: \{esql}\nPLAN:\n\{plan_text}",
          )
        }
      }
      drv.rollback(etx)
    }
  })
}

///|
priv enum C06FullU {
  Witness
}

///|
priv enum C06FullChild {
  Witness
}

///|
priv enum C06FullKp {
  Witness
}

///|
priv enum C06FullUnrel {
  Witness
}

///|
async test "hardening_c06_c07_all_5_derived_personal_kinds_kp_nat_key_unique_vec_and_zero_overhead_unrelated" {
  @driver.with_isolated_pg_db("hardening_c06_5der", async fn(pg) {
    // Full end-to-end PG 18.7 proof across 2 subjects:
    // - SameRowScalar (`u_upper_tag`), Extremum (`u_latest_memo`), GroupAggregate (`u_sum_dec`),
    //   Lookup (`c_owner_email`), KeyedProjection (`kp_sum` with `_acc_sum_*` & `_kp_nat_key` on `kp_tag`),
    //   PLUS `NOT NULL` UNIQUE `Vector(4)` (`u_vec`) AND unrelated non-erasure entity `c06f_unrel` (0 extra SQL).
    let (auth_u, ent_u, (u_em, u_vec, u_srs, u_ext, u_agg)) = @ontology.define_entity(
      C06FullU::Witness,
      "c06f_u",
      fn(m) {
        let em = m.registered_personal_string(
          "email",
          subject_entity="c06f_u",
          subject_path=["id"],
          nullable=false,
        )
        let vc = m.registered_personal_vector(
          "u_vec",
          dims=4,
          subject_entity="c06f_u",
          subject_path=["id"],
          nullable=false,
        )
        let srs = m.derived_personal_string(
          "srs_email",
          subject_entity="c06f_u",
          subject_path=["id"],
          nullable=false,
        )
        let ext = m.derived_personal_string(
          "latest_memo",
          subject_entity="c06f_u",
          subject_path=["id"],
          nullable=true,
        )
        let agg = m.derived_personal_decimal(
          "sum_amt",
          precision=12,
          scale=2,
          subject_entity="c06f_u",
          subject_path=["id"],
          nullable=false,
        )
        (em, vc, srs, ext, agg)
      },
    )
    let (auth_c, _, (c_u, c_seq, c_memo, c_amt, c_ktag, c_lkp)) = @ontology.define_entity(
      C06FullChild::Witness,
      "c06f_c",
      fn(m) {
        let uf = m.fact_ref(ent_u, "user_id")
        let sq = m.fact_int("seq_n")
        let mm = m.registered_personal_string(
          "memo",
          subject_entity="c06f_u",
          subject_path=["user_id"],
          nullable=false,
        )
        let am = m.registered_personal_decimal(
          "amt",
          precision=10,
          scale=2,
          subject_entity="c06f_u",
          subject_path=["user_id"],
          nullable=false,
        )
        let kt = m.fact_personal_string(
          "kp_tag",
          subject_entity="c06f_u",
          subject_path=["user_id"],
          nullable=false,
        )
        let lk = m.derived_personal_string(
          "owner_email",
          subject_entity="c06f_u",
          subject_path=["user_id"],
          nullable=true,
        )
        (uf, sq, mm, am, kt, lk)
      },
    )
    let (auth_kp, _, (_kp_u, _kp_tag, kp_sum)) = @ontology.define_entity(
      C06FullKp::Witness,
      "c06f_kp",
      fn(m) {
        let uf = m.fact_ref(ent_u, "user_id")
        let kt = m.fact_personal_string(
          "kp_tag",
          subject_entity="c06f_u",
          subject_path=["user_id"],
          nullable=false,
        )
        let ks = m.derived_personal_decimal(
          "kp_sum",
          precision=12,
          scale=2,
          subject_entity="c06f_u",
          subject_path=["user_id"],
          nullable=false,
        )
        (uf, kt, ks)
      },
    )
    let (auth_un, _, un_v) = @ontology.define_entity(
      C06FullUnrel::Witness,
      "c06f_unrel",
      fn(m) { m.registered_int("v") },
    )

    let b_u = auth_u.export_birth(
      "bu",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_u, u_em, @ontology.Expr::Param("email")),
        @ontology.birth_set(auth_u, u_vec, @ontology.Expr::Param("vec")),
      ]),
    )
    let b_c = auth_c.export_birth(
      "bc",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_c, c_u, @ontology.Expr::Param("uid")),
        @ontology.birth_set(auth_c, c_seq, @ontology.Expr::Param("seq_n")),
        @ontology.birth_set(auth_c, c_memo, @ontology.Expr::Param("memo")),
        @ontology.birth_set(auth_c, c_amt, @ontology.Expr::Param("amt")),
        @ontology.birth_set(auth_c, c_ktag, @ontology.Expr::Param("kp_tag")),
      ]),
    )
    let b_un = auth_un.export_birth(
      "bun",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_un, un_v, @ontology.Expr::LitInt(1L)),
      ]),
    )
    let tr_un = auth_un.export_transition(
      "tun",
      body=@ontology.patch_stmt([
        @ontology.patch_add(auth_un, un_v, @ontology.Expr::LitInt(1L)),
      ]),
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c06f",
        entities=[
          auth_u.build_spec(
            uniques=[
              @ontology.UniqueConstraint::UniqueCols(
                name="uq_c06f_u_vec",
                cols=ReadOnlyArray::from_array(["u_vec"]),
              ),
            ],
            derived=[
              auth_u.define_derived(
                u_srs,
                @ontology.DerivedDef::SameRowScalar(
                  expr=@ontology.field_expr(u_em),
                ),
              ),
              auth_u.define_derived(
                u_ext,
                @ontology.DerivedDef::Extremum(
                  source_entity="c06f_c",
                  group_by_fks=ReadOnlyArray::from_array([
                    @ontology.FkPair::new("user_id"),
                  ]),
                  kind=@ontology.ExtremumKind::Latest,
                  order_col="seq_n",
                  value_col="memo",
                  filter=None,
                ),
              ),
              auth_u.define_derived(
                u_agg,
                @ontology.DerivedDef::GroupAggregate(
                  source_entity="c06f_c",
                  group_by_fks=ReadOnlyArray::from_array([
                    @ontology.FkPair::new("user_id"),
                  ]),
                  agg=@ontology.AggOp::Sum(@ontology.field_expr(c_amt)),
                  filter=None,
                ),
              ),
            ],
          ),
          auth_c.build_spec(
            foreign_keys=[
              {
                name: "fk_c06f_c_u",
                child_fk_col: "user_id",
                target_entity: "c06f_u",
                parent_ref_col: "id",
              },
            ],
            derived=[
              auth_c.define_derived(
                c_lkp,
                @ontology.DerivedDef::Lookup(
                  pointer_fk=@ontology.FkPair::new("user_id"),
                  target_entity="c06f_u",
                  target_col="email",
                ),
              ),
            ],
          ),
          auth_kp.build_spec(
            foreign_keys=[
              {
                name: "fk_c06f_kp_u",
                child_fk_col: "user_id",
                target_entity: "c06f_u",
                parent_ref_col: "id",
              },
            ],
            derived=[
              auth_kp.define_derived(
                kp_sum,
                @ontology.DerivedDef::keyed_projection(
                  source_entity="c06f_c",
                  key_cols=["user_id", "kp_tag"],
                  value_expr=@ontology.field_expr(c_amt),
                  reducer=Some(
                    @ontology.ProjectionReducer::Sum(
                      @ontology.field_expr(c_amt),
                    ),
                  ),
                ),
              ),
            ],
          ),
          auth_un.build_spec(),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "mk_u",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "email",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "vec",
                value_type: @ontology.ColumnValueType::Vector(dims=4),
                required: true,
              },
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
            "mk_c",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "uid",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "seq_n",
                value_type: @ontology.ColumnValueType::Int64,
                required: true,
              },
              {
                name: "memo",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "amt",
                value_type: @ontology.ColumnValueType::Decimal(
                  precision=10,
                  scale=2,
                ),
                required: true,
              },
              {
                name: "kp_tag",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_birth_action(
                "bc",
                b_c,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "mk_un",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_birth_action(
                "bun",
                b_un,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "bump_un",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_action(
                "aun",
                tr_un,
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

    let eng = @engine.Engine::open(pg, plan)

    // Verify unrelated interaction has ZERO subject-erasure gate overhead (zero required_erasure_gates,
    // zero AdvisoryFairnessGateTag; only its own ReadCommitted Shared group gate is allowed).
    let bump_un_ip = plan.interaction("bump_un").unwrap()
    assert_eq(bump_un_ip.required_erasure_gates.length(), 0)
    assert_eq(bump_un_ip.required_scc_gates.length(), 0)
    let _ = eng.dispatch(
      "mk_un",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("un_1"))]),
      ),
    )
    eng.reset_executed_op_tags()
    let _ = eng.dispatch(
      "bump_un",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("un_1"))]),
      ),
    )
    for tag in eng.executed_op_tags() {
      assert_true(tag != @sql_compiler.PlanOpTag::AdvisoryFairnessGateTag)
    }

    // Seed 3 subjects with all 5 derived Personal column kinds + UNIQUE Vector(4)
    for i = 1; i <= 3; i = i + 1 {
      let uid = "fu_\{i}"
      let _ = eng.dispatch(
        "mk_u",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text(uid)),
            ("email", @driver.SqlValue::Text("CANARY5D_EM_\{i}@ex.test")),
            ("vec", @driver.SqlValue::Text("[0.\{i},0.1,0.2,0.3]")),
          ]),
        ),
      )
      let _ = eng.dispatch(
        "mk_c",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("fc_\{i}")),
            ("uid", @driver.SqlValue::Text(uid)),
            ("seq_n", @driver.SqlValue::Int(i.to_int64())),
            ("memo", @driver.SqlValue::Text("CANARY5D_MEMO_\{i}")),
            (
              "amt",
              @driver.SqlValue::decimal_from_unscaled(
                @bigint.BigInt::from_int64(664100L + i.to_int64()),
                scale=2,
              ),
            ),
            ("kp_tag", @driver.SqlValue::Text("CANARY5D_KPTAG_\{i}")),
          ]),
        ),
      )
    }

    assert_true(
      eng.scan_canary_across_public_schema("CANARY5D_EM_1").total_hits > 0,
    )
    assert_true(eng.scan_canary_across_public_schema("6641.01").total_hits > 0)

    // Erase all 3 subjects sequentially: zero 23505 on UNIQUE Vector(4) / `_kp_nat_key`,
    // zero canary residue across all 5 derived kinds + hidden `_acc_sum_*`!
    for i = 1; i <= 3; i = i + 1 {
      let r = eng.erase_subject(subject_entity="c06f_u", subject_id="fu_\{i}")
      assert_true(r.subject_found)
    }
    assert_eq(eng.scan_canary_across_public_schema("CANARY5D_").total_hits, 0)
    assert_eq(eng.scan_canary_across_public_schema("6641.0").total_hits, 0)
  })
}
