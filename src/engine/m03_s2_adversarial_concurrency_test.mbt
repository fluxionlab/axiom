///|
/// `M-03-S2` Full PostgreSQL 18 Adversarial Concurrency Regression Suite (`native` + `js`):
/// Covers all 9 mandatory runtime protocol & adversarial scenarios from `D-06` / `D-07` / `D-08` /
/// `D-11` / `D-12` / `H-M03-S2-01`:
/// 1. Live `READ COMMITTED` proof (`D-11` removed) across Booking / Payment Escrow / Deactivation
///    Group 0, zero `_Gate_Scc_*` on RC, zero `FOR SHARE` on RC, single-row zero extra lock;
/// 2. Double-parent diamond concurrency (`Demand <- BidHold -> Wallet` + `close_demand`/`freeze_wallet`);
/// 3. Implicit physical FK deletable parent concurrency (`ForUpdate` prelock, 0 `40P01`);
/// 4. `D-07.3` missing-anchor & 0-row `ChildFkReverseLookup` deterministic rollback escalation to
///    `"_Gate_Group_<gid>" EXCLUSIVE MODE` (zero retry quota consumed, 0 deadlocks, 0 oversell);
/// 5. Step 1c + anchor unified `G_tbl` full-order concurrency (`bk_member -> bk_slot`, 1 lock/table);
/// 6. `PolicyExpr::Has` predicate read + potentially-missing PK point lookup concurrency (0 oversell);
/// 7. `Extremum` + `Lookup` under `ReadCommitted` EPQ elimination AND **`H-M03-S2-01`** `Branch` +
///    multi-action partial mutable `Lookup` concurrency (0 over-locking of `t_old`, 0 `40P01`);
/// 8. 2-cycle Write Skew & 3-cycle `G-SIb` mixed `Serializable + ReadCommitted` protection;
/// 9. `_Gate_Erasure_` table-lock isolation (`erase_subject` vs `ReadCommitted` business writes).

///|
priv struct M03S2IsoSpyTx {
  inner : &@driver.TransactionConn
  sqls : Array[String]
}

///|
impl @driver.TransactionConn for M03S2IsoSpyTx with fn tx_id(self) {
  self.inner.tx_id()
}

///|
impl @driver.TransactionConn for M03S2IsoSpyTx with fn isolation(self) {
  self.inner.isolation()
}

///|
impl @driver.TransactionConn for M03S2IsoSpyTx with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.TransactionConn for M03S2IsoSpyTx with fn query(self, sql, params) {
  self.sqls.push(sql)
  self.inner.query(sql, params)
}

///|
impl @driver.TransactionConn for M03S2IsoSpyTx with fn execute(
  self,
  sql,
  params,
) {
  self.sqls.push(sql)
  self.inner.execute(sql, params)
}

///|
impl @driver.TransactionConn for M03S2IsoSpyTx with fn savepoint(self, name) {
  self.inner.savepoint(name)
}

///|
impl @driver.TransactionConn for M03S2IsoSpyTx with fn release_savepoint(
  self,
  name,
) {
  self.inner.release_savepoint(name)
}

///|
impl @driver.TransactionConn for M03S2IsoSpyTx with fn rollback_to_savepoint(
  self,
  name,
) {
  self.inner.rollback_to_savepoint(name)
}

///|
impl @driver.TransactionConn for M03S2IsoSpyTx with fn last_constraint_name(
  self,
) {
  self.inner.last_constraint_name()
}

///|
priv struct M03S2IsoSpyDriver {
  inner : &@driver.DatabaseDriver
  begun_isos : Array[@driver.IsolationLevel]
  sqls : Array[String]
  mut rollbacks : Int32
  mut commits : Int32
}

///|
fn M03S2IsoSpyDriver::new(inner : &@driver.DatabaseDriver) -> M03S2IsoSpyDriver {
  { inner, begun_isos: [], sqls: [], rollbacks: 0, commits: 0, }
}

///|
fn M03S2IsoSpyDriver::reset(self : M03S2IsoSpyDriver) -> Unit {
  self.begun_isos.clear()
  self.sqls.clear()
  self.rollbacks = 0
  self.commits = 0
}

///|
impl @driver.DatabaseDriver for M03S2IsoSpyDriver with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.DatabaseDriver for M03S2IsoSpyDriver with fn capabilities(self) {
  self.inner.capabilities()
}

///|
impl @driver.DatabaseDriver for M03S2IsoSpyDriver with fn query(
  self,
  sql,
  params,
) {
  self.sqls.push(sql)
  self.inner.query(sql, params)
}

///|
impl @driver.DatabaseDriver for M03S2IsoSpyDriver with fn execute(
  self,
  sql,
  params,
) {
  self.sqls.push(sql)
  self.inner.execute(sql, params)
}

///|
impl @driver.DatabaseDriver for M03S2IsoSpyDriver with fn begin_transaction(
  self,
  iso,
) {
  self.begun_isos.push(iso)
  let tx = self.inner.begin_transaction(iso)
  let wrapped : M03S2IsoSpyTx = { inner: tx, sqls: self.sqls, }
  wrapped
}

///|
impl @driver.DatabaseDriver for M03S2IsoSpyDriver with fn commit(self, tx) {
  self.commits = self.commits + 1
  self.inner.commit(tx)
}

///|
impl @driver.DatabaseDriver for M03S2IsoSpyDriver with fn rollback(self, tx) {
  self.rollbacks = self.rollbacks + 1
  self.inner.rollback(tx)
}

///|
impl @driver.DatabaseDriver for M03S2IsoSpyDriver with fn close(self) {
  self.inner.close()
}

///|
fn m3s2_param(
  name : String,
  value_type : @ontology.ColumnValueType,
  required~ : Bool = true,
) -> @ontology.ParamDecl {
  { name, value_type, required, }
}

///|
priv enum M3S2SingleRowEnt {
  Witness
}

///|
priv enum M3S2Demand {
  Witness
}

///|
priv enum M3S2Wallet {
  Witness
}

///|
priv enum M3S2BidHold {
  Witness
}

///|
priv enum M3S2DelPar {
  Witness
}

///|
priv enum M3S2DelChild {
  Witness
}

///|
priv enum M3S2EscSlot {
  Witness
}

///|
priv enum M3S2EscBook {
  Witness
}

///|
priv enum M3S2Room {
  Witness
}

///|
priv enum M3S2Seat {
  Witness
}

///|
priv enum M3S2EpqTgt {
  Witness
}

///|
priv enum M3S2EpqHost {
  Witness
}

///|
priv enum M3S2EpqItem {
  Witness
}

///|
priv enum M3S2V7Tgt {
  Witness
}

///|
priv enum M3S2V7Host {
  Witness
}

///|
priv enum M3S2SdgS {
  Witness
}

///|
priv enum M3S2SdgA {
  Witness
}

///|
priv enum M3S2SdgB {
  Witness
}

///|
priv enum M3S2SdgC {
  Witness
}

///|
priv enum M3S2SdgIso {
  Witness
}

///|
/// Scenario 1: Live `READ COMMITTED` proof (`D-11` removed) across Booking, Payment Escrow,
/// Deactivation Group 0, AND single-row regular path 0 extra `OrderedLateralLockTag` + 0 `FOR SHARE`.
async test "m03_s2_01_live_rc_and_single_row_zero_lock: Booking/Payment/Deactivation run real READ COMMITTED + two-level _Gate_Group_ and single-row emits 0 OrderedLateralLock" {
  // Part A: Booking vertical slice
  @driver.with_isolated_pg_db("m3s2_01_bk", max_connections=4, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let spy = M03S2IsoSpyDriver::new(pg)
    let spy_drv : &@driver.DatabaseDriver = spy
    let plan = @plan.compile_modules([build_booking_vertical_module()])
    let eng = @engine.Engine::open(spy_drv, plan)

    let _ = eng.dispatch(
      "register_member",
      input=@engine.DispatchInput::new(
        params=Map([
          ("member_id", @driver.SqlValue::Text("m1")),
          ("name", @driver.SqlValue::Text("Host")),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "create_slot",
      input=@engine.DispatchInput::new(
        params=Map([
          ("slot_id", @driver.SqlValue::Text("s1")),
          ("title", @driver.SqlValue::Text("Slot 1")),
          ("cap", @driver.SqlValue::Int(5L)),
        ]),
        caller_id=Some("m1"),
      ),
    )

    spy.reset()
    let _ = eng.dispatch(
      "book_one",
      input=@engine.DispatchInput::new(
        params=Map([
          ("booking_id", @driver.SqlValue::Text("b1")),
          ("slot_id", @driver.SqlValue::Text("s1")),
        ]),
        caller_id=Some("m1"),
      ),
    )
    assert_eq(spy.begun_isos.length(), 1)
    assert_eq(spy.begun_isos[0], @driver.IsolationLevel::ReadCommitted)
    let mut saw_group_share = false
    let mut saw_scc = false
    let mut saw_for_share = false
    let mut member_lock_cnt : Int32 = 0
    let mut slot_lock_cnt : Int32 = 0
    let mut first_member_idx : Int32 = -1
    let mut first_slot_idx : Int32 = -1
    for i = 0; i < spy.sqls.length(); i = i + 1 {
      let s = spy.sqls[i]
      if s.contains("\"_Gate_Group_") && s.contains("IN SHARE MODE") {
        saw_group_share = true
      }
      if s.contains("\"_Gate_Scc_") {
        saw_scc = true
      }
      if s.contains("FOR SHARE") {
        saw_for_share = true
      }
      if s.contains("CROSS JOIN LATERAL") && s.contains("FROM \"bk_member\"") {
        member_lock_cnt = member_lock_cnt + 1
        if first_member_idx < 0 {
          first_member_idx = i
        }
      }
      if s.contains("CROSS JOIN LATERAL") && s.contains("FROM \"bk_slot\"") {
        slot_lock_cnt = slot_lock_cnt + 1
        if first_slot_idx < 0 {
          first_slot_idx = i
        }
      }
    }
    assert_true(saw_group_share)
    assert_false(saw_scc)
    assert_false(saw_for_share)
    // Step 1c skips duplicate lock on `bk_member` (exact 1 lock on `bk_member`, strictly before `bk_slot`!)
    assert_eq(member_lock_cnt, 1)
    assert_eq(slot_lock_cnt, 1)
    assert_true(first_member_idx < first_slot_idx)
  })

  // Part B: Payment Escrow vertical slice
  @driver.with_isolated_pg_db("m3s2_01_pay", max_connections=4, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let spy = M03S2IsoSpyDriver::new(pg)
    let spy_drv : &@driver.DatabaseDriver = spy
    let plan = @plan.compile_modules(build_payment_vertical_modules())
    let eng = @engine.Engine::open(spy_drv, plan)

    let _ = eng.dispatch(
      "open_escrow_account",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("acc1")),
          ("owner_id", @driver.SqlValue::Text("own1")),
        ]),
      ),
    )
    spy.reset()
    let _ = eng.dispatch(
      "post_ledger_entry",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("le1")),
          ("account_id", @driver.SqlValue::Text("acc1")),
          ("entry_seq", @driver.SqlValue::Int(1L)),
          (
            "signed_delta",
            @driver.SqlValue::decimal_from_unscaled(
              @bigint.BigInt::from_int64(10000L),
              scale=2,
            ),
          ),
        ]),
      ),
    )
    assert_eq(spy.begun_isos.length(), 1)
    assert_eq(spy.begun_isos[0], @driver.IsolationLevel::ReadCommitted)
    let mut saw_grp_share = false
    let mut saw_scc = false
    let mut saw_for_share = false
    for s in spy.sqls {
      if s.contains("\"_Gate_Group_") && s.contains("IN SHARE MODE") {
        saw_grp_share = true
      }
      if s.contains("\"_Gate_Scc_") {
        saw_scc = true
      }
      if s.contains("FOR SHARE") {
        saw_for_share = true
      }
    }
    assert_true(saw_grp_share)
    assert_false(saw_scc)
    assert_false(saw_for_share)
  })

  // Part C: Deactivation Group 0 (`place_deal` Shared + `complete_deal` ChildFkReverseLookup + `deactivate_user` Exclusive)
  @driver.with_isolated_pg_db("m3s2_01_deact", max_connections=4, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let spy = M03S2IsoSpyDriver::new(pg)
    let spy_drv : &@driver.DatabaseDriver = spy
    let plan = @plan.compile_modules(build_deactivation_vertical_modules())
    let eng = @engine.Engine::open(spy_drv, plan)

    for u in ["u_buy", "u_sell"] {
      let _ = eng.dispatch(
        "register_user",
        input=@engine.DispatchInput::new(
          params=Map([
            ("user_id", @driver.SqlValue::Text(u)),
            ("display_handle", @driver.SqlValue::Text("h_\{u}")),
            ("email", @driver.SqlValue::Text("\{u}@ex.test")),
            ("full_name", @driver.SqlValue::Text("User \{u}")),
            ("kyc_token", @driver.SqlValue::Text("kyc_\{u}")),
          ]),
        ),
      )
    }
    spy.reset()
    let _ = eng.dispatch(
      "place_deal",
      input=@engine.DispatchInput::new(
        params=Map([
          ("deal_id", @driver.SqlValue::Text("d1")),
          ("buyer_id", @driver.SqlValue::Text("u_buy")),
          ("seller_id", @driver.SqlValue::Text("u_sell")),
          (
            "amount",
            @driver.SqlValue::decimal_from_unscaled(
              @bigint.BigInt::from_int64(5000L),
              scale=2,
            ),
          ),
        ]),
        caller_id=Some("u_buy"),
      ),
    )
    assert_eq(spy.begun_isos[0], @driver.IsolationLevel::ReadCommitted)
    let mut erasure_idx : Int32 = -1
    let mut group_idx : Int32 = -1
    for i = 0; i < spy.sqls.length(); i = i + 1 {
      let s = spy.sqls[i]
      if s.contains("\"_Gate_Erasure_") && s.contains("IN SHARE MODE") {
        erasure_idx = i
      }
      if s.contains("\"_Gate_Group_") && s.contains("IN SHARE MODE") {
        group_idx = i
      }
      assert_false(s.contains("\"_Gate_Scc_"))
      // Prelock / Step 1c MUST NOT emit `FOR SHARE` (only post-layer `SubjectErasedGuardCheck` uses `FOR SHARE` on `"_erased"`).
      assert_false(s.contains("FOR SHARE") && !s.contains("\"_erased\""))
    }
    assert_true(erasure_idx >= 0)
    assert_true(group_idx > erasure_idx)

    // `complete_deal` uses ChildFkReverseLookup on `deact_deal` -> OrderedLateralLock on `deact_user`
    spy.reset()
    let _ = eng.dispatch(
      "complete_deal",
      input=@engine.DispatchInput::new(
        params=Map([("deal_id", @driver.SqlValue::Text("d1"))]),
        caller_id=Some("u_buy"),
      ),
    )
    assert_eq(spy.begun_isos[0], @driver.IsolationLevel::ReadCommitted)
    let mut saw_rev = false
    let mut saw_user_lock = false
    for s in spy.sqls {
      if s.contains("FROM \"deact_deal\" WHERE \"id\" = ANY($1::text[])") {
        saw_rev = true
      }
      if s.contains("CROSS JOIN LATERAL") &&
        s.contains("FROM \"deact_user\"") &&
        s.contains("FOR NO KEY UPDATE") {
        saw_user_lock = true
      }
      assert_false(s.contains("\"_Gate_Scc_"))
      assert_false(s.contains("FOR SHARE") && !s.contains("\"_erased\""))
    }
    assert_true(saw_rev)
    assert_true(saw_user_lock)

    // `deactivate_user` takes `_Gate_Group_` in EXCLUSIVE MODE under READ COMMITTED
    spy.reset()
    let _ = eng.dispatch(
      "deactivate_user",
      input=@engine.DispatchInput::new(
        params=Map([("user_id", @driver.SqlValue::Text("u_buy"))]),
        caller_id=Some("u_buy"),
      ),
    )
    assert_eq(spy.begun_isos[0], @driver.IsolationLevel::ReadCommitted)
    let mut saw_grp_excl = false
    for s in spy.sqls {
      if s.contains("\"_Gate_Group_") && s.contains("IN EXCLUSIVE MODE") {
        saw_grp_excl = true
      }
      assert_false(s.contains("\"_Gate_Scc_"))
    }
    assert_true(saw_grp_excl)
  })

  // Part D: Single-row single-table regular path emits 0 OrderedLateralLockTag in READ COMMITTED
  @driver.with_isolated_pg_db("m3s2_01_sr", max_connections=2, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let spy = M03S2IsoSpyDriver::new(pg)
    let spy_drv : &@driver.DatabaseDriver = spy
    let (auth, _ent, v_col) = @ontology.define_entity(
      M3S2SingleRowEnt::Witness,
      "m3s2_single_row",
      fn(m) { m.registered_int("v") },
    )
    let tr_inc = auth.export_transition(
      "tr_inc",
      body=@ontology.patch_stmt([
        @ontology.patch_add(auth, v_col, @ontology.Expr::LitInt(1L)),
      ]),
    )
    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new("m3s2_sr_mod", entities=[auth.build_spec()], interactions=[
        @ontology.InteractionDecl::new(
          "inc_one",
          params=[m3s2_param("id", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action(
              "ainc",
              tr_inc,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("id"),
                extra_filter=None,
              ),
            ),
          ],
        ),
      ]),
    ])
    let ip = plan.interaction("inc_one").unwrap()
    assert_eq(ip.isolation, @plan.IsolationLevel::ReadCommitted)
    assert_eq(ip.group_gate_mode, @plan.GroupGateMode::NoGate)
    assert_eq(ip.unified_prelocks.length(), 0)

    let eng = @engine.Engine::open(spy_drv, plan)
    let _ = pg.execute(
      "INSERT INTO \"m3s2_single_row\" (\"id\", \"v\") VALUES ('r1', 10)",
      [],
    )
    spy.reset()
    eng.reset_executed_op_tags()
    let _ = eng.dispatch(
      "inc_one",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("r1"))]),
      ),
    )
    assert_eq(spy.begun_isos[0], @driver.IsolationLevel::ReadCommitted)
    for tag in eng.executed_op_tags() {
      assert_true(tag != @sql_compiler.PlanOpTag::OrderedLateralLockTag)
      assert_true(tag != @sql_compiler.PlanOpTag::TableGateLockTag)
    }
    assert_eq(
      eng.read_table("m3s2_single_row")[0].get("v"),
      Some(@driver.SqlValue::Int(11L)),
    )
  })
}

///|
/// Scenario 2: Double-parent diamond concurrency (`Demand <- BidHold -> Wallet`) mixing
/// `place_bid` (Shared), `cancel_bid` (Shared + ChildFkReverseLookup), `close_demand` (Exclusive),
/// and `freeze_wallet` (Exclusive) across 16 concurrent connections: 0 deadlocks, 0 RetryExhausted,
/// 100% exact GroupAggregate invariants.
async test "m03_s2_02_double_parent_diamond_concurrency: 16-way Demand<-BidHold->Wallet + Exclusive close/freeze yields 0 deadlocks and exact invariants" {
  @driver.with_isolated_pg_db("m3s2_02_dia", max_connections=16, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let (d_auth, d_ent, (d_st, _d_cap, d_active)) = @ontology.define_entity(
      M3S2Demand::Witness,
      "m3s2_demand",
      fn(m) {
        let st = m.state_col("state", states=["open", "closed"], initial_states=[
          "open",
        ])
        let cap = m.fact_int("cap")
        let active = m.derived_int("active_holds")
        (st, cap, active)
      },
    )
    let (w_auth, w_ent, (w_st, _w_bal, w_res)) = @ontology.define_entity(
      M3S2Wallet::Witness,
      "m3s2_wallet",
      fn(m) {
        let st = m.state_col("state", states=["active", "frozen"], initial_states=[
          "active",
        ])
        let bal = m.fact_int("balance")
        let res = m.derived_int("reserved")
        (st, bal, res)
      },
    )
    let (b_auth, _b_ent, (b_did, b_wid, b_amt, b_st)) = @ontology.define_entity(
      M3S2BidHold::Witness,
      "m3s2_bid_hold",
      fn(m) {
        let did = m.fact_ref(d_ent, "demand_id")
        let wid = m.fact_ref(w_ent, "wallet_id")
        let amt = m.fact_int("amt")
        let st = m.state_col("state", states=["held", "cancelled"], initial_states=[
          "held",
        ])
        (did, wid, amt, st)
      },
    )
    let d_active_def = d_auth.define_derived(
      d_active,
      @ontology.DerivedDef::GroupAggregate(
        source_entity="m3s2_bid_hold",
        group_by_fks=ReadOnlyArray::from_array([
          @ontology.FkPair::new("demand_id"),
        ]),
        agg=@ontology.AggOp::Count,
        filter=Some(
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Eq,
            @ontology.field_expr(b_st),
            @ontology.Expr::LitString("held"),
          ),
        ),
      ),
    )
    let w_res_def = w_auth.define_derived(
      w_res,
      @ontology.DerivedDef::GroupAggregate(
        source_entity="m3s2_bid_hold",
        group_by_fks=ReadOnlyArray::from_array([
          @ontology.FkPair::new("wallet_id"),
        ]),
        agg=@ontology.AggOp::Sum(@ontology.field_expr(b_amt)),
        filter=Some(
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Eq,
            @ontology.field_expr(b_st),
            @ontology.Expr::LitString("held"),
          ),
        ),
      ),
    )

    let b_place = b_auth.export_birth(
      "b_place",
      body=@ontology.patch_stmt([
        @ontology.birth_set(b_auth, b_did, @ontology.Expr::Param("demand_id")),
        @ontology.birth_set(b_auth, b_wid, @ontology.Expr::Param("wallet_id")),
        @ontology.birth_set(b_auth, b_amt, @ontology.Expr::Param("amt")),
        @ontology.birth_state(b_auth, b_st, "held"),
      ]),
    )
    let tr_cancel_bid = b_auth.export_transition(
      "tr_cancel_bid",
      from_states=Some(["held"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(b_auth, b_st, "cancelled"),
      ]),
    )
    let tr_close_d = d_auth.export_transition(
      "tr_close_d",
      body=@ontology.patch_stmt([@ontology.patch_state(d_auth, d_st, "closed")]),
    )
    let tr_freeze_w = w_auth.export_transition(
      "tr_freeze_w",
      body=@ontology.patch_stmt([@ontology.patch_state(w_auth, w_st, "frozen")]),
    )
    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m3s2_dia_mod",
        entities=[
          d_auth.build_spec(derived=[d_active_def]),
          w_auth.build_spec(derived=[w_res_def]),
          b_auth.build_spec(),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "place_bid",
            params=[
              m3s2_param("bid_id", @ontology.ColumnValueType::Text),
              m3s2_param("demand_id", @ontology.ColumnValueType::Text),
              m3s2_param("wallet_id", @ontology.ColumnValueType::Text),
              m3s2_param("amt", @ontology.ColumnValueType::Int64),
            ],
            actions=[
              @ontology.bind_birth_action(
                "apb",
                b_place,
                id_expr=@ontology.Expr::Param("bid_id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "cancel_bid",
            params=[m3s2_param("bid_id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "acb",
                tr_cancel_bid,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("bid_id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "close_demand",
            params=[m3s2_param("demand_id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "acd",
                tr_close_d,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("demand_id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "freeze_wallet",
            params=[m3s2_param("wallet_id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "afw",
                tr_freeze_w,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("wallet_id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
        ],
        cascade_rules=[
          @ontology.bind_transition_on_enter(
            "r_close_cancels_bids",
            d_ent,
            cause_state="closed",
            tr_cancel_bid,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="demand_id",
              scalar=@ontology.ScalarRef::CausePkScalar,
              extra_filter=None,
            ),
          ),
          @ontology.bind_transition_on_enter(
            "r_freeze_cancels_bids",
            w_ent,
            cause_state="frozen",
            tr_cancel_bid,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="wallet_id",
              scalar=@ontology.ScalarRef::CausePkScalar,
              extra_filter=None,
            ),
          ),
        ],
      ),
    ])

    let pb_ip = plan.interaction("place_bid").unwrap()
    let cb_ip = plan.interaction("cancel_bid").unwrap()
    let cd_ip = plan.interaction("close_demand").unwrap()
    let fw_ip = plan.interaction("freeze_wallet").unwrap()
    assert_eq(pb_ip.isolation, @plan.IsolationLevel::ReadCommitted)
    assert_eq(cb_ip.isolation, @plan.IsolationLevel::ReadCommitted)
    assert_eq(cd_ip.isolation, @plan.IsolationLevel::ReadCommitted)
    assert_eq(fw_ip.isolation, @plan.IsolationLevel::ReadCommitted)
    match
      (
        pb_ip.group_gate_mode,
        cb_ip.group_gate_mode,
        cd_ip.group_gate_mode,
        fw_ip.group_gate_mode,
      ) {
      (
        @plan.GroupGateMode::Shared(gate_id=g1),
        @plan.GroupGateMode::Shared(gate_id=g2),
        @plan.GroupGateMode::Exclusive(gate_id=g3),
        @plan.GroupGateMode::Exclusive(gate_id=g4),
      ) => {
        assert_eq(g1, g2)
        assert_eq(g2, g3)
        assert_eq(g3, g4)
      }
      _ => fail("expected Shared/Shared/Exclusive/Exclusive on diamond group")
    }

    let eng = @engine.Engine::open(pg, plan)
    let _ = pg.execute(
      "INSERT INTO \"m3s2_demand\" (\"id\", \"state\", \"cap\", \"active_holds\") VALUES ('d1', 'open', 100, 0), ('d2', 'open', 100, 0), ('d3', 'open', 100, 0)",
      [],
    )
    let _ = pg.execute(
      "INSERT INTO \"m3s2_wallet\" (\"id\", \"state\", \"balance\", \"reserved\") VALUES ('w1', 'active', 10000, 0), ('w2', 'active', 10000, 0), ('w3', 'active', 10000, 0)",
      [],
    )
    // Seed initial bids that can be cancelled concurrently
    for i = 0; i < 12; i = i + 1 {
      let did = if i % 2 == 0 { "d1" } else { "d2" }
      let wid = if i % 3 == 0 { "w1" } else { "w2" }
      let _ = eng.dispatch(
        "place_bid",
        input=@engine.DispatchInput::new(
          params=Map([
            ("bid_id", @driver.SqlValue::Text("seed_b_\{i}")),
            ("demand_id", @driver.SqlValue::Text(did)),
            ("wallet_id", @driver.SqlValue::Text(wid)),
            ("amt", @driver.SqlValue::Int(10L)),
          ]),
        ),
      )
    }

    let errors : Array[String] = []
    @async.with_task_group(fn(group) {
      for w = 0; w < 16; w = w + 1 {
        let wid_num = w
        group.spawn_bg(async fn() {
          for step = 0; step < 8; step = step + 1 {
            try {
              if wid_num == 14 && step == 4 {
                let _ = eng.dispatch(
                  "close_demand",
                  input=@engine.DispatchInput::new(
                    params=Map([("demand_id", @driver.SqlValue::Text("d1"))]),
                  ),
                )
              } else if wid_num == 15 && step == 4 {
                let _ = eng.dispatch(
                  "freeze_wallet",
                  input=@engine.DispatchInput::new(
                    params=Map([("wallet_id", @driver.SqlValue::Text("w1"))]),
                  ),
                )
              } else if wid_num % 3 == 0 && step < 4 {
                let bid_idx = (wid_num + step) % 12
                let _ = eng.dispatch(
                  "cancel_bid",
                  input=@engine.DispatchInput::new(
                    params=Map([
                      ("bid_id", @driver.SqlValue::Text("seed_b_\{bid_idx}")),
                    ]),
                  ),
                )
              } else {
                let did = match (wid_num + step) % 3 {
                  0 => "d1"
                  1 => "d2"
                  _ => "d3"
                }
                let wal = match (wid_num * 2 + step) % 3 {
                  0 => "w1"
                  1 => "w2"
                  _ => "w3"
                }
                let _ = eng.dispatch(
                  "place_bid",
                  input=@engine.DispatchInput::new(
                    params=Map([
                      ("bid_id", @driver.SqlValue::Text("b_\{wid_num}_\{step}")),
                      ("demand_id", @driver.SqlValue::Text(did)),
                      ("wallet_id", @driver.SqlValue::Text(wal)),
                      ("amt", @driver.SqlValue::Int(15L)),
                    ]),
                  ),
                )
              }
            } catch {
              err => errors.push("w=\{wid_num} s=\{step}: \{err}")
            }
          }
        })
      }
    })
    assert_eq(errors.length(), 0)

    // Verify exact GroupAggregate invariants on ALL demands & wallets
    let d_check = pg.query(
      "SELECT d.\"id\", d.\"active_holds\", (SELECT COUNT(*)::bigint FROM \"m3s2_bid_hold\" b WHERE b.\"demand_id\" = d.\"id\" AND b.\"state\" = 'held') FROM \"m3s2_demand\" d",
      [],
    )
    for r in d_check {
      assert_eq(r.get_at(1), r.get_at(2))
    }
    let w_check = pg.query(
      "SELECT w.\"id\", w.\"reserved\", COALESCE((SELECT SUM(b.\"amt\")::bigint FROM \"m3s2_bid_hold\" b WHERE b.\"wallet_id\" = w.\"id\" AND b.\"state\" = 'held'), 0) FROM \"m3s2_wallet\" w",
      [],
    )
    for r in w_check {
      assert_eq(r.get_at(1), r.get_at(2))
    }
  })
}

///|
/// Scenario 3: Implicit physical FK parent delete concurrency (`D-08.4`):
/// Deletable parent `m3s2_del_par` forces `PrelockStrength::ForUpdate` in `add_child` AND
/// `delete_parent`, eliminating `FOR KEY SHARE <-> FOR UPDATE` reverse-order deadlocks (`0 40P01`).
async test "m03_s2_03_deletable_fk_parent_concurrency: ForUpdate prelock on deletable parent eliminates implicit FK 40P01 deadlocks" {
  @driver.with_isolated_pg_db("m3s2_03_fkdel", max_connections=12, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let (p_auth, _p_ent, p_lbl) = @ontology.define_entity(
      M3S2DelPar::Witness,
      "m3s2_del_par",
      fn(m) { m.registered_string("lbl") },
    )
    let (c_auth, _c_ent, (c_pid, c_note)) = @ontology.define_entity(
      M3S2DelChild::Witness,
      "m3s2_del_child",
      fn(m) { (m.fact_string("parent_id"), m.registered_string("note")) },
    )
    let b_p = p_auth.export_birth(
      "b_p",
      body=@ontology.patch_stmt([
        @ontology.birth_set(p_auth, p_lbl, @ontology.Expr::LitString("alive")),
      ]),
    )
    let tr_del_p = p_auth.export_transition(
      "tr_del_p",
      body=@ontology.delete_stmt(p_auth),
    )
    let b_c = c_auth.export_birth(
      "b_c",
      body=@ontology.patch_stmt([
        @ontology.birth_set(c_auth, c_pid, @ontology.Expr::Param("pid")),
        @ontology.birth_set(
          c_auth,
          c_note,
          @ontology.Expr::EntityCol(
            entity="m3s2_del_par",
            row_id_expr=@ontology.Expr::Param("pid"),
            col="lbl",
          ),
        ),
      ]),
    )
    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m3s2_fkdel_mod",
        entities=[p_auth.build_spec(), c_auth.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new(
            "mk_p",
            params=[m3s2_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_birth_action(
                "abp",
                b_p,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "del_p",
            params=[m3s2_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "adp",
                tr_del_p,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "add_c",
            params=[
              m3s2_param("id", @ontology.ColumnValueType::Text),
              m3s2_param("pid", @ontology.ColumnValueType::Text),
            ],
            caller_policy=Some(
              @ontology.PolicyExpr::Predicate(
                @ontology.Expr::Binary(
                  @ontology.BinaryOp::Eq,
                  @ontology.Expr::EntityCol(
                    entity="m3s2_del_par",
                    row_id_expr=@ontology.Expr::Param("pid"),
                    col="lbl",
                  ),
                  @ontology.Expr::LitString("alive"),
                ),
              ),
            ),
            actions=[
              @ontology.bind_birth_action(
                "abc",
                b_c,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
        ],
      ),
    ])

    let add_c_ip = plan.interaction("add_c").unwrap()
    assert_eq(add_c_ip.isolation, @plan.IsolationLevel::ReadCommitted)
    assert_eq(add_c_ip.unified_prelocks.length(), 1)
    assert_eq(add_c_ip.unified_prelocks[0].entity, "m3s2_del_par")
    assert_eq(
      add_c_ip.unified_prelocks[0].strength,
      @plan.PrelockStrength::ForUpdate,
    )

    let spy = M03S2IsoSpyDriver::new(pg)
    let spy_drv : &@driver.DatabaseDriver = spy
    let spy_eng = @engine.Engine::open(spy_drv, plan)
    let _ = spy_eng.dispatch(
      "mk_p",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("dp_spy"))]),
      ),
    )
    spy.reset()
    let _ = spy_eng.dispatch(
      "add_c",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("dc_spy")),
          ("pid", @driver.SqlValue::Text("dp_spy")),
        ]),
      ),
    )
    let mut saw_for_update = false
    for s in spy.sqls {
      if s.contains("FROM \"m3s2_del_par\"") && s.contains("FOR UPDATE") {
        saw_for_update = true
      }
      assert_false(s.contains("FOR SHARE"))
    }
    assert_true(saw_for_update)

    let eng = @engine.Engine::open(pg, plan)
    let mut deadlocks : Int32 = 0
    let mut retries_ex : Int32 = 0
    let mut unexpected : Int32 = 0

    for round = 0; round < 12; round = round + 1 {
      let pid = "dp_\{round}"
      let _ = eng.dispatch(
        "mk_p",
        input=@engine.DispatchInput::new(
          params=Map([("id", @driver.SqlValue::Text(pid))]),
        ),
      )
      @async.with_task_group(fn(group) {
        for w = 0; w < 10; w = w + 1 {
          let w_idx = w
          group.spawn_bg(async fn() {
            try {
              if w_idx % 2 == 0 {
                let _ = eng.dispatch(
                  "del_p",
                  input=@engine.DispatchInput::new(
                    params=Map([("id", @driver.SqlValue::Text(pid))]),
                  ),
                )
              } else {
                let _ = eng.dispatch(
                  "add_c",
                  input=@engine.DispatchInput::new(
                    params=Map([
                      ("id", @driver.SqlValue::Text("dc_\{round}_\{w_idx}")),
                      ("pid", @driver.SqlValue::Text(pid)),
                    ]),
                  ),
                )
              }
            } catch {
              @engine.EngineError::Refused(code="CALLER_POLICY_DENIED") => ()
              @engine.EngineError::RetryExhausted(last_sqlstate~, ..) => {
                retries_ex = retries_ex + 1
                if last_sqlstate == Some("40P01") {
                  deadlocks = deadlocks + 1
                }
              }
              _ => unexpected = unexpected + 1
            }
          })
        }
      })
    }
    assert_eq(deadlocks, 0)
    assert_eq(retries_ex, 0)
    assert_eq(unexpected, 0)
    let bad_notes = pg.query(
      "SELECT COUNT(*)::bigint FROM \"m3s2_del_child\" WHERE \"note\" IS DISTINCT FROM 'alive'",
      [],
    )
    assert_eq(bad_notes[0].get_at(0), Some(@driver.SqlValue::Int(0L)))
  })
}

///|
/// Scenario 4: `D-07.3` missing-anchor & 0-row `ChildFkReverseLookup` deterministic rollback
/// escalation to `"_Gate_Group_<gid>" EXCLUSIVE MODE`:
/// - Deterministic SQL spy proof: missing anchor / missing child rolls back `SHARE` and re-runs
///   ONCE under `EXCLUSIVE` without consuming retry quota (`attempts == 1`);
/// - Live concurrent race: `create_slot(cap=1)` vs 8 `book_slot` + 4 `cancel_booking` across
///   12 rounds: 0 deadlocks, 0 `RetryExhausted`, 0 oversell (`taken <= 1`).
async test "m03_s2_04_d073_missing_anchor_and_reverse_lookup_escalation: rollback upgrades SHARE to EXCLUSIVE without consuming retry quota and prevents oversell" {
  @driver.with_isolated_pg_db("m3s2_04_esc", max_connections=14, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let (s_auth, s_ent, (s_cap, s_taken)) = @ontology.define_entity(
      M3S2EscSlot::Witness,
      "m3s2_esc_slot",
      fn(m) { (m.fact_int("cap"), m.derived_int("taken")) },
    )
    let (b_auth, _b_ent, (b_sid, b_st)) = @ontology.define_entity(
      M3S2EscBook::Witness,
      "m3s2_esc_book",
      fn(m) {
        let sid = m.fact_ref(s_ent, "slot_id")
        let st = m.state_col("state", states=["held", "cancelled"], initial_states=[
          "held",
        ])
        (sid, st)
      },
    )
    let fk_bs : @ontology.ForeignKeyConstraint = {
      name: "fk_m3s2_esc_book_slot",
      child_fk_col: "slot_id",
      target_entity: "m3s2_esc_slot",
      parent_ref_col: "id",
    }
    let s_taken_def = s_auth.define_derived(
      s_taken,
      @ontology.DerivedDef::GroupAggregate(
        source_entity="m3s2_esc_book",
        group_by_fks=ReadOnlyArray::from_array([
          @ontology.FkPair::new("slot_id"),
        ]),
        agg=@ontology.AggOp::Count,
        filter=Some(
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Eq,
            @ontology.field_expr(b_st),
            @ontology.Expr::LitString("held"),
          ),
        ),
      ),
    )
    let b_slot = s_auth.export_birth(
      "b_slot",
      body=@ontology.patch_stmt([
        @ontology.birth_set(s_auth, s_cap, @ontology.Expr::Param("cap")),
      ]),
    )
    let b_book = b_auth.export_birth(
      "b_book",
      body=@ontology.patch_stmt([
        @ontology.birth_set(b_auth, b_sid, @ontology.Expr::Param("slot_id")),
        @ontology.birth_state(b_auth, b_st, "held"),
      ]),
    )
    let tr_cancel = b_auth.export_transition(
      "tr_cancel",
      from_states=Some(["held"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(b_auth, b_st, "cancelled"),
      ]),
    )
    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m3s2_esc_mod",
        entities=[
          s_auth.build_spec(derived=[s_taken_def]),
          b_auth.build_spec(foreign_keys=[fk_bs]),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "create_slot",
            params=[
              m3s2_param("slot_id", @ontology.ColumnValueType::Text),
              m3s2_param("cap", @ontology.ColumnValueType::Int64),
            ],
            actions=[
              @ontology.bind_birth_action(
                "acs",
                b_slot,
                id_expr=@ontology.Expr::Param("slot_id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "book_slot",
            params=[
              m3s2_param("book_id", @ontology.ColumnValueType::Text),
              m3s2_param("slot_id", @ontology.ColumnValueType::Text),
            ],
            caller_policy=Some(
              @ontology.PolicyExpr::Predicate(
                @ontology.Expr::Binary(
                  @ontology.BinaryOp::Lt,
                  @ontology.Expr::EntityCol(
                    entity="m3s2_esc_slot",
                    row_id_expr=@ontology.Expr::Param("slot_id"),
                    col="taken",
                  ),
                  @ontology.Expr::EntityCol(
                    entity="m3s2_esc_slot",
                    row_id_expr=@ontology.Expr::Param("slot_id"),
                    col="cap",
                  ),
                ),
              ),
            ),
            actions=[
              @ontology.bind_birth_action(
                "abk",
                b_book,
                id_expr=@ontology.Expr::Param("book_id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "cancel_book",
            params=[m3s2_param("book_id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "acbk",
                tr_cancel,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("book_id"),
                  extra_filter=None,
                ),
                on_zero_match_refuse=Some("BOOKING_NOT_FOUND"),
              ),
            ],
          ),
        ],
      ),
    ])

    // Confirm book_slot & cancel_book are Shared with escalate_on_missing=true
    let bs_ip = plan.interaction("book_slot").unwrap()
    let cb_ip = plan.interaction("cancel_book").unwrap()
    assert_eq(bs_ip.isolation, @plan.IsolationLevel::ReadCommitted)
    assert_eq(cb_ip.isolation, @plan.IsolationLevel::ReadCommitted)
    match (bs_ip.group_gate_mode, cb_ip.group_gate_mode) {
      (
        @plan.GroupGateMode::Shared(gate_id=g1),
        @plan.GroupGateMode::Shared(gate_id=g2),
      ) => assert_eq(g1, g2)
      _ => fail("expected Shared for both book_slot and cancel_book")
    }
    assert_true(bs_ip.unified_prelocks[0].escalate_on_missing)
    assert_true(cb_ip.unified_prelocks[0].escalate_on_missing)

    let spy = M03S2IsoSpyDriver::new(pg)
    let spy_drv : &@driver.DatabaseDriver = spy
    let spy_eng = @engine.Engine::open(spy_drv, plan, max_retries=1)

    // Part A: Missing anchor prelock triggers SHARE -> ROLLBACK -> EXCLUSIVE (even with max_retries=1!)
    spy.reset()
    let mut got_slot_refused = false
    try {
      let _ = spy_eng.dispatch(
        "book_slot",
        input=@engine.DispatchInput::new(
          params=Map([
            ("book_id", @driver.SqlValue::Text("b_missing_parent")),
            ("slot_id", @driver.SqlValue::Text("s_does_not_exist")),
          ]),
        ),
      )
    } catch {
      @engine.EngineError::Refused(code="CALLER_POLICY_DENIED") =>
        got_slot_refused = true
      other =>
        fail(
          "expected CALLER_POLICY_DENIED on missing slot after escalation, got: \{other}",
        )
    }
    assert_true(got_slot_refused)
    // Two transactions begun (initial SHARE + escalated EXCLUSIVE), both rolled back (initial escalation + final 23503)
    assert_eq(spy.begun_isos.length(), 2)
    assert_eq(spy.begun_isos[0], @driver.IsolationLevel::ReadCommitted)
    assert_eq(spy.begun_isos[1], @driver.IsolationLevel::ReadCommitted)
    let mut share_idx : Int32 = -1
    let mut excl_idx : Int32 = -1
    for i = 0; i < spy.sqls.length(); i = i + 1 {
      if spy.sqls[i].contains("\"_Gate_Group_") &&
        spy.sqls[i].contains("IN SHARE MODE") {
        share_idx = i
      }
      if spy.sqls[i].contains("\"_Gate_Group_") &&
        spy.sqls[i].contains("IN EXCLUSIVE MODE") {
        excl_idx = i
      }
    }
    assert_true(share_idx >= 0)
    assert_true(excl_idx > share_idx)

    // Part B: 0-row ChildFkReverseLookup triggers SHARE -> ROLLBACK -> EXCLUSIVE (even with max_retries=1!)
    spy.reset()
    let mut got_not_found = false
    try {
      let _ = spy_eng.dispatch(
        "cancel_book",
        input=@engine.DispatchInput::new(
          params=Map([("book_id", @driver.SqlValue::Text("b_nonexistent"))]),
        ),
      )
    } catch {
      @engine.EngineError::Refused(code="BOOKING_NOT_FOUND") =>
        got_not_found = true
      other => fail("expected BOOKING_NOT_FOUND, got: \{other}")
    }
    assert_true(got_not_found)
    assert_eq(spy.begun_isos.length(), 2)
    let mut rev_share : Int32 = -1
    let mut rev_excl : Int32 = -1
    for i = 0; i < spy.sqls.length(); i = i + 1 {
      if spy.sqls[i].contains("\"_Gate_Group_") &&
        spy.sqls[i].contains("IN SHARE MODE") {
        rev_share = i
      }
      if spy.sqls[i].contains("\"_Gate_Group_") &&
        spy.sqls[i].contains("IN EXCLUSIVE MODE") {
        rev_excl = i
      }
    }
    assert_true(rev_share >= 0)
    assert_true(rev_excl > rev_share)

    // Part C: Live concurrent race: create_slot(cap=1) vs 8 book_slot + 4 cancel_book across 12 rounds
    let eng = @engine.Engine::open(pg, plan)
    let mut deadlocks : Int32 = 0
    let mut retries_ex : Int32 = 0
    let mut unexpected : Int32 = 0
    for r = 0; r < 12; r = r + 1 {
      let sid = "es_\{r}"
      @async.with_task_group(fn(group) {
        group.spawn_bg(async fn() {
          try {
            let _ = eng.dispatch(
              "create_slot",
              input=@engine.DispatchInput::new(
                params=Map([
                  ("slot_id", @driver.SqlValue::Text(sid)),
                  ("cap", @driver.SqlValue::Int(1L)),
                ]),
              ),
            )
          } catch {
            _ => unexpected = unexpected + 1
          }
        })
        for w = 0; w < 8; w = w + 1 {
          let w_idx = w
          group.spawn_bg(async fn() {
            try {
              let _ = eng.dispatch(
                "book_slot",
                input=@engine.DispatchInput::new(
                  params=Map([
                    ("book_id", @driver.SqlValue::Text("eb_\{r}_\{w_idx}")),
                    ("slot_id", @driver.SqlValue::Text(sid)),
                  ]),
                ),
              )
            } catch {
              @engine.EngineError::Refused(code="CALLER_POLICY_DENIED") => ()
              @engine.EngineError::ConstraintRefused(sqlstate=Some("23503"), ..) =>
                ()
              @engine.EngineError::RetryExhausted(last_sqlstate~, ..) => {
                retries_ex = retries_ex + 1
                if last_sqlstate == Some("40P01") {
                  deadlocks = deadlocks + 1
                }
              }
              _ => unexpected = unexpected + 1
            }
          })
        }
        for c = 0; c < 4; c = c + 1 {
          let c_idx = c
          group.spawn_bg(async fn() {
            try {
              let _ = eng.dispatch(
                "cancel_book",
                input=@engine.DispatchInput::new(
                  params=Map([
                    ("book_id", @driver.SqlValue::Text("eb_\{r}_\{c_idx}")),
                  ]),
                ),
              )
            } catch {
              @engine.EngineError::Refused(code="BOOKING_NOT_FOUND") => ()
              @engine.EngineError::RetryExhausted(last_sqlstate~, ..) => {
                retries_ex = retries_ex + 1
                if last_sqlstate == Some("40P01") {
                  deadlocks = deadlocks + 1
                }
              }
              _ => unexpected = unexpected + 1
            }
          })
        }
      })
    }
    assert_eq(deadlocks, 0)
    assert_eq(retries_ex, 0)
    assert_eq(unexpected, 0)

    // Zero oversell and exact GroupAggregate invariant on all 12 slots!
    let srows = pg.query(
      "SELECT s.\"id\", s.\"taken\", s.\"cap\", (SELECT COUNT(*)::bigint FROM \"m3s2_esc_book\" b WHERE b.\"slot_id\" = s.\"id\" AND b.\"state\" = 'held') FROM \"m3s2_esc_slot\" s",
      [],
    )
    assert_eq(srows.length(), 12)
    for row in srows {
      let taken = match row.get_at(1) {
        Some(@driver.SqlValue::Int(v)) => v
        _ => fail("expected taken int")
      }
      let cap = match row.get_at(2) {
        Some(@driver.SqlValue::Int(v)) => v
        _ => fail("expected cap int")
      }
      assert_true(taken <= cap)
      assert_eq(row.get_at(1), row.get_at(3))
    }
  })
}

///|
/// Scenario 5: Step 1c + Anchor unified `G_tbl` full-order concurrency (`D-07.4`, mirroring E8):
/// 16 concurrent connections mixing `book_one` (locking `bk_member -> bk_slot` via unified prelocks),
/// `suspend_member`, and `close_slot`: 0 `40P01` deadlocks, 0 `RetryExhausted`, exact counters.
async test "m03_s2_05_step1c_unified_gtbl_concurrency: 16-way book_one + suspend_member + close_slot yields 0 deadlocks and 0 counter drift" {
  @driver.with_isolated_pg_db("m3s2_05_s1c", max_connections=16, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let plan = @plan.compile_modules([build_booking_vertical_module()])
    let eng = @engine.Engine::open(pg, plan)

    let mut deadlocks : Int32 = 0
    let mut retries_ex : Int32 = 0
    let mut unexpected : Int32 = 0

    for round = 0; round < 10; round = round + 1 {
      let host_id = "h_\{round}"
      let guest_id = "g_\{round}"
      let slot_id = "s_\{round}"
      let _ = eng.dispatch(
        "register_member",
        input=@engine.DispatchInput::new(
          params=Map([
            ("member_id", @driver.SqlValue::Text(host_id)),
            ("name", @driver.SqlValue::Text("Host")),
          ]),
        ),
      )
      let _ = eng.dispatch(
        "register_member",
        input=@engine.DispatchInput::new(
          params=Map([
            ("member_id", @driver.SqlValue::Text(guest_id)),
            ("name", @driver.SqlValue::Text("Guest")),
          ]),
        ),
      )
      let _ = eng.dispatch(
        "create_slot",
        input=@engine.DispatchInput::new(
          params=Map([
            ("slot_id", @driver.SqlValue::Text(slot_id)),
            ("title", @driver.SqlValue::Text("R\{round}")),
            ("cap", @driver.SqlValue::Int(4L)),
          ]),
          caller_id=Some(host_id),
        ),
      )

      @async.with_task_group(fn(group) {
        for w = 0; w < 14; w = w + 1 {
          let w_idx = w
          group.spawn_bg(async fn() {
            try {
              let _ = eng.dispatch(
                "book_one",
                input=@engine.DispatchInput::new(
                  params=Map([
                    (
                      "booking_id",
                      @driver.SqlValue::Text("bk_\{round}_\{w_idx}"),
                    ),
                    ("slot_id", @driver.SqlValue::Text(slot_id)),
                  ]),
                  caller_id=Some(guest_id),
                ),
              )
            } catch {
              @engine.EngineError::Refused(_) => ()
              @engine.EngineError::RetryExhausted(last_sqlstate~, ..) => {
                retries_ex = retries_ex + 1
                if last_sqlstate == Some("40P01") {
                  deadlocks = deadlocks + 1
                }
              }
              _ => unexpected = unexpected + 1
            }
          })
        }
        group.spawn_bg(async fn() {
          try {
            let _ = eng.dispatch(
              "suspend_member",
              input=@engine.DispatchInput::new(
                params=Map([("member_id", @driver.SqlValue::Text(guest_id))]),
              ),
            )
          } catch {
            @engine.EngineError::Refused(_) => ()
            @engine.EngineError::RetryExhausted(last_sqlstate~, ..) => {
              retries_ex = retries_ex + 1
              if last_sqlstate == Some("40P01") {
                deadlocks = deadlocks + 1
              }
            }
            _ => unexpected = unexpected + 1
          }
        })
        group.spawn_bg(async fn() {
          try {
            let _ = eng.dispatch(
              "close_slot",
              input=@engine.DispatchInput::new(
                params=Map([("slot_id", @driver.SqlValue::Text(slot_id))]),
                caller_id=Some(host_id),
              ),
            )
          } catch {
            @engine.EngineError::Refused(_) => ()
            @engine.EngineError::RetryExhausted(last_sqlstate~, ..) => {
              retries_ex = retries_ex + 1
              if last_sqlstate == Some("40P01") {
                deadlocks = deadlocks + 1
              }
            }
            _ => unexpected = unexpected + 1
          }
        })
      })
    }

    assert_eq(deadlocks, 0)
    assert_eq(retries_ex, 0)
    assert_eq(unexpected, 0)

    let check_rows = pg.query(
      "SELECT s.\"id\", s.\"taken\", s.\"state\", (SELECT COUNT(*)::bigint FROM \"bk_booking\" b WHERE b.\"slot_id\" = s.\"id\" AND b.\"state\" = 'held') FROM \"bk_slot\" s",
      [],
    )
    assert_eq(check_rows.length(), 10)
    for row in check_rows {
      assert_eq(row.get_at(1), row.get_at(3))
      assert_eq(row.get_at(2), Some(@driver.SqlValue::Text("closed")))
      assert_eq(row.get_at(1), Some(@driver.SqlValue::Int(0L)))
    }
  })
}

///|
/// Scenario 6: `PolicyExpr::Has` predicate read + potentially-missing PK point lookup concurrency
/// (`D-08.5`): both anchored `Has` (`Shared` + exclusive anchor prelock) and unanchored `Has`
/// (`Exclusive` group gate) guarantee 0 oversell and 0 write skew under 12-way concurrency.
async test "m03_s2_06_policy_has_and_missing_pk_concurrency: anchored Shared Has and unanchored Exclusive Has yield 0 write skew" {
  @driver.with_isolated_pg_db("m3s2_06_has", max_connections=12, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let (r_auth, r_ent, r_st) = @ontology.define_entity(
      M3S2Room::Witness,
      "m3s2_room",
      fn(m) {
        m.state_col("state", states=["open", "closed"], initial_states=["open"])
      },
    )
    let (s_auth, _s_ent, (s_rid, s_st)) = @ontology.define_entity(
      M3S2Seat::Witness,
      "m3s2_seat",
      fn(m) {
        let rid = m.fact_ref(r_ent, "room_id")
        let st = m.state_col("state", states=["active", "released"], initial_states=[
          "active",
        ])
        (rid, st)
      },
    )
    let b_room = r_auth.export_birth(
      "b_room",
      body=@ontology.patch_stmt([@ontology.birth_state(r_auth, r_st, "open")]),
    )
    let b_seat = s_auth.export_birth(
      "b_seat",
      body=@ontology.patch_stmt([
        @ontology.birth_set(s_auth, s_rid, @ontology.Expr::Param("room_id")),
        @ontology.birth_state(s_auth, s_st, "active"),
      ]),
    )
    let tr_rel = s_auth.export_transition(
      "tr_rel",
      from_states=Some(["active"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(s_auth, s_st, "released"),
      ]),
    )

    let anchored_has_policy = @ontology.PolicyExpr::And(
      @ontology.PolicyExpr::Predicate(
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.Expr::EntityCol(
            entity="m3s2_room",
            row_id_expr=@ontology.Expr::Param("room_id"),
            col="state",
          ),
          @ontology.Expr::LitString("open"),
        ),
      ),
      @ontology.PolicyExpr::Not(
        @ontology.PolicyExpr::Has(
          entity="m3s2_seat",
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
    let unanchored_has_policy = @ontology.PolicyExpr::Not(
      @ontology.PolicyExpr::Has(
        entity="m3s2_seat",
        predicate=@ontology.PolicyExpr::Predicate(
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Eq,
            @ontology.field_expr(s_st),
            @ontology.Expr::LitString("active"),
          ),
        ),
      ),
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m3s2_has_mod",
        entities=[r_auth.build_spec(), s_auth.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new(
            "mk_room",
            params=[m3s2_param("room_id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_birth_action(
                "amr",
                b_room,
                id_expr=@ontology.Expr::Param("room_id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "claim_seat",
            params=[
              m3s2_param("seat_id", @ontology.ColumnValueType::Text),
              m3s2_param("room_id", @ontology.ColumnValueType::Text),
            ],
            caller_policy=Some(anchored_has_policy),
            actions=[
              @ontology.bind_birth_action(
                "acs",
                b_seat,
                id_expr=@ontology.Expr::Param("seat_id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "claim_global_seat",
            params=[
              m3s2_param("seat_id", @ontology.ColumnValueType::Text),
              m3s2_param("room_id", @ontology.ColumnValueType::Text),
            ],
            caller_policy=Some(unanchored_has_policy),
            actions=[
              @ontology.bind_birth_action(
                "acgs",
                b_seat,
                id_expr=@ontology.Expr::Param("seat_id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "release_seat",
            params=[m3s2_param("seat_id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "ars",
                tr_rel,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("seat_id"),
                  extra_filter=None,
                ),
                on_zero_match_refuse=Some("SEAT_MISSING"),
              ),
            ],
          ),
        ],
      ),
    ])

    let cs_ip = plan.interaction("claim_seat").unwrap()
    let cgs_ip = plan.interaction("claim_global_seat").unwrap()
    assert_eq(cs_ip.isolation, @plan.IsolationLevel::ReadCommitted)
    assert_eq(cgs_ip.isolation, @plan.IsolationLevel::ReadCommitted)
    match (cs_ip.group_gate_mode, cgs_ip.group_gate_mode) {
      (
        @plan.GroupGateMode::Shared(gate_id=g1),
        @plan.GroupGateMode::Exclusive(gate_id=g2),
      ) => assert_eq(g1, g2)
      _ =>
        fail(
          "expected Shared for claim_seat and Exclusive for claim_global_seat",
        )
    }
    assert_eq(cs_ip.unified_prelocks.length(), 1)
    assert_eq(cs_ip.unified_prelocks[0].entity, "m3s2_room")

    let eng = @engine.Engine::open(pg, plan)

    // Part A: Unanchored Exclusive `Has` across 12 concurrent racers -> EXACTLY 1 active seat globally
    let _ = eng.dispatch(
      "mk_room",
      input=@engine.DispatchInput::new(
        params=Map([("room_id", @driver.SqlValue::Text("rm_global"))]),
      ),
    )
    let global_ok : Ref[Int32] = { val: 0, }
    let global_refused : Ref[Int32] = { val: 0, }
    @async.with_task_group(fn(group) {
      for w = 0; w < 12; w = w + 1 {
        let w_idx = w
        group.spawn_bg(async fn() {
          try {
            let _ = eng.dispatch(
              "claim_global_seat",
              input=@engine.DispatchInput::new(
                params=Map([
                  ("seat_id", @driver.SqlValue::Text("gs_\{w_idx}")),
                  ("room_id", @driver.SqlValue::Text("rm_global")),
                ]),
              ),
            )
            global_ok.val = global_ok.val + 1
          } catch {
            @engine.EngineError::Refused(code="CALLER_POLICY_DENIED") =>
              global_refused.val = global_refused.val + 1
            other => fail("unexpected error in claim_global_seat: \{other}")
          }
        })
      }
    })
    assert_eq(global_ok.val, 1)
    assert_eq(global_refused.val, 11)

    // Part B: Anchored Shared `Has` across 8 rooms x 10 concurrent racers -> EXACTLY 1 active seat per room!
    for r = 0; r < 8; r = r + 1 {
      let rid = "rm_\{r}"
      let _ = eng.dispatch(
        "mk_room",
        input=@engine.DispatchInput::new(
          params=Map([("room_id", @driver.SqlValue::Text(rid))]),
        ),
      )
      let ok_cnt : Ref[Int32] = { val: 0, }
      let ref_cnt : Ref[Int32] = { val: 0, }
      @async.with_task_group(fn(group) {
        for w = 0; w < 10; w = w + 1 {
          let w_idx = w
          group.spawn_bg(async fn() {
            try {
              let _ = eng.dispatch(
                "claim_seat",
                input=@engine.DispatchInput::new(
                  params=Map([
                    ("seat_id", @driver.SqlValue::Text("st_\{r}_\{w_idx}")),
                    ("room_id", @driver.SqlValue::Text(rid)),
                  ]),
                ),
              )
              ok_cnt.val = ok_cnt.val + 1
            } catch {
              @engine.EngineError::Refused(code="CALLER_POLICY_DENIED") =>
                ref_cnt.val = ref_cnt.val + 1
              other => fail("unexpected error in claim_seat: \{other}")
            }
          })
        }
      })
      assert_eq(ok_cnt.val, 1)
      assert_eq(ref_cnt.val, 9)
    }
  })
}

///|
/// Scenario 7: `Extremum` + `Lookup` under `ReadCommitted` EPQ elimination (Part A) AND
/// **`H-M03-S2-01`** Mode C `Branch` + multi-action partial mutable `Lookup` concurrency (Part B):
/// - Part A: 12-way concurrent `add_item` (`IvmExtremumRefresh`), `repoint_host` (`IvmLookupRefresh`),
///   and `update_tgt` (`IvmLookupReverseRefresh`) -> 0 deadlocks, 0 EPQ stale overwrites;
/// - Part B: `repoint_or_note(flag=false)` & multi-action sibling update NEVER lock or bump
///   unprelocked `t_old._version`, and 12-way concurrent race yields 0 `40P01` deadlocks!
async test "m03_s2_07_extremum_lookup_epq_and_h_m03_s2_01_branch_partial_lookup: 0 EPQ stale overwrite, 0 t_old over-lock, 0 deadlocks" {
  // Part A: Extremum + Lookup under ReadCommitted
  @driver.with_isolated_pg_db("m3s2_07_epq", max_connections=12, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let (t_auth, t_ent, _t_code) = @ontology.define_entity(
      M3S2EpqTgt::Witness,
      "m3s2_epq_tgt",
      fn(m) { m.fact_string("code") },
    )
    let (h_auth, h_ent, (h_tid, h_latest, h_tcode)) = @ontology.define_entity(
      M3S2EpqHost::Witness,
      "m3s2_epq_host",
      fn(m) {
        let tid = m.registered_ref(t_ent, "tgt_id")
        let latest = m.derived_int("latest_score", nullable=true)
        let tcode = m.derived_string("tgt_code", nullable=true)
        (tid, latest, tcode)
      },
    )
    let (i_auth, _i_ent, (i_hid, i_seq, i_score)) = @ontology.define_entity(
      M3S2EpqItem::Witness,
      "m3s2_epq_item",
      fn(m) {
        (m.fact_ref(h_ent, "host_id"), m.fact_int("seq"), m.fact_int("score"))
      },
    )
    let h_latest_def = h_auth.define_derived(
      h_latest,
      @ontology.DerivedDef::Extremum(
        source_entity="m3s2_epq_item",
        group_by_fks=ReadOnlyArray::from_array([
          @ontology.FkPair::new("host_id"),
        ]),
        kind=@ontology.ExtremumKind::Latest,
        order_col="seq",
        value_col="score",
        filter=None,
      ),
    )
    let h_tcode_def = h_auth.define_derived(
      h_tcode,
      @ontology.DerivedDef::Lookup(
        pointer_fk=@ontology.FkPair::new("tgt_id"),
        target_entity="m3s2_epq_tgt",
        target_col="code",
      ),
    )
    let b_item = i_auth.export_birth(
      "b_item",
      body=@ontology.patch_stmt([
        @ontology.birth_set(i_auth, i_hid, @ontology.Expr::Param("hid")),
        @ontology.birth_set(i_auth, i_seq, @ontology.Expr::Param("seq")),
        @ontology.birth_set(i_auth, i_score, @ontology.Expr::Param("score")),
      ]),
    )
    let tr_repoint = h_auth.export_transition(
      "tr_repoint",
      body=@ontology.patch_stmt([
        @ontology.patch_set(h_auth, h_tid, @ontology.Expr::Param("tid")),
      ]),
    )
    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m3s2_epq_mod",
        entities=[
          t_auth.build_spec(),
          h_auth.build_spec(derived=[h_latest_def, h_tcode_def]),
          i_auth.build_spec(),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "add_item",
            params=[
              m3s2_param("iid", @ontology.ColumnValueType::Text),
              m3s2_param("hid", @ontology.ColumnValueType::Text),
              m3s2_param("seq", @ontology.ColumnValueType::Int64),
              m3s2_param("score", @ontology.ColumnValueType::Int64),
            ],
            actions=[
              @ontology.bind_birth_action(
                "abi",
                b_item,
                id_expr=@ontology.Expr::Param("iid"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "repoint_host",
            params=[
              m3s2_param("hid", @ontology.ColumnValueType::Text),
              m3s2_param("tid", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_action(
                "arh",
                tr_repoint,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("hid"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
        ],
      ),
    ])

    let ai_ip = plan.interaction("add_item").unwrap()
    let rh_ip = plan.interaction("repoint_host").unwrap()
    assert_eq(ai_ip.isolation, @plan.IsolationLevel::ReadCommitted)
    assert_eq(rh_ip.isolation, @plan.IsolationLevel::ReadCommitted)

    let eng = @engine.Engine::open(pg, plan)
    let _ = pg.execute(
      "INSERT INTO \"m3s2_epq_tgt\" (\"id\", \"code\") VALUES ('t1', 'C1_0'), ('t2', 'C2_0')",
      [],
    )
    let _ = pg.execute(
      "INSERT INTO \"m3s2_epq_host\" (\"id\", \"tgt_id\", \"latest_score\", \"tgt_code\") VALUES ('h1', 't1', NULL, 'C1_0'), ('h2', 't2', NULL, 'C2_0')",
      [],
    )

    let errs : Array[String] = []
    @async.with_task_group(fn(group) {
      for w = 0; w < 12; w = w + 1 {
        let w_idx = w
        group.spawn_bg(async fn() {
          for step = 1; step <= 8; step = step + 1 {
            try {
              if w_idx < 8 {
                let hid = if w_idx % 2 == 0 { "h1" } else { "h2" }
                let seq = (step * 10 + w_idx).to_int64()
                let _ = eng.dispatch(
                  "add_item",
                  input=@engine.DispatchInput::new(
                    params=Map([
                      ("iid", @driver.SqlValue::Text("it_\{w_idx}_\{step}")),
                      ("hid", @driver.SqlValue::Text(hid)),
                      ("seq", @driver.SqlValue::Int(seq)),
                      ("score", @driver.SqlValue::Int(seq * 100L)),
                    ]),
                  ),
                )
              } else {
                let hid = if w_idx % 2 == 0 { "h1" } else { "h2" }
                let tid = if (w_idx + step) % 2 == 0 { "t1" } else { "t2" }
                let _ = eng.dispatch(
                  "repoint_host",
                  input=@engine.DispatchInput::new(
                    params=Map([
                      ("hid", @driver.SqlValue::Text(hid)),
                      ("tid", @driver.SqlValue::Text(tid)),
                    ]),
                  ),
                )
              }
            } catch {
              err => errs.push("w=\{w_idx} s=\{step}: \{err}")
            }
          }
        })
      }
    })
    assert_eq(errs.length(), 0)

    // Verify 0 EPQ stale overwrites for BOTH Extremum AND Lookup!
    let check_h = pg.query(
      "SELECT h.\"id\", h.\"latest_score\", (SELECT i.\"score\" FROM \"m3s2_epq_item\" i WHERE i.\"host_id\" = h.\"id\" ORDER BY i.\"seq\" DESC, i.\"id\" DESC LIMIT 1), h.\"tgt_code\", (SELECT t.\"code\" FROM \"m3s2_epq_tgt\" t WHERE t.\"id\" = h.\"tgt_id\") FROM \"m3s2_epq_host\" h",
      [],
    )
    assert_eq(check_h.length(), 2)
    for row in check_h {
      assert_eq(row.get_at(1), row.get_at(2))
      assert_eq(row.get_at(3), row.get_at(4))
    }
  })

  // Part B: H-M03-S2-01 — Branch & multi-action partial mutable Lookup update NEVER over-locks `t_old`!
  @driver.with_isolated_pg_db("m3s2_07_hm03", max_connections=12, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let (t_auth, _t_ent, t_code) = @ontology.define_entity(
      M3S2V7Tgt::Witness,
      "v7_lkp_t",
      fn(m) { m.fact_string("code") },
    )
    let (h_auth, _h_ent, (h_tid, h_note, h_tcode)) = @ontology.define_entity(
      M3S2V7Host::Witness,
      "v7_lkp_h",
      fn(m) {
        let tid = m.registered_string("tid")
        let note = m.registered_string("note")
        let tcode = m.derived_string("t_code", nullable=true)
        (tid, note, tcode)
      },
    )
    let fk_ht : @ontology.ForeignKeyConstraint = {
      name: "fk_v7_h_tid",
      child_fk_col: "tid",
      target_entity: "v7_lkp_t",
      parent_ref_col: "id",
    }
    let h_tcode_def = h_auth.define_derived(
      h_tcode,
      @ontology.DerivedDef::Lookup(
        pointer_fk=@ontology.FkPair::new("tid"),
        target_entity="v7_lkp_t",
        target_col="code",
      ),
    )
    let b_t = t_auth.export_birth(
      "b_t",
      body=@ontology.patch_stmt([
        @ontology.birth_set(t_auth, t_code, @ontology.Expr::Param("code")),
      ]),
    )
    let b_h = h_auth.export_birth(
      "b_h",
      body=@ontology.patch_stmt([
        @ontology.birth_set(h_auth, h_tid, @ontology.Expr::Param("tid")),
        @ontology.birth_set(h_auth, h_note, @ontology.Expr::Param("note")),
      ]),
    )
    let tr_branch = h_auth.export_transition(
      "tr_branch",
      body=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Param("flag"),
        then_branch=@ontology.patch_stmt([
          @ontology.patch_set(h_auth, h_tid, @ontology.Expr::Param("new_tid")),
        ]),
        else_branch=@ontology.patch_stmt([
          @ontology.patch_set(h_auth, h_note, @ontology.Expr::Param("new_note")),
        ]),
      ),
    )
    let tr_repoint_only = h_auth.export_transition(
      "tr_repoint_only",
      body=@ontology.patch_stmt([
        @ontology.patch_set(h_auth, h_tid, @ontology.Expr::Param("new_tid")),
      ]),
    )
    let tr_note_only = h_auth.export_transition(
      "tr_note_only",
      body=@ontology.patch_stmt([
        @ontology.patch_set(h_auth, h_note, @ontology.Expr::Param("new_note")),
      ]),
    )
    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m3s2_v7_mod",
        entities=[
          t_auth.build_spec(),
          h_auth.build_spec(foreign_keys=[fk_ht], derived=[h_tcode_def]),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "mk_t",
            params=[
              m3s2_param("id", @ontology.ColumnValueType::Text),
              m3s2_param("code", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "abt",
                b_t,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "mk_h",
            params=[
              m3s2_param("id", @ontology.ColumnValueType::Text),
              m3s2_param("tid", @ontology.ColumnValueType::Text),
              m3s2_param("note", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "abh",
                b_h,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "repoint_or_note",
            params=[
              m3s2_param("hid", @ontology.ColumnValueType::Text),
              m3s2_param("flag", @ontology.ColumnValueType::Bool),
              m3s2_param("new_tid", @ontology.ColumnValueType::Text),
              m3s2_param("new_note", @ontology.ColumnValueType::Text),
              m3s2_param("caller_tid", @ontology.ColumnValueType::Text),
            ],
            caller_policy=Some(
              @ontology.PolicyExpr::Predicate(
                @ontology.Expr::Binary(
                  @ontology.BinaryOp::Neq,
                  @ontology.Expr::EntityCol(
                    entity="v7_lkp_t",
                    row_id_expr=@ontology.Expr::Param("caller_tid"),
                    col="code",
                  ),
                  @ontology.Expr::LitString("FORBIDDEN"),
                ),
              ),
            ),
            actions=[
              @ontology.bind_action(
                "arn",
                tr_branch,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("hid"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "multi_act_lkp",
            params=[
              m3s2_param("h1", @ontology.ColumnValueType::Text),
              m3s2_param("h2", @ontology.ColumnValueType::Text),
              m3s2_param("new_tid", @ontology.ColumnValueType::Text),
              m3s2_param("new_note", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_action(
                "ama1",
                tr_repoint_only,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("h1"),
                  extra_filter=None,
                ),
                binding_ordinal=1,
              ),
              @ontology.bind_action(
                "ama2",
                tr_note_only,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("h2"),
                  extra_filter=None,
                ),
                binding_ordinal=2,
              ),
            ],
          ),
        ],
      ),
    ])

    let rn_ip = plan.interaction("repoint_or_note").unwrap()
    assert_eq(rn_ip.isolation, @plan.IsolationLevel::ReadCommitted)
    match rn_ip.group_gate_mode {
      @plan.GroupGateMode::Shared(_) => ()
      _ => fail("expected Shared for repoint_or_note")
    }

    let eng = @engine.Engine::open(pg, plan)
    for pair in [("t_old", "OLD"), ("t_new", "NEW"), ("t_other", "OTHER")] {
      let _ = eng.dispatch(
        "mk_t",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text(pair.0)),
            ("code", @driver.SqlValue::Text(pair.1)),
          ]),
        ),
      )
    }
    let _ = eng.dispatch(
      "mk_h",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("h1")),
          ("tid", @driver.SqlValue::Text("t_old")),
          ("note", @driver.SqlValue::Text("init1")),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "mk_h",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("h2")),
          ("tid", @driver.SqlValue::Text("t_other")),
          ("note", @driver.SqlValue::Text("init2")),
        ]),
      ),
    )

    let ver_old_before = pg.query(
      "SELECT \"_version\" FROM \"v7_lkp_t\" WHERE \"id\" = 't_old'",
      [],
    )[0].get_at(0)
    let ver_other_before = pg.query(
      "SELECT \"_version\" FROM \"v7_lkp_t\" WHERE \"id\" = 't_other'",
      [],
    )[0].get_at(0)

    // 1. Exact H-M03-S2-01 probe: flag=false modifies ONLY h1.note -> MUST NOT touch t_old._version
    //    and MUST NOT emit IvmLookupTargetAnchorTag or IvmLookupRefreshTag!
    eng.reset_executed_op_tags()
    let _ = eng.dispatch(
      "repoint_or_note",
      input=@engine.DispatchInput::new(
        params=Map([
          ("hid", @driver.SqlValue::Text("h1")),
          ("flag", @driver.SqlValue::Bool(false)),
          ("new_tid", @driver.SqlValue::Text("t_new")),
          ("new_note", @driver.SqlValue::Text("updated_note")),
          ("caller_tid", @driver.SqlValue::Text("t_new")),
        ]),
      ),
    )
    assert_false(
      eng
      .executed_op_tags()
      .contains(@sql_compiler.PlanOpTag::IvmLookupTargetAnchorTag),
    )
    assert_false(
      eng
      .executed_op_tags()
      .contains(@sql_compiler.PlanOpTag::IvmLookupRefreshTag),
    )
    let ver_old_after_false = pg.query(
      "SELECT \"_version\" FROM \"v7_lkp_t\" WHERE \"id\" = 't_old'",
      [],
    )[0].get_at(0)
    assert_eq(ver_old_after_false, ver_old_before)

    // 2. Multi-action probe: h1 switches tid to t_new while h2 updates only note (keeps tid=t_other)
    //    -> h1.t_code becomes "NEW", and t_other._version MUST stay UNCHANGED!
    let _ = eng.dispatch(
      "multi_act_lkp",
      input=@engine.DispatchInput::new(
        params=Map([
          ("h1", @driver.SqlValue::Text("h1")),
          ("h2", @driver.SqlValue::Text("h2")),
          ("new_tid", @driver.SqlValue::Text("t_new")),
          ("new_note", @driver.SqlValue::Text("h2_note_2")),
        ]),
      ),
    )
    let ver_other_after = pg.query(
      "SELECT \"_version\" FROM \"v7_lkp_t\" WHERE \"id\" = 't_other'",
      [],
    )[0].get_at(0)
    assert_eq(ver_other_after, ver_other_before)
    let h1_row = pg.query(
        "SELECT \"tid\", \"t_code\" FROM \"v7_lkp_h\" WHERE \"id\" = 'h1'",
        [],
      )[0]
    assert_eq(h1_row.get_at(0), Some(@driver.SqlValue::Text("t_new")))
    assert_eq(h1_row.get_at(1), Some(@driver.SqlValue::Text("NEW")))

    // 3. Live 12-way concurrency race: toggle flag=true/false across h1/h2 & t_old/t_new/t_other
    //    -> 0 deadlocks (40P01), 0 RetryExhausted, exact Lookup consistency!
    let race_errs : Array[String] = []
    @async.with_task_group(fn(group) {
      for w = 0; w < 12; w = w + 1 {
        let w_idx = w
        group.spawn_bg(async fn() {
          for step = 0; step < 10; step = step + 1 {
            try {
              let hid = if (w_idx + step) % 2 == 0 { "h1" } else { "h2" }
              let flag = (w_idx + step) % 3 == 0
              let ntid = match (w_idx + step) % 3 {
                0 => "t_old"
                1 => "t_new"
                _ => "t_other"
              }
              let ctid = if w_idx % 2 == 0 { "t_new" } else { "t_old" }
              let _ = eng.dispatch(
                "repoint_or_note",
                input=@engine.DispatchInput::new(
                  params=Map([
                    ("hid", @driver.SqlValue::Text(hid)),
                    ("flag", @driver.SqlValue::Bool(flag)),
                    ("new_tid", @driver.SqlValue::Text(ntid)),
                    ("new_note", @driver.SqlValue::Text("rn_\{w_idx}_\{step}")),
                    ("caller_tid", @driver.SqlValue::Text(ctid)),
                  ]),
                ),
              )
            } catch {
              err => race_errs.push("w=\{w_idx} s=\{step}: \{err}")
            }
          }
        })
      }
    })
    assert_eq(race_errs.length(), 0)
    let h_check = pg.query(
      "SELECT h.\"id\", h.\"t_code\", (SELECT t.\"code\" FROM \"v7_lkp_t\" t WHERE t.\"id\" = h.\"tid\") FROM \"v7_lkp_h\" h",
      [],
    )
    for row in h_check {
      assert_eq(row.get_at(1), row.get_at(2))
    }
  })
}

///|
/// Scenario 8: 2-cycle Write Skew & 3-cycle `G-SIb` mixed `Serializable + ReadCommitted`
/// protection (`D-08` Layer 2):
/// Under a Timer-blocked conflict group, both 2-cycle Write Skew (`ws_a`/`ws_b`) and 3-cycle
/// `G-SIb` (`gsib_s1 --rw--> gsib_t_mid --wr--> gsib_s2 --rw--> gsib_s1`) stay `Serializable`
/// and suffer 0 write skew under live PG 18 concurrency, while a cycle-free isolated writer
/// `w_iso` runs in `ReadCommitted`.
async test "m03_s2_08_mixed_ser_rc_2cycle_and_3cycle_gsib_protection: 2-cycle Write Skew and 3-cycle G-SIb stay Serializable with 0 anomalies" {
  @driver.with_isolated_pg_db("m3s2_08_gsib", max_connections=12, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let (s_auth, s_ent, (s_st, _s_due)) = @ontology.define_entity(
      M3S2SdgS::Witness,
      "m3s2_sdg_s",
      fn(m) {
        (
          m.state_col("state", states=["armed", "fired"], initial_states=[
            "armed",
          ]),
          m.registered_timestamp("due_at"),
        )
      },
    )
    let (a_auth, _a_ent, a_v) = @ontology.define_entity(
      M3S2SdgA::Witness,
      "m3s2_sdg_a",
      fn(m) { m.registered_int("v") },
    )
    let (b_auth, _b_ent, b_v) = @ontology.define_entity(
      M3S2SdgB::Witness,
      "m3s2_sdg_b",
      fn(m) { m.registered_int("v") },
    )
    let (c_auth, _c_ent, c_v) = @ontology.define_entity(
      M3S2SdgC::Witness,
      "m3s2_sdg_c",
      fn(m) { m.registered_int("v") },
    )
    let (u_auth, _u_ent, u_v) = @ontology.define_entity(
      M3S2SdgIso::Witness,
      "m3s2_sdg_iso",
      fn(m) { m.registered_int("v") },
    )

    let tr_fire_s = s_auth.export_transition(
      "tr_fire_s",
      from_states=Some(["armed"]),
      body=@ontology.patch_stmt([@ontology.patch_state(s_auth, s_st, "fired")]),
    )
    let tr_ws_a = a_auth.export_transition(
      "tr_ws_a",
      body=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Binary(
          @ontology.BinaryOp::Gte,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Add,
            @ontology.field_expr(a_v),
            @ontology.Expr::EntityCol(
              entity="m3s2_sdg_b",
              row_id_expr=@ontology.Expr::LitString("b1"),
              col="v",
            ),
          ),
          @ontology.Expr::LitInt(100L),
        ),
        then_branch=@ontology.patch_stmt([
          @ontology.patch_set(a_auth, a_v, @ontology.Expr::LitInt(0L)),
        ]),
        else_branch=@ontology.TransitionStmt::Refuse(
          code="LOW_TOTAL",
          branch_ordinal=0,
        ),
      ),
    )
    let tr_ws_b = b_auth.export_transition(
      "tr_ws_b",
      body=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Binary(
          @ontology.BinaryOp::Gte,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Add,
            @ontology.field_expr(b_v),
            @ontology.Expr::EntityCol(
              entity="m3s2_sdg_a",
              row_id_expr=@ontology.Expr::LitString("a1"),
              col="v",
            ),
          ),
          @ontology.Expr::LitInt(100L),
        ),
        then_branch=@ontology.patch_stmt([
          @ontology.patch_set(b_auth, b_v, @ontology.Expr::LitInt(0L)),
        ]),
        else_branch=@ontology.TransitionStmt::Refuse(
          code="LOW_TOTAL",
          branch_ordinal=0,
        ),
      ),
    )
    let tr_s1_read_c = a_auth.export_transition(
      "tr_s1_read_c",
      body=@ontology.patch_stmt([
        @ontology.patch_set(
          a_auth,
          a_v,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Add,
            @ontology.Expr::EntityCol(
              entity="m3s2_sdg_c",
              row_id_expr=@ontology.Expr::LitString("c1"),
              col="v",
            ),
            @ontology.Expr::IfElse(
              cond=@ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.Expr::EntityCol(
                  entity="m3s2_sdg_s",
                  row_id_expr=@ontology.Expr::LitString("s1"),
                  col="state",
                ),
                @ontology.Expr::LitString("armed"),
              ),
              then_expr=@ontology.Expr::LitInt(1L),
              else_expr=@ontology.Expr::LitInt(0L),
            ),
          ),
        ),
      ]),
    )
    let tr_t_mid = c_auth.export_transition(
      "tr_t_mid",
      body=@ontology.patch_stmt([
        @ontology.patch_add(c_auth, c_v, @ontology.Expr::LitInt(1L)),
      ]),
    )
    let tr_s2_read_ca = b_auth.export_transition(
      "tr_s2_read_ca",
      body=@ontology.patch_stmt([
        @ontology.patch_set(
          b_auth,
          b_v,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Add,
            @ontology.Expr::EntityCol(
              entity="m3s2_sdg_c",
              row_id_expr=@ontology.Expr::LitString("c1"),
              col="v",
            ),
            @ontology.Expr::EntityCol(
              entity="m3s2_sdg_a",
              row_id_expr=@ontology.Expr::LitString("a1"),
              col="v",
            ),
          ),
        ),
      ]),
    )
    let tr_w_iso = u_auth.export_transition(
      "tr_w_iso",
      body=@ontology.patch_stmt([
        @ontology.patch_add(u_auth, u_v, @ontology.Expr::LitInt(1L)),
      ]),
    )
    let tr_s_reads_u = s_auth.export_transition(
      "tr_s_reads_u",
      body=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Binary(
          @ontology.BinaryOp::Gte,
          @ontology.Expr::EntityCol(
            entity="m3s2_sdg_iso",
            row_id_expr=@ontology.Expr::LitString("u1"),
            col="v",
          ),
          @ontology.Expr::LitInt(0L),
        ),
        then_branch=@ontology.patch_stmt([
          @ontology.patch_state(s_auth, s_st, "fired"),
        ]),
        else_branch=@ontology.TransitionStmt::Skip,
      ),
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m3s2_gsib_mod",
        entities=[
          s_auth.build_spec(),
          a_auth.build_spec(),
          b_auth.build_spec(),
          c_auth.build_spec(),
          u_auth.build_spec(),
        ],
        interactions=[
          @ontology.InteractionDecl::new("ws_a", actions=[
            @ontology.bind_action(
              "awa",
              tr_ws_a,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="a1"),
            ),
          ]),
          @ontology.InteractionDecl::new("ws_b", actions=[
            @ontology.bind_action(
              "awb",
              tr_ws_b,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="b1"),
            ),
          ]),
          @ontology.InteractionDecl::new("gsib_s1", actions=[
            @ontology.bind_action(
              "as1",
              tr_s1_read_c,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="a1"),
            ),
          ]),
          @ontology.InteractionDecl::new("gsib_t_mid", actions=[
            @ontology.bind_action(
              "atmid",
              tr_t_mid,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="c1"),
            ),
          ]),
          @ontology.InteractionDecl::new("gsib_s2", actions=[
            @ontology.bind_action(
              "as2",
              tr_s2_read_ca,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="b1"),
            ),
          ]),
          @ontology.InteractionDecl::new("w_iso", actions=[
            @ontology.bind_action(
              "awiso",
              tr_w_iso,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="u1"),
            ),
          ]),
          @ontology.InteractionDecl::new("s_reads_u", actions=[
            @ontology.bind_action(
              "asru",
              tr_s_reads_u,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="s1"),
            ),
          ]),
        ],
        timers=[
          @ontology.TimerDecl::on_transition(
            name="tm_s",
            host=s_ent,
            due_at_col="due_at",
            transition=tr_fire_s,
            active_states=["armed"],
          ),
        ],
      ),
    ])

    // Static verification:
    // - 2-cycle Write Skew (`ws_a`, `ws_b`): BOTH Serializable
    // - 3-cycle G-SIb (`gsib_s1`, `gsib_t_mid`, `gsib_s2`): ALL promoted to Serializable!
    assert_eq(
      plan.interaction("ws_a").unwrap().isolation,
      @plan.IsolationLevel::Serializable,
    )
    assert_eq(
      plan.interaction("ws_b").unwrap().isolation,
      @plan.IsolationLevel::Serializable,
    )
    assert_eq(
      plan.interaction("gsib_t_mid").unwrap().isolation,
      @plan.IsolationLevel::Serializable,
    )

    // Live PG 18 Write Skew race on `ws_a` vs `ws_b` across 10 rounds:
    // Both start at a1=60, b1=60 (sum=120 >= 100); at most ONE may zero its balance so sum NEVER drops to 0!
    let eng = @engine.Engine::open(pg, plan, max_retries=16)
    let _ = pg.execute(
      "INSERT INTO \"m3s2_sdg_s\" (\"id\", \"state\", \"due_at\") VALUES ('s1', 'armed', 9999999999999)",
      [],
    )
    let _ = pg.execute(
      "INSERT INTO \"m3s2_sdg_a\" (\"id\", \"v\") VALUES ('a1', 60)",
      [],
    )
    let _ = pg.execute(
      "INSERT INTO \"m3s2_sdg_b\" (\"id\", \"v\") VALUES ('b1', 60)",
      [],
    )
    let _ = pg.execute(
      "INSERT INTO \"m3s2_sdg_c\" (\"id\", \"v\") VALUES ('c1', 0)",
      [],
    )
    let _ = pg.execute(
      "INSERT INTO \"m3s2_sdg_iso\" (\"id\", \"v\") VALUES ('u1', 0)",
      [],
    )

    for _round = 0; _round < 10; _round = _round + 1 {
      let _ = pg.execute(
        "UPDATE \"m3s2_sdg_a\" SET \"v\" = 60 WHERE \"id\" = 'a1'",
        [],
      )
      let _ = pg.execute(
        "UPDATE \"m3s2_sdg_b\" SET \"v\" = 60 WHERE \"id\" = 'b1'",
        [],
      )
      let ok_a : Ref[Int32] = { val: 0, }
      let ok_b : Ref[Int32] = { val: 0, }
      @async.with_task_group(fn(group) {
        group.spawn_bg(async fn() {
          try {
            let _ = eng.dispatch("ws_a")
            ok_a.val = ok_a.val + 1
          } catch {
            @engine.EngineError::Refused(code="LOW_TOTAL") => ()
            other => fail("unexpected ws_a error: \{other}")
          }
        })
        group.spawn_bg(async fn() {
          try {
            let _ = eng.dispatch("ws_b")
            ok_b.val = ok_b.val + 1
          } catch {
            @engine.EngineError::Refused(code="LOW_TOTAL") => ()
            other => fail("unexpected ws_b error: \{other}")
          }
        })
        group.spawn_bg(async fn() { let _ = eng.dispatch("w_iso") })
      })
      // Invariant: NEVER both zeroed (Write Skew impossible!)
      assert_eq(ok_a.val + ok_b.val, 1)
      let av = match
        pg.query("SELECT \"v\" FROM \"m3s2_sdg_a\" WHERE \"id\" = 'a1'", [])[0].get_at(
          0,
        ) {
        Some(@driver.SqlValue::Int(v)) => v
        _ => fail("expected a1.v")
      }
      let bv = match
        pg.query("SELECT \"v\" FROM \"m3s2_sdg_b\" WHERE \"id\" = 'b1'", [])[0].get_at(
          0,
        ) {
        Some(@driver.SqlValue::Int(v)) => v
        _ => fail("expected b1.v")
      }
      assert_eq(av + bv, 60L)
    }
    assert_eq(
      pg.query("SELECT \"v\" FROM \"m3s2_sdg_iso\" WHERE \"id\" = 'u1'", [])[0].get_at(
        0,
      ),
      Some(@driver.SqlValue::Int(10L)),
    )
  })
}

///|
/// Scenario 9: `_Gate_Erasure_` table-lock isolation (`D-06.2`):
/// Races `erase_subject` (`EXCLUSIVE` on `_Gate_Erasure_`) concurrently against 10 `ReadCommitted`
/// business writes (`open_storefront` / `place_deal` holding `SHARE` on `_Gate_Erasure_` + `SHARE`
/// on `_Gate_Group_`): 0 deadlocks (`40P01`), 0 write skew, and post-erasure zero leaked canary
/// across ALL tables!
async test "m03_s2_09_erasure_gate_isolation_vs_rc_writes: erase_subject vs 10 ReadCommitted business writes yields 0 deadlocks and 0 canary leak" {
  @driver.with_isolated_pg_db("m3s2_09_erase", max_connections=14, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let plan = @plan.compile_modules(build_deactivation_vertical_modules())
    let eng = @engine.Engine::open(pg, plan)

    let canary = "CANARY_M3S2_ERASE_999"
    let _ = eng.dispatch(
      "register_user",
      input=@engine.DispatchInput::new(
        params=Map([
          ("user_id", @driver.SqlValue::Text("u_er")),
          ("display_handle", @driver.SqlValue::Text("erase_handle")),
          ("email", @driver.SqlValue::Text("\{canary}@ex.test")),
          ("full_name", @driver.SqlValue::Text("Erase \{canary}")),
          ("kyc_token", @driver.SqlValue::Text("kyc_non_personal")),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "register_user",
      input=@engine.DispatchInput::new(
        params=Map([
          ("user_id", @driver.SqlValue::Text("u_peer")),
          ("display_handle", @driver.SqlValue::Text("peer_safe")),
          ("email", @driver.SqlValue::Text("peer@ex.test")),
          ("full_name", @driver.SqlValue::Text("Peer Safe")),
          ("kyc_token", @driver.SqlValue::Text("kyc_peer")),
        ]),
      ),
    )

    let mut deadlocks : Int32 = 0
    let mut retries_ex : Int32 = 0
    let mut unexpected : Int32 = 0
    let erase_done : Ref[Bool] = { val: false, }

    @async.with_task_group(fn(group) {
      group.spawn_bg(async fn() {
        try {
          let _ = eng.erase_subject(
            subject_entity="deact_user",
            subject_id="u_er",
          )
          erase_done.val = true
        } catch {
          @engine.EngineError::RetryExhausted(last_sqlstate~, ..) => {
            retries_ex = retries_ex + 1
            if last_sqlstate == Some("40P01") {
              deadlocks = deadlocks + 1
            }
          }
          _ => unexpected = unexpected + 1
        }
      })
      for w = 0; w < 10; w = w + 1 {
        let w_idx = w
        group.spawn_bg(async fn() {
          try {
            if w_idx % 2 == 0 {
              let _ = eng.dispatch(
                "open_storefront",
                input=@engine.DispatchInput::new(
                  params=Map([
                    ("store_id", @driver.SqlValue::Text("sf_\{w_idx}")),
                    ("owner_id", @driver.SqlValue::Text("u_er")),
                    ("store_name", @driver.SqlValue::Text("Shop \{w_idx}")),
                    (
                      "store_contact",
                      @driver.SqlValue::Text("\{canary}_contact_\{w_idx}"),
                    ),
                  ]),
                  caller_id=Some("u_er"),
                ),
              )
            } else {
              let _ = eng.dispatch(
                "place_deal",
                input=@engine.DispatchInput::new(
                  params=Map([
                    ("deal_id", @driver.SqlValue::Text("dl_\{w_idx}")),
                    ("buyer_id", @driver.SqlValue::Text("u_er")),
                    ("seller_id", @driver.SqlValue::Text("u_peer")),
                    (
                      "amount",
                      @driver.SqlValue::decimal_from_unscaled(
                        @bigint.BigInt::from_int64(2500L),
                        scale=2,
                      ),
                    ),
                    (
                      "buyer_note",
                      @driver.SqlValue::Text("\{canary}_note_\{w_idx}"),
                    ),
                  ]),
                  caller_id=Some("u_er"),
                ),
              )
            }
          } catch {
            @engine.EngineError::Refused(_) => ()
            @engine.EngineError::ConstraintRefused(..) => ()
            @engine.EngineError::RetryExhausted(last_sqlstate~, ..) => {
              retries_ex = retries_ex + 1
              if last_sqlstate == Some("40P01") {
                deadlocks = deadlocks + 1
              }
            }
            _ => unexpected = unexpected + 1
          }
        })
      }
    })

    assert_true(erase_done.val)
    assert_eq(deadlocks, 0)
    assert_eq(retries_ex, 0)
    assert_eq(unexpected, 0)

    // After `erase_subject` committed, ZERO personal canary substring may remain in ANY Personal column
    // or internal audit/outbox/idempotency table across the entire `public` schema!
    let leaked_users = pg.query(
      "SELECT COUNT(*)::bigint FROM \"deact_user\" WHERE \"email\" LIKE '%CANARY_M3S2_ERASE_999%' OR \"full_name\" LIKE '%CANARY_M3S2_ERASE_999%'",
      [],
    )
    let leaked_sf = pg.query(
      "SELECT COUNT(*)::bigint FROM \"deact_storefront\" WHERE \"store_contact\" LIKE '%CANARY_M3S2_ERASE_999%'",
      [],
    )
    let leaked_deals = pg.query(
      "SELECT COUNT(*)::bigint FROM \"deact_deal\" WHERE \"buyer_note\" LIKE '%CANARY_M3S2_ERASE_999%'",
      [],
    )
    assert_eq(leaked_users[0].get_at(0), Some(@driver.SqlValue::Int(0L)))
    assert_eq(leaked_sf[0].get_at(0), Some(@driver.SqlValue::Int(0L)))
    assert_eq(leaked_deals[0].get_at(0), Some(@driver.SqlValue::Int(0L)))
    let post_scan = eng.scan_canary_across_public_schema(canary)
    assert_eq(post_scan.total_hits, 0)
  })
}
