///|
/// Phase 3 `M-01 / S1.2` real PostgreSQL 18.7 concurrent deadlock & lock-order regression tests:
/// - `R2-B-03`: Mode B `MixedFoldSetSinglePublish` pre-locks BOTH `fold_decls` AND `set_decls`
///   rows in a single ascending `"id" COLLATE "C" ASC FOR NO KEY UPDATE` statement (`deadlocks == 0`),
///   and safely falls back to Mode D when a `set_decl` reads a higher-rank entity.
/// - `R2-B-04`: Mode C `MatchUpFk` (including `parent_ref_col != "id"`, multi-cause, and multi-branch)
///   and `MatchByColEq(target_col="id", CausePkScalar)` / multi-branch pre-lock target rows in
///   `"id" COLLATE "C" ASC FOR NO KEY UPDATE` (`deadlocks == 0`, `0 Seq Scan`, single-row single-branch
///   regular path issues `0` extra lock SQL).

///|
priv enum P3R2B03Item {
  Witness
}

///|
priv enum P3R2B03Hi {
  Witness
}

///|
priv enum P3R2B04Parent {
  Witness
}

///|
priv enum P3R2B04Child {
  Witness
}

///|
priv enum P3R2B04Src {
  Witness
}

///|
priv enum P3R2B04Tgt {
  Witness
}

///|
async test "phase3_r2_b03_pg_mode_b_prelock: Mode B MixedFoldSetSinglePublish pre-locks fold U set rows in ascending id order (0 deadlocks) and falls back safely on higher-rank set EntityCol" {
  @driver.with_isolated_pg_db("p3_r2_b03", max_connections=6, async fn(pg_raw) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let (auth_it, _ent_it, (it_fx, it_flag)) = @ontology.define_entity(
      P3R2B03Item::Witness,
      "r2b03_item",
      fn(m) { (m.registered_int("fx"), m.registered_int("flag")) },
    )
    let (auth_hi, _ent_hi, hi_v) = @ontology.define_entity(
      P3R2B03Hi::Witness,
      "r2b03_z_hi",
      fn(m) { m.registered_int("v") },
    )
    let b_it = auth_it.export_birth(
      "b_it",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_it, it_fx, @ontology.Expr::LitInt(0L)),
        @ontology.birth_set(auth_it, it_flag, @ontology.Expr::LitInt(0L)),
      ]),
    )
    let b_hi = auth_hi.export_birth(
      "b_hi",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_hi, hi_v, @ontology.Expr::LitInt(7L)),
      ]),
    )
    let t_f1 = auth_it.export_transition(
      "t_f1",
      body=@ontology.patch_stmt([
        @ontology.patch_set(
          auth_it,
          it_fx,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Add,
            @ontology.field_expr(it_fx),
            @ontology.Expr::LitInt(10L),
          ),
        ),
      ]),
    )
    let t_f2 = auth_it.export_transition(
      "t_f2",
      body=@ontology.patch_stmt([
        @ontology.patch_set(
          auth_it,
          it_fx,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Add,
            @ontology.field_expr(it_fx),
            @ontology.Expr::LitInt(5L),
          ),
        ),
      ]),
    )
    let t_set_low = auth_it.export_transition(
      "t_set_low",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_it, it_flag, @ontology.Expr::LitInt(99L)),
      ]),
    )
    let t_set_from_hi = auth_it.export_transition(
      "t_set_from_hi",
      body=@ontology.patch_stmt([
        @ontology.patch_set(
          auth_it,
          it_flag,
          @ontology.Expr::EntityCol(
            entity="r2b03_z_hi",
            row_id_expr=@ontology.Expr::LitString("h1"),
            col="v",
          ),
        ),
      ]),
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "p3_r2_b03",
        entities=[auth_it.build_spec(), auth_hi.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new(
            "seed",
            params=[deact_param("rid", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_birth_action(
                "mk_it",
                b_it,
                id_expr=@ontology.Expr::Param("rid"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new("seed_hi", actions=[
            @ontology.bind_birth_action(
              "mk_hi",
              b_hi,
              id_expr=@ontology.Expr::LitString("h1"),
            ),
          ]),
          // Fold targets `r9`, Set targets `r1` (`r1 < r9`):
          // Without locking `fold_decls U set_decls` in Statement 1, Mode B locks `r9` first
          // then updates `r1`, deadlocking (40P01) against any PK-ascending lock (`r1 -> r9`)!
          @ontology.InteractionDecl::new("mix_fold_r9_set_r1", actions=[
            @ontology.bind_action(
              "a_f1",
              t_f1,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="r9"),
              order=Some(@ontology.OrderSpec::ConstOrder(1L)),
              binding_ordinal=1,
            ),
            @ontology.bind_action(
              "a_f2",
              t_f2,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="r9"),
              order=Some(@ontology.OrderSpec::ConstOrder(2L)),
              binding_ordinal=2,
            ),
            @ontology.bind_action(
              "a_set",
              t_set_low,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="r1"),
              binding_ordinal=3,
            ),
          ]),
          // Set reads higher-rank entity `r2b03_z_hi`: must safely fall back to Mode D.
          @ontology.InteractionDecl::new("mix_set_reads_hi", actions=[
            @ontology.bind_action(
              "a_f1",
              t_f1,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="r9"),
              order=Some(@ontology.OrderSpec::ConstOrder(1L)),
              binding_ordinal=1,
            ),
            @ontology.bind_action(
              "a_f2",
              t_f2,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="r9"),
              order=Some(@ontology.OrderSpec::ConstOrder(2L)),
              binding_ordinal=2,
            ),
            @ontology.bind_action(
              "a_set_hi",
              t_set_from_hi,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="r1"),
              binding_ordinal=3,
            ),
          ]),
        ],
      ),
    ])

    assert_eq(
      plan.interaction("mix_fold_r9_set_r1").unwrap().layers[0].mixed_fold_set_entities.length(),
      1,
    )
    let eng = @engine.Engine::open(pg, plan, max_retries=1)
    for rid in ["r1", "r9"] {
      let _ = eng.dispatch(
        "seed",
        input=@engine.DispatchInput::new(
          params=Map([("rid", @driver.SqlValue::Text(rid))]),
        ),
      )
    }
    let _ = eng.dispatch("seed_hi")

    // Concurrent race:
    // - Tx1 (`mix_fold_r9_set_r1`) pauses 0.25s right after Statement 1 (`FOR NO KEY UPDATE`).
    // - Tx2 waits 0.05s, then acquires `r1` -> `r9` in strict PK-ascending order (`FOR NO KEY UPDATE`).
    // On unfixed Mode B: Tx1 locks `r9` only -> Tx2 locks `r1` and blocks on `r9` -> Tx1 wakes and
    // tries to update `r1` -> deterministic PG 18.7 40P01 deadlock!
    // After fix: Tx1 Statement 1 locks `r1`, `r9` in ascending order -> Tx2 blocks cleanly on `r1` -> 0 deadlocks!
    let delay_drv : B06DelayDriver = {
      inner: pg,
      trigger_substr: "FOR NO KEY UPDATE",
      sleep_sec: "0.25",
      tx_fired: Map([]),
    }
    let delay_as_drv : &@driver.DatabaseDriver = delay_drv
    let eng_conc = @engine.Engine::new(delay_as_drv, plan, max_retries=1)
    eng_conc.reset_executed_op_tags()

    let dl_before = c46_pg_deadlocks(pg)
    let mut err1 : String? = None
    let mut err2 : String? = None

    @async.with_task_group(fn(group) {
      group.spawn_bg(async fn() {
        let r : Result[@engine.DispatchResult, @engine.EngineError] = Ok(
          eng_conc.dispatch("mix_fold_r9_set_r1"),
        ) catch {
          e => Err(e)
        }
        match r {
          Ok(_) => ()
          Err(e) => err1 = Some(Show::to_string(e))
        }
      })
      group.spawn_bg(async fn() {
        let r : Result[Unit, Error] = try {
          let tx = pg.begin_transaction(@driver.IsolationLevel::ReadCommitted)
          let _ = tx.query("SELECT pg_sleep(0.05)", [])
          let _ = tx.query(
            "SELECT \"id\" FROM \"r2b03_item\" WHERE \"id\" = 'r1' FOR NO KEY UPDATE",
            [],
          )
          let _ = tx.query(
            "SELECT \"id\" FROM \"r2b03_item\" WHERE \"id\" = 'r9' FOR NO KEY UPDATE",
            [],
          )
          pg.commit(tx)
          Ok(())
        } catch {
          e => Err(e)
        }
        match r {
          Ok(_) => ()
          Err(e) =>
            err2 = Some(
              match e {
                @driver.DriverError::RetryableConflict(sqlstate~, message~) => {
                  let st = sqlstate.unwrap_or("")
                  "RetryableConflict(\{st}): \{message}"
                }
                other => Show::to_string(other)
              },
            )
        }
      })
    })

    let dl_delta = c46_pg_deadlocks(pg) - dl_before
    if err1 is Some(e) {
      fail("R2-B-03 Mode B tx failed (deadlocks_delta=\{dl_delta}): \{e}")
    }
    if err2 is Some(e) {
      fail("R2-B-03 PK-asc tx failed (deadlocks_delta=\{dl_delta}): \{e}")
    }
    assert_eq(dl_delta, 0L)

    // Verify Mode B (`MixedFoldSetSinglePublishTag`) actually executed (did NOT silently fall back to Mode D)
    let mut saw_mode_b = false
    for tag in eng_conc.executed_op_tags() {
      if tag == @sql_compiler.PlanOpTag::MixedFoldSetSinglePublishTag {
        saw_mode_b = true
      }
    }
    assert_true(saw_mode_b)
    let rows = eng.read_table("r2b03_item")
    assert_eq(deact_row_int(deact_find_row(rows, "r9"), "fx"), 15L)
    assert_eq(deact_row_int(deact_find_row(rows, "r1"), "flag"), 99L)

    // Verify higher-rank `set_decl` EntityCol safely falls back to Mode D and commits cleanly
    eng.reset_executed_op_tags()
    let _ = eng.dispatch("mix_set_reads_hi")
    let mut hi_used_mode_b = false
    for tag in eng.executed_op_tags() {
      if tag == @sql_compiler.PlanOpTag::MixedFoldSetSinglePublishTag {
        hi_used_mode_b = true
      }
    }
    assert_false(hi_used_mode_b)
    let rows2 = eng.read_table("r2b03_item")
    assert_eq(deact_row_int(deact_find_row(rows2, "r9"), "fx"), 30L)
    assert_eq(deact_row_int(deact_find_row(rows2, "r1"), "flag"), 7L)
  })
}

///|
async test "phase3_r2_b04_pg_match_up_fk_and_multi_id_lock: Mode C MatchUpFk(alt parent_ref_col), multi-cause MatchByColEq(id), and multi-branch pre-lock in ascending id order (0 deadlocks, 0 Seq Scan, 0 extra SQL on single-row single-branch)" {
  @driver.with_isolated_pg_db("p3_r2_b04", max_connections=6, async fn(pg_raw) {
    let pg : &@driver.DatabaseDriver = pg_raw
    // --- Part A: MatchUpFk with parent_ref_col != "id" (`code`) ---
    // `code='c1'` -> `id='p9'`, `code='c2'` -> `id='p1'`.
    // Without OrderedLateralLock on MatchUpFk, PG scans `code` index and locks `p9` before `p1`,
    // deadlocking (40P01) against a concurrent PK-ascending tx (`p1 -> p9`)!
    let (auth_p, _ent_p, (p_code, p_bal)) = @ontology.define_entity(
      P3R2B04Parent::Witness,
      "r2b04_parent",
      fn(m) { (m.fact_string("code"), m.registered_int("bal")) },
    )
    let (auth_c, ent_c, (c_pcode, c_grp, c_st)) = @ontology.define_entity(
      P3R2B04Child::Witness,
      "r2b04_child",
      fn(m) {
        (
          m.fact_string("parent_code"),
          m.fact_string("grp"),
          m.state_col("state", states=["open", "done"], initial_states=["open"]),
        )
      },
    )
    // --- Part B: MatchByColEq(target_col="id", CausePkScalar) multi-cause & multi-branch ---
    let (auth_s, ent_s, (s_grp, s_st)) = @ontology.define_entity(
      P3R2B04Src::Witness,
      "r2b04_src",
      fn(m) {
        (
          m.fact_string("grp"),
          m.state_col("state", states=["open", "done"], initial_states=["open"]),
        )
      },
    )
    let (auth_t, _ent_t, (t_bal, t_flag)) = @ontology.define_entity(
      P3R2B04Tgt::Witness,
      "r2b04_tgt",
      fn(m) { (m.registered_int("bal"), m.registered_int("flag")) },
    )

    let t_p_add = auth_p.export_transition(
      "t_p_add",
      body=@ontology.patch_stmt([
        @ontology.patch_add(auth_p, p_bal, @ontology.Expr::LitInt(10L)),
      ]),
    )
    let t_c_close = auth_c.export_transition(
      "t_c_close",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([@ontology.patch_state(auth_c, c_st, "done")]),
    )
    let t_s_close = auth_s.export_transition(
      "t_s_close",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([@ontology.patch_state(auth_s, s_st, "done")]),
    )
    let t_t_add = auth_t.export_transition(
      "t_t_add",
      body=@ontology.patch_stmt([
        @ontology.patch_add(auth_t, t_bal, @ontology.Expr::LitInt(5L)),
      ]),
    )
    let t_t_flag = auth_t.export_transition(
      "t_t_flag",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_t, t_flag, @ontology.Expr::LitInt(1L)),
      ]),
    )
    let _ = p_code
    let _ = c_pcode
    let _ = c_grp
    let _ = s_grp

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "p3_r2_b04",
        entities=[
          auth_p.build_spec(uniques=[
            @ontology.UniqueConstraint::UniqueCols(
              name="uq_r2b04_p_code",
              cols=ReadOnlyArray::from_array(["code"]),
            ),
          ]),
          auth_c.build_spec(),
          auth_s.build_spec(),
          auth_t.build_spec(),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "close_children",
            params=[deact_param("grp", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "do_close_c",
                t_c_close,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="grp",
                  scalar=@ontology.ScalarRef::ParamScalar("grp"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "close_srcs",
            params=[deact_param("grp", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "do_close_s",
                t_s_close,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="grp",
                  scalar=@ontology.ScalarRef::ParamScalar("grp"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
          // Multi-branch MatchConst on `r2b04_tgt` (`t9` then `t1`)
          @ontology.InteractionDecl::new("multi_branch_tgt", actions=[
            @ontology.bind_action(
              "mb_1",
              t_t_add,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="t9"),
              binding_ordinal=1,
            ),
            @ontology.bind_action(
              "mb_2",
              t_t_flag,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="t1"),
              binding_ordinal=2,
            ),
          ]),
          // Single-row single-branch regular path on `r2b04_tgt` (must issue 0 OrderedLateralLock!)
          @ontology.InteractionDecl::new(
            "single_row_tgt",
            params=[deact_param("tid", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "sr_1",
                t_t_add,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("tid"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
        ],
        cascade_rules=[
          @ontology.bind_transition_on_enter(
            "r_upfk_code",
            ent_c,
            cause_state="done",
            t_p_add,
            match_spec=@ontology.MatchSpec::MatchUpFk(
              fk_col="parent_code",
              parent_ref_col="code",
            ),
          ),
          @ontology.bind_transition_on_enter(
            "r_by_id_cpk",
            ent_s,
            cause_state="done",
            t_t_add,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="id",
              scalar=@ontology.ScalarRef::CausePkScalar,
              extra_filter=None,
            ),
          ),
        ],
      ),
    ])

    let eng = @engine.Engine::open(pg, plan, max_retries=1)
    // Seed 5,000 background parents + children so EXPLAIN verifies 0 Seq Scan on MatchUpFk pre-lock!
    let _ = pg.execute(
      "INSERT INTO \"r2b04_parent\" (\"id\", \"code\", \"bal\") VALUES ('p9', 'c1', 0), ('p1', 'c2', 0) UNION ALL SELECT 'p_bg_' || LPAD(g::text, 5, '0'), 'c_bg_' || LPAD(g::text, 5, '0'), 0 FROM generate_series(1, 5000) AS g",
      [],
    )
    let _ = pg.execute(
      "INSERT INTO \"r2b04_child\" (\"id\", \"parent_code\", \"grp\", \"state\") VALUES ('ch1', 'c1', 'g1', 'open'), ('ch2', 'c2', 'g1', 'open') UNION ALL SELECT 'ch_bg_' || LPAD(g::text, 5, '0'), 'c_bg_' || LPAD(g::text, 5, '0'), 'g_bg', 'open' FROM generate_series(1, 5000) AS g",
      [],
    )
    let _ = pg.execute("ANALYZE \"r2b04_parent\"", [])
    let _ = pg.execute("ANALYZE \"r2b04_child\"", [])

    // Part A1: Concurrent deadlock test — Tx2 holds `p1` for 0.25s then locks `p9`.
    // Tx1 (`close_children`) starts at t=0.05s.
    // On unfixed Mode C: Tx1 UPDATE scans `code` index -> locks `p9` FIRST -> blocks on `p1` ->
    // Tx2 wakes and blocks on `p9` -> deterministic PG 18.7 40P01 deadlock!
    // After fix: Tx1 OrderedLateralLock sorts (`p1`, `p9`) ASC -> blocks on `p1` first -> 0 deadlocks!
    let dl_before = c46_pg_deadlocks(pg)
    let mut err_a1 : String? = None
    let mut err_a2 : String? = None

    @async.with_task_group(fn(group) {
      group.spawn_bg(async fn() {
        let r : Result[Unit, Error] = try {
          let tx = pg.begin_transaction(@driver.IsolationLevel::ReadCommitted)
          let _ = tx.query(
            "SELECT \"id\" FROM \"r2b04_parent\" WHERE \"id\" = 'p1' FOR NO KEY UPDATE",
            [],
          )
          let _ = tx.query("SELECT pg_sleep(0.25)", [])
          let _ = tx.query(
            "SELECT \"id\" FROM \"r2b04_parent\" WHERE \"id\" = 'p9' FOR NO KEY UPDATE",
            [],
          )
          pg.commit(tx)
          Ok(())
        } catch {
          e => Err(e)
        }
        match r {
          Ok(_) => ()
          Err(e) => err_a1 = Some(Show::to_string(e))
        }
      })
      group.spawn_bg(async fn() {
        let r : Result[@engine.DispatchResult, Error] = try {
          let _ = pg.query("SELECT pg_sleep(0.05)", [])
          Ok(
            eng.dispatch(
              "close_children",
              input=@engine.DispatchInput::new(
                params=Map([("grp", @driver.SqlValue::Text("g1"))]),
              ),
            ),
          )
        } catch {
          e => Err(e)
        }
        match r {
          Ok(_) => ()
          Err(e) => err_a2 = Some(Show::to_string(e))
        }
      })
    })

    let dl_delta_a = c46_pg_deadlocks(pg) - dl_before
    if err_a1 is Some(e) {
      fail("R2-B-04 Part A PK-asc tx failed (dl=\{dl_delta_a}): \{e}")
    }
    if err_a2 is Some(e) {
      fail("R2-B-04 Part A MatchUpFk tx failed (dl=\{dl_delta_a}): \{e}")
    }
    assert_eq(dl_delta_a, 0L)
    let p_rows = eng.read_table("r2b04_parent")
    assert_eq(deact_row_int(deact_find_row(p_rows, "p1"), "bal"), 10L)
    assert_eq(deact_row_int(deact_find_row(p_rows, "p9"), "bal"), 10L)

    // Part A2: Verify 5,000-row EXPLAIN (COSTS OFF) on captured MatchUpFk OrderedLateralLock has 0 Seq Scan!
    let _ = pg.execute(
      "UPDATE \"r2b04_child\" SET \"state\" = 'open' WHERE \"grp\" = 'g1'",
      [],
    )
    let cap = B01SqlCaptureDriver::new(pg)
    let cap_eng = @engine.Engine::new(cap, plan, max_retries=1)
    cap.captured.clear()
    let _ = cap_eng.dispatch(
      "close_children",
      input=@engine.DispatchInput::new(
        params=Map([("grp", @driver.SqlValue::Text("g1"))]),
      ),
    )
    let mut found_upfk_lock = false
    for pair in cap.captured {
      if pair.0.contains("FROM \"r2b04_parent\"") &&
        pair.0.contains("ORDER BY t.\"id\" COLLATE \"C\" ASC FOR NO KEY UPDATE") {
        found_upfk_lock = true
        let tx = pg.begin_transaction(@driver.IsolationLevel::ReadCommitted)
        let erows = tx.query("EXPLAIN (COSTS OFF) " + pair.0, pair.1)
        let pbuf = StringBuilder()
        for er in erows {
          match er.get_at(0) {
            Some(@driver.SqlValue::Text(line)) => {
              pbuf.write_string(line)
              pbuf.write_char('\n')
            }
            _ => ()
          }
        }
        pg.rollback(tx)
        assert_false(pbuf.to_string().contains("Seq Scan"))
      }
    }
    assert_true(found_upfk_lock)

    // Part B: MatchByColEq(target_col="id", CausePkScalar) multi-cause & multi-branch
    // Insert `t9` BEFORE `t1` in heap order so an unguarded Bitmap/Seq scan locks `t9` before `t1`!
    let _ = pg.execute(
      "INSERT INTO \"r2b04_tgt\" (\"id\", \"bal\", \"flag\") VALUES ('t9', 0, 0), ('t1', 0, 0)",
      [],
    )
    let _ = pg.execute(
      "INSERT INTO \"r2b04_src\" (\"id\", \"grp\", \"state\") VALUES ('t9', 'sg1', 'open'), ('t1', 'sg1', 'open')",
      [],
    )
    cap.captured.clear()
    cap_eng.reset_executed_op_tags()
    let _ = cap_eng.dispatch(
      "close_srcs",
      input=@engine.DispatchInput::new(
        params=Map([("grp", @driver.SqlValue::Text("sg1"))]),
      ),
    )
    let mut found_id_cpk_lock = false
    for pair in cap.captured {
      if pair.0.contains("FROM \"r2b04_tgt\"") &&
        pair.0.contains("FOR NO KEY UPDATE") {
        found_id_cpk_lock = true
      }
    }
    assert_true(found_id_cpk_lock)

    // Multi-branch MatchConst (`t9` + `t1`) MUST also emit OrderedLateralLock before UPDATE!
    cap.captured.clear()
    let _ = cap_eng.dispatch("multi_branch_tgt")
    let mut found_mb_lock = false
    for pair in cap.captured {
      if pair.0.contains("FROM \"r2b04_tgt\"") &&
        pair.0.contains("ORDER BY") &&
        pair.0.contains("FOR NO KEY UPDATE") {
        found_mb_lock = true
      }
    }
    assert_true(found_mb_lock)

    // Single-row single-branch regular path (`single_row_tgt`) MUST emit 0 OrderedLateralLock SQLs!
    cap.captured.clear()
    cap_eng.reset_executed_op_tags()
    let _ = cap_eng.dispatch(
      "single_row_tgt",
      input=@engine.DispatchInput::new(
        params=Map([("tid", @driver.SqlValue::Text("t1"))]),
      ),
    )
    for tag in cap_eng.executed_op_tags() {
      assert_true(tag != @sql_compiler.PlanOpTag::OrderedLateralLockTag)
    }
  })
}
