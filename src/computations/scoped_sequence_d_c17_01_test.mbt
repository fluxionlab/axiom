///|
/// Cycle 19 adversarial regression & deterministic reference-model sweeper suite
/// for `D-C17-01` (`ADV-C17-P1`, `ADV-C17-P2`, `ADV-C17-P3`, same-`tx_id`
/// `initialize_all` -> `propagate()`, `Attack Z`, `7K-MUTATED-SAME`, relation
/// view cross-scope `SAVEPOINT` rollback, and multi-scope + `SAVEPOINT` +
/// multi-`propagate()` + `initialize_all` deterministic reference-model sweeper).

///|
fn c19_mulberry32(state : Ref[UInt32]) -> UInt32 {
  let next = state.val + 0x6D2B79F5U
  state.val = next
  let mut t = (next ^ (next >> 15)) * (next | 1U)
  t = t ^ (t + (t ^ (t >> 7)) * (t | 61U))
  t ^ (t >> 14)
}

///|
fn c19_rand_int(rng : Ref[UInt32], bound : Int32) -> Int32 {
  if bound <= 1 {
    0
  } else {
    (c19_mulberry32(rng) % bound.reinterpret_as_uint()).reinterpret_as_int()
  }
}

///|
fn c19_marker_key(entity : String, property : String, rid : String) -> String {
  "__axiom_seq_alloc__:" + entity + "." + property + ":" + rid
}

///|
fn c19_norm_marker(v : @driver.SqlValue?) -> Int64? {
  match v {
    Some(@driver.SqlValue::Int(i)) => Some(i)
    _ => None
  }
}

///|
fn c19_build_entity_schema() -> @core.Schema raise Error {
  let base_item = @core.Entity::new("C19Item", properties=[
    @core.Property::string("tenant", nullable=false),
    @core.Property::boolean("active", nullable=false),
    @core.Property::int("vseq", nullable=true),
    @core.Property::int("mseq", nullable=true),
  ])
  let active_item = @core.Entity::filtered(
    "C19ActiveItem",
    base_entity="C19Item",
    match_exp=@core.BoolExp::atom(
      "active",
      @core.MatchOp::Eq(Json::boolean(true)),
    ),
    properties=[
      @core.Property::int(
        "vseq",
        nullable=true,
        computation=Some(
          @core.ComputationSpec::ScopedSequence({
            name: "c19_active_vseq",
            scope: [
              @core.ScopedSequenceScopeItem::ScalarScope(
                name="tenant",
                path="tenant",
                scalar_type=@core.ScalarType::String,
              ),
            ],
            initial_value: 1L,
            step: 1L,
            allow_manual_value: false,
            match_exp: None,
            initialize_from: None,
          }),
        ),
      ),
      @core.Property::int(
        "mseq",
        nullable=true,
        computation=Some(
          @core.ComputationSpec::ScopedSequence({
            name: "c19_active_mseq",
            scope: [
              @core.ScopedSequenceScopeItem::ScalarScope(
                name="tenant",
                path="tenant",
                scalar_type=@core.ScalarType::String,
              ),
            ],
            initial_value: 1L,
            step: 1L,
            allow_manual_value: true,
            match_exp: None,
            initialize_from: None,
          }),
        ),
      ),
    ],
  )
  @core.Schema::new(entities=[base_item, active_item])
}

///|
async fn verify_d_c17_01_adversarial_regressions(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let schema = c19_build_entity_schema()
  let ctrl = @runtime.Controller::new(schema, driver)
  let _ = @computations.register_builtin_computations_on_controller(ctrl)
  let reg = @computations.builtin_computation_registry(schema)
  let sched = @runtime.Scheduler::new_with_schema(
    reg.resolve_schema_handles(schema, strict=true),
    schema,
  )
  ctrl.setup()

  // =========================================================================
  // 1. ADV-C17-P1: Cross-scope SAVEPOINT rollback MUST preserve legitimate
  //    unmodified re-entry (both cross-tx AND same-tx).
  // =========================================================================
  // 1a. Cross-tx initial creation in scope "t1" -> vseq=1
  let _ = ctrl.create_fact(
    "C19Item",
    Map([
      ("id", @driver.SqlValue::Text("p1_r1")),
      ("tenant", @driver.SqlValue::Text("t1")),
      ("active", @driver.SqlValue::Bool(true)),
    ]),
  )
  assert_eq(
    ctrl
    .find_one(
      "C19Item",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("p1_r1")),
    )
    .unwrap()
    .get("vseq"),
    Some(@driver.SqlValue::Int(1L)),
  )

  let p1_ok = @driver.with_transaction(driver, async fn(tx) {
    tx.savepoint("sp_adv_p1")
    let sp_aborted = try {
      let evs_del : Array[@storage.RecordMutationEvent] = []
      let _ = ctrl.storage.delete_in_tx(
        tx,
        "C19Item",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("p1_r1")),
        evs_del,
      )
      sched.propagate(ctrl.storage, tx, 100L, evs_del, [])

      let evs_fail : Array[@storage.RecordMutationEvent] = []
      let _ = ctrl.storage.create_in_tx(
        tx,
        "C19Item",
        Map([
          ("id", @driver.SqlValue::Text("p1_bad")),
          ("tenant", @driver.SqlValue::Text("t_bad_p1")),
          ("active", @driver.SqlValue::Bool(true)),
          ("vseq", @driver.SqlValue::Int(999L)),
        ]),
        evs_fail,
      )
      let _ = ctrl.storage.update_in_tx(
        tx,
        "C19Item",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("p1_bad")),
        Map([("vseq", @driver.SqlValue::Null)]),
        evs_fail,
      )
      // Recreate p1_r1 empty in brand-new scope "t_fresh_p1" -> Phase A allocates 1
      // (colliding integer with outer tx's "t1":1, prev_marker=None) before p1_bad aborts Phase B!
      let _ = ctrl.storage.create_in_tx(
        tx,
        "C19Item",
        Map([
          ("id", @driver.SqlValue::Text("p1_r1")),
          ("tenant", @driver.SqlValue::Text("t_fresh_p1")),
          ("active", @driver.SqlValue::Bool(true)),
        ]),
        evs_fail,
      )
      sched.propagate(ctrl.storage, tx, 100L, evs_fail, [])
      tx.release_savepoint("sp_adv_p1")
      false
    } catch {
      _ => {
        tx.rollback_to_savepoint("sp_adv_p1")
        tx.release_savepoint("sp_adv_p1")
        true
      }
    }
    assert_true(sp_aborted)

    // Outer tx: legitimate leave + unmodified re-entry MUST SUCCEED and preserve vseq=1!
    let evs_leave : Array[@storage.RecordMutationEvent] = []
    let _ = ctrl.storage.update_in_tx(
      tx,
      "C19Item",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("p1_r1")),
      Map([("active", @driver.SqlValue::Bool(false))]),
      evs_leave,
    )
    sched.propagate(ctrl.storage, tx, 100L, evs_leave, [])

    let evs_re : Array[@storage.RecordMutationEvent] = []
    let _ = ctrl.storage.update_in_tx(
      tx,
      "C19Item",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("p1_r1")),
      Map([("active", @driver.SqlValue::Bool(true))]),
      evs_re,
    )
    let re_ok = try {
      sched.propagate(ctrl.storage, tx, 100L, evs_re, [])
      true
    } catch {
      _ => false
    }
    re_ok
  })
  assert_true(p1_ok)
  assert_eq(
    ctrl
    .find_one(
      "C19Item",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("p1_r1")),
    )
    .unwrap()
    .get("vseq"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    ctrl.get_global_value(c19_marker_key("C19ActiveItem", "vseq", "p1_r1")),
    Some(@driver.SqlValue::Int(1L)),
  )
  // Verify "t1" counter was NOT burned by legitimate re-entry (next is 2)
  let _ = ctrl.create_fact(
    "C19Item",
    Map([
      ("id", @driver.SqlValue::Text("p1_r2")),
      ("tenant", @driver.SqlValue::Text("t1")),
      ("active", @driver.SqlValue::Bool(true)),
    ]),
  )
  assert_eq(
    ctrl
    .find_one(
      "C19Item",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("p1_r2")),
    )
    .unwrap()
    .get("vseq"),
    Some(@driver.SqlValue::Int(2L)),
  )

  // =========================================================================
  // 2. ADV-C17-P2: Cross-scope SAVEPOINT rollback MUST block illegal tampered
  //    value re-entry (security bypass prevention).
  // =========================================================================
  let _ = ctrl.create_fact(
    "C19Item",
    Map([
      ("id", @driver.SqlValue::Text("p2_r1")),
      ("tenant", @driver.SqlValue::Text("p2_t1")),
      ("active", @driver.SqlValue::Bool(true)),
    ]),
  )
  // Pre-burn p2_t2:1 so next allocation in p2_t2 is 2
  let _ = ctrl.create_fact(
    "C19Item",
    Map([
      ("id", @driver.SqlValue::Text("p2_seed")),
      ("tenant", @driver.SqlValue::Text("p2_t2")),
      ("active", @driver.SqlValue::Bool(true)),
    ]),
  )
  assert_eq(
    ctrl
    .find_one(
      "C19Item",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("p2_r1")),
    )
    .unwrap()
    .get("vseq"),
    Some(@driver.SqlValue::Int(1L)),
  )

  let p2_tamper_succeeded = @driver.with_transaction(driver, async fn(tx) {
    tx.savepoint("sp_adv_p2")
    let sp_aborted = try {
      // Step 1 in savepoint: delete & recreate p2_r1 in p2_t2 -> allocates 2 (DB marker=2)
      let evs1 : Array[@storage.RecordMutationEvent] = []
      let _ = ctrl.storage.delete_in_tx(
        tx,
        "C19Item",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("p2_r1")),
        evs1,
      )
      let _ = ctrl.storage.create_in_tx(
        tx,
        "C19Item",
        Map([
          ("id", @driver.SqlValue::Text("p2_r1")),
          ("tenant", @driver.SqlValue::Text("p2_t2")),
          ("active", @driver.SqlValue::Bool(true)),
        ]),
        evs1,
      )
      sched.propagate(ctrl.storage, tx, 100L, evs1, [])

      // Step 2 in savepoint: same-batch failing row + delete p2_r1 + empty recreate in fresh p2_t3
      // -> Phase A allocates 1 with prev_marker=Some(2) before p2_bad aborts Phase B!
      let evs2 : Array[@storage.RecordMutationEvent] = []
      let _ = ctrl.storage.create_in_tx(
        tx,
        "C19Item",
        Map([
          ("id", @driver.SqlValue::Text("p2_bad")),
          ("tenant", @driver.SqlValue::Text("p2_bad_t")),
          ("active", @driver.SqlValue::Bool(true)),
          ("vseq", @driver.SqlValue::Int(999L)),
        ]),
        evs2,
      )
      let _ = ctrl.storage.update_in_tx(
        tx,
        "C19Item",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("p2_bad")),
        Map([("vseq", @driver.SqlValue::Null)]),
        evs2,
      )
      let _ = ctrl.storage.delete_in_tx(
        tx,
        "C19Item",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("p2_r1")),
        evs2,
      )
      let _ = ctrl.storage.create_in_tx(
        tx,
        "C19Item",
        Map([
          ("id", @driver.SqlValue::Text("p2_r1")),
          ("tenant", @driver.SqlValue::Text("p2_t3")),
          ("active", @driver.SqlValue::Bool(true)),
        ]),
        evs2,
      )
      sched.propagate(ctrl.storage, tx, 100L, evs2, [])
      tx.release_savepoint("sp_adv_p2")
      false
    } catch {
      _ => {
        tx.rollback_to_savepoint("sp_adv_p2")
        tx.release_savepoint("sp_adv_p2")
        true
      }
    }
    assert_true(sp_aborted)

    // Outer tx: leave view and ILLEGALLY TAMPER vseq=2 then re-enter -> MUST FAIL!
    let evs_leave : Array[@storage.RecordMutationEvent] = []
    let _ = ctrl.storage.update_in_tx(
      tx,
      "C19Item",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("p2_r1")),
      Map([("active", @driver.SqlValue::Bool(false))]),
      evs_leave,
    )
    sched.propagate(ctrl.storage, tx, 100L, evs_leave, [])

    tx.savepoint("sp_adv_p2_check")
    let ok = try {
      let evs_tamper : Array[@storage.RecordMutationEvent] = []
      let _ = ctrl.storage.update_in_tx(
        tx,
        "C19Item",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("p2_r1")),
        Map([
          ("active", @driver.SqlValue::Bool(true)),
          ("vseq", @driver.SqlValue::Int(2L)),
        ]),
        evs_tamper,
      )
      sched.propagate(ctrl.storage, tx, 100L, evs_tamper, [])
      tx.release_savepoint("sp_adv_p2_check")
      true
    } catch {
      _ => {
        tx.rollback_to_savepoint("sp_adv_p2_check")
        tx.release_savepoint("sp_adv_p2_check")
        false
      }
    }
    ok
  })
  assert_false(p2_tamper_succeeded)

  // =========================================================================
  // 3. ADV-C17-P3 (a/b/c/d): Same-tx_id multi-propagate physical delete after
  //    vseq=Null (outside view, in view, or direct delete) + empty recreate +
  //    overwrite vseq=1 MUST keep DB marker cleared (Some(Null)) and reject
  //    Path-B manual re-entry!
  // =========================================================================
  // 3a. Exact ADV-C17-P3 (leave view + vseq=Null -> Delete -> Create(empty) -> Update(vseq=1))
  let p3a_marker : @driver.SqlValue? = @driver.with_transaction(driver, async fn(
    tx,
  ) {
    let evs1 : Array[@storage.RecordMutationEvent] = []
    let _ = ctrl.storage.create_in_tx(
      tx,
      "C19Item",
      Map([
        ("id", @driver.SqlValue::Text("p3a_r1")),
        ("tenant", @driver.SqlValue::Text("p3a_t")),
        ("active", @driver.SqlValue::Bool(true)),
      ]),
      evs1,
    )
    sched.propagate(ctrl.storage, tx, 100L, evs1, [])

    let evs2 : Array[@storage.RecordMutationEvent] = []
    let _ = ctrl.storage.update_in_tx(
      tx,
      "C19Item",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("p3a_r1")),
      Map([
        ("active", @driver.SqlValue::Bool(false)),
        ("vseq", @driver.SqlValue::Null),
      ]),
      evs2,
    )
    let _ = ctrl.storage.delete_in_tx(
      tx,
      "C19Item",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("p3a_r1")),
      evs2,
    )
    let _ = ctrl.storage.create_in_tx(
      tx,
      "C19Item",
      Map([
        ("id", @driver.SqlValue::Text("p3a_r1")),
        ("tenant", @driver.SqlValue::Text("p3a_t")),
        ("active", @driver.SqlValue::Bool(true)),
      ]),
      evs2,
    )
    let _ = ctrl.storage.update_in_tx(
      tx,
      "C19Item",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("p3a_r1")),
      Map([("vseq", @driver.SqlValue::Int(1L))]),
      evs2,
    )
    sched.propagate(ctrl.storage, tx, 100L, evs2, [])
    ctrl.storage.get_global_value_in_tx(
      tx,
      c19_marker_key("C19ActiveItem", "vseq", "p3a_r1"),
    )
  })
  assert_eq(p3a_marker, Some(@driver.SqlValue::Null))

  // 3b. In-view vseq=Null -> Delete -> Create(empty) -> Update(vseq=1)
  let p3b_marker : @driver.SqlValue? = @driver.with_transaction(driver, async fn(
    tx,
  ) {
    let evs1 : Array[@storage.RecordMutationEvent] = []
    let _ = ctrl.storage.create_in_tx(
      tx,
      "C19Item",
      Map([
        ("id", @driver.SqlValue::Text("p3b_r1")),
        ("tenant", @driver.SqlValue::Text("p3b_t")),
        ("active", @driver.SqlValue::Bool(true)),
      ]),
      evs1,
    )
    sched.propagate(ctrl.storage, tx, 100L, evs1, [])

    let evs2 : Array[@storage.RecordMutationEvent] = []
    let _ = ctrl.storage.update_in_tx(
      tx,
      "C19Item",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("p3b_r1")),
      Map([("vseq", @driver.SqlValue::Null)]),
      evs2,
    )
    let _ = ctrl.storage.delete_in_tx(
      tx,
      "C19Item",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("p3b_r1")),
      evs2,
    )
    let _ = ctrl.storage.create_in_tx(
      tx,
      "C19Item",
      Map([
        ("id", @driver.SqlValue::Text("p3b_r1")),
        ("tenant", @driver.SqlValue::Text("p3b_t")),
        ("active", @driver.SqlValue::Bool(true)),
      ]),
      evs2,
    )
    let _ = ctrl.storage.update_in_tx(
      tx,
      "C19Item",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("p3b_r1")),
      Map([("vseq", @driver.SqlValue::Int(1L))]),
      evs2,
    )
    sched.propagate(ctrl.storage, tx, 100L, evs2, [])
    ctrl.storage.get_global_value_in_tx(
      tx,
      c19_marker_key("C19ActiveItem", "vseq", "p3b_r1"),
    )
  })
  assert_eq(p3b_marker, Some(@driver.SqlValue::Null))

  // 3c. Direct Delete -> Create(empty) -> Update(vseq=1)
  let p3c_marker : @driver.SqlValue? = @driver.with_transaction(driver, async fn(
    tx,
  ) {
    let evs1 : Array[@storage.RecordMutationEvent] = []
    let _ = ctrl.storage.create_in_tx(
      tx,
      "C19Item",
      Map([
        ("id", @driver.SqlValue::Text("p3c_r1")),
        ("tenant", @driver.SqlValue::Text("p3c_t")),
        ("active", @driver.SqlValue::Bool(true)),
      ]),
      evs1,
    )
    sched.propagate(ctrl.storage, tx, 100L, evs1, [])

    let evs2 : Array[@storage.RecordMutationEvent] = []
    let _ = ctrl.storage.delete_in_tx(
      tx,
      "C19Item",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("p3c_r1")),
      evs2,
    )
    let _ = ctrl.storage.create_in_tx(
      tx,
      "C19Item",
      Map([
        ("id", @driver.SqlValue::Text("p3c_r1")),
        ("tenant", @driver.SqlValue::Text("p3c_t")),
        ("active", @driver.SqlValue::Bool(true)),
      ]),
      evs2,
    )
    let _ = ctrl.storage.update_in_tx(
      tx,
      "C19Item",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("p3c_r1")),
      Map([("vseq", @driver.SqlValue::Int(1L))]),
      evs2,
    )
    sched.propagate(ctrl.storage, tx, 100L, evs2, [])
    ctrl.storage.get_global_value_in_tx(
      tx,
      c19_marker_key("C19ActiveItem", "vseq", "p3c_r1"),
    )
  })
  assert_eq(p3c_marker, Some(@driver.SqlValue::Null))

  // 3d. ADV-C17-P3 Path B: leave+Null -> Delete -> Create(empty) -> leave -> manual re-enter(1) MUST FAIL!
  let p3d_manual_ok = @driver.with_transaction(driver, async fn(tx) {
    let evs1 : Array[@storage.RecordMutationEvent] = []
    let _ = ctrl.storage.create_in_tx(
      tx,
      "C19Item",
      Map([
        ("id", @driver.SqlValue::Text("p3d_r1")),
        ("tenant", @driver.SqlValue::Text("p3d_t")),
        ("active", @driver.SqlValue::Bool(true)),
      ]),
      evs1,
    )
    sched.propagate(ctrl.storage, tx, 100L, evs1, [])

    tx.savepoint("sp_p3d")
    let ok = try {
      let evs2 : Array[@storage.RecordMutationEvent] = []
      let _ = ctrl.storage.update_in_tx(
        tx,
        "C19Item",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("p3d_r1")),
        Map([
          ("active", @driver.SqlValue::Bool(false)),
          ("vseq", @driver.SqlValue::Null),
        ]),
        evs2,
      )
      let _ = ctrl.storage.delete_in_tx(
        tx,
        "C19Item",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("p3d_r1")),
        evs2,
      )
      let _ = ctrl.storage.create_in_tx(
        tx,
        "C19Item",
        Map([
          ("id", @driver.SqlValue::Text("p3d_r1")),
          ("tenant", @driver.SqlValue::Text("p3d_t")),
          ("active", @driver.SqlValue::Bool(true)),
        ]),
        evs2,
      )
      let _ = ctrl.storage.update_in_tx(
        tx,
        "C19Item",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("p3d_r1")),
        Map([("active", @driver.SqlValue::Bool(false))]),
        evs2,
      )
      let _ = ctrl.storage.update_in_tx(
        tx,
        "C19Item",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("p3d_r1")),
        Map([
          ("active", @driver.SqlValue::Bool(true)),
          ("vseq", @driver.SqlValue::Int(1L)),
        ]),
        evs2,
      )
      sched.propagate(ctrl.storage, tx, 100L, evs2, [])
      tx.release_savepoint("sp_p3d")
      true
    } catch {
      _ => {
        tx.rollback_to_savepoint("sp_p3d")
        tx.release_savepoint("sp_p3d")
        false
      }
    }
    ok
  })
  assert_false(p3d_manual_ok)

  // =========================================================================
  // 4. Same-tx_id `initialize_all` -> `propagate()` comprehensive suite
  //    (legitimate single-batch & split leave+re-enter, tamper reject,
  //     delete+manual reject, P3 & P3-Path-B, scope-switch colliding empty recreate).
  // =========================================================================
  // Pre-populate rows directly in storage before opening the same-tx_id test transaction
  for
    item in [
      ("init_a", "itA"),
      ("init_b", "itB"),
      ("init_c", "itC"),
      ("init_d", "itD"),
      ("init_e", "itE"),
    ] {
    let _ = ctrl.storage.create(
      driver,
      "C19Item",
      Map([
        ("id", @driver.SqlValue::Text(item.0)),
        ("tenant", @driver.SqlValue::Text(item.1)),
        ("active", @driver.SqlValue::Bool(true)),
      ]),
      [],
    )
  }

  let _ : Unit = @driver.with_transaction(driver, async fn(tx) {
    // Run initialize_all INSIDE this transaction!
    sched.initialize_all(ctrl.storage, tx, 100L, [])

    // (4a) Same-tx single-batch legitimate leave + unmodified re-entry on init_a -> MUST SUCCEED!
    let evs_4a : Array[@storage.RecordMutationEvent] = []
    let _ = ctrl.storage.update_in_tx(
      tx,
      "C19Item",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("init_a")),
      Map([("active", @driver.SqlValue::Bool(false))]),
      evs_4a,
    )
    let _ = ctrl.storage.update_in_tx(
      tx,
      "C19Item",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("init_a")),
      Map([("active", @driver.SqlValue::Bool(true))]),
      evs_4a,
    )
    sched.propagate(ctrl.storage, tx, 100L, evs_4a, [])
    assert_eq(
      ctrl.storage
      .find_one_in_tx(
        tx,
        "C19Item",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("init_a")),
      )
      .unwrap()
      .get("vseq"),
      Some(@driver.SqlValue::Int(1L)),
    )

    // (4b) Same-tx split-propagate legitimate leave (#1) + unmodified re-entry (#2) on init_b -> MUST SUCCEED!
    let evs_4b1 : Array[@storage.RecordMutationEvent] = []
    let _ = ctrl.storage.update_in_tx(
      tx,
      "C19Item",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("init_b")),
      Map([("active", @driver.SqlValue::Bool(false))]),
      evs_4b1,
    )
    sched.propagate(ctrl.storage, tx, 100L, evs_4b1, [])
    let evs_4b2 : Array[@storage.RecordMutationEvent] = []
    let _ = ctrl.storage.update_in_tx(
      tx,
      "C19Item",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("init_b")),
      Map([("active", @driver.SqlValue::Bool(true))]),
      evs_4b2,
    )
    sched.propagate(ctrl.storage, tx, 100L, evs_4b2, [])
    assert_eq(
      ctrl.storage
      .find_one_in_tx(
        tx,
        "C19Item",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("init_b")),
      )
      .unwrap()
      .get("vseq"),
      Some(@driver.SqlValue::Int(1L)),
    )

    // (4c) Same-tx after initialize_all: leave + tampered re-entry (vseq=99) on init_a -> MUST FAIL!
    tx.savepoint("sp_4c")
    let ok_4c = try {
      let evs_4c : Array[@storage.RecordMutationEvent] = []
      let _ = ctrl.storage.update_in_tx(
        tx,
        "C19Item",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("init_a")),
        Map([("active", @driver.SqlValue::Bool(false))]),
        evs_4c,
      )
      let _ = ctrl.storage.update_in_tx(
        tx,
        "C19Item",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("init_a")),
        Map([
          ("active", @driver.SqlValue::Bool(true)),
          ("vseq", @driver.SqlValue::Int(99L)),
        ]),
        evs_4c,
      )
      sched.propagate(ctrl.storage, tx, 100L, evs_4c, [])
      tx.release_savepoint("sp_4c")
      true
    } catch {
      _ => {
        tx.rollback_to_savepoint("sp_4c")
        tx.release_savepoint("sp_4c")
        false
      }
    }
    assert_false(ok_4c)

    // (4d) Same-tx after initialize_all: Delete + manual recreate (vseq=1) on init_c -> MUST FAIL!
    tx.savepoint("sp_4d")
    let ok_4d = try {
      let evs_4d : Array[@storage.RecordMutationEvent] = []
      let _ = ctrl.storage.delete_in_tx(
        tx,
        "C19Item",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("init_c")),
        evs_4d,
      )
      let _ = ctrl.storage.create_in_tx(
        tx,
        "C19Item",
        Map([
          ("id", @driver.SqlValue::Text("init_c")),
          ("tenant", @driver.SqlValue::Text("itC")),
          ("active", @driver.SqlValue::Bool(true)),
          ("vseq", @driver.SqlValue::Int(1L)),
        ]),
        evs_4d,
      )
      sched.propagate(ctrl.storage, tx, 100L, evs_4d, [])
      tx.release_savepoint("sp_4d")
      true
    } catch {
      _ => {
        tx.rollback_to_savepoint("sp_4d")
        tx.release_savepoint("sp_4d")
        false
      }
    }
    assert_false(ok_4d)

    // (4e) Same-tx after initialize_all: ADV-C17-P3 style (leave+Null -> Delete -> Create(empty) -> Update(1)) on init_c -> marker MUST be Null!
    let evs_4e : Array[@storage.RecordMutationEvent] = []
    let _ = ctrl.storage.update_in_tx(
      tx,
      "C19Item",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("init_c")),
      Map([
        ("active", @driver.SqlValue::Bool(false)),
        ("vseq", @driver.SqlValue::Null),
      ]),
      evs_4e,
    )
    let _ = ctrl.storage.delete_in_tx(
      tx,
      "C19Item",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("init_c")),
      evs_4e,
    )
    let _ = ctrl.storage.create_in_tx(
      tx,
      "C19Item",
      Map([
        ("id", @driver.SqlValue::Text("init_c")),
        ("tenant", @driver.SqlValue::Text("itC")),
        ("active", @driver.SqlValue::Bool(true)),
      ]),
      evs_4e,
    )
    let _ = ctrl.storage.update_in_tx(
      tx,
      "C19Item",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("init_c")),
      Map([("vseq", @driver.SqlValue::Int(1L))]),
      evs_4e,
    )
    sched.propagate(ctrl.storage, tx, 100L, evs_4e, [])
    assert_eq(
      ctrl.storage.get_global_value_in_tx(
        tx,
        c19_marker_key("C19ActiveItem", "vseq", "init_c"),
      ),
      Some(@driver.SqlValue::Null),
    )

    // (4f) Same-tx after initialize_all: ADV-C17-P3 Path B on init_d -> MUST FAIL!
    tx.savepoint("sp_4f")
    let ok_4f = try {
      let evs_4f : Array[@storage.RecordMutationEvent] = []
      let _ = ctrl.storage.update_in_tx(
        tx,
        "C19Item",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("init_d")),
        Map([
          ("active", @driver.SqlValue::Bool(false)),
          ("vseq", @driver.SqlValue::Null),
        ]),
        evs_4f,
      )
      let _ = ctrl.storage.delete_in_tx(
        tx,
        "C19Item",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("init_d")),
        evs_4f,
      )
      let _ = ctrl.storage.create_in_tx(
        tx,
        "C19Item",
        Map([
          ("id", @driver.SqlValue::Text("init_d")),
          ("tenant", @driver.SqlValue::Text("itD")),
          ("active", @driver.SqlValue::Bool(true)),
        ]),
        evs_4f,
      )
      let _ = ctrl.storage.update_in_tx(
        tx,
        "C19Item",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("init_d")),
        Map([("active", @driver.SqlValue::Bool(false))]),
        evs_4f,
      )
      let _ = ctrl.storage.update_in_tx(
        tx,
        "C19Item",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("init_d")),
        Map([
          ("active", @driver.SqlValue::Bool(true)),
          ("vseq", @driver.SqlValue::Int(1L)),
        ]),
        evs_4f,
      )
      sched.propagate(ctrl.storage, tx, 100L, evs_4f, [])
      tx.release_savepoint("sp_4f")
      true
    } catch {
      _ => {
        tx.rollback_to_savepoint("sp_4f")
        tx.release_savepoint("sp_4f")
        false
      }
    }
    assert_false(ok_4f)

    // (4g) Same-tx after initialize_all: Delete + empty recreate in fresh scope producing colliding 1 -> MUST SUCCEED & stay protected!
    let evs_4g : Array[@storage.RecordMutationEvent] = []
    let _ = ctrl.storage.delete_in_tx(
      tx,
      "C19Item",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("init_e")),
      evs_4g,
    )
    let _ = ctrl.storage.create_in_tx(
      tx,
      "C19Item",
      Map([
        ("id", @driver.SqlValue::Text("init_e")),
        ("tenant", @driver.SqlValue::Text("itE_fresh")),
        ("active", @driver.SqlValue::Bool(true)),
      ]),
      evs_4g,
    )
    sched.propagate(ctrl.storage, tx, 100L, evs_4g, [])
    assert_eq(
      ctrl.storage.get_global_value_in_tx(
        tx,
        c19_marker_key("C19ActiveItem", "vseq", "init_e"),
      ),
      Some(@driver.SqlValue::Int(1L)),
    )
  })

  // =========================================================================
  // 5. Attack Z & 7K-MUTATED-SAME hardening regressions
  // =========================================================================
  // 5a. Attack Z: pre-tampered in-view vseq=1 (marker=Null) -> single batch
  //     leave + re-enter(1) + leave(Null) + enter(empty -> Phase A allocates 1) MUST FAIL!
  let _ = ctrl.storage.create(
    driver,
    "C19Item",
    Map([
      ("id", @driver.SqlValue::Text("atk_z")),
      ("tenant", @driver.SqlValue::Text("atk_z_t")),
      ("active", @driver.SqlValue::Bool(true)),
      ("vseq", @driver.SqlValue::Int(1L)),
    ]),
    [],
  )
  assert_tx_fails(
    driver,
    ctrl.storage,
    sched,
    async fn(tx, evs) {
      let _ = ctrl.storage.update_in_tx(
        tx,
        "C19Item",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("atk_z")),
        Map([("active", @driver.SqlValue::Bool(false))]),
        evs,
      )
      let _ = ctrl.storage.update_in_tx(
        tx,
        "C19Item",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("atk_z")),
        Map([("active", @driver.SqlValue::Bool(true))]),
        evs,
      )
      let _ = ctrl.storage.update_in_tx(
        tx,
        "C19Item",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("atk_z")),
        Map([
          ("active", @driver.SqlValue::Bool(false)),
          ("vseq", @driver.SqlValue::Null),
        ]),
        evs,
      )
      let _ = ctrl.storage.update_in_tx(
        tx,
        "C19Item",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("atk_z")),
        Map([("active", @driver.SqlValue::Bool(true))]),
        evs,
      )
    },
    label="Attack Z",
  )

  // 5b. 7K-MUTATED-SAME: Create(empty) + Update(1) + Delete + Create(empty -> allocs 1) MUST SUCCEED with marker=1!
  assert_tx_succeeds(driver, ctrl.storage, sched, async fn(tx, evs) {
    let _ = ctrl.storage.create_in_tx(
      tx,
      "C19Item",
      Map([
        ("id", @driver.SqlValue::Text("kmut_1")),
        ("tenant", @driver.SqlValue::Text("kmut_t")),
        ("active", @driver.SqlValue::Bool(true)),
      ]),
      evs,
    )
    let _ = ctrl.storage.update_in_tx(
      tx,
      "C19Item",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("kmut_1")),
      Map([("vseq", @driver.SqlValue::Int(1L))]),
      evs,
    )
    let _ = ctrl.storage.delete_in_tx(
      tx,
      "C19Item",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("kmut_1")),
      evs,
    )
    let _ = ctrl.storage.create_in_tx(
      tx,
      "C19Item",
      Map([
        ("id", @driver.SqlValue::Text("kmut_1")),
        ("tenant", @driver.SqlValue::Text("kmut_t")),
        ("active", @driver.SqlValue::Bool(true)),
      ]),
      evs,
    )
  })
  assert_eq(
    ctrl.get_global_value(c19_marker_key("C19ActiveItem", "vseq", "kmut_1")),
    Some(@driver.SqlValue::Int(1L)),
  )

  // =========================================================================
  // 6. FilteredRelation cross-scope SAVEPOINT rollback (P1 & P2) + P3
  // =========================================================================
  let r_src = @core.Entity::new("C19RelSrc", properties=[
    @core.Property::string("name", nullable=false),
  ])
  let r_tgt = @core.Entity::new("C19RelTgt", properties=[
    @core.Property::string("name", nullable=false),
  ])
  let base_rel = @core.Relation::new(
    name=Some("C19BaseRel"),
    source="C19RelSrc",
    source_property="tgts",
    target="C19RelTgt",
    target_property="srcs",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::string("bucket", nullable=false),
      @core.Property::boolean("active", nullable=false),
      @core.Property::int("rseq", nullable=true),
    ],
  )
  let active_rel = @core.Relation::new(
    name=Some("C19ActiveRel"),
    source="C19RelSrc",
    source_property="active_tgts",
    target="C19RelTgt",
    target_property="active_srcs",
    cardinality=@core.Cardinality::ManyToMany,
    filtered=Some(
      @core.FilteredRelationSpec::new(
        base_relation="C19BaseRel",
        match_exp=@core.BoolExp::atom(
          "active",
          @core.MatchOp::Eq(Json::boolean(true)),
        ),
      ),
    ),
    properties=[
      @core.Property::int(
        "rseq",
        nullable=true,
        computation=Some(
          @core.ComputationSpec::ScopedSequence({
            name: "c19_active_rseq",
            scope: [
              @core.ScopedSequenceScopeItem::ScalarScope(
                name="bucket",
                path="bucket",
                scalar_type=@core.ScalarType::String,
              ),
            ],
            initial_value: 1L,
            step: 1L,
            allow_manual_value: false,
            match_exp: None,
            initialize_from: None,
          }),
        ),
      ),
    ],
  )
  let rel_schema = @core.Schema::new(entities=[r_src, r_tgt], relations=[
    base_rel, active_rel,
  ])
  let rctrl = @runtime.Controller::new(rel_schema, driver)
  let _ = @computations.register_builtin_computations_on_controller(rctrl)
  let rreg = @computations.builtin_computation_registry(rel_schema)
  let rsched = @runtime.Scheduler::new_with_schema(
    rreg.resolve_schema_handles(rel_schema, strict=true),
    rel_schema,
  )
  rctrl.setup()
  let _ = rctrl.create_fact(
    "C19RelSrc",
    Map([
      ("id", @driver.SqlValue::Text("rs1")),
      ("name", @driver.SqlValue::Text("s1")),
    ]),
  )
  let _ = rctrl.create_fact(
    "C19RelTgt",
    Map([
      ("id", @driver.SqlValue::Text("rt1")),
      ("name", @driver.SqlValue::Text("t1")),
    ]),
  )
  let _ = rctrl.create_fact(
    "C19RelTgt",
    Map([
      ("id", @driver.SqlValue::Text("rt2")),
      ("name", @driver.SqlValue::Text("t2")),
    ]),
  )
  let rl1 = rctrl.create_relation(
    "C19BaseRel",
    "rs1",
    "rt1",
    properties=Map([
      ("bucket", @driver.SqlValue::Text("b1")),
      ("active", @driver.SqlValue::Bool(true)),
    ]),
  )
  let rl1_id = rl1.id().unwrap()
  let rel_p1_ok = @driver.with_transaction(driver, async fn(tx) {
    tx.savepoint("sp_rel_p1")
    let aborted = try {
      let evs2 : Array[@storage.RecordMutationEvent] = []
      let rl_bad = rctrl.storage.create_relation_in_tx(
        tx,
        "C19BaseRel",
        "rs1",
        "rt2",
        evs2,
        properties=Map([
          ("bucket", @driver.SqlValue::Text("b_bad")),
          ("active", @driver.SqlValue::Bool(true)),
          ("rseq", @driver.SqlValue::Int(999L)),
        ]),
      )
      let rl_bad_id = rl_bad.id().unwrap()
      let _ = rctrl.storage.update_relation_by_id_in_tx(
        tx,
        "C19BaseRel",
        rl_bad_id,
        Map([("rseq", @driver.SqlValue::Null)]),
        evs2,
      )
      let _ = rctrl.storage.update_relation_by_id_in_tx(
        tx,
        "C19BaseRel",
        rl1_id,
        Map([
          ("active", @driver.SqlValue::Bool(false)),
          ("bucket", @driver.SqlValue::Text("b_fresh")),
          ("rseq", @driver.SqlValue::Null),
        ]),
        evs2,
      )
      let _ = rctrl.storage.update_relation_by_id_in_tx(
        tx,
        "C19BaseRel",
        rl1_id,
        Map([("active", @driver.SqlValue::Bool(true))]),
        evs2,
      )
      rsched.propagate(rctrl.storage, tx, 100L, evs2, [])
      tx.release_savepoint("sp_rel_p1")
      false
    } catch {
      _ => {
        tx.rollback_to_savepoint("sp_rel_p1")
        tx.release_savepoint("sp_rel_p1")
        true
      }
    }
    assert_true(aborted)
    // Outer tx: legitimate leave + unmodified re-entry on FilteredRelation MUST SUCCEED!
    let evs_l : Array[@storage.RecordMutationEvent] = []
    let _ = rctrl.storage.update_relation_by_id_in_tx(
      tx,
      "C19BaseRel",
      rl1_id,
      Map([("active", @driver.SqlValue::Bool(false))]),
      evs_l,
    )
    rsched.propagate(rctrl.storage, tx, 100L, evs_l, [])
    let evs_r : Array[@storage.RecordMutationEvent] = []
    let _ = rctrl.storage.update_relation_by_id_in_tx(
      tx,
      "C19BaseRel",
      rl1_id,
      Map([("active", @driver.SqlValue::Bool(true))]),
      evs_r,
    )
    rsched.propagate(rctrl.storage, tx, 100L, evs_r, [])
    true
  })
  assert_true(rel_p1_ok)
  assert_eq(
    rctrl.get_global_value(c19_marker_key("C19ActiveRel", "rseq", rl1_id)),
    Some(@driver.SqlValue::Int(1L)),
  )
}

///|
priv struct C19RefRow {
  tenant : String
  mut active : Bool
  mut vseq : Int64?
  mut mseq : Int64?
}

///|
priv struct C19RefWorld {
  rows : Map[String, C19RefRow]
  markers : Map[String, Int64?]
  vseq_counters : Map[String, Int64]
  mseq_counters : Map[String, Int64]
}

///|
fn C19RefWorld::new() -> C19RefWorld {
  {
    rows: Map([]),
    markers: Map([]),
    vseq_counters: Map([]),
    mseq_counters: Map([]),
  }
}

///|
fn C19RefWorld::clone(self : C19RefWorld) -> C19RefWorld {
  let rows : Map[String, C19RefRow] = Map([])
  self.rows.each(fn(k, r) {
    rows.set(k, {
      tenant: r.tenant,
      active: r.active,
      vseq: r.vseq,
      mseq: r.mseq,
    })
  })
  let markers : Map[String, Int64?] = Map([])
  self.markers.each(fn(k, v) { markers.set(k, v) })
  let vseq_counters : Map[String, Int64] = Map([])
  self.vseq_counters.each(fn(k, v) { vseq_counters.set(k, v) })
  let mseq_counters : Map[String, Int64] = Map([])
  self.mseq_counters.each(fn(k, v) { mseq_counters.set(k, v) })
  { rows, markers, vseq_counters, mseq_counters, }
}

///|
fn C19RefWorld::alloc_vseq(self : C19RefWorld, tenant : String) -> Int64 {
  let next = self.vseq_counters.get(tenant).unwrap_or(0L) + 1L
  self.vseq_counters.set(tenant, next)
  next
}

///|
fn C19RefWorld::alloc_mseq(self : C19RefWorld, tenant : String) -> Int64 {
  let next = self.mseq_counters.get(tenant).unwrap_or(0L) + 1L
  self.mseq_counters.set(tenant, next)
  next
}

///|
fn c19_fmt_opt_i64(v : Int64?) -> String {
  match v {
    Some(i) => "Some(" + i.to_string() + ")"
    None => "None"
  }
}

///|
fn c19_fmt_opt_sql(v : @driver.SqlValue?) -> String {
  match v {
    None => "None"
    Some(@driver.SqlValue::Null) => "Some(Null)"
    Some(@driver.SqlValue::Int(i)) => "Some(Int(" + i.to_string() + "))"
    Some(@driver.SqlValue::Float(f)) => "Some(Float(" + f.to_string() + "))"
    Some(@driver.SqlValue::Text(s)) => "Some(Text(" + s + "))"
    Some(@driver.SqlValue::Bool(b)) => "Some(Bool(" + b.to_string() + "))"
    Some(@driver.SqlValue::Bytes(_)) => "Some(Bytes)"
  }
}

///|
async fn c19_assert_world_matches_in_tx(
  storage : @storage.ERStorage,
  tx : &@driver.TransactionConn,
  expected : C19RefWorld,
  rids : Array[String],
  tenants : Array[String],
  ctx_label : String,
) -> Unit {
  for rid in rids {
    let db_row = storage.find_one_in_tx(
      tx,
      "C19Item",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
    )
    match (expected.rows.get(rid), db_row) {
      (None, None) => ()
      (Some(_), None) =>
        fail(ctx_label + ": expected row " + rid + " to exist, got None")
      (None, Some(_)) =>
        fail(ctx_label + ": expected row " + rid + " to be absent, got Some")
      (Some(er), Some(dr)) => {
        let exp_vseq = match er.vseq {
          Some(i) => Some(@driver.SqlValue::Int(i))
          None => Some(@driver.SqlValue::Null)
        }
        let exp_mseq = match er.mseq {
          Some(i) => Some(@driver.SqlValue::Int(i))
          None => Some(@driver.SqlValue::Null)
        }
        if dr.get("tenant") != Some(@driver.SqlValue::Text(er.tenant)) {
          fail(ctx_label + ": tenant mismatch on " + rid)
        }
        if dr.get("active") != Some(@driver.SqlValue::Bool(er.active)) {
          fail(ctx_label + ": active mismatch on " + rid)
        }
        if dr.get("vseq") != exp_vseq {
          fail(
            ctx_label +
            ": vseq mismatch on " +
            rid +
            " exp=" +
            c19_fmt_opt_sql(exp_vseq) +
            " got=" +
            c19_fmt_opt_sql(dr.get("vseq")),
          )
        }
        if dr.get("mseq") != exp_mseq {
          fail(
            ctx_label +
            ": mseq mismatch on " +
            rid +
            " exp=" +
            c19_fmt_opt_sql(exp_mseq) +
            " got=" +
            c19_fmt_opt_sql(dr.get("mseq")),
          )
        }
      }
    }
    let db_marker = c19_norm_marker(
      storage.get_global_value_in_tx(
        tx,
        c19_marker_key("C19ActiveItem", "vseq", rid),
      ),
    )
    let exp_marker = expected.markers.get(rid).unwrap_or(None)
    if db_marker != exp_marker {
      fail(
        ctx_label +
        ": marker mismatch on " +
        rid +
        " exp=" +
        c19_fmt_opt_i64(exp_marker) +
        " got=" +
        c19_fmt_opt_i64(db_marker),
      )
    }
  }
  for t in tenants {
    let key = "__axiom_seq__:c19_active_vseq:[[\"tenant\",\"string\",\"" +
      t +
      "\"]]"
    let db_c = c19_norm_marker(storage.get_global_value_in_tx(tx, key))
    let exp_c = expected.vseq_counters.get(t)
    if db_c != exp_c {
      fail(
        ctx_label +
        ": vseq counter mismatch for " +
        t +
        " exp=" +
        c19_fmt_opt_i64(exp_c) +
        " got=" +
        c19_fmt_opt_i64(db_c),
      )
    }
  }
}

///|
/// Executes one deterministic step inside an active transaction `tx` (wrapped in
/// a SAVEPOINT so failed or intentionally rolled-back steps test SQL SAVEPOINT
/// rollback faithfully!) and verifies exact equivalence with `world`.
async fn c19_run_ref_step_in_tx(
  storage : @storage.ERStorage,
  sched : @runtime.Scheduler,
  tx : &@driver.TransactionConn,
  world : Ref[C19RefWorld],
  rng : Ref[UInt32],
  rids : Array[String],
  tenants : Array[String],
  seed : Int32,
  step : Int32,
) -> Unit {
  let rid = rids[c19_rand_int(rng, rids.length())]
  let tenant = tenants[c19_rand_int(rng, tenants.length())]
  let op = c19_rand_int(rng, 12)
  let force_rollback = c19_rand_int(rng, 5) == 0
  let sp_name = "sp_s" + seed.to_string() + "_" + step.to_string()
  let label = "seed=" +
    seed.to_string() +
    " step=" +
    step.to_string() +
    " op=" +
    op.to_string() +
    " rid=" +
    rid +
    " tenant=" +
    tenant +
    " force_rb=" +
    force_rollback.to_string()

  let saved = world.val.clone()
  let cand = world.val.clone()
  let mut expect_ok = true
  let mut did_op = true

  tx.savepoint(sp_name)
  let actual_ok = try {
    let evs : Array[@storage.RecordMutationEvent] = []
    let cur_opt = cand.rows.get(rid)
    match op {
      0 =>
        // Create empty (in view or out of view) if absent
        match cur_opt {
          None => {
            let active = c19_rand_int(rng, 3) != 0
            let _ = storage.create_in_tx(
              tx,
              "C19Item",
              Map([
                ("id", @driver.SqlValue::Text(rid)),
                ("tenant", @driver.SqlValue::Text(tenant)),
                ("active", @driver.SqlValue::Bool(active)),
              ]),
              evs,
            )
            let (vs, ms) = if active {
              let a = cand.alloc_vseq(tenant)
              let m = cand.alloc_mseq(tenant)
              cand.markers.set(rid, Some(a))
              (Some(a), Some(m))
            } else {
              (None, None)
            }
            cand.rows.set(rid, { tenant, active, vseq: vs, mseq: ms, })
          }
          Some(_) => did_op = false
        }
      1 =>
        // Create with manual vseq (colliding 1..3) if absent
        match cur_opt {
          None => {
            let active = c19_rand_int(rng, 2) == 0
            let man_v = (c19_rand_int(rng, 3) + 1).to_int64()
            let man_m = (c19_rand_int(rng, 3) + 10).to_int64()
            let _ = storage.create_in_tx(
              tx,
              "C19Item",
              Map([
                ("id", @driver.SqlValue::Text(rid)),
                ("tenant", @driver.SqlValue::Text(tenant)),
                ("active", @driver.SqlValue::Bool(active)),
                ("vseq", @driver.SqlValue::Int(man_v)),
                ("mseq", @driver.SqlValue::Int(man_m)),
              ]),
              evs,
            )
            if active {
              expect_ok = false
            } else {
              cand.rows.set(rid, {
                tenant,
                active: false,
                vseq: Some(man_v),
                mseq: Some(man_m),
              })
            }
          }
          Some(_) => did_op = false
        }
      2 =>
        // Leave view (optionally set vseq=Null or tamper vseq outside view)
        match cur_opt {
          Some(r) if r.active => {
            let mode = c19_rand_int(rng, 3)
            let patch : Map[String, @driver.SqlValue] = Map([
              ("active", @driver.SqlValue::Bool(false)),
            ])
            r.active = false
            if mode == 1 {
              patch.set("vseq", @driver.SqlValue::Null)
              r.vseq = None
            } else if mode == 2 {
              let nv = (c19_rand_int(rng, 3) + 1).to_int64()
              patch.set("vseq", @driver.SqlValue::Int(nv))
              r.vseq = Some(nv)
            }
            let _ = storage.update_in_tx(
              tx,
              "C19Item",
              @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
              patch,
              evs,
            )
          }
          _ => did_op = false
        }
      3 =>
        // Outside-view tamper or clear vseq
        match cur_opt {
          Some(r) if !r.active => {
            let mode = c19_rand_int(rng, 3)
            if mode == 0 {
              let _ = storage.update_in_tx(
                tx,
                "C19Item",
                @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
                Map([("vseq", @driver.SqlValue::Null)]),
                evs,
              )
              r.vseq = None
            } else {
              let nv = (c19_rand_int(rng, 4) + 1).to_int64()
              let _ = storage.update_in_tx(
                tx,
                "C19Item",
                @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
                Map([("vseq", @driver.SqlValue::Int(nv))]),
                evs,
              )
              r.vseq = Some(nv)
            }
          }
          _ => did_op = false
        }
      4 =>
        // Enter view from outside view (unmodified, tampered, or Null)
        match cur_opt {
          Some(r) if !r.active => {
            let mode = c19_rand_int(rng, 3)
            let patch : Map[String, @driver.SqlValue] = Map([
              ("active", @driver.SqlValue::Bool(true)),
            ])
            let mut eff_v = r.vseq
            if mode == 1 {
              let nv = (c19_rand_int(rng, 3) + 1).to_int64()
              patch.set("vseq", @driver.SqlValue::Int(nv))
              eff_v = Some(nv)
            } else if mode == 2 {
              patch.set("vseq", @driver.SqlValue::Null)
              eff_v = None
            }
            let _ = storage.update_in_tx(
              tx,
              "C19Item",
              @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
              patch,
              evs,
            )
            r.active = true
            match eff_v {
              None => {
                let a = cand.alloc_vseq(r.tenant)
                r.vseq = Some(a)
                cand.markers.set(rid, Some(a))
                if r.mseq is None {
                  r.mseq = Some(cand.alloc_mseq(r.tenant))
                }
              }
              Some(v) => {
                let mk = cand.markers.get(rid).unwrap_or(None)
                if mk == Some(v) {
                  r.vseq = Some(v)
                  if r.mseq is None {
                    r.mseq = Some(cand.alloc_mseq(r.tenant))
                  }
                } else {
                  expect_ok = false
                }
              }
            }
          }
          _ => did_op = false
        }
      5 =>
        // Physical delete
        match cur_opt {
          Some(_) => {
            let _ = storage.delete_in_tx(
              tx,
              "C19Item",
              @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
              evs,
            )
            cand.rows.remove(rid)
            cand.markers.set(rid, None)
          }
          None => did_op = false
        }
      6 =>
        // Same-batch Delete + empty recreate in possibly colliding scope
        match cur_opt {
          Some(_) => {
            let _ = storage.delete_in_tx(
              tx,
              "C19Item",
              @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
              evs,
            )
            let _ = storage.create_in_tx(
              tx,
              "C19Item",
              Map([
                ("id", @driver.SqlValue::Text(rid)),
                ("tenant", @driver.SqlValue::Text(tenant)),
                ("active", @driver.SqlValue::Bool(true)),
              ]),
              evs,
            )
            let a = cand.alloc_vseq(tenant)
            let m = cand.alloc_mseq(tenant)
            cand.markers.set(rid, Some(a))
            cand.rows.set(rid, {
              tenant,
              active: true,
              vseq: Some(a),
              mseq: Some(m),
            })
          }
          None => did_op = false
        }
      7 =>
        // Same-batch Delete + manual recreate with exact previous vseq -> MUST FAIL!
        match cur_opt {
          Some(r) => {
            let man_v = r.vseq.unwrap_or(1L)
            let _ = storage.delete_in_tx(
              tx,
              "C19Item",
              @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
              evs,
            )
            let _ = storage.create_in_tx(
              tx,
              "C19Item",
              Map([
                ("id", @driver.SqlValue::Text(rid)),
                ("tenant", @driver.SqlValue::Text(tenant)),
                ("active", @driver.SqlValue::Bool(true)),
                ("vseq", @driver.SqlValue::Int(man_v)),
              ]),
              evs,
            )
            expect_ok = false
          }
          None => did_op = false
        }
      8 =>
        // Same-batch Create(empty) + Delete + Create(empty) (`7K`)
        match cur_opt {
          None => {
            let _ = storage.create_in_tx(
              tx,
              "C19Item",
              Map([
                ("id", @driver.SqlValue::Text(rid)),
                ("tenant", @driver.SqlValue::Text(tenant)),
                ("active", @driver.SqlValue::Bool(true)),
              ]),
              evs,
            )
            let _ = storage.delete_in_tx(
              tx,
              "C19Item",
              @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
              evs,
            )
            let _ = storage.create_in_tx(
              tx,
              "C19Item",
              Map([
                ("id", @driver.SqlValue::Text(rid)),
                ("tenant", @driver.SqlValue::Text(tenant)),
                ("active", @driver.SqlValue::Bool(true)),
              ]),
              evs,
            )
            let a = cand.alloc_vseq(tenant)
            let m = cand.alloc_mseq(tenant)
            cand.markers.set(rid, Some(a))
            cand.rows.set(rid, {
              tenant,
              active: true,
              vseq: Some(a),
              mseq: Some(m),
            })
          }
          Some(_) => did_op = false
        }
      9 =>
        // ADV-C17-P3 pattern: (leave+Null or in-view Null) -> Delete -> Create(empty) -> Update(vseq=old)
        match cur_opt {
          Some(r) if r.active => {
            let old_v = r.vseq.unwrap_or(1L)
            let leave_first = c19_rand_int(rng, 2) == 0
            if leave_first {
              let _ = storage.update_in_tx(
                tx,
                "C19Item",
                @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
                Map([
                  ("active", @driver.SqlValue::Bool(false)),
                  ("vseq", @driver.SqlValue::Null),
                ]),
                evs,
              )
            } else {
              let _ = storage.update_in_tx(
                tx,
                "C19Item",
                @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
                Map([("vseq", @driver.SqlValue::Null)]),
                evs,
              )
            }
            let _ = storage.delete_in_tx(
              tx,
              "C19Item",
              @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
              evs,
            )
            let _ = storage.create_in_tx(
              tx,
              "C19Item",
              Map([
                ("id", @driver.SqlValue::Text(rid)),
                ("tenant", @driver.SqlValue::Text(tenant)),
                ("active", @driver.SqlValue::Bool(true)),
              ]),
              evs,
            )
            let _ = storage.update_in_tx(
              tx,
              "C19Item",
              @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
              Map([("vseq", @driver.SqlValue::Int(old_v))]),
              evs,
            )
            // Post-batch vseq is non-null (old_v), so Phase A does NOT run for vseq (but runs for mseq!)
            let m = cand.alloc_mseq(tenant)
            cand.markers.set(rid, None)
            cand.rows.set(rid, {
              tenant,
              active: true,
              vseq: Some(old_v),
              mseq: Some(m),
            })
          }
          _ => did_op = false
        }
      10 =>
        // Single-batch legitimate leave + unmodified re-entry (`Dv(v), Cv(v)`)
        match cur_opt {
          Some(r) if r.active => {
            let _ = storage.update_in_tx(
              tx,
              "C19Item",
              @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
              Map([("active", @driver.SqlValue::Bool(false))]),
              evs,
            )
            let _ = storage.update_in_tx(
              tx,
              "C19Item",
              @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
              Map([("active", @driver.SqlValue::Bool(true))]),
              evs,
            )
            match r.vseq {
              None => {
                let a = cand.alloc_vseq(r.tenant)
                r.vseq = Some(a)
                cand.markers.set(rid, Some(a))
              }
              Some(v) =>
                if cand.markers.get(rid).unwrap_or(None) != Some(v) {
                  expect_ok = false
                }
            }
          }
          _ => did_op = false
        }
      _ =>
        // Op 11: Interrupted Phase A inside SAVEPOINT (colliding fresh scope allocating 1 + failing bad row -> rollback!)
        match cur_opt {
          Some(_) => {
            let fresh_t = "t_sp_s" + seed.to_string() + "_" + step.to_string()
            let bad_t = "t_bad_s" + seed.to_string() + "_" + step.to_string()
            let _ = storage.create_in_tx(
              tx,
              "C19Item",
              Map([
                ("id", @driver.SqlValue::Text("sp_bad")),
                ("tenant", @driver.SqlValue::Text(bad_t)),
                ("active", @driver.SqlValue::Bool(true)),
                ("vseq", @driver.SqlValue::Int(999L)),
              ]),
              evs,
            )
            let _ = storage.update_in_tx(
              tx,
              "C19Item",
              @storage.MatchExp::Eq("id", @driver.SqlValue::Text("sp_bad")),
              Map([("vseq", @driver.SqlValue::Null)]),
              evs,
            )
            let _ = storage.delete_in_tx(
              tx,
              "C19Item",
              @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
              evs,
            )
            let _ = storage.create_in_tx(
              tx,
              "C19Item",
              Map([
                ("id", @driver.SqlValue::Text(rid)),
                ("tenant", @driver.SqlValue::Text(fresh_t)),
                ("active", @driver.SqlValue::Bool(true)),
              ]),
              evs,
            )
            expect_ok = false
          }
          None => did_op = false
        }
    }
    if did_op {
      sched.propagate(storage, tx, 100L, evs, [])
    }
    true
  } catch {
    _ => false
  }

  if !did_op {
    tx.release_savepoint(sp_name)
    return
  }

  if actual_ok != expect_ok {
    tx.rollback_to_savepoint(sp_name)
    tx.release_savepoint(sp_name)
    fail(
      label +
      ": propagate outcome mismatch exp=" +
      expect_ok.to_string() +
      " got=" +
      actual_ok.to_string(),
    )
  }

  if !actual_ok || force_rollback {
    tx.rollback_to_savepoint(sp_name)
    tx.release_savepoint(sp_name)
    world.val = saved
  } else {
    tx.release_savepoint(sp_name)
    world.val = cand
  }

  c19_assert_world_matches_in_tx(storage, tx, world.val, rids, tenants, label)
}

///|
async fn verify_d_c17_01_view_lifecycle_reference_sweeper(
  driver : &@driver.DatabaseDriver,
  num_seeds : Int32,
  steps_per_seed : Int32,
) -> Unit {
  let rids = ["r0", "r1", "r2"]
  let tenants = ["tA", "tB", "tC"]

  for seed = 1; seed <= num_seeds; seed = seed + 1 {
    let rng : Ref[UInt32] = { val: (seed * 977 + 131).reinterpret_as_uint(), }
    let schema = c19_build_entity_schema()
    let ctrl = @runtime.Controller::new(schema, driver)
    let _ = @computations.register_builtin_computations_on_controller(ctrl)
    let reg = @computations.builtin_computation_registry(schema)
    let sched = @runtime.Scheduler::new_with_schema(
      reg.resolve_schema_handles(schema, strict=true),
      schema,
    )

    // Fresh tables per seed
    ctrl.storage.setup(driver)
    // Clean any leftover rows & internal dict keys from previous seed on same DB
    let _ : Unit = @driver.with_transaction(driver, async fn(tx) {
      let _ = tx.execute("DELETE FROM \"C19Item\"", [])
      let _ = tx.execute("DELETE FROM \"_RealDictionary_\"", [])
    })

    let world : Ref[C19RefWorld] = { val: C19RefWorld::new(), }
    // Pre-populate 2 initial rows (r0 active, r1 active/inactive)
    let t0 = tenants[c19_rand_int(rng, tenants.length())]
    let t1 = tenants[c19_rand_int(rng, tenants.length())]
    let r1_active = c19_rand_int(rng, 2) == 0
    let _ = ctrl.storage.create(
      driver,
      "C19Item",
      Map([
        ("id", @driver.SqlValue::Text("r0")),
        ("tenant", @driver.SqlValue::Text(t0)),
        ("active", @driver.SqlValue::Bool(true)),
      ]),
      [],
    )
    let _ = ctrl.storage.create(
      driver,
      "C19Item",
      Map([
        ("id", @driver.SqlValue::Text("r1")),
        ("tenant", @driver.SqlValue::Text(t1)),
        ("active", @driver.SqlValue::Bool(r1_active)),
      ]),
      [],
    )
    let a0 = world.val.alloc_vseq(t0)
    let m0 = world.val.alloc_mseq(t0)
    world.val.markers.set("r0", Some(a0))
    world.val.rows.set("r0", {
      tenant: t0,
      active: true,
      vseq: Some(a0),
      mseq: Some(m0),
    })
    if r1_active {
      let a1 = world.val.alloc_vseq(t1)
      let m1 = world.val.alloc_mseq(t1)
      world.val.markers.set("r1", Some(a1))
      world.val.rows.set("r1", {
        tenant: t1,
        active: true,
        vseq: Some(a1),
        mseq: Some(m1),
      })
    } else {
      world.val.rows.set("r1", {
        tenant: t1,
        active: false,
        vseq: None,
        mseq: None,
      })
    }

    if seed % 2 == 1 {
      // Odd seeds: initialize_all AND first half of steps run inside the EXACT SAME tx_id,
      // then second half runs across fresh transactions!
      let mid = steps_per_seed / 2
      let _ : Unit = @driver.with_transaction(driver, async fn(tx) {
        sched.initialize_all(ctrl.storage, tx, 100L, [])
        c19_assert_world_matches_in_tx(
          ctrl.storage,
          tx,
          world.val,
          rids,
          tenants,
          "seed=" + seed.to_string() + " post_init_same_tx",
        )
        for step = 0; step < mid; step = step + 1 {
          c19_run_ref_step_in_tx(
            ctrl.storage,
            sched,
            tx,
            world,
            rng,
            rids,
            tenants,
            seed,
            step,
          )
        }
      })
      for step = mid; step < steps_per_seed; step = step + 1 {
        let _ : Unit = @driver.with_transaction(driver, async fn(tx) {
          c19_run_ref_step_in_tx(
            ctrl.storage,
            sched,
            tx,
            world,
            rng,
            rids,
            tenants,
            seed,
            step,
          )
        })
      }
    } else {
      // Even seeds: Controller::setup() in setup tx, then alternate multi-step tx & single-step tx!
      ctrl.setup()
      let mut step = 0
      while step < steps_per_seed {
        let batch_len = if c19_rand_int(rng, 2) == 0 { 1 } else { 3 }
        let _ : Unit = @driver.with_transaction(driver, async fn(tx) {
          for k = 0; k < batch_len && step + k < steps_per_seed; k = k + 1 {
            c19_run_ref_step_in_tx(
              ctrl.storage,
              sched,
              tx,
              world,
              rng,
              rids,
              tenants,
              seed,
              step + k,
            )
          }
        })
        step = step + batch_len
      }
    }
  }
}

///|
async test "[Q04-C2-Q1] D-C17-01 ADV-C17-P1/P2/P3, same-tx initialize_all->propagate & Attack-Z regressions on SQLite" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  verify_d_c17_01_adversarial_regressions(db)
  db.close()
}

///|
async test "[Q04-C2-Q1] D-C17-01 ADV-C17-P1/P2/P3, same-tx initialize_all->propagate & Attack-Z regressions on PostgreSQL" {
  @driver.with_isolated_pg_db("q04_c2_q1_d_c17_01_adv", async fn(pg) {
    verify_d_c17_01_adversarial_regressions(pg)
  })
}

///|
async test "[Q04-C2-Q1] D-C17-01 deterministic view-lifecycle reference-model sweeper (multi-scope + SAVEPOINT + multi-propagate + initialize_all) on SQLite" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  verify_d_c17_01_view_lifecycle_reference_sweeper(db, 50, 40)
  db.close()
}

///|
async test "[Q04-C2-Q1] D-C17-01 deterministic view-lifecycle reference-model sweeper (multi-scope + SAVEPOINT + multi-propagate + initialize_all) on PostgreSQL" {
  @driver.with_isolated_pg_db("q04_c2_q1_d_c17_01_sweep", async fn(pg) {
    verify_d_c17_01_view_lifecycle_reference_sweeper(pg, 12, 30)
  })
}
