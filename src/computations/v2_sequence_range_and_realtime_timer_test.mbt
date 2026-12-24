///|
/// ScopedSequence range reservation and RealTime timer contract test suite covering:
/// 1. `ScopedSequence` contiguous range reservation (`ReservedSequenceRange`,
///    `encode_scope_key`, `encode_scoped_sequence_key`,
///    `ScopedSequenceHandle::reserve_sequence_range_in_tx`,
///    `ScopedSequenceHandle::reserve_sequence_range`, and package-level
///    `reserve_sequence_range`) across SQLite and real PostgreSQL (`127.0.0.1:55439`):
///    - Canonical scope key normalization across empty scope, single-dim scalar/ref
///      (raw text, JSON object, canonical array), and multi-dim composite scopes
///    - Interleaved single-record creates & batch reservations sharing the exact same
///      counter key and `initialize_from` seeding (zero gaps, zero overlaps)
///    - Relation-hosted sequence, rollback atomicity, and strict rejection of invalid
///      `scope_key`, `count <= 0`, `step <= 0`, `Int64` overflow, and dynamic view hosts
///    - Real PostgreSQL `READ COMMITTED` dual-connection concurrent range reservation
/// 2. `RealTimeHandle` declarative `ctx.schedule_timer` lifecycle across SQLite and
///    real PostgreSQL (`127.0.0.1:55439`):
///    - Finite `next_recompute_time` -> `cancel=false` with strictly monotonic `generation_fence`
///    - Finite -> `None` transition -> `cancel=true` with incremented `generation_fence`
///    - `None` -> `None` / initial `None` -> zero spurious cancel requests
///    - `None` -> finite re-arm -> strictly higher `generation_fence`
///    - `Global`, `Entity` property, and `Relation` property hosts
///    - Transaction rollback atomicity of timer state & `generation_fence`
///    - Refused while nothing keeps the timers; no timer row when the application polls

///|
priv suberror V2M032TestAbort {
  IntentionalRollback
}

///|
priv struct V2RtTimerHookSpy {
  requests : Array[@runtime.TimerScheduleRequest]
  persist_prefix : String?
}

///|
fn V2RtTimerHookSpy::new(persist_prefix~ : String? = None) -> V2RtTimerHookSpy {
  { requests: [], persist_prefix, }
}

///|
fn V2RtTimerHookSpy::clear(self : V2RtTimerHookSpy) -> Unit {
  self.requests.clear()
}

///|
impl @runtime.RuntimeHook for V2RtTimerHookSpy with fn on_setup(
  _self,
  _storage,
  _driver,
) {
  ()
}

///|
impl @runtime.RuntimeHook for V2RtTimerHookSpy with fn before_commit(
  _self,
  _tx,
  _events,
) {
  ()
}

///|
impl @runtime.RuntimeHook for V2RtTimerHookSpy with fn after_commit(
  _self,
  _op,
  _events,
) {
  ()
}

///|
impl @runtime.RuntimeHook for V2RtTimerHookSpy with fn on_async_scheduled(
  _self,
  _ctx,
  _computation_id,
  _target,
  _host_id,
  _payload,
) {
  ()
}

///|
impl @runtime.RuntimeHook for V2RtTimerHookSpy with fn keeps_timers(_self) {
  true
}

///|
impl @runtime.RuntimeHook for V2RtTimerHookSpy with fn on_schedule_timer(
  self,
  _tx,
  ctx,
  request,
) {
  self.requests.push(request)
  match self.persist_prefix {
    Some(prefix) => {
      let status_str = if request.cancel { "cancelled" } else { "armed" }
      let encoded = status_str +
        "|due=" +
        request.due_at_ms.to_string() +
        "|gen=" +
        request.generation_fence.to_string() +
        "|rec=" +
        request.record_name +
        "|id=" +
        request.record_id
      ctx.set_internal_state(
        @kernel.Cap::mint(),
        Application(name=prefix + request.record_id),
        @driver.SqlValue::Text(encoded),
      )
    }
    None => ()
  }
}

///|
fn assert_seq_computation_failed(
  label : String,
  f : () -> Unit raise Error,
) -> Unit raise Error {
  let mut failed_with_comp = false
  f() catch {
    @runtime.RuntimeError::ComputationFailed(..) => failed_with_comp = true
    other =>
      fail(label + ": expected ComputationFailed, got " + other.to_string())
  }
  if !failed_with_comp {
    fail(label + ": expected ComputationFailed but succeeded")
  }
}

///|
async fn assert_seq_computation_failed_async(
  label : String,
  f : async () -> Unit,
) -> Unit raise Error {
  let mut failed_with_comp = false
  f() catch {
    @runtime.RuntimeError::ComputationFailed(..) => failed_with_comp = true
    other =>
      fail(label + ": expected ComputationFailed, got " + other.to_string())
  }
  if !failed_with_comp {
    fail(label + ": expected ComputationFailed but succeeded")
  }
}

///|
test "ReservedSequenceRange::values and encode_scoped_sequence_key across all scope types" {
  // 1. ReservedSequenceRange::values across positive, single, negative, and defensive zero counts
  let r1 : @computations.ReservedSequenceRange = {
    sequence_name: "inv_seq",
    scope_key: "[[\"tenant\",\"string\",\"M1\"]]",
    start: 100L,
    end: 120L,
    step: 5L,
    count: 5,
  }
  assert_eq(r1.values(), [100L, 105L, 110L, 115L, 120L])
  let r_single : @computations.ReservedSequenceRange = {
    sequence_name: "inv_seq",
    scope_key: "[]",
    start: 42L,
    end: 42L,
    step: 3L,
    count: 1,
  }
  assert_eq(r_single.values(), [42L])
  let r_neg : @computations.ReservedSequenceRange = {
    sequence_name: "neg_seq",
    scope_key: "[]",
    start: -10L,
    end: -4L,
    step: 3L,
    count: 3,
  }
  assert_eq(r_neg.values(), [-10L, -7L, -4L])
  let r_zero : @computations.ReservedSequenceRange = {
    sequence_name: "zero_seq",
    scope_key: "[]",
    start: 1L,
    end: 0L,
    step: 1L,
    count: 0,
  }
  assert_eq(r_zero.values(), [])

  // 2. Empty scope encoding
  let empty_spec = @core.ScopedSequenceSpec::new(name="global_seq", scope=[])
  assert_eq(@computations.encode_scoped_sequence_key(empty_spec, Map([])), "[]")

  // 3. All ScalarType variants + RefScope via encode_scoped_sequence_key and handle.encode_scope_key
  let all_types_spec = @core.ScopedSequenceSpec::new(name="all_types_seq", scope=[
    @core.ScopedSequenceScopeItem::ScalarScope(
      name="s_str",
      scalar_type=@core.ScalarType::String,
      path="s_str",
    ),
    @core.ScopedSequenceScopeItem::ScalarScope(
      name="s_id",
      scalar_type=@core.ScalarType::Id,
      path="s_id",
    ),
    @core.ScopedSequenceScopeItem::ScalarScope(
      name="s_int",
      scalar_type=@core.ScalarType::Int,
      path="s_int",
    ),
    @core.ScopedSequenceScopeItem::ScalarScope(
      name="s_ts",
      scalar_type=@core.ScalarType::Timestamp,
      path="s_ts",
    ),
    @core.ScopedSequenceScopeItem::ScalarScope(
      name="s_flt",
      scalar_type=@core.ScalarType::Float,
      path="s_flt",
    ),
    @core.ScopedSequenceScopeItem::ScalarScope(
      name="s_bool",
      scalar_type=@core.ScalarType::Boolean,
      path="s_bool",
    ),
    @core.ScopedSequenceScopeItem::ScalarScope(
      name="s_dec",
      scalar_type=@core.ScalarType::Decimal(precision=18, scale=2),
      path="s_dec",
    ),
    @core.ScopedSequenceScopeItem::ScalarScope(
      name="s_json",
      scalar_type=@core.ScalarType::Json,
      path="s_json",
    ),
    @core.ScopedSequenceScopeItem::ScalarScope(
      name="s_bytes",
      scalar_type=@core.ScalarType::Bytes,
      path="s_bytes",
    ),
    @core.ScopedSequenceScopeItem::RefScope(
      name="r_org",
      base_entity="Org",
      path="org",
    ),
  ])
  let handle = @computations.ScopedSequenceHandle::new(
    "AllTypes.seq",
    @runtime.ComputationTarget::Property(entity="AllTypes", property="seq"),
    all_types_spec,
  )
  let dec_val = @core.DecimalValue::from_string("12.50")
  let scope_map : Map[String, @driver.SqlValue] = Map([
    ("s_str", @driver.SqlValue::Text("acme")),
    ("s_id", @driver.SqlValue::Text("id-7")),
    ("s_int", @driver.SqlValue::Int(2026L)),
    ("s_ts", @driver.SqlValue::Int(1700000000000L)),
    ("s_flt", @driver.SqlValue::Float(-0.0)),
    ("s_bool", @driver.SqlValue::Bool(true)),
    ("s_dec", @driver.SqlValue::Decimal(dec_val)),
    ("s_json", @driver.SqlValue::Text("{\"b\":2,\"a\":1}")),
    ("s_bytes", @driver.SqlValue::Bytes(Bytes::from_array([b'\x0a', b'\xff']))),
    ("r_org", @driver.SqlValue::Text("org-99")),
  ])
  let k_pkg = @computations.encode_scoped_sequence_key(
    all_types_spec, scope_map,
  )
  let k_handle = handle.encode_scope_key(scope_map)
  assert_eq(k_pkg, k_handle)
  let expected_json = "[[\"s_str\",\"string\",\"acme\"],[\"s_id\",\"id\",\"id-7\"],[\"s_int\",\"int\",\"2026\"],[\"s_ts\",\"timestamp\",\"1700000000000\"],[\"s_flt\",\"float\",0],[\"s_bool\",\"boolean\",true],[\"s_dec\",\"decimal\",\"12.50\"],[\"s_json\",\"json\",{\"a\":1,\"b\":2}],[\"s_bytes\",\"bytes\",\"0aff\"],[\"r_org\",\"ref\",\"Org\",\"org-99\"]]"
  assert_eq(k_pkg, expected_json)

  // Missing or wrong-type scope dimension fails fast
  assert_seq_computation_failed("missing dimension", fn() raise {
    let _ = @computations.encode_scoped_sequence_key(
      all_types_spec,
      Map([("s_str", @driver.SqlValue::Text("acme"))]),
    )
  })
  assert_seq_computation_failed("wrong type for int", fn() raise {
    let bad = Map([
      ("s_str", @driver.SqlValue::Text("acme")),
      ("s_id", @driver.SqlValue::Text("id-7")),
      ("s_int", @driver.SqlValue::Text("not-an-int")),
      ("s_ts", @driver.SqlValue::Int(1L)),
      ("s_flt", @driver.SqlValue::Float(1.0)),
      ("s_bool", @driver.SqlValue::Bool(true)),
      ("s_dec", @driver.SqlValue::Decimal(dec_val)),
      ("s_json", @driver.SqlValue::Text("{}")),
      ("s_bytes", @driver.SqlValue::Bytes(Bytes::from_array([b'\x01']))),
      ("r_org", @driver.SqlValue::Text("org-99")),
    ])
    let _ = handle.encode_scope_key(bad)
  })
}

///|
async fn verify_m032_scoped_sequence_range_suite(
  driver : &@driver.DatabaseDriver,
) -> Unit raise Error {
  let org = @core.Entity::new("SrOrg", properties=[
    @core.Property::string("name"),
  ])
  let order = @core.Entity::new("SrOrder", properties=[
    @core.Property::string("code"),
  ])
  let order_org_rel = @core.Relation::new(
    name=Some("SrOrderOrg"),
    source="SrOrder",
    source_property="org",
    target="SrOrg",
    target_property="orders",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let legacy_inv = @core.Entity::new("SrLegacyInv", properties=[
    @core.Property::string("legacy_tenant"),
    @core.Property::int("legacy_num", nullable=true),
    @core.Property::string("legacy_status"),
  ])

  let single_ref_spec = @core.ScopedSequenceSpec::new(
    name="sr_org_seq",
    scope=[
      @core.ScopedSequenceScopeItem::RefScope(
        name="org",
        base_entity="SrOrg",
        path="order.org",
      ),
    ],
    initial_value=100L,
    step=5L,
  )
  let seeded_spec = @core.ScopedSequenceSpec::new(
    name="sr_seeded_seq",
    scope=[
      @core.ScopedSequenceScopeItem::ScalarScope(
        name="tenant",
        scalar_type=@core.ScalarType::String,
        path="tenant",
      ),
    ],
    initial_value=10L,
    step=2L,
    initialize_from=Some({
      record_name: "SrLegacyInv",
      value_path: "legacy_num",
      scope_paths: [("tenant", "legacy_tenant")],
      match_exp: Some(
        @core.BoolExp::atom(
          "legacy_status",
          @core.MatchOp::eq(Json::string("final")),
        ),
      ),
    }),
  )
  let composite_spec = @core.ScopedSequenceSpec::new(
    name="sr_composite_seq",
    scope=[
      @core.ScopedSequenceScopeItem::RefScope(
        name="org",
        base_entity="SrOrg",
        path="order.org",
      ),
      @core.ScopedSequenceScopeItem::ScalarScope(
        name="tenant",
        scalar_type=@core.ScalarType::String,
        path="tenant",
      ),
      @core.ScopedSequenceScopeItem::ScalarScope(
        name="year",
        scalar_type=@core.ScalarType::Int,
        path="fiscal_year",
      ),
      @core.ScopedSequenceScopeItem::ScalarScope(
        name="rush",
        scalar_type=@core.ScalarType::Boolean,
        path="rush",
      ),
    ],
    initial_value=1L,
    step=1L,
  )
  let rel_seq_spec = @core.ScopedSequenceSpec::new(
    name="sr_org_tag_seq",
    scope=[
      @core.ScopedSequenceScopeItem::RefScope(
        name="org",
        base_entity="SrOrg",
        path="source",
      ),
    ],
    initial_value=-10L,
    step=3L,
  )

  let invoice = @core.Entity::new("SrInvoice", properties=[
    @core.Property::string("tenant"),
    @core.Property::int("fiscal_year"),
    @core.Property::boolean("rush"),
    @core.Property::int(
      "org_seq",
      nullable=true,
      computation=Some(@core.ComputationSpec::ScopedSequence(single_ref_spec)),
    ),
    @core.Property::int(
      "seeded_seq",
      nullable=true,
      computation=Some(@core.ComputationSpec::ScopedSequence(seeded_spec)),
    ),
    @core.Property::int(
      "comp_seq",
      nullable=true,
      computation=Some(@core.ComputationSpec::ScopedSequence(composite_spec)),
    ),
  ])
  let filtered_inv = @core.Entity::filtered(
    "SrRushInvoice",
    base_entity="SrInvoice",
    match_exp=@core.BoolExp::atom(
      "rush",
      @core.MatchOp::eq(Json::boolean(true)),
    ),
  )
  let inv_order_rel = @core.Relation::new(
    name=Some("SrInvoiceOrder"),
    source="SrInvoice",
    source_property="order",
    target="SrOrder",
    target_property="invoices",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let tag = @core.Entity::new("SrTag", properties=[
    @core.Property::string("label"),
  ])
  let org_tag_rel = @core.Relation::new(
    name=Some("SrOrgTag"),
    source="SrOrg",
    source_property="tags",
    target="SrTag",
    target_property="orgs",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::int(
        "link_seq",
        nullable=true,
        computation=Some(@core.ComputationSpec::ScopedSequence(rel_seq_spec)),
      ),
    ],
  )

  let k_scope = @core.ScopedSequenceScopeItem::ScalarScope(
    name="k",
    scalar_type=@core.ScalarType::String,
    path="k",
  )
  let mul_overflow_spec = @core.ScopedSequenceSpec::new(
    name="sr_mul_overflow",
    scope=[k_scope],
    initial_value=1L,
    step=5000000000000000000L,
  )
  let add_overflow_spec = @core.ScopedSequenceSpec::new(
    name="sr_add_overflow",
    scope=[k_scope],
    initial_value=9223372036854775800L,
    step=5L,
  )
  let int_scope_spec = @core.ScopedSequenceSpec::new(name="sr_int_scope", scope=[
    @core.ScopedSequenceScopeItem::ScalarScope(
      name="year",
      scalar_type=@core.ScalarType::Int,
      path="year",
    ),
  ])
  let bool_scope_spec = @core.ScopedSequenceSpec::new(name="sr_bool_scope", scope=[
    @core.ScopedSequenceScopeItem::ScalarScope(
      name="flag",
      scalar_type=@core.ScalarType::Boolean,
      path="flag",
    ),
  ])
  let bytes_scope_spec = @core.ScopedSequenceSpec::new(name="sr_bytes_scope", scope=[
    @core.ScopedSequenceScopeItem::ScalarScope(
      name="bin",
      scalar_type=@core.ScalarType::Bytes,
      path="bin",
    ),
  ])
  let float_scope_spec = @core.ScopedSequenceSpec::new(name="sr_float_scope", scope=[
    @core.ScopedSequenceScopeItem::ScalarScope(
      name="ratio",
      scalar_type=@core.ScalarType::Float,
      path="ratio",
    ),
  ])
  let dec_scope_spec = @core.ScopedSequenceSpec::new(name="sr_dec_scope", scope=[
    @core.ScopedSequenceScopeItem::ScalarScope(
      name="rate",
      scalar_type=@core.ScalarType::Decimal(precision=10, scale=2),
      path="rate",
    ),
  ])
  let json_scope_spec = @core.ScopedSequenceSpec::new(name="sr_json_scope", scope=[
    @core.ScopedSequenceScopeItem::ScalarScope(
      name="meta",
      scalar_type=@core.ScalarType::Json,
      path="meta",
    ),
  ])
  let ts_scope_spec = @core.ScopedSequenceSpec::new(name="sr_ts_scope", scope=[
    @core.ScopedSequenceScopeItem::ScalarScope(
      name="at_ms",
      scalar_type=@core.ScalarType::Timestamp,
      path="at_ms",
    ),
  ])
  let max_bound_spec = @core.ScopedSequenceSpec::new(
    name="sr_max_bound",
    scope=[k_scope],
    initial_value=9223372036854775807L,
    step=1L,
  )
  let misc = @core.Entity::new(
    "SrMisc",
    properties=[
      @core.Property::string("k"),
      @core.Property::int("year"),
      @core.Property::boolean("flag"),
      @core.Property::bytes("bin"),
      @core.Property::float("ratio"),
      @core.Property::decimal("rate", precision=10, scale=2),
      @core.Property::json("meta"),
      @core.Property::timestamp("at_ms"),
      ..[
        mul_overflow_spec, add_overflow_spec, int_scope_spec, bool_scope_spec, bytes_scope_spec,
        float_scope_spec, dec_scope_spec, json_scope_spec, ts_scope_spec, max_bound_spec,
      ].map(fn(spec) {
        @core.Property::int(
          spec.name,
          nullable=true,
          computation=Some(@core.ComputationSpec::ScopedSequence(spec)),
        )
      }),
    ],
  )
  let schema = @core.Schema::new(
    entities=[org, order, legacy_inv, invoice, filtered_inv, tag, misc],
    relations=[order_org_rel, inv_order_rel, org_tag_rel],
  )
  let ctrl = @runtime.Controller::new(schema, driver)
  @computations.register_builtin_computations_on_controller(ctrl)
  ctrl.setup()

  // Seed legacy data before any SrInvoice or reservation touches sr_seeded_seq
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "SrLegacyInv",
      Map([
        ("legacy_tenant", @driver.SqlValue::Text("T-batch")),
        ("legacy_num", @driver.SqlValue::Int(50L)),
        ("legacy_status", @driver.SqlValue::Text("final")),
      ]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "SrLegacyInv",
      Map([
        ("legacy_tenant", @driver.SqlValue::Text("T-batch")),
        ("legacy_num", @driver.SqlValue::Int(999L)),
        ("legacy_status", @driver.SqlValue::Text("draft")),
      ]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "SrLegacyInv",
      Map([
        ("legacy_tenant", @driver.SqlValue::Text("T-single")),
        ("legacy_num", @driver.SqlValue::Int(40L)),
        ("legacy_status", @driver.SqlValue::Text("final")),
      ]),
    )

  let org1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("SrOrg", Map([("name", @driver.SqlValue::Text("Org1"))]))
  let org2 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("SrOrg", Map([("name", @driver.SqlValue::Text("Org2"))]))
  let org1_id = org1.id().unwrap()
  let org2_id = org2.id().unwrap()
  let ord1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "SrOrder",
      Map([
        ("code", @driver.SqlValue::Text("ORD-1")),
        ("org", @driver.SqlValue::Text(org1_id)),
      ]),
    )
  let ord2 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "SrOrder",
      Map([
        ("code", @driver.SqlValue::Text("ORD-2")),
        ("org", @driver.SqlValue::Text(org2_id)),
      ]),
    )
  let ord1_id = ord1.id().unwrap()
  let ord2_id = ord2.id().unwrap()

  // --- A. A sequence the schema does not declare gives no number and leaves no counter ---
  let undeclared_spec = @core.ScopedSequenceSpec::new(
    name="sr_undeclared",
    scope=[k_scope],
    initial_value=1L,
    step=1L,
  )
  assert_seq_computation_failed_async("reject undeclared sequence", async fn() {
    let _ = @computations.reserve_sequence_range(ctrl, undeclared_spec, "x", 3)
  })
  assert_eq(
    driver
    .query(
      "SELECT \"key\" FROM \"_RealDictionary_\" WHERE \"key\" LIKE '%sr_undeclared%'",
      [],
    )
    .length(),
    0,
  )

  // --- B. Single-dim RefScope (`order.org`) + ScalarScope (`initialize_from`) interleaved ---
  // Batch reserve FIRST on T-batch (must seed from 50 -> [52, 54, 56])
  let seed_batch_first = @computations.reserve_sequence_range(
    ctrl, seeded_spec, "T-batch", 3,
  )
  assert_eq(seed_batch_first.values(), [52L, 54L, 56L])
  assert_eq(seed_batch_first.scope_key, "[[\"tenant\",\"string\",\"T-batch\"]]")

  // Single create on org1 + T-batch:
  //   org_seq -> 100 (initial)
  //   seeded_seq -> 58 (immediately continues after batch [52, 54, 56]!)
  //   comp_seq -> 1
  let inv1_raw = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "SrInvoice",
      Map([
        ("order", @driver.SqlValue::Text(ord1_id)),
        ("tenant", @driver.SqlValue::Text("T-batch")),
        ("fiscal_year", @driver.SqlValue::Int(2026L)),
        ("rush", @driver.SqlValue::Bool(true)),
      ]),
    )
  let inv1 = ctrl
    .find_one(
      "SrInvoice",
      @storage.MatchExp::Eq(
        "id",
        @driver.SqlValue::Text(inv1_raw.id().unwrap()),
      ),
    )
    .unwrap()
  assert_eq(inv1.get("org_seq"), Some(@driver.SqlValue::Int(100L)))
  assert_eq(inv1.get("seeded_seq"), Some(@driver.SqlValue::Int(58L)))
  assert_eq(inv1.get("comp_seq"), Some(@driver.SqlValue::Int(1L)))

  // Batch reserve on org1 via raw text ID -> [105, 110, 115]
  let org_r1 = @computations.reserve_sequence_range(
    ctrl, single_ref_spec, org1_id, 3,
  )
  assert_eq(org_r1.values(), [105L, 110L, 115L])
  assert_eq(
    org_r1.scope_key,
    "[[\"org\",\"ref\",\"SrOrg\",\"" + org1_id + "\"]]",
  )

  // Single create on org1 + T-single (single create seeds T-single from 40 -> 42!):
  //   org_seq -> 120 (continues after [105, 110, 115]!)
  //   seeded_seq -> 42
  let inv2_raw = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "SrInvoice",
      Map([
        ("order", @driver.SqlValue::Text(ord1_id)),
        ("tenant", @driver.SqlValue::Text("T-single")),
        ("fiscal_year", @driver.SqlValue::Int(2026L)),
        ("rush", @driver.SqlValue::Bool(true)),
      ]),
    )
  let inv2 = ctrl
    .find_one(
      "SrInvoice",
      @storage.MatchExp::Eq(
        "id",
        @driver.SqlValue::Text(inv2_raw.id().unwrap()),
      ),
    )
    .unwrap()
  assert_eq(inv2.get("org_seq"), Some(@driver.SqlValue::Int(120L)))
  assert_eq(inv2.get("seeded_seq"), Some(@driver.SqlValue::Int(42L)))

  // Batch reserve on T-single via JSON object -> continues after 42 -> [44, 46, 48]
  let seed_single_then_batch = @computations.reserve_sequence_range(
    ctrl, seeded_spec, "{\"tenant\":\"T-single\"}", 3,
  )
  assert_eq(seed_single_then_batch.values(), [44L, 46L, 48L])

  // Handle-level standalone `reserve_sequence_range` with embedded `{id}` JSON object -> [125, 130]
  let ref_handle = @computations.ScopedSequenceHandle::new(
    "SrInvoice.org_seq",
    @runtime.ComputationTarget::Property(entity="SrInvoice", property="org_seq"),
    single_ref_spec,
    schema=Some(schema),
  )
  let org_r2 = ref_handle.reserve_sequence_range(
    ctrl.storage(@kernel.Cap::mint()),
    driver,
    "{\"org\":{\"id\":\"" + org1_id + "\"}}",
    2,
  )
  assert_eq(org_r2.values(), [125L, 130L])

  // Handle-level `reserve_sequence_range_in_tx` with canonical encoded scope key -> [135, 140]
  let canonical_org1 = ref_handle.encode_scope_key(
    Map([("org", @driver.SqlValue::Text(org1_id))]),
  )
  let org_r3 = @driver.with_transaction(@kernel.Cap::mint(), driver, async fn(
    tx,
  ) {
    let ctx = @runtime.ComputationContext::new(
      @kernel.Cap::mint(),
      storage=ctrl.storage(@kernel.Cap::mint()),
      tx~,
      now_ms=ctrl.now_ms(),
      active_owner=@runtime.ComputationOwner::of_sequence(
        schema, single_ref_spec,
      ),
    )
    ref_handle.reserve_sequence_range_in_tx(ctx, canonical_org1, 2)
  })
  assert_eq(org_r3.values(), [135L, 140L])

  // Next single create on org1 -> 145; org2 stays completely isolated -> 100!
  let inv3_raw = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "SrInvoice",
      Map([
        ("order", @driver.SqlValue::Text(ord1_id)),
        ("tenant", @driver.SqlValue::Text("T-single")),
        ("fiscal_year", @driver.SqlValue::Int(2026L)),
        ("rush", @driver.SqlValue::Bool(true)),
      ]),
    )
  let inv3 = ctrl
    .find_one(
      "SrInvoice",
      @storage.MatchExp::Eq(
        "id",
        @driver.SqlValue::Text(inv3_raw.id().unwrap()),
      ),
    )
    .unwrap()
  assert_eq(inv3.get("org_seq"), Some(@driver.SqlValue::Int(145L)))
  assert_eq(inv3.get("seeded_seq"), Some(@driver.SqlValue::Int(50L)))

  let inv_org2_raw = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "SrInvoice",
      Map([
        ("order", @driver.SqlValue::Text(ord2_id)),
        ("tenant", @driver.SqlValue::Text("T-other")),
        ("fiscal_year", @driver.SqlValue::Int(2026L)),
        ("rush", @driver.SqlValue::Bool(false)),
      ]),
    )
  let inv_org2 = ctrl
    .find_one(
      "SrInvoice",
      @storage.MatchExp::Eq(
        "id",
        @driver.SqlValue::Text(inv_org2_raw.id().unwrap()),
      ),
    )
    .unwrap()
  assert_eq(inv_org2.get("org_seq"), Some(@driver.SqlValue::Int(100L)))
  assert_eq(inv_org2.get("seeded_seq"), Some(@driver.SqlValue::Int(10L)))

  // --- C. Multi-dimensional composite scope (shuffled JSON object & canonical array) ---
  // inv1 already took comp_seq=1 for (org1, T-batch, 2026, true)
  let comp_json_shuffled = "{\"rush\":true,\"year\":2026,\"tenant\":\"T-batch\",\"org\":\"" +
    org1_id +
    "\"}"
  let comp_r1 = @computations.reserve_sequence_range(
    ctrl, composite_spec, comp_json_shuffled, 3,
  )
  assert_eq(comp_r1.values(), [2L, 3L, 4L])

  let comp_canonical = @computations.encode_scoped_sequence_key(
    composite_spec,
    Map([
      ("org", @driver.SqlValue::Text(org1_id)),
      ("tenant", @driver.SqlValue::Text("T-batch")),
      ("year", @driver.SqlValue::Int(2026L)),
      ("rush", @driver.SqlValue::Bool(true)),
    ]),
  )
  assert_eq(comp_r1.scope_key, comp_canonical)
  let comp_r2 = @computations.reserve_sequence_range(
    ctrl, composite_spec, comp_canonical, 2,
  )
  assert_eq(comp_r2.values(), [5L, 6L])

  let inv4_raw = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "SrInvoice",
      Map([
        ("order", @driver.SqlValue::Text(ord1_id)),
        ("tenant", @driver.SqlValue::Text("T-batch")),
        ("fiscal_year", @driver.SqlValue::Int(2026L)),
        ("rush", @driver.SqlValue::Bool(true)),
      ]),
    )
  let inv4 = ctrl
    .find_one(
      "SrInvoice",
      @storage.MatchExp::Eq(
        "id",
        @driver.SqlValue::Text(inv4_raw.id().unwrap()),
      ),
    )
    .unwrap()
  assert_eq(inv4.get("comp_seq"), Some(@driver.SqlValue::Int(7L)))

  // Different rush=false tuple is isolated and starts at 1
  let comp_other = @computations.reserve_sequence_range(
    ctrl,
    composite_spec,
    "{\"org\":\"" +
    org1_id +
    "\",\"tenant\":\"T-batch\",\"year\":2026,\"rush\":false}",
    2,
  )
  assert_eq(comp_other.values(), [1L, 2L])

  // --- D. Relation-hosted sequence (negative initial_value=-10, step=3) ---
  let tag1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("SrTag", Map([("label", @driver.SqlValue::Text("T1"))]))
  let tag2 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("SrTag", Map([("label", @driver.SqlValue::Text("T2"))]))
  let link1_raw = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation("SrOrgTag", org1_id, tag1.id().unwrap())
  let link1 = ctrl
    .storage(@kernel.Cap::mint())
    .find_relation_by_id(driver, "SrOrgTag", link1_raw.id().unwrap())
    .unwrap()
  assert_eq(link1.get("link_seq"), Some(@driver.SqlValue::Int(-10L)))
  let rel_r1 = @computations.reserve_sequence_range(
    ctrl, rel_seq_spec, org1_id, 3,
  )
  assert_eq(rel_r1.values(), [-7L, -4L, -1L])
  let link2_raw = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation("SrOrgTag", org1_id, tag2.id().unwrap())
  let link2 = ctrl
    .storage(@kernel.Cap::mint())
    .find_relation_by_id(driver, "SrOrgTag", link2_raw.id().unwrap())
    .unwrap()
  assert_eq(link2.get("link_seq"), Some(@driver.SqlValue::Int(2L)))

  // --- E. Atomic rollback of reserve_sequence_range_in_tx leaks ZERO numbers ---
  let mut aborted = false
  try {
    let _ : Unit = @driver.with_transaction(@kernel.Cap::mint(), driver, async fn(
      tx,
    ) {
      let ctx = @runtime.ComputationContext::new(
        @kernel.Cap::mint(),
        storage=ctrl.storage(@kernel.Cap::mint()),
        tx~,
        now_ms=ctrl.now_ms(),
        active_owner=@runtime.ComputationOwner::of_sequence(
          schema, single_ref_spec,
        ),
      )
      let rolled = ref_handle.reserve_sequence_range_in_tx(ctx, org1_id, 4)
      // Current counter for org1 was 150 (inv4 took 150); rolled back range would be [155, 160, 165, 170]
      assert_eq(rolled.values(), [155L, 160L, 165L, 170L])
      raise V2M032TestAbort::IntentionalRollback
    })
  } catch {
    V2M032TestAbort::IntentionalRollback => aborted = true
    other => fail("unexpected error on rollback test: " + other.to_string())
  }
  assert_true(aborted)
  // After rollback, next reservation starts right at 155!
  let after_rb = ref_handle.reserve_sequence_range(
    ctrl.storage(@kernel.Cap::mint()),
    driver,
    org1_id,
    2,
  )
  assert_eq(after_rb.values(), [155L, 160L])

  // --- F. Strict rejections: count <= 0, step <= 0, Int64 overflow, invalid scope_key, dynamic view ---
  for bad_count in [0, -1, -100] {
    assert_seq_computation_failed_async(
      "reject count=" + bad_count.to_string(),
      async fn() {
        let _ = @computations.reserve_sequence_range(
          ctrl, single_ref_spec, org1_id, bad_count,
        )
      },
    )
    assert_seq_computation_failed_async(
      "handle reject count=" + bad_count.to_string(),
      async fn() {
        let _ = ref_handle.reserve_sequence_range(
          ctrl.storage(@kernel.Cap::mint()),
          driver,
          org1_id,
          bad_count,
        )
      },
    )
  }

  let zero_step_spec = @core.ScopedSequenceSpec::new(
    name="sr_bad_step",
    scope=[],
    step=0L,
  )
  assert_seq_computation_failed_async("reject step=0", async fn() {
    let _ = @computations.reserve_sequence_range(ctrl, zero_step_spec, "", 1)
  })
  let empty_name_spec = @core.ScopedSequenceSpec::new(
    name="",
    scope=[],
    step=1L,
  )
  assert_seq_computation_failed_async("reject empty name", async fn() {
    let _ = @computations.reserve_sequence_range(ctrl, empty_name_spec, "", 1)
  })
  assert_seq_computation_failed_async("reject step*count overflow", async fn() {
    let _ = @computations.reserve_sequence_range(
      ctrl, mul_overflow_spec, "x", 2,
    )
  })
  try
    @computations.reserve_sequence_range(ctrl, add_overflow_spec, "x", 3)
  catch {
    @runtime.RuntimeError::SequenceExhausted(sequence~, scope~) => {
      assert_eq(sequence, add_overflow_spec.name)
      assert_true(scope.contains("\"x\""))
    }
    _ => fail("reject counter+delta overflow: another error")
  } noraise {
    _ => fail("reject counter+delta overflow: succeeded")
  }

  // Invalid single-dim and multi-dim scope_key cases
  // Valid raw/JSON scalar cases across all remaining ScalarTypes
  assert_eq(
    @computations.reserve_sequence_range(ctrl, int_scope_spec, "2026", 1).scope_key,
    "[[\"year\",\"int\",\"2026\"]]",
  )
  assert_eq(
    @computations.reserve_sequence_range(ctrl, bool_scope_spec, "true", 1).scope_key,
    "[[\"flag\",\"boolean\",true]]",
  )
  assert_eq(
    @computations.reserve_sequence_range(ctrl, bytes_scope_spec, "0AFF", 1).scope_key,
    "[[\"bin\",\"bytes\",\"0aff\"]]",
  )
  // Float -0.0 raw vs JSON object normalize to identical canonical key `0`
  let flt_r1 = @computations.reserve_sequence_range(
    ctrl, float_scope_spec, "-0.0", 2,
  )
  assert_eq(flt_r1.scope_key, "[[\"ratio\",\"float\",0]]")
  assert_eq(flt_r1.values(), [1L, 2L])
  let flt_r2 = @computations.reserve_sequence_range(
    ctrl, float_scope_spec, "{\"ratio\":0}", 1,
  )
  assert_eq(flt_r2.values(), [3L])
  // Decimal raw vs JSON object normalize identically
  let dec_r1 = @computations.reserve_sequence_range(
    ctrl, dec_scope_spec, "12.50", 2,
  )
  assert_eq(dec_r1.scope_key, "[[\"rate\",\"decimal\",\"12.50\"]]")
  assert_eq(dec_r1.values(), [1L, 2L])
  let dec_r2 = @computations.reserve_sequence_range(
    ctrl, dec_scope_spec, "{\"rate\":\"12.50\"}", 1,
  )
  assert_eq(dec_r2.values(), [3L])
  // Json raw vs wrapped JSON object canonicalize key ordering identically
  let js_r1 = @computations.reserve_sequence_range(
    ctrl, json_scope_spec, "{\"b\":2,\"a\":1}", 2,
  )
  assert_eq(js_r1.scope_key, "[[\"meta\",\"json\",{\"a\":1,\"b\":2}]]")
  assert_eq(js_r1.values(), [1L, 2L])
  let js_r2 = @computations.reserve_sequence_range(
    ctrl, json_scope_spec, "{\"meta\":{\"a\":1,\"b\":2}}", 1,
  )
  assert_eq(js_r2.values(), [3L])
  // Timestamp 64-bit exact integer
  let ts_r1 = @computations.reserve_sequence_range(
    ctrl, ts_scope_spec, "1700000000123", 1,
  )
  assert_eq(ts_r1.scope_key, "[[\"at_ms\",\"timestamp\",\"1700000000123\"]]")
  assert_eq(ts_r1.values(), [1L])
  // Exact Int64::max_value boundary: allocating max_value succeeds, subsequent +1 fails cleanly
  let max_r = @computations.reserve_sequence_range(ctrl, max_bound_spec, "x", 1)
  assert_eq(max_r.values(), [9223372036854775807L])
  try @computations.reserve_sequence_range(ctrl, max_bound_spec, "x", 1) catch {
    @runtime.RuntimeError::SequenceExhausted(..) => ()
    _ => fail("another error than the one for a sequence that is used up")
  } noraise {
    _ => fail("a number after the last there is")
  }
  // Invalid scalar / ref / multi-dim cases
  for
    bad_ref in [
      "", "[]", "[[\"wrong\",\"ref\",\"SrOrg\",\"o1\"]]", "[[\"org\",\"ref\",\"WrongEntity\",\"o1\"]]",
      "[[\"org\",\"ref\",\"SrOrg\",\"\"]]", "{\"wrong\":\"o1\"}", "{\"org\":\"\"}",
      "{\"org\":null}", "{\"org\":\"o1\",\"extra\":1}",
    ] {
    assert_seq_computation_failed_async("reject bad ref key " + bad_ref, async fn() {
      let _ = @computations.reserve_sequence_range(
        ctrl, single_ref_spec, bad_ref, 1,
      )
    })
  }
  for
    bad_int in [
      "", "[]", "abc", "12.5", "99999999999999999999999", "{\"year\":12.5}",
    ] {
    assert_seq_computation_failed_async("reject bad int key " + bad_int, async fn() {
      let _ = @computations.reserve_sequence_range(
        ctrl, int_scope_spec, bad_int, 1,
      )
    })
  }
  for bad_bool in ["", "yes", "1", "{\"flag\":1}"] {
    assert_seq_computation_failed_async("reject bad bool key " + bad_bool, async fn() {
      let _ = @computations.reserve_sequence_range(
        ctrl, bool_scope_spec, bad_bool, 1,
      )
    })
  }
  for bad_hex in ["", "abc", "zzzz"] {
    assert_seq_computation_failed_async("reject bad hex key " + bad_hex, async fn() {
      let _ = @computations.reserve_sequence_range(
        ctrl, bytes_scope_spec, bad_hex, 1,
      )
    })
  }
  for
    bad_multi in [
      "",
      "[]",
      "raw-text-not-allowed",
      "{\"org\":\"" + org1_id + "\",\"tenant\":\"T-batch\"}",
      "{\"org\":\"" +
      org1_id +
      "\",\"tenant\":\"T-batch\",\"year\":2026,\"rush\":true,\"extra\":9}",
      "[[\"tenant\",\"string\",\"T-batch\"],[\"org\",\"ref\",\"SrOrg\",\"" +
      org1_id +
      "\"],[\"year\",\"int\",\"2026\"],[\"rush\",\"boolean\",true]]",
    ] {
    assert_seq_computation_failed_async("reject bad multi key " + bad_multi, async fn() {
      let _ = @computations.reserve_sequence_range(
        ctrl, composite_spec, bad_multi, 1,
      )
    })
  }

  // Dynamic view host constructed without schema still rejected at reserve time via storage.table_map(@kernel.Cap::mint())
  let bad_view_handle = @computations.ScopedSequenceHandle::new(
    "SrRushInvoice.org_seq",
    @runtime.ComputationTarget::Property(
      entity="SrRushInvoice",
      property="org_seq",
    ),
    single_ref_spec,
  )
  assert_seq_computation_failed_async("reject dynamic view host on reserve", async fn() {
    let _ = bad_view_handle.reserve_sequence_range(
      ctrl.storage(@kernel.Cap::mint()),
      driver,
      org1_id,
      2,
    )
  })
}

///|
async test "ScopedSequence reserve_sequence_range contract (SQLite + PostgreSQL)" {
  let drv_sq : &@driver.DatabaseDriver = (
    @driver.SqliteDriver::open_memory() : &@driver.DatabaseDriver)
  verify_m032_scoped_sequence_range_suite(drv_sq)
  drv_sq.close()

  @driver.with_isolated_pg_db("v2_seq_range_contract", async fn(pg) {
    let drv_pg : &@driver.DatabaseDriver = (pg : &@driver.DatabaseDriver)
    verify_m032_scoped_sequence_range_suite(drv_pg)
  })
}

///|
async test "ScopedSequence reserve_sequence_range PG READ COMMITTED dual-connection concurrent zero-overlap" {
  @driver.with_isolated_pg_db("v2_seq_range_pg_conc", max_connections=8, async fn(
    pg_a,
  ) {
    let pg_b = @driver.PostgresDriver::open(pg_a.url(), max_connections=8)
    let drv_a : &@driver.DatabaseDriver = (pg_a : &@driver.DatabaseDriver)
    let drv_b : &@driver.DatabaseDriver = (pg_b : &@driver.DatabaseDriver)

    let spec = @core.ScopedSequenceSpec::new(
      name="conc_ticket_seq",
      scope=[
        @core.ScopedSequenceScopeItem::ScalarScope(
          name="merchant",
          scalar_type=@core.ScalarType::String,
          path="merchant",
        ),
      ],
      initial_value=100L,
      step=5L,
    )
    let ticket = @core.Entity::new("ConcTicket", properties=[
      @core.Property::string("merchant"),
      @core.Property::int(
        "ticket_no",
        nullable=true,
        computation=Some(@core.ComputationSpec::ScopedSequence(spec)),
      ),
    ])
    let schema = @core.Schema::new(entities=[ticket])
    let ctrl_a = @runtime.Controller::new(schema, drv_a)
    let ctrl_b = @runtime.Controller::new(schema, drv_b)
    @computations.register_builtin_computations_on_controller(ctrl_a)
    @computations.register_builtin_computations_on_controller(ctrl_b)
    ctrl_a.setup()

    // 8 concurrent callers across 2 independent PostgresDriver pools on a brand-new scope
    let counts : Array[Int32] = [3, 5, 2, 4, 6, 3, 4, 5]
    let collected : Array[@computations.ReservedSequenceRange] = []
    @async.with_task_group(fn(group) {
      for i = 0; i < counts.length(); i = i + 1 {
        let idx = i
        let c = counts[idx]
        let ctrl_ref = if idx % 2 == 0 { ctrl_a } else { ctrl_b }
        let key_variant = if idx % 3 == 0 {
          "M-CONC"
        } else if idx % 3 == 1 {
          "{\"merchant\":\"M-CONC\"}"
        } else {
          "[[\"merchant\",\"string\",\"M-CONC\"]]"
        }
        group.spawn_bg(async fn() {
          let r = @computations.reserve_sequence_range(
            ctrl_ref, spec, key_variant, c,
          )
          collected.push(r)
        })
      }
    })

    drv_b.close()

    assert_eq(collected.length(), counts.length())
    let seen : Map[Int64, Bool] = Map([])
    let mut total_values : Int32 = 0
    for r in collected {
      assert_eq(r.sequence_name, "conc_ticket_seq")
      assert_eq(r.scope_key, "[[\"merchant\",\"string\",\"M-CONC\"]]")
      assert_eq(r.step, 5L)
      assert_eq(r.end, r.start + r.step * (r.count.to_int64() - 1L))
      let vals = r.values()
      assert_eq(vals.length(), r.count)
      for v in vals {
        if seen.contains(v) {
          fail(
            "duplicate sequence value across concurrent reservations: " +
            v.to_string(),
          )
        }
        seen.set(v, true)
        total_values = total_values + 1
      }
    }
    assert_eq(total_values, 32)
    // Every value in [100, 105, ..., 100 + 5*31 = 255] must appear exactly once!
    for i = 0; i < 32; i = i + 1 {
      let expected = 100L + 5L * i.to_int64()
      assert_true(seen.contains(expected))
    }
    // Single create right after concurrent reservations continues cleanly at 260!
    let created_raw = ctrl_a
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "ConcTicket",
        Map([("merchant", @driver.SqlValue::Text("M-CONC"))]),
      )
    let created = ctrl_a
      .find_one(
        "ConcTicket",
        @storage.MatchExp::Eq(
          "id",
          @driver.SqlValue::Text(created_raw.id().unwrap()),
        ),
      )
      .unwrap()
    assert_eq(created.get("ticket_no"), Some(@driver.SqlValue::Int(260L)))
  })
}

///|
/// The request a computation makes for its unnamed timer on `host_id`.
fn rt2_timer_request(
  computation_id : String,
  record_name : String,
  host_id : String?,
  due_at_ms~ : Int64,
  generation_fence~ : Int64,
  cancel~ : Bool,
) -> @runtime.TimerScheduleRequest {
  @runtime.TimerScheduleRequest::new(
    computation_id~,
    trigger_key=@storage.ComputationTimer::{
      computation_id,
      name: None,
      host_id,
    }.key(),
    record_name~,
    record_id=host_id.unwrap_or("__global__"),
    due_at_ms~,
    generation_fence~,
    cancel~,
  )
}

///|
async fn verify_m032_realtime_schedule_timer_suite(
  driver : &@driver.DatabaseDriver,
) -> Unit raise Error {
  let user = @core.Entity::new("Rt2User", properties=[
    @core.Property::string("name"),
  ])
  let config_item = @core.Entity::new("Rt2Config", properties=[
    @core.Property::int("grace_ms"),
  ])
  let task = @core.Entity::new("Rt2Task", properties=[
    @core.Property::string("title"),
    @core.Property::int("deadline_ms"),
    @core.Property::boolean(
      "is_expired",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::RealTime({
          data_deps: [
            @core.DataDepSpec::new(
              "grace",
              @core.DataDepKind::DictionaryDep(dictionary_name="rt2_grace_ms"),
            ),
          ],
          attribute_query: ["deadline_ms"],
          callback_name: "rt2_task_expired",
          next_recompute_name: Some("rt2_task_next"),
        }),
      ),
    ),
  ])
  let rel_lease = @core.Relation::new(
    name=Some("Rt2UserTaskLease"),
    source="Rt2User",
    source_property="leases",
    target="Rt2Task",
    target_property="lessees",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::int("lease_until_ms"),
      @core.Property::boolean(
        "lease_expired",
        nullable=true,
        computation=Some(
          @core.ComputationSpec::RealTime({
            data_deps: [],
            attribute_query: ["lease_until_ms"],
            callback_name: "rt2_lease_expired",
            next_recompute_name: Some("rt2_lease_next"),
          }),
        ),
      ),
    ],
  )
  let d_grace = @core.RealDictionary::new(
    "rt2_grace_ms",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Summation(
        @core.SummationSpec::new(
          record_name="Rt2Config",
          value_field="grace_ms",
        ),
      ),
    ),
  )
  let d_global_bucket = @core.RealDictionary::new(
    "rt2_global_bucket",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::RealTime({
        data_deps: [
          @core.DataDepSpec::new(
            "grace",
            @core.DataDepKind::DictionaryDep(dictionary_name="rt2_grace_ms"),
          ),
        ],
        attribute_query: [],
        callback_name: "rt2_global_val",
        next_recompute_name: Some("rt2_global_next"),
      }),
    ),
  )
  let abort_ix = @core.Interaction::new(
    name="Rt2AbortUpdate",
    action=@core.Action::new("rt2AbortUpdate", kind=@core.ActionKind::Update),
  )

  let schema = @core.Schema::new(
    entities=[user, config_item, task],
    relations=[rel_lease],
    dictionaries=[d_grace, d_global_bucket],
    interactions=[abort_ix],
  )

  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_realtime_value("rt2_task_expired", fn(_ctx, now_ms, deps) {
    let grace = tf_sql_int(deps.get_value("grace"))
    let deadline = match deps.host_record() {
      Some(h) => tf_sql_int(h.get("deadline_ms"))
      None => 0L
    }
    @driver.SqlValue::Bool(now_ms >= deadline + grace)
  })
  cbs.register_realtime_next("rt2_task_next", fn(_ctx, now_ms, deps) {
    let grace = tf_sql_int(deps.get_value("grace"))
    let deadline = match deps.host_record() {
      Some(h) => tf_sql_int(h.get("deadline_ms"))
      None => 0L
    }
    let threshold = deadline + grace
    if now_ms < threshold {
      Some(threshold)
    } else {
      None
    }
  })
  cbs.register_realtime_value("rt2_lease_expired", fn(_ctx, now_ms, deps) {
    let until_ms = match deps.host_record() {
      Some(h) => tf_sql_int(h.get("lease_until_ms"))
      None => 0L
    }
    @driver.SqlValue::Bool(now_ms >= until_ms)
  })
  cbs.register_realtime_next("rt2_lease_next", fn(_ctx, now_ms, deps) {
    let until_ms = match deps.host_record() {
      Some(h) => tf_sql_int(h.get("lease_until_ms"))
      None => 0L
    }
    if now_ms < until_ms {
      Some(until_ms)
    } else {
      None
    }
  })
  cbs.register_realtime_value("rt2_global_val", fn(_ctx, now_ms, deps) {
    let grace = tf_sql_int(deps.get_value("grace"))
    @driver.SqlValue::Int(now_ms / 1000L + grace)
  })
  cbs.register_realtime_next("rt2_global_next", fn(_ctx, now_ms, _deps) {
    let next_boundary = (now_ms / 1000L + 1L) * 1000L
    if next_boundary <= 3000L {
      Some(next_boundary)
    } else {
      None
    }
  })

  let clock = @runtime.ManualClock::new(initial_ms=1000L)
  let hook = V2RtTimerHookSpy::new(persist_prefix=Some("timer:"))
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    clock~,
    registry=@computations.builtin_computation_registry(
      schema,
      callbacks=Some(cbs),
    ),
  )
  ctrl.register_hook(hook)
  let abort_task_id : Array[String] = [""]
  ctrl.register_action("Rt2AbortUpdate", async fn(wctx, _ictx) {
    let _ = wctx.update_fact(
      "Rt2Task",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(abort_task_id[0])),
      Map([("deadline_ms", @driver.SqlValue::Int(12000L))]),
    )
    raise @runtime.RuntimeError::ActionFailed(
      interaction="Rt2AbortUpdate",
      message="forced abort after RealTime timer schedule",
    )
  })

  // 1. Global host lifecycle: setup() at t=1000 -> due=2000, gen=1, cancel=false
  ctrl.setup()
  assert_eq(hook.requests.length(), 1)
  assert_eq(
    hook.requests[0],
    rt2_timer_request(
      "global:rt2_global_bucket",
      "rt2_global_bucket",
      None,
      due_at_ms=2000L,
      generation_fence=1L,
      cancel=false,
    ),
  )

  // Not due yet at t=1500 -> zero timer events
  hook.clear()
  clock.set(1500L)
  let _ = ctrl.recompute_time_dependent()
  assert_eq(hook.requests.length(), 0)

  // Due at t=2000 -> due=3000, gen=2, cancel=false
  clock.set(2000L)
  let _ = ctrl.recompute_time_dependent()
  assert_eq(hook.requests.length(), 1)
  assert_eq(
    hook.requests[0],
    rt2_timer_request(
      "global:rt2_global_bucket",
      "rt2_global_bucket",
      None,
      due_at_ms=3000L,
      generation_fence=2L,
      cancel=false,
    ),
  )

  // Due at t=3000 -> next becomes None -> cancel=true, gen=3, due_at_ms=now_ms=3000
  hook.clear()
  clock.set(3000L)
  let _ = ctrl.recompute_time_dependent()
  assert_eq(hook.requests.length(), 1)
  assert_eq(
    hook.requests[0],
    rt2_timer_request(
      "global:rt2_global_bucket",
      "rt2_global_bucket",
      None,
      due_at_ms=3000L,
      generation_fence=3L,
      cancel=true,
    ),
  )

  // Subsequent tick at t=4000 AND data_dep change while still None -> ZERO redundant cancels!
  hook.clear()
  clock.set(4000L)
  let _ = ctrl.recompute_time_dependent()
  assert_eq(hook.requests.length(), 0)
  let cfg = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Rt2Config", Map([("grace_ms", @driver.SqlValue::Int(0L))]))
  assert_eq(hook.requests.length(), 0)

  // 2. Entity property host lifecycle: finite -> updated finite -> None (cancel) -> None (no-op) -> re-arm finite
  clock.set(5000L)
  hook.clear()
  let t1_raw = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Rt2Task",
      Map([
        ("title", @driver.SqlValue::Text("ActiveTask")),
        ("deadline_ms", @driver.SqlValue::Int(6000L)),
      ]),
    )
  let t1_id = t1_raw.id().unwrap()
  let t1 = ctrl
    .find_one(
      "Rt2Task",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t1_id)),
    )
    .unwrap()
  assert_eq(t1.get("is_expired"), Some(@driver.SqlValue::Bool(false)))
  assert_eq(hook.requests.length(), 1)
  assert_eq(
    hook.requests[0],
    rt2_timer_request(
      "Rt2Task.is_expired",
      "Rt2Task",
      Some(t1_id),
      due_at_ms=6000L,
      generation_fence=1L,
      cancel=false,
    ),
  )

  // Already-expired task created with next_recompute_time == None -> ZERO timer requests!
  hook.clear()
  let t_expired_raw = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Rt2Task",
      Map([
        ("title", @driver.SqlValue::Text("AlreadyExpired")),
        ("deadline_ms", @driver.SqlValue::Int(1000L)),
      ]),
    )
  let t_expired = ctrl
    .find_one(
      "Rt2Task",
      @storage.MatchExp::Eq(
        "id",
        @driver.SqlValue::Text(t_expired_raw.id().unwrap()),
      ),
    )
    .unwrap()
  assert_eq(t_expired.get("is_expired"), Some(@driver.SqlValue::Bool(true)))
  assert_eq(hook.requests.length(), 0)

  // Update Rt2Config.grace_ms -> 500: t1 re-armed at 6500 with gen=2; global & t_expired emit nothing!
  hook.clear()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Rt2Config",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(cfg.id().unwrap())),
      Map([("grace_ms", @driver.SqlValue::Int(500L))]),
    )
  assert_eq(hook.requests.length(), 1)
  assert_eq(
    hook.requests[0],
    rt2_timer_request(
      "Rt2Task.is_expired",
      "Rt2Task",
      Some(t1_id),
      due_at_ms=6500L,
      generation_fence=2L,
      cancel=false,
    ),
  )

  // Advance clock to 6500 -> t1 expires -> cancel=true with gen=3
  hook.clear()
  clock.set(6500L)
  let _ = ctrl.recompute_time_dependent()
  assert_eq(hook.requests.length(), 1)
  assert_eq(
    hook.requests[0],
    rt2_timer_request(
      "Rt2Task.is_expired",
      "Rt2Task",
      Some(t1_id),
      due_at_ms=6500L,
      generation_fence=3L,
      cancel=true,
    ),
  )

  // Further tick at t=7000 -> zero redundant cancel
  hook.clear()
  clock.set(7000L)
  let _ = ctrl.recompute_time_dependent()
  assert_eq(hook.requests.length(), 0)

  // Re-arm t1 by extending deadline to 9000 (+ grace 500 = 9500) -> gen=4, cancel=false!
  hook.clear()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Rt2Task",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t1_id)),
      Map([("deadline_ms", @driver.SqlValue::Int(9000L))]),
    )
  assert_eq(hook.requests.length(), 1)
  assert_eq(
    hook.requests[0],
    rt2_timer_request(
      "Rt2Task.is_expired",
      "Rt2Task",
      Some(t1_id),
      due_at_ms=9500L,
      generation_fence=4L,
      cancel=false,
    ),
  )

  // 3. Relation property host lifecycle (Rt2UserTaskLease.lease_expired)
  let u1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Rt2User", Map([("name", @driver.SqlValue::Text("Alice"))]))
  hook.clear()
  let lease1_raw = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "Rt2UserTaskLease",
      u1.id().unwrap(),
      t1_id,
      properties=Map([("lease_until_ms", @driver.SqlValue::Int(8000L))]),
    )
  let lease1_id = lease1_raw.id().unwrap()
  let lease1 = ctrl
    .storage(@kernel.Cap::mint())
    .find_relation_by_id(driver, "Rt2UserTaskLease", lease1_id)
    .unwrap()
  assert_eq(lease1.get("lease_expired"), Some(@driver.SqlValue::Bool(false)))
  assert_eq(hook.requests.length(), 1)
  assert_eq(
    hook.requests[0],
    rt2_timer_request(
      "Rt2UserTaskLease.lease_expired",
      "Rt2UserTaskLease",
      Some(lease1_id),
      due_at_ms=8000L,
      generation_fence=1L,
      cancel=false,
    ),
  )

  hook.clear()
  clock.set(8000L)
  let _ = ctrl.recompute_time_dependent()
  assert_eq(hook.requests.length(), 1)
  assert_eq(
    hook.requests[0],
    rt2_timer_request(
      "Rt2UserTaskLease.lease_expired",
      "Rt2UserTaskLease",
      Some(lease1_id),
      due_at_ms=8000L,
      generation_fence=2L,
      cancel=true,
    ),
  )
  hook.clear()
  clock.set(8500L)
  let _ = ctrl.recompute_time_dependent()
  assert_eq(hook.requests.length(), 0)

  // 4. Transactional rollback atomicity: aborted update rolls back BOTH gen counter AND tx-persisted timer row!
  abort_task_id[0] = t1_id
  let t1_timer_db_key = @storage.internal_state_key(
    "Rt2Task.is_expired",
    Application(name="timer:" + t1_id),
  )
  let before_abort_timer = ctrl.get_global_value(t1_timer_db_key)
  assert_eq(
    before_abort_timer,
    Some(@driver.SqlValue::Text("armed|due=9500|gen=4|rec=Rt2Task|id=" + t1_id)),
  )
  let mut dispatch_aborted = false
  try {
    let _ = ctrl.dispatch("Rt2AbortUpdate", @runtime.InteractionContext::new())
  } catch {
    @runtime.RuntimeError::ActionFailed(..) => dispatch_aborted = true
    _ => fail("expected ActionFailed on Rt2AbortUpdate")
  }
  assert_true(dispatch_aborted)
  // Both _RealDictionary_ gen/next AND hook's transactional timer record rolled back cleanly!
  assert_eq(
    ctrl.get_global_value(
      @storage.internal_state_key(
        "Rt2Task.is_expired",
        RealTime(part=Generation, host_id=Some(t1_id)),
      ),
    ),
    Some(@driver.SqlValue::Int(4L)),
  )
  assert_eq(
    ctrl.get_global_value(
      @storage.internal_state_key(
        "Rt2Task.is_expired",
        RealTime(part=NextTime, host_id=Some(t1_id)),
      ),
    ),
    Some(@driver.SqlValue::Int(9500L)),
  )
  assert_eq(ctrl.get_global_value(t1_timer_db_key), before_abort_timer)

  // Subsequent committed update advances monotonically to gen=5!
  hook.clear()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Rt2Task",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t1_id)),
      Map([("deadline_ms", @driver.SqlValue::Int(11000L))]),
    )
  assert_eq(hook.requests.length(), 1)
  assert_eq(
    hook.requests[0],
    rt2_timer_request(
      "Rt2Task.is_expired",
      "Rt2Task",
      Some(t1_id),
      due_at_ms=11500L,
      generation_fence=5L,
      cancel=false,
    ),
  )
  assert_eq(
    ctrl.get_global_value(t1_timer_db_key),
    Some(
      @driver.SqlValue::Text("armed|due=11500|gen=5|rec=Rt2Task|id=" + t1_id),
    ),
  )
  // 5. Open-schema `Schema::compile` binding + `next_recompute_name = None` emits 0 timers
  let no_next_ent = @core.Entity::new("RtOpenItem", properties=[
    @core.Property::int("created_at"),
    @core.Property::int("age_snapshot", nullable=true),
  ])
  let open_schema = @core.Schema::compile([
    @core.SchemaModule::new("rt_open_mod", entities=[no_next_ent], computation_bindings=[
      @core.ComputationBinding::new(
        id=Some("rt_open_age"),
        target=@core.BindingTarget::Property(
          record="RtOpenItem",
          property="age_snapshot",
        ),
        spec=@core.ComputationSpec::RealTime({
          data_deps: [],
          attribute_query: ["created_at"],
          callback_name: "rt_open_age_val",
          next_recompute_name: None,
        }),
      ),
    ]),
  ])
  let open_cbs = @computations.ComputationCallbacks::new()
  open_cbs.register_realtime_value("rt_open_age_val", fn(_ctx, now_ms, deps) {
    let created = match deps.host_record() {
      Some(h) => tf_sql_int(h.get("created_at"))
      None => 0L
    }
    @driver.SqlValue::Int(now_ms - created)
  })
  let open_hook = V2RtTimerHookSpy::new()
  let open_clock = @runtime.ManualClock::new(initial_ms=5000L)
  let open_ctrl = @runtime.Controller::new(
    open_schema,
    driver,
    clock=open_clock,
    registry=@computations.builtin_computation_registry(
      open_schema,
      callbacks=Some(open_cbs),
    ),
  )
  open_ctrl.register_hook(open_hook)
  open_ctrl.setup()
  let item_raw = open_ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "RtOpenItem",
      Map([("created_at", @driver.SqlValue::Int(2000L))]),
    )
  let item = open_ctrl
    .find_one(
      "RtOpenItem",
      @storage.MatchExp::Eq(
        "id",
        @driver.SqlValue::Text(item_raw.id().unwrap()),
      ),
    )
    .unwrap()
  assert_eq(item.get("age_snapshot"), Some(@driver.SqlValue::Int(3000L)))
  assert_eq(open_hook.requests.length(), 0)
}

///|
async fn verify_m032_realtime_polled(
  driver : &@driver.DatabaseDriver,
) -> Unit raise Error {
  let task = @core.Entity::new("RtNoHookTask", properties=[
    @core.Property::int("deadline_ms"),
    @core.Property::boolean(
      "expired",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::RealTime({
          data_deps: [],
          attribute_query: ["deadline_ms"],
          callback_name: "rt_nh_val",
          next_recompute_name: Some("rt_nh_next"),
        }),
      ),
    ),
  ])
  let schema = @core.Schema::new(entities=[task])
  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_realtime_value("rt_nh_val", fn(_ctx, now_ms, deps) {
    let dl = match deps.host_record() {
      Some(h) =>
        match h.get("deadline_ms") {
          Some(@driver.SqlValue::Int(i)) => i
          _ => 0L
        }
      None => 0L
    }
    @driver.SqlValue::Bool(now_ms >= dl)
  })
  cbs.register_realtime_next("rt_nh_next", fn(_ctx, now_ms, deps) {
    let dl = match deps.host_record() {
      Some(h) =>
        match h.get("deadline_ms") {
          Some(@driver.SqlValue::Int(i)) => i
          _ => 0L
        }
      None => 0L
    }
    if now_ms < dl {
      Some(dl)
    } else {
      None
    }
  })
  let clock = @runtime.ManualClock::new(initial_ms=100L)
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    clock~,
    registry=@computations.builtin_computation_registry(
      schema,
      callbacks=Some(cbs),
    ),
  )
  // Nothing keeps the timers, and nobody has said that they need no keeping.
  let refused = try {
    ctrl.setup()
    None
  } catch {
    @runtime.RuntimeError::KeeperMissing(work~, ..) => Some(work)
    err => raise err
  }
  assert_eq(refused, Some(@runtime.KeptWork::Timers))
  ctrl.register_hook(PolledTimers::{ })
  ctrl.setup()
  let t_raw = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "RtNoHookTask",
      Map([("deadline_ms", @driver.SqlValue::Int(500L))]),
    )
  let t = ctrl
    .find_one(
      "RtNoHookTask",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t_raw.id().unwrap())),
    )
    .unwrap()
  assert_eq(t.get("expired"), Some(@driver.SqlValue::Bool(false)))
  clock.set(500L)
  let _ = ctrl.recompute_time_dependent()
  let reloaded = ctrl
    .find_one(
      "RtNoHookTask",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t_raw.id().unwrap())),
    )
    .unwrap()
  assert_eq(reloaded.get("expired"), Some(@driver.SqlValue::Bool(true)))
}

///|
async test "RealTimeHandle schedule_timer lifecycle, rollback, and timers the application polls (SQLite + PostgreSQL)" {
  let drv_sq : &@driver.DatabaseDriver = (
    @driver.SqliteDriver::open_memory() : &@driver.DatabaseDriver)
  verify_m032_realtime_schedule_timer_suite(drv_sq)
  verify_m032_realtime_polled(drv_sq)
  drv_sq.close()

  @driver.with_isolated_pg_db("v2_rt_timer_hook", async fn(pg) {
    let drv_pg : &@driver.DatabaseDriver = (pg : &@driver.DatabaseDriver)
    verify_m032_realtime_schedule_timer_suite(drv_pg)
    verify_m032_realtime_polled(drv_pg)
  })
}
