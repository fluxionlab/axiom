///|
/// M-05 / S5.2: Real frozen Axiom v2 (`Controller::dispatch`) vs real target-owned
/// SQL engine (`Engine::dispatch`) same-probe (`@driver.CountingDriver`) comparison
/// across Booking, Payment, and Deactivation vertical slices at N, M in {1, 20, 1000}
/// on isolated PostgreSQL 18.7 (`native` + `js`), with atomic report emission to
/// `docs/target-owned-sql-engine/evidence/v2-vs-target-owned-sql-report.md`.

///|
priv struct EngineScaleMeasurement {
  scale_m : Int32
  tx_attempts : Int32
  committed_tx : Int32
  rolled_back_tx : Int32
  sql_count : Int32
  max_bound_params_per_stmt : Int32
  total_bound_params : Int32
  normalized_templates : ReadOnlyArray[String]
}

///|
priv struct VerticalSliceComparison {
  slice_name : String
  fixture_id : String
  operation_summary : String
  pg_version : String
  v2_rows : Array[EngineScaleMeasurement]
  new_kernel_rows : Array[EngineScaleMeasurement]
}

///|
fn capture_measurement(
  scale_m : Int32,
  snap : @driver.SqlCountSnapshot,
) -> EngineScaleMeasurement {
  {
    scale_m,
    tx_attempts: snap.tx_attempts,
    committed_tx: snap.committed_tx,
    rolled_back_tx: snap.rolled_back_tx,
    sql_count: snap.sql_count,
    max_bound_params_per_stmt: snap.max_bound_params_per_stmt,
    total_bound_params: snap.total_bound_params,
    normalized_templates: snap.normalized_sql_templates,
  }
}

///|
async fn query_pg_version(pg : &@driver.DatabaseDriver) -> String {
  let rows = pg.query("SELECT version()", [])
  if rows.length() > 0 {
    match rows[0].get_at(0) {
      Some(@driver.SqlValue::Text(v)) => v
      _ => "PostgreSQL (unknown)"
    }
  } else {
    "PostgreSQL (unknown)"
  }
}

///|
fn assert_slice_comparison_contracts(
  cmp : VerticalSliceComparison,
) -> Unit raise {
  let fid = cmp.fixture_id
  assert_eq(cmp.v2_rows.length(), 3, msg=fid + ": v2 must measure 3 scales")
  assert_eq(
    cmp.new_kernel_rows.length(),
    3,
    msg=fid + ": new kernel must measure 3 scales",
  )

  // 1. Hard O(1) invariance contracts on real new kernel (`Engine::dispatch`)
  let nk_base = cmp.new_kernel_rows[0]
  for r in cmp.new_kernel_rows {
    assert_eq(r.tx_attempts, 1, msg=fid + ": new kernel tx_attempts == 1")
    assert_eq(r.committed_tx, 1, msg=fid + ": new kernel committed_tx == 1")
    assert_eq(r.rolled_back_tx, 0, msg=fid + ": new kernel rolled_back_tx == 0")
    assert_eq(
      r.sql_count,
      nk_base.sql_count,
      msg=fid +
        ": new kernel sql_count must be O(1) invariant across M=1,20,1000",
    )
    assert_eq(
      r.max_bound_params_per_stmt,
      nk_base.max_bound_params_per_stmt,
      msg=fid + ": new kernel max_bound_params_per_stmt must be O(1) invariant",
    )
    assert_eq(
      r.total_bound_params,
      nk_base.total_bound_params,
      msg=fid + ": new kernel total_bound_params must be O(1) invariant",
    )
    assert_eq(
      r.normalized_templates,
      nk_base.normalized_templates,
      msg=fid +
        ": new kernel normalized SQL templates must match across M=1,20,1000",
    )
  }

  // 2. Real frozen v2 (`Controller::dispatch`) contracts: 1 committed tx, O(M) growth
  for r in cmp.v2_rows {
    assert_eq(r.committed_tx, 1, msg=fid + ": frozen v2 committed_tx == 1")
  }
  assert_true(
    cmp.v2_rows[1].sql_count > cmp.v2_rows[0].sql_count,
    msg=fid + ": frozen v2 sql_count must grow from M=1 to M=20",
  )
  assert_true(
    cmp.v2_rows[2].sql_count > cmp.v2_rows[1].sql_count,
    msg=fid + ": frozen v2 sql_count must grow from M=20 to M=1000",
  )
  assert_true(
    cmp.v2_rows[2].sql_count > cmp.new_kernel_rows[2].sql_count * 50,
    msg=fid + ": at M=1000 frozen v2 must exceed new kernel by >50x SQL count",
  )
}

///|
fn format_ratio_x(num : Int32, den : Int32) -> String {
  if den <= 0 {
    return "n/a"
  }
  let scaled = (num.to_int64() * 10L + den.to_int64() / 2L) / den.to_int64()
  let whole = scaled / 10L
  let frac = scaled % 10L
  "\{whole}.\{frac}x"
}

///|
fn render_backend_section(
  backend : String,
  pg_version : String,
  slices : Array[VerticalSliceComparison],
) -> String {
  let buf = StringBuilder()
  buf.write_string("## Live Benchmark Results — Backend: `\{backend}`\n\n")
  buf.write_string("- **Backend**: `\{backend}`\n")
  buf.write_string("- **PostgreSQL Server**: `\{pg_version}`\n")
  buf.write_string(
    "- **Probe**: `@driver.CountingDriver` wrapping real frozen `v2` (`Controller::dispatch`) and real target-owned new kernel (`Engine::dispatch`)\n",
  )
  buf.write_string("- **Scales**: `N, M in {1, 20, 1000}`\n\n")

  buf.write_string(
    "| Vertical Slice | `fixture_id` | Scale `M` | Engine | `tx_attempts` | `committed_tx` | `sql_count` | `max_bound_params_per_stmt` | `total_bound_params` | New-Kernel `O(1)` / Reduction |\n",
  )
  buf.write_string("|---|---|---:|---|---:|---:|---:|---:|---:|---|\n")
  for s in slices {
    for i = 0; i < s.v2_rows.length(); i = i + 1 {
      let v2 = s.v2_rows[i]
      let nk = s.new_kernel_rows[i]
      let ratio = format_ratio_x(v2.sql_count, nk.sql_count)
      buf.write_string(
        "| **\{s.slice_name}** | `\{s.fixture_id}` | `\{v2.scale_m}` | Frozen `v2` (`Controller::dispatch`) | `\{v2.tx_attempts}` | `\{v2.committed_tx}` | `\{v2.sql_count}` | `\{v2.max_bound_params_per_stmt}` | `\{v2.total_bound_params}` | baseline (`O(M)`) |\n",
      )
      buf.write_string(
        "| **\{s.slice_name}** | `\{s.fixture_id}` | `\{nk.scale_m}` | Target-Owned New Kernel (`Engine::dispatch`) | `\{nk.tx_attempts}` | `\{nk.committed_tx}` | `\{nk.sql_count}` | `\{nk.max_bound_params_per_stmt}` | `\{nk.total_bound_params}` | **`O(1)` exact (`\{ratio}` fewer SQL)** |\n",
      )
    }
  }
  buf.write_string("\n")

  buf.write_string(
    "### Per-Slice New-Kernel Scale Invariance & Equivalent End-State Verification (`\{backend}`)\n\n",
  )
  for s in slices {
    let nk0 = s.new_kernel_rows[0]
    let v2_0 = s.v2_rows[0]
    let v2_1 = s.v2_rows[1]
    let v2_2 = s.v2_rows[2]
    buf.write_string(
      "- **`\{s.slice_name}` (`\{s.fixture_id}`)**: \{s.operation_summary}\n",
    )
    buf.write_string(
      "  - Frozen `v2` SQL scaling (`M=1 / 20 / 1000`): **`\{v2_0.sql_count}` / `\{v2_1.sql_count}` / `\{v2_2.sql_count}`** (total bound params: `\{v2_0.total_bound_params}` / `\{v2_1.total_bound_params}` / `\{v2_2.total_bound_params}`)\n",
    )
    buf.write_string(
      "  - New kernel SQL scaling (`M=1 / 20 / 1000`): **`\{nk0.sql_count}` / `\{nk0.sql_count}` / `\{nk0.sql_count}`** (total bound params: `\{nk0.total_bound_params}` / `\{nk0.total_bound_params}` / `\{nk0.total_bound_params}`; `committed_tx = 1`; normalized SQL template sequence identical across all 3 scales; verified equivalent end-state assertions passed on both engines)\n",
    )
  }
  buf.write_string("\n")
  buf.to_string()
}

///|
fn render_r04_false_rejection_section() -> String {
  let buf = StringBuilder()
  buf.write_string(
    "## Three Vertical Slices Normal Business Rule Compile-Time False-Rejection Statistics (`R-04`)\n\n",
  )
  buf.write_string(
    "Compiled under the target-owned SQL engine static analyzer (`src/plan::compile_modules`, closed-world `(Entity, Column)` collision & cascade SCC checks). Verified in `M-01 / S1.4`, `M-03 / S3.3`, and `M-04 / S4.2` (`R-04` formally retired at `c46`):\n\n",
  )
  buf.write_string(
    "| Vertical Slice | Milestone | Source Suite | Modules / Entities | Pure-Transit `*StateEvent` Tables | Normal Rules / Interactions / Async Ports Compiled | Conservative False Rejections | `V-5` Workarounds | Evidence Record |\n",
  )
  buf.write_string("|---|---|---|---:|---:|---:|---:|---:|---|\n")
  buf.write_string(
    "| **Booking** | `M-01 / S1.4` | `src/engine/booking_vertical_slice_test.mbt` | `1` / `3` | `0` | `9` (`7` interactions + `2` cascades) | **`0`** | `0` | `docs/target-owned-sql-engine/evidence/cycle-23/05-r04-booking-false-rejection-record.md` |\n",
  )
  buf.write_string(
    "| **Payment** | `M-03 / S3.3` | `src/engine/payment_vertical_slice_test.mbt` | `3` / `11` | `0` | `28` (`13` interactions + `8` cascades + `2` timers + `3` external processes + `2` outboxes) | **`0`** | `0` | `docs/target-owned-sql-engine/evidence/cycle-39/05-r04-payment-false-rejection-record.md` |\n",
  )
  buf.write_string(
    "| **Deactivation** | `M-04 / S4.2` | `src/engine/deactivation_vertical_slice_test.mbt` | `3` / `6` | `0` | `21` (`10` interactions + `7` cascades + `3` outboxes + `1` external process) | **`0`** | `0` | `docs/target-owned-sql-engine/evidence/cycle-45/05-r04-deactivation-and-final-summary.md` |\n",
  )
  buf.write_string(
    "| **Total** | **`M-01..M-04`** | **`3` vertical slice suites** | **`7` / `20`** | **`0`** | **`58`** | **`0 / 58` (`0.0%`)** | **`0`** | `R-04` retired at `c46` (`9f740cf0`) |\n\n",
  )
  buf.write_string("### Per-Slice Entity & Rule Breakdown\n\n")
  buf.write_string(
    "- **Booking (`1` module, `3` entities, `0/9` false rejections)**: `bk_member`, `bk_slot` (`taken` derived `GroupAggregate::Count`, parameterless `SharedTransition` `auto_close_full` exempt from artificial order), `bk_booking` (host-locked conditional birth `held`/`declined` + Mode C set-cancel cascade). Only unordered `book_batch` triggered `CompileNeedsOrder` (true positive for real slot-allocation race; passes with `ConstOrder(0L)`).\n",
  )
  buf.write_string(
    "- **Payment (`3` modules, `11` entities, `0/28` false rejections)**: `pay_order` (`pay_gateway_charge`, `pay_gateway_refund`, `pay_wire_disbursement`, `t_pay_remind`, `t_pay_expire`, `ob_order_paid`), `pay_receipt` + `pay_refund_alloc` (`CauseColOrder(\"paid_seq\")`), `pay_escrow_account` + `pay_ledger_entry` (`ArgOrder(\"entry_seq\")`, exact `Decimal(18,2)` running `balance_after`) + 6-table fulfillment/settlement cascade (`pay_line_item`..`pay_commission_record`, `ob_settlement_releasable`). Unordered refund allocation and ledger batch triggered true-positive `CompileNeedsOrder`.\n",
  )
  buf.write_string(
    "- **Deactivation (`3` modules, `6` entities, `0/21` false rejections)**: `deact_user` + `deact_profile_note` (`Personal`/`Secret` opt-in columns, `VisibleOr` public query, `ep_profile_verify`), `deact_deal` (non-null `Check(buyer_id != seller_id)` statically proving order-free bidirectional cancellation), `deact_storefront` + `deact_compliance_notice` + `deact_escrow_hold` (uneven-depth diamond with Rule 6 already-reached extra cause recording and strict left-state guard). Missing/nullable `Check` or `Many`-cause counterexamples triggered true-positive `CompileNeedsOrder`.\n",
  )
  buf.to_string()
}

///|
async fn emit_merged_comparison_report(
  backend : String,
  pg_version : String,
  slices : Array[VerticalSliceComparison],
) -> String {
  let dir = "docs/target-owned-sql-engine/evidence"
  let final_path = dir + "/v2-vs-target-owned-sql-report.md"
  let part_native_path = dir + "/.v2-comparison-native.part.md"
  let part_js_path = dir + "/.v2-comparison-js.part.md"
  let my_part_path = if backend == "native" {
    part_native_path
  } else {
    part_js_path
  }
  let nonce = @driver.current_time_ms().to_string()
  let my_section = render_backend_section(backend, pg_version, slices)

  // Step 1: Atomically publish this backend's measured fragment
  comparison_write_text_atomic(
    dir,
    my_part_path,
    dir + "/.v2-comparison-" + backend + "." + nonce + ".part.tmp",
    my_section,
  )

  // Step 2: Merge any available native & js fragments into the unified report
  let native_opt = if backend == "native" {
    Some(my_section)
  } else {
    comparison_read_text_opt(part_native_path)
  }
  let js_opt = if backend == "js" {
    Some(my_section)
  } else {
    comparison_read_text_opt(part_js_path)
  }

  let backends_present : Array[String] = []
  if native_opt is Some(_) {
    backends_present.push("`native`")
  }
  if js_opt is Some(_) {
    backends_present.push("`js`")
  }
  let backends_line = backends_present.join(", ")

  let full = StringBuilder()
  full.write_string(
    "# Frozen Axiom v2 vs Target-Owned SQL Engine — Same-Probe PostgreSQL 18.7 Comparison Report\n\n",
  )
  full.write_string(
    "- **Generated By**: `src/v2_comparison_test` (leaf test-only comparison package; zero non-test sources, zero exported symbols, zero `v2` dependency in `src/{ontology,plan,sql_compiler,engine}`)\n",
  )
  full.write_string("- **Backends Included**: \{backends_line}\n")
  full.write_string(
    "- **PostgreSQL Instance**: `127.0.0.1:55439` (`\{pg_version}`)\n",
  )
  full.write_string(
    "- **Measurement Harness**: Identical `@driver.CountingDriver` instrumentation wrapping real frozen `v2` `Controller::dispatch` and real target-owned new kernel `Engine::dispatch` across `Booking`, `Payment`, and `Deactivation` at `N, M in {1, 20, 1000}`\n\n",
  )
  match native_opt {
    Some(sec) => full.write_string(sec)
    None => ()
  }
  match js_opt {
    Some(sec) => full.write_string(sec)
    None => ()
  }
  full.write_string(render_r04_false_rejection_section())

  let report_text = full.to_string()
  comparison_write_text_atomic(
    dir,
    final_path,
    dir + "/.v2-vs-target-owned-sql-report." + backend + "." + nonce + ".tmp",
    report_text,
  )
  report_text
}

///|
async test "m05_s52_v2_vs_target_owned_sql_three_vertical_slices_pg18_report" {
  let scales : Array[Int32] = [1, 20, 1000]
  let backend = comparison_backend_name()

  let bk_cmp = run_booking_vertical_comparison(scales)
  assert_slice_comparison_contracts(bk_cmp)

  let pay_cmp = run_payment_vertical_comparison(scales)
  assert_slice_comparison_contracts(pay_cmp)

  let deact_cmp = run_deactivation_vertical_comparison(scales)
  assert_slice_comparison_contracts(deact_cmp)

  let slices = [bk_cmp, pay_cmp, deact_cmp]
  let report_text = emit_merged_comparison_report(
    backend,
    bk_cmp.pg_version,
    slices,
  )

  // Verify the freshly generated report on disk is non-empty and contains live measured sections
  let disk_opt = comparison_read_text_opt(
    "docs/target-owned-sql-engine/evidence/v2-vs-target-owned-sql-report.md",
  )
  guard disk_opt is Some(disk_text) else {
    fail("v2-vs-target-owned-sql-report.md was not written to disk")
  }
  assert_true(disk_text.length() > 500)
  assert_true(report_text.contains("Backend: `\{backend}`"))
  assert_true(disk_text.contains("booking_close_slot_cancel_held"))
  assert_true(disk_text.contains("payment_confirm_paid_7state_cascade"))
  assert_true(
    disk_text.contains("deactivation_user_bidirectional_deals_and_diamond"),
  )
  assert_true(disk_text.contains("0 / 58"))
}
