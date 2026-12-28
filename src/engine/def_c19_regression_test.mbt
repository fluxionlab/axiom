///|
/// Regression & adversarial tests for DEF-C19-01, DEF-C19-02, DEF-C19-03, and DEF-C19-04.
enum C19Unrel {
  Witness
}

///|
enum C19Slot {
  Witness
}

///|
enum C19Book {
  Witness
}

///|
enum C19Item {
  Witness
}

///|
enum C19Mix {
  Witness
}

///|
enum C19WarA {
  Witness
}

///|
enum C19WarB {
  Witness
}

///|
enum C19Node {
  Witness
}

///|
enum C19Dec {
  Witness
}

///|
/// A test wrapper around a real PostgreSQL driver that injects a mid-transaction
/// `DriverError::RetryableConflict` (`40001` or `40P01`) on `query`/`execute` so we can
/// deterministically verify `EngineError::RetryExhausted(last_sqlstate=Some(...))`.
struct MidTxConflictDriver {
  inner : &@driver.DatabaseDriver
  sqlstate : String
}

///|
struct MidTxConflictTx {
  inner : &@driver.TransactionConn
  sqlstate : String
}

///|
impl @driver.TransactionConn for MidTxConflictTx with fn tx_id(self) {
  self.inner.tx_id()
}

///|
impl @driver.TransactionConn for MidTxConflictTx with fn isolation(self) {
  self.inner.isolation()
}

///|
impl @driver.TransactionConn for MidTxConflictTx with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.TransactionConn for MidTxConflictTx with fn query(
  self,
  _sql,
  _params,
) {
  raise @driver.DriverError::RetryableConflict(
    sqlstate=Some(self.sqlstate),
    message="injected mid-tx conflict \{self.sqlstate}",
  )
}

///|
impl @driver.TransactionConn for MidTxConflictTx with fn execute(
  self,
  _sql,
  _params,
) {
  raise @driver.DriverError::RetryableConflict(
    sqlstate=Some(self.sqlstate),
    message="injected mid-tx conflict \{self.sqlstate}",
  )
}

///|
impl @driver.TransactionConn for MidTxConflictTx with fn savepoint(self, name) {
  self.inner.savepoint(name)
}

///|
impl @driver.TransactionConn for MidTxConflictTx with fn release_savepoint(
  self,
  name,
) {
  self.inner.release_savepoint(name)
}

///|
impl @driver.TransactionConn for MidTxConflictTx with fn rollback_to_savepoint(
  self,
  name,
) {
  self.inner.rollback_to_savepoint(name)
}

///|
impl @driver.TransactionConn for MidTxConflictTx with fn last_constraint_name(
  self,
) {
  self.inner.last_constraint_name()
}

///|
impl @driver.DatabaseDriver for MidTxConflictDriver with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.DatabaseDriver for MidTxConflictDriver with fn capabilities(self) {
  self.inner.capabilities()
}

///|
impl @driver.DatabaseDriver for MidTxConflictDriver with fn query(
  self,
  sql,
  params,
) {
  self.inner.query(sql, params)
}

///|
impl @driver.DatabaseDriver for MidTxConflictDriver with fn execute(
  self,
  sql,
  params,
) {
  self.inner.execute(sql, params)
}

///|
impl @driver.DatabaseDriver for MidTxConflictDriver with fn begin_transaction(
  self,
  isolation,
) {
  let tx = self.inner.begin_transaction(isolation)
  let raw : MidTxConflictTx = { inner: tx, sqlstate: self.sqlstate, }
  let wrapped : &@driver.TransactionConn = raw
  wrapped
}

///|
impl @driver.DatabaseDriver for MidTxConflictDriver with fn commit(self, tx) {
  self.inner.commit(tx)
}

///|
impl @driver.DatabaseDriver for MidTxConflictDriver with fn rollback(self, tx) {
  self.inner.rollback(tx)
}

///|
impl @driver.DatabaseDriver for MidTxConflictDriver with fn close(self) {
  self.inner.close()
}

///|
async test "def_c19_01_02_03_04: single-PK ReadCommitted set pushdown, UpdatedVersion/Projected, and M in {1,20,1000} Rule-6 cascade constant SQL" {
  @driver.with_isolated_pg_db("def_c19_01_02", async fn(pg_raw) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let (au, _eu, (uval, unote, uamt, uflag, uts, uopt, ufold)) = @ontology.define_entity(
      C19Unrel::Witness,
      "p_unrel",
      fn(m) {
        (
          m.registered_int("val"),
          m.registered_string("note"),
          m.registered_decimal("amt", precision=18, scale=2),
          m.registered_bool("flag"),
          m.registered_timestamp("ts"),
          m.registered_string("opt_tag", nullable=true),
          m.registered_int("fold_cnt"),
        )
      },
    )
    let (as_, es, (sstate, staken)) = @ontology.define_entity(
      C19Slot::Witness,
      "p_slot",
      fn(m) {
        (
          m.state_col("state", states=["open", "closed"], initial_states=[
            "open",
          ]),
          m.derived_int("taken"),
        )
      },
    )
    let (ab, _eb, (_bsl, bstate, breason)) = @ontology.define_entity(
      C19Book::Witness,
      "p_book",
      fn(m) {
        (
          m.fact_ref(es, "slot_id"),
          m.state_col("state", states=["held", "cancelled"], initial_states=[
            "held",
          ]),
          m.registered_string("reason"),
        )
      },
    )
    let d_taken = as_.define_derived(
      staken,
      @ontology.DerivedDef::GroupAggregate(
        source_entity="p_book",
        group_by_fks=ReadOnlyArray::from_array([
          @ontology.FkPair::new("slot_id"),
        ]),
        agg=@ontology.AggOp::Count,
        filter=Some(
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Eq,
            @ontology.field_expr(bstate),
            @ontology.Expr::LitString("held"),
          ),
        ),
      ),
    )

    let t_bump = au.export_transition(
      "bump_u",
      body=@ontology.patch_stmt([
        @ontology.patch_set(
          au,
          uval,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Add,
            @ontology.field_expr(uval),
            @ontology.Expr::LitInt(1L),
          ),
        ),
        @ontology.patch_set(au, unote, @ontology.Expr::Param("new_note")),
        @ontology.patch_set(au, uamt, @ontology.Expr::Param("new_amt")),
        @ontology.patch_set(au, uflag, @ontology.Expr::Param("new_flag")),
        @ontology.patch_set(au, uts, @ontology.Expr::Param("new_ts")),
        @ontology.patch_set(au, uopt, @ontology.Expr::Param("new_opt")),
      ]),
    )
    let t_fold_inc = au.export_transition(
      "fold_inc_u",
      body=@ontology.patch_stmt([
        @ontology.patch_set(
          au,
          ufold,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Add,
            @ontology.field_expr(ufold),
            @ontology.Expr::LitInt(10L),
          ),
        ),
      ]),
    )
    let t_close_slot = as_.export_transition(
      "close_s",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([@ontology.patch_state(as_, sstate, "closed")]),
    )
    let t_cancel_bk = ab.export_transition(
      "cancel_bk",
      from_states=Some(["held"]),
      transition_tag=Some("cancel"),
      reached_state=Some("cancelled"),
      body=@ontology.patch_stmt([
        @ontology.patch_state(ab, bstate, "cancelled"),
        @ontology.patch_set(ab, breason, @ontology.Expr::Param("reason")),
      ]),
    )

    let mod_c19 = @ontology.SchemaModule::new(
      "m_c19",
      entities=[
        au.build_spec(),
        as_.build_spec(derived=[d_taken]),
        ab.build_spec(),
      ],
      interactions=[
        @ontology.InteractionDecl::new(
          "bump_u_ver",
          params=[
            {
              name: "uid",
              value_type: @ontology.ColumnValueType::Text,
              required: true,
            },
            {
              name: "new_note",
              value_type: @ontology.ColumnValueType::Text,
              required: true,
            },
            {
              name: "new_amt",
              value_type: @ontology.ColumnValueType::Decimal(
                precision=18,
                scale=2,
              ),
              required: true,
            },
            {
              name: "new_flag",
              value_type: @ontology.ColumnValueType::Bool,
              required: true,
            },
            {
              name: "new_ts",
              value_type: @ontology.ColumnValueType::TimestampMs,
              required: true,
            },
            {
              name: "new_opt",
              value_type: @ontology.ColumnValueType::Text,
              required: false,
            },
          ],
          actions=[
            @ontology.bind_action(
              "act_bump",
              t_bump,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("uid"),
                extra_filter=None,
              ),
            ),
          ],
          outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="p_unrel"),
        ),
        @ontology.InteractionDecl::new(
          "bump_u_proj",
          params=[
            {
              name: "uid",
              value_type: @ontology.ColumnValueType::Text,
              required: true,
            },
            {
              name: "new_note",
              value_type: @ontology.ColumnValueType::Text,
              required: true,
            },
            {
              name: "new_amt",
              value_type: @ontology.ColumnValueType::Decimal(
                precision=18,
                scale=2,
              ),
              required: true,
            },
            {
              name: "new_flag",
              value_type: @ontology.ColumnValueType::Bool,
              required: true,
            },
            {
              name: "new_ts",
              value_type: @ontology.ColumnValueType::TimestampMs,
              required: true,
            },
            {
              name: "new_opt",
              value_type: @ontology.ColumnValueType::Text,
              required: false,
            },
          ],
          actions=[
            @ontology.bind_action(
              "act_bump_p",
              t_bump,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("uid"),
                extra_filter=None,
              ),
            ),
          ],
          outcome=@ontology.OutcomeSpec::Projected(
            entity="p_unrel",
            cols=ReadOnlyArray::from_array([
              @ontology.project_field(uval),
              @ontology.project_field(unote),
            ]),
          ),
        ),
        @ontology.InteractionDecl::new(
          "fold_u_scoped",
          params=[
            {
              name: "uid",
              value_type: @ontology.ColumnValueType::Text,
              required: true,
            },
          ],
          actions=[
            @ontology.bind_action(
              "act_fold_1",
              t_fold_inc,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("uid"),
                extra_filter=None,
              ),
              order=Some(@ontology.OrderSpec::ConstOrder(1L)),
              binding_ordinal=1,
            ),
            @ontology.bind_action(
              "act_fold_2",
              t_fold_inc,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("uid"),
                extra_filter=None,
              ),
              order=Some(@ontology.OrderSpec::ConstOrder(2L)),
              binding_ordinal=2,
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "close_slot_inter",
          params=[
            {
              name: "sid",
              value_type: @ontology.ColumnValueType::Text,
              required: true,
            },
            {
              name: "reason",
              value_type: @ontology.ColumnValueType::Text,
              required: true,
            },
          ],
          actions=[
            @ontology.bind_action(
              "act_close",
              t_close_slot,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("sid"),
                extra_filter=None,
              ),
            ),
          ],
        ),
      ],
      cascade_rules=[
        @ontology.bind_transition_on_enter(
          "r_cancel_on_close",
          es,
          cause_state="closed",
          t_cancel_bk,
          match_spec=@ontology.MatchSpec::MatchByColEq(
            target_col="slot_id",
            scalar=@ontology.ScalarRef::CausePkScalar,
            extra_filter=None,
          ),
        ),
      ],
    )

    let plan = @plan.compile_modules([mod_c19]) catch {
      _ => fail("m_c19 compile failed")
    }
    assert_eq(
      plan.interaction("bump_u_ver").unwrap().isolation,
      @plan.IsolationLevel::ReadCommitted,
    )

    let cd = @driver.CountingDriver::new(pg)
    let cd_drv : &@driver.DatabaseDriver = cd
    let eng = @engine.Engine::open(cd_drv, plan)

    // Seed 5,000 rows in `p_unrel` directly via PG generate_series (fast)
    let _ = pg.execute(
      "INSERT INTO \"p_unrel\" (\"id\", \"_version\", \"val\", \"note\", \"amt\", \"flag\", \"ts\", \"opt_tag\", \"fold_cnt\") SELECT 'u_' || lpad(g::text, 5, '0'), CASE WHEN g = 1 THEN 99 ELSE 1 END, g, 'init', 10.00, false, 1000, 'old', g FROM generate_series(1, 5000) AS g",
      [],
    )
    // Seed 4 slots: s_bg (5000 background bookings), s1 (M=1), s2 (M=20), s3 (M=1000)
    let _ = pg.execute(
      "INSERT INTO \"p_slot\" (\"id\", \"state\", \"taken\") VALUES ('s_bg', 'open', 5000), ('s1', 'open', 1), ('s2', 'open', 20), ('s3', 'open', 1000)",
      [],
    )
    let _ = pg.execute(
      "INSERT INTO \"p_book\" (\"id\", \"slot_id\", \"state\", \"reason\") SELECT 'bg_' || g, 's_bg', 'held', '' FROM generate_series(1, 5000) AS g UNION ALL SELECT 'b1_' || g, 's1', 'held', '' FROM generate_series(1, 1) AS g UNION ALL SELECT 'b2_' || g, 's2', 'held', '' FROM generate_series(1, 20) AS g UNION ALL SELECT 'b3_' || g, 's3', 'held', '' FROM generate_series(1, 1000) AS g",
      [],
    )
    let _ = pg.execute("ANALYZE \"p_unrel\", \"p_slot\", \"p_book\"", [])

    // 1. Single-PK ReadCommitted update: MUST use SetUpdateWithChange, 0 unrelated table scans,
    //    $k bound params (no sentinel in SQL), UpdatedVersion == 2 (NOT 99!)
    cd.reset()
    let sentinel = "SECRET_O'BRIEN_SENTINEL"
    let dec_val = @driver.SqlValue::decimal_from_unscaled(
      @bigint.BigInt::from_int(12345),
      scale=2,
    )
    let r_ver = eng.dispatch(
      "bump_u_ver",
      input=@engine.DispatchInput::new(
        params=Map([
          ("uid", @driver.SqlValue::Text("u_00002")),
          ("new_note", @driver.SqlValue::Text(sentinel)),
          ("new_amt", dec_val),
          ("new_flag", @driver.SqlValue::Bool(true)),
          ("new_ts", @driver.SqlValue::Int(1760000000000L)),
          ("new_opt", @driver.SqlValue::Null),
        ]),
      ),
    )
    let snap_ver = cd.snapshot()
    // Must execute 1 SetUpdateWithChange (0 unrelated tables, 0 FOR NO KEY UPDATE, 0 extra SELECT)
    assert_eq(snap_ver.sql_count, 1)
    for tmpl in snap_ver.normalized_sql_templates {
      assert_true(!tmpl.contains("p_slot"))
      assert_true(!tmpl.contains("p_book"))
      assert_true(!tmpl.contains("FOR NO KEY UPDATE"))
      assert_true(!tmpl.contains("SECRET_O"))
      assert_true(!tmpl.contains("123.45"))
    }
    // EXPLAIN (COSTS OFF) on single-PK SetUpdateWithChange MUST have 0 Seq Scan on 5,000-row p_unrel!
    let ex_u = pg.query(
      "EXPLAIN (COSTS OFF) UPDATE \"p_unrel\" AS t SET \"_version\" = t.\"_version\" + 1, \"val\" = (t.\"val\" + 1::bigint), \"note\" = ($1::text), \"amt\" = ($2::numeric) WHERE t.\"id\" = ($3::text)",
      [
        @driver.SqlValue::Text("explain_note"),
        dec_val,
        @driver.SqlValue::Text("u_00002"),
      ],
    )
    let ex_u_buf = StringBuilder()
    for er in ex_u {
      match er.get_at(0) {
        Some(@driver.SqlValue::Text(line)) => ex_u_buf.write_string(line + "\n")
        _ => ()
      }
    }
    assert_true(!ex_u_buf.to_string().contains("Seq Scan"))
    match r_ver.outcome {
      @engine.DispatchOutcome::UpdatedVersion(entity~, version~) => {
        assert_eq(entity, "p_unrel")
        assert_eq(version, 2L)
      }
      _ => fail("expected UpdatedVersion(p_unrel, 2), got other outcome")
    }

    // 2. Projected outcome: MUST return ONLY the 1 touched row `u_00003`, NOT 5,000 rows!
    cd.reset()
    let r_proj = eng.dispatch(
      "bump_u_proj",
      input=@engine.DispatchInput::new(
        params=Map([
          ("uid", @driver.SqlValue::Text("u_00003")),
          ("new_note", @driver.SqlValue::Text("proj_note")),
          ("new_amt", dec_val),
          ("new_flag", @driver.SqlValue::Bool(false)),
          ("new_ts", @driver.SqlValue::Int(1760000001000L)),
          ("new_opt", @driver.SqlValue::Null),
        ]),
      ),
    )
    let snap_proj = cd.snapshot()
    for tmpl in snap_proj.normalized_sql_templates {
      assert_true(!tmpl.contains("p_slot"))
      assert_true(!tmpl.contains("p_book"))
      assert_true(!tmpl.contains("proj_note"))
    }
    match r_proj.outcome {
      @engine.DispatchOutcome::Projected(entity~, rows~) => {
        assert_eq(entity, "p_unrel")
        assert_eq(rows.length(), 1)
        assert_eq(rows[0][0].1, @driver.SqlValue::Text("u_00003"))
        assert_eq(rows[0][1].1, @driver.SqlValue::Int(4L))
        assert_eq(rows[0][2].1, @driver.SqlValue::Text("proj_note"))
      }
      _ => fail("expected Projected(p_unrel, 1 row)")
    }

    // 2b. Mode D colliding FoldOp on 5,000-row p_unrel MUST use indexed PK scope `WHERE "id" = ANY($1::text[])`
    //     and ZERO scans of unrelated tables `p_slot`/`p_book`!
    cd.reset()
    let _ = eng.dispatch(
      "fold_u_scoped",
      input=@engine.DispatchInput::new(
        params=Map([("uid", @driver.SqlValue::Text("u_00004"))]),
      ),
    )
    let snap_fold = cd.snapshot()
    let mut saw_pk_scope = false
    for tmpl in snap_fold.normalized_sql_templates {
      assert_true(!tmpl.contains("p_slot"))
      assert_true(!tmpl.contains("p_book"))
      assert_true(!tmpl.contains("FROM \"p_unrel\" ORDER BY"))
      if tmpl.contains("\"id\" = ANY($") && tmpl.contains("FOR NO KEY UPDATE") {
        saw_pk_scope = true
      }
    }
    assert_true(saw_pk_scope)
    let u4_row = pg.query(
      "SELECT \"fold_cnt\" FROM \"p_unrel\" WHERE \"id\" = 'u_00004'",
      [],
    )
    assert_eq(u4_row[0].get_at(0), Some(@driver.SqlValue::Int(24L)))

    // 2c. EXPLAIN (COSTS OFF) on multi-row p_book cascade UPDATE MUST have 0 Seq Scan over 6,021 rows!
    let ex_b = pg.query(
      "EXPLAIN (COSTS OFF) UPDATE \"p_book\" AS t SET \"_version\" = t.\"_version\" + 1, \"state\" = 'cancelled' WHERE t.\"slot_id\" = ANY($1::text[]) AND t.\"state\" IN ('held')",
      [@driver.SqlValue::Text("{\"s1\"}")],
    )
    let ex_b_buf = StringBuilder()
    for er in ex_b {
      match er.get_at(0) {
        Some(@driver.SqlValue::Text(line)) => ex_b_buf.write_string(line + "\n")
        _ => ()
      }
    }
    assert_true(!ex_b_buf.to_string().contains("Seq Scan"))

    // 3. Multi-layer non-colliding cascade with Rule-6 reached_state + IVM:
    //    M in {1, 20, 1000} MUST have strictly constant sql_count, bound_param_count,
    //    normalized_sql_templates, ZERO scans of p_unrel, ZERO full-table FOR NO KEY UPDATE!
    let mut base_sql_count = -1
    let mut base_param_count = -1
    let mut base_templates : ReadOnlyArray[String] = ReadOnlyArray::from_array([])
    for pair in [("s1", 1), ("s2", 20), ("s3", 1000)] {
      let sid = pair.0
      let expected_m = pair.1
      cd.reset()
      let res = eng.dispatch(
        "close_slot_inter",
        input=@engine.DispatchInput::new(
          params=Map([
            ("sid", @driver.SqlValue::Text(sid)),
            ("reason", @driver.SqlValue::Text("REASON_SENTINEL_\{sid}")),
          ]),
        ),
      )
      let snap = cd.snapshot()
      assert_eq(res.reached_causes.length(), expected_m)
      for tmpl in snap.normalized_sql_templates {
        assert_true(!tmpl.contains("p_unrel"))
        assert_true(!tmpl.contains("REASON_SENTINEL"))
        assert_true(!tmpl.contains("FROM \"p_book\" ORDER BY"))
        assert_true(!tmpl.contains("FROM \"p_slot\" ORDER BY"))
      }
      if base_sql_count < 0 {
        base_sql_count = snap.sql_count
        base_param_count = snap.total_bound_params
        base_templates = snap.normalized_sql_templates
      } else {
        assert_eq(snap.sql_count, base_sql_count)
        assert_eq(snap.total_bound_params, base_param_count)
        assert_eq(snap.normalized_sql_templates, base_templates)
      }
      // Verify PG materialized taken == 0 and all bookings cancelled
      let slot_rows = pg.query(
        "SELECT \"state\", \"taken\" FROM \"p_slot\" WHERE \"id\" = $1",
        [@driver.SqlValue::Text(sid)],
      )
      assert_eq(slot_rows[0].get_at(0), Some(@driver.SqlValue::Text("closed")))
      assert_eq(slot_rows[0].get_at(1), Some(@driver.SqlValue::Int(0L)))
      let cnt_rows = pg.query(
        "SELECT COUNT(*) FROM \"p_book\" WHERE \"slot_id\" = $1 AND \"state\" = 'cancelled' AND \"reason\" = $2",
        [
          @driver.SqlValue::Text(sid),
          @driver.SqlValue::Text("REASON_SENTINEL_\{sid}"),
        ],
      )
      assert_eq(
        cnt_rows[0].get_at(0),
        Some(@driver.SqlValue::Int(expected_m.to_int64())),
      )
      let chg_rows = pg.query(
        "SELECT COUNT(*) FROM \"_Change_\" WHERE \"tx_id\" = $1 AND \"col_name\" = '_reached_cause'",
        [@driver.SqlValue::Int(res.tx_id)],
      )
      assert_eq(
        chg_rows[0].get_at(0),
        Some(@driver.SqlValue::Int(expected_m.to_int64())),
      )
    }
  })
}

///|
async test "def_c19_01_03: pure MatchBorn hits real PG 23505 PK conflict (0 pre-SELECT), WAR CTE binds Decimal/Text params, mixed _FoldStage_ works with schema cascades/derived" {
  @driver.with_isolated_pg_db("def_c19_01_03", async fn(pg_raw) {
    let pg : &@driver.DatabaseDriver = pg_raw
    // 1. Pure MatchBorn PK conflict + Decimal/Text param binding on a schema that also has unrelated derived/cascade/gate
    let (ai, _ei, (itag, iamt)) = @ontology.define_entity(
      C19Item::Witness,
      "p_item",
      fn(m) {
        (m.fact_string("tag"), m.fact_decimal("amt", precision=18, scale=2))
      },
    )
    let (as_, es, (_sstate, staken)) = @ontology.define_entity(
      C19Slot::Witness,
      "p_slot",
      fn(m) {
        (
          m.state_col("state", states=["open", "closed"], initial_states=[
            "open",
          ]),
          m.derived_int("taken"),
        )
      },
    )
    let (ab, _eb, (_bsl, bstate)) = @ontology.define_entity(
      C19Book::Witness,
      "p_book",
      fn(m) {
        (
          m.fact_ref(es, "slot_id"),
          m.state_col("state", states=["held", "cancelled"], initial_states=[
            "held",
          ]),
        )
      },
    )
    let d_taken = as_.define_derived(
      staken,
      @ontology.DerivedDef::GroupAggregate(
        source_entity="p_book",
        group_by_fks=ReadOnlyArray::from_array([
          @ontology.FkPair::new("slot_id"),
        ]),
        agg=@ontology.AggOp::Count,
        filter=None,
      ),
    )
    let (am, _em, (mst, ma, mb, mtag)) = @ontology.define_entity(
      C19Mix::Witness,
      "p_mix",
      fn(m) {
        (
          m.state_col("state", states=["s0", "s1", "s2"], initial_states=[
            "s0", "s1",
          ]),
          m.registered_int("a"),
          m.registered_int("b"),
          m.registered_string("tag"),
        )
      },
    )

    let b_item = ai.export_birth(
      "create_item",
      body=@ontology.patch_stmt([
        @ontology.birth_set(ai, itag, @ontology.Expr::Param("tag")),
        @ontology.birth_set(ai, iamt, @ontology.Expr::Param("amt")),
      ]),
    )
    let t_f1 = am.export_transition(
      "f1",
      from_states=Some(["s0"]),
      body=@ontology.patch_stmt([
        @ontology.patch_set(
          am,
          ma,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Add,
            @ontology.field_expr(ma),
            @ontology.Expr::LitInt(1L),
          ),
        ),
      ]),
    )
    let t_f2 = am.export_transition(
      "f2",
      from_states=Some(["s0"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(am, mst, "s1"),
        @ontology.patch_set(
          am,
          ma,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Add,
            @ontology.field_expr(ma),
            @ontology.Expr::LitInt(1L),
          ),
        ),
        @ontology.patch_set(
          am,
          mb,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Add,
            @ontology.field_expr(ma),
            @ontology.Expr::LitInt(1L),
          ),
        ),
      ]),
    )
    let t_set = am.export_transition(
      "set_s1",
      from_states=Some(["s1"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(am, mst, "s2"),
        @ontology.patch_set(am, mtag, @ontology.Expr::Param("new_tag")),
      ]),
    )

    let g_slot = as_.define_gate(
      "g_slot_nonneg",
      entered_state="closed",
      refusal_code="SLOT_NEG",
      predicate=@ontology.Expr::Binary(
        @ontology.BinaryOp::Gte,
        @ontology.field_expr(staken),
        @ontology.Expr::LitInt(0L),
      ),
    )

    let mod_mix = @ontology.SchemaModule::new(
      "m_c19_mix",
      entities=[
        ai.build_spec(),
        as_.build_spec(derived=[d_taken], gates=[g_slot]),
        ab.build_spec(),
        am.build_spec(checks=[
          @ontology.CheckConstraint::Predicate(
            name="ck_mix_ab",
            expr=@ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.field_expr(ma),
              @ontology.field_expr(mb),
            ),
          ),
        ]),
      ],
      interactions=[
        @ontology.InteractionDecl::new(
          "born_item",
          params=[
            {
              name: "iid",
              value_type: @ontology.ColumnValueType::Text,
              required: true,
            },
            {
              name: "tag",
              value_type: @ontology.ColumnValueType::Text,
              required: true,
            },
            {
              name: "amt",
              value_type: @ontology.ColumnValueType::Decimal(
                precision=18,
                scale=2,
              ),
              required: true,
            },
          ],
          actions=[
            @ontology.bind_birth_action(
              "b_it",
              b_item,
              id_expr=@ontology.Expr::Param("iid"),
            ),
          ],
          outcome=@ontology.OutcomeSpec::CreatedIds(entity="p_item"),
        ),
        @ontology.InteractionDecl::new(
          "run_mix_with_schema_extras",
          params=[
            {
              name: "fold_tag",
              value_type: @ontology.ColumnValueType::Text,
              required: true,
            },
            {
              name: "set_tag",
              value_type: @ontology.ColumnValueType::Text,
              required: true,
            },
            {
              name: "new_tag",
              value_type: @ontology.ColumnValueType::Text,
              required: true,
            },
          ],
          actions=[
            @ontology.bind_action(
              "a_f1",
              t_f1,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="tag",
                scalar=@ontology.ScalarRef::ParamScalar("fold_tag"),
                extra_filter=None,
              ),
              order=Some(@ontology.OrderSpec::ConstOrder(1L)),
              binding_ordinal=1,
            ),
            @ontology.bind_action(
              "a_f2",
              t_f2,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="tag",
                scalar=@ontology.ScalarRef::ParamScalar("fold_tag"),
                extra_filter=None,
              ),
              order=Some(@ontology.OrderSpec::ConstOrder(2L)),
              binding_ordinal=2,
            ),
            @ontology.bind_action(
              "a_set",
              t_set,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="tag",
                scalar=@ontology.ScalarRef::ParamScalar("set_tag"),
                extra_filter=None,
              ),
            ),
          ],
        ),
      ],
      cascade_rules=[
        @ontology.bind_transition_on_enter(
          "r_cancel",
          es,
          cause_state="closed",
          ab.export_transition(
            "cancel",
            from_states=Some(["held"]),
            body=@ontology.patch_stmt([
              @ontology.patch_state(ab, bstate, "cancelled"),
            ]),
          ),
          match_spec=@ontology.MatchSpec::MatchByColEq(
            target_col="slot_id",
            scalar=@ontology.ScalarRef::CausePkScalar,
            extra_filter=None,
          ),
        ),
      ],
    )

    let plan = @plan.compile_modules([mod_mix]) catch {
      _ => fail("m_c19_mix compile failed")
    }
    let cd = @driver.CountingDriver::new(pg)
    let cd_drv : &@driver.DatabaseDriver = cd
    let eng = @engine.Engine::open(cd_drv, plan)

    // First birth succeeds via SetBirthWithChange, zero SELECT * FOR NO KEY UPDATE
    cd.reset()
    let dec = @driver.SqlValue::decimal_from_unscaled(
      @bigint.BigInt::from_int(9950),
      scale=2,
    )
    let born_res = eng.dispatch(
      "born_item",
      input=@engine.DispatchInput::new(
        params=Map([
          ("iid", @driver.SqlValue::Text("it_1")),
          ("tag", @driver.SqlValue::Text("TAG_SENTINEL_1")),
          ("amt", dec),
        ]),
      ),
    )
    assert_eq(
      born_res.outcome,
      @engine.DispatchOutcome::CreatedIds(
        entity="p_item",
        ids=ReadOnlyArray::from_array(["it_1"]),
      ),
    )
    let s_born = cd.snapshot()
    for tmpl in s_born.normalized_sql_templates {
      assert_true(!tmpl.contains("FOR NO KEY UPDATE"))
      assert_true(!tmpl.contains("p_slot"))
      assert_true(!tmpl.contains("TAG_SENTINEL_1"))
    }

    // Duplicate PK birth MUST hit real PG 23505 (ZERO pre-SELECT) -> DUPLICATE_PRIMARY_KEY:p_item
    cd.reset()
    let mut dup_ok = false
    try {
      let _ = eng.dispatch(
        "born_item",
        input=@engine.DispatchInput::new(
          params=Map([
            ("iid", @driver.SqlValue::Text("it_1")),
            ("tag", @driver.SqlValue::Text("TAG_SENTINEL_2")),
            ("amt", dec),
          ]),
        ),
      )
    } catch {
      @engine.EngineError::Refused(code="DUPLICATE_PRIMARY_KEY:p_item") =>
        dup_ok = true
      err => fail("expected DUPLICATE_PRIMARY_KEY:p_item, got \{err}")
    }
    assert_true(dup_ok)
    let s_dup = cd.snapshot()
    assert_eq(s_dup.sql_count, 1)
    for tmpl in s_dup.normalized_sql_templates {
      assert_true(tmpl.contains("INSERT INTO"))
      assert_true(!tmpl.contains("FOR NO KEY UPDATE"))
    }

    // Mixed fold+set `_FoldStage_p_mix` MUST activate even though schema has cascades & derived!
    // AND params (`fold_tag`, `set_tag`, `new_tag`) MUST be `$k` bound!
    let _ = pg.execute(
      "INSERT INTO \"p_mix\" (\"id\", \"state\", \"a\", \"b\", \"tag\") VALUES ('m1', 's0', 5, 5, 'F_TAG'), ('m2', 's1', 10, 10, 'S_TAG')",
      [],
    )
    cd.reset()
    let _ = eng.dispatch(
      "run_mix_with_schema_extras",
      input=@engine.DispatchInput::new(
        params=Map([
          ("fold_tag", @driver.SqlValue::Text("F_TAG")),
          ("set_tag", @driver.SqlValue::Text("S_TAG")),
          ("new_tag", @driver.SqlValue::Text("MIX_SENTINEL_O'BRIEN")),
        ]),
      ),
    )
    let s_mix = cd.snapshot()
    let mut saw_fold_stage = false
    for tmpl in s_mix.normalized_sql_templates {
      if tmpl.contains("_FoldStage_p_mix") {
        saw_fold_stage = true
      }
      assert_true(!tmpl.contains("p_slot"))
      assert_true(!tmpl.contains("p_book"))
      assert_true(!tmpl.contains("MIX_SENTINEL"))
      assert_true(!tmpl.contains("F_TAG"))
      assert_true(!tmpl.contains("S_TAG"))
    }
    assert_true(saw_fold_stage)
    let m1 = pg.query(
      "SELECT \"state\", \"a\", \"b\" FROM \"p_mix\" WHERE \"id\" = 'm1'",
      [],
    )
    let m2 = pg.query(
      "SELECT \"state\", \"tag\" FROM \"p_mix\" WHERE \"id\" = 'm2'",
      [],
    )
    assert_eq(m1[0].get_at(0), Some(@driver.SqlValue::Text("s1")))
    assert_eq(m1[0].get_at(1), Some(@driver.SqlValue::Int(7L)))
    assert_eq(m1[0].get_at(2), Some(@driver.SqlValue::Int(7L)))
    assert_eq(m2[0].get_at(0), Some(@driver.SqlValue::Text("s2")))
    assert_eq(
      m2[0].get_at(1),
      Some(@driver.SqlValue::Text("MIX_SENTINEL_O'BRIEN")),
    )

    // 2. Cross-table WAR sibling CTE MUST bind Text & Decimal params via $k (not inline)
    let (awa, _ewa, (wa_v, wa_note)) = @ontology.define_entity(
      C19WarA::Witness,
      "war_a",
      fn(m) {
        (
          m.registered_decimal("v", precision=18, scale=2),
          m.registered_string("note"),
        )
      },
    )
    let (awb, _ewb, (wb_v, wb_note)) = @ontology.define_entity(
      C19WarB::Witness,
      "war_b",
      fn(m) {
        (
          m.registered_decimal("v", precision=18, scale=2),
          m.registered_string("note"),
        )
      },
    )
    let t_wa = awa.export_transition(
      "swap_a",
      body=@ontology.patch_stmt([
        @ontology.patch_set(
          awa,
          wa_v,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Add,
            @ontology.Expr::EntityCol(
              entity="war_b",
              row_id_expr=@ontology.Expr::LitString("b1"),
              col="v",
            ),
            @ontology.Expr::Param("bump"),
          ),
        ),
        @ontology.patch_set(awa, wa_note, @ontology.Expr::Param("note_a")),
      ]),
    )
    let t_wb = awb.export_transition(
      "swap_b",
      body=@ontology.patch_stmt([
        @ontology.patch_set(
          awb,
          wb_v,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Add,
            @ontology.Expr::EntityCol(
              entity="war_a",
              row_id_expr=@ontology.Expr::LitString("a1"),
              col="v",
            ),
            @ontology.Expr::Param("bump"),
          ),
        ),
        @ontology.patch_set(awb, wb_note, @ontology.Expr::Param("note_b")),
      ]),
    )
    let mod_war = @ontology.SchemaModule::new(
      "m_c19_war",
      entities=[awa.build_spec(), awb.build_spec()],
      interactions=[
        @ontology.InteractionDecl::new(
          "run_war_params",
          params=[
            {
              name: "bump",
              value_type: @ontology.ColumnValueType::Decimal(
                precision=18,
                scale=2,
              ),
              required: true,
            },
            {
              name: "note_a",
              value_type: @ontology.ColumnValueType::Text,
              required: true,
            },
            {
              name: "note_b",
              value_type: @ontology.ColumnValueType::Text,
              required: true,
            },
          ],
          actions=[
            @ontology.bind_action(
              "do_a",
              t_wa,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="a1"),
            ),
            @ontology.bind_action(
              "do_b",
              t_wb,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="b1"),
            ),
          ],
        ),
      ],
    )
    let plan_war = @plan.compile_modules([mod_war]) catch {
      _ => fail("m_c19_war compile failed")
    }
    let eng_war = @engine.Engine::open(cd_drv, plan_war)
    eng_war.seed_rows(@kernel.Cap::mint(), "war_a", [
      [
        ("id", @driver.SqlValue::Text("a1")),
        (
          "v",
          @driver.SqlValue::decimal_from_unscaled(
            @bigint.BigInt::from_int(1000),
            scale=2,
          ),
        ),
        ("note", @driver.SqlValue::Text("")),
      ],
    ])
    eng_war.seed_rows(@kernel.Cap::mint(), "war_b", [
      [
        ("id", @driver.SqlValue::Text("b1")),
        (
          "v",
          @driver.SqlValue::decimal_from_unscaled(
            @bigint.BigInt::from_int(2500),
            scale=2,
          ),
        ),
        ("note", @driver.SqlValue::Text("")),
      ],
    ])
    cd.reset()
    let _ = eng_war.dispatch(
      "run_war_params",
      input=@engine.DispatchInput::new(
        params=Map([
          (
            "bump",
            @driver.SqlValue::decimal_from_unscaled(
              @bigint.BigInt::from_int(150),
              scale=2,
            ),
          ),
          ("note_a", @driver.SqlValue::Text("WAR_SENTINEL_A")),
          ("note_b", @driver.SqlValue::Text("WAR_SENTINEL_B")),
        ]),
      ),
    )
    let s_war = cd.snapshot()
    assert_eq(s_war.sql_count, 1)
    for tmpl in s_war.normalized_sql_templates {
      assert_true(!tmpl.contains("WAR_SENTINEL"))
      assert_true(!tmpl.contains("1.50"))
    }
    let ra = pg.query(
      "SELECT \"v\"::text, \"note\" FROM \"war_a\" WHERE \"id\" = 'a1'",
      [],
    )
    let rb = pg.query(
      "SELECT \"v\"::text, \"note\" FROM \"war_b\" WHERE \"id\" = 'b1'",
      [],
    )
    assert_eq(ra[0].get_at(0), Some(@driver.SqlValue::Text("26.50")))
    assert_eq(ra[0].get_at(1), Some(@driver.SqlValue::Text("WAR_SENTINEL_A")))
    assert_eq(rb[0].get_at(0), Some(@driver.SqlValue::Text("11.50")))
    assert_eq(rb[0].get_at(1), Some(@driver.SqlValue::Text("WAR_SENTINEL_B")))
  })
}

///|
async test "def_c19_04: mid-tx RetryExhausted retains last_sqlstate (40001/40P01), cross-agg pre/post SameRowScalar refresh, Decimal Abs/Min/Max/Mul" {
  @driver.with_isolated_pg_db("def_c19_04", async fn(pg_raw) {
    let pg : &@driver.DatabaseDriver = pg_raw

    // 1. Mid-tx 40001 & 40P01 RetryExhausted MUST preserve exact last_sqlstate!
    let (ai, _ei, ival) = @ontology.define_entity(
      C19Item::Witness,
      "retry_item",
      fn(m) { m.registered_int("val") },
    )
    let mod_r = @ontology.SchemaModule::new(
      "m_retry",
      entities=[ai.build_spec()],
      interactions=[
        @ontology.InteractionDecl::new("touch", actions=[
          @ontology.bind_action(
            "a1",
            ai.export_transition(
              "inc",
              body=@ontology.patch_stmt([
                @ontology.patch_set(
                  ai,
                  ival,
                  @ontology.Expr::Binary(
                    @ontology.BinaryOp::Add,
                    @ontology.field_expr(ival),
                    @ontology.Expr::LitInt(1L),
                  ),
                ),
              ]),
            ),
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="r1"),
          ),
        ]),
      ],
    )
    let plan_r = @plan.compile_modules([mod_r]) catch {
      _ => fail("m_retry compile failed")
    }
    let eng_base = @engine.Engine::open(pg, plan_r)
    eng_base.seed_rows(@kernel.Cap::mint(), "retry_item", [
      [("id", @driver.SqlValue::Text("r1")), ("val", @driver.SqlValue::Int(1L))],
    ])
    for ss in ["40001", "40P01"] {
      let raw_drv : MidTxConflictDriver = { inner: pg, sqlstate: ss, }
      let conflict_drv : &@driver.DatabaseDriver = raw_drv
      let eng_c = @engine.Engine::new(conflict_drv, plan_r, max_retries=2)
      let mut got_exact = false
      try {
        let _ = eng_c.dispatch("touch")
      } catch {
        @engine.EngineError::RetryExhausted(attempts~, last_sqlstate~, ..) => {
          assert_eq(attempts, 2)
          assert_eq(last_sqlstate, Some(ss))
          got_exact = true
        }
        err =>
          fail("expected RetryExhausted(last_sqlstate=Some(\{ss})), got \{err}")
      }
      assert_true(got_exact)
    }

    // 2. Cross-aggregate pre-scalar & post-scalar SameRowScalar on the SAME entity
    let (an, _en, (_npar, nbase, npre, nsub_sum, npost)) = @ontology.define_entity(
      C19Node::Witness,
      "c19_node",
      fn(m) {
        (
          m.fact_string("parent_id", nullable=true),
          m.registered_int("base"),
          m.derived_int("pre_dbl"),
          m.derived_int("child_sum"),
          m.derived_int("post_total"),
        )
      },
    )
    let d_pre = an.define_derived(
      npre,
      @ontology.DerivedDef::SameRowScalar(
        expr=@ontology.Expr::Binary(
          @ontology.BinaryOp::Mul,
          @ontology.field_expr(nbase),
          @ontology.Expr::LitInt(2L),
        ),
      ),
    )
    let d_sum = an.define_derived(
      nsub_sum,
      @ontology.DerivedDef::GroupAggregate(
        source_entity="c19_node",
        group_by_fks=ReadOnlyArray::from_array([
          @ontology.FkPair::new("parent_id"),
        ]),
        agg=@ontology.AggOp::Sum(@ontology.field_expr(npre)),
        filter=None,
      ),
    )
    let d_post = an.define_derived(
      npost,
      @ontology.DerivedDef::SameRowScalar(
        expr=@ontology.Expr::Binary(
          @ontology.BinaryOp::Add,
          @ontology.field_expr(nsub_sum),
          @ontology.Expr::LitInt(10L),
        ),
      ),
    )
    let mod_n = @ontology.SchemaModule::new("m_node", entities=[
      an.build_spec(derived=[d_pre, d_sum, d_post]),
    ])
    let plan_n = @plan.compile_modules([mod_n]) catch {
      _ => fail("m_node compile failed")
    }
    let eng_n = @engine.Engine::open(pg, plan_n)
    eng_n.seed_rows(@kernel.Cap::mint(), "c19_node", [
      [
        ("id", @driver.SqlValue::Text("root")),
        ("parent_id", @driver.SqlValue::Null),
        ("base", @driver.SqlValue::Int(5L)),
      ],
      [
        ("id", @driver.SqlValue::Text("c1")),
        ("parent_id", @driver.SqlValue::Text("root")),
        ("base", @driver.SqlValue::Int(7L)),
      ],
      [
        ("id", @driver.SqlValue::Text("c2")),
        ("parent_id", @driver.SqlValue::Text("root")),
        ("base", @driver.SqlValue::Int(3L)),
      ],
    ])
    // root: pre_dbl = 10, child_sum = 7*2 + 3*2 = 20, post_total = 20 + 10 = 30!
    let nr = pg.query(
      "SELECT \"pre_dbl\", \"child_sum\", \"post_total\" FROM \"c19_node\" WHERE \"id\" = 'root'",
      [],
    )
    assert_eq(nr[0].get_at(0), Some(@driver.SqlValue::Int(10L)))
    assert_eq(nr[0].get_at(1), Some(@driver.SqlValue::Int(20L)))
    assert_eq(nr[0].get_at(2), Some(@driver.SqlValue::Int(30L)))

    // 3. Decimal Abs / Min / Max / Mul in eval.mbt (exercised inside an ordered FoldOp)
    let (ad, _ed, (dx, dy, dout_abs, dout_mul, dout_min, dout_max)) = @ontology.define_entity(
      C19Dec::Witness,
      "c19_dec",
      fn(m) {
        (
          m.registered_decimal("x", precision=18, scale=2),
          m.registered_decimal("y", precision=18, scale=2),
          m.registered_decimal("out_abs", precision=18, scale=2),
          m.registered_decimal("out_mul", precision=18, scale=4),
          m.registered_decimal("out_min", precision=18, scale=2),
          m.registered_decimal("out_max", precision=18, scale=2),
        )
      },
    )
    let t_d1 = ad.export_transition(
      "dec_fold_1",
      body=@ontology.patch_stmt([
        @ontology.patch_set(
          ad,
          dout_abs,
          @ontology.Expr::Unary(
            @ontology.UnaryOp::Abs,
            @ontology.field_expr(dx),
          ),
        ),
        @ontology.patch_set(
          ad,
          dout_mul,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Mul,
            @ontology.field_expr(dx),
            @ontology.field_expr(dy),
          ),
        ),
      ]),
    )
    let t_d2 = ad.export_transition(
      "dec_fold_2",
      body=@ontology.patch_stmt([
        @ontology.patch_set(
          ad,
          dout_min,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Min,
            @ontology.field_expr(dx),
            @ontology.field_expr(dy),
          ),
        ),
        @ontology.patch_set(
          ad,
          dout_max,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Max,
            @ontology.field_expr(dx),
            @ontology.field_expr(dy),
          ),
        ),
        @ontology.patch_set(
          ad,
          dout_abs,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Add,
            @ontology.field_expr(dout_abs),
            @ontology.Expr::LitDecimal(unscaled="100", scale=2),
          ),
        ),
      ]),
    )
    let mod_d = @ontology.SchemaModule::new(
      "m_dec",
      entities=[ad.build_spec()],
      interactions=[
        @ontology.InteractionDecl::new("run_dec_fold", actions=[
          @ontology.bind_action(
            "a_d1",
            t_d1,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="d1"),
            order=Some(@ontology.OrderSpec::ConstOrder(1L)),
            binding_ordinal=1,
          ),
          @ontology.bind_action(
            "a_d2",
            t_d2,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="d1"),
            order=Some(@ontology.OrderSpec::ConstOrder(2L)),
            binding_ordinal=2,
          ),
        ]),
      ],
    )
    let plan_d = @plan.compile_modules([mod_d]) catch {
      _ => fail("m_dec compile failed")
    }
    let eng_d = @engine.Engine::open(pg, plan_d)
    eng_d.seed_rows(@kernel.Cap::mint(), "c19_dec", [
      [
        ("id", @driver.SqlValue::Text("d1")),
        (
          "x",
          @driver.SqlValue::decimal_from_unscaled(
            @bigint.BigInt::from_int(-350),
            scale=2,
          ),
        ),
        (
          "y",
          @driver.SqlValue::decimal_from_unscaled(
            @bigint.BigInt::from_int(200),
            scale=2,
          ),
        ),
        (
          "out_abs",
          @driver.SqlValue::decimal_from_unscaled(
            @bigint.BigInt::from_int(0),
            scale=2,
          ),
        ),
        (
          "out_mul",
          @driver.SqlValue::decimal_from_unscaled(
            @bigint.BigInt::from_int(0),
            scale=4,
          ),
        ),
        (
          "out_min",
          @driver.SqlValue::decimal_from_unscaled(
            @bigint.BigInt::from_int(0),
            scale=2,
          ),
        ),
        (
          "out_max",
          @driver.SqlValue::decimal_from_unscaled(
            @bigint.BigInt::from_int(0),
            scale=2,
          ),
        ),
      ],
    ])
    let _ = eng_d.dispatch("run_dec_fold")
    let dr = pg.query(
      "SELECT \"out_abs\"::text, \"out_mul\"::text, \"out_min\"::text, \"out_max\"::text FROM \"c19_dec\" WHERE \"id\" = 'd1'",
      [],
    )
    // |-3.50| + 1.00 = 4.50; (-3.50)*(2.00) = -7.0000; min = -3.50; max = 2.00
    assert_eq(dr[0].get_at(0), Some(@driver.SqlValue::Text("4.50")))
    assert_eq(dr[0].get_at(1), Some(@driver.SqlValue::Text("-7.0000")))
    assert_eq(dr[0].get_at(2), Some(@driver.SqlValue::Text("-3.50")))
    assert_eq(dr[0].get_at(3), Some(@driver.SqlValue::Text("2.00")))
  })
}
