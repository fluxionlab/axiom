///|
/// Regression suite for `DEF-C48-01` + `c49` audit adjacent boundaries & `N-17`
/// (`M-05 / S5.1` final structural closure, red-first on `6b230280`):
///   - (a) `c48_probe_1`: Mode D mutable `Registered` FK move (`NULL -> "mh2"`) driving
///         mid-rank `GroupAggregate` host `p48_d2host` (`ord=2`) in coupled segment with
///         `p48_d3` (`ord=3`): proves `"mh2"` is pre-locked in `load_s0_snapshot_in_tx`
///         before `p48_d3`, 2-conn `G_tbl` interleaving yields `deadlocks == 0`, and
///         5,000-row `EXPLAIN (COSTS OFF)` (`default` & `force_generic_plan`) has `0 Seq Scan`.
///   - (b) `c48_probe_2`: Mode D immutable `Fact` FK (`"mh2"`) driving mid-rank host
///         `p48_h2host` (`ord=2`) that is ALSO partially scoped on `"mh1"` via `EntityCol`
///         in `p48_h3` (`ord=3`): proves non-empty `pks` does NOT bypass pre-lock guard,
///         both `"mh1"` and `"mh2"` are locked before `p48_h3`, 2-conn `G_tbl` interleaving
///         yields `deadlocks == 0`, and 5,000-row `EXPLAIN` has `0 Seq Scan`.
///   - (c) `c48_probe_3`: Mode A `CrossTableWarSiblingCte` where `G_tbl` topological order
///         (`p48_w_m < p48_w_a`) is opposite to lexical order (`"p48_w_a" < "p48_w_m"`):
///         proves sibling `UPDATE` CTEs lock strictly in `G_tbl` order `["p48_w_m", "p48_w_a"]`.
///   - (d) `c49` adjacent boundaries & `N-17`:
///         (i) multi-`DerivedDef` on same low-rank host (no `added_any` masking of DB-read FK);
///         (ii) partially-scoped low-rank `KeyedProjection` host fallback pre-lock;
///         (iii) multi-subject `enforce_subject_not_erased_in_tx` `FOR SHARE` follows `G_tbl`
///               even when `G_tbl` is reverse-lexical (`p48_subj_z < p48_subj_a`).

///|
priv enum C48Root1 {
  Witness
}

///|
priv enum C48D2Host {
  Witness
}

///|
priv enum C48D1 {
  Witness
}

///|
priv enum C48D3 {
  Witness
}

///|
priv enum C48Root2 {
  Witness
}

///|
priv enum C48H2Host {
  Witness
}

///|
priv enum C48H1 {
  Witness
}

///|
priv enum C48H3 {
  Witness
}

///|
priv enum C48WarX {
  Witness
}

///|
priv enum C48WarM {
  Witness
}

///|
priv enum C48WarA {
  Witness
}

///|
priv enum C48Root4 {
  Witness
}

///|
priv enum C48MHost {
  Witness
}

///|
priv enum C48MSrc {
  Witness
}

///|
priv enum C48M3 {
  Witness
}

///|
priv enum C48Root5 {
  Witness
}

///|
priv enum C48KpHost {
  Witness
}

///|
priv enum C48KpSrc {
  Witness
}

///|
priv enum C48Kp3 {
  Witness
}

///|
priv enum C48SubjZ {
  Witness
}

///|
priv enum C48SubjA {
  Witness
}

///|
async fn c48_assert_explain_zero_seq_scan(
  pg : &@driver.DatabaseDriver,
  label : String,
  captured : Array[(String, Array[@driver.SqlValue])],
) -> Unit raise Error {
  for mode in ["default", "force_generic_plan"] {
    let etx = pg.begin_transaction(@driver.IsolationLevel::ReadCommitted)
    if mode == "force_generic_plan" {
      let _ = etx.execute("SET LOCAL plan_cache_mode = force_generic_plan", [])
    }
    for entry in captured {
      let sql = entry.0
      let params = entry.1
      if sql.has_prefix("SET ") ||
        sql.has_prefix("SHOW ") ||
        sql.has_prefix("CREATE ") ||
        sql.has_prefix("LOCK TABLE ") ||
        sql.contains("pg_advisory") {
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
      let plan_str = pbuf.to_string()
      if plan_str.contains("Seq Scan") {
        pg.rollback(etx) catch {
          _ => ()
        }
        fail(
          "[\{label} / \{mode}] unexpected Seq Scan!\nSQL: \{sql}\nPLAN:\n\{plan_str}",
        )
      }
    }
    pg.rollback(etx) catch {
      _ => ()
    }
  }
}

///|
/// Checks whether `captured` contains a `FoldReadLocked` on `host_ent` that locks `target_pk`
/// (either via full-table lock, or via `$1` array containing `target_pk`, or by evaluating
/// the captured `FoldReadLocked` SELECT against `pg` and verifying `target_pk` is returned)
/// STRICTLY BEFORE the first lock on `later_ent`.
async fn c48_assert_host_row_locked_before_entity(
  pg : &@driver.DatabaseDriver,
  label : String,
  captured : Array[(String, Array[@driver.SqlValue])],
  host_ent : String,
  target_pk : String,
  later_ent : String,
) -> Unit raise Error {
  let q_host = "\"\{host_ent}\""
  let q_later = "\"\{later_ent}\""
  let mut host_locked_target_idx : Int32 = -1
  let mut later_first_lock_idx : Int32 = -1

  for i = 0; i < captured.length(); i = i + 1 {
    let sql = captured[i].0
    let params = captured[i].1
    if later_first_lock_idx < 0 {
      let locks_later = (
          (sql.contains("FOR NO KEY UPDATE") || sql.contains("FOR UPDATE")) &&
          sql.contains("FROM \{q_later}")
        ) ||
        sql.contains("UPDATE \{q_later} ")
      if locks_later {
        later_first_lock_idx = i
      }
    }
    if host_locked_target_idx < 0 &&
      sql.has_prefix("SELECT \"id\", \"_version\"") &&
      sql.contains("FROM \{q_host}") &&
      sql.contains("FOR NO KEY UPDATE") {
      // Execute the exact captured SELECT (inside a rolled-back read tx) to verify
      // whether `target_pk` was actually in the locked row set!
      let rtx = pg.begin_transaction(@driver.IsolationLevel::ReadCommitted)
      let rows = rtx.query(sql, params)
      pg.rollback(rtx) catch {
        _ => ()
      }
      for r in rows {
        if r.get("id") == Some(@driver.SqlValue::Text(target_pk)) {
          host_locked_target_idx = i
          break
        }
      }
    }
  }
  if later_first_lock_idx < 0 {
    fail("[\{label}] expected a lock on \{later_ent}, found none")
  }
  if host_locked_target_idx < 0 || host_locked_target_idx > later_first_lock_idx {
    fail(
      "[\{label}] C48_SCOPE_LEAK: \{host_ent}('\{target_pk}') was NOT pre-locked before \{later_ent} (host_idx=\{host_locked_target_idx}, later_idx=\{later_first_lock_idx})",
    )
  }
}

///|
/// Deterministic 2-connection deadlock probe:
/// Conn B locks `host_ent(host_pk)` FIRST (in strict `G_tbl` order), pauses briefly via
/// `pg_sleep(0.08)` so `dispatch_fn` starts and reaches `host_ent` (or `later_ent` if
/// `host_ent(host_pk)` was NOT pre-locked!), then locks `later_ent(later_pk)`.
/// Under strict `G_tbl` order (`host_ent < later_ent`), `dispatch_fn` blocks cleanly on
/// `host_ent(host_pk)` until Conn B commits (`deadlocks == 0`). If `dispatch_fn` locks
/// `later_ent(later_pk)` BEFORE `host_ent(host_pk)`, PostgreSQL deterministically raises
/// `40P01` deadlock (`deadlocks` delta >= 1)!
async fn c48_run_two_conn_deadlock_probe(
  pg : &@driver.DatabaseDriver,
  host_ent : String,
  host_pk : String,
  later_ent : String,
  later_pk : String,
  dispatch_fn : async () -> Unit raise Error,
) -> Int64 raise Error {
  let dl_before = c46_pg_deadlocks(pg)
  let q_host = "\"\{host_ent}\""
  let q_later = "\"\{later_ent}\""
  let tx_b = pg.begin_transaction(@driver.IsolationLevel::ReadCommitted)
  // Conn B acquires lock 1: `host_ent(host_pk)` (lower `G_tbl` rank)
  let _ = tx_b.query(
    "SELECT \"id\" FROM \{q_host} WHERE \"id\" = $1::text FOR NO KEY UPDATE",
    [@driver.SqlValue::Text(host_pk)],
  )
  @async.with_task_group(fn(group) {
    group.spawn_bg(async fn() { dispatch_fn() })
    group.spawn_bg(async fn() {
      // Give `dispatch_fn` time to lock its first rows before Conn B requests `later_ent(later_pk)`
      let _ = tx_b.query("SELECT pg_sleep(0.08)", [])
      let _ = tx_b.query(
        "SELECT \"id\" FROM \{q_later} WHERE \"id\" = $1::text FOR NO KEY UPDATE",
        [@driver.SqlValue::Text(later_pk)],
      ) catch {
        _ => {
          pg.rollback(tx_b) catch {
            _ => ()
          }
          return
        }
      }
      pg.commit(tx_b) catch {
        _ => pg.rollback(tx_b) catch { _ => () }
      }
    })
  })
  c46_pg_deadlocks(pg) - dl_before
}

///|
async test "def_c48_01_a: Mode D mutable FK move (NULL -> mh2) pre-locks new mid-rank host before higher-rank entity, 0 deadlocks, and 5k EXPLAIN 0 Seq Scan" {
  @driver.with_isolated_pg_db("def_c48_01a", max_connections=6, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let (auth_r, ent_r, r_st) = @ontology.define_entity(
      C48Root1::Witness,
      "p48_0root",
      fn(m) {
        m.state_col("state", states=["open", "closed"], initial_states=["open"])
      },
    )
    let (auth_mh, ent_mh, mh_cnt) = @ontology.define_entity(
      C48D2Host::Witness,
      "p48_d2host",
      fn(m) { m.derived_int("closed_cnt") },
    )
    let (auth_d1, _ent_d1, (d1_r, d1_mh, d1_st, d1_val)) = @ontology.define_entity(
      C48D1::Witness,
      "p48_d1",
      fn(m) {
        (
          m.fact_ref(ent_r, "root_id"),
          m.registered_ref(ent_mh, "mh_id", nullable=true),
          m.state_col("state", states=["open", "closed"], initial_states=[
            "open",
          ]),
          m.registered_int("val"),
        )
      },
    )
    let (auth_d3, _ent_d3, (d3_r, d3_st, d3_seen)) = @ontology.define_entity(
      C48D3::Witness,
      "p48_d3",
      fn(m) {
        (
          m.fact_ref(ent_r, "root_id"),
          m.state_col("state", states=["open", "closed"], initial_states=[
            "open",
          ]),
          m.registered_int("seen_d1"),
        )
      },
    )

    let b_r = auth_r.export_birth(
      "b_r",
      body=@ontology.patch_stmt([@ontology.birth_state(auth_r, r_st, "open")]),
    )
    let t_r_close = auth_r.export_transition(
      "t_r_close",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([@ontology.patch_state(auth_r, r_st, "closed")]),
    )
    let b_mh = auth_mh.export_birth("b_mh", body=@ontology.patch_stmt([]))
    let b_d1 = auth_d1.export_birth(
      "b_d1",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_d1, d1_r, @ontology.Expr::Param("root_id")),
        @ontology.birth_set(auth_d1, d1_mh, @ontology.Expr::LitNull),
        @ontology.birth_state(auth_d1, d1_st, "open"),
        @ontology.birth_set(auth_d1, d1_val, @ontology.Expr::LitInt(11L)),
      ]),
    )
    // Mutable FK move: `mh_id: NULL -> Param("target_mh")`!
    let t_d1_close = auth_d1.export_transition(
      "t_d1_close",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_d1, d1_st, "closed"),
        @ontology.patch_set(auth_d1, d1_mh, @ontology.Expr::Param("target_mh")),
        @ontology.patch_set(auth_d1, d1_val, @ontology.Expr::LitInt(99L)),
      ]),
    )
    let b_d3 = auth_d3.export_birth(
      "b_d3",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_d3, d3_r, @ontology.Expr::Param("root_id")),
        @ontology.birth_state(auth_d3, d3_st, "open"),
        @ontology.birth_set(auth_d3, d3_seen, @ontology.Expr::LitInt(0L)),
      ]),
    )
    let t_d3_close = auth_d3.export_transition(
      "t_d3_close",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_d3, d3_st, "closed"),
        @ontology.patch_set(
          auth_d3,
          d3_seen,
          @ontology.Expr::EntityCol(
            entity="p48_d1",
            row_id_expr=@ontology.Expr::Param("d1_id"),
            col="val",
          ),
        ),
      ]),
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "def_c48_probe1",
        entities=[
          auth_r.build_spec(),
          auth_mh.build_spec(derived=[
            auth_mh.define_derived(
              mh_cnt,
              @ontology.DerivedDef::GroupAggregate(
                source_entity="p48_d1",
                group_by_fks=ReadOnlyArray::from_array([
                  @ontology.FkPair::new("mh_id"),
                ]),
                agg=@ontology.AggOp::Count,
                filter=Some(
                  @ontology.Expr::Binary(
                    @ontology.BinaryOp::Eq,
                    @ontology.field_expr(d1_st),
                    @ontology.Expr::LitString("closed"),
                  ),
                ),
              ),
            ),
          ]),
          auth_d1.build_spec(),
          auth_d3.build_spec(),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "mk_p1",
            params=[
              deact_param("root_id", @ontology.ColumnValueType::Text),
              deact_param("mh_id", @ontology.ColumnValueType::Text),
              deact_param("d1_id", @ontology.ColumnValueType::Text),
              deact_param("d3_id", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "a_r",
                b_r,
                id_expr=@ontology.Expr::Param("root_id"),
              ),
              @ontology.bind_birth_action(
                "a_mh",
                b_mh,
                id_expr=@ontology.Expr::Param("mh_id"),
              ),
              @ontology.bind_birth_action(
                "a_d1",
                b_d1,
                id_expr=@ontology.Expr::Param("d1_id"),
              ),
              @ontology.bind_birth_action(
                "a_d3",
                b_d3,
                id_expr=@ontology.Expr::Param("d3_id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "close_p1",
            params=[
              deact_param("root_id", @ontology.ColumnValueType::Text),
              deact_param("d1_id", @ontology.ColumnValueType::Text),
              deact_param("target_mh", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_action(
                "a_close_r",
                t_r_close,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("root_id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
        ],
        cascade_rules=[
          @ontology.bind_transition_on_enter(
            "r_d1",
            ent_r,
            cause_state="closed",
            t_d1_close,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="root_id",
              scalar=@ontology.ScalarRef::CausePkScalar,
              extra_filter=None,
            ),
          ),
          @ontology.bind_transition_on_enter(
            "r_d3",
            ent_r,
            cause_state="closed",
            t_d3_close,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="root_id",
              scalar=@ontology.ScalarRef::CausePkScalar,
              extra_filter=None,
            ),
          ),
        ],
      ),
    ])

    let ord : Map[String, Int32] = Map([])
    for pair in plan.table_write_graph().entity_lock_order {
      ord[pair.0] = pair.1
    }
    assert_true(ord["p48_d1"] < ord["p48_d2host"])
    assert_true(ord["p48_d2host"] < ord["p48_d3"])

    let cap_drv : DeactLiveCaptureDriver = {
      inner: pg,
      captured: [],
      tx_map: Map([]),
    }
    let cap_as_drv : &@driver.DatabaseDriver = cap_drv
    let eng = @engine.Engine::open(cap_as_drv, plan, max_retries=16)

    // 1. Pre-lock completeness verification (`mh2` locked in `load_s0_snapshot_in_tx` BEFORE `p48_d3`)
    let _ = eng.dispatch(
      "mk_p1",
      input=@engine.DispatchInput::new(
        params=Map([
          ("root_id", @driver.SqlValue::Text("r1")),
          ("mh_id", @driver.SqlValue::Text("mh2")),
          ("d1_id", @driver.SqlValue::Text("d1_1")),
          ("d3_id", @driver.SqlValue::Text("d3_1")),
        ]),
      ),
    )
    cap_drv.captured.clear()
    let _ = eng.dispatch(
      "close_p1",
      input=@engine.DispatchInput::new(
        params=Map([
          ("root_id", @driver.SqlValue::Text("r1")),
          ("d1_id", @driver.SqlValue::Text("d1_1")),
          ("target_mh", @driver.SqlValue::Text("mh2")),
        ]),
      ),
    )
    // Verify `"mh2"` is explicitly in `p48_d2host`'s `FoldReadLocked` `$1` PK array (NOT empty `"{}"`)
    // before `p48_d3` is locked (in addition to the live 2-conn deadlock probe below)!
    let mut found_mh2_in_prelock = false
    for entry in cap_drv.captured {
      let sql = entry.0
      if sql.has_prefix("SELECT \"id\", \"_version\"") &&
        sql.contains("FROM \"p48_d2host\"") &&
        sql.contains("FOR NO KEY UPDATE") {
        if !sql.contains(" WHERE ") {
          found_mh2_in_prelock = true
        } else if entry.1.length() > 0 {
          match entry.1[0] {
            @driver.SqlValue::Text(arr_s) if arr_s.contains("mh2") =>
              found_mh2_in_prelock = true
            _ => ()
          }
        }
      }
    }
    assert_true(found_mh2_in_prelock)
    c48_assert_host_row_locked_before_entity(
      pg,
      "c48_probe_1",
      cap_drv.captured,
      "p48_d2host",
      "mh2",
      "p48_d3",
    )
    assert_eq(
      deact_row_int(
        deact_find_row(eng.read_table("p48_d2host"), "mh2"),
        "closed_cnt",
      ),
      1L,
    )
    assert_eq(
      deact_row_int(deact_find_row(eng.read_table("p48_d3"), "d3_1"), "seen_d1"),
      11L,
    )

    // 2. Deterministic 2-conn PG 18.7 deadlock probe (`Conn B: mh2 -> d3_2` vs `close_p1`): 0 deadlocks!
    let eng_raw = @engine.Engine::open(pg, plan, max_retries=16)
    let _ = eng_raw.dispatch(
      "mk_p1",
      input=@engine.DispatchInput::new(
        params=Map([
          ("root_id", @driver.SqlValue::Text("r2")),
          ("mh_id", @driver.SqlValue::Text("mh2_dl")),
          ("d1_id", @driver.SqlValue::Text("d1_2")),
          ("d3_id", @driver.SqlValue::Text("d3_2")),
        ]),
      ),
    )
    let dl_delta = c48_run_two_conn_deadlock_probe(
      pg,
      "p48_d2host",
      "mh2_dl",
      "p48_d3",
      "d3_2",
      async fn() {
        let _ = eng_raw.dispatch(
          "close_p1",
          input=@engine.DispatchInput::new(
            params=Map([
              ("root_id", @driver.SqlValue::Text("r2")),
              ("d1_id", @driver.SqlValue::Text("d1_2")),
              ("target_mh", @driver.SqlValue::Text("mh2_dl")),
            ]),
          ),
        )
      },
    )
    assert_eq(dl_delta, 0L)

    // 3. 5,000-row ANALYZE `EXPLAIN (COSTS OFF)` (`default` & `force_generic_plan`) strictly `0 Seq Scan`!
    let _ = pg.execute(
      "INSERT INTO \"p48_0root\" (\"id\", \"state\") SELECT 'bg_r_' || lpad(g::text, 5, '0'), 'open' FROM generate_series(1, 5000) AS g",
      [],
    )
    let _ = pg.execute(
      "INSERT INTO \"p48_d2host\" (\"id\", \"closed_cnt\") SELECT 'bg_mh_' || lpad(g::text, 5, '0'), 0 FROM generate_series(1, 5000) AS g",
      [],
    )
    let _ = pg.execute(
      "INSERT INTO \"p48_d1\" (\"id\", \"root_id\", \"mh_id\", \"state\", \"val\") SELECT 'bg_d1_' || lpad(g::text, 5, '0'), 'bg_r_' || lpad(g::text, 5, '0'), NULL, 'open', g FROM generate_series(1, 5000) AS g",
      [],
    )
    let _ = pg.execute(
      "INSERT INTO \"p48_d3\" (\"id\", \"root_id\", \"state\", \"seen_d1\") SELECT 'bg_d3_' || lpad(g::text, 5, '0'), 'bg_r_' || lpad(g::text, 5, '0'), 'open', 0 FROM generate_series(1, 5000) AS g",
      [],
    )
    let _ = pg.execute("ANALYZE", [])
    cap_drv.captured.clear()
    let _ = eng.dispatch(
      "close_p1",
      input=@engine.DispatchInput::new(
        params=Map([
          ("root_id", @driver.SqlValue::Text("bg_r_00010")),
          ("d1_id", @driver.SqlValue::Text("bg_d1_00010")),
          ("target_mh", @driver.SqlValue::Text("bg_mh_00010")),
        ]),
      ),
    )
    c48_assert_explain_zero_seq_scan(pg, "c48_probe_1_5k", cap_drv.captured)
  })
}

///|
async test "def_c48_01_b: Mode D immutable FK + partially scoped host (EntityCol on mh1) pre-locks mh2 before p48_h3, 0 deadlocks, and 5k EXPLAIN 0 Seq Scan" {
  @driver.with_isolated_pg_db("def_c48_01b", max_connections=6, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let (auth_r, ent_r, r_st) = @ontology.define_entity(
      C48Root2::Witness,
      "p48_1root",
      fn(m) {
        m.state_col("state", states=["open", "closed"], initial_states=["open"])
      },
    )
    let (auth_mh, ent_mh, mh_cnt) = @ontology.define_entity(
      C48H2Host::Witness,
      "p48_h2host",
      fn(m) { m.derived_int("closed_cnt") },
    )
    let (auth_h1, _ent_h1, (h1_r, h1_mh, h1_st)) = @ontology.define_entity(
      C48H1::Witness,
      "p48_h1",
      fn(m) {
        (
          m.fact_ref(ent_r, "root_id"),
          m.fact_ref(ent_mh, "mh_id"),
          m.state_col("state", states=["open", "closed"], initial_states=[
            "open",
          ]),
        )
      },
    )
    let (auth_h3, _ent_h3, (h3_r, h3_st, h3_seen)) = @ontology.define_entity(
      C48H3::Witness,
      "p48_h3",
      fn(m) {
        (
          m.fact_ref(ent_r, "root_id"),
          m.state_col("state", states=["open", "closed"], initial_states=[
            "open",
          ]),
          m.registered_int("seen_h1"),
        )
      },
    )

    let b_r = auth_r.export_birth(
      "b_r",
      body=@ontology.patch_stmt([@ontology.birth_state(auth_r, r_st, "open")]),
    )
    let t_r_close = auth_r.export_transition(
      "t_r_close",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([@ontology.patch_state(auth_r, r_st, "closed")]),
    )
    let b_mh = auth_mh.export_birth("b_mh", body=@ontology.patch_stmt([]))
    let b_h1 = auth_h1.export_birth(
      "b_h1",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_h1, h1_r, @ontology.Expr::Param("root_id")),
        @ontology.birth_set(auth_h1, h1_mh, @ontology.Expr::Param("mh2_id")),
        @ontology.birth_state(auth_h1, h1_st, "open"),
      ]),
    )
    let t_h1_close = auth_h1.export_transition(
      "t_h1_close",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_h1, h1_st, "closed"),
      ]),
    )
    let b_h3 = auth_h3.export_birth(
      "b_h3",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_h3, h3_r, @ontology.Expr::Param("root_id")),
        @ontology.birth_state(auth_h3, h3_st, "open"),
        @ontology.birth_set(auth_h3, h3_seen, @ontology.Expr::LitInt(0L)),
      ]),
    )
    // Reads DIFFERENT host row `mh1` via `EntityCol` -> puts `["mh1"]` into `pks_by_ent["p48_h2host"]`!
    let t_h3_close = auth_h3.export_transition(
      "t_h3_close",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_h3, h3_st, "closed"),
        @ontology.patch_set(
          auth_h3,
          h3_seen,
          @ontology.Expr::EntityCol(
            entity="p48_h2host",
            row_id_expr=@ontology.Expr::Param("mh1_id"),
            col="closed_cnt",
          ),
        ),
      ]),
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "def_c48_probe2",
        entities=[
          auth_r.build_spec(),
          auth_mh.build_spec(derived=[
            auth_mh.define_derived(
              mh_cnt,
              @ontology.DerivedDef::GroupAggregate(
                source_entity="p48_h1",
                group_by_fks=ReadOnlyArray::from_array([
                  @ontology.FkPair::new("mh_id"),
                ]),
                agg=@ontology.AggOp::Count,
                filter=Some(
                  @ontology.Expr::Binary(
                    @ontology.BinaryOp::Eq,
                    @ontology.field_expr(h1_st),
                    @ontology.Expr::LitString("closed"),
                  ),
                ),
              ),
            ),
          ]),
          auth_h1.build_spec(),
          auth_h3.build_spec(),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "mk_p2",
            params=[
              deact_param("root_id", @ontology.ColumnValueType::Text),
              deact_param("mh1_id", @ontology.ColumnValueType::Text),
              deact_param("mh2_id", @ontology.ColumnValueType::Text),
              deact_param("h1_id", @ontology.ColumnValueType::Text),
              deact_param("h3_id", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "a_r",
                b_r,
                id_expr=@ontology.Expr::Param("root_id"),
              ),
              @ontology.bind_birth_action(
                "a_mh1",
                b_mh,
                id_expr=@ontology.Expr::Param("mh1_id"),
              ),
              @ontology.bind_birth_action(
                "a_mh2",
                b_mh,
                id_expr=@ontology.Expr::Param("mh2_id"),
              ),
              @ontology.bind_birth_action(
                "a_h1",
                b_h1,
                id_expr=@ontology.Expr::Param("h1_id"),
              ),
              @ontology.bind_birth_action(
                "a_h3",
                b_h3,
                id_expr=@ontology.Expr::Param("h3_id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "close_p2",
            params=[
              deact_param("root_id", @ontology.ColumnValueType::Text),
              deact_param("mh1_id", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_action(
                "a_close_r",
                t_r_close,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("root_id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
        ],
        cascade_rules=[
          @ontology.bind_transition_on_enter(
            "r_h1",
            ent_r,
            cause_state="closed",
            t_h1_close,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="root_id",
              scalar=@ontology.ScalarRef::CausePkScalar,
              extra_filter=None,
            ),
          ),
          @ontology.bind_transition_on_enter(
            "r_h3",
            ent_r,
            cause_state="closed",
            t_h3_close,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="root_id",
              scalar=@ontology.ScalarRef::CausePkScalar,
              extra_filter=None,
            ),
          ),
        ],
      ),
    ])

    let ord : Map[String, Int32] = Map([])
    for pair in plan.table_write_graph().entity_lock_order {
      ord[pair.0] = pair.1
    }
    assert_true(ord["p48_h1"] < ord["p48_h2host"])
    assert_true(ord["p48_h2host"] < ord["p48_h3"])

    let cap_drv : DeactLiveCaptureDriver = {
      inner: pg,
      captured: [],
      tx_map: Map([]),
    }
    let cap_as_drv : &@driver.DatabaseDriver = cap_drv
    let eng = @engine.Engine::open(cap_as_drv, plan, max_retries=16)

    let _ = eng.dispatch(
      "mk_p2",
      input=@engine.DispatchInput::new(
        params=Map([
          ("root_id", @driver.SqlValue::Text("r1")),
          ("mh1_id", @driver.SqlValue::Text("mh1")),
          ("mh2_id", @driver.SqlValue::Text("mh2")),
          ("h1_id", @driver.SqlValue::Text("h1_1")),
          ("h3_id", @driver.SqlValue::Text("h3_1")),
        ]),
      ),
    )
    cap_drv.captured.clear()
    let _ = eng.dispatch(
      "close_p2",
      input=@engine.DispatchInput::new(
        params=Map([
          ("root_id", @driver.SqlValue::Text("r1")),
          ("mh1_id", @driver.SqlValue::Text("mh1")),
        ]),
      ),
    )
    c48_assert_host_row_locked_before_entity(
      pg,
      "c48_probe_2",
      cap_drv.captured,
      "p48_h2host",
      "mh2",
      "p48_h3",
    )
    assert_eq(
      deact_row_int(
        deact_find_row(eng.read_table("p48_h2host"), "mh2"),
        "closed_cnt",
      ),
      1L,
    )

    // Deterministic 2-conn PG 18.7 deadlock probe (`Conn B: mh2_dl -> h3_2` vs `close_p2`): 0 deadlocks!
    let eng_raw = @engine.Engine::open(pg, plan, max_retries=16)
    let _ = eng_raw.dispatch(
      "mk_p2",
      input=@engine.DispatchInput::new(
        params=Map([
          ("root_id", @driver.SqlValue::Text("r2")),
          ("mh1_id", @driver.SqlValue::Text("mh1_dl")),
          ("mh2_id", @driver.SqlValue::Text("mh2_dl")),
          ("h1_id", @driver.SqlValue::Text("h1_2")),
          ("h3_id", @driver.SqlValue::Text("h3_2")),
        ]),
      ),
    )
    let dl_delta = c48_run_two_conn_deadlock_probe(
      pg,
      "p48_h2host",
      "mh2_dl",
      "p48_h3",
      "h3_2",
      async fn() {
        let _ = eng_raw.dispatch(
          "close_p2",
          input=@engine.DispatchInput::new(
            params=Map([
              ("root_id", @driver.SqlValue::Text("r2")),
              ("mh1_id", @driver.SqlValue::Text("mh1_dl")),
            ]),
          ),
        )
      },
    )
    assert_eq(dl_delta, 0L)

    // 5,000-row ANALYZE `EXPLAIN (COSTS OFF)` (`default` & `force_generic_plan`) strictly `0 Seq Scan`!
    let _ = pg.execute(
      "INSERT INTO \"p48_1root\" (\"id\", \"state\") SELECT 'bg_r_' || lpad(g::text, 5, '0'), 'open' FROM generate_series(1, 5000) AS g",
      [],
    )
    let _ = pg.execute(
      "INSERT INTO \"p48_h2host\" (\"id\", \"closed_cnt\") SELECT 'bg_mh_' || lpad(g::text, 5, '0'), 0 FROM generate_series(1, 5000) AS g",
      [],
    )
    let _ = pg.execute(
      "INSERT INTO \"p48_h1\" (\"id\", \"root_id\", \"mh_id\", \"state\") SELECT 'bg_h1_' || lpad(g::text, 5, '0'), 'bg_r_' || lpad(g::text, 5, '0'), 'bg_mh_' || lpad(g::text, 5, '0'), 'open' FROM generate_series(1, 5000) AS g",
      [],
    )
    let _ = pg.execute(
      "INSERT INTO \"p48_h3\" (\"id\", \"root_id\", \"state\", \"seen_h1\") SELECT 'bg_h3_' || lpad(g::text, 5, '0'), 'bg_r_' || lpad(g::text, 5, '0'), 'open', 0 FROM generate_series(1, 5000) AS g",
      [],
    )
    let _ = pg.execute("ANALYZE", [])
    cap_drv.captured.clear()
    let _ = eng.dispatch(
      "close_p2",
      input=@engine.DispatchInput::new(
        params=Map([
          ("root_id", @driver.SqlValue::Text("bg_r_00010")),
          ("mh1_id", @driver.SqlValue::Text("bg_mh_00001")),
        ]),
      ),
    )
    c48_assert_explain_zero_seq_scan(pg, "c48_probe_2_5k", cap_drv.captured)
  })
}

///|
async test "def_c48_01_c: Mode A CrossTableWarSiblingCte strictly follows G_tbl order even when reverse-lexical (p48_w_m < p48_w_a)" {
  @driver.with_isolated_pg_db("def_c48_01c", max_connections=4, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let (auth_x, ent_x, x_st) = @ontology.define_entity(
      C48WarX::Witness,
      "p48_w_x",
      fn(m) {
        m.state_col("state", states=["open", "closed"], initial_states=["open"])
      },
    )
    let (auth_m, _ent_m, m_v) = @ontology.define_entity(
      C48WarM::Witness,
      "p48_w_m",
      fn(m) { m.registered_int("v") },
    )
    let (auth_a, _ent_a, (a_x, a_v)) = @ontology.define_entity(
      C48WarA::Witness,
      "p48_w_a",
      fn(m) { (m.fact_ref(ent_x, "x_id"), m.registered_int("v")) },
    )

    let b_x = auth_x.export_birth(
      "b_x",
      body=@ontology.patch_stmt([@ontology.birth_state(auth_x, x_st, "open")]),
    )
    let t_x_close = auth_x.export_transition(
      "t_x_close",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([@ontology.patch_state(auth_x, x_st, "closed")]),
    )
    let b_m = auth_m.export_birth(
      "b_m",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_m, m_v, @ontology.Expr::LitInt(10L)),
      ]),
    )
    let b_a = auth_a.export_birth(
      "b_a",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_a, a_x, @ontology.Expr::LitString("x1")),
        @ontology.birth_set(auth_a, a_v, @ontology.Expr::LitInt(20L)),
      ]),
    )
    // Cascade `p48_w_x -> p48_w_a` puts `ord("p48_w_m") < ord("p48_w_x") < ord("p48_w_a")`!
    let t_a_on_x = auth_a.export_transition(
      "t_a_on_x",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_a, a_v, @ontology.Expr::LitInt(0L)),
      ]),
    )
    // Cross-table WAR cycle between `p48_w_m` and `p48_w_a` (Mode A sibling CTE)
    let t_m_swap = auth_m.export_transition(
      "t_m_swap",
      body=@ontology.patch_stmt([
        @ontology.patch_set(
          auth_m,
          m_v,
          @ontology.Expr::EntityCol(
            entity="p48_w_a",
            row_id_expr=@ontology.Expr::LitString("a1"),
            col="v",
          ),
        ),
      ]),
    )
    let t_a_swap = auth_a.export_transition(
      "t_a_swap",
      body=@ontology.patch_stmt([
        @ontology.patch_set(
          auth_a,
          a_v,
          @ontology.Expr::EntityCol(
            entity="p48_w_m",
            row_id_expr=@ontology.Expr::LitString("m1"),
            col="v",
          ),
        ),
      ]),
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "def_c48_probe3",
        entities=[auth_x.build_spec(), auth_m.build_spec(), auth_a.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new("mk_war", actions=[
            @ontology.bind_birth_action(
              "a_x",
              b_x,
              id_expr=@ontology.Expr::LitString("x1"),
            ),
            @ontology.bind_birth_action(
              "a_m",
              b_m,
              id_expr=@ontology.Expr::LitString("m1"),
            ),
            @ontology.bind_birth_action(
              "a_a",
              b_a,
              id_expr=@ontology.Expr::LitString("a1"),
            ),
          ]),
          @ontology.InteractionDecl::new("close_x", actions=[
            @ontology.bind_action(
              "a_cx",
              t_x_close,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="x1"),
            ),
          ]),
          @ontology.InteractionDecl::new("swap_war", actions=[
            @ontology.bind_action(
              "a_sw_m",
              t_m_swap,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="m1"),
            ),
            @ontology.bind_action(
              "a_sw_a",
              t_a_swap,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="a1"),
            ),
          ]),
        ],
        cascade_rules=[
          @ontology.bind_transition_on_enter(
            "r_x_a",
            ent_x,
            cause_state="closed",
            t_a_on_x,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="x_id",
              scalar=@ontology.ScalarRef::CausePkScalar,
              extra_filter=None,
            ),
          ),
        ],
      ),
    ])

    let ord : Map[String, Int32] = Map([])
    for pair in plan.table_write_graph().entity_lock_order {
      ord[pair.0] = pair.1
    }
    // Verify `G_tbl` order is strictly reverse-lexical: `p48_w_m < p48_w_a` while `"p48_w_a" < "p48_w_m"`!
    assert_true(ord["p48_w_m"] < ord["p48_w_a"])
    assert_true("p48_w_a".lexical_compare("p48_w_m") < 0)

    let cap_drv : DeactLiveCaptureDriver = {
      inner: pg,
      captured: [],
      tx_map: Map([]),
    }
    let cap_as_drv : &@driver.DatabaseDriver = cap_drv
    let eng = @engine.Engine::open(cap_as_drv, plan, max_retries=8)
    let _ = eng.dispatch("mk_war")
    cap_drv.captured.clear()
    eng.reset_executed_op_tags()
    let _ = eng.dispatch("swap_war")
    // Confirm Mode A (`CrossTableWarSiblingCteTag`) was actually executed!
    let mut hit_war_cte = false
    for tag in eng.executed_op_tags() {
      if tag == @sql_compiler.PlanOpTag::CrossTableWarSiblingCteTag {
        hit_war_cte = true
      }
    }
    assert_true(hit_war_cte)
    let war_seq = c47_extract_lock_seq(cap_drv.captured, ["p48_w_m", "p48_w_a"])
    assert_eq(war_seq, ["p48_w_m", "p48_w_a"])
    assert_eq(
      deact_row_int(deact_find_row(eng.read_table("p48_w_m"), "m1"), "v"),
      20L,
    )
    assert_eq(
      deact_row_int(deact_find_row(eng.read_table("p48_w_a"), "a1"), "v"),
      10L,
    )
  })
}

///|
async test "def_c48_01_d: c49 adjacent boundaries (multi-DerivedDef no added_any masking, partial-scoped KP host fallback, and multi-subject FOR SHARE G_tbl order)" {
  @driver.with_isolated_pg_db("def_c48_01d", max_connections=6, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let cap_drv : DeactLiveCaptureDriver = {
      inner: pg,
      captured: [],
      tx_map: Map([]),
    }
    let cap_as_drv : &@driver.DatabaseDriver = cap_drv

    // =========================================================================
    // (i) Multi-DerivedDef on same low-rank host `p48_mhost` (ord=2):
    //     `cnt1` uses immutable `fk1 = "mh1"`, while `cnt2` writes `fk2` from a
    //     DB-read `EntityCol` (`NULL -> "mh_dyn"`). `added_any` from `cnt1` MUST NOT
    //     mask `cnt2`'s dynamic FK — `p48_mhost` must fall back to full-load pre-lock
    //     so `"mh_dyn"` is locked BEFORE `p48_m3` (`ord=3`)!
    // =========================================================================
    let (auth_r4, ent_r4, (r4_st, r4_dyn_mh)) = @ontology.define_entity(
      C48Root4::Witness,
      "p48_3root",
      fn(m) {
        (
          m.state_col("state", states=["open", "closed"], initial_states=[
            "open",
          ]),
          m.fact_string("dyn_mh"),
        )
      },
    )
    let (auth_mh4, ent_mh4, (mh4_c1, mh4_c2)) = @ontology.define_entity(
      C48MHost::Witness,
      "p48_mhost",
      fn(m) { (m.derived_int("c1"), m.derived_int("c2")) },
    )
    let (auth_s4, _ent_s4, (s4_r, s4_fk1, s4_fk2, s4_st, s4_v)) = @ontology.define_entity(
      C48MSrc::Witness,
      "p48_msrc",
      fn(m) {
        (
          m.fact_ref(ent_r4, "root_id"),
          m.fact_ref(ent_mh4, "fk1"),
          m.registered_ref(ent_mh4, "fk2", nullable=true),
          m.state_col("state", states=["open", "closed"], initial_states=[
            "open",
          ]),
          m.registered_int("v"),
        )
      },
    )
    let (auth_m3, _ent_m3, (m3_r, m3_st, m3_seen)) = @ontology.define_entity(
      C48M3::Witness,
      "p48_z3",
      fn(m) {
        (
          m.fact_ref(ent_r4, "root_id"),
          m.state_col("state", states=["open", "closed"], initial_states=[
            "open",
          ]),
          m.registered_int("seen_v"),
        )
      },
    )
    let b_r4 = auth_r4.export_birth(
      "b_r4",
      body=@ontology.patch_stmt([
        @ontology.birth_state(auth_r4, r4_st, "open"),
        @ontology.birth_set(
          auth_r4,
          r4_dyn_mh,
          @ontology.Expr::LitString("mh_dyn"),
        ),
      ]),
    )
    let t_r4_close = auth_r4.export_transition(
      "t_r4_close",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_r4, r4_st, "closed"),
      ]),
    )
    let b_mh4 = auth_mh4.export_birth("b_mh4", body=@ontology.patch_stmt([]))
    let b_s4 = auth_s4.export_birth(
      "b_s4",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_s4, s4_r, @ontology.Expr::LitString("r4")),
        @ontology.birth_set(
          auth_s4,
          s4_fk1,
          @ontology.Expr::LitString("mh_fix"),
        ),
        @ontology.birth_set(auth_s4, s4_fk2, @ontology.Expr::LitNull),
        @ontology.birth_state(auth_s4, s4_st, "open"),
        @ontology.birth_set(auth_s4, s4_v, @ontology.Expr::LitInt(5L)),
      ]),
    )
    // Writes `fk2` from a non-statically-boundable DB read (`EntityCol` indexed by `TargetCol("root_id")`)!
    let t_s4_close = auth_s4.export_transition(
      "t_s4_close",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_s4, s4_st, "closed"),
        @ontology.patch_set(
          auth_s4,
          s4_fk2,
          @ontology.Expr::EntityCol(
            entity="p48_3root",
            row_id_expr=@ontology.field_expr(s4_r),
            col="dyn_mh",
          ),
        ),
        @ontology.patch_set(auth_s4, s4_v, @ontology.Expr::LitInt(55L)),
      ]),
    )
    let b_m3 = auth_m3.export_birth(
      "b_m3",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_m3, m3_r, @ontology.Expr::LitString("r4")),
        @ontology.birth_state(auth_m3, m3_st, "open"),
        @ontology.birth_set(auth_m3, m3_seen, @ontology.Expr::LitInt(0L)),
      ]),
    )
    let t_m3_close = auth_m3.export_transition(
      "t_m3_close",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_m3, m3_st, "closed"),
        @ontology.patch_set(
          auth_m3,
          m3_seen,
          @ontology.Expr::EntityCol(
            entity="p48_msrc",
            row_id_expr=@ontology.Expr::LitString("s4_1"),
            col="v",
          ),
        ),
      ]),
    )
    let plan4 = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "def_c48_multi_dd",
        entities=[
          auth_r4.build_spec(),
          auth_mh4.build_spec(derived=[
            auth_mh4.define_derived(
              mh4_c1,
              @ontology.DerivedDef::GroupAggregate(
                source_entity="p48_msrc",
                group_by_fks=ReadOnlyArray::from_array([
                  @ontology.FkPair::new("fk1"),
                ]),
                agg=@ontology.AggOp::Count,
                filter=Some(
                  @ontology.Expr::Binary(
                    @ontology.BinaryOp::Eq,
                    @ontology.field_expr(s4_st),
                    @ontology.Expr::LitString("closed"),
                  ),
                ),
              ),
            ),
            auth_mh4.define_derived(
              mh4_c2,
              @ontology.DerivedDef::GroupAggregate(
                source_entity="p48_msrc",
                group_by_fks=ReadOnlyArray::from_array([
                  @ontology.FkPair::new("fk2"),
                ]),
                agg=@ontology.AggOp::Count,
                filter=Some(
                  @ontology.Expr::Binary(
                    @ontology.BinaryOp::Eq,
                    @ontology.field_expr(s4_st),
                    @ontology.Expr::LitString("closed"),
                  ),
                ),
              ),
            ),
          ]),
          auth_s4.build_spec(),
          auth_m3.build_spec(),
        ],
        interactions=[
          @ontology.InteractionDecl::new("mk4", actions=[
            @ontology.bind_birth_action(
              "a_r4",
              b_r4,
              id_expr=@ontology.Expr::LitString("r4"),
            ),
            @ontology.bind_birth_action(
              "a_mhf",
              b_mh4,
              id_expr=@ontology.Expr::LitString("mh_fix"),
            ),
            @ontology.bind_birth_action(
              "a_mhd",
              b_mh4,
              id_expr=@ontology.Expr::LitString("mh_dyn"),
            ),
            @ontology.bind_birth_action(
              "a_s4",
              b_s4,
              id_expr=@ontology.Expr::LitString("s4_1"),
            ),
            @ontology.bind_birth_action(
              "a_m3",
              b_m3,
              id_expr=@ontology.Expr::LitString("m3_1"),
            ),
          ]),
          @ontology.InteractionDecl::new("close4", actions=[
            @ontology.bind_action(
              "a_cr4",
              t_r4_close,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="r4"),
            ),
          ]),
        ],
        cascade_rules=[
          @ontology.bind_transition_on_enter(
            "r_s4",
            ent_r4,
            cause_state="closed",
            t_s4_close,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="root_id",
              scalar=@ontology.ScalarRef::CausePkScalar,
              extra_filter=None,
            ),
          ),
          @ontology.bind_transition_on_enter(
            "r_m3",
            ent_r4,
            cause_state="closed",
            t_m3_close,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="root_id",
              scalar=@ontology.ScalarRef::CausePkScalar,
              extra_filter=None,
            ),
          ),
        ],
      ),
    ])
    let ord4 : Map[String, Int32] = Map([])
    for pair in plan4.table_write_graph().entity_lock_order {
      ord4[pair.0] = pair.1
    }
    assert_true(ord4["p48_msrc"] < ord4["p48_mhost"])
    assert_true(ord4["p48_mhost"] < ord4["p48_z3"])

    let eng4 = @engine.Engine::open(cap_as_drv, plan4, max_retries=8)
    let _ = eng4.dispatch("mk4")
    cap_drv.captured.clear()
    let _ = eng4.dispatch("close4")
    // Verify `p48_mhost` fell back to full-load pre-lock (no `WHERE`) BEFORE `p48_z3`
    // because `cnt2` writes `fk2` from a non-static DB read (`CauseCol`)!
    let mut mhost_full_prelock = false
    for entry in cap_drv.captured {
      let sql = entry.0
      if sql.has_prefix("SELECT \"id\", \"_version\"") &&
        sql.contains("FROM \"p48_mhost\"") &&
        sql.contains("FOR NO KEY UPDATE") &&
        !sql.contains(" WHERE ") {
        mhost_full_prelock = true
      }
    }
    assert_true(mhost_full_prelock)
    c48_assert_host_row_locked_before_entity(
      pg,
      "c49_multi_dd",
      cap_drv.captured,
      "p48_mhost",
      "mh_dyn",
      "p48_z3",
    )
    assert_eq(
      deact_row_int(
        deact_find_row(eng4.read_table("p48_mhost"), "mh_dyn"),
        "c2",
      ),
      1L,
    )

    // =========================================================================
    // (ii) Partially-scoped low-rank `KeyedProjection` host `p48_kphost` (ord=2)
    //      driven by `p48_kpsrc` (ord=1) in same Mode D segment as `p48_kp3` (ord=3,
    //      reads unrelated KP row `"kp_other"` via EntityCol).
    // =========================================================================
    let (auth_r5, ent_r5, r5_st) = @ontology.define_entity(
      C48Root5::Witness,
      "p48_4root",
      fn(m) {
        m.state_col("state", states=["open", "closed"], initial_states=["open"])
      },
    )
    let (auth_kph, _ent_kph, (_kph_k, kph_cnt)) = @ontology.define_entity(
      C48KpHost::Witness,
      "p48_kphost",
      fn(m) { (m.fact_string("grp_k"), m.derived_int("k_cnt")) },
    )
    let (auth_kps, _ent_kps, (kps_r, kps_g, kps_st)) = @ontology.define_entity(
      C48KpSrc::Witness,
      "p48_kpsrc",
      fn(m) {
        (
          m.fact_ref(ent_r5, "root_id"),
          m.fact_string("grp_k"),
          m.state_col("state", states=["open", "closed"], initial_states=[
            "open",
          ]),
        )
      },
    )
    let (auth_kp3, _ent_kp3, (kp3_r, kp3_st, kp3_seen)) = @ontology.define_entity(
      C48Kp3::Witness,
      "p48_zkp3",
      fn(m) {
        (
          m.fact_ref(ent_r5, "root_id"),
          m.state_col("state", states=["open", "closed"], initial_states=[
            "open",
          ]),
          m.registered_int("seen_k"),
        )
      },
    )
    let b_r5 = auth_r5.export_birth(
      "b_r5",
      body=@ontology.patch_stmt([@ontology.birth_state(auth_r5, r5_st, "open")]),
    )
    let t_r5_close = auth_r5.export_transition(
      "t_r5_close",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_r5, r5_st, "closed"),
      ]),
    )
    let b_kps = auth_kps.export_birth(
      "b_kps",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_kps, kps_r, @ontology.Expr::Param("root_id")),
        @ontology.birth_set(auth_kps, kps_g, @ontology.Expr::Param("grp_k")),
        @ontology.birth_state(auth_kps, kps_st, "open"),
      ]),
    )
    let t_kps_close = auth_kps.export_transition(
      "t_kps_close",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_kps, kps_st, "closed"),
      ]),
    )
    let b_kp3 = auth_kp3.export_birth(
      "b_kp3",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_kp3, kp3_r, @ontology.Expr::Param("root_id")),
        @ontology.birth_state(auth_kp3, kp3_st, "open"),
        @ontology.birth_set(auth_kp3, kp3_seen, @ontology.Expr::LitInt(0L)),
      ]),
    )
    let t_kp3_close = auth_kp3.export_transition(
      "t_kp3_close",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_kp3, kp3_st, "closed"),
        @ontology.patch_set(
          auth_kp3,
          kp3_seen,
          @ontology.Expr::EntityCol(
            entity="p48_kphost",
            row_id_expr=@ontology.Expr::Param("other_kp_id"),
            col="k_cnt",
          ),
        ),
      ]),
    )
    let plan5 = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "def_c48_partial_kp",
        entities=[
          auth_r5.build_spec(),
          auth_kps.build_spec(),
          auth_kph.build_spec(
            uniques=[
              @ontology.UniqueConstraint::UniqueCols(
                name="uq_p48_kph_g",
                cols=ReadOnlyArray::from_array(["grp_k"]),
              ),
            ],
            derived=[
              auth_kph.define_derived(
                kph_cnt,
                @ontology.DerivedDef::KeyedProjection(
                  source_entity="p48_kpsrc",
                  key_cols=ReadOnlyArray::from_array(["grp_k"]),
                  value_expr=@ontology.Expr::LitInt(1L),
                  reducer=Some(@ontology.ProjectionReducer::Count),
                  filter=None,
                  extra_sources=ReadOnlyArray::from_array([]),
                ),
              ),
            ],
          ),
          auth_kp3.build_spec(),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "mk5",
            params=[
              deact_param("root_id", @ontology.ColumnValueType::Text),
              deact_param("kps_id", @ontology.ColumnValueType::Text),
              deact_param("grp_k", @ontology.ColumnValueType::Text),
              deact_param("kp3_id", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "a_r5",
                b_r5,
                id_expr=@ontology.Expr::Param("root_id"),
              ),
              @ontology.bind_birth_action(
                "a_kps",
                b_kps,
                id_expr=@ontology.Expr::Param("kps_id"),
              ),
              @ontology.bind_birth_action(
                "a_kp3",
                b_kp3,
                id_expr=@ontology.Expr::Param("kp3_id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "close5",
            params=[
              deact_param("root_id", @ontology.ColumnValueType::Text),
              deact_param("other_kp_id", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_action(
                "a_cr5",
                t_r5_close,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("root_id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
        ],
        cascade_rules=[
          @ontology.bind_transition_on_enter(
            "r_kps",
            ent_r5,
            cause_state="closed",
            t_kps_close,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="root_id",
              scalar=@ontology.ScalarRef::CausePkScalar,
              extra_filter=None,
            ),
          ),
          @ontology.bind_transition_on_enter(
            "r_kp3",
            ent_r5,
            cause_state="closed",
            t_kp3_close,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="root_id",
              scalar=@ontology.ScalarRef::CausePkScalar,
              extra_filter=None,
            ),
          ),
        ],
      ),
    ])
    let ord5 : Map[String, Int32] = Map([])
    for pair in plan5.table_write_graph().entity_lock_order {
      ord5[pair.0] = pair.1
    }
    assert_true(ord5["p48_kpsrc"] < ord5["p48_kphost"])
    assert_true(ord5["p48_kphost"] < ord5["p48_zkp3"])

    let eng5 = @engine.Engine::open(cap_as_drv, plan5, max_retries=8)
    let _ = eng5.dispatch(
      "mk5",
      input=@engine.DispatchInput::new(
        params=Map([
          ("root_id", @driver.SqlValue::Text("r5_other")),
          ("kps_id", @driver.SqlValue::Text("kps_other")),
          ("grp_k", @driver.SqlValue::Text("g_other")),
          ("kp3_id", @driver.SqlValue::Text("kp3_other")),
        ]),
      ),
    )
    let _ = eng5.dispatch(
      "mk5",
      input=@engine.DispatchInput::new(
        params=Map([
          ("root_id", @driver.SqlValue::Text("r5_main")),
          ("kps_id", @driver.SqlValue::Text("kps_main")),
          ("grp_k", @driver.SqlValue::Text("g_main")),
          ("kp3_id", @driver.SqlValue::Text("kp3_main")),
        ]),
      ),
    )
    let kph_rows = eng5.read_table("p48_kphost")
    let mut other_kp_id = ""
    let mut main_kp_id = ""
    for r in kph_rows {
      if r.get("grp_k") == Some(@driver.SqlValue::Text("g_other")) {
        other_kp_id = deact_row_str(r, "id")
      }
      if r.get("grp_k") == Some(@driver.SqlValue::Text("g_main")) {
        main_kp_id = deact_row_str(r, "id")
      }
    }
    assert_true(other_kp_id.length() > 0 && main_kp_id.length() > 0)
    cap_drv.captured.clear()
    let _ = eng5.dispatch(
      "close5",
      input=@engine.DispatchInput::new(
        params=Map([
          ("root_id", @driver.SqlValue::Text("r5_main")),
          ("other_kp_id", @driver.SqlValue::Text(other_kp_id)),
        ]),
      ),
    )
    c48_assert_host_row_locked_before_entity(
      pg,
      "c49_partial_kp",
      cap_drv.captured,
      "p48_kphost",
      main_kp_id,
      "p48_zkp3",
    )

    // =========================================================================
    // (iii) Multi-subject `enforce_subject_not_erased_in_tx` `G_tbl` order (`N-17`):
    //       Cascade `p48_subj_z -> p48_subj_a` makes `G_tbl` order `p48_subj_z < p48_subj_a`
    //       (reverse-lexical!). `FOR SHARE` erasure checks MUST run in `G_tbl` order!
    // =========================================================================
    let (auth_sz, ent_sz, (sz_st, sz_email)) = @ontology.define_entity(
      C48SubjZ::Witness,
      "p48_subj_z",
      fn(m) {
        (
          m.state_col("state", states=["open", "closed"], initial_states=[
            "open",
          ]),
          m.registered_personal_string("email", subject_entity="p48_subj_z", subject_path=[
            "id",
          ]),
        )
      },
    )
    let (auth_sa, _ent_sa, (sa_z, sa_st, sa_email)) = @ontology.define_entity(
      C48SubjA::Witness,
      "p48_subj_a",
      fn(m) {
        (
          m.fact_ref(ent_sz, "z_id"),
          m.state_col("state", states=["open", "closed"], initial_states=[
            "open",
          ]),
          m.registered_personal_string("email", subject_entity="p48_subj_a", subject_path=[
            "id",
          ]),
        )
      },
    )
    let b_sz = auth_sz.export_birth(
      "b_sz",
      body=@ontology.patch_stmt([
        @ontology.birth_state(auth_sz, sz_st, "open"),
        @ontology.birth_set(auth_sz, sz_email, @ontology.Expr::LitString("z@t")),
      ]),
    )
    let t_sz_close = auth_sz.export_transition(
      "t_sz_close",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_sz, sz_st, "closed"),
      ]),
    )
    let b_sa = auth_sa.export_birth(
      "b_sa",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_sa, sa_z, @ontology.Expr::LitString("z1")),
        @ontology.birth_state(auth_sa, sa_st, "open"),
        @ontology.birth_set(auth_sa, sa_email, @ontology.Expr::LitString("a@t")),
      ]),
    )
    let t_sa_close = auth_sa.export_transition(
      "t_sa_close",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_sa, sa_st, "closed"),
      ]),
    )
    let plan6 = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "def_c48_multi_subj",
        entities=[auth_sz.build_spec(), auth_sa.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new("mk6", actions=[
            @ontology.bind_birth_action(
              "a_sz",
              b_sz,
              id_expr=@ontology.Expr::LitString("z1"),
            ),
            @ontology.bind_birth_action(
              "a_sa",
              b_sa,
              id_expr=@ontology.Expr::LitString("a1"),
            ),
          ]),
          @ontology.InteractionDecl::new("close6", actions=[
            @ontology.bind_action(
              "a_csz",
              t_sz_close,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="z1"),
            ),
          ]),
        ],
        cascade_rules=[
          @ontology.bind_transition_on_enter(
            "r_sz_sa",
            ent_sz,
            cause_state="closed",
            t_sa_close,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="z_id",
              scalar=@ontology.ScalarRef::CausePkScalar,
              extra_filter=None,
            ),
          ),
        ],
      ),
    ])
    let ord6 : Map[String, Int32] = Map([])
    for pair in plan6.table_write_graph().entity_lock_order {
      ord6[pair.0] = pair.1
    }
    assert_true(ord6["p48_subj_z"] < ord6["p48_subj_a"])
    assert_true("p48_subj_a".lexical_compare("p48_subj_z") < 0)

    let eng6 = @engine.Engine::open(cap_as_drv, plan6, max_retries=8)
    let _ = eng6.dispatch("mk6")
    cap_drv.captured.clear()
    let _ = eng6.dispatch("close6")

    // Extract order of `FOR SHARE` subject-erasure guard checks
    let share_seq : Array[String] = []
    let share_seen : Map[String, Bool] = Map([])
    for entry in cap_drv.captured {
      let sql = entry.0
      if sql.contains("FOR SHARE") {
        for s_ent in ["p48_subj_z", "p48_subj_a"] {
          if !share_seen.contains(s_ent) && sql.contains("FROM \"\{s_ent}\"") {
            share_seen[s_ent] = true
            share_seq.push(s_ent)
          }
        }
      }
    }
    assert_eq(share_seq, ["p48_subj_z", "p48_subj_a"])
  })
}
