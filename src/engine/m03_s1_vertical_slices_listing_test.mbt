///|
/// M-03-S1 diagnostic & structural regression test verifying `CompiledPlan::listing()`
/// conflict-group concurrency classification across all three production vertical slices:
/// Booking (7 interactions), Payment (13 interactions), and Deactivation (10 interactions).
test "m03_s1_vertical_slices_listing: print and verify concurrency classification of booking, payment, and deactivation" {
  let booking_plan = @plan.compile_modules([build_booking_vertical_module()])
  let payment_plan = @plan.compile_modules(build_payment_vertical_modules())
  let deact_plan = @plan.compile_modules(build_deactivation_vertical_modules())

  println("=== BOOKING VERTICAL SLICE ===")
  println(booking_plan.listing())
  println("=== PAYMENT VERTICAL SLICE ===")
  println(payment_plan.listing())
  println("=== DEACTIVATION VERTICAL SLICE ===")
  println(deact_plan.listing())

  // 1. Booking (7/7 interactions -> 1 closed ReadCommitted group with Shared gate & G_tbl prelocks)
  assert_eq(booking_plan.interactions().length(), 7)
  assert_eq(booking_plan.conflict_groups().length(), 1)
  let bk_cg = booking_plan.conflict_groups()[0]
  assert_true(bk_cg.whole_group_rc)
  assert_false(bk_cg.is_single_anchor_tree)
  assert_true(bk_cg.gate_id is Some(_))
  assert_true(bk_cg.erasure_isolation_verified)
  for ip in booking_plan.interactions() {
    assert_eq(ip.isolation, @plan.IsolationLevel::ReadCommitted)
    assert_true(ip.requires_step2_runtime_protocol)
    match ip.group_gate_mode {
      @plan.GroupGateMode::Shared(gate_id~) =>
        assert_eq(Some(gate_id), bk_cg.gate_id)
      _ => fail("booking interaction \{ip.name} expected Shared group gate")
    }
  }
  let bk_one = booking_plan.interaction("book_one").unwrap()
  assert_eq(bk_one.unified_prelocks.length(), 2)
  assert_eq(bk_one.unified_prelocks[0].entity, "bk_member")
  assert_eq(bk_one.unified_prelocks[1].entity, "bk_slot")
  assert_true(
    bk_one.unified_prelocks[0].lock_order <
    bk_one.unified_prelocks[1].lock_order,
  )

  // 2. Payment (13 interactions -> Group 0 Order+Timer+EP Fail-Closed Serializable [10],
  //             Group 1 Escrow single-anchor tree ReadCommitted + Shared [3])
  assert_eq(payment_plan.interactions().length(), 13)
  assert_eq(payment_plan.conflict_groups().length(), 2)
  for
    nm in [
      "place_order", "on_pay_succeeded", "on_pay_failed", "retry_payment", "on_pay_late_success",
      "on_refund_succeeded", "request_partial_refund", "request_wire_disbursement",
      "on_wire_disbursed", "record_receipt",
    ] {
    let ip = payment_plan.interaction(nm).unwrap()
    assert_eq(ip.isolation, @plan.IsolationLevel::Serializable)
    assert_false(ip.requires_step2_runtime_protocol)
  }
  for nm in ["open_escrow_account", "post_ledger_entry", "post_ledger_batch"] {
    let ip = payment_plan.interaction(nm).unwrap()
    assert_eq(ip.isolation, @plan.IsolationLevel::ReadCommitted)
    assert_true(ip.requires_step2_runtime_protocol)
    let cg = payment_plan.conflict_group(ip.conflict_group_id).unwrap()
    assert_true(cg.is_single_anchor_tree)
    assert_true(cg.whole_group_rc)
    match ip.group_gate_mode {
      @plan.GroupGateMode::Shared(..) => ()
      _ => fail("payment escrow interaction \{nm} expected Shared group gate")
    }
  }
  let post_le = payment_plan.interaction("post_ledger_entry").unwrap()
  assert_eq(post_le.unified_prelocks.length(), 1)
  assert_eq(post_le.unified_prelocks[0].entity, "pay_escrow_account")

  // 3. Deactivation (10 interactions -> Group 0 User/Deal/Storefront/Notice/Escrow ReadCommitted
  //                  with verified `_Gate_Erasure_` isolation [7];
  //                  Group 1 ProfileNote+EP Fail-Closed Serializable [3])
  assert_eq(deact_plan.interactions().length(), 10)
  assert_eq(deact_plan.conflict_groups().length(), 2)
  for nm in ["add_profile_note", "verify_profile_note", "reject_profile_note"] {
    let ip = deact_plan.interaction(nm).unwrap()
    assert_eq(ip.isolation, @plan.IsolationLevel::Serializable)
    let cg = deact_plan.conflict_group(ip.conflict_group_id).unwrap()
    assert_true(cg.has_blocking_system_entry)
    assert_true(cg.erasure_isolation_verified)
  }
  for
    nm in [
      "register_user", "place_deal", "complete_deal", "open_storefront", "open_compliance_notice",
    ] {
    let ip = deact_plan.interaction(nm).unwrap()
    assert_eq(ip.isolation, @plan.IsolationLevel::ReadCommitted)
    assert_true(ip.requires_step2_runtime_protocol)
    match ip.group_gate_mode {
      @plan.GroupGateMode::Shared(..) => ()
      _ => fail("deactivation interaction \{nm} expected Shared group gate")
    }
  }
  for nm in ["deactivate_user", "create_escrow_hold"] {
    let ip = deact_plan.interaction(nm).unwrap()
    assert_eq(ip.isolation, @plan.IsolationLevel::ReadCommitted)
    assert_true(ip.requires_step2_runtime_protocol)
    match ip.group_gate_mode {
      @plan.GroupGateMode::Exclusive(..) => ()
      _ => fail("deactivation interaction \{nm} expected Exclusive group gate")
    }
  }
}
