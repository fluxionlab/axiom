///|
/// `M-01-S2` PostgreSQL 18 Engine Regression Suite (`REQ-04` + `REQ-06` + `REQ-07`, `D-03` + `D-05` + `D-06`, `R-04`)
/// (`native` + `js`):
/// 1. `REQ-04`: Dual-table `OutcomeSpec::Projected` cross-table `Has` policy linearizability
///    (24 rounds concurrent `tx_a` vs `tx_b` -> 0 violations, 0 deadlocks) + `_Gate_Erasure_`
///    runtime `LOCK TABLE "_Gate_Erasure_<gid>" IN SHARE MODE` mounting for `IsLive(CallerId)`;
/// 2. `REQ-06` (with physical FK): `ReadCommitted + Shared` root-anchor `MatchBorn` Mode D
///    (`Extremum` + non-delta `GroupAggregate`) -> 5,000-row analyzed PG 18 `EXPLAIN (COSTS OFF)`
///    0 `Seq Scan`, zero unscoped full-table child lock, and 16-round concurrent non-blocking;
/// 3. `REQ-06` (without physical FK & mixed `MatchByColEq + MatchBorn`): orphan child rows loaded
///    and aggregated accurately for both pure `MatchBorn` and mixed `MatchByColEq + MatchBorn`,
///    with 5,000-row `EXPLAIN (COSTS OFF)` 0 `Seq Scan` and concurrent consistency;
/// 4. `REQ-07`: `Engine::fire_due_timer` `need_root_retry` branch executes `sleep_retry_backoff`
///    instead of hot-spinning on concurrent `causal_root_col` updates.

///|
priv enum S2eDocA {
  Witness
}

///|
priv enum S2eDocB {
  Witness
}

///|
priv enum S2eSubj {
  Witness
}

///|
priv enum S2eNotice {
  Witness
}

///|
priv enum S2eRootFk {
  Witness
}

///|
priv enum S2eChildFk {
  Witness
}

///|
priv enum S2eRootNf {
  Witness
}

///|
priv enum S2eChildNf {
  Witness
}

///|
priv enum S2eTmHost {
  Witness
}

///|
fn s2e_param(
  name : String,
  value_type : @ontology.ColumnValueType,
  required~ : Bool = true,
) -> @ontology.ParamDecl {
  { name, value_type, required, }
}

///|
priv struct S2eSqlSpyTx {
  inner : &@driver.TransactionConn
  entries : Array[(String, Array[@driver.SqlValue])]
  delay_substring : String?
  delay_ms : Int32
}

///|
impl @driver.TransactionConn for S2eSqlSpyTx with fn tx_id(self) {
  self.inner.tx_id()
}

///|
impl @driver.TransactionConn for S2eSqlSpyTx with fn isolation(self) {
  self.inner.isolation()
}

///|
impl @driver.TransactionConn for S2eSqlSpyTx with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.TransactionConn for S2eSqlSpyTx with fn query(self, sql, params) {
  match self.delay_substring {
    Some(sub) =>
      if self.delay_ms > 0 && sql.contains(sub) {
        @async.sleep(self.delay_ms)
      }
    None => ()
  }
  self.entries.push((sql, params))
  self.inner.query(sql, params)
}

///|
impl @driver.TransactionConn for S2eSqlSpyTx with fn execute(self, sql, params) {
  match self.delay_substring {
    Some(sub) =>
      if self.delay_ms > 0 && sql.contains(sub) {
        @async.sleep(self.delay_ms)
      }
    None => ()
  }
  self.entries.push((sql, params))
  self.inner.execute(sql, params)
}

///|
impl @driver.TransactionConn for S2eSqlSpyTx with fn savepoint(self, name) {
  self.inner.savepoint(name)
}

///|
impl @driver.TransactionConn for S2eSqlSpyTx with fn release_savepoint(
  self,
  name,
) {
  self.inner.release_savepoint(name)
}

///|
impl @driver.TransactionConn for S2eSqlSpyTx with fn rollback_to_savepoint(
  self,
  name,
) {
  self.inner.rollback_to_savepoint(name)
}

///|
impl @driver.TransactionConn for S2eSqlSpyTx with fn last_constraint_name(self) {
  self.inner.last_constraint_name()
}

///|
priv struct S2eSqlSpyDriver {
  inner : &@driver.DatabaseDriver
  entries : Array[(String, Array[@driver.SqlValue])]
  delay_substring : String?
  delay_ms : Int32
  commit_delay_ms : Int32
}

///|
fn S2eSqlSpyDriver::new(
  inner : &@driver.DatabaseDriver,
  delay_substring~ : String? = None,
  delay_ms~ : Int32 = 0,
  commit_delay_ms~ : Int32 = 0,
) -> S2eSqlSpyDriver {
  { inner, entries: [], delay_substring, delay_ms, commit_delay_ms, }
}

///|
fn S2eSqlSpyDriver::reset(self : S2eSqlSpyDriver) -> Unit {
  self.entries.clear()
}

///|
impl @driver.DatabaseDriver for S2eSqlSpyDriver with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.DatabaseDriver for S2eSqlSpyDriver with fn capabilities(self) {
  self.inner.capabilities()
}

///|
impl @driver.DatabaseDriver for S2eSqlSpyDriver with fn query(self, sql, params) {
  self.entries.push((sql, params))
  self.inner.query(sql, params)
}

///|
impl @driver.DatabaseDriver for S2eSqlSpyDriver with fn execute(
  self,
  sql,
  params,
) {
  self.entries.push((sql, params))
  self.inner.execute(sql, params)
}

///|
impl @driver.DatabaseDriver for S2eSqlSpyDriver with fn begin_transaction(
  self,
  iso,
) {
  let tx = self.inner.begin_transaction(iso)
  let wrapped : S2eSqlSpyTx = {
    inner: tx,
    entries: self.entries,
    delay_substring: self.delay_substring,
    delay_ms: self.delay_ms,
  }
  wrapped
}

///|
impl @driver.DatabaseDriver for S2eSqlSpyDriver with fn commit(self, tx) {
  if self.commit_delay_ms > 0 {
    @async.sleep(self.commit_delay_ms)
  }
  self.inner.commit(tx)
}

///|
impl @driver.DatabaseDriver for S2eSqlSpyDriver with fn rollback(self, tx) {
  self.inner.rollback(tx)
}

///|
impl @driver.DatabaseDriver for S2eSqlSpyDriver with fn close(self) {
  self.inner.close()
}

///|
async fn s2e_pg_deadlocks(pg : &@driver.DatabaseDriver) -> Int64 {
  let rows = pg.query(
    "SELECT COALESCE(deadlocks, 0)::bigint FROM pg_stat_database WHERE datname = current_database()",
    [],
  )
  if rows.length() == 0 {
    0L
  } else {
    match rows[0].get_at(0) {
      Some(@driver.SqlValue::Int(n)) => n
      _ => 0L
    }
  }
}

///|
async fn s2e_assert_explain_zero_seq_scan(
  pg : &@driver.DatabaseDriver,
  sql : String,
  params : Array[@driver.SqlValue],
  label : String,
) -> Unit {
  let exp_rows = pg.query("EXPLAIN (COSTS OFF) " + sql, params)
  let buf = StringBuilder()
  let mut saw_seq = false
  for r in exp_rows {
    match r.get_at(0) {
      Some(@driver.SqlValue::Text(line)) => {
        buf.write_string(line)
        buf.write_char('\n')
        if line.contains("Seq Scan") {
          saw_seq = true
        }
      }
      _ => ()
    }
  }
  if saw_seq {
    fail(
      "[\{label}] EXPLAIN Seq Scan detected!\nSQL: \{sql}\nPLAN:\n\{buf.to_string()}",
    )
  }
}

///|
async test "m01_s2_engine_req04: dual-table OutcomeSpec::Projected cross-table policy linearizability (24 rounds) and _Gate_Erasure_ mounting" {
  // Part A: Dual-table `s2e_doc_a` / `s2e_doc_b` with mutual `Has` policies on `active == true`.
  // Under serializability, starting from (a=true, b=true), running `tx_a` (sets a=false, projects a)
  // and `tx_b` (sets b=false, projects b) concurrently MUST NEVER return 1 row for BOTH!
  // Always exact `a_rows + b_rows == 1` (0 linearizability violations, 0 deadlocks).
  @driver.with_isolated_pg_db("s2_proj_linear", max_connections=8, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let (auth_a, _ent_a, col_a_act) = @ontology.define_entity(
      S2eDocA::Witness,
      "s2e_doc_a",
      fn(m) { m.registered_bool("active") },
    )
    let (auth_b, _ent_b, col_b_act) = @ontology.define_entity(
      S2eDocB::Witness,
      "s2e_doc_b",
      fn(m) { m.registered_bool("active") },
    )
    let tr_a = auth_a.export_transition(
      "tr_a_off",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_a, col_a_act, @ontology.Expr::LitBool(false)),
      ]),
    )
    let tr_b = auth_b.export_transition(
      "tr_b_off",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_b, col_b_act, @ontology.Expr::LitBool(false)),
      ]),
    )
    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_s2e_proj_dual",
        entities=[auth_a.build_spec(), auth_b.build_spec()],
        policies=[
          @ontology.PolicySpec::new(
            name="pol_a_sees_b",
            entity="s2e_doc_a",
            mode=@ontology.PolicyMode::Allow,
            shows_cols=["active"],
            predicate=@ontology.PolicyExpr::Has(
              entity="s2e_doc_b",
              predicate=@ontology.PolicyExpr::Predicate(
                @ontology.Expr::Binary(
                  @ontology.BinaryOp::Eq,
                  @ontology.field_expr(col_b_act),
                  @ontology.Expr::LitBool(true),
                ),
              ),
            ),
          ),
          @ontology.PolicySpec::new(
            name="pol_b_sees_a",
            entity="s2e_doc_b",
            mode=@ontology.PolicyMode::Allow,
            shows_cols=["active"],
            predicate=@ontology.PolicyExpr::Has(
              entity="s2e_doc_a",
              predicate=@ontology.PolicyExpr::Predicate(
                @ontology.Expr::Binary(
                  @ontology.BinaryOp::Eq,
                  @ontology.field_expr(col_a_act),
                  @ontology.Expr::LitBool(true),
                ),
              ),
            ),
          ),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "tx_a",
            params=[s2e_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "act_a",
                tr_a,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("id"),
                  extra_filter=None,
                ),
              ),
            ],
            outcome=@ontology.OutcomeSpec::Projected(
              entity="s2e_doc_a",
              cols=ReadOnlyArray::from_array([
                @ontology.project_field(col_a_act),
              ]),
            ),
          ),
          @ontology.InteractionDecl::new(
            "tx_b",
            params=[s2e_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "act_b",
                tr_b,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("id"),
                  extra_filter=None,
                ),
              ),
            ],
            outcome=@ontology.OutcomeSpec::Projected(
              entity="s2e_doc_b",
              cols=ReadOnlyArray::from_array([
                @ontology.project_field(col_b_act),
              ]),
            ),
          ),
        ],
      ),
    ])

    let eng_plain = @engine.Engine::open(pg, plan, max_retries=16)
    // Hold `tx_a` open for 40ms right before COMMIT while `tx_b` starts 10ms later so under
    // `ReadCommitted` BOTH execute UPDATE + Projected SELECT while the peer is uncommitted,
    // deterministically triggering the linearizability violation (`a_cnt + b_cnt == 2`).
    let delay_drv = S2eSqlSpyDriver::new(pg, commit_delay_ms=40)
    let eng_delayed = @engine.Engine::new(delay_drv, plan, max_retries=16)

    let dl_before = s2e_pg_deadlocks(pg)
    let mut violations = 0
    for round = 0; round < 24; round = round + 1 {
      let _ = pg.execute("DELETE FROM \"s2e_doc_a\"", [])
      let _ = pg.execute("DELETE FROM \"s2e_doc_b\"", [])
      let _ = pg.execute(
        "INSERT INTO \"s2e_doc_a\" (\"id\", \"_version\", \"active\") VALUES ('a1', 1, TRUE)",
        [],
      )
      let _ = pg.execute(
        "INSERT INTO \"s2e_doc_b\" (\"id\", \"_version\", \"active\") VALUES ('b1', 1, TRUE)",
        [],
      )
      let a_cnt : Ref[Int32] = { val: -1, }
      let b_cnt : Ref[Int32] = { val: -1, }
      @async.with_task_group(fn(group) {
        group.spawn_bg(async fn() {
          let r = eng_delayed.dispatch(
            "tx_a",
            input=@engine.DispatchInput::new(
              params=Map([("id", @driver.SqlValue::Text("a1"))]),
              now_ms=1000L + round.to_int64(),
            ),
          )
          match r.outcome {
            @engine.DispatchOutcome::Projected(rows~, ..) =>
              a_cnt.val = rows.length()
            _ => fail("expected Projected outcome for tx_a")
          }
        })
        group.spawn_bg(async fn() {
          @async.sleep(10)
          let r = eng_plain.dispatch(
            "tx_b",
            input=@engine.DispatchInput::new(
              params=Map([("id", @driver.SqlValue::Text("b1"))]),
              now_ms=1000L + round.to_int64(),
            ),
          )
          match r.outcome {
            @engine.DispatchOutcome::Projected(rows~, ..) =>
              b_cnt.val = rows.length()
            _ => fail("expected Projected outcome for tx_b")
          }
        })
      })
      if a_cnt.val + b_cnt.val != 1 {
        violations = violations + 1
      }
    }
    let dl_after = s2e_pg_deadlocks(pg)
    assert_eq(
      violations,
      0,
      msg="dual-table Projected cross-table policy MUST preserve linearizability (0 violations across 24 rounds)",
    )
    assert_eq(dl_after - dl_before, 0L)
  })

  // Part B: Verify runtime `_Gate_Erasure_` acquisition on `OutcomeSpec::Projected` with
  // `IsLive(CallerId)` targeting an unreferenced `Subject` entity.
  @driver.with_isolated_pg_db("s2_proj_erasure", max_connections=4, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let (auth_u, _ent_u, _u_email) = @ontology.define_entity(
      S2eSubj::Witness,
      "s2e_user",
      fn(m) {
        m.registered_personal_string("email", subject_entity="s2e_user", subject_path=[
          "id",
        ])
      },
    )
    let (auth_n, _ent_n, n_title) = @ontology.define_entity(
      S2eNotice::Witness,
      "s2e_notice",
      fn(m) { m.registered_string("title") },
    )
    let tr_n = auth_n.export_transition(
      "tr_n_title",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_n, n_title, @ontology.Expr::Param("title")),
      ]),
    )
    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_s2e_proj_erasure",
        entities=[auth_u.build_spec(), auth_n.build_spec()],
        policies=[
          @ontology.PolicySpec::new(
            name="pol_notice_live_caller",
            entity="s2e_notice",
            mode=@ontology.PolicyMode::Allow,
            shows_cols=["title"],
            predicate=@ontology.PolicyExpr::IsLive(
              subject_expr=@ontology.Expr::CallerId,
              is_caller_param_derived=false,
            ),
          ),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "touch_notice",
            params=[
              s2e_param("id", @ontology.ColumnValueType::Text),
              s2e_param("title", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_action(
                "an",
                tr_n,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("id"),
                  extra_filter=None,
                ),
              ),
            ],
            outcome=@ontology.OutcomeSpec::Projected(
              entity="s2e_notice",
              cols=ReadOnlyArray::from_array([@ontology.project_field(n_title)]),
            ),
          ),
        ],
      ),
    ])
    let _ = @engine.Engine::open(pg, plan, max_retries=8)
    let _ = pg.execute(
      "INSERT INTO \"s2e_user\" (\"id\", \"_version\", \"_erased\", \"email\") VALUES ('u1', 1, FALSE, 'u1@test.local')",
      [],
    )
    let _ = pg.execute(
      "INSERT INTO \"s2e_notice\" (\"id\", \"_version\", \"title\") VALUES ('n1', 1, 'old')",
      [],
    )
    let spy = S2eSqlSpyDriver::new(pg)
    let eng = @engine.Engine::new(spy, plan, max_retries=8)
    let res = eng.dispatch(
      "touch_notice",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("n1")),
          ("title", @driver.SqlValue::Text("new")),
        ]),
        caller_id=Some("u1"),
        now_ms=2000L,
      ),
    )
    match res.outcome {
      @engine.DispatchOutcome::Projected(rows~, ..) =>
        assert_eq(rows.length(), 1)
      _ => fail("expected Projected outcome")
    }
    let ep = plan.erasure_plan("s2e_user").unwrap()
    let expected_gate = "\"_Gate_Erasure_\{ep.erasure_gate_id}\""
    let mut saw_erasure_gate = false
    for entry in spy.entries {
      if entry.0.contains("LOCK TABLE") &&
        entry.0.contains(expected_gate) &&
        entry.0.contains("IN SHARE MODE") {
        saw_erasure_gate = true
        break
      }
    }
    assert_true(
      saw_erasure_gate,
      msg="expected touch_notice to execute LOCK TABLE \{expected_gate} IN SHARE MODE",
    )
  })
}

///|
async test "m01_s2_engine_req06_fk: ReadCommitted+Shared root-anchor MatchBorn Mode D (with physical FK) — 5k EXPLAIN 0 Seq Scan & concurrent consistency" {
  @driver.with_isolated_pg_db("s2_mb_fk", max_connections=8, async fn(pg_raw) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let (auth_r, ent_r, (r_label, r_max, r_cnt)) = @ontology.define_entity(
      S2eRootFk::Witness,
      "s2e_root_fk",
      fn(m) {
        (
          m.fact_string("label"),
          m.derived_int("max_score", nullable=true),
          m.derived_int("high_cnt"),
        )
      },
    )
    let (auth_c, _ent_c, (c_rid, c_score)) = @ontology.define_entity(
      S2eChildFk::Witness,
      "s2e_child_fk",
      fn(m) { (m.fact_ref(ent_r, "root_id"), m.registered_int("score")) },
    )
    let d_max = auth_r.define_derived(
      r_max,
      @ontology.DerivedDef::Extremum(
        source_entity="s2e_child_fk",
        group_by_fks=ReadOnlyArray::from_array([
          { child_fk_col: "root_id", parent_ref_col: "id", },
        ]),
        kind=@ontology.ExtremumKind::Latest,
        order_col="score",
        value_col="score",
        filter=None,
      ),
    )
    let d_cnt = auth_r.define_derived(
      r_cnt,
      @ontology.DerivedDef::GroupAggregate(
        source_entity="s2e_child_fk",
        group_by_fks=ReadOnlyArray::from_array([
          { child_fk_col: "root_id", parent_ref_col: "id", },
        ]),
        agg=@ontology.AggOp::Count,
        filter=Some(
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Gte,
            @ontology.field_expr(c_score),
            @ontology.Expr::LitInt(50L),
          ),
        ),
      ),
    )
    let b_root = auth_r.export_birth(
      "b_s2e_root_fk",
      body=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.Expr::Param("label"),
          @ontology.Expr::LitString("__FORBID__"),
        ),
        then_branch=@ontology.TransitionStmt::Refuse(
          code="FORBID_LABEL",
          branch_ordinal=0,
        ),
        else_branch=@ontology.patch_stmt([
          @ontology.birth_set(auth_r, r_label, @ontology.Expr::Param("label")),
        ]),
      ),
    )
    let b_child = auth_c.export_birth(
      "b_s2e_child_fk",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_c, c_rid, @ontology.Expr::Param("root_id")),
        @ontology.birth_set(auth_c, c_score, @ontology.Expr::Param("score")),
      ]),
    )
    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_s2e_mb_fk",
        entities=[
          auth_r.build_spec(derived=[d_max, d_cnt]),
          auth_c.build_spec(foreign_keys=[
            {
              name: "fk_s2e_cfk_r",
              child_fk_col: "root_id",
              target_entity: "s2e_root_fk",
              parent_ref_col: "id",
            },
          ]),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "born_root",
            params=[
              s2e_param("rid", @ontology.ColumnValueType::Text),
              s2e_param("label", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "abr",
                b_root,
                id_expr=@ontology.Expr::Param("rid"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "add_child",
            params=[
              s2e_param("cid", @ontology.ColumnValueType::Text),
              s2e_param("root_id", @ontology.ColumnValueType::Text),
              s2e_param("score", @ontology.ColumnValueType::Int64),
            ],
            actions=[
              @ontology.bind_birth_action(
                "abc",
                b_child,
                id_expr=@ontology.Expr::Param("cid"),
              ),
            ],
          ),
        ],
      ),
    ])

    // Verify `born_root` is classified as `ReadCommitted + Shared(gid)` with empty `unified_prelocks`
    let ip_br = plan.interaction("born_root").unwrap()
    assert_eq(ip_br.isolation, @plan.IsolationLevel::ReadCommitted)
    assert_true(ip_br.group_gate_mode is @plan.GroupGateMode::Shared(..))
    assert_eq(ip_br.unified_prelocks.length(), 0)

    let eng = @engine.Engine::open(pg, plan, max_retries=8)
    // Bulk seed 500 roots + 5,000 child rows & ANALYZE so PG chooses real index plans
    let _ = pg.execute(
      "INSERT INTO \"s2e_root_fk\" (\"id\", \"_version\", \"label\", \"max_score\", \"high_cnt\") SELECT 'r_bg_' || g::text, 1, 'bg', 100, 5 FROM generate_series(1, 500) AS g",
      [],
    )
    let _ = pg.execute(
      "INSERT INTO \"s2e_child_fk\" (\"id\", \"_version\", \"root_id\", \"score\") SELECT 'c_bg_' || g::text, 1, 'r_bg_' || ((g % 500) + 1)::text, (g % 100)::bigint FROM generate_series(1, 5000) AS g",
      [],
    )
    let _ = pg.execute("ANALYZE \"s2e_root_fk\"", [])
    let _ = pg.execute("ANALYZE \"s2e_child_fk\"", [])

    let spy = S2eSqlSpyDriver::new(pg)
    let eng_spy = @engine.Engine::new(spy, plan, max_retries=8)
    let _ = eng_spy.dispatch(
      "born_root",
      input=@engine.DispatchInput::new(
        params=Map([
          ("rid", @driver.SqlValue::Text("r_new_fk_1")),
          ("label", @driver.SqlValue::Text("fresh")),
        ]),
        now_ms=1000L,
      ),
    )

    let mut saw_child_select = false
    for entry in spy.entries {
      let sql = entry.0
      if sql.contains("FROM \"s2e_child_fk\"") &&
        sql.contains("FOR NO KEY UPDATE") {
        saw_child_select = true
        assert_true(
          sql.contains("WHERE"),
          msg="born_root MUST NEVER issue unscoped full-table lock on s2e_child_fk: \{sql}",
        )
        s2e_assert_explain_zero_seq_scan(
          pg,
          sql,
          entry.1,
          "m01_s2_req06_fk_child",
        )
      }
    }
    assert_true(
      saw_child_select,
      msg="expected Mode D load_s0_snapshot_in_tx SELECT on s2e_child_fk",
    )

    // Verify new root initialized cleanly (max_score = NULL, high_cnt = 0)
    let r_rows = pg.query(
      "SELECT \"max_score\", \"high_cnt\" FROM \"s2e_root_fk\" WHERE \"id\" = 'r_new_fk_1'",
      [],
    )
    assert_eq(r_rows.length(), 1)
    assert_eq(r_rows[0].get_at(0), Some(@driver.SqlValue::Null))
    assert_eq(r_rows[0].get_at(1), Some(@driver.SqlValue::Int(0L)))

    // 16 rounds of concurrent `born_root` vs `add_child` on an unrelated root -> 0 deadlocks, exact state
    let dl_before = s2e_pg_deadlocks(pg)
    for round = 0; round < 16; round = round + 1 {
      let rid_new = "r_conc_fk_\{round}"
      let cid_other = "c_conc_fk_\{round}"
      let score_val = 200L + round.to_int64()
      @async.with_task_group(fn(group) {
        group.spawn_bg(async fn() {
          let _ = eng.dispatch(
            "born_root",
            input=@engine.DispatchInput::new(
              params=Map([
                ("rid", @driver.SqlValue::Text(rid_new)),
                ("label", @driver.SqlValue::Text("c")),
              ]),
              now_ms=2000L + round.to_int64(),
            ),
          )
        })
        group.spawn_bg(async fn() {
          let _ = eng.dispatch(
            "add_child",
            input=@engine.DispatchInput::new(
              params=Map([
                ("cid", @driver.SqlValue::Text(cid_other)),
                ("root_id", @driver.SqlValue::Text("r_bg_1")),
                ("score", @driver.SqlValue::Int(score_val)),
              ]),
              now_ms=2000L + round.to_int64(),
            ),
          )
        })
      })
    }
    let dl_after = s2e_pg_deadlocks(pg)
    assert_eq(dl_after - dl_before, 0L)
    let r_bg1 = pg.query(
      "SELECT \"max_score\" FROM \"s2e_root_fk\" WHERE \"id\" = 'r_bg_1'",
      [],
    )
    assert_eq(r_bg1[0].get_at(0), Some(@driver.SqlValue::Int(215L)))
  })
}

///|
async test "m01_s2_engine_req06_nofk_and_mixed: ReadCommitted+Shared root-anchor MatchBorn & mixed MatchByColEq+MatchBorn (no physical FK) backfill orphans with 5k EXPLAIN 0 Seq Scan" {
  @driver.with_isolated_pg_db("s2_mb_nofk", max_connections=8, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let (auth_r, ent_r, (r_label, r_note, r_max)) = @ontology.define_entity(
      S2eRootNf::Witness,
      "s2e_root_nf",
      fn(m) {
        (
          m.fact_string("label"),
          m.registered_string("note", nullable=true),
          m.derived_int("max_score", nullable=true),
        )
      },
    )
    let (auth_c, _ent_c, (c_rid, c_score)) = @ontology.define_entity(
      S2eChildNf::Witness,
      "s2e_child_nf",
      fn(m) { (m.fact_ref(ent_r, "root_id"), m.registered_int("score")) },
    )
    let d_max = auth_r.define_derived(
      r_max,
      @ontology.DerivedDef::Extremum(
        source_entity="s2e_child_nf",
        group_by_fks=ReadOnlyArray::from_array([
          { child_fk_col: "root_id", parent_ref_col: "id", },
        ]),
        kind=@ontology.ExtremumKind::Latest,
        order_col="score",
        value_col="score",
        filter=None,
      ),
    )
    let b_root = auth_r.export_birth(
      "b_s2e_root_nf",
      body=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.Expr::Param("label"),
          @ontology.Expr::LitString("__FORBID__"),
        ),
        then_branch=@ontology.TransitionStmt::Refuse(
          code="FORBID_LABEL",
          branch_ordinal=0,
        ),
        else_branch=@ontology.patch_stmt([
          @ontology.birth_set(auth_r, r_label, @ontology.Expr::Param("label")),
        ]),
      ),
    )
    let tr_root = auth_r.export_transition(
      "tr_s2e_root_nf",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_r, r_note, @ontology.Expr::Param("label")),
      ]),
    )
    let b_child = auth_c.export_birth(
      "b_s2e_child_nf",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_c, c_rid, @ontology.Expr::Param("root_id")),
        @ontology.birth_set(auth_c, c_score, @ontology.Expr::Param("score")),
      ]),
    )
    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_s2e_mb_nofk",
        entities=[
          auth_r.build_spec(derived=[d_max]),
          // Intentionally NO physical FK from `s2e_child_nf` to `s2e_root_nf`!
          auth_c.build_spec(),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "born_nf_root",
            params=[
              s2e_param("rid", @ontology.ColumnValueType::Text),
              s2e_param("label", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "abrn",
                b_root,
                id_expr=@ontology.Expr::Param("rid"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "upd_and_born_nf_root",
            params=[
              s2e_param("exist_id", @ontology.ColumnValueType::Text),
              s2e_param("new_id", @ontology.ColumnValueType::Text),
              s2e_param("label", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_action(
                "a_upd",
                tr_root,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("exist_id"),
                  extra_filter=None,
                ),
              ),
              @ontology.bind_birth_action(
                "a_born",
                b_root,
                id_expr=@ontology.Expr::Param("new_id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "add_nf_child",
            params=[
              s2e_param("cid", @ontology.ColumnValueType::Text),
              s2e_param("root_id", @ontology.ColumnValueType::Text),
              s2e_param("score", @ontology.ColumnValueType::Int64),
            ],
            actions=[
              @ontology.bind_birth_action(
                "abcn",
                b_child,
                id_expr=@ontology.Expr::Param("cid"),
              ),
            ],
          ),
        ],
      ),
    ])

    let ip_born = plan.interaction("born_nf_root").unwrap()
    let ip_mix = plan.interaction("upd_and_born_nf_root").unwrap()
    assert_eq(ip_born.isolation, @plan.IsolationLevel::ReadCommitted)
    assert_true(ip_born.group_gate_mode is @plan.GroupGateMode::Shared(..))
    assert_eq(ip_mix.isolation, @plan.IsolationLevel::ReadCommitted)
    assert_true(ip_mix.group_gate_mode is @plan.GroupGateMode::Shared(..))

    let _ = @engine.Engine::open(pg, plan, max_retries=8)
    // Drop the physical FK constraint in PG so pre-existing orphan children can exist while
    // exercising the `ReadCommitted + Shared` Mode D `MatchBorn` & mixed `MatchByColEq+MatchBorn` paths.
    let _ = pg.execute(
      "ALTER TABLE \"s2e_child_nf\" DROP CONSTRAINT \"fk_s2e_child_nf_root_id\"",
      [],
    )
    // Bulk seed 500 background roots + 5,000 child rows
    let _ = pg.execute(
      "INSERT INTO \"s2e_root_nf\" (\"id\", \"_version\", \"label\", \"max_score\") SELECT 'r_bg_' || g::text, 1, 'bg', 100 FROM generate_series(1, 500) AS g",
      [],
    )
    let _ = pg.execute(
      "INSERT INTO \"s2e_child_nf\" (\"id\", \"_version\", \"root_id\", \"score\") SELECT 'c_bg_' || g::text, 1, 'r_bg_' || ((g % 500) + 1)::text, (g % 100)::bigint FROM generate_series(1, 5000) AS g",
      [],
    )
    // Pre-insert orphan children (no parent row yet!) for BOTH `r_orphan_1` and `r_orphan_mix`
    let _ = pg.execute(
      "INSERT INTO \"s2e_child_nf\" (\"id\", \"_version\", \"root_id\", \"score\") VALUES ('c_orph_1a', 1, 'r_orphan_1', 42), ('c_orph_1b', 1, 'r_orphan_1', 99), ('c_orph_mix', 1, 'r_orphan_mix', 77)",
      [],
    )
    let _ = pg.execute(
      "INSERT INTO \"s2e_root_nf\" (\"id\", \"_version\", \"label\", \"max_score\") VALUES ('r_exist', 1, 'orig', 15)",
      [],
    )
    let _ = pg.execute(
      "INSERT INTO \"s2e_child_nf\" (\"id\", \"_version\", \"root_id\", \"score\") VALUES ('c_exist', 1, 'r_exist', 15)",
      [],
    )
    let _ = pg.execute("ANALYZE \"s2e_root_nf\"", [])
    let _ = pg.execute("ANALYZE \"s2e_child_nf\"", [])

    // Case 1: Pure `MatchBorn` with pre-existing orphans -> must load orphans accurately AND 0 Seq Scan
    let spy = S2eSqlSpyDriver::new(pg)
    let eng_spy = @engine.Engine::new(spy, plan, max_retries=8)
    let _ = eng_spy.dispatch(
      "born_nf_root",
      input=@engine.DispatchInput::new(
        params=Map([
          ("rid", @driver.SqlValue::Text("r_orphan_1")),
          ("label", @driver.SqlValue::Text("born1")),
        ]),
        now_ms=1000L,
      ),
    )
    let r1 = pg.query(
      "SELECT \"max_score\" FROM \"s2e_root_nf\" WHERE \"id\" = 'r_orphan_1'",
      [],
    )
    assert_eq(
      r1[0].get_at(0),
      Some(@driver.SqlValue::Int(99L)),
      msg="pure MatchBorn without physical FK MUST backfill pre-existing orphan max_score=99",
    )
    let mut saw_child_born = false
    for entry in spy.entries {
      let sql = entry.0
      if sql.contains("FROM \"s2e_child_nf\"") &&
        sql.contains("FOR NO KEY UPDATE") {
        saw_child_born = true
        assert_true(
          sql.contains("WHERE"),
          msg="pure MatchBorn MUST NOT full-table lock s2e_child_nf: \{sql}",
        )
        s2e_assert_explain_zero_seq_scan(
          pg,
          sql,
          entry.1,
          "m01_s2_req06_nofk_pure_born",
        )
      }
    }
    assert_true(saw_child_born)

    // Case 2: Mixed `MatchByColEq + MatchBorn` -> MUST include `r_orphan_mix` in scope_anchor_pks
    // so `r_orphan_mix.max_score` backfills to 77 (not NULL!) AND 0 Seq Scan!
    spy.reset()
    let _ = eng_spy.dispatch(
      "upd_and_born_nf_root",
      input=@engine.DispatchInput::new(
        params=Map([
          ("exist_id", @driver.SqlValue::Text("r_exist")),
          ("new_id", @driver.SqlValue::Text("r_orphan_mix")),
          ("label", @driver.SqlValue::Text("mixed")),
        ]),
        now_ms=1100L,
      ),
    )
    let r_mix = pg.query(
      "SELECT \"max_score\" FROM \"s2e_root_nf\" WHERE \"id\" = 'r_orphan_mix'",
      [],
    )
    assert_eq(
      r_mix[0].get_at(0),
      Some(@driver.SqlValue::Int(77L)),
      msg="mixed MatchByColEq+MatchBorn MUST backfill r_orphan_mix max_score=77 (not NULL)",
    )
    let mut saw_child_mix = false
    for entry in spy.entries {
      let sql = entry.0
      if sql.contains("FROM \"s2e_child_nf\"") &&
        sql.contains("FOR NO KEY UPDATE") {
        saw_child_mix = true
        assert_true(
          sql.contains("WHERE"),
          msg="mixed MatchByColEq+MatchBorn MUST NOT full-table lock s2e_child_nf: \{sql}",
        )
        s2e_assert_explain_zero_seq_scan(
          pg,
          sql,
          entry.1,
          "m01_s2_req06_nofk_mixed",
        )
      }
    }
    assert_true(saw_child_mix)
  })
}

///|
priv struct S2eTimerFlipTx {
  inner : &@driver.TransactionConn
}

///|
impl @driver.TransactionConn for S2eTimerFlipTx with fn tx_id(self) {
  self.inner.tx_id()
}

///|
impl @driver.TransactionConn for S2eTimerFlipTx with fn isolation(self) {
  self.inner.isolation()
}

///|
impl @driver.TransactionConn for S2eTimerFlipTx with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.TransactionConn for S2eTimerFlipTx with fn query(self, sql, params) {
  self.inner.query(sql, params)
}

///|
impl @driver.TransactionConn for S2eTimerFlipTx with fn execute(
  self,
  sql,
  params,
) {
  self.inner.execute(sql, params)
}

///|
impl @driver.TransactionConn for S2eTimerFlipTx with fn savepoint(self, name) {
  self.inner.savepoint(name)
}

///|
impl @driver.TransactionConn for S2eTimerFlipTx with fn release_savepoint(
  self,
  name,
) {
  self.inner.release_savepoint(name)
}

///|
impl @driver.TransactionConn for S2eTimerFlipTx with fn rollback_to_savepoint(
  self,
  name,
) {
  self.inner.rollback_to_savepoint(name)
}

///|
impl @driver.TransactionConn for S2eTimerFlipTx with fn last_constraint_name(
  self,
) {
  self.inner.last_constraint_name()
}

///|
priv struct S2eTimerFlipDriver {
  inner : &@driver.DatabaseDriver
  flips_remaining : Ref[Int32]
  flip_count : Ref[Int32]
  target_host_id : String
}

///|
impl @driver.DatabaseDriver for S2eTimerFlipDriver with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.DatabaseDriver for S2eTimerFlipDriver with fn capabilities(self) {
  self.inner.capabilities()
}

///|
impl @driver.DatabaseDriver for S2eTimerFlipDriver with fn query(
  self,
  sql,
  params,
) {
  self.inner.query(sql, params)
}

///|
impl @driver.DatabaseDriver for S2eTimerFlipDriver with fn execute(
  self,
  sql,
  params,
) {
  self.inner.execute(sql, params)
}

///|
impl @driver.DatabaseDriver for S2eTimerFlipDriver with fn begin_transaction(
  self,
  iso,
) {
  // Flip `root_key` BEFORE the `SERIALIZABLE` snapshot is taken so `fire_due_timer` sees
  // `live_root_val != expected_root_col_val` cleanly (triggering `need_root_retry` at
  // `outbox_timer.mbt:2655`, NOT a `40001` serialization error!).
  if self.flips_remaining.val > 0 {
    self.flips_remaining.val = self.flips_remaining.val - 1
    self.flip_count.val = self.flip_count.val + 1
    let next_root = "rk_\{self.flip_count.val}"
    let _ = self.inner.execute(
      "UPDATE \"s2e_tm_host\" SET \"root_key\" = $1::text WHERE \"id\" = $2::text",
      [
        @driver.SqlValue::Text(next_root),
        @driver.SqlValue::Text(self.target_host_id),
      ],
    )
  }
  let tx = self.inner.begin_transaction(iso)
  let wrapped : S2eTimerFlipTx = { inner: tx, }
  wrapped
}

///|
impl @driver.DatabaseDriver for S2eTimerFlipDriver with fn commit(self, tx) {
  self.inner.commit(tx)
}

///|
impl @driver.DatabaseDriver for S2eTimerFlipDriver with fn rollback(self, tx) {
  self.inner.rollback(tx)
}

///|
impl @driver.DatabaseDriver for S2eTimerFlipDriver with fn close(self) {
  self.inner.close()
}

///|
async test "m01_s2_engine_req07: fire_due_timer need_root_retry sleeps retry backoff instead of hot-spinning" {
  @driver.with_isolated_pg_db("s2_tm_backoff", max_connections=4, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let (auth_h, ent_h, (h_st, h_due, h_rk)) = @ontology.define_entity(
      S2eTmHost::Witness,
      "s2e_tm_host",
      fn(m) {
        (
          m.state_col("state", states=["armed", "fired"], initial_states=[
            "armed",
          ]),
          m.registered_timestamp("due_ms", nullable=true),
          m.registered_string("root_key"),
        )
      },
    )
    let b_h = auth_h.export_birth(
      "b_tm_h",
      body=@ontology.patch_stmt([
        @ontology.birth_state(auth_h, h_st, "armed"),
        @ontology.birth_set(auth_h, h_due, @ontology.Expr::Param("due_ms")),
        @ontology.birth_set(auth_h, h_rk, @ontology.Expr::Param("root_key")),
      ]),
    )
    let tr_fire = auth_h.export_transition(
      "tr_tm_fire",
      from_states=Some(["armed"]),
      body=@ontology.patch_stmt([@ontology.patch_state(auth_h, h_st, "fired")]),
    )
    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_s2e_tm_backoff",
        entities=[auth_h.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new(
            "create_tm_host",
            params=[
              s2e_param("id", @ontology.ColumnValueType::Text),
              s2e_param("due_ms", @ontology.ColumnValueType::TimestampMs),
              s2e_param("root_key", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "ab_h",
                b_h,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
        ],
        timers=[
          @ontology.TimerDecl::on_transition(
            name="tm_s2e_fire",
            host=ent_h,
            due_at_col="due_ms",
            transition=tr_fire,
            active_states=["armed"],
            causal_root_col=Some("root_key"),
          ),
        ],
      ),
    ])

    let eng_setup = @engine.Engine::open(pg, plan, max_retries=8)
    let _ = eng_setup.dispatch(
      "create_tm_host",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("h1")),
          ("due_ms", @driver.SqlValue::Int(100L)),
          ("root_key", @driver.SqlValue::Text("rk_0")),
        ]),
        now_ms=50L,
      ),
    )

    // Baseline: 6 consecutive `need_root_retry` rollbacks with backoff disabled (`base=0, max=0`).
    let flips_zero_rem : Ref[Int32] = { val: 6, }
    let flip_zero_cnt : Ref[Int32] = { val: 0, }
    let flip_zero_drv : S2eTimerFlipDriver = {
      inner: pg,
      flips_remaining: flips_zero_rem,
      flip_count: flip_zero_cnt,
      target_host_id: "h1",
    }
    let eng_zero = @engine.Engine::new(
      flip_zero_drv,
      plan,
      max_retries=12,
      retry_base_delay_ms=0,
      retry_max_delay_ms=0,
    )
    let t_zero_0 = @async.now()
    let out_zero = eng_zero.fire_due_timer(
      timer_name="tm_s2e_fire",
      host_id="h1",
      expected_gen=1L,
      now_ms=200L,
    )
    let elapsed_zero_ms = @async.now() - t_zero_0
    assert_true(out_zero is @engine.TimerFireOutcome::Fired(_))
    assert_eq(flip_zero_cnt.val, 6)

    // Rearm timer host `h2` and force 6 consecutive `need_root_retry` rollbacks with
    // `retry_base_delay_ms=250, retry_max_delay_ms=250` (6 full-jitter `U[0,250]` sleeps ->
    // mean 750ms; without `sleep_retry_backoff`, elapsed equals `elapsed_zero_ms` ~10-40ms).
    let _ = eng_setup.dispatch(
      "create_tm_host",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("h2")),
          ("due_ms", @driver.SqlValue::Int(100L)),
          ("root_key", @driver.SqlValue::Text("rk_0")),
        ]),
        now_ms=50L,
      ),
    )
    let flips_rem : Ref[Int32] = { val: 6, }
    let flip_cnt : Ref[Int32] = { val: 0, }
    let flip_drv : S2eTimerFlipDriver = {
      inner: pg,
      flips_remaining: flips_rem,
      flip_count: flip_cnt,
      target_host_id: "h2",
    }
    let eng_backoff = @engine.Engine::new(
      flip_drv,
      plan,
      max_retries=12,
      retry_base_delay_ms=250,
      retry_max_delay_ms=250,
    )
    let t0 = @async.now()
    let outcome = eng_backoff.fire_due_timer(
      timer_name="tm_s2e_fire",
      host_id="h2",
      expected_gen=1L,
      now_ms=200L,
    )
    let elapsed_ms = @async.now() - t0
    assert_true(outcome is @engine.TimerFireOutcome::Fired(_))
    assert_eq(flip_cnt.val, 6)
    assert_true(
      elapsed_ms >= elapsed_zero_ms + 200L && elapsed_ms >= 250L,
      msg="expected fire_due_timer need_root_retry (6 retries @ base=250ms) to sleep backoff >= max(250, zero+200)ms, got \{elapsed_ms}ms (zero-backoff=\{elapsed_zero_ms}ms)",
    )
  })
}
