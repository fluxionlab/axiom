///|
/// `M-03-S3` Step-2 Concurrency Acceptance Benchmark Suite (PG 18, `native` + `js`):
///   1. `m03_s3_01_hot_key_16x600_zero_failure`:
///      Under default `max_retries=8`, 16 concurrent workers x 600 requests on a single hot key
///      across all three representative `ReadCommitted` topologies:
///        (A) Booking single hot slot (`book_one`, `ReadCommitted + Shared`);
///        (B) Double-parent diamond same-key hot spot (`Demand <- BidHold -> Wallet`, `place_bid`,
///            `ReadCommitted + Shared` with `Branch` + dual `GroupAggregate(Count/Sum)` + `Exclusive` close/freeze);
///        (C) Escrow account same-key hot spot (`post_ledger_entry`, `ReadCommitted + Shared`).
///      Asserts strictly 0 `RetryExhausted` (zero self-queue failures), 0 `40P01` deadlocks,
///      0 other errors, and 100% exact business invariants & aggregate counters.
///   2. `m03_s3_02_distinct_keys_scaling_1_to_16`:
///      Measures `conc=1` vs `conc=16` elapsed wall-clock time and throughput (TPS) on isolated PG 18
///      (`max_connections=18`, pre-seeded + `ANALYZE` + 16-conn pool warmup) across all three topologies:
///        (A) Booking distinct `(member_k, slot_k)` (`book_one`);
///        (B) Double-parent diamond distinct `(demand_k, wallet_k)` (`place_bid`) BOTH pure AND mixed
///            with ~5% group-wide `Exclusive` cancellations (`close_demand`/`freeze_wallet` + cascade);
///        (C) Escrow account distinct `account_k` (`post_ledger_entry`).
///      Asserts `tps_16 > tps_1 * 1.5`, 0 failures, 0 `40P01` deadlocks, and 100% exact invariants.

///|
priv enum M3S3Demand {
  Witness
}

///|
priv enum M3S3Wallet {
  Witness
}

///|
priv enum M3S3BidHold {
  Witness
}

///|
fn m3s3_param(
  name : String,
  value_type : @ontology.ColumnValueType,
  required~ : Bool = true,
) -> @ontology.ParamDecl {
  { name, value_type, required, }
}

///|
fn m3s3_build_diamond_module() -> @ontology.SchemaModule {
  let (d_auth, d_ent, (d_st, d_cap, d_active)) = @ontology.define_entity(
    M3S3Demand::Witness,
    "m3s3_demand",
    fn(m) {
      let st = m.state_col("state", states=["open", "closed"], initial_states=[
        "open",
      ])
      let cap = m.fact_int("cap")
      let active = m.derived_int("active_holds")
      (st, cap, active)
    },
  )
  let (w_auth, w_ent, (w_st, w_bal, w_res)) = @ontology.define_entity(
    M3S3Wallet::Witness,
    "m3s3_wallet",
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
    M3S3BidHold::Witness,
    "m3s3_bid_hold",
    fn(m) {
      let did = m.fact_ref(d_ent, "demand_id")
      let wid = m.fact_ref(w_ent, "wallet_id")
      let amt = m.fact_int("amt")
      let st = m.state_col("state", states=["held", "declined", "cancelled"], initial_states=[
        "held", "declined",
      ])
      (did, wid, amt, st)
    },
  )

  let d_active_def = d_auth.define_derived(
    d_active,
    @ontology.DerivedDef::GroupAggregate(
      source_entity="m3s3_bid_hold",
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
      source_entity="m3s3_bid_hold",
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

  let b_demand = d_auth.export_birth(
    "b_create_demand",
    body=@ontology.patch_stmt([
      @ontology.birth_set(d_auth, d_cap, @ontology.Expr::Param("cap")),
      @ontology.birth_state(d_auth, d_st, "open"),
    ]),
  )
  let b_wallet = w_auth.export_birth(
    "b_create_wallet",
    body=@ontology.patch_stmt([
      @ontology.birth_set(w_auth, w_bal, @ontology.Expr::Param("balance")),
      @ontology.birth_state(w_auth, w_st, "active"),
    ]),
  )

  let demand_open = @ontology.Expr::Binary(
    @ontology.BinaryOp::Eq,
    @ontology.Expr::EntityCol(
      entity="m3s3_demand",
      row_id_expr=@ontology.Expr::Param("demand_id"),
      col="state",
    ),
    @ontology.Expr::LitString("open"),
  )
  let demand_has_cap = @ontology.Expr::Binary(
    @ontology.BinaryOp::Lt,
    @ontology.Expr::EntityCol(
      entity="m3s3_demand",
      row_id_expr=@ontology.Expr::Param("demand_id"),
      col="active_holds",
    ),
    @ontology.Expr::EntityCol(
      entity="m3s3_demand",
      row_id_expr=@ontology.Expr::Param("demand_id"),
      col="cap",
    ),
  )
  let wallet_active = @ontology.Expr::Binary(
    @ontology.BinaryOp::Eq,
    @ontology.Expr::EntityCol(
      entity="m3s3_wallet",
      row_id_expr=@ontology.Expr::Param("wallet_id"),
      col="state",
    ),
    @ontology.Expr::LitString("active"),
  )
  let wallet_has_bal = @ontology.Expr::Binary(
    @ontology.BinaryOp::Lte,
    @ontology.Expr::Binary(
      @ontology.BinaryOp::Add,
      @ontology.Expr::EntityCol(
        entity="m3s3_wallet",
        row_id_expr=@ontology.Expr::Param("wallet_id"),
        col="reserved",
      ),
      @ontology.Expr::Param("amt"),
    ),
    @ontology.Expr::EntityCol(
      entity="m3s3_wallet",
      row_id_expr=@ontology.Expr::Param("wallet_id"),
      col="balance",
    ),
  )
  let can_hold = @ontology.Expr::Binary(
    @ontology.BinaryOp::And,
    @ontology.Expr::Binary(@ontology.BinaryOp::And, demand_open, demand_has_cap),
    @ontology.Expr::Binary(
      @ontology.BinaryOp::And,
      wallet_active,
      wallet_has_bal,
    ),
  )

  let b_place = b_auth.export_birth(
    "b_place_bid",
    body=@ontology.TransitionStmt::Branch(
      cond=can_hold,
      then_branch=@ontology.patch_stmt([
        @ontology.birth_set(b_auth, b_did, @ontology.Expr::Param("demand_id")),
        @ontology.birth_set(b_auth, b_wid, @ontology.Expr::Param("wallet_id")),
        @ontology.birth_set(b_auth, b_amt, @ontology.Expr::Param("amt")),
        @ontology.birth_state(b_auth, b_st, "held"),
      ]),
      else_branch=@ontology.patch_stmt([
        @ontology.birth_set(b_auth, b_did, @ontology.Expr::Param("demand_id")),
        @ontology.birth_set(b_auth, b_wid, @ontology.Expr::Param("wallet_id")),
        @ontology.birth_set(b_auth, b_amt, @ontology.Expr::Param("amt")),
        @ontology.birth_state(b_auth, b_st, "declined"),
      ]),
    ),
  )
  let tr_cancel_bid = b_auth.export_transition(
    "tr_cancel_bid",
    from_states=Some(["held"]),
    body=@ontology.patch_stmt([@ontology.patch_state(b_auth, b_st, "cancelled")]),
  )
  let tr_close_d = d_auth.export_transition(
    "tr_close_d",
    body=@ontology.patch_stmt([@ontology.patch_state(d_auth, d_st, "closed")]),
  )
  let tr_freeze_w = w_auth.export_transition(
    "tr_freeze_w",
    body=@ontology.patch_stmt([@ontology.patch_state(w_auth, w_st, "frozen")]),
  )

  @ontology.SchemaModule::new(
    "m3s3_diamond_mod",
    entities=[
      d_auth.build_spec(derived=[d_active_def]),
      w_auth.build_spec(derived=[w_res_def]),
      b_auth.build_spec(foreign_keys=[
        {
          name: "fk_m3s3_bid_demand",
          child_fk_col: "demand_id",
          target_entity: "m3s3_demand",
          parent_ref_col: "id",
        },
        {
          name: "fk_m3s3_bid_wallet",
          child_fk_col: "wallet_id",
          target_entity: "m3s3_wallet",
          parent_ref_col: "id",
        },
      ]),
    ],
    interactions=[
      @ontology.InteractionDecl::new(
        "create_demand",
        params=[
          m3s3_param("demand_id", @ontology.ColumnValueType::Text),
          m3s3_param("cap", @ontology.ColumnValueType::Int64),
        ],
        actions=[
          @ontology.bind_birth_action(
            "a_cd",
            b_demand,
            id_expr=@ontology.Expr::Param("demand_id"),
          ),
        ],
      ),
      @ontology.InteractionDecl::new(
        "create_wallet",
        params=[
          m3s3_param("wallet_id", @ontology.ColumnValueType::Text),
          m3s3_param("balance", @ontology.ColumnValueType::Int64),
        ],
        actions=[
          @ontology.bind_birth_action(
            "a_cw",
            b_wallet,
            id_expr=@ontology.Expr::Param("wallet_id"),
          ),
        ],
      ),
      @ontology.InteractionDecl::new(
        "place_bid",
        params=[
          m3s3_param("bid_id", @ontology.ColumnValueType::Text),
          m3s3_param("demand_id", @ontology.ColumnValueType::Text),
          m3s3_param("wallet_id", @ontology.ColumnValueType::Text),
          m3s3_param("amt", @ontology.ColumnValueType::Int64),
        ],
        actions=[
          @ontology.bind_birth_action(
            "a_pb",
            b_place,
            id_expr=@ontology.Expr::Param("bid_id"),
          ),
        ],
        outcome=@ontology.OutcomeSpec::Projected(
          entity="m3s3_bid_hold",
          cols=ReadOnlyArray::from_array([@ontology.project_field(b_st)]),
        ),
      ),
      @ontology.InteractionDecl::new(
        "cancel_bid",
        params=[m3s3_param("bid_id", @ontology.ColumnValueType::Text)],
        actions=[
          @ontology.bind_action(
            "a_cb",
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
        params=[m3s3_param("demand_id", @ontology.ColumnValueType::Text)],
        actions=[
          @ontology.bind_action(
            "a_cld",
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
        params=[m3s3_param("wallet_id", @ontology.ColumnValueType::Text)],
        actions=[
          @ontology.bind_action(
            "a_fw",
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
  )
}

///|
async fn m3s3_warm_pool(pg : &@driver.DatabaseDriver, conns : Int32) -> Unit {
  @async.with_task_group(fn(group) {
    for _i = 0; _i < conns; _i = _i + 1 {
      group.spawn_bg(async fn() {
        let _ = pg.query("SELECT pg_sleep(0.01)", [])
      })
    }
  })
}

///|
fn m3s3_tps(ops : Int32, dt_ms : Int64) -> Double {
  let ms = if dt_ms <= 0L { 1L } else { dt_ms }
  ops.to_double() * 1000.0 / ms.to_double()
}

///|
fn m3s3_median_ratio(ratios : Array[Double]) -> Double {
  let sorted = ratios.copy()
  sorted.sort()
  let n = sorted.length()
  if n == 0 {
    0.0
  } else if n % 2 == 1 {
    sorted[n / 2]
  } else {
    (sorted[n / 2 - 1] + sorted[n / 2]) / 2.0
  }
}

///|
fn m3s3_format_ratios(ratios : Array[Double]) -> String {
  let buf = StringBuilder()
  buf.write_string("[")
  for i = 0; i < ratios.length(); i = i + 1 {
    if i > 0 {
      buf.write_string(", ")
    }
    let scaled = (ratios[i] * 100.0).to_int()
    let whole = scaled / 100
    let frac = scaled % 100
    let frac_s = if frac < 10 { "0\{frac}" } else { "\{frac}" }
    buf.write_string("\{whole}.\{frac_s}x")
  }
  buf.write_string("]")
  buf.to_string()
}

///|
/// Scenario 1 (`REQ-09` / `D-09`):
/// 16-concurrency x 600 requests on a single hot key under default `max_retries=8` across all
/// three `ReadCommitted` topologies (Booking single hot slot, Double-parent diamond same `(d, w)`,
/// Escrow account same `account_id`) MUST achieve strictly 0 `RetryExhausted`, 0 `40P01` deadlocks,
/// 0 other errors, and 100% exact invariants.
async test "m03_s3_01_hot_key_16x600_zero_failure: Booking, Diamond, and Escrow 16x600 hot-key stress yields 0 failures and exact invariants" {
  // -------------------------------------------------------------------------
  // Topology 1: Booking single hot slot (`book_one`, ReadCommitted + Shared)
  // -------------------------------------------------------------------------
  let bk_plan = @plan.compile_modules([build_booking_vertical_module()])
  let ip_book = bk_plan.interaction("book_one").unwrap()
  assert_eq(ip_book.isolation, @plan.IsolationLevel::ReadCommitted)
  match ip_book.group_gate_mode {
    @plan.GroupGateMode::Shared(..) => ()
    _ => fail("m03_s3_01: expected book_one Shared group gate")
  }

  @driver.with_isolated_pg_db("m3s3_01_bk", max_connections=18, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let eng = @engine.Engine::open(pg, bk_plan)
    let workers = 16
    let _ = eng.dispatch(
      "register_member",
      input=@engine.DispatchInput::new(
        params=Map([
          ("member_id", @driver.SqlValue::Text("m3s3_host")),
          ("name", @driver.SqlValue::Text("Host")),
        ]),
      ),
    )
    for w = 0; w < workers; w = w + 1 {
      let _ = eng.dispatch(
        "register_member",
        input=@engine.DispatchInput::new(
          params=Map([
            ("member_id", @driver.SqlValue::Text("m3s3_guest_\{w}")),
            ("name", @driver.SqlValue::Text("Guest \{w}")),
          ]),
        ),
      )
    }
    let slot_id = "m3s3_slot_hot"
    let slot_cap : Int64 = 100L
    let _ = eng.dispatch(
      "create_slot",
      input=@engine.DispatchInput::new(
        params=Map([
          ("slot_id", @driver.SqlValue::Text(slot_id)),
          ("title", @driver.SqlValue::Text("Hot 16x600")),
          ("cap", @driver.SqlValue::Int(slot_cap)),
        ]),
        caller_id=Some("m3s3_host"),
      ),
    )
    let _ = pg.execute("ANALYZE", [])
    m3s3_warm_pool(pg, 16)

    let held_w : Array[Int32] = Array::make(workers, 0)
    let decl_w : Array[Int32] = Array::make(workers, 0)
    let retry_ex_w : Array[Int32] = Array::make(workers, 0)
    let deadlock_w : Array[Int32] = Array::make(workers, 0)
    let other_w : Array[Int32] = Array::make(workers, 0)
    let first_err : Ref[String] = { val: "", }
    let t0 = @async.now()

    @async.with_task_group(fn(group) {
      for w = 0; w < workers; w = w + 1 {
        let wid = w
        let count = if wid < 8 { 38 } else { 37 }
        group.spawn_bg(async fn() {
          for i = 0; i < count; i = i + 1 {
            try {
              let res = eng.dispatch(
                "book_one",
                input=@engine.DispatchInput::new(
                  params=Map([
                    (
                      "booking_id",
                      @driver.SqlValue::Text("m3s3_bk_w\{wid}_i\{i}"),
                    ),
                    ("slot_id", @driver.SqlValue::Text(slot_id)),
                  ]),
                  caller_id=Some("m3s3_guest_\{wid}"),
                ),
              )
              match res.outcome {
                @engine.DispatchOutcome::Projected(rows~, ..) =>
                  if rows.length() == 1 {
                    match rows[0][2].1 {
                      @driver.SqlValue::Text("held") =>
                        held_w[wid] = held_w[wid] + 1
                      @driver.SqlValue::Text("declined") =>
                        decl_w[wid] = decl_w[wid] + 1
                      _ => other_w[wid] = other_w[wid] + 1
                    }
                  } else {
                    other_w[wid] = other_w[wid] + 1
                  }
                _ => other_w[wid] = other_w[wid] + 1
              }
            } catch {
              @engine.EngineError::RetryExhausted(last_sqlstate~, message~, ..) => {
                if last_sqlstate == Some("40P01") {
                  deadlock_w[wid] = deadlock_w[wid] + 1
                } else {
                  retry_ex_w[wid] = retry_ex_w[wid] + 1
                }
                if first_err.val == "" {
                  let st = last_sqlstate.unwrap_or("none")
                  first_err.val = "RetryExhausted(\{st}): \{message}"
                }
              }
              err => {
                other_w[wid] = other_w[wid] + 1
                if first_err.val == "" {
                  first_err.val = "other: \{err}"
                }
              }
            }
          }
        })
      }
    })
    let dt_ms = @async.now() - t0
    let mut held = 0
    let mut decl = 0
    let mut retry_ex = 0
    let mut deadlocks = 0
    let mut other = 0
    for w = 0; w < workers; w = w + 1 {
      held = held + held_w[w]
      decl = decl + decl_w[w]
      retry_ex = retry_ex + retry_ex_w[w]
      deadlocks = deadlocks + deadlock_w[w]
      other = other + other_w[w]
    }
    let tps = m3s3_tps(600, dt_ms)
    println(
      "[m03_s3_01][booking-hot-16x600] held=\{held} declined=\{decl} retry_ex=\{retry_ex} deadlocks=\{deadlocks} other=\{other} dt_ms=\{dt_ms} tps=\{tps}",
    )
    if retry_ex + deadlocks + other != 0 {
      fail(
        "m03_s3_01 booking hot-key failed: retry_ex=\{retry_ex} deadlocks=\{deadlocks} other=\{other} first=\{first_err.val}",
      )
    }
    assert_eq(held, slot_cap.to_int())
    assert_eq(decl, 600 - slot_cap.to_int())
    let (slot_st, slot_taken, _ver) = bk_query_slot(pg, slot_id)
    assert_eq(slot_st, "full")
    assert_eq(slot_taken, slot_cap)
    let db_held = pg.query(
      "SELECT COUNT(*) FROM \"bk_booking\" WHERE \"slot_id\" = $1 AND \"state\" = 'held'",
      [@driver.SqlValue::Text(slot_id)],
    )
    assert_eq(db_held[0].get_at(0), Some(@driver.SqlValue::Int(slot_cap)))
  })

  // -------------------------------------------------------------------------
  // Topology 2: Double-parent diamond same-key hot spot (`Demand <- BidHold -> Wallet`)
  // -------------------------------------------------------------------------
  let dia_plan = @plan.compile_modules([m3s3_build_diamond_module()])
  let ip_pb = dia_plan.interaction("place_bid").unwrap()
  let ip_cd = dia_plan.interaction("close_demand").unwrap()
  let ip_fw = dia_plan.interaction("freeze_wallet").unwrap()
  assert_eq(ip_pb.isolation, @plan.IsolationLevel::ReadCommitted)
  assert_eq(ip_cd.isolation, @plan.IsolationLevel::ReadCommitted)
  assert_eq(ip_fw.isolation, @plan.IsolationLevel::ReadCommitted)
  match (ip_pb.group_gate_mode, ip_cd.group_gate_mode, ip_fw.group_gate_mode) {
    (
      @plan.GroupGateMode::Shared(gate_id=g1),
      @plan.GroupGateMode::Exclusive(gate_id=g2),
      @plan.GroupGateMode::Exclusive(gate_id=g3),
    ) => {
      assert_eq(g1, g2)
      assert_eq(g2, g3)
    }
    _ => fail("m03_s3_01: expected diamond Shared/Exclusive/Exclusive gates")
  }

  @driver.with_isolated_pg_db("m3s3_01_dia", max_connections=18, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let eng = @engine.Engine::open(pg, dia_plan)
    let workers = 16
    let d_hot = "d_hot"
    let w_hot = "w_hot"
    let d_cap : Int64 = 200L
    let _ = eng.dispatch(
      "create_demand",
      input=@engine.DispatchInput::new(
        params=Map([
          ("demand_id", @driver.SqlValue::Text(d_hot)),
          ("cap", @driver.SqlValue::Int(d_cap)),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "create_wallet",
      input=@engine.DispatchInput::new(
        params=Map([
          ("wallet_id", @driver.SqlValue::Text(w_hot)),
          ("balance", @driver.SqlValue::Int(1000000L)),
        ]),
      ),
    )
    let _ = pg.execute("ANALYZE", [])
    m3s3_warm_pool(pg, 16)

    let held_w : Array[Int32] = Array::make(workers, 0)
    let decl_w : Array[Int32] = Array::make(workers, 0)
    let held_sum_w : Array[Int64] = Array::make(workers, 0L)
    let retry_ex_w : Array[Int32] = Array::make(workers, 0)
    let deadlock_w : Array[Int32] = Array::make(workers, 0)
    let other_w : Array[Int32] = Array::make(workers, 0)
    let first_err : Ref[String] = { val: "", }
    let t0 = @async.now()

    @async.with_task_group(fn(group) {
      for w = 0; w < workers; w = w + 1 {
        let wid = w
        let count = if wid < 8 { 38 } else { 37 }
        group.spawn_bg(async fn() {
          for i = 0; i < count; i = i + 1 {
            let amt : Int64 = 10L + ((wid * 7 + i) % 13).to_int64()
            try {
              let res = eng.dispatch(
                "place_bid",
                input=@engine.DispatchInput::new(
                  params=Map([
                    ("bid_id", @driver.SqlValue::Text("b_hot_w\{wid}_i\{i}")),
                    ("demand_id", @driver.SqlValue::Text(d_hot)),
                    ("wallet_id", @driver.SqlValue::Text(w_hot)),
                    ("amt", @driver.SqlValue::Int(amt)),
                  ]),
                ),
              )
              match res.outcome {
                @engine.DispatchOutcome::Projected(rows~, ..) =>
                  if rows.length() == 1 {
                    match rows[0][1].1 {
                      @driver.SqlValue::Text("held") => {
                        held_w[wid] = held_w[wid] + 1
                        held_sum_w[wid] = held_sum_w[wid] + amt
                      }
                      @driver.SqlValue::Text("declined") =>
                        decl_w[wid] = decl_w[wid] + 1
                      _ => other_w[wid] = other_w[wid] + 1
                    }
                  } else {
                    other_w[wid] = other_w[wid] + 1
                  }
                _ => other_w[wid] = other_w[wid] + 1
              }
            } catch {
              @engine.EngineError::RetryExhausted(last_sqlstate~, message~, ..) => {
                if last_sqlstate == Some("40P01") {
                  deadlock_w[wid] = deadlock_w[wid] + 1
                } else {
                  retry_ex_w[wid] = retry_ex_w[wid] + 1
                }
                if first_err.val == "" {
                  let st = last_sqlstate.unwrap_or("none")
                  first_err.val = "RetryExhausted(\{st}): \{message}"
                }
              }
              err => {
                other_w[wid] = other_w[wid] + 1
                if first_err.val == "" {
                  first_err.val = "other: \{err}"
                }
              }
            }
          }
        })
      }
    })
    let dt_ms = @async.now() - t0
    let mut held = 0
    let mut decl = 0
    let mut held_sum : Int64 = 0L
    let mut retry_ex = 0
    let mut deadlocks = 0
    let mut other = 0
    for w = 0; w < workers; w = w + 1 {
      held = held + held_w[w]
      decl = decl + decl_w[w]
      held_sum = held_sum + held_sum_w[w]
      retry_ex = retry_ex + retry_ex_w[w]
      deadlocks = deadlocks + deadlock_w[w]
      other = other + other_w[w]
    }
    let tps = m3s3_tps(600, dt_ms)
    println(
      "[m03_s3_01][diamond-hot-16x600] held=\{held} declined=\{decl} held_sum=\{held_sum} retry_ex=\{retry_ex} deadlocks=\{deadlocks} other=\{other} dt_ms=\{dt_ms} tps=\{tps}",
    )
    if retry_ex + deadlocks + other != 0 {
      fail(
        "m03_s3_01 diamond hot-key failed: retry_ex=\{retry_ex} deadlocks=\{deadlocks} other=\{other} first=\{first_err.val}",
      )
    }
    assert_eq(held, d_cap.to_int())
    assert_eq(decl, 600 - d_cap.to_int())

    let d_row = pg.query(
      "SELECT \"active_holds\" FROM \"m3s3_demand\" WHERE \"id\" = $1",
      [@driver.SqlValue::Text(d_hot)],
    )
    assert_eq(d_row[0].get_at(0), Some(@driver.SqlValue::Int(d_cap)))
    let w_row = pg.query(
      "SELECT \"reserved\" FROM \"m3s3_wallet\" WHERE \"id\" = $1",
      [@driver.SqlValue::Text(w_hot)],
    )
    assert_eq(w_row[0].get_at(0), Some(@driver.SqlValue::Int(held_sum)))
    let db_agg = pg.query(
      "SELECT COUNT(*) FILTER (WHERE \"state\" = 'held'), COALESCE(SUM(\"amt\") FILTER (WHERE \"state\" = 'held'), 0)::bigint, COUNT(*) FROM \"m3s3_bid_hold\" WHERE \"demand_id\" = $1",
      [@driver.SqlValue::Text(d_hot)],
    )
    assert_eq(db_agg[0].get_at(0), Some(@driver.SqlValue::Int(d_cap)))
    assert_eq(db_agg[0].get_at(1), Some(@driver.SqlValue::Int(held_sum)))
    assert_eq(db_agg[0].get_at(2), Some(@driver.SqlValue::Int(600L)))
  })

  // -------------------------------------------------------------------------
  // Topology 3: Escrow account same-key hot spot (`post_ledger_entry`, ReadCommitted + Shared)
  // Step 2 requires strictly 0/600 failures (upgraded from Step 0's < 2% bound).
  // -------------------------------------------------------------------------
  let pay_plan = @plan.compile_modules(build_payment_vertical_modules())
  let ip_le = pay_plan.interaction("post_ledger_entry").unwrap()
  assert_eq(ip_le.isolation, @plan.IsolationLevel::ReadCommitted)
  match ip_le.group_gate_mode {
    @plan.GroupGateMode::Shared(..) => ()
    _ => fail("m03_s3_01: expected post_ledger_entry Shared group gate")
  }

  @driver.with_isolated_pg_db("m3s3_01_pay", max_connections=18, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let eng = @engine.Engine::open(pg, pay_plan)
    let workers = 16
    let hot_acc = "m3s3_acc_hot"
    let init_cents : Int64 = 100000L
    let _ = eng.dispatch(
      "open_escrow_account",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text(hot_acc)),
          ("owner_id", @driver.SqlValue::Text("m3s3_merchant_hot")),
        ]),
        now_ms=100000L,
      ),
    )
    let _ = eng.dispatch(
      "post_ledger_entry",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("m3s3_le_init")),
          ("account_id", @driver.SqlValue::Text(hot_acc)),
          ("entry_seq", @driver.SqlValue::Int(1L)),
          ("signed_delta", pay_dec(init_cents)),
        ]),
        now_ms=100010L,
      ),
    )
    let _ = pg.execute("ANALYZE", [])
    m3s3_warm_pool(pg, 16)

    let ok_w : Array[Int32] = Array::make(workers, 0)
    let sum_w : Array[Int64] = Array::make(workers, 0L)
    let retry_ex_w : Array[Int32] = Array::make(workers, 0)
    let deadlock_w : Array[Int32] = Array::make(workers, 0)
    let other_w : Array[Int32] = Array::make(workers, 0)
    let first_err : Ref[String] = { val: "", }
    let t0 = @async.now()

    @async.with_task_group(fn(group) {
      for w = 0; w < workers; w = w + 1 {
        let wid = w
        let count = if wid < 8 { 38 } else { 37 }
        group.spawn_bg(async fn() {
          for i = 0; i < count; i = i + 1 {
            let delta_cents : Int64 = 100L + (wid * 10 + i % 10).to_int64()
            let seq : Int64 = (wid * 100 + i + 2).to_int64()
            try {
              let _ = eng.dispatch(
                "post_ledger_entry",
                input=@engine.DispatchInput::new(
                  params=Map([
                    ("id", @driver.SqlValue::Text("m3s3_le_hot_w\{wid}_i\{i}")),
                    ("account_id", @driver.SqlValue::Text(hot_acc)),
                    ("entry_seq", @driver.SqlValue::Int(seq)),
                    ("signed_delta", pay_dec(delta_cents)),
                  ]),
                  now_ms=100100L + seq,
                ),
              )
              ok_w[wid] = ok_w[wid] + 1
              sum_w[wid] = sum_w[wid] + delta_cents
            } catch {
              @engine.EngineError::RetryExhausted(last_sqlstate~, message~, ..) => {
                if last_sqlstate == Some("40P01") {
                  deadlock_w[wid] = deadlock_w[wid] + 1
                } else {
                  retry_ex_w[wid] = retry_ex_w[wid] + 1
                }
                if first_err.val == "" {
                  let st = last_sqlstate.unwrap_or("none")
                  first_err.val = "RetryExhausted(\{st}): \{message}"
                }
              }
              err => {
                other_w[wid] = other_w[wid] + 1
                if first_err.val == "" {
                  first_err.val = "other: \{err}"
                }
              }
            }
          }
        })
      }
    })
    let dt_ms = @async.now() - t0
    let mut ok = 0
    let mut sum : Int64 = 0L
    let mut retry_ex = 0
    let mut deadlocks = 0
    let mut other = 0
    for w = 0; w < workers; w = w + 1 {
      ok = ok + ok_w[w]
      sum = sum + sum_w[w]
      retry_ex = retry_ex + retry_ex_w[w]
      deadlocks = deadlocks + deadlock_w[w]
      other = other + other_w[w]
    }
    let tps = m3s3_tps(600, dt_ms)
    println(
      "[m03_s3_01][escrow-hot-16x600] ok=\{ok} retry_ex=\{retry_ex} deadlocks=\{deadlocks} other=\{other} dt_ms=\{dt_ms} tps=\{tps}",
    )
    if retry_ex + deadlocks + other != 0 {
      fail(
        "m03_s3_01 escrow hot-key failed (Step-2 requires strictly 0/600): retry_ex=\{retry_ex} deadlocks=\{deadlocks} other=\{other} first=\{first_err.val}",
      )
    }
    assert_eq(ok, 600)
    let acc_row = pay_find_row(eng.read_table("pay_escrow_account"), hot_acc)
    assert_eq(pay_row_dec_cents(acc_row, "balance"), init_cents + sum)
    assert_eq(pay_row_int_opt(acc_row, "entry_count"), Some(601L))
  })
}

///|
/// Scenario 2 (`REQ-09` / `D-09`):
/// Distinct-key concurrency throughput scaling from `conc=1` to `conc=16` across all three
/// business topologies on isolated PG 18 (`max_connections=18`, pre-seeded + `ANALYZE` + warmup):
///   (A) Booking distinct `(member_k, slot_k)` (`book_one`);
///   (B1) Double-parent diamond pure distinct `(demand_k, wallet_k)` (`place_bid`);
///   (B2) Double-parent diamond mixed distinct `(demand_k, wallet_k)` with ~5% group-wide
///        `Exclusive` cancellations (`close_demand`/`freeze_wallet` + cascade);
///   (C) Escrow account distinct `account_k` (`post_ledger_entry`).
/// Uses 6 counterbalanced interleaved paired rounds (`r % 2 == 0`: `c1 -> c16`; `r % 2 == 1`:
/// `c16 -> c1`; 80 ops/round x 6 rounds = 480 ops per conc level) so non-stationary background
/// CPU/DDL bursts under full parallel `scripts/ci.sh` execution cannot bias a single disjoint
/// `(c1, c16)` epoch while any genuine serialization bottleneck still fails every round (`<= 1.0x`).
/// All four workloads MUST achieve `median_ratio > 1.5`, 0 failures, 0 `40P01` deadlocks,
/// and 100% exact post-run invariants.
async test "m03_s3_02_distinct_keys_scaling_1_to_16: Booking, Diamond (pure & mixed Exclusive), and Escrow scale > 1.5x from conc=1 to conc=16" {
  let lanes = 16
  let rounds = 6
  let ops_per_lane_per_round = 5
  let ops_per_lane = rounds * ops_per_lane_per_round // 30 ops/lane
  let ops_per_round = lanes * ops_per_lane_per_round // 80 ops/round
  let total_ops = lanes * ops_per_lane // 480 ops per conc level

  // -------------------------------------------------------------------------
  // Topology A: Booking distinct `(member_k, slot_k)` (`book_one`)
  // -------------------------------------------------------------------------
  @driver.with_isolated_pg_db("m3s3_02_bk", max_connections=18, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let plan = @plan.compile_modules([build_booking_vertical_module()])
    let eng = @engine.Engine::open(pg, plan)
    let _ = eng.dispatch(
      "register_member",
      input=@engine.DispatchInput::new(
        params=Map([
          ("member_id", @driver.SqlValue::Text("host_sc")),
          ("name", @driver.SqlValue::Text("Host Scale")),
        ]),
      ),
    )
    let slot_cap : Int64 = 20L
    for run_tag in ["c1", "c16"] {
      for k = 0; k < lanes; k = k + 1 {
        let _ = eng.dispatch(
          "register_member",
          input=@engine.DispatchInput::new(
            params=Map([
              ("member_id", @driver.SqlValue::Text("m_\{run_tag}_\{k}")),
              ("name", @driver.SqlValue::Text("Member \{run_tag} \{k}")),
            ]),
          ),
        )
        let _ = eng.dispatch(
          "create_slot",
          input=@engine.DispatchInput::new(
            params=Map([
              ("slot_id", @driver.SqlValue::Text("s_\{run_tag}_\{k}")),
              ("title", @driver.SqlValue::Text("Slot \{run_tag} \{k}")),
              ("cap", @driver.SqlValue::Int(slot_cap)),
            ]),
            caller_id=Some("host_sc"),
          ),
        )
      }
    }
    let _ = pg.execute("ANALYZE", [])
    m3s3_warm_pool(pg, 16)

    let c1_errs_ref : Ref[Int32] = { val: 0, }
    let c16_errs_w : Array[Int32] = Array::make(lanes, 0)
    let c16_first_err : Ref[String] = { val: "", }
    let mut dt1 : Int64 = 0L
    let mut dt16 : Int64 = 0L
    let ratios : Array[Double] = []

    for r = 0; r < rounds; r = r + 1 {
      let i_start = r * ops_per_lane_per_round
      let i_end = i_start + ops_per_lane_per_round
      let run_c1 = async fn() -> Int64 {
        let t0 = @async.now()
        for k = 0; k < lanes; k = k + 1 {
          for i = i_start; i < i_end; i = i + 1 {
            try {
              let _ = eng.dispatch(
                "book_one",
                input=@engine.DispatchInput::new(
                  params=Map([
                    ("booking_id", @driver.SqlValue::Text("bk_c1_\{k}_\{i}")),
                    ("slot_id", @driver.SqlValue::Text("s_c1_\{k}")),
                  ]),
                  caller_id=Some("m_c1_\{k}"),
                ),
              )
            } catch {
              _ => c1_errs_ref.val = c1_errs_ref.val + 1
            }
          }
        }
        @async.now() - t0
      }
      let run_c16 = async fn() -> Int64 {
        let t0 = @async.now()
        @async.with_task_group(fn(group) {
          for k = 0; k < lanes; k = k + 1 {
            let lane = k
            group.spawn_bg(async fn() {
              for i = i_start; i < i_end; i = i + 1 {
                try {
                  let _ = eng.dispatch(
                    "book_one",
                    input=@engine.DispatchInput::new(
                      params=Map([
                        (
                          "booking_id",
                          @driver.SqlValue::Text("bk_c16_\{lane}_\{i}"),
                        ),
                        ("slot_id", @driver.SqlValue::Text("s_c16_\{lane}")),
                      ]),
                      caller_id=Some("m_c16_\{lane}"),
                    ),
                  )
                } catch {
                  err => {
                    c16_errs_w[lane] = c16_errs_w[lane] + 1
                    if c16_first_err.val == "" {
                      c16_first_err.val = "\{err}"
                    }
                  }
                }
              }
            })
          }
        })
        @async.now() - t0
      }
      let (r_dt1, r_dt16) = if r % 2 == 0 {
        let d1 = run_c1()
        let d16 = run_c16()
        (d1, d16)
      } else {
        let d16 = run_c16()
        let d1 = run_c1()
        (d1, d16)
      }
      dt1 = dt1 + r_dt1
      dt16 = dt16 + r_dt16
      ratios.push(
        m3s3_tps(ops_per_round, r_dt16) / m3s3_tps(ops_per_round, r_dt1),
      )
    }

    let c1_errs = c1_errs_ref.val
    let mut c16_errs = 0
    for k = 0; k < lanes; k = k + 1 {
      c16_errs = c16_errs + c16_errs_w[k]
    }
    let tps1 = m3s3_tps(total_ops, dt1)
    let tps16 = m3s3_tps(total_ops, dt16)
    let agg_ratio = tps16 / tps1
    let med_ratio = m3s3_median_ratio(ratios)
    println(
      "[m03_s3_02][booking-distinct] ops=\{total_ops} rounds=\{rounds} c1_ms=\{dt1} tps_1=\{tps1} c16_ms=\{dt16} tps_16=\{tps16} agg_ratio=\{agg_ratio}x median_ratio=\{med_ratio}x round_ratios=\{m3s3_format_ratios(ratios)} errs=(\{c1_errs},\{c16_errs})",
    )
    assert_eq(c1_errs, 0)
    if c16_errs != 0 {
      fail("booking distinct conc=16 errors=\{c16_errs}: \{c16_first_err.val}")
    }
    if !(med_ratio > 1.5) {
      fail(
        "booking distinct scaling failed: median_ratio=\{med_ratio}x <= 1.5x (agg_ratio=\{agg_ratio}x, tps_16=\{tps16}, tps_1=\{tps1}, rounds=\{m3s3_format_ratios(ratios)})",
      )
    }
    for run_tag in ["c1", "c16"] {
      for k = 0; k < lanes; k = k + 1 {
        let (st, taken, _v) = bk_query_slot(pg, "s_\{run_tag}_\{k}")
        assert_eq(st, "full")
        assert_eq(taken, slot_cap)
      }
    }
  })

  // -------------------------------------------------------------------------
  // Topology B1 & B2: Double-parent diamond distinct `(d_k, w_k)`
  //   B1: pure `place_bid` (`Shared`)
  //   B2: mixed `place_bid` (`Shared`) + 5% (24/480 = 4/80 per round) Exclusive
  //       `close_demand`/`freeze_wallet` + cascade
  // -------------------------------------------------------------------------
  @driver.with_isolated_pg_db("m3s3_02_dia", max_connections=18, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let plan = @plan.compile_modules([m3s3_build_diamond_module()])
    let eng = @engine.Engine::open(pg, plan)

    // Pre-seed lanes for B1 (pure) and B2 (mixed) across c1 & c16
    for prefix in ["p_c1", "p_c16", "m_c1", "m_c16"] {
      for k = 0; k < lanes; k = k + 1 {
        let _ = eng.dispatch(
          "create_demand",
          input=@engine.DispatchInput::new(
            params=Map([
              ("demand_id", @driver.SqlValue::Text("d_\{prefix}_\{k}")),
              ("cap", @driver.SqlValue::Int(100L)),
            ]),
          ),
        )
        let _ = eng.dispatch(
          "create_wallet",
          input=@engine.DispatchInput::new(
            params=Map([
              ("wallet_id", @driver.SqlValue::Text("w_\{prefix}_\{k}")),
              ("balance", @driver.SqlValue::Int(100000L)),
            ]),
          ),
        )
      }
    }
    // Pre-seed dedicated Exclusive cancel targets (24 targets per mixed run = 5.0% of 480 ops)
    // Each target has 1 seeded held bid so Exclusive close/freeze exercises real cascade + IVM!
    for mtag in ["mc1", "mc16"] {
      for j = 0; j < 24; j = j + 1 {
        let did = "dx_\{mtag}_\{j}"
        let wid = "wx_\{mtag}_\{j}"
        let _ = eng.dispatch(
          "create_demand",
          input=@engine.DispatchInput::new(
            params=Map([
              ("demand_id", @driver.SqlValue::Text(did)),
              ("cap", @driver.SqlValue::Int(10L)),
            ]),
          ),
        )
        let _ = eng.dispatch(
          "create_wallet",
          input=@engine.DispatchInput::new(
            params=Map([
              ("wallet_id", @driver.SqlValue::Text(wid)),
              ("balance", @driver.SqlValue::Int(10000L)),
            ]),
          ),
        )
        let _ = eng.dispatch(
          "place_bid",
          input=@engine.DispatchInput::new(
            params=Map([
              ("bid_id", @driver.SqlValue::Text("bx_seed_\{mtag}_\{j}")),
              ("demand_id", @driver.SqlValue::Text(did)),
              ("wallet_id", @driver.SqlValue::Text(wid)),
              ("amt", @driver.SqlValue::Int(25L)),
            ]),
          ),
        )
      }
    }
    let _ = pg.execute("ANALYZE", [])
    m3s3_warm_pool(pg, 16)

    // --- B1: Pure distinct `(d_k, w_k)` ---
    let b1_c1_errs_ref : Ref[Int32] = { val: 0, }
    let b1_c16_errs_w : Array[Int32] = Array::make(lanes, 0)
    let b1_first_err : Ref[String] = { val: "", }
    let mut b1_dt1 : Int64 = 0L
    let mut b1_dt16 : Int64 = 0L
    let b1_ratios : Array[Double] = []

    for r = 0; r < rounds; r = r + 1 {
      let i_start = r * ops_per_lane_per_round
      let i_end = i_start + ops_per_lane_per_round
      let run_c1 = async fn() -> Int64 {
        let t0 = @async.now()
        for k = 0; k < lanes; k = k + 1 {
          for i = i_start; i < i_end; i = i + 1 {
            try {
              let _ = eng.dispatch(
                "place_bid",
                input=@engine.DispatchInput::new(
                  params=Map([
                    ("bid_id", @driver.SqlValue::Text("bp_c1_\{k}_\{i}")),
                    ("demand_id", @driver.SqlValue::Text("d_p_c1_\{k}")),
                    ("wallet_id", @driver.SqlValue::Text("w_p_c1_\{k}")),
                    ("amt", @driver.SqlValue::Int(10L)),
                  ]),
                ),
              )
            } catch {
              _ => b1_c1_errs_ref.val = b1_c1_errs_ref.val + 1
            }
          }
        }
        @async.now() - t0
      }
      let run_c16 = async fn() -> Int64 {
        let t0 = @async.now()
        @async.with_task_group(fn(group) {
          for k = 0; k < lanes; k = k + 1 {
            let lane = k
            group.spawn_bg(async fn() {
              for i = i_start; i < i_end; i = i + 1 {
                try {
                  let _ = eng.dispatch(
                    "place_bid",
                    input=@engine.DispatchInput::new(
                      params=Map([
                        (
                          "bid_id",
                          @driver.SqlValue::Text("bp_c16_\{lane}_\{i}"),
                        ),
                        ("demand_id", @driver.SqlValue::Text("d_p_c16_\{lane}")),
                        ("wallet_id", @driver.SqlValue::Text("w_p_c16_\{lane}")),
                        ("amt", @driver.SqlValue::Int(10L)),
                      ]),
                    ),
                  )
                } catch {
                  err => {
                    b1_c16_errs_w[lane] = b1_c16_errs_w[lane] + 1
                    if b1_first_err.val == "" {
                      b1_first_err.val = "\{err}"
                    }
                  }
                }
              }
            })
          }
        })
        @async.now() - t0
      }
      let (r_dt1, r_dt16) = if r % 2 == 0 {
        let d1 = run_c1()
        let d16 = run_c16()
        (d1, d16)
      } else {
        let d16 = run_c16()
        let d1 = run_c1()
        (d1, d16)
      }
      b1_dt1 = b1_dt1 + r_dt1
      b1_dt16 = b1_dt16 + r_dt16
      b1_ratios.push(
        m3s3_tps(ops_per_round, r_dt16) / m3s3_tps(ops_per_round, r_dt1),
      )
    }

    let b1_c1_errs = b1_c1_errs_ref.val
    let mut b1_c16_errs = 0
    for k = 0; k < lanes; k = k + 1 {
      b1_c16_errs = b1_c16_errs + b1_c16_errs_w[k]
    }
    let b1_tps1 = m3s3_tps(total_ops, b1_dt1)
    let b1_tps16 = m3s3_tps(total_ops, b1_dt16)
    let b1_agg_ratio = b1_tps16 / b1_tps1
    let b1_med_ratio = m3s3_median_ratio(b1_ratios)
    println(
      "[m03_s3_02][diamond-pure] ops=\{total_ops} rounds=\{rounds} c1_ms=\{b1_dt1} tps_1=\{b1_tps1} c16_ms=\{b1_dt16} tps_16=\{b1_tps16} agg_ratio=\{b1_agg_ratio}x median_ratio=\{b1_med_ratio}x round_ratios=\{m3s3_format_ratios(b1_ratios)} errs=(\{b1_c1_errs},\{b1_c16_errs})",
    )
    assert_eq(b1_c1_errs, 0)
    if b1_c16_errs != 0 {
      fail("diamond pure conc=16 errors=\{b1_c16_errs}: \{b1_first_err.val}")
    }
    if !(b1_med_ratio > 1.5) {
      fail(
        "diamond pure scaling failed: median_ratio=\{b1_med_ratio}x <= 1.5x (agg_ratio=\{b1_agg_ratio}x, tps_16=\{b1_tps16}, tps_1=\{b1_tps1}, rounds=\{m3s3_format_ratios(b1_ratios)})",
      )
    }

    // --- B2: Mixed distinct `(d_k, w_k)` + 5% (4/80 per round = 24/480) Exclusive ---
    // In each round r (0..5), lanes 0, 4, 8, 12 execute 1 Exclusive op at i == i_start + 2
    // (target index j = r * 4 + lane / 4, covering j = 0..23 across the 6 rounds = 5.0% every round).
    let b2_c1_errs_ref : Ref[Int32] = { val: 0, }
    let b2_c16_errs_w : Array[Int32] = Array::make(lanes, 0)
    let b2_first_err : Ref[String] = { val: "", }
    let mut b2_dt1 : Int64 = 0L
    let mut b2_dt16 : Int64 = 0L
    let b2_ratios : Array[Double] = []

    for r = 0; r < rounds; r = r + 1 {
      let round_idx = r
      let i_start = r * ops_per_lane_per_round
      let i_end = i_start + ops_per_lane_per_round
      let excl_i = i_start + 2
      let run_c1 = async fn() -> Int64 {
        let t0 = @async.now()
        for k = 0; k < lanes; k = k + 1 {
          for i = i_start; i < i_end; i = i + 1 {
            let excl_idx : Int32? = if k % 4 == 0 && i == excl_i {
              Some(round_idx * 4 + k / 4)
            } else {
              None
            }
            try {
              match excl_idx {
                Some(j) =>
                  if j % 2 == 0 {
                    let _ = eng.dispatch(
                      "close_demand",
                      input=@engine.DispatchInput::new(
                        params=Map([
                          ("demand_id", @driver.SqlValue::Text("dx_mc1_\{j}")),
                        ]),
                      ),
                    )
                  } else {
                    let _ = eng.dispatch(
                      "freeze_wallet",
                      input=@engine.DispatchInput::new(
                        params=Map([
                          ("wallet_id", @driver.SqlValue::Text("wx_mc1_\{j}")),
                        ]),
                      ),
                    )
                  }
                None => {
                  let _ = eng.dispatch(
                    "place_bid",
                    input=@engine.DispatchInput::new(
                      params=Map([
                        ("bid_id", @driver.SqlValue::Text("bm_c1_\{k}_\{i}")),
                        ("demand_id", @driver.SqlValue::Text("d_m_c1_\{k}")),
                        ("wallet_id", @driver.SqlValue::Text("w_m_c1_\{k}")),
                        ("amt", @driver.SqlValue::Int(10L)),
                      ]),
                    ),
                  )
                }
              }
            } catch {
              _ => b2_c1_errs_ref.val = b2_c1_errs_ref.val + 1
            }
          }
        }
        @async.now() - t0
      }
      let run_c16 = async fn() -> Int64 {
        let t0 = @async.now()
        @async.with_task_group(fn(group) {
          for k = 0; k < lanes; k = k + 1 {
            let lane = k
            group.spawn_bg(async fn() {
              for i = i_start; i < i_end; i = i + 1 {
                let excl_idx : Int32? = if lane % 4 == 0 && i == excl_i {
                  Some(round_idx * 4 + lane / 4)
                } else {
                  None
                }
                try {
                  match excl_idx {
                    Some(j) =>
                      if j % 2 == 0 {
                        let _ = eng.dispatch(
                          "close_demand",
                          input=@engine.DispatchInput::new(
                            params=Map([
                              (
                                "demand_id",
                                @driver.SqlValue::Text("dx_mc16_\{j}"),
                              ),
                            ]),
                          ),
                        )
                      } else {
                        let _ = eng.dispatch(
                          "freeze_wallet",
                          input=@engine.DispatchInput::new(
                            params=Map([
                              (
                                "wallet_id",
                                @driver.SqlValue::Text("wx_mc16_\{j}"),
                              ),
                            ]),
                          ),
                        )
                      }
                    None => {
                      let _ = eng.dispatch(
                        "place_bid",
                        input=@engine.DispatchInput::new(
                          params=Map([
                            (
                              "bid_id",
                              @driver.SqlValue::Text("bm_c16_\{lane}_\{i}"),
                            ),
                            (
                              "demand_id",
                              @driver.SqlValue::Text("d_m_c16_\{lane}"),
                            ),
                            (
                              "wallet_id",
                              @driver.SqlValue::Text("w_m_c16_\{lane}"),
                            ),
                            ("amt", @driver.SqlValue::Int(10L)),
                          ]),
                        ),
                      )
                    }
                  }
                } catch {
                  err => {
                    b2_c16_errs_w[lane] = b2_c16_errs_w[lane] + 1
                    if b2_first_err.val == "" {
                      b2_first_err.val = "\{err}"
                    }
                  }
                }
              }
            })
          }
        })
        @async.now() - t0
      }
      let (r_dt1, r_dt16) = if r % 2 == 0 {
        let d1 = run_c1()
        let d16 = run_c16()
        (d1, d16)
      } else {
        let d16 = run_c16()
        let d1 = run_c1()
        (d1, d16)
      }
      b2_dt1 = b2_dt1 + r_dt1
      b2_dt16 = b2_dt16 + r_dt16
      b2_ratios.push(
        m3s3_tps(ops_per_round, r_dt16) / m3s3_tps(ops_per_round, r_dt1),
      )
    }

    let b2_c1_errs = b2_c1_errs_ref.val
    let mut b2_c16_errs = 0
    for k = 0; k < lanes; k = k + 1 {
      b2_c16_errs = b2_c16_errs + b2_c16_errs_w[k]
    }
    let b2_tps1 = m3s3_tps(total_ops, b2_dt1)
    let b2_tps16 = m3s3_tps(total_ops, b2_dt16)
    let b2_agg_ratio = b2_tps16 / b2_tps1
    let b2_med_ratio = m3s3_median_ratio(b2_ratios)
    println(
      "[m03_s3_02][diamond-mixed-5pct-excl] ops=\{total_ops} rounds=\{rounds} c1_ms=\{b2_dt1} tps_1=\{b2_tps1} c16_ms=\{b2_dt16} tps_16=\{b2_tps16} agg_ratio=\{b2_agg_ratio}x median_ratio=\{b2_med_ratio}x round_ratios=\{m3s3_format_ratios(b2_ratios)} errs=(\{b2_c1_errs},\{b2_c16_errs})",
    )
    assert_eq(b2_c1_errs, 0)
    if b2_c16_errs != 0 {
      fail("diamond mixed conc=16 errors=\{b2_c16_errs}: \{b2_first_err.val}")
    }
    if !(b2_med_ratio > 1.5) {
      fail(
        "diamond mixed scaling failed: median_ratio=\{b2_med_ratio}x <= 1.5x (agg_ratio=\{b2_agg_ratio}x, tps_16=\{b2_tps16}, tps_1=\{b2_tps1}, rounds=\{m3s3_format_ratios(b2_ratios)})",
      )
    }

    // Verify 100% exact aggregate counters across ALL demands & wallets in DB
    let bad_d = pg.query(
      "SELECT COUNT(*) FROM \"m3s3_demand\" d WHERE d.\"active_holds\" <> (SELECT COUNT(*) FROM \"m3s3_bid_hold\" b WHERE b.\"demand_id\" = d.\"id\" AND b.\"state\" = 'held')",
      [],
    )
    assert_eq(bad_d[0].get_at(0), Some(@driver.SqlValue::Int(0L)))
    let bad_w = pg.query(
      "SELECT COUNT(*) FROM \"m3s3_wallet\" w WHERE w.\"reserved\" <> COALESCE((SELECT SUM(b.\"amt\") FROM \"m3s3_bid_hold\" b WHERE b.\"wallet_id\" = w.\"id\" AND b.\"state\" = 'held'), 0)",
      [],
    )
    assert_eq(bad_w[0].get_at(0), Some(@driver.SqlValue::Int(0L)))
    // Verify all 48 Exclusive cancel targets actually cascaded to 0 active holds
    let cancelled_chk = pg.query(
      "SELECT COUNT(*) FROM \"m3s3_bid_hold\" WHERE \"id\" LIKE 'bx_seed_%' AND \"state\" = 'cancelled'",
      [],
    )
    assert_eq(cancelled_chk[0].get_at(0), Some(@driver.SqlValue::Int(48L)))
  })

  // -------------------------------------------------------------------------
  // Topology C: Escrow account distinct `account_k` (`post_ledger_entry`)
  // -------------------------------------------------------------------------
  @driver.with_isolated_pg_db("m3s3_02_pay", max_connections=18, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let plan = @plan.compile_modules(build_payment_vertical_modules())
    let eng = @engine.Engine::open(pg, plan)
    let init_cents : Int64 = 50000L
    for run_tag in ["c1", "c16"] {
      for k = 0; k < lanes; k = k + 1 {
        let aid = "acc_\{run_tag}_\{k}"
        let _ = eng.dispatch(
          "open_escrow_account",
          input=@engine.DispatchInput::new(
            params=Map([
              ("id", @driver.SqlValue::Text(aid)),
              ("owner_id", @driver.SqlValue::Text("own_\{run_tag}_\{k}")),
            ]),
            now_ms=100000L,
          ),
        )
        let _ = eng.dispatch(
          "post_ledger_entry",
          input=@engine.DispatchInput::new(
            params=Map([
              ("id", @driver.SqlValue::Text("le_init_\{run_tag}_\{k}")),
              ("account_id", @driver.SqlValue::Text(aid)),
              ("entry_seq", @driver.SqlValue::Int(1L)),
              ("signed_delta", pay_dec(init_cents)),
            ]),
            now_ms=100010L,
          ),
        )
      }
    }
    let _ = pg.execute("ANALYZE", [])
    m3s3_warm_pool(pg, 16)

    let c1_errs_ref : Ref[Int32] = { val: 0, }
    let c16_errs_w : Array[Int32] = Array::make(lanes, 0)
    let c16_first_err : Ref[String] = { val: "", }
    let mut dt1 : Int64 = 0L
    let mut dt16 : Int64 = 0L
    let ratios : Array[Double] = []

    for r = 0; r < rounds; r = r + 1 {
      let i_start = r * ops_per_lane_per_round
      let i_end = i_start + ops_per_lane_per_round
      let run_c1 = async fn() -> Int64 {
        let t0 = @async.now()
        for k = 0; k < lanes; k = k + 1 {
          for i = i_start; i < i_end; i = i + 1 {
            try {
              let _ = eng.dispatch(
                "post_ledger_entry",
                input=@engine.DispatchInput::new(
                  params=Map([
                    ("id", @driver.SqlValue::Text("le_c1_\{k}_\{i}")),
                    ("account_id", @driver.SqlValue::Text("acc_c1_\{k}")),
                    ("entry_seq", @driver.SqlValue::Int((i + 2).to_int64())),
                    ("signed_delta", pay_dec(100L)),
                  ]),
                  now_ms=200000L + (k * 100 + i).to_int64(),
                ),
              )
            } catch {
              _ => c1_errs_ref.val = c1_errs_ref.val + 1
            }
          }
        }
        @async.now() - t0
      }
      let run_c16 = async fn() -> Int64 {
        let t0 = @async.now()
        @async.with_task_group(fn(group) {
          for k = 0; k < lanes; k = k + 1 {
            let lane = k
            group.spawn_bg(async fn() {
              for i = i_start; i < i_end; i = i + 1 {
                try {
                  let _ = eng.dispatch(
                    "post_ledger_entry",
                    input=@engine.DispatchInput::new(
                      params=Map([
                        ("id", @driver.SqlValue::Text("le_c16_\{lane}_\{i}")),
                        (
                          "account_id",
                          @driver.SqlValue::Text("acc_c16_\{lane}"),
                        ),
                        ("entry_seq", @driver.SqlValue::Int((i + 2).to_int64())),
                        ("signed_delta", pay_dec(100L)),
                      ]),
                      now_ms=300000L + (lane * 100 + i).to_int64(),
                    ),
                  )
                } catch {
                  err => {
                    c16_errs_w[lane] = c16_errs_w[lane] + 1
                    if c16_first_err.val == "" {
                      c16_first_err.val = "\{err}"
                    }
                  }
                }
              }
            })
          }
        })
        @async.now() - t0
      }
      let (r_dt1, r_dt16) = if r % 2 == 0 {
        let d1 = run_c1()
        let d16 = run_c16()
        (d1, d16)
      } else {
        let d16 = run_c16()
        let d1 = run_c1()
        (d1, d16)
      }
      dt1 = dt1 + r_dt1
      dt16 = dt16 + r_dt16
      ratios.push(
        m3s3_tps(ops_per_round, r_dt16) / m3s3_tps(ops_per_round, r_dt1),
      )
    }

    let c1_errs = c1_errs_ref.val
    let mut c16_errs = 0
    for k = 0; k < lanes; k = k + 1 {
      c16_errs = c16_errs + c16_errs_w[k]
    }
    let tps1 = m3s3_tps(total_ops, dt1)
    let tps16 = m3s3_tps(total_ops, dt16)
    let agg_ratio = tps16 / tps1
    let med_ratio = m3s3_median_ratio(ratios)
    println(
      "[m03_s3_02][escrow-distinct] ops=\{total_ops} rounds=\{rounds} c1_ms=\{dt1} tps_1=\{tps1} c16_ms=\{dt16} tps_16=\{tps16} agg_ratio=\{agg_ratio}x median_ratio=\{med_ratio}x round_ratios=\{m3s3_format_ratios(ratios)} errs=(\{c1_errs},\{c16_errs})",
    )
    assert_eq(c1_errs, 0)
    if c16_errs != 0 {
      fail("escrow distinct conc=16 errors=\{c16_errs}: \{c16_first_err.val}")
    }
    if !(med_ratio > 1.5) {
      fail(
        "escrow distinct scaling failed: median_ratio=\{med_ratio}x <= 1.5x (agg_ratio=\{agg_ratio}x, tps_16=\{tps16}, tps_1=\{tps1}, rounds=\{m3s3_format_ratios(ratios)})",
      )
    }
    let acc_rows = eng.read_table("pay_escrow_account")
    let expected_bal = init_cents + ops_per_lane.to_int64() * 100L
    let expected_cnt = 1L + ops_per_lane.to_int64()
    for run_tag in ["c1", "c16"] {
      for k = 0; k < lanes; k = k + 1 {
        let r = pay_find_row(acc_rows, "acc_\{run_tag}_\{k}")
        assert_eq(pay_row_dec_cents(r, "balance"), expected_bal)
        assert_eq(pay_row_int_opt(r, "entry_count"), Some(expected_cnt))
      }
    }
  })
}
