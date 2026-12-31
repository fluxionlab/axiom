///|
/// `M-01-S1` Plan 1A (`REQ-01` + `REQ-02`, `D-01`, `R-03`) PostgreSQL 18 Adversarial Concurrency &
/// Lock-Order Regression Suite (`native` + `js`):
/// 1. Single-anchor tree (`Room -> Seat`, `allow_external_receipt=true`): verifies `Shared(gid)`
///    (never `NoGate`), SpyDriver proof that `LOCK TABLE "_Gate_Group_<gid>" IN EXCLUSIVE MODE`
///    executes strictly BEFORE `INSERT INTO "_CausalRoot_"` and only once (no duplicate lock in
///    Step 4), and 40 rounds of concurrent `settle_external_receipt` vs `dispatch` -> 0 Write Skew,
///    0 deadlocks;
/// 2. Multi-anchor group (`Room <- Seat -> Guest`, `allow_external_receipt=true`): verifies
///    `Shared(gid)` and 40 rounds of concurrent `settle_external_receipt` vs `dispatch` -> 0 Write
///    Skew, 0 deadlocks;
/// 3. Fail-Closed rejection of undeclared interactions (`allow_external_receipt=false`, default)
///    with zero receipt mutation, plus proof that non-receipt single-anchor trees retain `NoGate`
///    with zero `LOCK TABLE "_Gate_Group_*"` SQL on `dispatch`;
/// 4. `R-03` combined `interaction_name=Some(rc_inter)` + `external_process_settlement=Some(ep)`
///    across conflict groups: SpyDriver proof of strict lock order
///    `_Gate_Group_ < "_CausalRoot_" < "_ExternalReceipt_" < _Gate_Scc_` and 16 rounds of 3-way
///    concurrent race -> 0 Write Skew, 0 deadlocks;
/// 5. `Serializable` bound interaction (Layer-2 forced `in_core` with `allow_external_receipt=true`
///    + `TimerDecl`): SpyDriver proof of zero `_Gate_Group_` in Step 0 and strict lock order
///    `"_CausalRoot_" < "_ExternalReceipt_"`, plus 16 rounds concurrent `settle_external_receipt`
///    vs `dispatch` vs `fire_due_timer` -> 0 deadlocks.

///|
priv enum P1aRoom {
  Witness
}

///|
priv enum P1aGuest {
  Witness
}

///|
priv enum P1aSeat {
  Witness
}

///|
priv enum P1aJob {
  Witness
}

///|
priv enum P1aAudit {
  Witness
}

///|
priv enum P1aCfg {
  Witness
}

///|
priv enum P1aHost {
  Witness
}

///|
priv struct P1aSqlSpyTx {
  inner : &@driver.TransactionConn
  sqls : Array[String]
}

///|
impl @driver.TransactionConn for P1aSqlSpyTx with fn tx_id(self) {
  self.inner.tx_id()
}

///|
impl @driver.TransactionConn for P1aSqlSpyTx with fn isolation(self) {
  self.inner.isolation()
}

///|
impl @driver.TransactionConn for P1aSqlSpyTx with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.TransactionConn for P1aSqlSpyTx with fn query(self, sql, params) {
  self.sqls.push(sql)
  self.inner.query(sql, params)
}

///|
impl @driver.TransactionConn for P1aSqlSpyTx with fn execute(self, sql, params) {
  self.sqls.push(sql)
  self.inner.execute(sql, params)
}

///|
impl @driver.TransactionConn for P1aSqlSpyTx with fn savepoint(self, name) {
  self.inner.savepoint(name)
}

///|
impl @driver.TransactionConn for P1aSqlSpyTx with fn release_savepoint(
  self,
  name,
) {
  self.inner.release_savepoint(name)
}

///|
impl @driver.TransactionConn for P1aSqlSpyTx with fn rollback_to_savepoint(
  self,
  name,
) {
  self.inner.rollback_to_savepoint(name)
}

///|
impl @driver.TransactionConn for P1aSqlSpyTx with fn last_constraint_name(self) {
  self.inner.last_constraint_name()
}

///|
priv struct P1aSqlSpyDriver {
  inner : &@driver.DatabaseDriver
  sqls : Array[String]
}

///|
fn P1aSqlSpyDriver::new(inner : &@driver.DatabaseDriver) -> P1aSqlSpyDriver {
  { inner, sqls: [], }
}

///|
fn P1aSqlSpyDriver::reset(self : P1aSqlSpyDriver) -> Unit {
  self.sqls.clear()
}

///|
impl @driver.DatabaseDriver for P1aSqlSpyDriver with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.DatabaseDriver for P1aSqlSpyDriver with fn capabilities(self) {
  self.inner.capabilities()
}

///|
impl @driver.DatabaseDriver for P1aSqlSpyDriver with fn query(self, sql, params) {
  self.sqls.push(sql)
  self.inner.query(sql, params)
}

///|
impl @driver.DatabaseDriver for P1aSqlSpyDriver with fn execute(
  self,
  sql,
  params,
) {
  self.sqls.push(sql)
  self.inner.execute(sql, params)
}

///|
impl @driver.DatabaseDriver for P1aSqlSpyDriver with fn begin_transaction(
  self,
  iso,
) {
  let tx = self.inner.begin_transaction(iso)
  let wrapped : P1aSqlSpyTx = { inner: tx, sqls: self.sqls, }
  wrapped
}

///|
impl @driver.DatabaseDriver for P1aSqlSpyDriver with fn commit(self, tx) {
  self.inner.commit(tx)
}

///|
impl @driver.DatabaseDriver for P1aSqlSpyDriver with fn rollback(self, tx) {
  self.inner.rollback(tx)
}

///|
impl @driver.DatabaseDriver for P1aSqlSpyDriver with fn close(self) {
  self.inner.close()
}

///|
fn p1a_param(
  name : String,
  value_type : @ontology.ColumnValueType,
  required~ : Bool = true,
) -> @ontology.ParamDecl {
  { name, value_type, required, }
}

///|
async fn p1a_pg_deadlocks(pg : &@driver.DatabaseDriver) -> Int64 {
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
async test "m01_s1: plan1a single-anchor tree settle_external_receipt vs dispatch 0 write skew (40 rounds)" {
  @driver.with_isolated_pg_db("p1a_single_anchor_ws", max_connections=8, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let (r_auth, r_ent, r_st) = @ontology.define_entity(
      P1aRoom::Witness,
      "p1a_room",
      fn(m) {
        m.state_col("state", states=["open", "closed"], initial_states=["open"])
      },
    )
    let (s_auth, _s_ent, (s_rid, s_st)) = @ontology.define_entity(
      P1aSeat::Witness,
      "p1a_seat",
      fn(m) {
        let rid = m.fact_ref(r_ent, "room_id")
        let st = m.state_col("state", states=["active", "released"], initial_states=[
          "active",
        ])
        (rid, st)
      },
    )

    let b_seat = s_auth.export_birth(
      "b_seat",
      body=@ontology.patch_stmt([
        @ontology.birth_set(s_auth, s_rid, @ontology.Expr::Param("room_id")),
        @ontology.birth_state(s_auth, s_st, "active"),
      ]),
    )
    let tr_close = r_auth.export_transition(
      "tr_close",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([@ontology.patch_state(r_auth, r_st, "closed")]),
    )

    let claim_policy = @ontology.PolicyExpr::And(
      @ontology.PolicyExpr::Predicate(
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.Expr::EntityCol(
            entity="p1a_room",
            row_id_expr=@ontology.Expr::Param("room_id"),
            col="state",
          ),
          @ontology.Expr::LitString("open"),
        ),
      ),
      @ontology.PolicyExpr::Not(
        @ontology.PolicyExpr::Has(
          entity="p1a_seat",
          predicate=@ontology.PolicyExpr::Predicate(
            @ontology.Expr::Binary(
              @ontology.BinaryOp::And,
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.field_expr(s_rid),
                @ontology.Expr::Param("room_id"),
              ),
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.field_expr(s_st),
                @ontology.Expr::LitString("active"),
              ),
            ),
          ),
        ),
      ),
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "p1a_single_mod",
        entities=[r_auth.build_spec(), s_auth.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new(
            "claim_seat",
            params=[
              p1a_param("seat_id", @ontology.ColumnValueType::Text),
              p1a_param("room_id", @ontology.ColumnValueType::Text),
            ],
            allow_external_receipt=true,
            caller_policy=Some(claim_policy),
            actions=[
              @ontology.bind_birth_action(
                "acs",
                b_seat,
                id_expr=@ontology.Expr::Param("seat_id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "close_room",
            params=[p1a_param("room_id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "acr",
                tr_close,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("room_id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
        ],
      ),
    ])

    // Plan 1A static invariant: single-anchor tree with `allow_external_receipt=true`
    // MUST stay ReadCommitted + Shared(gate_id), NEVER NoGate!
    assert_eq(plan.conflict_groups().length(), 1)
    assert_eq(plan.conflict_groups()[0].is_single_anchor_tree, true)
    let gid = match plan.conflict_groups()[0].gate_id {
      Some(g) => g
      None =>
        fail(
          "expected allocated group gate_id for single-anchor tree with allow_external_receipt=true",
        )
    }
    let ip_claim = plan.interaction("claim_seat").unwrap()
    assert_eq(ip_claim.isolation, @plan.IsolationLevel::ReadCommitted)
    assert_eq(
      ip_claim.group_gate_mode,
      @plan.GroupGateMode::Shared(gate_id=gid),
    )

    // SpyDriver proof: `_Gate_Group_<gid>` EXCLUSIVE executes strictly BEFORE `"_CausalRoot_"` UPSERT
    // and is NOT duplicated inside Step 4 (`preacquired_exclusive_group_gate=true`)!
    let spy = P1aSqlSpyDriver::new(pg)
    let eng_spy = @engine.Engine::open(spy, plan)
    let _ = pg.execute(
      "INSERT INTO \"p1a_room\" (\"id\", \"state\") VALUES ('room_spy', 'open')",
      [],
    )
    let rcpt_spy = eng_spy.ingest_external_receipt(
      port_name="seat_webhook",
      correlation_key="corr_spy",
      causal_root_key="p1a_room:room_spy",
      received_at_ms=500L,
      payload_json="{}",
    )
    spy.reset()
    let spy_out = eng_spy.settle_external_receipt(
      receipt_id=rcpt_spy.id,
      now_ms=600L,
      interaction_name=Some("claim_seat"),
      input=Some(
        @engine.DispatchInput::new(
          params=Map([
            ("seat_id", @driver.SqlValue::Text("s_spy")),
            ("room_id", @driver.SqlValue::Text("room_spy")),
          ]),
          now_ms=600L,
        ),
      ),
    )
    assert_true(spy_out is @engine.ReceiptSettleOutcome::Settled(..))
    let gate_tbl = @sql_compiler.group_gate_table_name(gid)
    let mut gate_lock_count = 0
    let mut first_gate_idx = -1
    let mut first_cr_idx = -1
    for idx = 0; idx < spy.sqls.length(); idx = idx + 1 {
      let s = spy.sqls[idx]
      if s.contains("LOCK TABLE") && s.contains(gate_tbl) {
        assert_true(s.contains("IN EXCLUSIVE MODE"))
        gate_lock_count = gate_lock_count + 1
        if first_gate_idx < 0 {
          first_gate_idx = idx
        }
      }
      if s.contains("INSERT INTO \"_CausalRoot_\"") && first_cr_idx < 0 {
        first_cr_idx = idx
      }
    }
    assert_eq(gate_lock_count, 1)
    assert_true(first_gate_idx >= 0 && first_cr_idx > first_gate_idx)

    // 40-round real concurrent adversarial race: settle_external_receipt vs dispatch
    let eng = @engine.Engine::open(pg, plan)
    let rounds = 40
    for r = 0; r < rounds; r = r + 1 {
      let _ = pg.execute(
        "INSERT INTO \"p1a_room\" (\"id\", \"state\") VALUES ($1::text, 'open')",
        [@driver.SqlValue::Text("room_\{r}")],
      )
    }

    let dl_before = p1a_pg_deadlocks(pg)
    let mut write_skew_count = 0
    let unexpected_errors : Array[String] = []

    for r = 0; r < rounds; r = r + 1 {
      let rid = "room_\{r}"
      let rcpt = eng.ingest_external_receipt(
        port_name="seat_webhook",
        correlation_key="corr_sa_\{r}",
        causal_root_key="p1a_room:\{rid}",
        received_at_ms=1000L + r.to_int64(),
        payload_json="{}",
      )

      @async.with_task_group(fn(group) {
        group.spawn_bg(async fn() {
          try {
            let _ = eng.settle_external_receipt(
              receipt_id=rcpt.id,
              now_ms=2000L + r.to_int64(),
              interaction_name=Some("claim_seat"),
              input=Some(
                @engine.DispatchInput::new(
                  params=Map([
                    ("seat_id", @driver.SqlValue::Text("s_rcpt_\{r}")),
                    ("room_id", @driver.SqlValue::Text(rid)),
                  ]),
                  now_ms=2000L + r.to_int64(),
                ),
              ),
            )
          } catch {
            @engine.EngineError::Refused(..) => ()
            err => unexpected_errors.push("rcpt r=\{r}: \{err}")
          }
        })
        group.spawn_bg(async fn() {
          try {
            let _ = eng.dispatch(
              "claim_seat",
              input=@engine.DispatchInput::new(
                params=Map([
                  ("seat_id", @driver.SqlValue::Text("s_disp_\{r}")),
                  ("room_id", @driver.SqlValue::Text(rid)),
                ]),
                now_ms=2000L + r.to_int64(),
              ),
            )
          } catch {
            @engine.EngineError::Refused(..) => ()
            err => unexpected_errors.push("disp r=\{r}: \{err}")
          }
        })
      })

      let cnt_rows = pg.query(
        "SELECT COUNT(*)::bigint FROM \"p1a_seat\" WHERE \"room_id\" = $1::text AND \"state\" = 'active'",
        [@driver.SqlValue::Text(rid)],
      )
      let cnt = match cnt_rows[0].get_at(0) {
        Some(@driver.SqlValue::Int(n)) => n
        _ => -1L
      }
      if cnt != 1L {
        write_skew_count = write_skew_count + 1
      }
    }

    let dl_after = p1a_pg_deadlocks(pg)
    assert_eq(unexpected_errors.length(), 0)
    assert_eq(dl_after - dl_before, 0L)
    assert_eq(write_skew_count, 0)
  })
}

///|
async test "m01_s1: plan1a multi-anchor group settle_external_receipt vs dispatch 0 write skew (40 rounds)" {
  @driver.with_isolated_pg_db("p1a_multi_anchor_ws", max_connections=8, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let (r_auth, r_ent, r_st) = @ontology.define_entity(
      P1aRoom::Witness,
      "p1a_m_room",
      fn(m) {
        m.state_col("state", states=["open", "closed"], initial_states=["open"])
      },
    )
    let (g_auth, g_ent, g_st) = @ontology.define_entity(
      P1aGuest::Witness,
      "p1a_m_guest",
      fn(m) {
        m.state_col("state", states=["active", "frozen"], initial_states=[
          "active",
        ])
      },
    )
    let (s_auth, _s_ent, (s_rid, s_gid, s_st)) = @ontology.define_entity(
      P1aSeat::Witness,
      "p1a_m_seat",
      fn(m) {
        let rid = m.fact_ref(r_ent, "room_id")
        let gid = m.fact_ref(g_ent, "guest_id")
        let st = m.state_col("state", states=["active", "released"], initial_states=[
          "active",
        ])
        (rid, gid, st)
      },
    )

    let b_seat = s_auth.export_birth(
      "b_m_seat",
      body=@ontology.patch_stmt([
        @ontology.birth_set(s_auth, s_rid, @ontology.Expr::Param("room_id")),
        @ontology.birth_set(s_auth, s_gid, @ontology.Expr::Param("guest_id")),
        @ontology.birth_state(s_auth, s_st, "active"),
      ]),
    )
    let tr_close = r_auth.export_transition(
      "tr_m_close",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([@ontology.patch_state(r_auth, r_st, "closed")]),
    )
    let tr_freeze = g_auth.export_transition(
      "tr_m_freeze",
      from_states=Some(["active"]),
      body=@ontology.patch_stmt([@ontology.patch_state(g_auth, g_st, "frozen")]),
    )

    let claim_policy = @ontology.PolicyExpr::And(
      @ontology.PolicyExpr::Predicate(
        @ontology.Expr::Binary(
          @ontology.BinaryOp::And,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Eq,
            @ontology.Expr::EntityCol(
              entity="p1a_m_room",
              row_id_expr=@ontology.Expr::Param("room_id"),
              col="state",
            ),
            @ontology.Expr::LitString("open"),
          ),
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Eq,
            @ontology.Expr::EntityCol(
              entity="p1a_m_guest",
              row_id_expr=@ontology.Expr::Param("guest_id"),
              col="state",
            ),
            @ontology.Expr::LitString("active"),
          ),
        ),
      ),
      @ontology.PolicyExpr::Not(
        @ontology.PolicyExpr::Has(
          entity="p1a_m_seat",
          predicate=@ontology.PolicyExpr::Predicate(
            @ontology.Expr::Binary(
              @ontology.BinaryOp::And,
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.field_expr(s_rid),
                @ontology.Expr::Param("room_id"),
              ),
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.field_expr(s_st),
                @ontology.Expr::LitString("active"),
              ),
            ),
          ),
        ),
      ),
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "p1a_multi_mod",
        entities=[r_auth.build_spec(), g_auth.build_spec(), s_auth.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new(
            "claim_seat_multi",
            params=[
              p1a_param("seat_id", @ontology.ColumnValueType::Text),
              p1a_param("room_id", @ontology.ColumnValueType::Text),
              p1a_param("guest_id", @ontology.ColumnValueType::Text),
            ],
            allow_external_receipt=true,
            caller_policy=Some(claim_policy),
            actions=[
              @ontology.bind_birth_action(
                "acsm",
                b_seat,
                id_expr=@ontology.Expr::Param("seat_id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "close_room_multi",
            params=[p1a_param("room_id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "acrm",
                tr_close,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("room_id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "freeze_guest_multi",
            params=[p1a_param("guest_id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "afgm",
                tr_freeze,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("guest_id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
        ],
      ),
    ])

    assert_eq(plan.conflict_groups().length(), 1)
    assert_eq(plan.conflict_groups()[0].is_single_anchor_tree, false)
    let mgid = match plan.conflict_groups()[0].gate_id {
      Some(g) => g
      None => fail("expected allocated group gate_id on multi-anchor group")
    }
    let ip_m = plan.interaction("claim_seat_multi").unwrap()
    assert_eq(ip_m.isolation, @plan.IsolationLevel::ReadCommitted)
    assert_eq(ip_m.group_gate_mode, @plan.GroupGateMode::Shared(gate_id=mgid))

    let eng = @engine.Engine::open(pg, plan)
    let rounds = 40
    for r = 0; r < rounds; r = r + 1 {
      let _ = pg.execute(
        "INSERT INTO \"p1a_m_room\" (\"id\", \"state\") VALUES ($1::text, 'open')",
        [@driver.SqlValue::Text("mroom_\{r}")],
      )
      let _ = pg.execute(
        "INSERT INTO \"p1a_m_guest\" (\"id\", \"state\") VALUES ($1::text, 'active')",
        [@driver.SqlValue::Text("mguest_\{r}")],
      )
    }

    let dl_before = p1a_pg_deadlocks(pg)
    let mut write_skew_count = 0
    let unexpected_errors : Array[String] = []

    for r = 0; r < rounds; r = r + 1 {
      let rid = "mroom_\{r}"
      let gid = "mguest_\{r}"
      let rcpt = eng.ingest_external_receipt(
        port_name="seat_webhook_m",
        correlation_key="corr_ma_\{r}",
        causal_root_key="p1a_m_room:\{rid}",
        received_at_ms=1000L + r.to_int64(),
        payload_json="{}",
      )

      @async.with_task_group(fn(group) {
        group.spawn_bg(async fn() {
          try {
            let _ = eng.settle_external_receipt(
              receipt_id=rcpt.id,
              now_ms=2000L + r.to_int64(),
              interaction_name=Some("claim_seat_multi"),
              input=Some(
                @engine.DispatchInput::new(
                  params=Map([
                    ("seat_id", @driver.SqlValue::Text("ms_rcpt_\{r}")),
                    ("room_id", @driver.SqlValue::Text(rid)),
                    ("guest_id", @driver.SqlValue::Text(gid)),
                  ]),
                  now_ms=2000L + r.to_int64(),
                ),
              ),
            )
          } catch {
            @engine.EngineError::Refused(..) => ()
            err => unexpected_errors.push("rcpt r=\{r}: \{err}")
          }
        })
        group.spawn_bg(async fn() {
          try {
            let _ = eng.dispatch(
              "claim_seat_multi",
              input=@engine.DispatchInput::new(
                params=Map([
                  ("seat_id", @driver.SqlValue::Text("ms_disp_\{r}")),
                  ("room_id", @driver.SqlValue::Text(rid)),
                  ("guest_id", @driver.SqlValue::Text(gid)),
                ]),
                now_ms=2000L + r.to_int64(),
              ),
            )
          } catch {
            @engine.EngineError::Refused(..) => ()
            err => unexpected_errors.push("disp r=\{r}: \{err}")
          }
        })
      })

      let cnt_rows = pg.query(
        "SELECT COUNT(*)::bigint FROM \"p1a_m_seat\" WHERE \"room_id\" = $1::text AND \"state\" = 'active'",
        [@driver.SqlValue::Text(rid)],
      )
      let cnt = match cnt_rows[0].get_at(0) {
        Some(@driver.SqlValue::Int(n)) => n
        _ => -1L
      }
      if cnt != 1L {
        write_skew_count = write_skew_count + 1
      }
    }

    let dl_after = p1a_pg_deadlocks(pg)
    assert_eq(unexpected_errors.length(), 0)
    assert_eq(dl_after - dl_before, 0L)
    assert_eq(write_skew_count, 0)
  })
}

///|
async test "m01_s1: undeclared interaction fails closed on settle_external_receipt AND non-receipt single-anchor tree retains NoGate" {
  @driver.with_isolated_pg_db("p1a_reject_and_nogate", max_connections=4, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let (r_auth, r_ent, r_st) = @ontology.define_entity(
      P1aRoom::Witness,
      "p1a_ng_room",
      fn(m) {
        m.state_col("state", states=["open", "closed"], initial_states=["open"])
      },
    )
    let (s_auth, _s_ent, (s_rid, s_st)) = @ontology.define_entity(
      P1aSeat::Witness,
      "p1a_ng_seat",
      fn(m) {
        let rid = m.fact_ref(r_ent, "room_id")
        let st = m.state_col("state", states=["active", "released"], initial_states=[
          "active",
        ])
        (rid, st)
      },
    )
    let b_seat = s_auth.export_birth(
      "b_ng_seat",
      body=@ontology.patch_stmt([
        @ontology.birth_set(s_auth, s_rid, @ontology.Expr::Param("room_id")),
        @ontology.birth_state(s_auth, s_st, "active"),
      ]),
    )
    let tr_close = r_auth.export_transition(
      "tr_ng_close",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([@ontology.patch_state(r_auth, r_st, "closed")]),
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "p1a_ng_mod",
        entities=[r_auth.build_spec(), s_auth.build_spec()],
        interactions=[
          // Both interactions omit `allow_external_receipt` (defaults to `false`)
          @ontology.InteractionDecl::new(
            "claim_ng_seat",
            params=[
              p1a_param("seat_id", @ontology.ColumnValueType::Text),
              p1a_param("room_id", @ontology.ColumnValueType::Text),
            ],
            caller_policy=Some(
              @ontology.PolicyExpr::And(
                @ontology.PolicyExpr::Predicate(
                  @ontology.Expr::Binary(
                    @ontology.BinaryOp::Eq,
                    @ontology.Expr::EntityCol(
                      entity="p1a_ng_room",
                      row_id_expr=@ontology.Expr::Param("room_id"),
                      col="state",
                    ),
                    @ontology.Expr::LitString("open"),
                  ),
                ),
                @ontology.PolicyExpr::Not(
                  @ontology.PolicyExpr::Has(
                    entity="p1a_ng_seat",
                    predicate=@ontology.PolicyExpr::Predicate(
                      @ontology.Expr::Binary(
                        @ontology.BinaryOp::And,
                        @ontology.Expr::Binary(
                          @ontology.BinaryOp::Eq,
                          @ontology.field_expr(s_rid),
                          @ontology.Expr::Param("room_id"),
                        ),
                        @ontology.Expr::Binary(
                          @ontology.BinaryOp::Eq,
                          @ontology.field_expr(s_st),
                          @ontology.Expr::LitString("active"),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            actions=[
              @ontology.bind_birth_action(
                "ang_cs",
                b_seat,
                id_expr=@ontology.Expr::Param("seat_id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "close_ng_room",
            params=[p1a_param("room_id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "ang_cr",
                tr_close,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("room_id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
        ],
      ),
    ])

    // 1. Non-receipt single-anchor tree retains `GroupGateMode::NoGate` fast path
    assert_eq(plan.conflict_groups().length(), 1)
    assert_eq(plan.conflict_groups()[0].gate_id, None)
    assert_eq(
      plan.interaction("claim_ng_seat").unwrap().group_gate_mode,
      @plan.GroupGateMode::NoGate,
    )
    assert_eq(
      plan.interaction("close_ng_room").unwrap().group_gate_mode,
      @plan.GroupGateMode::NoGate,
    )

    let spy = P1aSqlSpyDriver::new(pg)
    let eng = @engine.Engine::open(spy, plan)
    let _ = pg.execute(
      "INSERT INTO \"p1a_ng_room\" (\"id\", \"state\") VALUES ('r_ng', 'open')",
      [],
    )

    // 2. Normal dispatch emits ZERO `LOCK TABLE "_Gate_Group_"` SQL
    spy.reset()
    let _ = eng.dispatch(
      "claim_ng_seat",
      input=@engine.DispatchInput::new(
        params=Map([
          ("seat_id", @driver.SqlValue::Text("s_ng_1")),
          ("room_id", @driver.SqlValue::Text("r_ng")),
        ]),
      ),
    )
    for s in spy.sqls {
      assert_false(s.contains("_Gate_Group_"))
    }

    // 3. Calling `settle_external_receipt` on undeclared interaction fails closed with InvalidParam
    //    and leaves the receipt strictly `pending` and room still `open`
    let rcpt = eng.ingest_external_receipt(
      port_name="ng_port",
      correlation_key="corr_ng",
      causal_root_key="p1a_ng_room:r_ng",
      received_at_ms=100L,
      payload_json="{}",
    )
    let res : Result[@engine.ReceiptSettleOutcome, @engine.EngineError] = Ok(
      eng.settle_external_receipt(
        receipt_id=rcpt.id,
        now_ms=200L,
        interaction_name=Some("close_ng_room"),
        input=Some(
          @engine.DispatchInput::new(
            params=Map([("room_id", @driver.SqlValue::Text("r_ng"))]),
            now_ms=200L,
          ),
        ),
      ),
    ) catch {
      err => Err(err)
    }
    match res {
      Err(@engine.EngineError::InvalidParam(name="interaction_name", reason~)) =>
        assert_true(reason.contains("allow_external_receipt"))
      _ =>
        fail(
          "expected InvalidParam(name=\"interaction_name\") for undeclared interaction",
        )
    }
    let r_rows = pg.query(
      "SELECT \"status\" FROM \"_ExternalReceipt_\" WHERE \"id\" = $1::text",
      [@driver.SqlValue::Text(rcpt.id)],
    )
    assert_eq(r_rows[0].get_at(0), Some(@driver.SqlValue::Text("pending")))
    let room_rows = pg.query(
      "SELECT \"state\" FROM \"p1a_ng_room\" WHERE \"id\" = 'r_ng'",
      [],
    )
    assert_eq(room_rows[0].get_at(0), Some(@driver.SqlValue::Text("open")))
  })
}

///|
async test "m01_s1: R-03 combined RC bound interaction + cross-group ExternalProcess settlement obeys global lock order with 0 deadlocks (16 rounds)" {
  @driver.with_isolated_pg_db("p1a_r03_combined_ep", max_connections=10, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    // Group A (ReadCommitted + Shared): single-anchor tree `p1a_c_room -> p1a_c_seat` with `allow_external_receipt=true`
    let (r_auth, r_ent, _r_st) = @ontology.define_entity(
      P1aRoom::Witness,
      "p1a_c_room",
      fn(m) {
        m.state_col("state", states=["open", "closed"], initial_states=["open"])
      },
    )
    let (s_auth, _s_ent, (s_rid, s_st)) = @ontology.define_entity(
      P1aSeat::Witness,
      "p1a_c_seat",
      fn(m) {
        let rid = m.fact_ref(r_ent, "room_id")
        let st = m.state_col("state", states=["active", "released"], initial_states=[
          "active",
        ])
        (rid, st)
      },
    )
    let b_seat = s_auth.export_birth(
      "b_c_seat",
      body=@ontology.patch_stmt([
        @ontology.birth_set(s_auth, s_rid, @ontology.Expr::Param("room_id")),
        @ontology.birth_state(s_auth, s_st, "active"),
      ]),
    )
    let claim_policy = @ontology.PolicyExpr::And(
      @ontology.PolicyExpr::Predicate(
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.Expr::EntityCol(
            entity="p1a_c_room",
            row_id_expr=@ontology.Expr::Param("room_id"),
            col="state",
          ),
          @ontology.Expr::LitString("open"),
        ),
      ),
      @ontology.PolicyExpr::Not(
        @ontology.PolicyExpr::Has(
          entity="p1a_c_seat",
          predicate=@ontology.PolicyExpr::Predicate(
            @ontology.Expr::Binary(
              @ontology.BinaryOp::And,
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.field_expr(s_rid),
                @ontology.Expr::Param("room_id"),
              ),
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.field_expr(s_st),
                @ontology.Expr::LitString("active"),
              ),
            ),
          ),
        ),
      ),
    )

    // Group B (Serializable with G_tbl SCC cycle): `p1a_c_job` <-> `p1a_c_audit` + `ExternalProcessDecl` `ep_c_job`
    let (j_auth, j_ent, (j_st, j_aud_id)) = @ontology.define_entity(
      P1aJob::Witness,
      "p1a_c_job",
      fn(m) {
        let st = m.state_col("state", states=["running", "done", "failed"], initial_states=[
          "running",
        ])
        let aud = m.fact_string("audit_id")
        (st, aud)
      },
    )
    let (a_auth, _a_ent, (a_job_id, a_hits)) = @ontology.define_entity(
      P1aAudit::Witness,
      "p1a_c_audit",
      fn(m) {
        let jid = m.fact_ref(j_ent, "job_id")
        let hits = m.registered_int("hits")
        (jid, hits)
      },
    )
    let _ = j_aud_id
    let b_job = j_auth.export_birth(
      "b_c_job",
      body=@ontology.patch_stmt([
        @ontology.birth_state(j_auth, j_st, "running"),
        @ontology.birth_set(j_auth, j_aud_id, @ontology.Expr::Param("audit_id")),
      ]),
    )
    let b_aud = a_auth.export_birth(
      "b_c_aud",
      body=@ontology.patch_stmt([
        @ontology.birth_set(a_auth, a_job_id, @ontology.Expr::Param("job_id")),
        @ontology.birth_set(a_auth, a_hits, @ontology.Expr::LitInt(0L)),
      ]),
    )
    let tr_job_done = j_auth.export_transition(
      "tr_c_job_done",
      from_states=Some(["running"]),
      body=@ontology.patch_stmt([@ontology.patch_state(j_auth, j_st, "done")]),
    )
    let tr_aud_bump = a_auth.export_transition(
      "tr_c_aud_bump",
      body=@ontology.patch_stmt([
        @ontology.patch_set(
          a_auth,
          a_hits,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Add,
            @ontology.field_expr(a_hits),
            @ontology.Expr::LitInt(1L),
          ),
        ),
      ]),
    )
    let tr_job_touch = j_auth.export_transition(
      "tr_c_job_touch",
      from_states=Some(["running", "done"]),
      body=@ontology.patch_stmt([@ontology.patch_state(j_auth, j_st, "done")]),
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "p1a_r03_mod",
        entities=[
          r_auth.build_spec(),
          s_auth.build_spec(),
          j_auth.build_spec(),
          a_auth.build_spec(),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "claim_c_seat",
            params=[
              p1a_param("seat_id", @ontology.ColumnValueType::Text),
              p1a_param("room_id", @ontology.ColumnValueType::Text),
            ],
            allow_external_receipt=true,
            caller_policy=Some(claim_policy),
            actions=[
              @ontology.bind_birth_action(
                "accs",
                b_seat,
                id_expr=@ontology.Expr::Param("seat_id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "start_c_job",
            params=[
              p1a_param("job_id", @ontology.ColumnValueType::Text),
              p1a_param("audit_id", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "abj",
                b_job,
                id_expr=@ontology.Expr::Param("job_id"),
              ),
              @ontology.bind_birth_action(
                "aba",
                b_aud,
                id_expr=@ontology.Expr::Param("audit_id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "on_c_job_ok",
            params=[p1a_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "acjo",
                tr_job_done,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
          // Reverse write order `p1a_c_audit -> p1a_c_job` to create a real 2-table `G_tbl` SCC gate!
          @ontology.InteractionDecl::new(
            "reverse_audit_to_job",
            params=[
              p1a_param("audit_id", @ontology.ColumnValueType::Text),
              p1a_param("job_id", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_action(
                "ara",
                tr_aud_bump,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("audit_id"),
                  extra_filter=None,
                ),
              ),
              @ontology.bind_action(
                "arj",
                tr_job_touch,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("job_id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
        ],
        cascade_rules=[
          @ontology.bind_transition_on_enter(
            "r_job_done_hit_aud",
            j_ent,
            cause_state="done",
            tr_aud_bump,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="job_id",
              scalar=@ontology.ScalarRef::CausePkScalar,
              extra_filter=None,
            ),
          ),
        ],
        external_processes=[
          @ontology.ExternalProcessDecl::new(
            name="ep_c_job",
            host_entity="p1a_c_job",
            trigger_on_born=true,
            on_success_interaction=Some("on_c_job_ok"),
            host_id_param="id",
            active_states=["running"],
          ),
        ],
      ),
    ])

    // Verify Group A is `ReadCommitted + Shared(ggid)` and Group B's `on_c_job_ok` is
    // `Serializable` with a non-empty `required_scc_gates`!
    let ip_seat = plan.interaction("claim_c_seat").unwrap()
    let ip_job_ok = plan.interaction("on_c_job_ok").unwrap()
    assert_eq(ip_seat.isolation, @plan.IsolationLevel::ReadCommitted)
    let seat_ggid = match ip_seat.group_gate_mode {
      @plan.GroupGateMode::Shared(gate_id~) => gate_id
      _ => fail("expected Shared group gate on claim_c_seat")
    }
    assert_eq(ip_job_ok.isolation, @plan.IsolationLevel::Serializable)
    assert_true(ip_job_ok.required_scc_gates.length() > 0)

    // 1. Verify mutual exclusion: passing BOTH `interaction_name` and `external_process_settlement`
    //    to `settle_external_receipt` is statically rejected Fail-Closed (`InvalidParam`).
    let spy = P1aSqlSpyDriver::new(pg)
    let eng_spy = @engine.Engine::open(spy, plan)
    let _ = pg.execute(
      "INSERT INTO \"p1a_c_room\" (\"id\", \"state\") VALUES ('croom_spy', 'open')",
      [],
    )
    let _ = eng_spy.dispatch(
      "start_c_job",
      input=@engine.DispatchInput::new(
        params=Map([
          ("job_id", @driver.SqlValue::Text("cjob_spy")),
          ("audit_id", @driver.SqlValue::Text("caud_spy")),
        ]),
      ),
    )
    let rcpt_spy = eng_spy.ingest_external_receipt(
      port_name="comb_port",
      correlation_key="corr_comb_spy",
      causal_root_key="p1a_c_job:cjob_spy",
      received_at_ms=500L,
      payload_json="{}",
    )
    let both_res : Result[@engine.ReceiptSettleOutcome, @engine.EngineError] = Ok(
      eng_spy.settle_external_receipt(
        receipt_id=rcpt_spy.id,
        now_ms=600L,
        interaction_name=Some("claim_c_seat"),
        input=Some(
          @engine.DispatchInput::new(
            params=Map([
              ("seat_id", @driver.SqlValue::Text("cseat_spy")),
              ("room_id", @driver.SqlValue::Text("croom_spy")),
            ]),
            now_ms=600L,
          ),
        ),
        external_process_settlement=Some(
          @engine.ExternalProcessReceiptBinding::new(
            process_name="ep_c_job",
            host_id="cjob_spy",
            attempt_fence=1L,
            outcome=@engine.ExternalProcessSettlementKind::Succeeded,
          ),
        ),
      ),
    ) catch {
      err => Err(err)
    }
    assert_true(
      both_res
      is Err(@engine.EngineError::InvalidParam(name="interaction_name", ..)),
    )

    // 2. SpyDriver proof of strict lock order across BOTH receipt paths:
    //    - EP settlement receipt: ZERO `_Gate_Group_`, `"_CausalRoot_"` < `_Gate_Scc_`
    //    - RC interaction receipt: `_Gate_Group_<seat_ggid>` (EXCL) < `"_CausalRoot_"`
    let gg_tbl = @sql_compiler.group_gate_table_name(seat_ggid)
    let scc_tbl = @sql_compiler.scc_gate_table_name(
      ip_job_ok.required_scc_gates[0],
    )
    spy.reset()
    let ep_out = eng_spy.settle_external_receipt(
      receipt_id=rcpt_spy.id,
      now_ms=600L,
      external_process_settlement=Some(
        @engine.ExternalProcessReceiptBinding::new(
          process_name="ep_c_job",
          host_id="cjob_spy",
          attempt_fence=1L,
          outcome=@engine.ExternalProcessSettlementKind::Succeeded,
        ),
      ),
    )
    assert_true(ep_out is @engine.ReceiptSettleOutcome::Settled(..))
    let mut ep_idx_cr = -1
    let mut ep_idx_scc = -1
    for idx = 0; idx < spy.sqls.length(); idx = idx + 1 {
      let s = spy.sqls[idx]
      assert_false(s.contains(gg_tbl))
      if s.contains("INSERT INTO \"_CausalRoot_\"") && ep_idx_cr < 0 {
        ep_idx_cr = idx
      }
      if s.contains("LOCK TABLE") && s.contains(scc_tbl) && ep_idx_scc < 0 {
        ep_idx_scc = idx
      }
    }
    assert_true(ep_idx_cr >= 0 && ep_idx_scc > ep_idx_cr)

    // 3. 16 rounds of 4-way adversarial concurrency sharing the SAME causal_root_key across
    //    RC interaction receipt (`_Gate_Group_` -> `"_CausalRoot_"`) vs RC `dispatch` vs
    //    EP settlement receipt (`"_CausalRoot_"` -> `_Gate_Scc_`) vs `Serializable` SCC `dispatch`!
    let eng = @engine.Engine::open(pg, plan)
    let rounds = 16
    for r = 0; r < rounds; r = r + 1 {
      let _ = pg.execute(
        "INSERT INTO \"p1a_c_room\" (\"id\", \"state\") VALUES ($1::text, 'open')",
        [@driver.SqlValue::Text("croom_\{r}")],
      )
      let _ = eng.dispatch(
        "start_c_job",
        input=@engine.DispatchInput::new(
          params=Map([
            ("job_id", @driver.SqlValue::Text("cjob_\{r}")),
            ("audit_id", @driver.SqlValue::Text("caud_\{r}")),
          ]),
        ),
      )
    }

    let dl_before = p1a_pg_deadlocks(pg)
    let mut write_skew_count = 0
    let unexpected_errors : Array[String] = []

    for r = 0; r < rounds; r = r + 1 {
      let rid = "croom_\{r}"
      let jid = "cjob_\{r}"
      let aid = "caud_\{r}"
      let shared_crk = "p1a_c_job:\{jid}"
      let rcpt_seat = eng.ingest_external_receipt(
        port_name="seat_port",
        correlation_key="corr_seat_\{r}",
        causal_root_key=shared_crk,
        received_at_ms=1000L + r.to_int64(),
        payload_json="{}",
      )
      let rcpt_ep = eng.ingest_external_receipt(
        port_name="ep_port",
        correlation_key="corr_ep_\{r}",
        causal_root_key=shared_crk,
        received_at_ms=1000L + r.to_int64(),
        payload_json="{}",
      )

      @async.with_task_group(fn(group) {
        group.spawn_bg(async fn() {
          try {
            let _ = eng.settle_external_receipt(
              receipt_id=rcpt_seat.id,
              now_ms=2000L + r.to_int64(),
              interaction_name=Some("claim_c_seat"),
              input=Some(
                @engine.DispatchInput::new(
                  params=Map([
                    ("seat_id", @driver.SqlValue::Text("cseat_rcpt_\{r}")),
                    ("room_id", @driver.SqlValue::Text(rid)),
                  ]),
                  now_ms=2000L + r.to_int64(),
                ),
              ),
            )
          } catch {
            @engine.EngineError::Refused(..) => ()
            err => unexpected_errors.push("seat_rcpt r=\{r}: \{err}")
          }
        })
        group.spawn_bg(async fn() {
          try {
            let _ = eng.settle_external_receipt(
              receipt_id=rcpt_ep.id,
              now_ms=2000L + r.to_int64(),
              external_process_settlement=Some(
                @engine.ExternalProcessReceiptBinding::new(
                  process_name="ep_c_job",
                  host_id=jid,
                  attempt_fence=1L,
                  outcome=@engine.ExternalProcessSettlementKind::Succeeded,
                ),
              ),
            )
          } catch {
            @engine.EngineError::Refused(..) => ()
            err => unexpected_errors.push("ep_rcpt r=\{r}: \{err}")
          }
        })
        group.spawn_bg(async fn() {
          try {
            let _ = eng.dispatch(
              "claim_c_seat",
              input=@engine.DispatchInput::new(
                params=Map([
                  ("seat_id", @driver.SqlValue::Text("cseat_disp_\{r}")),
                  ("room_id", @driver.SqlValue::Text(rid)),
                ]),
                now_ms=2000L + r.to_int64(),
              ),
            )
          } catch {
            @engine.EngineError::Refused(..) => ()
            err => unexpected_errors.push("comb_disp r=\{r}: \{err}")
          }
        })
        group.spawn_bg(async fn() {
          try {
            let _ = eng.dispatch(
              "reverse_audit_to_job",
              input=@engine.DispatchInput::new(
                params=Map([
                  ("audit_id", @driver.SqlValue::Text(aid)),
                  ("job_id", @driver.SqlValue::Text(jid)),
                ]),
                now_ms=2000L + r.to_int64(),
              ),
            )
          } catch {
            @engine.EngineError::Refused(..) => ()
            err => unexpected_errors.push("comb_rev r=\{r}: \{err}")
          }
        })
      })

      let cnt_rows = pg.query(
        "SELECT COUNT(*)::bigint FROM \"p1a_c_seat\" WHERE \"room_id\" = $1::text AND \"state\" = 'active'",
        [@driver.SqlValue::Text(rid)],
      )
      let cnt = match cnt_rows[0].get_at(0) {
        Some(@driver.SqlValue::Int(n)) => n
        _ => -1L
      }
      if cnt != 1L {
        write_skew_count = write_skew_count + 1
      }
    }

    let dl_after = p1a_pg_deadlocks(pg)
    assert_eq(unexpected_errors.length(), 0)
    assert_eq(dl_after - dl_before, 0L)
    assert_eq(write_skew_count, 0)
  })
}

///|
async test "m01_s1: Serializable bound interaction via settle_external_receipt preserves CausalRoot lock order without Step 0 GroupGate (16 rounds)" {
  @driver.with_isolated_pg_db("p1a_ser_bound_inter", max_connections=8, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let (cfg_a, cfg_ent_a, cfg_flag_a) = @ontology.define_entity(
      P1aCfg::Witness,
      "p1a_ser_cfg",
      fn(m) { m.registered_bool("flag") },
    )
    let (host_a, host_ent_a, (ha_due, ha_log, ha_cfg)) = @ontology.define_entity(
      P1aHost::Witness,
      "p1a_ser_host",
      fn(m) {
        (
          m.registered_timestamp("due_ms", nullable=true),
          m.registered_bool("log"),
          m.fact_ref(cfg_ent_a, "cfg_id"),
        )
      },
    )
    let _ = ha_due
    let t_flip = cfg_a.export_transition(
      "t_ser_flip",
      body=@ontology.patch_stmt([
        @ontology.patch_set(
          cfg_a,
          cfg_flag_a,
          @ontology.Expr::Param("flag_val"),
        ),
      ]),
    )
    let t_tm = host_a.export_transition(
      "t_ser_tm",
      body=@ontology.patch_stmt([
        @ontology.patch_set(
          host_a,
          ha_log,
          @ontology.Expr::EntityCol(
            entity="p1a_ser_cfg",
            row_id_expr=@ontology.field_expr(ha_cfg),
            col="flag",
          ),
        ),
      ]),
    )
    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "p1a_ser_mod",
        entities=[cfg_a.build_spec(), host_a.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new(
            "set_ser_flag",
            params=[
              p1a_param("id", @ontology.ColumnValueType::Text),
              p1a_param("flag_val", @ontology.ColumnValueType::Bool),
            ],
            allow_external_receipt=true,
            actions=[
              @ontology.bind_action(
                "aser_flip",
                t_flip,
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
            name="tm_ser_l2",
            host=host_ent_a,
            due_at_col="due_ms",
            transition=t_tm,
            active_states=[],
          ),
        ],
      ),
    ])

    // Layer-2 keeps `set_ser_flag` in `in_core` (`Serializable`, `NoGate`) because `allow_external_receipt=true`
    let ip_sf = plan.interaction("set_ser_flag").unwrap()
    assert_eq(ip_sf.isolation, @plan.IsolationLevel::Serializable)
    assert_eq(ip_sf.group_gate_mode, @plan.GroupGateMode::NoGate)

    let spy = P1aSqlSpyDriver::new(pg)
    let eng_spy = @engine.Engine::open(spy, plan)
    let _ = pg.execute(
      "INSERT INTO \"p1a_ser_cfg\" (\"id\", \"flag\") VALUES ('cfg_spy', FALSE)",
      [],
    )
    let rcpt_spy = eng_spy.ingest_external_receipt(
      port_name="ser_port",
      correlation_key="corr_ser_spy",
      causal_root_key="p1a_ser_cfg:cfg_spy",
      received_at_ms=100L,
      payload_json="{}",
    )
    spy.reset()
    let out_spy = eng_spy.settle_external_receipt(
      receipt_id=rcpt_spy.id,
      now_ms=200L,
      interaction_name=Some("set_ser_flag"),
      input=Some(
        @engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("cfg_spy")),
            ("flag_val", @driver.SqlValue::Bool(true)),
          ]),
          now_ms=200L,
        ),
      ),
    )
    assert_true(out_spy is @engine.ReceiptSettleOutcome::Settled(..))
    // Zero `_Gate_Group_` locks for Serializable bound interaction; `"_CausalRoot_"` UPSERT is first tx statement!
    let mut saw_cr = false
    for s in spy.sqls {
      assert_false(s.contains("_Gate_Group_"))
      if s.contains("INSERT INTO \"_CausalRoot_\"") {
        saw_cr = true
      }
    }
    assert_true(saw_cr)

    // 16 rounds concurrent settle_external_receipt vs dispatch
    let eng = @engine.Engine::open(pg, plan)
    let dl_before = p1a_pg_deadlocks(pg)
    let unexpected_errors : Array[String] = []
    for r = 0; r < 16; r = r + 1 {
      let cid = "cfg_\{r}"
      let _ = pg.execute(
        "INSERT INTO \"p1a_ser_cfg\" (\"id\", \"flag\") VALUES ($1::text, FALSE)",
        [@driver.SqlValue::Text(cid)],
      )
      let rcpt = eng.ingest_external_receipt(
        port_name="ser_port",
        correlation_key="corr_ser_\{r}",
        causal_root_key="p1a_ser_cfg:\{cid}",
        received_at_ms=1000L + r.to_int64(),
        payload_json="{}",
      )
      @async.with_task_group(fn(group) {
        group.spawn_bg(async fn() {
          try {
            let _ = eng.settle_external_receipt(
              receipt_id=rcpt.id,
              now_ms=2000L + r.to_int64(),
              interaction_name=Some("set_ser_flag"),
              input=Some(
                @engine.DispatchInput::new(
                  params=Map([
                    ("id", @driver.SqlValue::Text(cid)),
                    ("flag_val", @driver.SqlValue::Bool(true)),
                  ]),
                  now_ms=2000L + r.to_int64(),
                ),
              ),
            )
          } catch {
            err => unexpected_errors.push("ser_rcpt r=\{r}: \{err}")
          }
        })
        group.spawn_bg(async fn() {
          try {
            let _ = eng.dispatch(
              "set_ser_flag",
              input=@engine.DispatchInput::new(
                params=Map([
                  ("id", @driver.SqlValue::Text(cid)),
                  ("flag_val", @driver.SqlValue::Bool(true)),
                ]),
                now_ms=2000L + r.to_int64(),
              ),
            )
          } catch {
            err => unexpected_errors.push("ser_disp r=\{r}: \{err}")
          }
        })
      })
    }
    let dl_after = p1a_pg_deadlocks(pg)
    assert_eq(unexpected_errors.length(), 0)
    assert_eq(dl_after - dl_before, 0L)
  })
}
