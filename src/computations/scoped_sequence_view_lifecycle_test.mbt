///|
/// Regression & combinational matrix suite for `D-C15-01` / `D-C14-03` & `N-06`:
/// Covers ALL 5 view host types (`FilteredEntity`, 2-level `FilteredEntity`,
/// `FilteredRelation`, `MergedEntity` concrete input [direct & synthetic base],
/// and `FilteredEntity` over `MergedEntity`) across BOTH initialization paths
/// (`Controller::setup()` / `Scheduler::initialize_all` pre-populated records AND
/// runtime creation) and full same-tx / cross-tx / multi-propagate / savepoint
/// delete-recreate-reentry lifecycles, asserting zero cross-tx pending state in
/// `_RealDictionary_` and zero false `CyclicComputationDependency` cycles.

///|
async fn assert_tx_fails(
  driver : &@driver.DatabaseDriver,
  storage : @storage.ERStorage,
  sched : @runtime.Scheduler,
  work : async (&@driver.TransactionConn, Array[@storage.RecordMutationEvent]) -> Unit raise Error,
  label~ : String = "unnamed",
) -> Unit {
  let ok = try {
    let _ : Unit = @driver.with_transaction(driver, async fn(tx) {
      let evs : Array[@storage.RecordMutationEvent] = []
      work(tx, evs)
      sched.propagate(storage, tx, 100L, evs, [])
    })
    true
  } catch {
    _ => false
  }
  if ok {
    fail("expected transaction failure but succeeded at: " + label)
  }
}

///|
async fn assert_tx_succeeds(
  driver : &@driver.DatabaseDriver,
  storage : @storage.ERStorage,
  sched : @runtime.Scheduler,
  work : async (&@driver.TransactionConn, Array[@storage.RecordMutationEvent]) -> Unit raise Error,
) -> Unit {
  let ok = try {
    let _ : Unit = @driver.with_transaction(driver, async fn(tx) {
      let evs : Array[@storage.RecordMutationEvent] = []
      work(tx, evs)
      sched.propagate(storage, tx, 100L, evs, [])
    })
    true
  } catch {
    _ => false
  }
  assert_true(ok)
}

///|
fn m17_seq_marker_key(
  entity : String,
  property : String,
  rid : String,
) -> String {
  "__axiom_seq_alloc__:" + entity + "." + property + ":" + rid
}

///|
async fn verify_d_c15_01_filtered_and_two_level_filtered_matrix(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let base_item = @core.Entity::new("M17FItem", properties=[
    @core.Property::string("tenant", nullable=false),
    @core.Property::boolean("active", nullable=false),
    @core.Property::boolean("vip", nullable=false),
    @core.Property::int("vseq", nullable=true),
    @core.Property::float("fseq", nullable=true),
    @core.Property::int("mseq", nullable=true),
    @core.Property::int("vip_seq", nullable=true),
    // Sibling derived mirror on base entity reading global sum over 1-level & 2-level views
    @core.Property::float(
      "base_mirror",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::Custom({
          name: "m17_f_base_mirror",
          data_deps: [
            @core.DataDepSpec::new(
              "vsum",
              @core.DataDepKind::DictionaryDep(dictionary_name="m17_vseq_sum"),
            ),
            @core.DataDepSpec::new(
              "vipsum",
              @core.DataDepKind::DictionaryDep(dictionary_name="m17_vipseq_sum"),
            ),
          ],
          event_deps: [],
          attribute_query: [],
          use_last_value: false,
          async_config: None,
          config: None,
        }),
      ),
    ),
  ])

  let active_item = @core.Entity::filtered(
    "M17ActiveItem",
    base_entity="M17FItem",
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
            name: "m17_active_vseq",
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
      @core.Property::float(
        "fseq",
        nullable=true,
        computation=Some(
          @core.ComputationSpec::ScopedSequence({
            name: "m17_active_fseq",
            scope: [
              @core.ScopedSequenceScopeItem::ScalarScope(
                name="tenant",
                path="tenant",
                scalar_type=@core.ScalarType::String,
              ),
            ],
            initial_value: 10L,
            step: 2L,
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
            name: "m17_active_mseq",
            scope: [
              @core.ScopedSequenceScopeItem::ScalarScope(
                name="tenant",
                path="tenant",
                scalar_type=@core.ScalarType::String,
              ),
            ],
            initial_value: 100L,
            step: 5L,
            allow_manual_value: true,
            match_exp: None,
            initialize_from: None,
          }),
        ),
      ),
    ],
  )

  // 2-level FilteredEntity: M17VipActiveItem -> M17ActiveItem -> M17FItem
  let vip_active_item = @core.Entity::filtered(
    "M17VipActiveItem",
    base_entity="M17ActiveItem",
    match_exp=@core.BoolExp::atom("vip", @core.MatchOp::Eq(Json::boolean(true))),
    properties=[
      @core.Property::int(
        "vip_seq",
        nullable=true,
        computation=Some(
          @core.ComputationSpec::ScopedSequence({
            name: "m17_vip_seq",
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
    ],
  )

  let g_vsum = @core.RealDictionary::new(
    "m17_vseq_sum",
    @core.ScalarType::Float,
    computation=Some(
      @core.ComputationSpec::Summation({
        record_name: "M17ActiveItem",
        property_name: None,
        value_field: "vseq",
        match_exp: None,
        attribute_query: [],
        callback_name: None,
      }),
    ),
  )
  let g_vipsum = @core.RealDictionary::new(
    "m17_vipseq_sum",
    @core.ScalarType::Float,
    computation=Some(
      @core.ComputationSpec::Summation({
        record_name: "M17VipActiveItem",
        property_name: None,
        value_field: "vip_seq",
        match_exp: None,
        attribute_query: [],
        callback_name: None,
      }),
    ),
  )

  let schema = @core.Schema::new(
    entities=[base_item, active_item, vip_active_item],
    dictionaries=[g_vsum, g_vipsum],
  )
  let callbacks = @computations.ComputationCallbacks::new()
  callbacks.register_custom_handlers(
    "m17_f_base_mirror",
    @computations.CustomComputationHandlers::new(
      compute_full=Some(fn(_ctx, _hid, deps) {
        let a = match deps.get("vsum") {
          Some(
            @computations.ResolvedDataDep::Value(
              Some(@driver.SqlValue::Float(f)),
            ),
          ) => f
          _ => 0.0
        }
        let b = match deps.get("vipsum") {
          Some(
            @computations.ResolvedDataDep::Value(
              Some(@driver.SqlValue::Float(f)),
            ),
          ) => f
          _ => 0.0
        }
        @runtime.ComputationOutput::Value(@driver.SqlValue::Float(a + b))
      }),
    ),
  )

  let ctrl = @runtime.Controller::new(schema, driver)
  let _ = @computations.register_builtin_computations_on_controller(
    ctrl,
    callbacks=Some(callbacks),
  )
  let reg = @computations.builtin_computation_registry(
    schema,
    callbacks=Some(callbacks),
  )
  // Build shared Scheduler instance (also verifies zero false cycles with mirrors!)
  let sched = @runtime.Scheduler::new_with_schema(
    reg.resolve_schema_handles(schema, strict=true),
    schema,
  )

  // Pre-populate DB rows BEFORE Controller::setup() so Scheduler::initialize_all allocates them!
  ctrl.storage.setup(driver)
  let prepop : Array[(String, String, Bool, Bool)] = [
    ("sa_1", "tA", true, true),
    ("sa_2", "tA", true, true),
    ("sa_3", "tA", true, false),
    ("sa_4", "tA", true, false),
    ("sb_1", "tB", true, false),
    ("sb_2", "tB", true, false),
    ("sb_3", "tB", true, false),
    ("sout_1", "tA", false, false),
  ]
  for row in prepop {
    let (id, tenant, active, vip) = row
    let _ = ctrl.storage.create(
      driver,
      "M17FItem",
      Map([
        ("id", @driver.SqlValue::Text(id)),
        ("tenant", @driver.SqlValue::Text(tenant)),
        ("active", @driver.SqlValue::Bool(active)),
        ("vip", @driver.SqlValue::Bool(vip)),
      ]),
      [],
    )
  }

  // Run Controller::setup() -> Scheduler::initialize_all runs compute_full ONLY (never apply_event!)
  ctrl.setup()

  let r_sa1 = ctrl
    .find_one(
      "M17FItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("sa_1")),
    )
    .unwrap()
  let r_sa2 = ctrl
    .find_one(
      "M17FItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("sa_2")),
    )
    .unwrap()
  let r_sa3 = ctrl
    .find_one(
      "M17FItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("sa_3")),
    )
    .unwrap()
  let r_sa4 = ctrl
    .find_one(
      "M17FItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("sa_4")),
    )
    .unwrap()
  assert_eq(r_sa1.get("vseq"), Some(@driver.SqlValue::Int(1L)))
  assert_eq(r_sa1.get("fseq"), Some(@driver.SqlValue::Float(10.0)))
  assert_eq(r_sa1.get("mseq"), Some(@driver.SqlValue::Int(100L)))
  assert_eq(r_sa1.get("vip_seq"), Some(@driver.SqlValue::Int(1L)))
  assert_eq(r_sa2.get("vseq"), Some(@driver.SqlValue::Int(2L)))
  assert_eq(r_sa2.get("vip_seq"), Some(@driver.SqlValue::Int(2L)))
  assert_eq(r_sa3.get("vseq"), Some(@driver.SqlValue::Int(3L)))
  assert_eq(r_sa3.get("vip_seq"), Some(@driver.SqlValue::Null))
  assert_eq(r_sa4.get("vseq"), Some(@driver.SqlValue::Int(4L)))

  // === 1. ADV-C15-P1a (1-level & 2-level FilteredEntity): setup() -> same-tx Delete + manual recreate (exact old Int & Float values) MUST FAIL! ===
  assert_tx_fails(driver, ctrl.storage, sched, async fn(tx, evs) {
    let _ = ctrl.storage.delete_in_tx(
      tx,
      "M17FItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("sa_1")),
      evs,
    )
    let _ = ctrl.storage.create_in_tx(
      tx,
      "M17FItem",
      Map([
        ("id", @driver.SqlValue::Text("sa_1")),
        ("tenant", @driver.SqlValue::Text("tA")),
        ("active", @driver.SqlValue::Bool(true)),
        ("vip", @driver.SqlValue::Bool(false)),
        ("vseq", @driver.SqlValue::Int(1L)),
      ]),
      evs,
    )
  })
  // Exact old Float fseq=10.0 on same-tx delete + manual recreate MUST ALSO FAIL!
  assert_tx_fails(driver, ctrl.storage, sched, async fn(tx, evs) {
    let _ = ctrl.storage.delete_in_tx(
      tx,
      "M17FItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("sa_1")),
      evs,
    )
    let _ = ctrl.storage.create_in_tx(
      tx,
      "M17FItem",
      Map([
        ("id", @driver.SqlValue::Text("sa_1")),
        ("tenant", @driver.SqlValue::Text("tA")),
        ("active", @driver.SqlValue::Bool(true)),
        ("vip", @driver.SqlValue::Bool(false)),
        ("fseq", @driver.SqlValue::Float(10.0)),
      ]),
      evs,
    )
  })
  // 2-level FilteredEntity: setup() -> same-tx Delete + manual recreate with exact old vip_seq=1 MUST FAIL!
  assert_tx_fails(driver, ctrl.storage, sched, async fn(tx, evs) {
    let _ = ctrl.storage.delete_in_tx(
      tx,
      "M17FItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("sa_1")),
      evs,
    )
    let _ = ctrl.storage.create_in_tx(
      tx,
      "M17FItem",
      Map([
        ("id", @driver.SqlValue::Text("sa_1")),
        ("tenant", @driver.SqlValue::Text("tA")),
        ("active", @driver.SqlValue::Bool(true)),
        ("vip", @driver.SqlValue::Bool(true)),
        ("vip_seq", @driver.SqlValue::Int(1L)),
      ]),
      evs,
    )
  })
  // Verify rollback kept sa_1 intact with vseq=1, vip_seq=1 and live markers!
  let sa1_after_rollback = ctrl
    .find_one(
      "M17FItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("sa_1")),
    )
    .unwrap()
  assert_eq(sa1_after_rollback.get("vseq"), Some(@driver.SqlValue::Int(1L)))
  assert_eq(sa1_after_rollback.get("vip_seq"), Some(@driver.SqlValue::Int(1L)))
  // Verify ZERO cross-tx pending state ("p:..."/"c:...") in _RealDictionary_ for setup()-initialized records!
  assert_eq(
    ctrl.get_global_value(m17_seq_marker_key("M17ActiveItem", "vseq", "sa_1")),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    ctrl.get_global_value(m17_seq_marker_key("M17ActiveItem", "fseq", "sa_1")),
    Some(@driver.SqlValue::Int(10L)),
  )
  assert_eq(
    ctrl.get_global_value(
      m17_seq_marker_key("M17VipActiveItem", "vip_seq", "sa_1"),
    ),
    Some(@driver.SqlValue::Int(1L)),
  )

  // === 2. ADV-C15-P1b (1-level & 2-level): setup() -> Tx2 Delete + outside-view recreate -> Tx3 manual enter MUST FAIL! ===
  assert_tx_succeeds(driver, ctrl.storage, sched, async fn(tx, evs) {
    let _ = ctrl.storage.delete_in_tx(
      tx,
      "M17FItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("sa_2")),
      evs,
    )
    let _ = ctrl.storage.create_in_tx(
      tx,
      "M17FItem",
      Map([
        ("id", @driver.SqlValue::Text("sa_2")),
        ("tenant", @driver.SqlValue::Text("tA")),
        ("active", @driver.SqlValue::Bool(false)),
        ("vip", @driver.SqlValue::Bool(false)),
      ]),
      evs,
    )
  })
  // Both 1-level & 2-level markers MUST be cleared (Null) after Tx2!
  assert_eq(
    ctrl.get_global_value(m17_seq_marker_key("M17ActiveItem", "vseq", "sa_2")),
    Some(@driver.SqlValue::Null),
  )
  assert_eq(
    ctrl.get_global_value(
      m17_seq_marker_key("M17VipActiveItem", "vip_seq", "sa_2"),
    ),
    Some(@driver.SqlValue::Null),
  )
  // Independent Tx3: enter 1-level view with old vseq=2 -> MUST FAIL!
  assert_tx_fails(driver, ctrl.storage, sched, async fn(tx, evs) {
    let _ = ctrl.storage.update_in_tx(
      tx,
      "M17FItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("sa_2")),
      Map([
        ("active", @driver.SqlValue::Bool(true)),
        ("vseq", @driver.SqlValue::Int(2L)),
      ]),
      evs,
    )
  })
  // Independent Tx3b: enter 2-level view with old vip_seq=2 -> MUST FAIL!
  assert_tx_fails(driver, ctrl.storage, sched, async fn(tx, evs) {
    let _ = ctrl.storage.update_in_tx(
      tx,
      "M17FItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("sa_2")),
      Map([
        ("active", @driver.SqlValue::Bool(true)),
        ("vip", @driver.SqlValue::Bool(true)),
        ("vip_seq", @driver.SqlValue::Int(2L)),
      ]),
      evs,
    )
  })

  // === 3. 2-level FilteredEntity leave L2 (stay in L1) -> unmodified re-entry preserves vip_seq, tamper rejects ===
  let _ = ctrl.update_fact(
    "M17FItem",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("sa_1")),
    Map([("vip", @driver.SqlValue::Bool(false))]),
  )
  let _ = ctrl.update_fact(
    "M17FItem",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("sa_1")),
    Map([("vip", @driver.SqlValue::Bool(true))]),
  )
  assert_eq(
    ctrl
    .find_one(
      "M17FItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("sa_1")),
    )
    .unwrap()
    .get("vip_seq"),
    Some(@driver.SqlValue::Int(1L)),
  )
  let _ = ctrl.update_fact(
    "M17FItem",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("sa_1")),
    Map([("vip", @driver.SqlValue::Bool(false))]),
  )
  assert_tx_fails(driver, ctrl.storage, sched, async fn(tx, evs) {
    let _ = ctrl.storage.update_in_tx(
      tx,
      "M17FItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("sa_1")),
      Map([
        ("vip", @driver.SqlValue::Bool(true)),
        ("vip_seq", @driver.SqlValue::Int(999L)),
      ]),
      evs,
    )
  })
  // Allow manual control (mseq): after setup(), leave L1 + manual mseq=500 succeeds without burning counter, non-numeric fails!
  let _ = ctrl.update_fact(
    "M17FItem",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("sa_1")),
    Map([("active", @driver.SqlValue::Bool(false))]),
  )
  assert_tx_fails(driver, ctrl.storage, sched, async fn(tx, evs) {
    let _ = ctrl.storage.update_in_tx(
      tx,
      "M17FItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("sa_1")),
      Map([
        ("active", @driver.SqlValue::Bool(true)),
        ("mseq", @driver.SqlValue::Text("bad_manual")),
      ]),
      evs,
    )
  })
  assert_tx_succeeds(driver, ctrl.storage, sched, async fn(tx, evs) {
    let _ = ctrl.storage.update_in_tx(
      tx,
      "M17FItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("sa_1")),
      Map([
        ("active", @driver.SqlValue::Bool(true)),
        ("mseq", @driver.SqlValue::Int(500L)),
      ]),
      evs,
    )
  })
  assert_eq(
    ctrl
    .find_one(
      "M17FItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("sa_1")),
    )
    .unwrap()
    .get("mseq"),
    Some(@driver.SqlValue::Int(500L)),
  )

  // === 4. setup() -> same-tx Delete + empty recreate in view (1-level & 2-level) -> fresh alloc & immediately protected ===
  assert_tx_succeeds(driver, ctrl.storage, sched, async fn(tx, evs) {
    let _ = ctrl.storage.delete_in_tx(
      tx,
      "M17FItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("sa_3")),
      evs,
    )
    let _ = ctrl.storage.create_in_tx(
      tx,
      "M17FItem",
      Map([
        ("id", @driver.SqlValue::Text("sa_3")),
        ("tenant", @driver.SqlValue::Text("tA")),
        ("active", @driver.SqlValue::Bool(true)),
        ("vip", @driver.SqlValue::Bool(true)),
      ]),
      evs,
    )
  })
  let sa3_new = ctrl
    .find_one(
      "M17FItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("sa_3")),
    )
    .unwrap()
  assert_eq(sa3_new.get("vseq"), Some(@driver.SqlValue::Int(5L)))
  assert_eq(sa3_new.get("fseq"), Some(@driver.SqlValue::Float(18.0)))
  // mseq counter was NOT burned by manual 500 above -> sa_1..sa_4 used 100,105,110,115 -> next is 120!
  assert_eq(sa3_new.get("mseq"), Some(@driver.SqlValue::Int(120L)))
  assert_eq(sa3_new.get("vip_seq"), Some(@driver.SqlValue::Int(3L)))
  // Immediately protected: leave + unmodified re-entry preserves 5 & 3
  let _ = ctrl.update_fact(
    "M17FItem",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("sa_3")),
    Map([
      ("active", @driver.SqlValue::Bool(false)),
      ("vip", @driver.SqlValue::Bool(false)),
    ]),
  )
  let _ = ctrl.update_fact(
    "M17FItem",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("sa_3")),
    Map([
      ("active", @driver.SqlValue::Bool(true)),
      ("vip", @driver.SqlValue::Bool(true)),
    ]),
  )
  let sa3_re = ctrl
    .find_one(
      "M17FItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("sa_3")),
    )
    .unwrap()
  assert_eq(sa3_re.get("vseq"), Some(@driver.SqlValue::Int(5L)))
  assert_eq(sa3_re.get("vip_seq"), Some(@driver.SqlValue::Int(3L)))
  // Tamper outside view rejected
  let _ = ctrl.update_fact(
    "M17FItem",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("sa_3")),
    Map([("active", @driver.SqlValue::Bool(false))]),
  )
  assert_tx_fails(driver, ctrl.storage, sched, async fn(tx, evs) {
    let _ = ctrl.storage.update_in_tx(
      tx,
      "M17FItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("sa_3")),
      Map([
        ("active", @driver.SqlValue::Bool(true)),
        ("vseq", @driver.SqlValue::Int(888L)),
      ]),
      evs,
    )
  })
  // Re-delete + same-tx manual recreate with 5 rejected
  assert_tx_fails(driver, ctrl.storage, sched, async fn(tx, evs) {
    let _ = ctrl.storage.delete_in_tx(
      tx,
      "M17FItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("sa_3")),
      evs,
    )
    let _ = ctrl.storage.create_in_tx(
      tx,
      "M17FItem",
      Map([
        ("id", @driver.SqlValue::Text("sa_3")),
        ("tenant", @driver.SqlValue::Text("tA")),
        ("active", @driver.SqlValue::Bool(true)),
        ("vip", @driver.SqlValue::Bool(false)),
        ("vseq", @driver.SqlValue::Int(5L)),
      ]),
      evs,
    )
  })

  // === 5. Scope-switch same-tx Delete + empty recreate producing EXACT same integer as old deleted row (tA:4 -> tB:4) ===
  // sb_1..sb_3 already used tB:1..3, so next tB allocation is 4 — exact same integer as sa_4's old tA:4!
  assert_tx_succeeds(driver, ctrl.storage, sched, async fn(tx, evs) {
    let _ = ctrl.storage.delete_in_tx(
      tx,
      "M17FItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("sa_4")),
      evs,
    )
    let _ = ctrl.storage.create_in_tx(
      tx,
      "M17FItem",
      Map([
        ("id", @driver.SqlValue::Text("sa_4")),
        ("tenant", @driver.SqlValue::Text("tB")),
        ("active", @driver.SqlValue::Bool(true)),
        ("vip", @driver.SqlValue::Bool(false)),
      ]),
      evs,
    )
  })
  assert_eq(
    ctrl
    .find_one(
      "M17FItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("sa_4")),
    )
    .unwrap()
    .get("vseq"),
    Some(@driver.SqlValue::Int(4L)),
  )
  // Must retain valid marker=4 after scope-switch recreate: leave + unmodified re-enter succeeds, tamper fails!
  let _ = ctrl.update_fact(
    "M17FItem",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("sa_4")),
    Map([("active", @driver.SqlValue::Bool(false))]),
  )
  let _ = ctrl.update_fact(
    "M17FItem",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("sa_4")),
    Map([("active", @driver.SqlValue::Bool(true))]),
  )
  assert_eq(
    ctrl
    .find_one(
      "M17FItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("sa_4")),
    )
    .unwrap()
    .get("vseq"),
    Some(@driver.SqlValue::Int(4L)),
  )

  // === 6. Adversarial same-tx sequences ===
  // 6a. Same-tx Delete + empty recreate + Delete (7D): zero dangling marker -> later manual create fails!
  assert_tx_succeeds(driver, ctrl.storage, sched, async fn(tx, evs) {
    let _ = ctrl.storage.delete_in_tx(
      tx,
      "M17FItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("sa_4")),
      evs,
    )
    let _ = ctrl.storage.create_in_tx(
      tx,
      "M17FItem",
      Map([
        ("id", @driver.SqlValue::Text("sa_4")),
        ("tenant", @driver.SqlValue::Text("tB")),
        ("active", @driver.SqlValue::Bool(true)),
        ("vip", @driver.SqlValue::Bool(false)),
      ]),
      evs,
    )
    let _ = ctrl.storage.delete_in_tx(
      tx,
      "M17FItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("sa_4")),
      evs,
    )
  })
  assert_eq(
    ctrl.get_global_value(m17_seq_marker_key("M17ActiveItem", "vseq", "sa_4")),
    Some(@driver.SqlValue::Null),
  )
  assert_tx_fails(driver, ctrl.storage, sched, async fn(tx, evs) {
    let _ = ctrl.storage.create_in_tx(
      tx,
      "M17FItem",
      Map([
        ("id", @driver.SqlValue::Text("sa_4")),
        ("tenant", @driver.SqlValue::Text("tB")),
        ("active", @driver.SqlValue::Bool(true)),
        ("vip", @driver.SqlValue::Bool(false)),
        ("vseq", @driver.SqlValue::Int(4L)),
      ]),
      evs,
    )
  })

  // 6b. Same-tx Create(empty in view) + Update(leave view) (7E): zero marker, counter NOT burned!
  assert_tx_succeeds(driver, ctrl.storage, sched, async fn(tx, evs) {
    let _ = ctrl.storage.create_in_tx(
      tx,
      "M17FItem",
      Map([
        ("id", @driver.SqlValue::Text("ep_1")),
        ("tenant", @driver.SqlValue::Text("tC")),
        ("active", @driver.SqlValue::Bool(true)),
        ("vip", @driver.SqlValue::Bool(false)),
      ]),
      evs,
    )
    let _ = ctrl.storage.update_in_tx(
      tx,
      "M17FItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("ep_1")),
      Map([("active", @driver.SqlValue::Bool(false))]),
      evs,
    )
  })
  assert_eq(
    ctrl
    .find_one(
      "M17FItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("ep_1")),
    )
    .unwrap()
    .get("vseq"),
    Some(@driver.SqlValue::Null),
  )
  // Later manual enter MUST FAIL
  assert_tx_fails(driver, ctrl.storage, sched, async fn(tx, evs) {
    let _ = ctrl.storage.update_in_tx(
      tx,
      "M17FItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("ep_1")),
      Map([
        ("active", @driver.SqlValue::Bool(true)),
        ("vseq", @driver.SqlValue::Int(1L)),
      ]),
      evs,
    )
  })
  // Empty enter allocates tC:1 (proving counter was NOT burned!)
  let _ = ctrl.update_fact(
    "M17FItem",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("ep_1")),
    Map([("active", @driver.SqlValue::Bool(true))]),
  )
  assert_eq(
    ctrl
    .find_one(
      "M17FItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("ep_1")),
    )
    .unwrap()
    .get("vseq"),
    Some(@driver.SqlValue::Int(1L)),
  )

  // 6c. Same-tx Delete + empty recreate + leave + tamper with exact old value & re-enter (7F-EVIL) -> MUST FAIL!
  assert_tx_fails(driver, ctrl.storage, sched, async fn(tx, evs) {
    let _ = ctrl.storage.delete_in_tx(
      tx,
      "M17FItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("ep_1")),
      evs,
    )
    let _ = ctrl.storage.create_in_tx(
      tx,
      "M17FItem",
      Map([
        ("id", @driver.SqlValue::Text("ep_1")),
        ("tenant", @driver.SqlValue::Text("tC")),
        ("active", @driver.SqlValue::Bool(true)),
        ("vip", @driver.SqlValue::Bool(false)),
      ]),
      evs,
    )
    let _ = ctrl.storage.update_in_tx(
      tx,
      "M17FItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("ep_1")),
      Map([("active", @driver.SqlValue::Bool(false))]),
      evs,
    )
    let _ = ctrl.storage.update_in_tx(
      tx,
      "M17FItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("ep_1")),
      Map([
        ("active", @driver.SqlValue::Bool(true)),
        ("vseq", @driver.SqlValue::Int(1L)),
      ]),
      evs,
    )
  })

  // 6d. Same-tx brand-new Create(empty) + leave + tamper & re-enter (7G) -> MUST FAIL!
  assert_tx_fails(driver, ctrl.storage, sched, async fn(tx, evs) {
    let _ = ctrl.storage.create_in_tx(
      tx,
      "M17FItem",
      Map([
        ("id", @driver.SqlValue::Text("ep_2")),
        ("tenant", @driver.SqlValue::Text("tC")),
        ("active", @driver.SqlValue::Bool(true)),
        ("vip", @driver.SqlValue::Bool(false)),
      ]),
      evs,
    )
    let _ = ctrl.storage.update_in_tx(
      tx,
      "M17FItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("ep_2")),
      Map([("active", @driver.SqlValue::Bool(false))]),
      evs,
    )
    let _ = ctrl.storage.update_in_tx(
      tx,
      "M17FItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("ep_2")),
      Map([
        ("active", @driver.SqlValue::Bool(true)),
        ("vseq", @driver.SqlValue::Int(77L)),
      ]),
      evs,
    )
  })

  // 6e. Same-tx Create(empty) + Delete + Create(empty) (7K) -> allocates cleanly & protected!
  assert_tx_succeeds(driver, ctrl.storage, sched, async fn(tx, evs) {
    let _ = ctrl.storage.create_in_tx(
      tx,
      "M17FItem",
      Map([
        ("id", @driver.SqlValue::Text("ep_3")),
        ("tenant", @driver.SqlValue::Text("tC")),
        ("active", @driver.SqlValue::Bool(true)),
        ("vip", @driver.SqlValue::Bool(false)),
      ]),
      evs,
    )
    let _ = ctrl.storage.delete_in_tx(
      tx,
      "M17FItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("ep_3")),
      evs,
    )
    let _ = ctrl.storage.create_in_tx(
      tx,
      "M17FItem",
      Map([
        ("id", @driver.SqlValue::Text("ep_3")),
        ("tenant", @driver.SqlValue::Text("tC")),
        ("active", @driver.SqlValue::Bool(true)),
        ("vip", @driver.SqlValue::Bool(false)),
      ]),
      evs,
    )
  })
  assert_eq(
    ctrl
    .find_one(
      "M17FItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("ep_3")),
    )
    .unwrap()
    .get("vseq"),
    Some(@driver.SqlValue::Int(2L)),
  )
  let _ = ctrl.update_fact(
    "M17FItem",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("ep_3")),
    Map([("active", @driver.SqlValue::Bool(false))]),
  )
  let _ = ctrl.update_fact(
    "M17FItem",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("ep_3")),
    Map([("active", @driver.SqlValue::Bool(true))]),
  )
  assert_eq(
    ctrl
    .find_one(
      "M17FItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("ep_3")),
    )
    .unwrap()
    .get("vseq"),
    Some(@driver.SqlValue::Int(2L)),
  )

  // 6f. Same-tx legitimate re-entry + Delete + empty recreate (7R) -> succeeds & protected with new number 3!
  let _ = ctrl.update_fact(
    "M17FItem",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("ep_3")),
    Map([("active", @driver.SqlValue::Bool(false))]),
  )
  assert_tx_succeeds(driver, ctrl.storage, sched, async fn(tx, evs) {
    let _ = ctrl.storage.update_in_tx(
      tx,
      "M17FItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("ep_3")),
      Map([("active", @driver.SqlValue::Bool(true))]),
      evs,
    )
    let _ = ctrl.storage.delete_in_tx(
      tx,
      "M17FItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("ep_3")),
      evs,
    )
    let _ = ctrl.storage.create_in_tx(
      tx,
      "M17FItem",
      Map([
        ("id", @driver.SqlValue::Text("ep_3")),
        ("tenant", @driver.SqlValue::Text("tC")),
        ("active", @driver.SqlValue::Bool(true)),
        ("vip", @driver.SqlValue::Bool(false)),
      ]),
      evs,
    )
  })
  assert_eq(
    ctrl
    .find_one(
      "M17FItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("ep_3")),
    )
    .unwrap()
    .get("vseq"),
    Some(@driver.SqlValue::Int(3L)),
  )

  // 6g. Same-tx illegal manual Create (equal to next alloc 4!) + Delete + empty recreate (7Q) -> MUST FAIL!
  assert_tx_fails(driver, ctrl.storage, sched, async fn(tx, evs) {
    let _ = ctrl.storage.create_in_tx(
      tx,
      "M17FItem",
      Map([
        ("id", @driver.SqlValue::Text("ep_4")),
        ("tenant", @driver.SqlValue::Text("tC")),
        ("active", @driver.SqlValue::Bool(true)),
        ("vip", @driver.SqlValue::Bool(false)),
        ("vseq", @driver.SqlValue::Int(4L)),
      ]),
      evs,
    )
    let _ = ctrl.storage.delete_in_tx(
      tx,
      "M17FItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("ep_4")),
      evs,
    )
    let _ = ctrl.storage.create_in_tx(
      tx,
      "M17FItem",
      Map([
        ("id", @driver.SqlValue::Text("ep_4")),
        ("tenant", @driver.SqlValue::Text("tC")),
        ("active", @driver.SqlValue::Bool(true)),
        ("vip", @driver.SqlValue::Bool(false)),
      ]),
      evs,
    )
  })

  // === 7. Same-tx_id multi-propagate (BusinessTransactionScope pattern) & SAVEPOINT rollback ===
  // 7a. Two propagate() calls on the SAME tx_id: propagate #1 creates bt_1 (tD:1),
  //     propagate #2 deletes bt_1 + creates empty + leaves + tampers manual=1 & re-enters -> MUST FAIL!
  let bt1_step2_ok = @driver.with_transaction(driver, async fn(tx) {
    let evs1 : Array[@storage.RecordMutationEvent] = []
    let _ = ctrl.storage.create_in_tx(
      tx,
      "M17FItem",
      Map([
        ("id", @driver.SqlValue::Text("bt_1")),
        ("tenant", @driver.SqlValue::Text("tD")),
        ("active", @driver.SqlValue::Bool(true)),
        ("vip", @driver.SqlValue::Bool(false)),
      ]),
      evs1,
    )
    sched.propagate(ctrl.storage, tx, 100L, evs1, [])
    // Now run step 2 under a savepoint on the EXACT SAME tx_id!
    tx.savepoint("sp_bt1")
    let step2_res = try {
      let evs2 : Array[@storage.RecordMutationEvent] = []
      let _ = ctrl.storage.delete_in_tx(
        tx,
        "M17FItem",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("bt_1")),
        evs2,
      )
      let _ = ctrl.storage.create_in_tx(
        tx,
        "M17FItem",
        Map([
          ("id", @driver.SqlValue::Text("bt_1")),
          ("tenant", @driver.SqlValue::Text("tD")),
          ("active", @driver.SqlValue::Bool(true)),
          ("vip", @driver.SqlValue::Bool(false)),
        ]),
        evs2,
      )
      let _ = ctrl.storage.update_in_tx(
        tx,
        "M17FItem",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("bt_1")),
        Map([("active", @driver.SqlValue::Bool(false))]),
        evs2,
      )
      let _ = ctrl.storage.update_in_tx(
        tx,
        "M17FItem",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("bt_1")),
        Map([
          ("active", @driver.SqlValue::Bool(true)),
          ("vseq", @driver.SqlValue::Int(1L)),
        ]),
        evs2,
      )
      sched.propagate(ctrl.storage, tx, 100L, evs2, [])
      tx.release_savepoint("sp_bt1")
      true
    } catch {
      _ => {
        tx.rollback_to_savepoint("sp_bt1")
        tx.release_savepoint("sp_bt1")
        false
      }
    }
    step2_res
  })
  assert_false(bt1_step2_ok)

  // 7b. SAVEPOINT rollback on the SAME tx_id: sp1 creates bt_sp (tD:2) then rolls back to sp1;
  //     sp2 tries delete+recreate-empty+leave+manual=2 on SAME tx_id -> MUST FAIL!
  let bt2_step2_ok = @driver.with_transaction(driver, async fn(tx) {
    tx.savepoint("sp_bt2_a")
    let evs1 : Array[@storage.RecordMutationEvent] = []
    let _ = ctrl.storage.create_in_tx(
      tx,
      "M17FItem",
      Map([
        ("id", @driver.SqlValue::Text("bt_sp")),
        ("tenant", @driver.SqlValue::Text("tD")),
        ("active", @driver.SqlValue::Bool(true)),
        ("vip", @driver.SqlValue::Bool(false)),
      ]),
      evs1,
    )
    sched.propagate(ctrl.storage, tx, 100L, evs1, [])
    // Roll back sp1 completely while keeping tx_id alive!
    tx.rollback_to_savepoint("sp_bt2_a")
    tx.release_savepoint("sp_bt2_a")

    tx.savepoint("sp_bt2_b")
    let res = try {
      let evs2 : Array[@storage.RecordMutationEvent] = []
      let _ = ctrl.storage.create_in_tx(
        tx,
        "M17FItem",
        Map([
          ("id", @driver.SqlValue::Text("bt_sp")),
          ("tenant", @driver.SqlValue::Text("tD")),
          ("active", @driver.SqlValue::Bool(false)),
          ("vip", @driver.SqlValue::Bool(false)),
        ]),
        evs2,
      )
      let _ = ctrl.storage.delete_in_tx(
        tx,
        "M17FItem",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("bt_sp")),
        evs2,
      )
      let _ = ctrl.storage.create_in_tx(
        tx,
        "M17FItem",
        Map([
          ("id", @driver.SqlValue::Text("bt_sp")),
          ("tenant", @driver.SqlValue::Text("tD")),
          ("active", @driver.SqlValue::Bool(true)),
          ("vip", @driver.SqlValue::Bool(false)),
        ]),
        evs2,
      )
      let _ = ctrl.storage.update_in_tx(
        tx,
        "M17FItem",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("bt_sp")),
        Map([("active", @driver.SqlValue::Bool(false))]),
        evs2,
      )
      let _ = ctrl.storage.update_in_tx(
        tx,
        "M17FItem",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("bt_sp")),
        Map([
          ("active", @driver.SqlValue::Bool(true)),
          ("vseq", @driver.SqlValue::Int(2L)),
        ]),
        evs2,
      )
      sched.propagate(ctrl.storage, tx, 100L, evs2, [])
      tx.release_savepoint("sp_bt2_b")
      true
    } catch {
      _ => {
        tx.rollback_to_savepoint("sp_bt2_b")
        tx.release_savepoint("sp_bt2_b")
        false
      }
    }
    res
  })
  assert_false(bt2_step2_ok)

  // 7c. SAVEPOINT rollback after interrupted Phase A on `sched`'s OWN handle (rollback to before first create):
  //     Inside sp_bt3: propagate #1 creates bt_sp_c (vseq=1, marker=1); propagate #2 creates failing bt_sp_a
  //     (vseq=999 then Null) AND re-enters bt_sp_c (vseq=Null) so Phase A runs for BOTH on `sched`'s OWN handle
  //     (leaving bt_sp_c with prev_marker=Some(1), saw_empty_create=false) before bt_sp_a's Phase B aborts!
  //     Rolling back sp_bt3 removes bt_sp_c and DB marker -> outer tx illegal manual Create(bt_sp_c, vseq=1) MUST FAIL!
  let bt3_manual_ok = @driver.with_transaction(driver, async fn(tx) {
    tx.savepoint("sp_bt3")
    let sp3_aborted = try {
      let evs1 : Array[@storage.RecordMutationEvent] = []
      let _ = ctrl.storage.create_in_tx(
        tx,
        "M17FItem",
        Map([
          ("id", @driver.SqlValue::Text("bt_sp_c")),
          ("tenant", @driver.SqlValue::Text("tE")),
          ("active", @driver.SqlValue::Bool(true)),
          ("vip", @driver.SqlValue::Bool(false)),
        ]),
        evs1,
      )
      sched.propagate(ctrl.storage, tx, 100L, evs1, [])
      let evs2 : Array[@storage.RecordMutationEvent] = []
      let _ = ctrl.storage.create_in_tx(
        tx,
        "M17FItem",
        Map([
          ("id", @driver.SqlValue::Text("bt_sp_a")),
          ("tenant", @driver.SqlValue::Text("tE")),
          ("active", @driver.SqlValue::Bool(true)),
          ("vip", @driver.SqlValue::Bool(false)),
          ("vseq", @driver.SqlValue::Int(999L)),
        ]),
        evs2,
      )
      let _ = ctrl.storage.update_in_tx(
        tx,
        "M17FItem",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("bt_sp_a")),
        Map([("vseq", @driver.SqlValue::Null)]),
        evs2,
      )
      let _ = ctrl.storage.update_in_tx(
        tx,
        "M17FItem",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("bt_sp_c")),
        Map([
          ("active", @driver.SqlValue::Bool(false)),
          ("vseq", @driver.SqlValue::Null),
        ]),
        evs2,
      )
      let _ = ctrl.storage.update_in_tx(
        tx,
        "M17FItem",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("bt_sp_c")),
        Map([("active", @driver.SqlValue::Bool(true))]),
        evs2,
      )
      // Phase A runs for bt_sp_a and bt_sp_c (writing prev_marker=Some(1), saw_empty_create=false on sched);
      // Phase B hits bt_sp_a's Create(vseq=999) FIRST and aborts BEFORE bt_sp_c's Phase B ever runs!
      sched.propagate(ctrl.storage, tx, 100L, evs2, [])
      tx.release_savepoint("sp_bt3")
      false
    } catch {
      _ => {
        tx.rollback_to_savepoint("sp_bt3")
        tx.release_savepoint("sp_bt3")
        true
      }
    }
    assert_true(sp3_aborted)

    // Now on the SAME tx_id, outer tx attempts illegal manual Create(bt_sp_c, vseq=1) -> MUST FAIL!
    tx.savepoint("sp_bt3_check")
    let res = try {
      let evs3 : Array[@storage.RecordMutationEvent] = []
      let _ = ctrl.storage.create_in_tx(
        tx,
        "M17FItem",
        Map([
          ("id", @driver.SqlValue::Text("bt_sp_c")),
          ("tenant", @driver.SqlValue::Text("tE")),
          ("active", @driver.SqlValue::Bool(true)),
          ("vip", @driver.SqlValue::Bool(false)),
          ("vseq", @driver.SqlValue::Int(1L)),
        ]),
        evs3,
      )
      sched.propagate(ctrl.storage, tx, 100L, evs3, [])
      tx.release_savepoint("sp_bt3_check")
      true
    } catch {
      _ => {
        tx.rollback_to_savepoint("sp_bt3_check")
        tx.release_savepoint("sp_bt3_check")
        false
      }
    }
    res
  })
  assert_false(bt3_manual_ok)

  // 7d. SAVEPOINT rollback after interrupted Phase A on `sched`'s OWN handle (rollback to before Delete):
  //     Outer tx creates bt_sp_d (vseq=1, marker=1); savepoint deletes bt_sp_d (clearing marker) then
  //     runs bt_sp_a2 (failing in Phase B) + empty Create(bt_sp_d) so Phase A sets prev_marker=None,
  //     saw_empty_create=false on `sched` before bt_sp_a2 aborts! Rolling back savepoint restores DB marker=1;
  //     outer tx legitimate leave+re-enter on SAME tx_id MUST SUCCEED and preserve vseq=1!
  let bt4_reentry_ok = @driver.with_transaction(driver, async fn(tx) {
    let evs_init : Array[@storage.RecordMutationEvent] = []
    let _ = ctrl.storage.create_in_tx(
      tx,
      "M17FItem",
      Map([
        ("id", @driver.SqlValue::Text("bt_sp_d")),
        ("tenant", @driver.SqlValue::Text("tE")),
        ("active", @driver.SqlValue::Bool(true)),
        ("vip", @driver.SqlValue::Bool(false)),
      ]),
      evs_init,
    )
    sched.propagate(ctrl.storage, tx, 100L, evs_init, [])

    tx.savepoint("sp_bt4")
    let sp_failed = try {
      let evs_del : Array[@storage.RecordMutationEvent] = []
      let _ = ctrl.storage.delete_in_tx(
        tx,
        "M17FItem",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("bt_sp_d")),
        evs_del,
      )
      sched.propagate(ctrl.storage, tx, 100L, evs_del, [])
      let evs_fail : Array[@storage.RecordMutationEvent] = []
      let _ = ctrl.storage.create_in_tx(
        tx,
        "M17FItem",
        Map([
          ("id", @driver.SqlValue::Text("bt_sp_a2")),
          ("tenant", @driver.SqlValue::Text("tE")),
          ("active", @driver.SqlValue::Bool(true)),
          ("vip", @driver.SqlValue::Bool(false)),
          ("vseq", @driver.SqlValue::Int(999L)),
        ]),
        evs_fail,
      )
      let _ = ctrl.storage.update_in_tx(
        tx,
        "M17FItem",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("bt_sp_a2")),
        Map([("vseq", @driver.SqlValue::Null)]),
        evs_fail,
      )
      let _ = ctrl.storage.create_in_tx(
        tx,
        "M17FItem",
        Map([
          ("id", @driver.SqlValue::Text("bt_sp_d")),
          ("tenant", @driver.SqlValue::Text("tE")),
          ("active", @driver.SqlValue::Bool(true)),
          ("vip", @driver.SqlValue::Bool(false)),
        ]),
        evs_fail,
      )
      // Phase A runs for bt_sp_a2 and bt_sp_d (setting prev_marker=None, saw_empty_create=false on sched);
      // Phase B aborts on bt_sp_a2 BEFORE bt_sp_d's Phase B ever runs!
      sched.propagate(ctrl.storage, tx, 100L, evs_fail, [])
      tx.release_savepoint("sp_bt4")
      false
    } catch {
      _ => {
        tx.rollback_to_savepoint("sp_bt4")
        tx.release_savepoint("sp_bt4")
        true
      }
    }
    assert_true(sp_failed)

    // Outer tx (SAME tx_id!): legitimate leave + unmodified re-entry of bt_sp_d MUST SUCCEED and preserve vseq=1!
    let evs_leave : Array[@storage.RecordMutationEvent] = []
    let _ = ctrl.storage.update_in_tx(
      tx,
      "M17FItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("bt_sp_d")),
      Map([("active", @driver.SqlValue::Bool(false))]),
      evs_leave,
    )
    sched.propagate(ctrl.storage, tx, 100L, evs_leave, [])
    let evs_re : Array[@storage.RecordMutationEvent] = []
    let _ = ctrl.storage.update_in_tx(
      tx,
      "M17FItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("bt_sp_d")),
      Map([("active", @driver.SqlValue::Bool(true))]),
      evs_re,
    )
    sched.propagate(ctrl.storage, tx, 100L, evs_re, [])
    let rec_after = ctrl.storage
      .find_one_in_tx(
        tx,
        "M17FItem",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("bt_sp_d")),
      )
      .unwrap()
    rec_after.get("vseq") == Some(@driver.SqlValue::Int(1L))
  })
  assert_true(bt4_reentry_ok)

  // 7e. Multi-propagate same tx_id: propagate #1 creates bt_mp (vseq=2),
  //     propagate #2 tampers outside view (vseq=999) + Delete + Create(empty) + Update(vseq=2)
  //     -> marker MUST stay cleared (Null), NEVER falsely restored!
  let bt5_marker_after : @driver.SqlValue? = @driver.with_transaction(driver, async fn(
    tx,
  ) {
    let evs1 : Array[@storage.RecordMutationEvent] = []
    let _ = ctrl.storage.create_in_tx(
      tx,
      "M17FItem",
      Map([
        ("id", @driver.SqlValue::Text("bt_mp")),
        ("tenant", @driver.SqlValue::Text("tE")),
        ("active", @driver.SqlValue::Bool(true)),
        ("vip", @driver.SqlValue::Bool(false)),
      ]),
      evs1,
    )
    sched.propagate(ctrl.storage, tx, 100L, evs1, [])
    let evs2 : Array[@storage.RecordMutationEvent] = []
    let _ = ctrl.storage.update_in_tx(
      tx,
      "M17FItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("bt_mp")),
      Map([
        ("active", @driver.SqlValue::Bool(false)),
        ("vseq", @driver.SqlValue::Int(999L)),
      ]),
      evs2,
    )
    let _ = ctrl.storage.delete_in_tx(
      tx,
      "M17FItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("bt_mp")),
      evs2,
    )
    let _ = ctrl.storage.create_in_tx(
      tx,
      "M17FItem",
      Map([
        ("id", @driver.SqlValue::Text("bt_mp")),
        ("tenant", @driver.SqlValue::Text("tE")),
        ("active", @driver.SqlValue::Bool(true)),
        ("vip", @driver.SqlValue::Bool(false)),
      ]),
      evs2,
    )
    let _ = ctrl.storage.update_in_tx(
      tx,
      "M17FItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("bt_mp")),
      Map([("vseq", @driver.SqlValue::Int(2L))]),
      evs2,
    )
    sched.propagate(ctrl.storage, tx, 100L, evs2, [])
    ctrl.storage.get_global_value_in_tx(
      tx,
      m17_seq_marker_key("M17ActiveItem", "vseq", "bt_mp"),
    )
  })
  assert_eq(bt5_marker_after, Some(@driver.SqlValue::Null))

  // === 8. N-06: ScopedSequenceHandle::new with schema=None vs schema=Some consistent view detection ===
  let n06_spec : @core.ScopedSequenceSpec = {
    name: "m17_n06_seq",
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
  }
  let h_no_schema = @computations.ScopedSequenceHandle::new(
    "m17_n06_no_schema",
    @runtime.ComputationTarget::Property(
      entity="M17ActiveItem",
      property="vseq",
    ),
    n06_spec,
  )
  let h_with_schema = @computations.ScopedSequenceHandle::new(
    "m17_n06_with_schema",
    @runtime.ComputationTarget::Property(
      entity="M17ActiveItem",
      property="vseq",
    ),
    n06_spec,
    schema=Some(schema),
  )
  // Both handles MUST resolve base physical Delete("M17FItem") to [rid] AND clear marker identically!
  let _ : Unit = @driver.with_transaction(driver, async fn(tx) {
    let ctx : @runtime.ComputationContext = {
      storage: ctrl.storage,
      tx,
      now_ms: 100L,
    }
    let _ = @runtime.ComputationHandle::compute_full(
      h_no_schema,
      ctx,
      Some("sa_1"),
    )
    let _ = @runtime.ComputationHandle::compute_full(
      h_with_schema,
      ctx,
      Some("sa_1"),
    )
    // Marker written by compute_full is clean SqlValue::Int(1L), never pending Text!
    assert_eq(
      ctx.get_global_value("__axiom_seq_alloc__:m17_n06_no_schema:sa_1"),
      Some(@driver.SqlValue::Int(1L)),
    )
    assert_eq(
      ctx.get_global_value("__axiom_seq_alloc__:m17_n06_with_schema:sa_1"),
      Some(@driver.SqlValue::Int(2L)),
    )
    let del_ev = @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Delete,
      record_name="M17FItem",
      record_id="sa_1",
      record=None,
      old_record=Some(sa1_after_rollback),
      changed_keys=[],
    )
    assert_eq(
      @runtime.ComputationHandle::resolve_target_ids(h_no_schema, ctx, del_ev),
      ["sa_1"],
    )
    assert_eq(
      @runtime.ComputationHandle::resolve_target_ids(h_with_schema, ctx, del_ev),
      ["sa_1"],
    )
    let _ = @runtime.ComputationHandle::apply_event(
      h_no_schema,
      ctx,
      del_ev,
      Some("sa_1"),
      None,
    )
    let _ = @runtime.ComputationHandle::apply_event(
      h_with_schema,
      ctx,
      del_ev,
      Some("sa_1"),
      None,
    )
    assert_eq(
      ctx.get_global_value("__axiom_seq_alloc__:m17_n06_no_schema:sa_1"),
      Some(@driver.SqlValue::Null),
    )
    assert_eq(
      ctx.get_global_value("__axiom_seq_alloc__:m17_n06_with_schema:sa_1"),
      Some(@driver.SqlValue::Null),
    )
  })
}

///|
async test "[Q04-C2-Q1] D-C15-01 FilteredEntity & 2-level FilteredEntity setup()+runtime ScopedSequence lifecycle matrix on SQLite" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  verify_d_c15_01_filtered_and_two_level_filtered_matrix(db)
  db.close()
}

///|
async test "[Q04-C2-Q1] D-C15-01 FilteredEntity & 2-level FilteredEntity setup()+runtime ScopedSequence lifecycle matrix on PostgreSQL" {
  @driver.with_isolated_pg_db("q04_c2_q1_d_c15_01_filt", async fn(pg) {
    verify_d_c15_01_filtered_and_two_level_filtered_matrix(pg)
  })
}

///|
async fn verify_d_c15_01_filtered_relation_setup_and_cascade_matrix(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let node_a = @core.Entity::new("M17RNodeA", properties=[
    @core.Property::string("label", nullable=false),
  ])
  let node_b = @core.Entity::new("M17RNodeB", properties=[
    @core.Property::string("label", nullable=false),
  ])
  let base_rel = @core.Relation::new(
    name=Some("M17RLink"),
    source="M17RNodeA",
    source_property="bs",
    target="M17RNodeB",
    target_property="as",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::string("bucket", nullable=false),
      @core.Property::boolean("active", nullable=false),
      @core.Property::int("rseq", nullable=true),
      @core.Property::float(
        "rel_mirror",
        nullable=true,
        computation=Some(
          @core.ComputationSpec::Custom({
            name: "m17_rel_mirror",
            data_deps: [
              @core.DataDepSpec::new(
                "rsum",
                @core.DataDepKind::DictionaryDep(dictionary_name="m17_rseq_sum"),
              ),
            ],
            event_deps: [],
            attribute_query: [],
            use_last_value: false,
            async_config: None,
            config: None,
          }),
        ),
      ),
    ],
  )
  let active_rel = @core.Relation::new(
    name=Some("M17ActiveRLink"),
    source="M17RNodeA",
    source_property="active_bs",
    target="M17RNodeB",
    target_property="active_as",
    cardinality=@core.Cardinality::ManyToMany,
    filtered=Some(
      @core.FilteredRelationSpec::new(
        base_relation="M17RLink",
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
            name: "m17_rel_rseq",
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
  let g_rsum = @core.RealDictionary::new(
    "m17_rseq_sum",
    @core.ScalarType::Float,
    computation=Some(
      @core.ComputationSpec::Summation({
        record_name: "M17ActiveRLink",
        property_name: None,
        value_field: "rseq",
        match_exp: None,
        attribute_query: [],
        callback_name: None,
      }),
    ),
  )

  let schema = @core.Schema::new(
    entities=[node_a, node_b],
    relations=[base_rel, active_rel],
    dictionaries=[g_rsum],
  )
  let callbacks = @computations.ComputationCallbacks::new()
  callbacks.register_custom_handlers(
    "m17_rel_mirror",
    @computations.CustomComputationHandlers::new(
      compute_full=Some(fn(_ctx, _hid, deps) {
        let v = match deps.get("rsum") {
          Some(@computations.ResolvedDataDep::Value(Some(sv))) => sv
          _ => @driver.SqlValue::Float(0.0)
        }
        @runtime.ComputationOutput::Value(v)
      }),
    ),
  )

  let ctrl = @runtime.Controller::new(schema, driver)
  let _ = @computations.register_builtin_computations_on_controller(
    ctrl,
    callbacks=Some(callbacks),
  )
  let reg = @computations.builtin_computation_registry(
    schema,
    callbacks=Some(callbacks),
  )
  let sched = @runtime.Scheduler::new_with_schema(
    reg.resolve_schema_handles(schema, strict=true),
    schema,
  )

  // Pre-populate endpoints & active links BEFORE Controller::setup()!
  ctrl.storage.setup(driver)
  let _ = ctrl.storage.create(
    driver,
    "M17RNodeA",
    Map([
      ("id", @driver.SqlValue::Text("a1")),
      ("label", @driver.SqlValue::Text("A1")),
    ]),
    [],
  )
  let _ = ctrl.storage.create(
    driver,
    "M17RNodeA",
    Map([
      ("id", @driver.SqlValue::Text("a2")),
      ("label", @driver.SqlValue::Text("A2")),
    ]),
    [],
  )
  let _ = ctrl.storage.create(
    driver,
    "M17RNodeB",
    Map([
      ("id", @driver.SqlValue::Text("b1")),
      ("label", @driver.SqlValue::Text("B1")),
    ]),
    [],
  )
  let _ = ctrl.storage.create(
    driver,
    "M17RNodeB",
    Map([
      ("id", @driver.SqlValue::Text("b2")),
      ("label", @driver.SqlValue::Text("B2")),
    ]),
    [],
  )
  let l1 = ctrl.storage.create_relation(
    driver,
    "M17RLink",
    "a1",
    "b1",
    [],
    properties=Map([
      ("bucket", @driver.SqlValue::Text("bk1")),
      ("active", @driver.SqlValue::Bool(true)),
    ]),
  )
  let l1_id = l1.id().unwrap()
  let l2 = ctrl.storage.create_relation(
    driver,
    "M17RLink",
    "a2",
    "b2",
    [],
    properties=Map([
      ("bucket", @driver.SqlValue::Text("bk1")),
      ("active", @driver.SqlValue::Bool(true)),
    ]),
  )
  let l2_id = l2.id().unwrap()

  // setup() initializes l1 (rseq=1) & l2 (rseq=2) via compute_full ONLY
  ctrl.setup()
  assert_eq(
    ctrl.find_relations("M17ActiveRLink", source_id=Some("a1"))[0].get("rseq"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    ctrl.find_relations("M17ActiveRLink", source_id=Some("a2"))[0].get("rseq"),
    Some(@driver.SqlValue::Int(2L)),
  )

  // 1. setup() -> same-tx physical delete_relation + same-ID manual recreate with exact old rseq=1 -> MUST FAIL!
  //    (Directly reproduces D-C15-01 P1a on FilteredRelation BEFORE any Phase B promotion!)
  assert_tx_fails(driver, ctrl.storage, sched, async fn(tx, evs) {
    let _ = ctrl.storage.delete_relation_in_tx(tx, "M17RLink", "a1", "b1", evs)
    // Re-insert link row with the exact deleted link ID & manual rseq=1 inside the same tx
    let d = tx.dialect()
    let ins_sql = "INSERT INTO " +
      d.quote_identifier("rel_M17RLink") +
      " (" +
      d.quote_identifier("id") +
      ", " +
      d.quote_identifier("source_id") +
      ", " +
      d.quote_identifier("target_id") +
      ", " +
      d.quote_identifier("bucket") +
      ", " +
      d.quote_identifier("active") +
      ", " +
      d.quote_identifier("rseq") +
      ") VALUES (" +
      d.placeholder(1) +
      ", " +
      d.placeholder(2) +
      ", " +
      d.placeholder(3) +
      ", " +
      d.placeholder(4) +
      ", " +
      d.placeholder(5) +
      ", " +
      d.placeholder(6) +
      ")"
    let _ = tx.execute(ins_sql, [
      @driver.SqlValue::Text(l1_id),
      @driver.SqlValue::Text("a1"),
      @driver.SqlValue::Text("b1"),
      @driver.SqlValue::Text("bk1"),
      @driver.SqlValue::Bool(true),
      @driver.SqlValue::Int(1L),
    ])
    evs.push(
      @storage.RecordMutationEvent::new(
        kind=@core.MutationEventKind::Create,
        record_name="M17ActiveRLink",
        record_id=l1_id,
        record=Some(
          @storage.Record::new(
            fields=Map([
              ("id", @driver.SqlValue::Text(l1_id)),
              ("source_id", @driver.SqlValue::Text("a1")),
              ("target_id", @driver.SqlValue::Text("b1")),
              ("bucket", @driver.SqlValue::Text("bk1")),
              ("active", @driver.SqlValue::Bool(true)),
              ("rseq", @driver.SqlValue::Int(1L)),
            ]),
          ),
        ),
        old_record=None,
        changed_keys=[
          "id", "source_id", "target_id", "bucket", "active", "rseq",
        ],
      ),
    )
  })
  // 1b. setup() -> Tx2 delete_relation + same-ID outside-view recreate (active=false) ->
  //     independent Tx3 manual enter view with old rseq=1 -> MUST FAIL! (D-C15-01 P1b on FilteredRelation!)
  assert_tx_succeeds(driver, ctrl.storage, sched, async fn(tx, evs) {
    let _ = ctrl.storage.delete_relation_in_tx(tx, "M17RLink", "a1", "b1", evs)
    let d = tx.dialect()
    let ins_sql = "INSERT INTO " +
      d.quote_identifier("rel_M17RLink") +
      " (" +
      d.quote_identifier("id") +
      ", " +
      d.quote_identifier("source_id") +
      ", " +
      d.quote_identifier("target_id") +
      ", " +
      d.quote_identifier("bucket") +
      ", " +
      d.quote_identifier("active") +
      ", " +
      d.quote_identifier("rseq") +
      ") VALUES (" +
      d.placeholder(1) +
      ", " +
      d.placeholder(2) +
      ", " +
      d.placeholder(3) +
      ", " +
      d.placeholder(4) +
      ", " +
      d.placeholder(5) +
      ", " +
      d.placeholder(6) +
      ")"
    let _ = tx.execute(ins_sql, [
      @driver.SqlValue::Text(l1_id),
      @driver.SqlValue::Text("a1"),
      @driver.SqlValue::Text("b1"),
      @driver.SqlValue::Text("bk1"),
      @driver.SqlValue::Bool(false),
      @driver.SqlValue::Null,
    ])
  })
  assert_tx_fails(driver, ctrl.storage, sched, async fn(tx, evs) {
    let _ = ctrl.storage.update_relation_by_id_in_tx(
      tx,
      "M17RLink",
      l1_id,
      Map([
        ("active", @driver.SqlValue::Bool(true)),
        ("rseq", @driver.SqlValue::Int(1L)),
      ]),
      evs,
    )
  })
  // Empty re-entry of recreated l1 allocates fresh rseq=3 and is protected!
  let _ = ctrl.update_relation(
    "M17RLink",
    l1_id,
    Map([("active", @driver.SqlValue::Bool(true))]),
  )
  assert_eq(
    ctrl.find_relations("M17ActiveRLink", source_id=Some("a1"))[0].get("rseq"),
    Some(@driver.SqlValue::Int(3L)),
  )
  // Assert zero cross-tx pending state in _RealDictionary_ after setup()!
  assert_eq(
    ctrl.get_global_value(m17_seq_marker_key("M17ActiveRLink", "rseq", l1_id)),
    Some(@driver.SqlValue::Int(3L)),
  )
  assert_eq(
    ctrl.get_global_value(m17_seq_marker_key("M17ActiveRLink", "rseq", l2_id)),
    Some(@driver.SqlValue::Int(2L)),
  )

  // 2. After setup(): leave + unmodified re-entry preserves rseq=3; tamper outside view fails
  let _ = ctrl.update_relation(
    "M17RLink",
    l1_id,
    Map([("active", @driver.SqlValue::Bool(false))]),
  )
  let _ = ctrl.update_relation(
    "M17RLink",
    l1_id,
    Map([("active", @driver.SqlValue::Bool(true))]),
  )
  assert_eq(
    ctrl.find_relations("M17ActiveRLink", source_id=Some("a1"))[0].get("rseq"),
    Some(@driver.SqlValue::Int(3L)),
  )
  let _ = ctrl.update_relation(
    "M17RLink",
    l1_id,
    Map([("active", @driver.SqlValue::Bool(false))]),
  )
  assert_tx_fails(driver, ctrl.storage, sched, async fn(tx, evs) {
    let _ = ctrl.storage.update_relation_by_id_in_tx(
      tx,
      "M17RLink",
      l1_id,
      Map([
        ("active", @driver.SqlValue::Bool(true)),
        ("rseq", @driver.SqlValue::Int(777L)),
      ]),
      evs,
    )
  })
  // Re-enter cleanly back into view
  let _ = ctrl.update_relation(
    "M17RLink",
    l1_id,
    Map([("active", @driver.SqlValue::Bool(true))]),
  )

  // 3. setup() -> endpoint cascade delete (delete M17RNodeB "b2"!) MUST unconditionally clear l2's marker!
  let _ = ctrl.delete_fact(
    "M17RNodeB",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("b2")),
  )
  assert_eq(
    ctrl.get_global_value(m17_seq_marker_key("M17ActiveRLink", "rseq", l2_id)),
    Some(@driver.SqlValue::Null),
  )
  assert_tx_fails(driver, ctrl.storage, sched, fn(_tx, evs) {
    evs.push(
      @storage.RecordMutationEvent::new(
        kind=@core.MutationEventKind::Create,
        record_name="M17ActiveRLink",
        record_id=l2_id,
        record=Some(
          @storage.Record::new(
            fields=Map([
              ("id", @driver.SqlValue::Text(l2_id)),
              ("source_id", @driver.SqlValue::Text("a2")),
              ("target_id", @driver.SqlValue::Text("b2")),
              ("bucket", @driver.SqlValue::Text("bk1")),
              ("active", @driver.SqlValue::Bool(true)),
              ("rseq", @driver.SqlValue::Int(2L)),
            ]),
          ),
        ),
        old_record=None,
        changed_keys=[
          "id", "source_id", "target_id", "bucket", "active", "rseq",
        ],
      ),
    )
  })

  // 4. Runtime created link -> endpoint cascade delete in same tx + manual recreate MUST FAIL!
  let l3 = ctrl.create_relation(
    "M17RLink",
    "a2",
    "b1",
    properties=Map([
      ("bucket", @driver.SqlValue::Text("bk1")),
      ("active", @driver.SqlValue::Bool(true)),
    ]),
  )
  let l3_id = l3.id().unwrap()
  assert_eq(
    ctrl.find_relations("M17ActiveRLink", source_id=Some("a2"))[0].get("rseq"),
    Some(@driver.SqlValue::Int(4L)),
  )
  assert_tx_fails(driver, ctrl.storage, sched, async fn(tx, evs) {
    let _ = ctrl.storage.delete_in_tx(
      tx,
      "M17RNodeA",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("a2")),
      evs,
    )
    evs.push(
      @storage.RecordMutationEvent::new(
        kind=@core.MutationEventKind::Create,
        record_name="M17ActiveRLink",
        record_id=l3_id,
        record=Some(
          @storage.Record::new(
            fields=Map([
              ("id", @driver.SqlValue::Text(l3_id)),
              ("source_id", @driver.SqlValue::Text("a2")),
              ("target_id", @driver.SqlValue::Text("b1")),
              ("bucket", @driver.SqlValue::Text("bk1")),
              ("active", @driver.SqlValue::Bool(true)),
              ("rseq", @driver.SqlValue::Int(4L)),
            ]),
          ),
        ),
        old_record=None,
        changed_keys=[
          "id", "source_id", "target_id", "bucket", "active", "rseq",
        ],
      ),
    )
  })

  // 5. Same-tx delete_relation + same-ID EMPTY recreate in FilteredRelation -> allocates fresh rseq=5 & protected!
  assert_tx_succeeds(driver, ctrl.storage, sched, async fn(tx, evs) {
    let _ = ctrl.storage.delete_relation_in_tx(tx, "M17RLink", "a2", "b1", evs)
    let d = tx.dialect()
    let ins_sql = "INSERT INTO " +
      d.quote_identifier("rel_M17RLink") +
      " (" +
      d.quote_identifier("id") +
      ", " +
      d.quote_identifier("source_id") +
      ", " +
      d.quote_identifier("target_id") +
      ", " +
      d.quote_identifier("bucket") +
      ", " +
      d.quote_identifier("active") +
      ", " +
      d.quote_identifier("rseq") +
      ") VALUES (" +
      d.placeholder(1) +
      ", " +
      d.placeholder(2) +
      ", " +
      d.placeholder(3) +
      ", " +
      d.placeholder(4) +
      ", " +
      d.placeholder(5) +
      ", " +
      d.placeholder(6) +
      ")"
    let _ = tx.execute(ins_sql, [
      @driver.SqlValue::Text(l3_id),
      @driver.SqlValue::Text("a2"),
      @driver.SqlValue::Text("b1"),
      @driver.SqlValue::Text("bk1"),
      @driver.SqlValue::Bool(true),
      @driver.SqlValue::Null,
    ])
    evs.push(
      @storage.RecordMutationEvent::new(
        kind=@core.MutationEventKind::Create,
        record_name="M17ActiveRLink",
        record_id=l3_id,
        record=Some(
          @storage.Record::new(
            fields=Map([
              ("id", @driver.SqlValue::Text(l3_id)),
              ("source_id", @driver.SqlValue::Text("a2")),
              ("target_id", @driver.SqlValue::Text("b1")),
              ("bucket", @driver.SqlValue::Text("bk1")),
              ("active", @driver.SqlValue::Bool(true)),
              ("rseq", @driver.SqlValue::Null),
            ]),
          ),
        ),
        old_record=None,
        changed_keys=["id", "source_id", "target_id", "bucket", "active"],
      ),
    )
  })
  assert_eq(
    ctrl.find_relations("M17ActiveRLink", source_id=Some("a2"))[0].get("rseq"),
    Some(@driver.SqlValue::Int(5L)),
  )
  assert_eq(
    ctrl.get_global_value(m17_seq_marker_key("M17ActiveRLink", "rseq", l3_id)),
    Some(@driver.SqlValue::Int(5L)),
  )
  // Leave + unmodified re-entry preserves rseq=5; tamper fails
  let _ = ctrl.update_relation(
    "M17RLink",
    l3_id,
    Map([("active", @driver.SqlValue::Bool(false))]),
  )
  let _ = ctrl.update_relation(
    "M17RLink",
    l3_id,
    Map([("active", @driver.SqlValue::Bool(true))]),
  )
  assert_eq(
    ctrl.find_relations("M17ActiveRLink", source_id=Some("a2"))[0].get("rseq"),
    Some(@driver.SqlValue::Int(5L)),
  )
  let _ = ctrl.update_relation(
    "M17RLink",
    l3_id,
    Map([("active", @driver.SqlValue::Bool(false))]),
  )
  assert_tx_fails(driver, ctrl.storage, sched, async fn(tx, evs) {
    let _ = ctrl.storage.update_relation_by_id_in_tx(
      tx,
      "M17RLink",
      l3_id,
      Map([
        ("active", @driver.SqlValue::Bool(true)),
        ("rseq", @driver.SqlValue::Int(555L)),
      ]),
      evs,
    )
  })
}

///|
async test "[Q04-C2-Q1] D-C15-01 FilteredRelation setup()+runtime ScopedSequence & JoinTable endpoint cascade delete matrix on SQLite" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  verify_d_c15_01_filtered_relation_setup_and_cascade_matrix(db)
  db.close()
}

///|
async test "[Q04-C2-Q1] D-C15-01 FilteredRelation setup()+runtime ScopedSequence & JoinTable endpoint cascade delete matrix on PostgreSQL" {
  @driver.with_isolated_pg_db("q04_c2_q1_d_c15_01_rel", async fn(pg) {
    verify_d_c15_01_filtered_relation_setup_and_cascade_matrix(pg)
  })
}

///|
async fn verify_d_c15_01_merged_and_filtered_over_merged_matrix(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  // === Part 1: Plain MergedEntity (phys_name = M17Person) with ScopedSequence on concrete input M17Emp
  //             AND FilteredEntity-over-MergedEntity (M17VipPerson) with ScopedSequence pseq ===
  let emp = @core.Entity::new("M17Emp", properties=[
    @core.Property::string("org", nullable=false),
    @core.Property::boolean("vip", nullable=false),
    @core.Property::int("pseq", nullable=true),
    @core.Property::int(
      "eseq",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::ScopedSequence({
          name: "m17_emp_eseq",
          scope: [
            @core.ScopedSequenceScopeItem::ScalarScope(
              name="org",
              path="org",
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
    @core.Property::float(
      "emp_mirror",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::Custom({
          name: "m17_emp_mirror",
          data_deps: [
            @core.DataDepSpec::new(
              "psum",
              @core.DataDepKind::DictionaryDep(dictionary_name="m17_pseq_sum"),
            ),
          ],
          event_deps: [],
          attribute_query: [],
          use_last_value: false,
          async_config: None,
          config: None,
        }),
      ),
    ),
  ])
  let ctr = @core.Entity::new("M17Ctr", properties=[
    @core.Property::string("org", nullable=false),
    @core.Property::boolean("vip", nullable=false),
    @core.Property::int("pseq", nullable=true),
    @core.Property::float(
      "ctr_mirror",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::Custom({
          name: "m17_ctr_mirror",
          data_deps: [
            @core.DataDepSpec::new(
              "esum",
              @core.DataDepKind::DictionaryDep(dictionary_name="m17_eseq_sum"),
            ),
          ],
          event_deps: [],
          attribute_query: [],
          use_last_value: false,
          async_config: None,
          config: None,
        }),
      ),
    ),
  ])
  let person = @core.Entity::merged(
    "M17Person",
    input_entities=["M17Emp", "M17Ctr"],
    common_properties=[
      @core.Property::string("org", nullable=false),
      @core.Property::boolean("vip", nullable=false),
      @core.Property::int("pseq", nullable=true),
    ],
  )
  let vip_person = @core.Entity::filtered(
    "M17VipPerson",
    base_entity="M17Person",
    match_exp=@core.BoolExp::atom("vip", @core.MatchOp::Eq(Json::boolean(true))),
    properties=[
      @core.Property::int(
        "pseq",
        nullable=true,
        computation=Some(
          @core.ComputationSpec::ScopedSequence({
            name: "m17_vip_person_pseq",
            scope: [
              @core.ScopedSequenceScopeItem::ScalarScope(
                name="org",
                path="org",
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

  // === Part 2: Synthetic-base MergedEntity (has filtered input -> phys_name = "__M17FPerson_base")
  //             + FilteredEntity over concrete merged input (M17ActiveEmp2 with aseq)
  //             + FilteredEntity over synthetic-base MergedEntity (M17VipFPerson with fpseq) ===
  let emp2 = @core.Entity::new("M17Emp2", properties=[
    @core.Property::string("org", nullable=false),
    @core.Property::boolean("active", nullable=false),
    @core.Property::boolean("vip", nullable=false),
    @core.Property::int("aseq", nullable=true),
    @core.Property::int("fpseq", nullable=true),
  ])
  let active_emp2 = @core.Entity::filtered(
    "M17ActiveEmp2",
    base_entity="M17Emp2",
    match_exp=@core.BoolExp::atom(
      "active",
      @core.MatchOp::Eq(Json::boolean(true)),
    ),
    properties=[
      @core.Property::int(
        "aseq",
        nullable=true,
        computation=Some(
          @core.ComputationSpec::ScopedSequence({
            name: "m17_active_emp2_aseq",
            scope: [
              @core.ScopedSequenceScopeItem::ScalarScope(
                name="org",
                path="org",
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
  let ctr2 = @core.Entity::new("M17Ctr2", properties=[
    @core.Property::string("org", nullable=false),
    @core.Property::boolean("vip", nullable=false),
    @core.Property::int("fpseq", nullable=true),
    @core.Property::int(
      "cseq",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::ScopedSequence({
          name: "m17_ctr2_cseq",
          scope: [
            @core.ScopedSequenceScopeItem::ScalarScope(
              name="org",
              path="org",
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
  ])
  let fperson = @core.Entity::merged(
    "M17FPerson",
    input_entities=["M17ActiveEmp2", "M17Ctr2"],
    common_properties=[
      @core.Property::string("org", nullable=false),
      @core.Property::boolean("vip", nullable=false),
      @core.Property::int("fpseq", nullable=true),
    ],
  )
  let vip_fperson = @core.Entity::filtered(
    "M17VipFPerson",
    base_entity="M17FPerson",
    match_exp=@core.BoolExp::atom("vip", @core.MatchOp::Eq(Json::boolean(true))),
    properties=[
      @core.Property::int(
        "fpseq",
        nullable=true,
        computation=Some(
          @core.ComputationSpec::ScopedSequence({
            name: "m17_vip_fperson_fpseq",
            scope: [
              @core.ScopedSequenceScopeItem::ScalarScope(
                name="org",
                path="org",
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

  let g_esum = @core.RealDictionary::new(
    "m17_eseq_sum",
    @core.ScalarType::Float,
    computation=Some(
      @core.ComputationSpec::Summation({
        record_name: "M17Emp",
        property_name: None,
        value_field: "eseq",
        match_exp: None,
        attribute_query: [],
        callback_name: None,
      }),
    ),
  )
  let g_psum = @core.RealDictionary::new(
    "m17_pseq_sum",
    @core.ScalarType::Float,
    computation=Some(
      @core.ComputationSpec::Summation({
        record_name: "M17VipPerson",
        property_name: None,
        value_field: "pseq",
        match_exp: None,
        attribute_query: [],
        callback_name: None,
      }),
    ),
  )

  let schema = @core.Schema::new(
    entities=[
      emp, ctr, person, vip_person, emp2, active_emp2, ctr2, fperson, vip_fperson,
    ],
    dictionaries=[g_esum, g_psum],
  )
  let callbacks = @computations.ComputationCallbacks::new()
  callbacks.register_custom_handlers(
    "m17_emp_mirror",
    @computations.CustomComputationHandlers::new(
      compute_full=Some(fn(_ctx, _hid, deps) {
        let v = match deps.get("psum") {
          Some(@computations.ResolvedDataDep::Value(Some(sv))) => sv
          _ => @driver.SqlValue::Float(0.0)
        }
        @runtime.ComputationOutput::Value(v)
      }),
    ),
  )
  callbacks.register_custom_handlers(
    "m17_ctr_mirror",
    @computations.CustomComputationHandlers::new(
      compute_full=Some(fn(_ctx, _hid, deps) {
        let v = match deps.get("esum") {
          Some(@computations.ResolvedDataDep::Value(Some(sv))) => sv
          _ => @driver.SqlValue::Float(0.0)
        }
        @runtime.ComputationOutput::Value(v)
      }),
    ),
  )

  let ctrl = @runtime.Controller::new(schema, driver)
  let _ = @computations.register_builtin_computations_on_controller(
    ctrl,
    callbacks=Some(callbacks),
  )
  let reg = @computations.builtin_computation_registry(
    schema,
    callbacks=Some(callbacks),
  )
  let sched = @runtime.Scheduler::new_with_schema(
    reg.resolve_schema_handles(schema, strict=true),
    schema,
  )

  // Pre-populate BEFORE Controller::setup()
  ctrl.storage.setup(driver)
  let _ = ctrl.storage.create(
    driver,
    "M17Emp",
    Map([
      ("id", @driver.SqlValue::Text("e1")),
      ("org", @driver.SqlValue::Text("o1")),
      ("vip", @driver.SqlValue::Bool(true)),
    ]),
    [],
  )
  let _ = ctrl.storage.create(
    driver,
    "M17Emp",
    Map([
      ("id", @driver.SqlValue::Text("e2")),
      ("org", @driver.SqlValue::Text("o1")),
      ("vip", @driver.SqlValue::Bool(true)),
    ]),
    [],
  )
  let _ = ctrl.storage.create(
    driver,
    "M17Ctr",
    Map([
      ("id", @driver.SqlValue::Text("c1")),
      ("org", @driver.SqlValue::Text("o1")),
      ("vip", @driver.SqlValue::Bool(true)),
    ]),
    [],
  )
  let _ = ctrl.storage.create(
    driver,
    "M17Ctr2",
    Map([
      ("id", @driver.SqlValue::Text("k1")),
      ("org", @driver.SqlValue::Text("o1")),
      ("vip", @driver.SqlValue::Bool(true)),
    ]),
    [],
  )
  let _ = ctrl.storage.create(
    driver,
    "M17Emp2",
    Map([
      ("id", @driver.SqlValue::Text("fe1")),
      ("org", @driver.SqlValue::Text("o1")),
      ("active", @driver.SqlValue::Bool(true)),
      ("vip", @driver.SqlValue::Bool(true)),
    ]),
    [],
  )
  let _ = ctrl.storage.create(
    driver,
    "M17Emp2",
    Map([
      ("id", @driver.SqlValue::Text("fe2")),
      ("org", @driver.SqlValue::Text("o1")),
      ("active", @driver.SqlValue::Bool(true)),
      ("vip", @driver.SqlValue::Bool(true)),
    ]),
    [],
  )

  ctrl.setup()

  let r_e1 = ctrl
    .find_one(
      "M17Emp",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("e1")),
    )
    .unwrap()
  let r_e2 = ctrl
    .find_one(
      "M17Emp",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("e2")),
    )
    .unwrap()
  let r_c1 = ctrl
    .find_one(
      "M17Ctr",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("c1")),
    )
    .unwrap()
  let r_k1 = ctrl
    .find_one(
      "M17Ctr2",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("k1")),
    )
    .unwrap()
  assert_eq(r_e1.get("eseq"), Some(@driver.SqlValue::Int(1L)))
  assert_eq(r_e2.get("eseq"), Some(@driver.SqlValue::Int(2L)))
  assert_eq(r_k1.get("cseq"), Some(@driver.SqlValue::Int(1L)))
  let e1_pseq = match r_e1.get("pseq") {
    Some(@driver.SqlValue::Int(v)) => v
    _ => fail("expected e1 pseq int")
  }
  let e2_pseq = match r_e2.get("pseq") {
    Some(@driver.SqlValue::Int(v)) => v
    _ => fail("expected e2 pseq int")
  }
  let c1_pseq = match r_c1.get("pseq") {
    Some(@driver.SqlValue::Int(v)) => v
    _ => fail("expected c1 pseq int")
  }
  assert_true(e1_pseq >= 1L && e1_pseq <= 3L)
  assert_true(e2_pseq >= 1L && e2_pseq <= 3L && e2_pseq != e1_pseq)
  assert_true(
    c1_pseq >= 1L && c1_pseq <= 3L && c1_pseq != e1_pseq && c1_pseq != e2_pseq,
  )

  // === 1. ADV-C15-P1d: setup() MergedEntity concrete input (plain & synthetic base) same-tx Delete + manual recreate MUST FAIL! ===
  assert_tx_fails(
    driver,
    ctrl.storage,
    sched,
    label="T3-1a M17Emp same-tx del+manual",
    async fn(tx, evs) {
      let _ = ctrl.storage.delete_in_tx(
        tx,
        "M17Emp",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("e1")),
        evs,
      )
      let _ = ctrl.storage.create_in_tx(
        tx,
        "M17Emp",
        Map([
          ("id", @driver.SqlValue::Text("e1")),
          ("org", @driver.SqlValue::Text("o1")),
          ("vip", @driver.SqlValue::Bool(false)),
          ("eseq", @driver.SqlValue::Int(1L)),
        ]),
        evs,
      )
    },
  )
  // Synthetic-base MergedEntity concrete input M17Ctr2: same-tx Delete + manual recreate with exact old cseq=1 MUST FAIL!
  assert_tx_fails(
    driver,
    ctrl.storage,
    sched,
    label="T3-1b M17Ctr2 same-tx del+manual",
    async fn(tx, evs) {
      let _ = ctrl.storage.delete_in_tx(
        tx,
        "M17Ctr2",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("k1")),
        evs,
      )
      let _ = ctrl.storage.create_in_tx(
        tx,
        "M17Ctr2",
        Map([
          ("id", @driver.SqlValue::Text("k1")),
          ("org", @driver.SqlValue::Text("o1")),
          ("vip", @driver.SqlValue::Bool(true)),
          ("cseq", @driver.SqlValue::Int(1L)),
        ]),
        evs,
      )
    },
  )
  // Assert ZERO cross-tx pending state ("p:..."/"c:...") in _RealDictionary_ after setup():
  // - Concrete merged inputs (M17Emp, M17Ctr2) have immutable __type and need NO view marker at all (None);
  // - Dynamic filtered views (M17VipPerson, M17ActiveEmp2, M17VipFPerson) store clean committed SqlValue::Int(allocated).
  assert_eq(
    ctrl.get_global_value(m17_seq_marker_key("M17Emp", "eseq", "e1")),
    None,
  )
  assert_eq(
    ctrl.get_global_value(m17_seq_marker_key("M17VipPerson", "pseq", "e1")),
    Some(@driver.SqlValue::Int(e1_pseq)),
  )
  assert_eq(
    ctrl.get_global_value(m17_seq_marker_key("M17Ctr2", "cseq", "k1")),
    None,
  )
  let r_fe1 = ctrl
    .find_one(
      "M17Emp2",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("fe1")),
    )
    .unwrap()
  let r_fe2 = ctrl
    .find_one(
      "M17Emp2",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("fe2")),
    )
    .unwrap()
  let fe1_aseq = match r_fe1.get("aseq") {
    Some(@driver.SqlValue::Int(v)) => v
    _ => fail("expected fe1 aseq int")
  }
  let fe1_fpseq = match r_fe1.get("fpseq") {
    Some(@driver.SqlValue::Int(v)) => v
    _ => fail("expected fe1 fpseq int")
  }
  let fe2_fpseq = match r_fe2.get("fpseq") {
    Some(@driver.SqlValue::Int(v)) => v
    _ => fail("expected fe2 fpseq int")
  }
  assert_eq(
    ctrl.get_global_value(m17_seq_marker_key("M17ActiveEmp2", "aseq", "fe1")),
    Some(@driver.SqlValue::Int(fe1_aseq)),
  )
  assert_eq(
    ctrl.get_global_value(m17_seq_marker_key("M17VipFPerson", "fpseq", "fe1")),
    Some(@driver.SqlValue::Int(fe1_fpseq)),
  )

  // === 1c. Synthetic-base FilteredEntity-over-MergedEntity (M17VipFPerson) & FilteredEntity-over-MergedInput (M17ActiveEmp2):
  //         setup() -> same-tx Delete + manual recreate AND cross-tx Delete + outside recreate -> Tx3 manual enter MUST FAIL! ===
  assert_tx_fails(
    driver,
    ctrl.storage,
    sched,
    label="T3-1c M17ActiveEmp2 same-tx del+manual",
    async fn(tx, evs) {
      let _ = ctrl.storage.delete_in_tx(
        tx,
        "M17Emp2",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("fe1")),
        evs,
      )
      let _ = ctrl.storage.create_in_tx(
        tx,
        "M17Emp2",
        Map([
          ("id", @driver.SqlValue::Text("fe1")),
          ("org", @driver.SqlValue::Text("o1")),
          ("active", @driver.SqlValue::Bool(true)),
          ("vip", @driver.SqlValue::Bool(false)),
          ("aseq", @driver.SqlValue::Int(fe1_aseq)),
        ]),
        evs,
      )
    },
  )
  assert_tx_fails(
    driver,
    ctrl.storage,
    sched,
    label="T3-1d M17VipFPerson same-tx del+manual",
    async fn(tx, evs) {
      let _ = ctrl.storage.delete_in_tx(
        tx,
        "M17Emp2",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("fe1")),
        evs,
      )
      let _ = ctrl.storage.create_in_tx(
        tx,
        "M17Emp2",
        Map([
          ("id", @driver.SqlValue::Text("fe1")),
          ("org", @driver.SqlValue::Text("o1")),
          ("active", @driver.SqlValue::Bool(true)),
          ("vip", @driver.SqlValue::Bool(true)),
          ("fpseq", @driver.SqlValue::Int(fe1_fpseq)),
        ]),
        evs,
      )
    },
  )
  // Cross-tx Delete + outside-view recreate on synthetic-base MergedEntity (fe2):
  assert_tx_succeeds(driver, ctrl.storage, sched, async fn(tx, evs) {
    let _ = ctrl.storage.delete_in_tx(
      tx,
      "M17Emp2",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("fe2")),
      evs,
    )
    let _ = ctrl.storage.create_in_tx(
      tx,
      "M17Emp2",
      Map([
        ("id", @driver.SqlValue::Text("fe2")),
        ("org", @driver.SqlValue::Text("o1")),
        ("active", @driver.SqlValue::Bool(false)),
        ("vip", @driver.SqlValue::Bool(false)),
      ]),
      evs,
    )
  })
  assert_eq(
    ctrl.get_global_value(m17_seq_marker_key("M17ActiveEmp2", "aseq", "fe2")),
    Some(@driver.SqlValue::Null),
  )
  assert_eq(
    ctrl.get_global_value(m17_seq_marker_key("M17VipFPerson", "fpseq", "fe2")),
    Some(@driver.SqlValue::Null),
  )
  assert_tx_fails(
    driver,
    ctrl.storage,
    sched,
    label="T3-1e M17VipFPerson Tx3 manual enter",
    async fn(tx, evs) {
      let _ = ctrl.storage.update_in_tx(
        tx,
        "M17Emp2",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("fe2")),
        Map([
          ("active", @driver.SqlValue::Bool(true)),
          ("vip", @driver.SqlValue::Bool(true)),
          ("fpseq", @driver.SqlValue::Int(fe2_fpseq)),
        ]),
        evs,
      )
    },
  )
  // Leave & unmodified re-entry on synthetic-base FilteredEntity-over-MergedEntity preserves fpseq & aseq!
  let _ = ctrl.update_fact(
    "M17Emp2",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("fe1")),
    Map([("active", @driver.SqlValue::Bool(false))]),
  )
  let _ = ctrl.update_fact(
    "M17Emp2",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("fe1")),
    Map([("active", @driver.SqlValue::Bool(true))]),
  )
  let fe1_re = ctrl
    .find_one(
      "M17Emp2",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("fe1")),
    )
    .unwrap()
  assert_eq(fe1_re.get("aseq"), Some(@driver.SqlValue::Int(fe1_aseq)))
  assert_eq(fe1_re.get("fpseq"), Some(@driver.SqlValue::Int(fe1_fpseq)))

  // === 2. FilteredEntity-over-MergedEntity (M17VipPerson): setup() -> same-tx Delete + manual recreate MUST FAIL! ===
  assert_tx_fails(
    driver,
    ctrl.storage,
    sched,
    label="T3-2 M17VipPerson same-tx del+manual",
    async fn(tx, evs) {
      let _ = ctrl.storage.delete_in_tx(
        tx,
        "M17Ctr",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("c1")),
        evs,
      )
      let _ = ctrl.storage.create_in_tx(
        tx,
        "M17Ctr",
        Map([
          ("id", @driver.SqlValue::Text("c1")),
          ("org", @driver.SqlValue::Text("o1")),
          ("vip", @driver.SqlValue::Bool(true)),
          ("pseq", @driver.SqlValue::Int(c1_pseq)),
        ]),
        evs,
      )
    },
  )

  // === 3. FilteredEntity-over-MergedEntity: setup() -> Tx2 Delete + outside-view recreate -> Tx3 manual enter MUST FAIL! ===
  assert_tx_succeeds(driver, ctrl.storage, sched, async fn(tx, evs) {
    let _ = ctrl.storage.delete_in_tx(
      tx,
      "M17Emp",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("e2")),
      evs,
    )
    let _ = ctrl.storage.create_in_tx(
      tx,
      "M17Emp",
      Map([
        ("id", @driver.SqlValue::Text("e2")),
        ("org", @driver.SqlValue::Text("o1")),
        ("vip", @driver.SqlValue::Bool(false)),
      ]),
      evs,
    )
  })
  // e2 got fresh eseq=3 in Tx2, while its M17VipPerson pseq marker MUST be cleared (Null)!
  assert_eq(
    ctrl
    .find_one(
      "M17Emp",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("e2")),
    )
    .unwrap()
    .get("eseq"),
    Some(@driver.SqlValue::Int(3L)),
  )
  assert_eq(
    ctrl.get_global_value(m17_seq_marker_key("M17VipPerson", "pseq", "e2")),
    Some(@driver.SqlValue::Null),
  )
  // Tx3: enter M17VipPerson with old e2_pseq -> MUST FAIL!
  assert_tx_fails(
    driver,
    ctrl.storage,
    sched,
    label="T3-3a M17VipPerson Tx3 manual enter",
    async fn(tx, evs) {
      let _ = ctrl.storage.update_in_tx(
        tx,
        "M17Emp",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("e2")),
        Map([
          ("vip", @driver.SqlValue::Bool(true)),
          ("pseq", @driver.SqlValue::Int(e2_pseq)),
        ]),
        evs,
      )
    },
  )
  // And re-deleting e2 + same-tx manual eseq=3 MUST FAIL (proving fresh eseq=3 from Tx2 is protected too!)
  assert_tx_fails(
    driver,
    ctrl.storage,
    sched,
    label="T3-3b M17Emp re-del + manual eseq=3",
    async fn(tx, evs) {
      let _ = ctrl.storage.delete_in_tx(
        tx,
        "M17Emp",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("e2")),
        evs,
      )
      let _ = ctrl.storage.create_in_tx(
        tx,
        "M17Emp",
        Map([
          ("id", @driver.SqlValue::Text("e2")),
          ("org", @driver.SqlValue::Text("o1")),
          ("vip", @driver.SqlValue::Bool(false)),
          ("eseq", @driver.SqlValue::Int(3L)),
        ]),
        evs,
      )
    },
  )

  // === 4. FilteredEntity-over-MergedEntity: leave + unmodified re-entry preserves pseq, tamper fails ===
  let _ = ctrl.update_fact(
    "M17Ctr",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("c1")),
    Map([("vip", @driver.SqlValue::Bool(false))]),
  )
  let _ = ctrl.update_fact(
    "M17Ctr",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("c1")),
    Map([("vip", @driver.SqlValue::Bool(true))]),
  )
  assert_eq(
    ctrl
    .find_one(
      "M17Ctr",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("c1")),
    )
    .unwrap()
    .get("pseq"),
    Some(@driver.SqlValue::Int(c1_pseq)),
  )
  let _ = ctrl.update_fact(
    "M17Ctr",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("c1")),
    Map([("vip", @driver.SqlValue::Bool(false))]),
  )
  assert_tx_fails(
    driver,
    ctrl.storage,
    sched,
    label="T3-4 M17VipPerson tamper 999",
    async fn(tx, evs) {
      let _ = ctrl.storage.update_in_tx(
        tx,
        "M17Ctr",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("c1")),
        Map([
          ("vip", @driver.SqlValue::Bool(true)),
          ("pseq", @driver.SqlValue::Int(999L)),
        ]),
        evs,
      )
    },
  )

  // === 5. Runtime-created concrete input & FilteredEntity-over-MergedEntity: same-tx delete + empty recreate + subsequent protection ===
  let rt_emp = ctrl.create_fact(
    "M17Emp",
    Map([
      ("id", @driver.SqlValue::Text("e_rt")),
      ("org", @driver.SqlValue::Text("o1")),
      ("vip", @driver.SqlValue::Bool(true)),
    ]),
  )
  let rt_id = rt_emp.id().unwrap()
  let rt_loaded = ctrl
    .find_one(
      "M17Emp",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rt_id)),
    )
    .unwrap()
  assert_eq(rt_loaded.get("eseq"), Some(@driver.SqlValue::Int(4L)))
  assert_eq(rt_loaded.get("pseq"), Some(@driver.SqlValue::Int(4L)))
  // Same-tx delete + empty recreate -> allocates eseq=5, pseq=5 and is protected!
  assert_tx_succeeds(driver, ctrl.storage, sched, async fn(tx, evs) {
    let _ = ctrl.storage.delete_in_tx(
      tx,
      "M17Emp",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rt_id)),
      evs,
    )
    let _ = ctrl.storage.create_in_tx(
      tx,
      "M17Emp",
      Map([
        ("id", @driver.SqlValue::Text(rt_id)),
        ("org", @driver.SqlValue::Text("o1")),
        ("vip", @driver.SqlValue::Bool(true)),
      ]),
      evs,
    )
  })
  let rt_new = ctrl
    .find_one(
      "M17Emp",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rt_id)),
    )
    .unwrap()
  assert_eq(rt_new.get("eseq"), Some(@driver.SqlValue::Int(5L)))
  assert_eq(rt_new.get("pseq"), Some(@driver.SqlValue::Int(5L)))
  // Leave & re-enter preserves pseq=5; same-tx delete + empty + delete leaves zero markers!
  let _ = ctrl.update_fact(
    "M17Emp",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rt_id)),
    Map([("vip", @driver.SqlValue::Bool(false))]),
  )
  let _ = ctrl.update_fact(
    "M17Emp",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rt_id)),
    Map([("vip", @driver.SqlValue::Bool(true))]),
  )
  assert_eq(
    ctrl
    .find_one(
      "M17Emp",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rt_id)),
    )
    .unwrap()
    .get("pseq"),
    Some(@driver.SqlValue::Int(5L)),
  )
  assert_tx_succeeds(driver, ctrl.storage, sched, async fn(tx, evs) {
    let _ = ctrl.storage.delete_in_tx(
      tx,
      "M17Emp",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rt_id)),
      evs,
    )
    let _ = ctrl.storage.create_in_tx(
      tx,
      "M17Emp",
      Map([
        ("id", @driver.SqlValue::Text(rt_id)),
        ("org", @driver.SqlValue::Text("o1")),
        ("vip", @driver.SqlValue::Bool(true)),
      ]),
      evs,
    )
    let _ = ctrl.storage.delete_in_tx(
      tx,
      "M17Emp",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rt_id)),
      evs,
    )
  })
  assert_eq(
    ctrl.get_global_value(m17_seq_marker_key("M17Emp", "eseq", rt_id)),
    None,
  )
  assert_eq(
    ctrl.get_global_value(m17_seq_marker_key("M17VipPerson", "pseq", rt_id)),
    Some(@driver.SqlValue::Null),
  )

  // === 6. N-06 consistency on MergedEntity concrete input (M17Emp): schema=None and schema=Some behave identically ===
  let emp_n06_spec : @core.ScopedSequenceSpec = {
    name: "m17_emp_n06_seq",
    scope: [
      @core.ScopedSequenceScopeItem::ScalarScope(
        name="org",
        path="org",
        scalar_type=@core.ScalarType::String,
      ),
    ],
    initial_value: 1L,
    step: 1L,
    allow_manual_value: false,
    match_exp: None,
    initialize_from: None,
  }
  let h_emp_no_schema = @computations.ScopedSequenceHandle::new(
    "m17_emp_n06_no_schema",
    @runtime.ComputationTarget::Property(entity="M17Emp", property="eseq"),
    emp_n06_spec,
  )
  let h_emp_with_schema = @computations.ScopedSequenceHandle::new(
    "m17_emp_n06_with_schema",
    @runtime.ComputationTarget::Property(entity="M17Emp", property="eseq"),
    emp_n06_spec,
    schema=Some(schema),
  )
  let _ : Unit = @driver.with_transaction(driver, async fn(tx) {
    let ctx : @runtime.ComputationContext = {
      storage: ctrl.storage,
      tx,
      now_ms: 100L,
    }
    let _ = @runtime.ComputationHandle::compute_full(
      h_emp_no_schema,
      ctx,
      Some("e1"),
    )
    let _ = @runtime.ComputationHandle::compute_full(
      h_emp_with_schema,
      ctx,
      Some("e1"),
    )
    assert_eq(
      ctx.get_global_value("__axiom_seq_alloc__:m17_emp_n06_no_schema:e1"),
      None,
    )
    assert_eq(
      ctx.get_global_value("__axiom_seq_alloc__:m17_emp_n06_with_schema:e1"),
      None,
    )
  })
}

///|
async test "[Q04-C2-Q1] D-C15-01 MergedEntity concrete input & FilteredEntity-over-MergedEntity setup()+runtime ScopedSequence matrix on SQLite" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  verify_d_c15_01_merged_and_filtered_over_merged_matrix(db)
  db.close()
}

///|
async test "[Q04-C2-Q1] D-C15-01 MergedEntity concrete input & FilteredEntity-over-MergedEntity setup()+runtime ScopedSequence matrix on PostgreSQL" {
  @driver.with_isolated_pg_db("q04_c2_q1_d_c15_01_merged", async fn(pg) {
    verify_d_c15_01_merged_and_filtered_over_merged_matrix(pg)
  })
}
