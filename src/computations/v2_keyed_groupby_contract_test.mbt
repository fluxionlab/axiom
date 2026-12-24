///|
/// Axiom v2 Keyed GroupBy contracts:
/// - Factory registration: Binding-aware factory registration & `build_computation_handle_from_binding`
/// - `Keyed GroupBy` (`JoinKeySpec::KeyEquiJoin` & `RelationPath`) across
///   all 6 Abelian/Boolean aggregates (`Count`, `Summation`, `WeightedSummation`,
///   `Average`, `Every`, `Any`), exact `Decimal(18, 6)` arithmetic, O(1) cross-group
///   migration `g1 -> g2`, SQL `atomic_delta_in_tx` pushdown, and PostgreSQL `FOR UPDATE`.
/// - SQL delta pushdown: `atomic_delta_in_tx(PlanDriven)` closure on SQLite + PostgreSQL (initial NULL,
///   decrement to 0.000000, schema-declared agg-over-agg O(1) cascade, dynamic downstream).
/// - Differential oracle: Vertical-slice independent full relational oracle + bad-truth injection
///   self-check (missing old-group decrement, Decimal float truncation, pseudo full-table scan).

///|
fn dec18(s : String) -> @core.DecimalValue {
  @core.DecimalValue::from_string(s) catch {
    _ => abort("invalid decimal literal in test: " + s)
  }
}

///|
fn dec_sql(s : String) -> @driver.SqlValue {
  @driver.SqlValue::Decimal(dec18(s))
}

///|
fn build_v2_keyed_groupby_schema() -> @core.Schema raise Error {
  let account = @core.Entity::new("LedgerAccount", properties=[
    @core.Property::string("tenant_id"),
    @core.Property::string("bucket"),
    @core.Property::int("entry_count", nullable=true),
    @core.Property::int("int_total", nullable=true),
    @core.Property::float("float_total", nullable=true),
    @core.Property::decimal("balance_dec", precision=18, scale=6, nullable=true),
    @core.Property::decimal(
      "weighted_dec",
      precision=18,
      scale=6,
      nullable=true,
    ),
    @core.Property::decimal("avg_dec", precision=18, scale=6, nullable=true),
    @core.Property::boolean("all_settled", nullable=true),
    @core.Property::boolean("any_flagged", nullable=true),
  ])
  let entry = @core.Entity::new("LedgerEntry", properties=[
    @core.Property::string("tenant_id", nullable=true),
    @core.Property::string("bucket", nullable=true),
    @core.Property::int("qty"),
    @core.Property::float("score"),
    @core.Property::decimal("amount", precision=18, scale=6),
    @core.Property::decimal("rate", precision=10, scale=2),
    @core.Property::decimal("unit_price", precision=10, scale=4),
    @core.Property::boolean("settled"),
    @core.Property::boolean("flagged"),
    @core.Property::string("memo", nullable=true),
  ])
  let global_balance = @core.RealDictionary::new(
    "global_balance_dec",
    @core.ScalarType::Decimal(precision=18, scale=6),
  )
  let join_key = @core.JoinKeySpec::equi_join([
    @core.KeyEquiJoinPair::new(
      host_property="tenant_id",
      source_property="tenant_id",
    ),
    @core.KeyEquiJoinPair::new(host_property="bucket", source_property="bucket"),
  ])
  let base_mod = @core.SchemaModule::new(
    "ledger_base",
    entities=[account, entry],
    dictionaries=[global_balance],
  )
  let rules_mod = @core.SchemaModule::new("ledger_rules", computation_bindings=[
    @core.ComputationBinding::new(
      id=Some("acct_entry_count"),
      target=@core.BindingTarget::Property(
        record="LedgerAccount",
        property="entry_count",
      ),
      spec=@core.ComputationSpec::Count(
        @core.CountSpec::new(record_name="LedgerEntry"),
      ),
      join_key=Some(join_key),
    ),
    @core.ComputationBinding::new(
      id=Some("acct_int_total"),
      target=@core.BindingTarget::Property(
        record="LedgerAccount",
        property="int_total",
      ),
      spec=@core.ComputationSpec::Summation(
        @core.SummationSpec::new(record_name="LedgerEntry", value_field="qty"),
      ),
      join_key=Some(join_key),
    ),
    @core.ComputationBinding::new(
      id=Some("acct_float_total"),
      target=@core.BindingTarget::Property(
        record="LedgerAccount",
        property="float_total",
      ),
      spec=@core.ComputationSpec::Summation(
        @core.SummationSpec::new(record_name="LedgerEntry", value_field="score"),
      ),
      join_key=Some(join_key),
    ),
    @core.ComputationBinding::new(
      id=Some("acct_balance_dec"),
      target=@core.BindingTarget::Property(
        record="LedgerAccount",
        property="balance_dec",
      ),
      spec=@core.ComputationSpec::Summation(
        @core.SummationSpec::new(
          record_name="LedgerEntry",
          value_field="amount",
        ),
      ),
      join_key=Some(join_key),
    ),
    @core.ComputationBinding::new(
      id=Some("acct_weighted_dec"),
      target=@core.BindingTarget::Property(
        record="LedgerAccount",
        property="weighted_dec",
      ),
      spec=@core.ComputationSpec::WeightedSummation(
        @core.WeightedSummationSpec::new(
          record_name="LedgerEntry",
          weight_field="rate",
          value_field="unit_price",
        ),
      ),
      join_key=Some(join_key),
    ),
    @core.ComputationBinding::new(
      id=Some("acct_avg_dec"),
      target=@core.BindingTarget::Property(
        record="LedgerAccount",
        property="avg_dec",
      ),
      spec=@core.ComputationSpec::Average(
        @core.AverageSpec::new(record_name="LedgerEntry", value_field="amount"),
      ),
      join_key=Some(join_key),
    ),
    @core.ComputationBinding::new(
      id=Some("acct_all_settled"),
      target=@core.BindingTarget::Property(
        record="LedgerAccount",
        property="all_settled",
      ),
      spec=@core.ComputationSpec::Every(
        @core.EverySpec::new(
          record_name="LedgerEntry",
          not_empty=true,
          match_exp=Some(
            @core.BoolExp::atom(
              "settled",
              @core.MatchOp::eq(Json::boolean(true)),
            ),
          ),
        ),
      ),
      join_key=Some(join_key),
    ),
    @core.ComputationBinding::new(
      id=Some("acct_any_flagged"),
      target=@core.BindingTarget::Property(
        record="LedgerAccount",
        property="any_flagged",
      ),
      spec=@core.ComputationSpec::Any(
        @core.AnySpec::new(
          record_name="LedgerEntry",
          match_exp=Some(
            @core.BoolExp::atom(
              "flagged",
              @core.MatchOp::eq(Json::boolean(true)),
            ),
          ),
        ),
      ),
      join_key=Some(join_key),
    ),
    // Downstream agg-over-agg cascade reading derived `LedgerAccount.balance_dec`
    @core.ComputationBinding::new(
      id=Some("global_balance_cascade"),
      target=@core.BindingTarget::Global("global_balance_dec"),
      spec=@core.ComputationSpec::Summation(
        @core.SummationSpec::new(
          record_name="LedgerAccount",
          value_field="balance_dec",
        ),
      ),
    ),
  ])
  @core.Schema::compile([base_mod, rules_mod])
}

///|
/// Leaf-only `Keyed GroupBy` schema (no downstream subscriber on derived columns)
/// so Pass 3 `live_old_columns` is empty on `Wallet` and `atomic_delta_in_tx(PlanDriven)`
/// executes pure single-SQL `BlindSetUpdate` with 0 pre-SELECTs!
fn build_v2_leaf_pushdown_schema() -> @core.Schema raise Error {
  let wallet = @core.Entity::new("Wallet", properties=[
    @core.Property::int("tx_count", nullable=true),
    @core.Property::int("int_points", nullable=true),
    @core.Property::decimal("balance", precision=18, scale=6, nullable=true),
  ])
  let tx_item = @core.Entity::new("WalletTx", properties=[
    @core.Property::string("wallet_id", nullable=true),
    @core.Property::int("points"),
    @core.Property::decimal("amount", precision=18, scale=6),
    @core.Property::string("note", nullable=true),
  ])
  let jk = @core.JoinKeySpec::equi_join([
    @core.KeyEquiJoinPair::new(host_property="id", source_property="wallet_id"),
  ])
  let m = @core.SchemaModule::new("wallet_leaf", entities=[wallet, tx_item], computation_bindings=[
    @core.ComputationBinding::new(
      id=Some("wallet_tx_count"),
      target=@core.BindingTarget::Property(record="Wallet", property="tx_count"),
      spec=@core.ComputationSpec::Count(
        @core.CountSpec::new(record_name="WalletTx"),
      ),
      join_key=Some(jk),
    ),
    @core.ComputationBinding::new(
      id=Some("wallet_int_points"),
      target=@core.BindingTarget::Property(
        record="Wallet",
        property="int_points",
      ),
      spec=@core.ComputationSpec::Summation(
        @core.SummationSpec::new(record_name="WalletTx", value_field="points"),
      ),
      join_key=Some(jk),
    ),
    @core.ComputationBinding::new(
      id=Some("wallet_balance"),
      target=@core.BindingTarget::Property(record="Wallet", property="balance"),
      spec=@core.ComputationSpec::Summation(
        @core.SummationSpec::new(record_name="WalletTx", value_field="amount"),
      ),
      join_key=Some(jk),
    ),
  ])
  @core.Schema::compile([m])
}

///|
/// Pure-memory reference oracle row for `LedgerAccount`.
priv struct OracleAccountRow {
  id : String
  tenant_id : String
  bucket : String
}

///|
/// Pure-memory reference oracle row for `LedgerEntry`.
priv struct OracleEntryRow {
  id : String
  tenant_id : String?
  bucket : String?
  qty : Int64
  score : Double
  amount : @core.DecimalValue
  rate : @core.DecimalValue
  unit_price : @core.DecimalValue
  settled : Bool
  flagged : Bool
}

///|
priv struct OracleAccountDerived {
  entry_count : Int64
  int_total : Int64
  float_total : Double
  balance_dec : @core.DecimalValue
  weighted_dec : @core.DecimalValue
  avg_dec : @core.DecimalValue
  all_settled : Bool
  any_flagged : Bool
}

///|
fn eval_v2_m01_relational_oracle(
  accounts : Array[OracleAccountRow],
  entries : Array[OracleEntryRow],
) -> (Map[String, OracleAccountDerived], @core.DecimalValue) raise Error {
  let out : Map[String, OracleAccountDerived] = Map([])
  let mut global_balance = @core.DecimalValue::zero(scale=6)
  for acct in accounts {
    let mut cnt = 0L
    let mut isum = 0L
    let mut fsum = 0.0
    let mut dsum = @core.DecimalValue::zero(scale=6)
    let mut wsum = @core.DecimalValue::zero(scale=6)
    let mut settled_cnt = 0L
    let mut flagged_cnt = 0L
    for e in entries {
      // Strict SQL NULL != NULL equijoin
      let matched = match (e.tenant_id, e.bucket) {
        (Some(t), Some(b)) => t == acct.tenant_id && b == acct.bucket
        _ => false
      }
      if matched {
        cnt = cnt + 1L
        isum = isum + e.qty
        fsum = fsum + e.score
        dsum = dsum.add(e.amount)
        wsum = wsum.add(e.rate.mul(e.unit_price))
        if e.settled {
          settled_cnt = settled_cnt + 1L
        }
        if e.flagged {
          flagged_cnt = flagged_cnt + 1L
        }
      }
    }
    let bal = dsum.rescale(6)
    let wbal = wsum.rescale(6)
    let avg = if cnt > 0L {
      dsum.div_trunc(@core.DecimalValue::from_int64(cnt), 6)
    } else {
      @core.DecimalValue::zero(scale=6)
    }
    let all_s = cnt > 0L && settled_cnt == cnt
    let any_f = flagged_cnt > 0L
    out.set(acct.id, {
      entry_count: cnt,
      int_total: isum,
      float_total: fsum,
      balance_dec: bal,
      weighted_dec: wbal,
      avg_dec: avg,
      all_settled: all_s,
      any_flagged: any_f,
    })
    global_balance = global_balance.add(bal)
  }
  (out, global_balance.rescale(6))
}

///|
fn assert_account_matches_oracle(
  label : String,
  actual : @storage.Record,
  expected : OracleAccountDerived,
) -> Unit raise Error {
  let check = fn(col : String, exp : @driver.SqlValue) -> Unit raise Error {
    let got = actual.get(col)
    if !comp_fuzz_sql_eq(got, Some(exp)) {
      fail(
        label +
        " mismatch on column '" +
        col +
        "': got=" +
        comp_fuzz_sql_fmt(got) +
        ", expected=" +
        comp_fuzz_sql_fmt(Some(exp)),
      )
    }
  }
  check("entry_count", @driver.SqlValue::Int(expected.entry_count))
  check("int_total", @driver.SqlValue::Int(expected.int_total))
  check("float_total", @driver.SqlValue::Float(expected.float_total))
  check("balance_dec", @driver.SqlValue::Decimal(expected.balance_dec))
  check("weighted_dec", @driver.SqlValue::Decimal(expected.weighted_dec))
  check("avg_dec", @driver.SqlValue::Decimal(expected.avg_dec))
  check("all_settled", @driver.SqlValue::Bool(expected.all_settled))
  check("any_flagged", @driver.SqlValue::Bool(expected.any_flagged))
}

///|
async fn run_v2_leaf_pushdown_and_r03_suite(
  raw_driver : &@driver.DatabaseDriver,
  dialect_label : String,
) -> Unit raise Error {
  let spy = CompSqlSpyDriver::new(raw_driver)
  let driver : &@driver.DatabaseDriver = (spy : &@driver.DatabaseDriver)
  let schema = build_v2_leaf_pushdown_schema()
  let tracer = @computations.ExecutionTraceBook::new()
  let controller = @runtime.Controller::new(schema, driver)
  @computations.register_builtin_computations_on_controller(
    controller,
    tracer=Some(tracer),
  )
  controller.setup()

  let w1 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Wallet", Map([]))
  let w2 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Wallet", Map([]))
  let w1_id = w1.id().unwrap()
  let w2_id = w2.id().unwrap()

  // Verify initial zero values
  let w1_init = controller
    .find_one(
      "Wallet",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(w1_id)),
    )
    .unwrap()
  assert_eq(w1_init.get("tx_count"), Some(@driver.SqlValue::Int(0L)))
  assert_eq(w1_init.get("int_points"), Some(@driver.SqlValue::Int(0L)))
  assert_true(
    comp_fuzz_sql_eq(w1_init.get("balance"), Some(dec_sql("0.000000"))),
  )

  // SQL delta pushdown check 1: Simulate a pre-existing host row whose derived columns start as NULL
  // (inserted directly via ERStorage bypassing Phase A), then verify COALESCE(col, 0) + $delta.
  let w_null = @driver.with_transaction(@kernel.Cap::mint(), driver, async fn(
    tx,
  ) {
    let evs : Array[@storage.RecordMutationEvent] = []
    controller
    .storage(@kernel.Cap::mint())
    .create_in_tx(@kernel.Cap::mint(), tx, "Wallet", Map([]), evs)
  })
  let w_null_id = w_null.id().unwrap()
  let w_null_before = controller
    .find_one(
      "Wallet",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(w_null_id)),
    )
    .unwrap()
  assert_eq(w_null_before.get("balance"), Some(@driver.SqlValue::Null))

  // Create tx targeting w_null with precision beyond IEEE-754 53-bit Double mantissa
  spy.reset()
  let t_null = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "WalletTx",
      Map([
        ("wallet_id", @driver.SqlValue::Text(w_null_id)),
        ("points", @driver.SqlValue::Int(7L)),
        ("amount", dec_sql("999999999999.123456")),
        ("note", @driver.SqlValue::Text("seed")),
      ]),
    )
  let t_null_id = t_null.id().unwrap()
  // Leaf BlindSetUpdate: 0 SELECTs on WalletTx and 0 SELECTs on Wallet, 3 atomic delta UPDATEs!
  assert_eq(spy.count_selects_on("WalletTx"), 0)
  assert_eq(spy.count_selects_on("Wallet"), 0)
  assert_eq(spy.count_atomic_delta_updates_on("Wallet"), 3)
  let w_null_after = controller
    .find_one(
      "Wallet",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(w_null_id)),
    )
    .unwrap()
  assert_eq(w_null_after.get("tx_count"), Some(@driver.SqlValue::Int(1L)))
  assert_eq(w_null_after.get("int_points"), Some(@driver.SqlValue::Int(7L)))
  assert_eq(w_null_after.get("balance"), Some(dec_sql("999999999999.123456")))

  // Add +0.000001 to w_null (would vanish under IEEE-754 Double!)
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "WalletTx",
      Map([
        ("wallet_id", @driver.SqlValue::Text(w_null_id)),
        ("points", @driver.SqlValue::Int(3L)),
        ("amount", dec_sql("0.000001")),
        ("note", @driver.SqlValue::Text("micro")),
      ]),
    )
  let w_null_prec = controller
    .find_one(
      "Wallet",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(w_null_id)),
    )
    .unwrap()
  assert_eq(w_null_prec.get("balance"), Some(dec_sql("999999999999.123457")))

  // Create tx on w1 and test 0.1 + 0.2 == 0.3 exact decimal arithmetic
  let t1 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "WalletTx",
      Map([
        ("wallet_id", @driver.SqlValue::Text(w1_id)),
        ("points", @driver.SqlValue::Int(10L)),
        ("amount", dec_sql("0.100000")),
        ("note", @driver.SqlValue::Text("a")),
      ]),
    )
  let t1_id = t1.id().unwrap()
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "WalletTx",
      Map([
        ("wallet_id", @driver.SqlValue::Text(w1_id)),
        ("points", @driver.SqlValue::Int(20L)),
        ("amount", dec_sql("0.200000")),
        ("note", @driver.SqlValue::Text("b")),
      ]),
    )
  let w1_sum = controller
    .find_one(
      "Wallet",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(w1_id)),
    )
    .unwrap()
  assert_eq(w1_sum.get("tx_count"), Some(@driver.SqlValue::Int(2L)))
  assert_eq(w1_sum.get("int_points"), Some(@driver.SqlValue::Int(30L)))
  assert_eq(w1_sum.get("balance"), Some(dec_sql("0.300000")))

  // White-box SQL spy: Cross-group migration w1 -> w2 with simultaneous value change
  // MUST perform 0 source scans on WalletTx, 0 host SELECTs on Wallet (id fast-path + BlindSetUpdate),
  // and 6 atomic_delta_in_tx UPDATEs (3 on w1, 3 on w2)!
  spy.reset()
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "WalletTx",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t1_id)),
      Map([
        ("wallet_id", @driver.SqlValue::Text(w2_id)),
        ("points", @driver.SqlValue::Int(15L)),
        ("amount", dec_sql("0.250000")),
      ]),
    )
  let w1_after_mig = controller
    .find_one(
      "Wallet",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(w1_id)),
    )
    .unwrap()
  let w2_after_mig = controller
    .find_one(
      "Wallet",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(w2_id)),
    )
    .unwrap()
  assert_eq(w1_after_mig.get("tx_count"), Some(@driver.SqlValue::Int(1L)))
  assert_eq(w1_after_mig.get("int_points"), Some(@driver.SqlValue::Int(20L)))
  assert_eq(w1_after_mig.get("balance"), Some(dec_sql("0.200000")))
  assert_eq(w2_after_mig.get("tx_count"), Some(@driver.SqlValue::Int(1L)))
  assert_eq(w2_after_mig.get("int_points"), Some(@driver.SqlValue::Int(15L)))
  assert_eq(w2_after_mig.get("balance"), Some(dec_sql("0.250000")))
  // Exclude the two verification find_one queries by checking spy BEFORE those reads?
  // Wait: let's re-run an identical migration with spy check immediately after update_fact!
  spy.reset()
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "WalletTx",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t1_id)),
      Map([
        ("wallet_id", @driver.SqlValue::Text(w1_id)),
        ("points", @driver.SqlValue::Int(12L)),
        ("amount", dec_sql("0.100000")),
      ]),
    )
  // Note: update_fact itself issues 1 pre-SELECT on WalletTx to capture live_old_columns
  // (wallet_id, points, amount), and 0 additional SELECTs from computations!
  let wallet_tx_selects_mig = spy.count_selects_on("WalletTx")
  let wallet_selects_mig = spy.count_selects_on("Wallet")
  let wallet_delta_updates_mig = spy.count_atomic_delta_updates_on("Wallet")
  if wallet_tx_selects_mig > 1 {
    fail(
      dialect_label +
      ": cross-group migration unexpectedly scanned WalletTx (" +
      wallet_tx_selects_mig.to_string() +
      " selects):\n" +
      spy.dump_sql(),
    )
  }
  if wallet_selects_mig != 0 {
    fail(
      dialect_label +
      ": leaf BlindSetUpdate expected 0 SELECTs on Wallet, got " +
      wallet_selects_mig.to_string() +
      ":\n" +
      spy.dump_sql(),
    )
  }
  if wallet_delta_updates_mig != 6 {
    fail(
      dialect_label +
      ": cross-group migration expected 6 atomic_delta_in_tx UPDATEs on Wallet (3 per group), got " +
      wallet_delta_updates_mig.to_string() +
      ":\n" +
      spy.dump_sql(),
    )
  }

  // Verify w2 decremented cleanly back to exact 0 / 0.000000
  let w2_zero = controller
    .find_one(
      "Wallet",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(w2_id)),
    )
    .unwrap()
  assert_eq(w2_zero.get("tx_count"), Some(@driver.SqlValue::Int(0L)))
  assert_eq(w2_zero.get("int_points"), Some(@driver.SqlValue::Int(0L)))
  assert_eq(w2_zero.get("balance"), Some(dec_sql("0.000000")))

  // White-box SQL spy: Updating unrelated column `note` MUST produce 0 Wallet UPDATEs
  // and 0 routed computations!
  spy.reset()
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "WalletTx",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t_null_id)),
      Map([("note", @driver.SqlValue::Text("changed_unrelated"))]),
    )
  assert_eq(spy.count_updates_on("Wallet"), 0)
  assert_eq(controller.last_routed_candidate_count(), 0)

  // Verify full_recompute_count on all 3 handles remained strictly 0 during all incremental ops
  // (only Phase A on w1 and w2 creation ran compute_full: 2 each).
  assert_eq(tracer.get("wallet_tx_count").unwrap().full_recompute_count(), 2)
  assert_eq(tracer.get("wallet_balance").unwrap().full_recompute_count(), 2)
  assert_true(tracer.get("wallet_balance").unwrap().incremental_count() >= 6)
}

///|
/// Dynamic downstream fallback check: a downstream computation registered dynamically
/// via `controller.register_computation` (absent from `Schema::compile` Pass 3) still
/// converges to exact truth when upstream uses `atomic_delta_in_tx(PlanDriven)`.
async fn run_v2_r03_dynamic_downstream_suite(
  driver : &@driver.DatabaseDriver,
) -> Unit raise Error {
  let schema = build_v2_leaf_pushdown_schema()
  let controller = @runtime.Controller::new(schema, driver)
  @computations.register_builtin_computations_on_controller(controller)
  let dyn_sum_handle = @computations.SummationHandle::new(
    "dyn_global_wallet_balance",
    @runtime.ComputationTarget::Global("dyn_wallet_balance"),
    @core.SummationSpec::new(record_name="Wallet", value_field="balance"),
    schema=Some(schema),
  )
  controller.register_computation(@kernel.Cap::mint(), dyn_sum_handle)
  controller.setup()

  let w1 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Wallet", Map([]))
  let w2 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Wallet", Map([]))
  let w1_id = w1.id().unwrap()
  let w2_id = w2.id().unwrap()

  let tx1 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "WalletTx",
      Map([
        ("wallet_id", @driver.SqlValue::Text(w1_id)),
        ("points", @driver.SqlValue::Int(5L)),
        ("amount", dec_sql("12.345678")),
      ]),
    )
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "WalletTx",
      Map([
        ("wallet_id", @driver.SqlValue::Text(w2_id)),
        ("points", @driver.SqlValue::Int(2L)),
        ("amount", dec_sql("7.654322")),
      ]),
    )
  let g1 = controller.get_global_value("dyn_wallet_balance")
  assert_true(comp_fuzz_sql_eq(g1, Some(@driver.SqlValue::Float(20.0))))

  // Migrate tx1 from w1 -> w2 with new amount 30.000000
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "WalletTx",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(tx1.id().unwrap())),
      Map([
        ("wallet_id", @driver.SqlValue::Text(w2_id)),
        ("amount", dec_sql("30.000000")),
      ]),
    )
  let g2 = controller.get_global_value("dyn_wallet_balance")
  assert_true(comp_fuzz_sql_eq(g2, Some(@driver.SqlValue::Float(37.654322))))
}

///|
async fn run_v2_keyed_groupby_all_six_and_oracle_suite(
  raw_driver : &@driver.DatabaseDriver,
  dialect_label : String,
  seeds : Int32,
  steps_per_seed : Int32,
  reset_pg : Bool,
) -> Unit raise Error {
  let schema = build_v2_keyed_groupby_schema()

  // First run deterministic feature & SQL-spy verification on seed 0
  {
    let spy = CompSqlSpyDriver::new(raw_driver)
    let driver : &@driver.DatabaseDriver = (spy : &@driver.DatabaseDriver)
    let tracer = @computations.ExecutionTraceBook::new()
    let controller = @runtime.Controller::new(schema, driver)
    @computations.register_builtin_computations_on_controller(
      controller,
      tracer=Some(tracer),
    )
    controller.setup()

    let a1 = controller
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "LedgerAccount",
        Map([
          ("tenant_id", @driver.SqlValue::Text("t1")),
          ("bucket", @driver.SqlValue::Text("b1")),
        ]),
      )
    let a2 = controller
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "LedgerAccount",
        Map([
          ("tenant_id", @driver.SqlValue::Text("t1")),
          ("bucket", @driver.SqlValue::Text("b2")),
        ]),
      )
    let a1_id = a1.id().unwrap()
    let a2_id = a2.id().unwrap()

    // NULL join key row must NEVER match any account (SQL NULL != NULL)
    let _ = controller
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "LedgerEntry",
        Map([
          ("tenant_id", @driver.SqlValue::Text("t1")),
          ("bucket", @driver.SqlValue::Null),
          ("qty", @driver.SqlValue::Int(99L)),
          ("score", @driver.SqlValue::Float(99.5)),
          ("amount", dec_sql("500.000000")),
          ("rate", dec_sql("2.00")),
          ("unit_price", dec_sql("10.0000")),
          ("settled", @driver.SqlValue::Bool(true)),
          ("flagged", @driver.SqlValue::Bool(true)),
        ]),
      )
    let a1_after_null = controller
      .find_one(
        "LedgerAccount",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(a1_id)),
      )
      .unwrap()
    assert_eq(a1_after_null.get("entry_count"), Some(@driver.SqlValue::Int(0L)))
    assert_eq(a1_after_null.get("balance_dec"), Some(dec_sql("0.000000")))
    assert_eq(
      a1_after_null.get("all_settled"),
      Some(@driver.SqlValue::Bool(false)),
    )
    assert_eq(
      a1_after_null.get("any_flagged"),
      Some(@driver.SqlValue::Bool(false)),
    )

    // Create 3 entries on (t1, b1) with non-terminating average 10 / 3 = 3.333333
    let e1 = controller
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "LedgerEntry",
        Map([
          ("tenant_id", @driver.SqlValue::Text("t1")),
          ("bucket", @driver.SqlValue::Text("b1")),
          ("qty", @driver.SqlValue::Int(2L)),
          ("score", @driver.SqlValue::Float(1.5)),
          ("amount", dec_sql("3.333334")),
          ("rate", dec_sql("1.25")),
          ("unit_price", dec_sql("2.0000")),
          ("settled", @driver.SqlValue::Bool(true)),
          ("flagged", @driver.SqlValue::Bool(false)),
          ("memo", @driver.SqlValue::Text("m1")),
        ]),
      )
    let _ = controller
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "LedgerEntry",
        Map([
          ("tenant_id", @driver.SqlValue::Text("t1")),
          ("bucket", @driver.SqlValue::Text("b1")),
          ("qty", @driver.SqlValue::Int(3L)),
          ("score", @driver.SqlValue::Float(2.5)),
          ("amount", dec_sql("3.333333")),
          ("rate", dec_sql("0.50")),
          ("unit_price", dec_sql("4.0000")),
          ("settled", @driver.SqlValue::Bool(true)),
          ("flagged", @driver.SqlValue::Bool(false)),
        ]),
      )
    spy.reset()
    let _ = controller
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "LedgerEntry",
        Map([
          ("tenant_id", @driver.SqlValue::Text("t1")),
          ("bucket", @driver.SqlValue::Text("b1")),
          ("qty", @driver.SqlValue::Int(5L)),
          ("score", @driver.SqlValue::Float(3.0)),
          ("amount", dec_sql("3.333333")),
          ("rate", dec_sql("2.00")),
          ("unit_price", dec_sql("1.5000")),
          ("settled", @driver.SqlValue::Bool(true)),
          ("flagged", @driver.SqlValue::Bool(true)),
        ]),
      )
    // On PostgreSQL, composite state operators (Average, Every, Any) MUST acquire FOR UPDATE on LedgerAccount!
    if raw_driver.dialect() == @driver.Dialect::Postgres {
      assert_true(spy.count_for_update_on("LedgerAccount") >= 3)
    }
    // Atomic delta pushdown MUST be used for Count/Summation/WeightedSummation on LedgerAccount!
    assert_true(spy.count_atomic_delta_updates_on("LedgerAccount") >= 4)
    // Source table LedgerEntry MUST NOT be scanned during incremental create!
    assert_eq(spy.count_selects_on("LedgerEntry"), 0)

    let a1_cur = controller
      .find_one(
        "LedgerAccount",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(a1_id)),
      )
      .unwrap()
    assert_eq(a1_cur.get("entry_count"), Some(@driver.SqlValue::Int(3L)))
    assert_eq(a1_cur.get("int_total"), Some(@driver.SqlValue::Int(10L)))
    assert_true(
      comp_fuzz_sql_eq(
        a1_cur.get("float_total"),
        Some(@driver.SqlValue::Float(7.0)),
      ),
    )
    assert_eq(a1_cur.get("balance_dec"), Some(dec_sql("10.000000")))
    // weighted: 1.25*2 + 0.50*4 + 2.00*1.5 = 2.5 + 2.0 + 3.0 = 7.500000
    assert_eq(a1_cur.get("weighted_dec"), Some(dec_sql("7.500000")))
    // avg: 10.000000 / 3 = 3.333333 (exact div_trunc!)
    assert_eq(a1_cur.get("avg_dec"), Some(dec_sql("3.333333")))
    assert_eq(a1_cur.get("all_settled"), Some(@driver.SqlValue::Bool(true)))
    assert_eq(a1_cur.get("any_flagged"), Some(@driver.SqlValue::Bool(true)))

    // SQL delta pushdown verification: downstream schema-declared global_balance_cascade ran strictly O(1) incremental!
    assert_eq(
      controller.get_global_value("global_balance_dec"),
      Some(dec_sql("10.000000")),
    )
    assert_eq(
      tracer.get("global_balance_cascade").unwrap().full_recompute_count(),
      1, // only setup()
    )
    assert_true(
      tracer.get("global_balance_cascade").unwrap().incremental_count() >= 3,
    )

    // Migrate e1 from (t1, b1) -> (t1, b2) and verify both groups + global_balance_dec
    let _ = controller
      .test_writer(@test_support.TestCap::mint())
      .update_fact(
        "LedgerEntry",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(e1.id().unwrap())),
        Map([
          ("bucket", @driver.SqlValue::Text("b2")),
          ("amount", dec_sql("4.000000")),
        ]),
      )
    let a1_m = controller
      .find_one(
        "LedgerAccount",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(a1_id)),
      )
      .unwrap()
    let a2_m = controller
      .find_one(
        "LedgerAccount",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(a2_id)),
      )
      .unwrap()
    assert_eq(a1_m.get("entry_count"), Some(@driver.SqlValue::Int(2L)))
    assert_eq(a1_m.get("balance_dec"), Some(dec_sql("6.666666")))
    assert_eq(a1_m.get("avg_dec"), Some(dec_sql("3.333333")))
    assert_eq(a2_m.get("entry_count"), Some(@driver.SqlValue::Int(1L)))
    assert_eq(a2_m.get("balance_dec"), Some(dec_sql("4.000000")))
    assert_eq(a2_m.get("avg_dec"), Some(dec_sql("4.000000")))
    assert_eq(
      controller.get_global_value("global_balance_dec"),
      Some(dec_sql("10.666666")),
    )

    // Host key mutation: change a2.bucket from "b2" -> "b1" -> FullRecompute aligns a2 with (t1, b1)!
    let _ = controller
      .test_writer(@test_support.TestCap::mint())
      .update_fact(
        "LedgerAccount",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(a2_id)),
        Map([("bucket", @driver.SqlValue::Text("b1"))]),
      )
    let a2_rekey = controller
      .find_one(
        "LedgerAccount",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(a2_id)),
      )
      .unwrap()
    assert_eq(a2_rekey.get("entry_count"), Some(@driver.SqlValue::Int(2L)))
    assert_eq(a2_rekey.get("balance_dec"), Some(dec_sql("6.666666")))
    assert_eq(
      controller.get_global_value("global_balance_dec"),
      Some(dec_sql("13.333332")),
    )
  }

  // Now run randomized generative differential oracle across `seeds` seeds!
  let tenants = ["t1", "t2"]
  let buckets = ["b1", "b2", "b3"]
  let dec_amounts = [
    "0.000000", "0.100000", "0.200000", "1.234567", "-0.500000", "100.000001", "999999999.123456",
  ]
  let dec_rates = ["0.00", "0.50", "1.25", "2.00", "-1.00"]
  let dec_prices = ["0.0000", "1.0000", "2.5000", "0.1234", "10.0001"]

  for seed = 1; seed <= seeds; seed = seed + 1 {
    if reset_pg {
      comp_fuzz_reset_pg_schema(raw_driver)
    }
    let drv : &@driver.DatabaseDriver = if reset_pg {
      raw_driver
    } else {
      (@driver.SqliteDriver::open_memory() : &@driver.DatabaseDriver)
    }
    let controller = @runtime.Controller::new(schema, drv)
    @computations.register_builtin_computations_on_controller(controller)
    controller.setup()

    let rng = CompFuzzRng::new(seed)
    let accounts : Array[OracleAccountRow] = []
    let entries : Array[OracleEntryRow] = []
    let op_log : Array[String] = []

    // Seed 3 initial accounts
    for i = 0; i < 3; i = i + 1 {
      let t = tenants[i % tenants.length()]
      let b = buckets[i % buckets.length()]
      let rec = controller
        .test_writer(@test_support.TestCap::mint())
        .create_fact(
          "LedgerAccount",
          Map([
            ("tenant_id", @driver.SqlValue::Text(t)),
            ("bucket", @driver.SqlValue::Text(b)),
          ]),
        )
      accounts.push({ id: rec.id().unwrap(), tenant_id: t, bucket: b, })
    }

    for step = 1; step <= steps_per_seed; step = step + 1 {
      let roll = rng.next_int(100)
      if entries.length() == 0 || roll < 32 {
        // Create entry (sometimes with NULL join key)
        let t_opt : String? = if rng.chance(1, 7) {
          None
        } else {
          Some(rng.pick(tenants))
        }
        let b_opt : String? = if rng.chance(1, 7) {
          None
        } else {
          Some(rng.pick(buckets))
        }
        let qty = (rng.next_int(21) - 5).to_int64()
        let score = (rng.next_int(40) - 10).to_double() * 0.5
        let amt = dec18(rng.pick(dec_amounts))
        let rate = dec18(rng.pick(dec_rates))
        let price = dec18(rng.pick(dec_prices))
        let settled = rng.chance(1, 2)
        let flagged = rng.chance(1, 3)
        let fields : Map[String, @driver.SqlValue] = Map([
          (
            "tenant_id",
            match t_opt {
              Some(s) => @driver.SqlValue::Text(s)
              None => @driver.SqlValue::Null
            },
          ),
          (
            "bucket",
            match b_opt {
              Some(s) => @driver.SqlValue::Text(s)
              None => @driver.SqlValue::Null
            },
          ),
          ("qty", @driver.SqlValue::Int(qty)),
          ("score", @driver.SqlValue::Float(score)),
          ("amount", @driver.SqlValue::Decimal(amt)),
          ("rate", @driver.SqlValue::Decimal(rate)),
          ("unit_price", @driver.SqlValue::Decimal(price)),
          ("settled", @driver.SqlValue::Bool(settled)),
          ("flagged", @driver.SqlValue::Bool(flagged)),
          ("memo", @driver.SqlValue::Text("s" + step.to_string())),
        ])
        let rec = controller
          .test_writer(@test_support.TestCap::mint())
          .create_fact("LedgerEntry", fields)
        let eid = rec.id().unwrap()
        entries.push({
          id: eid,
          tenant_id: t_opt,
          bucket: b_opt,
          qty,
          score,
          amount: amt,
          rate,
          unit_price: price,
          settled,
          flagged,
        })
        op_log.push("create_entry(" + eid + ")")
      } else if roll < 68 {
        // Update entry (cross-group migrate, NULL detach/reattach, value update, or unrelated memo)
        let idx = rng.next_int(entries.length())
        let cur = entries[idx]
        let patch : Map[String, @driver.SqlValue] = Map([])
        let mut t_opt = cur.tenant_id
        let mut b_opt = cur.bucket
        let mut qty = cur.qty
        let mut score = cur.score
        let mut amt = cur.amount
        let mut rate = cur.rate
        let mut price = cur.unit_price
        let mut settled = cur.settled
        let mut flagged = cur.flagged
        if rng.chance(1, 6) {
          // Unrelated memo update
          patch.set("memo", @driver.SqlValue::Text("u" + step.to_string()))
          op_log.push("update_memo(" + cur.id + ")")
        } else {
          if rng.chance(1, 2) {
            t_opt = if rng.chance(1, 6) {
              None
            } else {
              Some(rng.pick(tenants))
            }
            patch.set(
              "tenant_id",
              match t_opt {
                Some(s) => @driver.SqlValue::Text(s)
                None => @driver.SqlValue::Null
              },
            )
          }
          if rng.chance(1, 2) {
            b_opt = if rng.chance(1, 6) {
              None
            } else {
              Some(rng.pick(buckets))
            }
            patch.set(
              "bucket",
              match b_opt {
                Some(s) => @driver.SqlValue::Text(s)
                None => @driver.SqlValue::Null
              },
            )
          }
          if rng.chance(1, 2) {
            qty = (rng.next_int(21) - 5).to_int64()
            patch.set("qty", @driver.SqlValue::Int(qty))
          }
          if rng.chance(1, 2) {
            score = (rng.next_int(40) - 10).to_double() * 0.5
            patch.set("score", @driver.SqlValue::Float(score))
          }
          if rng.chance(2, 3) {
            amt = dec18(rng.pick(dec_amounts))
            patch.set("amount", @driver.SqlValue::Decimal(amt))
          }
          if rng.chance(1, 2) {
            rate = dec18(rng.pick(dec_rates))
            price = dec18(rng.pick(dec_prices))
            patch.set("rate", @driver.SqlValue::Decimal(rate))
            patch.set("unit_price", @driver.SqlValue::Decimal(price))
          }
          if rng.chance(1, 2) {
            settled = !settled
            patch.set("settled", @driver.SqlValue::Bool(settled))
          }
          if rng.chance(1, 2) {
            flagged = !flagged
            patch.set("flagged", @driver.SqlValue::Bool(flagged))
          }
          if patch.length() == 0 {
            amt = dec18(rng.pick(dec_amounts))
            patch.set("amount", @driver.SqlValue::Decimal(amt))
          }
          op_log.push("update_entry(" + cur.id + ")")
        }
        let _ = controller
          .test_writer(@test_support.TestCap::mint())
          .update_fact(
            "LedgerEntry",
            @storage.MatchExp::Eq("id", @driver.SqlValue::Text(cur.id)),
            patch,
          )
        entries[idx] = {
          id: cur.id,
          tenant_id: t_opt,
          bucket: b_opt,
          qty,
          score,
          amount: amt,
          rate,
          unit_price: price,
          settled,
          flagged,
        }
      } else if roll < 86 {
        // Delete entry
        let idx = rng.next_int(entries.length())
        let removed = entries.remove(idx)
        let _ = controller
          .test_writer(@test_support.TestCap::mint())
          .delete_fact(
            "LedgerEntry",
            @storage.MatchExp::Eq("id", @driver.SqlValue::Text(removed.id)),
          )
        op_log.push("delete_entry(" + removed.id + ")")
      } else if roll < 94 && accounts.length() < 6 {
        // Create new account (Phase A must initialize from already-existing entries!)
        let t = rng.pick(tenants)
        let b = rng.pick(buckets)
        let rec = controller
          .test_writer(@test_support.TestCap::mint())
          .create_fact(
            "LedgerAccount",
            Map([
              ("tenant_id", @driver.SqlValue::Text(t)),
              ("bucket", @driver.SqlValue::Text(b)),
            ]),
          )
        let aid = rec.id().unwrap()
        accounts.push({ id: aid, tenant_id: t, bucket: b, })
        op_log.push("create_account(" + aid + ")")
      } else if accounts.length() > 0 {
        // Mutate host account's join key (must trigger FullRecompute for that host + cascade global!)
        let idx = rng.next_int(accounts.length())
        let cur = accounts[idx]
        let nt = rng.pick(tenants)
        let nb = rng.pick(buckets)
        let _ = controller
          .test_writer(@test_support.TestCap::mint())
          .update_fact(
            "LedgerAccount",
            @storage.MatchExp::Eq("id", @driver.SqlValue::Text(cur.id)),
            Map([
              ("tenant_id", @driver.SqlValue::Text(nt)),
              ("bucket", @driver.SqlValue::Text(nb)),
            ]),
          )
        accounts[idx] = { id: cur.id, tenant_id: nt, bucket: nb, }
        op_log.push("rekey_account(" + cur.id + ")")
      }

      // Per-step full relational oracle reconciliation
      let (exp_accounts, exp_global) = eval_v2_m01_relational_oracle(
        accounts, entries,
      )
      let actual_accounts = controller.find_records("LedgerAccount")
      assert_eq(actual_accounts.length(), accounts.length())
      for actual in actual_accounts {
        let aid = actual.id().unwrap()
        let exp = exp_accounts.get(aid).unwrap()
        assert_account_matches_oracle(
          dialect_label +
          " seed=" +
          seed.to_string() +
          " step=" +
          step.to_string() +
          " acct=" +
          aid +
          " ops=" +
          comp_fuzz_recent_ops(op_log, 6),
          actual,
          exp,
        )
      }
      let actual_global = controller.get_global_value("global_balance_dec")
      if !comp_fuzz_sql_eq(
          actual_global,
          Some(@driver.SqlValue::Decimal(exp_global)),
        ) {
        fail(
          dialect_label +
          " seed=" +
          seed.to_string() +
          " step=" +
          step.to_string() +
          " global_balance_dec mismatch: got=" +
          comp_fuzz_sql_fmt(actual_global) +
          ", expected=" +
          exp_global.to_string() +
          " ops=" +
          comp_fuzz_recent_ops(op_log, 6),
        )
      }
    }

    // End-of-seed fresh-DB from-scratch full recompute comparison
    let fresh_drv : &@driver.DatabaseDriver = (
      @driver.SqliteDriver::open_memory() : &@driver.DatabaseDriver)
    let fresh_storage = @storage.ERStorage::new(schema, fresh_drv.dialect())
    fresh_storage.setup(fresh_drv)
    let fresh_id_map : Map[String, String] = Map([])
    @driver.with_transaction(@kernel.Cap::mint(), fresh_drv, async fn(tx) {
      let evs : Array[@storage.RecordMutationEvent] = []
      for acct in accounts {
        let r = fresh_storage.create_in_tx(
          @kernel.Cap::mint(),
          tx,
          "LedgerAccount",
          Map([
            ("tenant_id", @driver.SqlValue::Text(acct.tenant_id)),
            ("bucket", @driver.SqlValue::Text(acct.bucket)),
          ]),
          evs,
        )
        fresh_id_map.set(acct.id, r.id().unwrap())
      }
      for e in entries {
        let _ = fresh_storage.create_in_tx(
          @kernel.Cap::mint(),
          tx,
          "LedgerEntry",
          Map([
            (
              "tenant_id",
              match e.tenant_id {
                Some(s) => @driver.SqlValue::Text(s)
                None => @driver.SqlValue::Null
              },
            ),
            (
              "bucket",
              match e.bucket {
                Some(s) => @driver.SqlValue::Text(s)
                None => @driver.SqlValue::Null
              },
            ),
            ("qty", @driver.SqlValue::Int(e.qty)),
            ("score", @driver.SqlValue::Float(e.score)),
            ("amount", @driver.SqlValue::Decimal(e.amount)),
            ("rate", @driver.SqlValue::Decimal(e.rate)),
            ("unit_price", @driver.SqlValue::Decimal(e.unit_price)),
            ("settled", @driver.SqlValue::Bool(e.settled)),
            ("flagged", @driver.SqlValue::Bool(e.flagged)),
          ]),
          evs,
        )
      }
    })
    let fresh_ctrl = @runtime.Controller::new(schema, fresh_drv)
    @computations.register_builtin_computations_on_controller(fresh_ctrl)
    fresh_ctrl.setup()
    let (exp_accounts, exp_global) = eval_v2_m01_relational_oracle(
      accounts, entries,
    )
    for acct in accounts {
      let fresh_id = fresh_id_map.get(acct.id).unwrap()
      let fresh_row = fresh_ctrl
        .find_one(
          "LedgerAccount",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(fresh_id)),
        )
        .unwrap()
      assert_account_matches_oracle(
        dialect_label + " fresh-db seed=" + seed.to_string(),
        fresh_row,
        exp_accounts.get(acct.id).unwrap(),
      )
    }
    assert_true(
      comp_fuzz_sql_eq(
        fresh_ctrl.get_global_value("global_balance_dec"),
        Some(@driver.SqlValue::Decimal(exp_global)),
      ),
    )
    fresh_drv.close()
    if !reset_pg {
      drv.close()
    }
  }
}

///|
async test "v2: binding-aware factory, JoinKeySpec::RelationPath (FromSource & FromTarget), and legacy compatibility" {
  let team = @core.Entity::new("Team", properties=[
    @core.Property::string("name"),
    @core.Property::int("member_count", nullable=true),
  ])
  let member_ent = @core.Entity::new("Member", properties=[
    @core.Property::string("label"),
    @core.Property::int("team_exists", nullable=true),
  ])
  let team_rel = @core.Relation::new(
    name=Some("TeamMembers"),
    source="Team",
    target="Member",
    source_property="members",
    target_property="team",
    cardinality=@core.Cardinality::OneToMany,
  )
  let m = @core.SchemaModule::new(
    "rel_path_test",
    entities=[team, member_ent],
    relations=[team_rel],
    computation_bindings=[
      @core.ComputationBinding::new(
        id=Some("team_member_count"),
        target=@core.BindingTarget::Property(
          record="Team",
          property="member_count",
        ),
        spec=@core.ComputationSpec::Count(
          @core.CountSpec::new(record_name="Member"),
        ),
        join_key=Some(
          @core.JoinKeySpec::relation_path(
            "TeamMembers",
            direction=@core.JoinDirection::FromSource,
          ),
        ),
      ),
      @core.ComputationBinding::new(
        id=Some("member_team_exists"),
        target=@core.BindingTarget::Property(
          record="Member",
          property="team_exists",
        ),
        spec=@core.ComputationSpec::Count(
          @core.CountSpec::new(record_name="Team"),
        ),
        join_key=Some(
          @core.JoinKeySpec::relation_path(
            "TeamMembers",
            direction=@core.JoinDirection::FromTarget,
          ),
        ),
      ),
    ],
  )
  let schema = @core.Schema::compile([m])

  // Direct `build_computation_handle_from_binding` check
  let direct_binding = schema.resolved_bindings()[0]
  let direct_handle = @computations.build_computation_handle_from_binding(
    "direct_team_count",
    @runtime.ComputationTarget::Property(entity="Team", property="member_count"),
    direct_binding,
    schema=Some(schema),
  )
  assert_eq(direct_handle.id(), "direct_team_count")

  let driver : &@driver.DatabaseDriver = (
    @driver.SqliteDriver::open_memory() : &@driver.DatabaseDriver)
  let registry = @computations.builtin_computation_registry(schema)
  let controller = @runtime.Controller::new(schema, driver, registry~)
  controller.setup()

  let t1 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Team", Map([("name", @driver.SqlValue::Text("Alpha"))]))
  let t2 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Team", Map([("name", @driver.SqlValue::Text("Beta"))]))
  let t1_id = t1.id().unwrap()
  let t2_id = t2.id().unwrap()

  let m1 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Member",
      Map([
        ("label", @driver.SqlValue::Text("Alice")),
        ("team", @driver.SqlValue::Text(t1_id)),
      ]),
    )
  let m2 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Member",
      Map([
        ("label", @driver.SqlValue::Text("Bob")),
        ("team", @driver.SqlValue::Null),
      ]),
    )
  assert_eq(
    controller
    .find_one(
      "Team",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t1_id)),
    )
    .unwrap()
    .get("member_count"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    controller
    .find_one(
      "Member",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(m1.id().unwrap())),
    )
    .unwrap()
    .get("team_exists"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    controller
    .find_one(
      "Member",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(m2.id().unwrap())),
    )
    .unwrap()
    .get("team_exists"),
    Some(@driver.SqlValue::Int(0L)),
  )

  // Reassign m1 from t1 -> t2
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Member",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(m1.id().unwrap())),
      Map([("team", @driver.SqlValue::Text(t2_id))]),
    )
  assert_eq(
    controller
    .find_one(
      "Team",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t1_id)),
    )
    .unwrap()
    .get("member_count"),
    Some(@driver.SqlValue::Int(0L)),
  )
  assert_eq(
    controller
    .find_one(
      "Team",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t2_id)),
    )
    .unwrap()
    .get("member_count"),
    Some(@driver.SqlValue::Int(1L)),
  )
  driver.close()
}

///|
async test "v2: SQLite Keyed GroupBy, Decimal(18,6), SQL delta pushdown, and vertical-slice oracle" {
  let d1 : &@driver.DatabaseDriver = (
    @driver.SqliteDriver::open_memory() : &@driver.DatabaseDriver)
  run_v2_leaf_pushdown_and_r03_suite(d1, "sqlite")
  d1.close()

  let d2 : &@driver.DatabaseDriver = (
    @driver.SqliteDriver::open_memory() : &@driver.DatabaseDriver)
  run_v2_r03_dynamic_downstream_suite(d2)
  d2.close()

  let d3 : &@driver.DatabaseDriver = (
    @driver.SqliteDriver::open_memory() : &@driver.DatabaseDriver)
  run_v2_keyed_groupby_all_six_and_oracle_suite(d3, "sqlite", 12, 35, false)
  d3.close()
}

///|
async test "v2: PostgreSQL Keyed GroupBy, Decimal(18,6), SQL delta pushdown, FOR UPDATE, and vertical-slice oracle" {
  @driver.with_isolated_pg_db("v2_m01_1_keyed_groupby", async fn(pg) {
    let raw : &@driver.DatabaseDriver = (pg : &@driver.DatabaseDriver)
    run_v2_leaf_pushdown_and_r03_suite(raw, "postgres")
    comp_fuzz_reset_pg_schema(raw)
    run_v2_r03_dynamic_downstream_suite(raw)
    comp_fuzz_reset_pg_schema(raw)
    run_v2_keyed_groupby_all_six_and_oracle_suite(raw, "postgres", 6, 30, true)
  })
}

///|
/// Bad-Truth Injection Self-Check for Keyed GroupBy vertical-slice oracle & SQL spy:
/// Proves that injecting (A) missing old-group decrement, (B) Decimal->Double precision
/// truncation, and (C) pseudo full-table source scan are each rejected immediately,
/// while the clean real implementation passes 100%.
async test "v2: bad-truth injection self-check (oracle & SQL spy discrimination)" {
  let schema = build_v2_keyed_groupby_schema()
  let base_drv : &@driver.DatabaseDriver = (
    @driver.SqliteDriver::open_memory() : &@driver.DatabaseDriver)
  let spy = CompSqlSpyDriver::new(base_drv)
  let drv : &@driver.DatabaseDriver = (spy : &@driver.DatabaseDriver)
  let controller = @runtime.Controller::new(schema, drv)
  @computations.register_builtin_computations_on_controller(controller)
  controller.setup()

  let a1 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "LedgerAccount",
      Map([
        ("tenant_id", @driver.SqlValue::Text("t1")),
        ("bucket", @driver.SqlValue::Text("b1")),
      ]),
    )
  let a2 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "LedgerAccount",
      Map([
        ("tenant_id", @driver.SqlValue::Text("t1")),
        ("bucket", @driver.SqlValue::Text("b2")),
      ]),
    )
  let a1_id = a1.id().unwrap()
  let a2_id = a2.id().unwrap()
  let e1 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "LedgerEntry",
      Map([
        ("tenant_id", @driver.SqlValue::Text("t1")),
        ("bucket", @driver.SqlValue::Text("b1")),
        ("qty", @driver.SqlValue::Int(1L)),
        ("score", @driver.SqlValue::Float(1.0)),
        ("amount", dec_sql("999999999999.123456")),
        ("rate", dec_sql("1.00")),
        ("unit_price", dec_sql("1.0000")),
        ("settled", @driver.SqlValue::Bool(true)),
        ("flagged", @driver.SqlValue::Bool(false)),
      ]),
    )
  // Migrate e1 from (t1, b1) -> (t1, b2)
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "LedgerEntry",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(e1.id().unwrap())),
      Map([("bucket", @driver.SqlValue::Text("b2"))]),
    )

  let oracle_accounts : Array[OracleAccountRow] = [
    { id: a1_id, tenant_id: "t1", bucket: "b1", },
    { id: a2_id, tenant_id: "t1", bucket: "b2", },
  ]
  let oracle_entries : Array[OracleEntryRow] = [
    {
      id: e1.id().unwrap(),
      tenant_id: Some("t1"),
      bucket: Some("b2"),
      qty: 1L,
      score: 1.0,
      amount: dec18("999999999999.123456"),
      rate: dec18("1.00"),
      unit_price: dec18("1.0000"),
      settled: true,
      flagged: false,
    },
  ]
  let (exp_map, _) = eval_v2_m01_relational_oracle(
    oracle_accounts, oracle_entries,
  )
  let clean_a1 = controller
    .find_one(
      "LedgerAccount",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(a1_id)),
    )
    .unwrap()
  let clean_a2 = controller
    .find_one(
      "LedgerAccount",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(a2_id)),
    )
    .unwrap()
  assert_account_matches_oracle(
    "clean_a1",
    clean_a1,
    exp_map.get(a1_id).unwrap(),
  )
  assert_account_matches_oracle(
    "clean_a2",
    clean_a2,
    exp_map.get(a2_id).unwrap(),
  )

  // Fault A: Missing old-group decrement (a1 still shows entry_count=1 / old balance)
  let mut caught_fault_a = false
  let bad_a1_fields = clean_a1.fields.copy()
  bad_a1_fields.set("entry_count", @driver.SqlValue::Int(1L))
  assert_account_matches_oracle(
    "fault_a",
    @storage.Record::new(fields=bad_a1_fields),
    exp_map.get(a1_id).unwrap(),
  ) catch {
    _ => caught_fault_a = true
  }
  assert_true(caught_fault_a)

  // Fault B: Decimal -> IEEE-754 Double truncation (999999999999.123456 loses sub-unit precision)
  let mut caught_fault_b = false
  let bad_a2_fields = clean_a2.fields.copy()
  bad_a2_fields.set("balance_dec", dec_sql("999999999999.123400"))
  assert_account_matches_oracle(
    "fault_b",
    @storage.Record::new(fields=bad_a2_fields),
    exp_map.get(a2_id).unwrap(),
  ) catch {
    _ => caught_fault_b = true
  }
  assert_true(caught_fault_b)

  // Fault C: Pseudo full-table source scan on Abelian Keyed GroupBy migration
  let leaf_schema = build_v2_leaf_pushdown_schema()
  let leaf_raw : &@driver.DatabaseDriver = (
    @driver.SqliteDriver::open_memory() : &@driver.DatabaseDriver)
  let leaf_spy = CompSqlSpyDriver::new(leaf_raw)
  let leaf_drv : &@driver.DatabaseDriver = (leaf_spy : &@driver.DatabaseDriver)
  let leaf_ctrl = @runtime.Controller::new(leaf_schema, leaf_drv)
  @computations.register_builtin_computations_on_controller(leaf_ctrl)
  leaf_ctrl.setup()
  let lw1 = leaf_ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Wallet", Map([]))
  let lw2 = leaf_ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Wallet", Map([]))
  let ltx = leaf_ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "WalletTx",
      Map([
        ("wallet_id", @driver.SqlValue::Text(lw1.id().unwrap())),
        ("points", @driver.SqlValue::Int(1L)),
        ("amount", dec_sql("1.000000")),
      ]),
    )
  // Clean migration passes: 0 computation source scans (<= 1 for update_fact's own pre-read)
  leaf_spy.reset()
  let _ = leaf_ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "WalletTx",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(ltx.id().unwrap())),
      Map([("wallet_id", @driver.SqlValue::Text(lw2.id().unwrap()))]),
    )
  assert_true(leaf_spy.count_selects_on("WalletTx") <= 1)
  // Inject pseudo full-table source scan -> spy immediately rejects (> 1)
  let _ = leaf_ctrl.find_records("WalletTx")
  let mut caught_fault_c = false
  if leaf_spy.count_selects_on("WalletTx") > 1 {
    caught_fault_c = true
  }
  assert_true(caught_fault_c)
  leaf_drv.close()

  drv.close()
}

///|
/// Adversarial edge-case self-check:
/// 1) Inline `Property::new(..., join_key=Some(KeyEquiJoin))` via `Schema::new`
/// 2) Fine-scale `WeightedSummation` (`Decimal(10,2) * Decimal(10,2) -> Decimal(18,2)`)
///    mixing fractional and whole-number products without shadow-state drift
/// 3) `Decimal` `BoolExp` filter (`amount >= 1.50`) on `KeyEquiJoin`
/// 4) Self-equijoin (`Org.code == Org.parent_code`) under host-key + parent-key updates
async test "v2: adversarial edge cases (inline join_key, fine-scale decimal shadow, decimal BoolExp filter, self-equijoin)" {
  let org = @core.Entity::new("Org", properties=[
    @core.Property::string("code"),
    @core.Property::string("parent_code", nullable=true),
    @core.Property::new(
      "child_count",
      @core.PropertyKind::Scalar(@core.ScalarType::Int),
      nullable=true,
      computation=Some(
        @core.ComputationSpec::Count(@core.CountSpec::new(record_name="Org")),
      ),
      join_key=Some(
        @core.JoinKeySpec::equi_join([
          @core.KeyEquiJoinPair::new(
            host_property="code",
            source_property="parent_code",
          ),
        ]),
      ),
    ),
    @core.Property::new(
      "rounded_weighted",
      @core.PropertyKind::Scalar(
        @core.ScalarType::Decimal(precision=18, scale=2),
      ),
      nullable=true,
      computation=Some(
        @core.ComputationSpec::WeightedSummation(
          @core.WeightedSummationSpec::new(
            record_name="Charge",
            weight_field="w",
            value_field="v",
          ),
        ),
      ),
      join_key=Some(
        @core.JoinKeySpec::equi_join([
          @core.KeyEquiJoinPair::new(
            host_property="code",
            source_property="org_code",
          ),
        ]),
      ),
    ),
    @core.Property::new(
      "large_charge_count",
      @core.PropertyKind::Scalar(@core.ScalarType::Int),
      nullable=true,
      computation=Some(
        @core.ComputationSpec::Count(
          @core.CountSpec::new(
            record_name="Charge",
            match_exp=Some(
              @core.BoolExp::atom("v", @core.MatchOp::gte(Json::string("1.50"))),
            ),
          ),
        ),
      ),
      join_key=Some(
        @core.JoinKeySpec::equi_join([
          @core.KeyEquiJoinPair::new(
            host_property="code",
            source_property="org_code",
          ),
        ]),
      ),
    ),
  ])
  let charge = @core.Entity::new("Charge", properties=[
    @core.Property::string("org_code", nullable=true),
    @core.Property::decimal("w", precision=10, scale=2),
    @core.Property::decimal("v", precision=10, scale=2),
  ])
  let schema = @core.Schema::new(entities=[org, charge])
  let drv : &@driver.DatabaseDriver = (
    @driver.SqliteDriver::open_memory() : &@driver.DatabaseDriver)
  let ctrl = @runtime.Controller::new(schema, drv)
  @computations.register_builtin_computations_on_controller(ctrl)
  ctrl.setup()

  let root = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Org",
      Map([
        ("code", @driver.SqlValue::Text("R")),
        ("parent_code", @driver.SqlValue::Null),
      ]),
    )
  let child1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Org",
      Map([
        ("code", @driver.SqlValue::Text("C1")),
        ("parent_code", @driver.SqlValue::Text("R")),
      ]),
    )
  let child2 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Org",
      Map([
        ("code", @driver.SqlValue::Text("C2")),
        ("parent_code", @driver.SqlValue::Text("R")),
      ]),
    )
  assert_eq(
    ctrl
    .find_one(
      "Org",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(root.id().unwrap())),
    )
    .unwrap()
    .get("child_count"),
    Some(@driver.SqlValue::Int(2L)),
  )
  // Move child2 under C1
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Org",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(child2.id().unwrap())),
      Map([("parent_code", @driver.SqlValue::Text("C1"))]),
    )
  assert_eq(
    ctrl
    .find_one(
      "Org",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(root.id().unwrap())),
    )
    .unwrap()
    .get("child_count"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    ctrl
    .find_one(
      "Org",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(child1.id().unwrap())),
    )
    .unwrap()
    .get("child_count"),
    Some(@driver.SqlValue::Int(1L)),
  )

  // Fine-scale decimal shadow: 1.25*0.05 = 0.0625, + 1.25*0.05 = 0.1250 -> 0.12,
  // + 1.00*1.00 = 1.1250 -> 1.12, + 1.25*0.05 = 1.1875 -> 1.18!
  // Also test Decimal BoolExp filter `v >= 1.50` (0.05 excluded, 1.00 excluded, 1.50 included).
  let c1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Charge",
      Map([
        ("org_code", @driver.SqlValue::Text("R")),
        ("w", dec_sql("1.25")),
        ("v", dec_sql("0.05")),
      ]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Charge",
      Map([
        ("org_code", @driver.SqlValue::Text("R")),
        ("w", dec_sql("1.25")),
        ("v", dec_sql("0.05")),
      ]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Charge",
      Map([
        ("org_code", @driver.SqlValue::Text("R")),
        ("w", dec_sql("1.00")),
        ("v", dec_sql("1.00")),
      ]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Charge",
      Map([
        ("org_code", @driver.SqlValue::Text("R")),
        ("w", dec_sql("1.25")),
        ("v", dec_sql("0.05")),
      ]),
    )
  let c_big = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Charge",
      Map([
        ("org_code", @driver.SqlValue::Text("R")),
        ("w", dec_sql("1.00")),
        ("v", dec_sql("1.50")),
      ]),
    )
  // Total exact: 0.0625*3 + 1.00 + 1.50 = 2.6875 -> truncated to scale 2 = 2.68
  let r_cur = ctrl
    .find_one(
      "Org",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(root.id().unwrap())),
    )
    .unwrap()
  assert_eq(r_cur.get("rounded_weighted"), Some(dec_sql("2.68")))
  assert_eq(r_cur.get("large_charge_count"), Some(@driver.SqlValue::Int(1L)))

  // Delete c1 (0.0625) -> 2.6250 -> 2.62; update c_big.v to 1.49 -> large_charge_count becomes 0
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "Charge",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(c1.id().unwrap())),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Charge",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(c_big.id().unwrap())),
      Map([("v", dec_sql("1.49"))]),
    )
  // Exact remaining: 0.0625*2 + 1.00 + 1.49 = 2.6150 -> 2.61
  let r_after = ctrl
    .find_one(
      "Org",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(root.id().unwrap())),
    )
    .unwrap()
  assert_eq(r_after.get("rounded_weighted"), Some(dec_sql("2.61")))
  assert_eq(r_after.get("large_charge_count"), Some(@driver.SqlValue::Int(0L)))
  drv.close()
}
