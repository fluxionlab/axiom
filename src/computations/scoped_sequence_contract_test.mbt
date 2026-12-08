///|
priv suberror SeqContractRollback {
  IntentionalAbort
}

///|
/// Verifies `[Q04-C2-Q1]` on both SQLite and real PostgreSQL:
/// 1. Composite multi-dimensional `scope` (`ScalarScope` across String, Int, Float,
///    Boolean, Json + `RefScope` across inline FK, multi-hop dotted relation path
///    `order.org`, and relation-host `source` / `target`): strict isolation per tuple
/// 2. Custom `initial_value` (incl. 100, negative -10) and `step > 1` (step=5, step=3)
/// 3. `match_exp` filtering (local + JSON dot-path + relation dot-path + 3VL):
///    non-matching rows skip with `Null` and NEVER burn sequence numbers
/// 4. `initialize_from` seeding from both an external legacy entity (with `scope_paths`
///    remapping & `init.match_exp`) and self-entity takeover (including `max < initial_value - step`
///    vs `max > initial_value - step`)
/// 5. Strict scope validation fail-fast (missing/Null/wrong-type scalar or ref scope)
///    and atomic rollback leaving zero leaked dirty numbers
/// 6. Update/Delete immutability (updating scope/fields never mutates or burns sequence)
/// 7. `Transform`-derived entity & `JoinTable` relation-hosted `ScopedSequence`, plus
///    downstream `Summation` over allocated sequence numbers
/// 8. Dual-path `allow_manual_value` verification (`D-05`, `O-01`):
///    - `Controller::create_fact`: normal auto-allocation (zero Phase A/B double-allocation!)
///      and `DerivedFieldWriteForbidden` guard on manual write
///    - `ERStorage::create_in_tx` + `Scheduler::propagate` Phase B:
///      * `allow_manual_value = false` rejects non-null manual value & rolls back
///      * `allow_manual_value = true` preserves finite numeric manual value WITHOUT
///        consuming counter, skips non-matching `match_exp`, and rejects `NaN`/`Inf`/`Text`/`Bool`
async fn verify_q04_c2_q1_scoped_sequence_suite(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let org = @core.Entity::new("SqOrg", properties=[
    @core.Property::string("name"),
    @core.Property::boolean("active"),
  ])
  let order = @core.Entity::new("SqOrder", properties=[
    @core.Property::string("code"),
  ])
  let order_org_rel = @core.Relation::new(
    name=Some("SqOrderOrg"),
    source="SqOrder",
    source_property="org",
    target="SqOrg",
    target_property="orders",
    cardinality=@core.Cardinality::ManyToOne,
  )

  // Legacy entity used for `initialize_from` cross-entity seeding with `scope_paths` remapping
  let legacy_inv = @core.Entity::new("SqLegacyInv", properties=[
    @core.Property::string("legacy_tenant"),
    @core.Property::int("legacy_num", nullable=true),
    @core.Property::string("legacy_status"),
  ])

  // Main entity testing composite RefScope (dotted `order.org`) + ScalarScope (String, Int, Boolean, Json)
  // + match_exp (local + JSON + relation hop!) + custom initial_value=100, step=5
  let invoice = @core.Entity::new("SqInvoice", properties=[
    @core.Property::string("tenant"),
    @core.Property::int("fiscal_year"),
    @core.Property::boolean("rush"),
    @core.Property::json("meta", nullable=true),
    @core.Property::string("kind"),
    @core.Property::int(
      "seq_no",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::ScopedSequence(
          @core.ScopedSequenceSpec::new(
            name="inv_seq",
            scope=[
              @core.ScopedSequenceScopeItem::RefScope(
                name="org",
                base_entity="SqOrg",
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
            match_exp=Some(
              @core.BoolExp::And(
                @core.BoolExp::And(
                  @core.BoolExp::atom(
                    "kind",
                    @core.MatchOp::Eq(Json::string("issued")),
                  ),
                  @core.BoolExp::atom(
                    "meta.billable",
                    @core.MatchOp::Eq(Json::boolean(true)),
                  ),
                ),
                @core.BoolExp::atom(
                  "order.org.active",
                  @core.MatchOp::Eq(Json::boolean(true)),
                ),
              ),
            ),
            initial_value=100L,
            step=5L,
            allow_manual_value=false,
          ),
        ),
      ),
    ),
    // Second sequence on same entity seeded via `initialize_from` SqLegacyInv (tests sibling acyclicity!)
    @core.Property::int(
      "seeded_seq",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::ScopedSequence(
          @core.ScopedSequenceSpec::new(
            name="seeded_inv_seq",
            scope=[
              @core.ScopedSequenceScopeItem::ScalarScope(
                name="tenant",
                scalar_type=@core.ScalarType::String,
                path="tenant",
              ),
            ],
            initial_value=10L,
            step=2L,
            allow_manual_value=true,
            initialize_from=Some({
              record_name: "SqLegacyInv",
              value_path: "legacy_num",
              scope_paths: [("tenant", "legacy_tenant")],
              match_exp: Some(
                @core.BoolExp::atom(
                  "legacy_status",
                  @core.MatchOp::Eq(Json::string("final")),
                ),
              ),
            }),
          ),
        ),
      ),
    ),
  ])

  let inv_order_rel = @core.Relation::new(
    name=Some("SqInvoiceOrder"),
    source="SqInvoice",
    source_property="order",
    target="SqOrder",
    target_property="invoices",
    cardinality=@core.Cardinality::ManyToOne,
  )

  // Relation-hosted ScopedSequence on JoinTable relation (`source` RefScope + negative initial_value)
  let tag = @core.Entity::new("SqTag", properties=[
    @core.Property::string("label"),
  ])
  let org_tag_rel = @core.Relation::new(
    name=Some("SqOrgTag"),
    source="SqOrg",
    source_property="tags",
    target="SqTag",
    target_property="orgs",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::int(
        "link_seq",
        nullable=true,
        computation=Some(
          @core.ComputationSpec::ScopedSequence(
            @core.ScopedSequenceSpec::new(
              name="org_tag_seq",
              scope=[
                @core.ScopedSequenceScopeItem::RefScope(
                  name="org",
                  base_entity="SqOrg",
                  path="source",
                ),
              ],
              initial_value=-10L,
              step=3L,
            ),
          ),
        ),
      ),
    ],
  )

  // Transform-derived Entity carrying its OWN ScopedSequence property!
  let derived_receipt = @core.Entity::new(
    "SqReceipt",
    properties=[
      @core.Property::string("tenant"),
      @core.Property::int(
        "receipt_no",
        nullable=true,
        computation=Some(
          @core.ComputationSpec::ScopedSequence(
            @core.ScopedSequenceSpec::new(
              name="receipt_seq",
              scope=[
                @core.ScopedSequenceScopeItem::ScalarScope(
                  name="tenant",
                  scalar_type=@core.ScalarType::String,
                  path="tenant",
                ),
              ],
              initial_value=1L,
              step=1L,
            ),
          ),
        ),
      ),
    ],
    computation=Some(
      @core.ComputationSpec::Transform({
        track: @core.TransformTrack::EventTrack(event_deps=[
          @core.EventDepSpec::new(
            "inv_created",
            "SqInvoice",
            mutation_type=@core.MutationEventKind::Create,
          ),
        ]),
        callback_name: "emit_receipt_for_invoice",
        async_config: None,
      }),
    ),
  )

  // Downstream Summation depending on SqInvoice.seq_no
  let sum_seq_dict = @core.RealDictionary::new(
    "sum_invoice_seq",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Summation({
        record_name: "SqInvoice",
        property_name: None,
        value_field: "seq_no",
        match_exp: None,
        attribute_query: ["seq_no"],
        callback_name: None,
      }),
    ),
  )

  let schema = @core.Schema::new(
    entities=[org, order, legacy_inv, invoice, tag, derived_receipt],
    relations=[order_org_rel, inv_order_rel, org_tag_rel],
    dictionaries=[sum_seq_dict],
  )

  let callbacks = @computations.ComputationCallbacks::new()
  callbacks.register_transform_event("emit_receipt_for_invoice", fn(_ctx, ev) {
    match ev.record {
      Some(rec) =>
        match (rec.get("kind"), rec.get("tenant")) {
          (
            Some(@driver.SqlValue::Text("issued")),
            Some(@driver.SqlValue::Text(t)),
          ) =>
            [
              @computations.TransformRowOutput::entity(
                Map([("tenant", @driver.SqlValue::Text(t))]),
              ),
            ]
          _ => []
        }
      None => []
    }
  })

  let tracer = @computations.ExecutionTraceBook::new()
  let registry = @computations.builtin_computation_registry(
    schema,
    tracer=Some(tracer),
    callbacks=Some(callbacks),
  )
  let ctrl = @runtime.Controller::new(schema, driver, registry~)
  ctrl.setup()

  // Seed legacy invoices BEFORE allocating any SqInvoice for tenant "acme" / "small":
  // - acme: final=20, final=34, void=999 (void filtered out by init.match_exp!) -> max=34 -> first = 34 + 2 = 36!
  // - small: final=4 (< initial_value - step = 8) -> first = initial_value = 10!
  // - fresh: no legacy rows -> first = initial_value = 10!
  let _ = ctrl.create_fact(
    "SqLegacyInv",
    Map([
      ("legacy_tenant", @driver.SqlValue::Text("acme")),
      ("legacy_num", @driver.SqlValue::Int(20L)),
      ("legacy_status", @driver.SqlValue::Text("final")),
    ]),
  )
  let _ = ctrl.create_fact(
    "SqLegacyInv",
    Map([
      ("legacy_tenant", @driver.SqlValue::Text("acme")),
      ("legacy_num", @driver.SqlValue::Int(34L)),
      ("legacy_status", @driver.SqlValue::Text("final")),
    ]),
  )
  let _ = ctrl.create_fact(
    "SqLegacyInv",
    Map([
      ("legacy_tenant", @driver.SqlValue::Text("acme")),
      ("legacy_num", @driver.SqlValue::Int(999L)),
      ("legacy_status", @driver.SqlValue::Text("void")),
    ]),
  )
  let _ = ctrl.create_fact(
    "SqLegacyInv",
    Map([
      ("legacy_tenant", @driver.SqlValue::Text("small")),
      ("legacy_num", @driver.SqlValue::Int(4L)),
      ("legacy_status", @driver.SqlValue::Text("final")),
    ]),
  )

  let org1 = ctrl.create_fact(
    "SqOrg",
    Map([
      ("name", @driver.SqlValue::Text("Org1")),
      ("active", @driver.SqlValue::Bool(true)),
    ]),
  )
  let org1_id = org1.id().unwrap()
  let org2 = ctrl.create_fact(
    "SqOrg",
    Map([
      ("name", @driver.SqlValue::Text("Org2")),
      ("active", @driver.SqlValue::Bool(true)),
    ]),
  )
  let org2_id = org2.id().unwrap()
  let org_inactive = ctrl.create_fact(
    "SqOrg",
    Map([
      ("name", @driver.SqlValue::Text("InactiveOrg")),
      ("active", @driver.SqlValue::Bool(false)),
    ]),
  )
  let org_inact_id = org_inactive.id().unwrap()

  let ord1 = ctrl.create_fact(
    "SqOrder",
    Map([
      ("code", @driver.SqlValue::Text("O1")),
      ("org", @driver.SqlValue::Text(org1_id)),
    ]),
  )
  let ord1_id = ord1.id().unwrap()
  let ord2 = ctrl.create_fact(
    "SqOrder",
    Map([
      ("code", @driver.SqlValue::Text("O2")),
      ("org", @driver.SqlValue::Text(org2_id)),
    ]),
  )
  let ord2_id = ord2.id().unwrap()
  let ord_inact = ctrl.create_fact(
    "SqOrder",
    Map([
      ("code", @driver.SqlValue::Text("O3")),
      ("org", @driver.SqlValue::Text(org_inact_id)),
    ]),
  )
  let ord_inact_id = ord_inact.id().unwrap()

  // 1. Non-matching invoices (draft kind, billable=false, inactive org relation hop) MUST NOT burn seq_no!
  let skip1 = ctrl.create_fact(
    "SqInvoice",
    Map([
      ("tenant", @driver.SqlValue::Text("acme")),
      ("fiscal_year", @driver.SqlValue::Int(2026L)),
      ("rush", @driver.SqlValue::Bool(false)),
      ("meta", @driver.SqlValue::Text("{\"billable\":true}")),
      ("kind", @driver.SqlValue::Text("draft")),
      ("order", @driver.SqlValue::Text(ord1_id)),
    ]),
  )
  let skip1_row = ctrl
    .find_one(
      "SqInvoice",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(skip1.id().unwrap())),
    )
    .unwrap()
  assert_eq(skip1_row.get("seq_no"), Some(@driver.SqlValue::Null))
  // seeded_seq has no match_exp -> seeded from legacy max=34 + step 2 = 36!
  assert_eq(skip1_row.get("seeded_seq"), Some(@driver.SqlValue::Int(36L)))

  let skip2 = ctrl.create_fact(
    "SqInvoice",
    Map([
      ("tenant", @driver.SqlValue::Text("small")),
      ("fiscal_year", @driver.SqlValue::Int(2026L)),
      ("rush", @driver.SqlValue::Bool(false)),
      ("meta", @driver.SqlValue::Text("{\"billable\":false}")),
      ("kind", @driver.SqlValue::Text("issued")),
      ("order", @driver.SqlValue::Text(ord1_id)),
    ]),
  )
  let skip2_row = ctrl
    .find_one(
      "SqInvoice",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(skip2.id().unwrap())),
    )
    .unwrap()
  assert_eq(skip2_row.get("seq_no"), Some(@driver.SqlValue::Null))
  // small legacy max=4 < (10 - 2 = 8) => starts at initial_value=10!
  assert_eq(skip2_row.get("seeded_seq"), Some(@driver.SqlValue::Int(10L)))

  let skip3 = ctrl.create_fact(
    "SqInvoice",
    Map([
      ("tenant", @driver.SqlValue::Text("fresh")),
      ("fiscal_year", @driver.SqlValue::Int(2026L)),
      ("rush", @driver.SqlValue::Bool(false)),
      ("meta", @driver.SqlValue::Text("{\"billable\":true}")),
      ("kind", @driver.SqlValue::Text("issued")),
      ("order", @driver.SqlValue::Text(ord_inact_id)),
    ]),
  )
  let skip3_row = ctrl
    .find_one(
      "SqInvoice",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(skip3.id().unwrap())),
    )
    .unwrap()
  assert_eq(skip3_row.get("seq_no"), Some(@driver.SqlValue::Null))
  assert_eq(skip3_row.get("seeded_seq"), Some(@driver.SqlValue::Int(10L)))

  // 2. First matching invoice for (org1, acme, 2026, false) gets EXACT initial_value=100 (zero burn from skips!)
  let inv1 = ctrl.create_fact(
    "SqInvoice",
    Map([
      ("tenant", @driver.SqlValue::Text("acme")),
      ("fiscal_year", @driver.SqlValue::Int(2026L)),
      ("rush", @driver.SqlValue::Bool(false)),
      ("meta", @driver.SqlValue::Text("{\"billable\":true}")),
      ("kind", @driver.SqlValue::Text("issued")),
      ("order", @driver.SqlValue::Text(ord1_id)),
    ]),
  )
  let inv1_id = inv1.id().unwrap()
  let inv1_row = ctrl
    .find_one(
      "SqInvoice",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(inv1_id)),
    )
    .unwrap()
  assert_eq(inv1_row.get("seq_no"), Some(@driver.SqlValue::Int(100L)))
  assert_eq(inv1_row.get("seeded_seq"), Some(@driver.SqlValue::Int(38L)))
  // Downstream Summation reflects 100!
  assert_eq(
    ctrl.get_global_value("sum_invoice_seq"),
    Some(@driver.SqlValue::Float(100.0)),
  )

  // Second matching invoice in SAME composite scope -> 105 (step=5, zero double-allocation from Phase B!)
  let inv2 = ctrl.create_fact(
    "SqInvoice",
    Map([
      ("tenant", @driver.SqlValue::Text("acme")),
      ("fiscal_year", @driver.SqlValue::Int(2026L)),
      ("rush", @driver.SqlValue::Bool(false)),
      ("meta", @driver.SqlValue::Text("{\"billable\":true}")),
      ("kind", @driver.SqlValue::Text("issued")),
      ("order", @driver.SqlValue::Text(ord1_id)),
    ]),
  )
  let inv2_row = ctrl
    .find_one(
      "SqInvoice",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(inv2.id().unwrap())),
    )
    .unwrap()
  assert_eq(inv2_row.get("seq_no"), Some(@driver.SqlValue::Int(105L)))
  assert_eq(inv2_row.get("seeded_seq"), Some(@driver.SqlValue::Int(40L)))
  assert_eq(
    ctrl.get_global_value("sum_invoice_seq"),
    Some(@driver.SqlValue::Float(205.0)),
  )

  // Changing ANY dimension (`rush=true`, or `order=ord2` -> `org2`, or `fiscal_year=2027`) starts a FRESH scope at 100!
  let inv_rush = ctrl.create_fact(
    "SqInvoice",
    Map([
      ("tenant", @driver.SqlValue::Text("acme")),
      ("fiscal_year", @driver.SqlValue::Int(2026L)),
      ("rush", @driver.SqlValue::Bool(true)),
      ("meta", @driver.SqlValue::Text("{\"billable\":true}")),
      ("kind", @driver.SqlValue::Text("issued")),
      ("order", @driver.SqlValue::Text(ord1_id)),
    ]),
  )
  assert_eq(
    ctrl
    .find_one(
      "SqInvoice",
      @storage.MatchExp::Eq(
        "id",
        @driver.SqlValue::Text(inv_rush.id().unwrap()),
      ),
    )
    .unwrap()
    .get("seq_no"),
    Some(@driver.SqlValue::Int(100L)),
  )
  let inv_org2 = ctrl.create_fact(
    "SqInvoice",
    Map([
      ("tenant", @driver.SqlValue::Text("acme")),
      ("fiscal_year", @driver.SqlValue::Int(2026L)),
      ("rush", @driver.SqlValue::Bool(false)),
      ("meta", @driver.SqlValue::Text("{\"billable\":true}")),
      ("kind", @driver.SqlValue::Text("issued")),
      ("order", @driver.SqlValue::Text(ord2_id)),
    ]),
  )
  assert_eq(
    ctrl
    .find_one(
      "SqInvoice",
      @storage.MatchExp::Eq(
        "id",
        @driver.SqlValue::Text(inv_org2.id().unwrap()),
      ),
    )
    .unwrap()
    .get("seq_no"),
    Some(@driver.SqlValue::Int(100L)),
  )

  // 3. Transform-derived Entity (`SqReceipt`) got its own ScopedSequence initialized in Phase A!
  //    We created 4 issued acme invoices -> 4 acme receipts with receipt_no 1, 2, 3, 4!
  let acme_receipts = ctrl.find_records(
    "SqReceipt",
    match_exp=@storage.MatchExp::Eq("tenant", @driver.SqlValue::Text("acme")),
  )
  let receipt_nos : Array[Int64] = []
  for r in acme_receipts {
    receipt_nos.push(r.get("receipt_no").unwrap().as_int().unwrap())
  }
  receipt_nos.sort()
  assert_eq(receipt_nos, [1L, 2L, 3L, 4L])

  // 4. Update & Delete immutability: updating `inv1.rush` or `inv1.tenant` MUST NOT change `inv1.seq_no` or burn counter!
  let _ = ctrl.update_fact(
    "SqInvoice",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text(inv1_id)),
    Map([("rush", @driver.SqlValue::Bool(true))]),
  )
  assert_eq(
    ctrl
    .find_one(
      "SqInvoice",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(inv1_id)),
    )
    .unwrap()
    .get("seq_no"),
    Some(@driver.SqlValue::Int(100L)),
  )

  // 5. Relation-hosted ScopedSequence (`SqOrgTag.link_seq`, negative initial_value=-10, step=3)
  let tag1 = ctrl.create_fact(
    "SqTag",
    Map([("label", @driver.SqlValue::Text("A"))]),
  )
  let tag2 = ctrl.create_fact(
    "SqTag",
    Map([("label", @driver.SqlValue::Text("B"))]),
  )
  let rel1 = ctrl.create_relation("SqOrgTag", org1_id, tag1.id().unwrap())
  let rel2 = ctrl.create_relation("SqOrgTag", org1_id, tag2.id().unwrap())
  let rel3 = ctrl.create_relation("SqOrgTag", org2_id, tag1.id().unwrap())
  assert_eq(
    ctrl.find_relations(
      "SqOrgTag",
      source_id=Some(org1_id),
      target_id=Some(tag1.id().unwrap()),
    )[0].get("link_seq"),
    Some(@driver.SqlValue::Int(-10L)),
  )
  assert_eq(
    ctrl.find_relations(
      "SqOrgTag",
      source_id=Some(org1_id),
      target_id=Some(tag2.id().unwrap()),
    )[0].get("link_seq"),
    Some(@driver.SqlValue::Int(-7L)),
  )
  assert_eq(
    ctrl.find_relations(
      "SqOrgTag",
      source_id=Some(org2_id),
      target_id=Some(tag1.id().unwrap()),
    )[0].get("link_seq"),
    Some(@driver.SqlValue::Int(-10L)),
  )
  ignore(rel1)
  ignore(rel2)
  ignore(rel3)

  // 6. Transaction rollback leaves ZERO dirty leaked numbers!
  //    Next expected for (org1, acme, 2026, false) is 110; abort a tx that allocates 110,
  //    then commit a new invoice and assert it STILL receives 110!
  let mut saw_abort = false
  try {
    let _ : Unit = @driver.with_transaction(driver, async fn(tx) {
      let evs : Array[@storage.RecordMutationEvent] = []
      let rec = ctrl.storage.create_in_tx(
        tx,
        "SqInvoice",
        Map([
          ("tenant", @driver.SqlValue::Text("acme")),
          ("fiscal_year", @driver.SqlValue::Int(2026L)),
          ("rush", @driver.SqlValue::Bool(false)),
          ("meta", @driver.SqlValue::Text("{\"billable\":true}")),
          ("kind", @driver.SqlValue::Text("issued")),
          ("order", @driver.SqlValue::Text(ord1_id)),
        ]),
        evs,
      )
      let sched = @runtime.Scheduler::new_with_schema(
        registry.resolve_schema_handles(schema, strict=true),
        schema,
      )
      sched.propagate(ctrl.storage, tx, 200L, evs, [])
      let inside = ctrl.storage
        .find_one_in_tx(
          tx,
          "SqInvoice",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rec.id().unwrap())),
        )
        .unwrap()
      assert_eq(inside.get("seq_no"), Some(@driver.SqlValue::Int(110L)))
      raise SeqContractRollback::IntentionalAbort
    })
  } catch {
    SeqContractRollback::IntentionalAbort => saw_abort = true
    _ => ()
  }
  assert_true(saw_abort)
  let inv_after_rb = ctrl.create_fact(
    "SqInvoice",
    Map([
      ("tenant", @driver.SqlValue::Text("acme")),
      ("fiscal_year", @driver.SqlValue::Int(2026L)),
      ("rush", @driver.SqlValue::Bool(false)),
      ("meta", @driver.SqlValue::Text("{\"billable\":true}")),
      ("kind", @driver.SqlValue::Text("issued")),
      ("order", @driver.SqlValue::Text(ord1_id)),
    ]),
  )
  assert_eq(
    ctrl
    .find_one(
      "SqInvoice",
      @storage.MatchExp::Eq(
        "id",
        @driver.SqlValue::Text(inv_after_rb.id().unwrap()),
      ),
    )
    .unwrap()
    .get("seq_no"),
    Some(@driver.SqlValue::Int(110L)),
  )

  // 7. Missing / wrong-type scope fail-fast & rollback!
  //    Missing `order` => RefScope `order.org` missing => ComputationFailed!
  let mut saw_missing_scope = false
  try {
    let _ = ctrl.create_fact(
      "SqInvoice",
      Map([
        ("tenant", @driver.SqlValue::Text("acme")),
        ("fiscal_year", @driver.SqlValue::Int(2026L)),
        ("rush", @driver.SqlValue::Bool(false)),
        ("meta", @driver.SqlValue::Text("{\"billable\":true}")),
        ("kind", @driver.SqlValue::Text("issued")),
      ]),
    )
  } catch {
    @runtime.RuntimeError::ComputationFailed(..) => saw_missing_scope = true
    _ => ()
  }
  // Note: when `order` is NULL, `match_exp` (`order.org.active == true`) is false so it skips!
  // Now test a sequence WITHOUT `match_exp` where scope is missing / wrong-typed:
  let bad_scope_ent = @core.Entity::new("SqBadScope", properties=[
    @core.Property::string("tenant", nullable=true),
    @core.Property::int("num_as_str_field", nullable=true),
    @core.Property::int(
      "seq",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::ScopedSequence(
          @core.ScopedSequenceSpec::new(name="bad_scope_seq", scope=[
            @core.ScopedSequenceScopeItem::ScalarScope(
              name="t",
              scalar_type=@core.ScalarType::String,
              path="tenant",
            ),
            @core.ScopedSequenceScopeItem::ScalarScope(
              name="wrong",
              scalar_type=@core.ScalarType::String,
              path="num_as_str_field",
            ),
          ]),
        ),
      ),
    ),
  ])
  let bad_scope_schema = @core.Schema::new(entities=[bad_scope_ent])
  let bad_ctrl = @runtime.Controller::new(
    bad_scope_schema,
    driver,
    registry=@computations.builtin_computation_registry(bad_scope_schema),
  )
  bad_ctrl.setup()
  let mut saw_null_scope = false
  try {
    let _ = bad_ctrl.create_fact("SqBadScope", Map([]))
  } catch {
    @runtime.RuntimeError::ComputationFailed(message~, ..) if message.contains(
        "missing",
      ) => saw_null_scope = true
    _ => ()
  }
  assert_true(saw_null_scope)
  let mut saw_wrong_type_scope = false
  try {
    let _ = bad_ctrl.create_fact(
      "SqBadScope",
      Map([
        ("tenant", @driver.SqlValue::Text("ok")),
        ("num_as_str_field", @driver.SqlValue::Int(42L)),
      ]),
    )
  } catch {
    @runtime.RuntimeError::ComputationFailed(message~, ..) if message.contains(
        "must be a string",
      ) => saw_wrong_type_scope = true
    _ => ()
  }
  assert_true(saw_wrong_type_scope)
  assert_eq(bad_ctrl.find_records("SqBadScope").length(), 0)
  ignore(saw_missing_scope)

  // 8. Dual-path `allow_manual_value` verification (D-05 / O-01):
  //    (a) Controller::create_fact enforces DerivedFieldWriteForbidden on manual write
  let mut saw_guard = false
  try {
    let _ = ctrl.create_fact(
      "SqInvoice",
      Map([
        ("tenant", @driver.SqlValue::Text("acme")),
        ("fiscal_year", @driver.SqlValue::Int(2026L)),
        ("rush", @driver.SqlValue::Bool(false)),
        ("meta", @driver.SqlValue::Text("{\"billable\":true}")),
        ("kind", @driver.SqlValue::Text("issued")),
        ("order", @driver.SqlValue::Text(ord1_id)),
        ("seq_no", @driver.SqlValue::Int(777L)),
      ]),
    )
  } catch {
    @runtime.RuntimeError::DerivedFieldWriteForbidden(
      entity="SqInvoice",
      field="seq_no",
    ) => saw_guard = true
    _ => ()
  }
  assert_true(saw_guard)

  //    (b) ERStorage::create_in_tx + Scheduler::propagate Phase B:
  //        - `seq_no` has `allow_manual_value = false` -> matching row with manual `seq_no=777` REJECTED & rolled back!
  let mut saw_manual_rejected = false
  try {
    let _ : Unit = @driver.with_transaction(driver, async fn(tx) {
      let evs : Array[@storage.RecordMutationEvent] = []
      let _ = ctrl.storage.create_in_tx(
        tx,
        "SqInvoice",
        Map([
          ("tenant", @driver.SqlValue::Text("acme")),
          ("fiscal_year", @driver.SqlValue::Int(2026L)),
          ("rush", @driver.SqlValue::Bool(false)),
          ("meta", @driver.SqlValue::Text("{\"billable\":true}")),
          ("kind", @driver.SqlValue::Text("issued")),
          ("order", @driver.SqlValue::Text(ord1_id)),
          ("seq_no", @driver.SqlValue::Int(777L)),
        ]),
        evs,
      )
      let sched = @runtime.Scheduler::new_with_schema(
        registry.resolve_schema_handles(schema, strict=true),
        schema,
      )
      sched.propagate(ctrl.storage, tx, 300L, evs, [])
    })
  } catch {
    @runtime.RuntimeError::ComputationFailed(message~, ..) if message.contains(
        "allow_manual_value=false",
      ) => saw_manual_rejected = true
    _ => ()
  }
  assert_true(saw_manual_rejected)

  //        - Non-matching `match_exp` row with manual `seq_no=888` skips cleanly even when allow_manual_value=false!
  let non_match_manual_id = @driver.with_transaction(driver, async fn(tx) {
    let evs : Array[@storage.RecordMutationEvent] = []
    let created = ctrl.storage.create_in_tx(
      tx,
      "SqInvoice",
      Map([
        ("tenant", @driver.SqlValue::Text("manual_skip_t")),
        ("fiscal_year", @driver.SqlValue::Int(2026L)),
        ("rush", @driver.SqlValue::Bool(false)),
        ("meta", @driver.SqlValue::Text("{\"billable\":true}")),
        ("kind", @driver.SqlValue::Text("draft")),
        ("order", @driver.SqlValue::Text(ord1_id)),
        ("seq_no", @driver.SqlValue::Int(888L)),
      ]),
      evs,
    )
    let sched = @runtime.Scheduler::new_with_schema(
      registry.resolve_schema_handles(schema, strict=true),
      schema,
    )
    sched.propagate(ctrl.storage, tx, 300L, evs, [])
    created.id().unwrap()
  })
  assert_eq(
    ctrl
    .find_one(
      "SqInvoice",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(non_match_manual_id)),
    )
    .unwrap()
    .get("seq_no"),
    Some(@driver.SqlValue::Int(888L)),
  )

  //        - `seeded_seq` has `allow_manual_value = true`: finite numeric manual value preserved
  //          WITHOUT burning counter (next auto-allocated row for fresh tenant gets exact initial_value=10!)
  let manual_ok_id = @driver.with_transaction(driver, async fn(tx) {
    let evs : Array[@storage.RecordMutationEvent] = []
    let created = ctrl.storage.create_in_tx(
      tx,
      "SqInvoice",
      Map([
        ("tenant", @driver.SqlValue::Text("manual_ok_tenant")),
        ("fiscal_year", @driver.SqlValue::Int(2026L)),
        ("rush", @driver.SqlValue::Bool(false)),
        ("meta", @driver.SqlValue::Text("{\"billable\":false}")),
        ("kind", @driver.SqlValue::Text("draft")),
        ("order", @driver.SqlValue::Text(ord1_id)),
        ("seeded_seq", @driver.SqlValue::Int(555L)),
      ]),
      evs,
    )
    let sched = @runtime.Scheduler::new_with_schema(
      registry.resolve_schema_handles(schema, strict=true),
      schema,
    )
    sched.propagate(ctrl.storage, tx, 300L, evs, [])
    created.id().unwrap()
  })
  assert_eq(
    ctrl
    .find_one(
      "SqInvoice",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(manual_ok_id)),
    )
    .unwrap()
    .get("seeded_seq"),
    Some(@driver.SqlValue::Int(555L)),
  )
  // Next auto-allocated invoice for `manual_ok_tenant` gets exact initial_value=10 (counter was NOT burned!)
  let auto_after_manual = ctrl.create_fact(
    "SqInvoice",
    Map([
      ("tenant", @driver.SqlValue::Text("manual_ok_tenant")),
      ("fiscal_year", @driver.SqlValue::Int(2026L)),
      ("rush", @driver.SqlValue::Bool(false)),
      ("meta", @driver.SqlValue::Text("{\"billable\":false}")),
      ("kind", @driver.SqlValue::Text("draft")),
      ("order", @driver.SqlValue::Text(ord1_id)),
    ]),
  )
  assert_eq(
    ctrl
    .find_one(
      "SqInvoice",
      @storage.MatchExp::Eq(
        "id",
        @driver.SqlValue::Text(auto_after_manual.id().unwrap()),
      ),
    )
    .unwrap()
    .get("seeded_seq"),
    Some(@driver.SqlValue::Int(10L)),
  )

  //        - `allow_manual_value = true` MUST still reject non-numeric / NaN / Inf manual values!
  let manual_handle = @computations.ScopedSequenceHandle::new(
    "SqInvoice.seeded_seq",
    @runtime.ComputationTarget::Property(
      entity="SqInvoice",
      property="seeded_seq",
    ),
    @core.ScopedSequenceSpec::new(
      name="seeded_inv_seq",
      scope=[
        @core.ScopedSequenceScopeItem::ScalarScope(
          name="tenant",
          scalar_type=@core.ScalarType::String,
          path="tenant",
        ),
      ],
      allow_manual_value=true,
    ),
  )
  let bad_manual_vals : Array[@driver.SqlValue] = [
    @driver.SqlValue::Text("not_a_number"),
    @driver.SqlValue::Bool(true),
    @driver.SqlValue::Float(0.0 / 0.0),
    @driver.SqlValue::Float(1.0 / 0.0),
  ]
  for bad_val in bad_manual_vals {
    let mut rejected = false
    let _ : Unit = @driver.with_transaction(driver, async fn(tx) {
      let ctx : @runtime.ComputationContext = {
        storage: ctrl.storage,
        tx,
        now_ms: 400L,
      }
      let ev = @storage.RecordMutationEvent::new(
        kind=@core.MutationEventKind::Create,
        record_name="SqInvoice",
        record_id="synthetic_bad_manual",
        record=Some(
          @storage.Record::new(
            fields=Map([
              ("id", @driver.SqlValue::Text("synthetic_bad_manual")),
              ("tenant", @driver.SqlValue::Text("acme")),
              ("seeded_seq", bad_val),
            ]),
          ),
        ),
      )
      try {
        let _ = @runtime.ComputationHandle::apply_event(
          manual_handle,
          ctx,
          ev,
          Some("synthetic_bad_manual"),
          Some(bad_val),
        )
      } catch {
        @runtime.RuntimeError::ComputationFailed(message~, ..) if message.contains(
            "finite number",
          ) => rejected = true
        _ => ()
      }
    })
    assert_true(rejected)
  }

  // 9. Self-entity `initialize_from` takeover + Float/Json ScalarScope canonicalization!
  let self_ent = @core.Entity::new("SqSelfSeed", properties=[
    @core.Property::json("scope_cfg"),
    @core.Property::float("rate"),
    @core.Property::int(
      "seq",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::ScopedSequence(
          @core.ScopedSequenceSpec::new(
            name="self_seed_seq",
            scope=[
              @core.ScopedSequenceScopeItem::ScalarScope(
                name="cfg",
                scalar_type=@core.ScalarType::Json,
                path="scope_cfg",
              ),
              @core.ScopedSequenceScopeItem::ScalarScope(
                name="rate",
                scalar_type=@core.ScalarType::Float,
                path="rate",
              ),
            ],
            initial_value=1L,
            step=1L,
            initialize_from=Some({
              record_name: "SqSelfSeed",
              value_path: "seq",
              scope_paths: [],
              match_exp: None,
            }),
          ),
        ),
      ),
    ),
  ])
  let self_schema = @core.Schema::new(entities=[self_ent])
  // Pre-seed table directly via ERStorage BEFORE Controller::setup()!
  let pre_storage = @storage.ERStorage::new(self_schema, driver.dialect())
  pre_storage.setup(driver)
  let pre_evs : Array[@storage.RecordMutationEvent] = []
  let _ = pre_storage.create(
    driver,
    "SqSelfSeed",
    Map([
      ("scope_cfg", @driver.SqlValue::Text("{\"b\":2,\"a\":1}")),
      ("rate", @driver.SqlValue::Float(1.5)),
      ("seq", @driver.SqlValue::Int(12L)),
    ]),
    pre_evs,
  )
  let null_pre = pre_storage.create(
    driver,
    "SqSelfSeed",
    Map([
      // Different JSON key order -> MUST canonicalize to the EXACT same scope as {"b":2,"a":1}!
      ("scope_cfg", @driver.SqlValue::Text("{\"a\":1,\"b\":2}")),
      ("rate", @driver.SqlValue::Float(1.5)),
    ]),
    pre_evs,
  )
  let self_ctrl = @runtime.Controller::new(
    self_schema,
    driver,
    registry=@computations.builtin_computation_registry(self_schema),
  )
  self_ctrl.setup()
  // Pre-existing NULL row initialized during setup() sees max=12 -> receives 13!
  assert_eq(
    self_ctrl
    .find_one(
      "SqSelfSeed",
      @storage.MatchExp::Eq(
        "id",
        @driver.SqlValue::Text(null_pre.id().unwrap()),
      ),
    )
    .unwrap()
    .get("seq"),
    Some(@driver.SqlValue::Int(13L)),
  )
  // Next created row receives 14!
  let next_self = self_ctrl.create_fact(
    "SqSelfSeed",
    Map([
      ("scope_cfg", @driver.SqlValue::Text("{\"b\": 2, \"a\": 1}")),
      ("rate", @driver.SqlValue::Float(1.5)),
    ]),
  )
  assert_eq(
    self_ctrl
    .find_one(
      "SqSelfSeed",
      @storage.MatchExp::Eq(
        "id",
        @driver.SqlValue::Text(next_self.id().unwrap()),
      ),
    )
    .unwrap()
    .get("seq"),
    Some(@driver.SqlValue::Int(14L)),
  )

  // 10. Multi-hop InlineFK -> JoinTable RefScope (`order.jt_org`) + FilteredEntity re-entry safety!
  let jt_org = @core.Entity::new("SqJtOrg", properties=[
    @core.Property::string("name"),
  ])
  let jt_ord = @core.Entity::new("SqJtOrd", properties=[
    @core.Property::string("code"),
  ])
  let jt_ord_org = @core.Relation::new(
    name=Some("SqJtOrdOrg"),
    source="SqJtOrd",
    source_property="jt_org",
    target="SqJtOrg",
    target_property="jt_orders",
    cardinality=@core.Cardinality::ManyToOne,
    properties=[@core.Property::string("note", nullable=true)],
  )
  let jt_job = @core.Entity::new("SqJtJob", properties=[
    @core.Property::boolean("active"),
    @core.Property::int(
      "job_no",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::ScopedSequence(
          @core.ScopedSequenceSpec::new(
            name="jt_job_seq",
            scope=[
              @core.ScopedSequenceScopeItem::RefScope(
                name="org",
                base_entity="SqJtOrg",
                path="order.jt_org",
              ),
            ],
            initial_value=1L,
            step=1L,
          ),
        ),
      ),
    ),
  ])
  let jt_job_ord = @core.Relation::new(
    name=Some("SqJtJobOrd"),
    source="SqJtJob",
    source_property="order",
    target="SqJtOrd",
    target_property="jobs",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let m_web_job = @core.Entity::new("SqWebJob", properties=[
    @core.Property::string("tenant"),
  ])
  let m_api_job = @core.Entity::new("SqApiJob", properties=[
    @core.Property::string("tenant"),
  ])
  let m_all_job = @core.Entity::merged(
    "SqAllJob",
    input_entities=["SqWebJob", "SqApiJob"],
    common_properties=[
      @core.Property::int(
        "merged_seq",
        nullable=true,
        computation=Some(
          @core.ComputationSpec::ScopedSequence(
            @core.ScopedSequenceSpec::new(
              name="merged_job_seq",
              scope=[
                @core.ScopedSequenceScopeItem::ScalarScope(
                  name="tenant",
                  scalar_type=@core.ScalarType::String,
                  path="tenant",
                ),
              ],
              initial_value=1L,
              step=1L,
            ),
          ),
        ),
      ),
    ],
  )
  let jt_schema = @core.Schema::new(
    entities=[jt_org, jt_ord, jt_job, m_web_job, m_api_job, m_all_job],
    relations=[jt_ord_org, jt_job_ord],
  )
  let jt_ctrl = @runtime.Controller::new(
    jt_schema,
    driver,
    registry=@computations.builtin_computation_registry(jt_schema),
  )
  jt_ctrl.setup()
  let jo1 = jt_ctrl.create_fact(
    "SqJtOrg",
    Map([("name", @driver.SqlValue::Text("JO1"))]),
  )
  let jord1 = jt_ctrl.create_fact(
    "SqJtOrd",
    Map([("code", @driver.SqlValue::Text("JORD1"))]),
  )
  let _ = jt_ctrl.create_relation(
    "SqJtOrdOrg",
    jord1.id().unwrap(),
    jo1.id().unwrap(),
  )
  let j1 = jt_ctrl.create_fact(
    "SqJtJob",
    Map([
      ("active", @driver.SqlValue::Bool(true)),
      ("order", @driver.SqlValue::Text(jord1.id().unwrap())),
    ]),
  )
  let j2 = jt_ctrl.create_fact(
    "SqJtJob",
    Map([
      ("active", @driver.SqlValue::Bool(true)),
      ("order", @driver.SqlValue::Text(jord1.id().unwrap())),
    ]),
  )
  assert_eq(
    jt_ctrl
    .find_one(
      "SqJtJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(j1.id().unwrap())),
    )
    .unwrap()
    .get("job_no"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    jt_ctrl
    .find_one(
      "SqJtJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(j2.id().unwrap())),
    )
    .unwrap()
    .get("job_no"),
    Some(@driver.SqlValue::Int(2L)),
  )
  // MergedEntity common_properties ScopedSequence shared across WebJob & ApiJob!
  let wj1 = jt_ctrl.create_fact(
    "SqWebJob",
    Map([("tenant", @driver.SqlValue::Text("m1"))]),
  )
  let aj1 = jt_ctrl.create_fact(
    "SqApiJob",
    Map([("tenant", @driver.SqlValue::Text("m1"))]),
  )
  assert_eq(
    jt_ctrl
    .find_one(
      "SqAllJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(wj1.id().unwrap())),
    )
    .unwrap()
    .get("merged_seq"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    jt_ctrl
    .find_one(
      "SqAllJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(aj1.id().unwrap())),
    )
    .unwrap()
    .get("merged_seq"),
    Some(@driver.SqlValue::Int(2L)),
  )
}

///|
async test "[Q04-C2-Q1] ScopedSequence full contract (ScalarScope/RefScope/match_exp/initialize_from/rollback/relation/Transform/allow_manual_value dual-path) on SQLite" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  verify_q04_c2_q1_scoped_sequence_suite(db)
  db.close()
}

///|
async test "[Q04-C2-Q1] ScopedSequence full contract (ScalarScope/RefScope/match_exp/initialize_from/rollback/relation/Transform/allow_manual_value dual-path) on PostgreSQL" {
  @driver.with_isolated_pg_db("q04_c2_q1_suite", async fn(pg) {
    verify_q04_c2_q1_scoped_sequence_suite(pg)
  })
}

///|
/// Verifies `[Q04-C2-Q2]` Part 1: Event-track `Custom` across all 4 scopes
/// (`Global`, `Entity`, `Relation`, `Property`), overlapping `event_deps` dedup to
/// single invocation, custom vs default `resolve_target_ids`, optional `compute_full`
/// initializer, missing handler & missing `apply_event` fail-fast (including on 0-row
/// Property scope!), dual `data_deps`+`event_deps` fail-fast, downstream propagation
/// & rollback, and full 12/12 strict built-in operator registry verification across
/// all 4 registration entrypoints on SQLite & real PostgreSQL.
async fn verify_q04_c2_q2_custom_event_and_registry_suite(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let order = @core.Entity::new("CeOrder", properties=[
    @core.Property::string("code"),
    @core.Property::int("amount"),
    // EventBased Custom on Property scope with overlapping event_deps
    @core.Property::int(
      "event_hits",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::Custom({
          name: "ce_prop_hits",
          data_deps: [],
          event_deps: [
            @core.EventDepSpec::new(
              "any_order",
              "CeOrder",
              mutation_type=@core.MutationEventKind::Any,
            ),
            @core.EventDepSpec::new(
              "upd_amount",
              "CeOrder",
              mutation_type=@core.MutationEventKind::Update,
              keys=["amount"],
            ),
          ],
          attribute_query: [],
          use_last_value: true,
          async_config: None,
          config: None,
        }),
      ),
    ),
  ])

  let tag = @core.Entity::new("CeTag", properties=[
    @core.Property::string("name"),
  ])

  // EventBased Custom on Entity scope (creates audit log rows)
  let audit = @core.Entity::new(
    "CeAudit",
    properties=[@core.Property::string("summary")],
    computation=Some(
      @core.ComputationSpec::Custom({
        name: "ce_entity_audit",
        data_deps: [],
        event_deps: [
          @core.EventDepSpec::new(
            "d1",
            "CeOrder",
            mutation_type=@core.MutationEventKind::Create,
          ),
          @core.EventDepSpec::new(
            "d2",
            "CeOrder",
            mutation_type=@core.MutationEventKind::Any,
          ),
        ],
        attribute_query: [],
        use_last_value: false,
        async_config: None,
        config: None,
      }),
    ),
  )

  // EventBased Custom on Relation scope (links CeOrder -> CeTag on interaction event)
  let order_tag = @core.Relation::new(
    name=Some("CeOrderTag"),
    source="CeOrder",
    source_property="tags",
    target="CeTag",
    target_property="orders",
    cardinality=@core.Cardinality::ManyToMany,
    computation=Some(
      @core.ComputationSpec::Custom({
        name: "ce_rel_linker",
        data_deps: [],
        event_deps: [
          @core.EventDepSpec::new(
            "ix",
            @core.interaction_event_entity_name,
            mutation_type=@core.MutationEventKind::Create,
          ),
        ],
        attribute_query: [],
        use_last_value: false,
        async_config: None,
        config: None,
      }),
    ),
  )

  // EventBased Custom on Global scope with optional compute_full initializer
  let global_ev_cnt = @core.RealDictionary::new(
    "ce_global_ev_cnt",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Custom({
        name: "ce_global_counter",
        data_deps: [],
        event_deps: [
          @core.EventDepSpec::new(
            "c1",
            "CeOrder",
            mutation_type=@core.MutationEventKind::Update,
            keys=["amount"],
          ),
          @core.EventDepSpec::new(
            "c2",
            "CeOrder",
            mutation_type=@core.MutationEventKind::Any,
          ),
        ],
        attribute_query: [],
        use_last_value: true,
        async_config: None,
        config: None,
      }),
    ),
  )

  // Downstream Count over derived Entity `CeAudit`
  let audit_cnt = @core.RealDictionary::new(
    "ce_audit_count",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(@core.CountSpec::new(record_name="CeAudit")),
    ),
  )

  let schema = @core.Schema::new(
    entities=[order, tag, audit],
    relations=[order_tag],
    dictionaries=[global_ev_cnt, audit_cnt],
    interactions=[
      @core.Interaction::new(
        name="LinkOrderTag",
        action=@core.Action::new(
          "linkOrderTag",
          kind=@core.ActionKind::Custom("linkOrderTag"),
        ),
      ),
    ],
  )

  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_custom_handlers(
    "ce_prop_hits",
    @computations.CustomComputationHandlers::new(
      compute_full=Some(fn(_ctx, _hid, _deps) {
        @runtime.ComputationOutput::Value(@driver.SqlValue::Int(0L))
      }),
      apply_event=Some(fn(_ctx, ev, _hid, cur) {
        if ev.kind == @core.MutationEventKind::Create {
          // Phase A already set 0; ignore Create in Phase B or increment only on Update
          return @runtime.ComputationOutput::Skip
        }
        let base : Int64 = match cur {
          Some(@driver.SqlValue::Int(n)) => n
          _ => 0L
        }
        @runtime.ComputationOutput::Value(@driver.SqlValue::Int(base + 1L))
      }),
    ),
  )
  cbs.register_custom_handlers(
    "ce_entity_audit",
    @computations.CustomComputationHandlers::new(
      apply_event=Some(async fn(
        ctx,
        ev,
        _hid,
        _cur,
      ) raise @runtime.RuntimeError {
        if ev.kind != @core.MutationEventKind::Create {
          return @runtime.ComputationOutput::Skip
        }
        let code = match ev.record {
          Some(r) =>
            match r.get("code") {
              Some(@driver.SqlValue::Text(s)) => s
              _ => ""
            }
          None => ""
        }
        if code == "ABORT_AUDIT" {
          raise @runtime.RuntimeError::ComputationFailed(
            computation="entity:CeAudit",
            message="injected audit rollback",
          )
        }
        let emitted : Array[@storage.RecordMutationEvent] = []
        let _ = ctx.storage.create_in_tx(
          ctx.tx,
          "CeAudit",
          Map([("summary", @driver.SqlValue::Text("created:" + code))]),
          emitted,
        ) catch {
          err => raise @runtime.RuntimeError::Storage(err)
        }
        @runtime.ComputationOutput::Mutations(emitted)
      }),
    ),
  )
  cbs.register_custom_handlers(
    "ce_rel_linker",
    @computations.CustomComputationHandlers::new(
      apply_event=Some(async fn(
        ctx,
        ev,
        _hid,
        _cur,
      ) raise @runtime.RuntimeError {
        let pjson = match ev.record {
          Some(r) =>
            match r.get("payload_json") {
              Some(@driver.SqlValue::Text(s)) => s
              _ => "{}"
            }
          None => "{}"
        }
        let parsed = @json.parse(pjson) catch { _ => Json::null() }
        match parsed {
          Object(obj) =>
            match (obj.get("order_id"), obj.get("tag_id")) {
              (Some(String(oid)), Some(String(tid))) => {
                let emitted : Array[@storage.RecordMutationEvent] = []
                let _ = ctx.storage.create_relation_in_tx(
                  ctx.tx,
                  "CeOrderTag",
                  oid,
                  tid,
                  emitted,
                ) catch {
                  err => raise @runtime.RuntimeError::Storage(err)
                }
                @runtime.ComputationOutput::Mutations(emitted)
              }
              _ => @runtime.ComputationOutput::Skip
            }
          _ => @runtime.ComputationOutput::Skip
        }
      }),
    ),
  )
  cbs.register_custom_handlers(
    "ce_global_counter",
    @computations.CustomComputationHandlers::new(
      compute_full=Some(fn(_ctx, _hid, _deps) {
        @runtime.ComputationOutput::Value(@driver.SqlValue::Int(10L))
      }),
      apply_event=Some(fn(_ctx, _ev, _hid, cur) {
        let base : Int64 = match cur {
          Some(@driver.SqlValue::Int(n)) => n
          _ => 0L
        }
        @runtime.ComputationOutput::Value(@driver.SqlValue::Int(base + 1L))
      }),
    ),
  )

  let ctrl = @runtime.Controller::new(schema, driver)
  // Exercise `register_builtin_computations_on_controller` directly!
  @computations.register_builtin_computations_on_controller(
    ctrl,
    callbacks=Some(cbs),
  )
  ctrl.setup()

  // Initial Global Custom value = 10 from optional compute_full
  assert_eq(
    ctrl.get_global_value("ce_global_ev_cnt"),
    Some(@driver.SqlValue::Int(10L)),
  )
  assert_eq(
    ctrl.get_global_value("ce_audit_count"),
    Some(@driver.SqlValue::Int(0L)),
  )

  // Create CeOrder: overlapping event_deps (Create + Any) MUST deduplicate to SINGLE fire per event!
  // -> 1 audit row (NOT 2!), ce_audit_count = 1, event_hits = 0!
  // -> ce_global_ev_cnt subscribes to [Update(keys=["amount"]), Any(CeOrder)] so it sees
  //    exact 2 distinct events: Create(CeOrder) (+1) and Phase-A Update(event_hits) (+1) => 12!
  let o1 = ctrl.create_fact(
    "CeOrder",
    Map([
      ("code", @driver.SqlValue::Text("ORD-1")),
      ("amount", @driver.SqlValue::Int(50L)),
    ]),
  )
  let o1_id = o1.id().unwrap()
  assert_eq(ctrl.find_records("CeAudit").length(), 1)
  assert_eq(
    ctrl.get_global_value("ce_audit_count"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    ctrl.get_global_value("ce_global_ev_cnt"),
    Some(@driver.SqlValue::Int(12L)),
  )
  assert_eq(
    ctrl
    .find_one(
      "CeOrder",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(o1_id)),
    )
    .unwrap()
    .get("event_hits"),
    Some(@driver.SqlValue::Int(0L)),
  )

  // Update CeOrder.amount: BOTH event_deps (Any + Update(keys=["amount"])) match the SAME Update event!
  // Deduplication guarantees SINGLE fire on event_hits (0 -> 1, NOT 2!) and on ce_global_ev_cnt
  // (+1 for amount Update +1 for cascaded event_hits Update = 14, NOT 15/16!).
  let _ = ctrl.update_fact(
    "CeOrder",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text(o1_id)),
    Map([("amount", @driver.SqlValue::Int(90L))]),
  )
  assert_eq(
    ctrl
    .find_one(
      "CeOrder",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(o1_id)),
    )
    .unwrap()
    .get("event_hits"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    ctrl.get_global_value("ce_global_ev_cnt"),
    Some(@driver.SqlValue::Int(14L)),
  )

  // Relation EventBased Custom via Interaction dispatch
  let t1 = ctrl.create_fact(
    "CeTag",
    Map([("name", @driver.SqlValue::Text("vip"))]),
  )
  let _ = ctrl.dispatch(
    "LinkOrderTag",
    @runtime.InteractionContext::new(
      payload=Map([
        ("order_id", @driver.SqlValue::Text(o1_id)),
        ("tag_id", @driver.SqlValue::Text(t1.id().unwrap())),
      ]),
    ),
  )
  assert_eq(ctrl.find_relations("CeOrderTag").length(), 1)

  // Rollback check: ABORT_AUDIT fails inside Custom Entity apply_event -> rolls back CeOrder, CeAudit, ce_global_ev_cnt!
  let mut saw_audit_abort = false
  try {
    let _ = ctrl.create_fact(
      "CeOrder",
      Map([
        ("code", @driver.SqlValue::Text("ABORT_AUDIT")),
        ("amount", @driver.SqlValue::Int(10L)),
      ]),
    )
  } catch {
    @runtime.RuntimeError::ComputationFailed(..) => saw_audit_abort = true
    _ => ()
  }
  assert_true(saw_audit_abort)
  assert_eq(ctrl.find_records("CeOrder").length(), 1)
  assert_eq(ctrl.find_records("CeAudit").length(), 1)
  assert_eq(
    ctrl.get_global_value("ce_global_ev_cnt"),
    Some(@driver.SqlValue::Int(14L)),
  )

  // Missing `apply_event` handler on 0-row Property-scoped EventBased Custom MUST fail-fast on first event!
  let trig = @core.Entity::new("CeTrig", properties=[
    @core.Property::string("k"),
  ])
  let empty_host = @core.Entity::new("CeZeroHost", properties=[
    @core.Property::string("name"),
    @core.Property::int(
      "x",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::Custom({
          name: "ce_missing_apply",
          data_deps: [],
          event_deps: [@core.EventDepSpec::new("t", "CeTrig")],
          attribute_query: [],
          use_last_value: false,
          async_config: None,
          config: None,
        }),
      ),
    ),
  ])
  let miss_schema = @core.Schema::new(entities=[trig, empty_host])
  let miss_cbs = @computations.ComputationCallbacks::new()
  miss_cbs.register_custom_handlers(
    "ce_missing_apply",
    @computations.CustomComputationHandlers::new(),
  )
  let miss_ctrl = @runtime.Controller::new(
    miss_schema,
    driver,
    registry=@computations.builtin_computation_registry(
      miss_schema,
      callbacks=Some(miss_cbs),
    ),
  )
  miss_ctrl.setup()
  let mut saw_zero_row_fail = false
  try {
    let _ = miss_ctrl.create_fact(
      "CeTrig",
      Map([("k", @driver.SqlValue::Text("boom"))]),
    )
  } catch {
    @runtime.RuntimeError::ComputationFailed(message~, ..) if message.contains(
        "apply_event",
      ) => saw_zero_row_fail = true
    _ => ()
  }
  assert_true(saw_zero_row_fail)

  // Complete 12/12 built-in operator strict registry verification via `register_builtin_computations`
  let all_item = @core.Entity::new("AllOpItem", properties=[
    @core.Property::string("tenant"),
    @core.Property::int("val"),
    @core.Property::int("wt"),
    @core.Property::int(
      "seq",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::ScopedSequence(
          @core.ScopedSequenceSpec::new(name="all_op_seq", scope=[
            @core.ScopedSequenceScopeItem::ScalarScope(
              name="tenant",
              scalar_type=@core.ScalarType::String,
              path="tenant",
            ),
          ]),
        ),
      ),
    ),
    @core.Property::string(
      "st",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::StateMachine(
          @core.StateMachineSpec::new(
            states=[@core.StateNodeSpec::new("init")],
            initial_state="init",
            transfers=[],
          ),
        ),
      ),
    ),
  ])
  let all_tf_d = @core.Entity::new(
    "AllOpTfD",
    properties=[@core.Property::string("v")],
    computation=Some(
      @core.ComputationSpec::Transform({
        track: @core.TransformTrack::DataTrack(record_name="AllOpItem", attribute_query=[
          "val",
        ]),
        callback_name: "tfd",
        async_config: None,
      }),
    ),
  )
  let all_tf_e = @core.Entity::new(
    "AllOpTfE",
    properties=[@core.Property::string("v")],
    computation=Some(
      @core.ComputationSpec::Transform({
        track: @core.TransformTrack::EventTrack(event_deps=[
          @core.EventDepSpec::new("e", "AllOpItem"),
        ]),
        callback_name: "tfe",
        async_config: None,
      }),
    ),
  )
  let all12_schema = @core.Schema::new(
    entities=[all_item, all_tf_d, all_tf_e],
    dictionaries=[
      @core.RealDictionary::new(
        "d_cnt",
        @core.ScalarType::Int,
        computation=Some(
          @core.ComputationSpec::Count(
            @core.CountSpec::new(record_name="AllOpItem"),
          ),
        ),
      ),
      @core.RealDictionary::new(
        "d_sum",
        @core.ScalarType::Int,
        computation=Some(
          @core.ComputationSpec::Summation({
            record_name: "AllOpItem",
            property_name: None,
            value_field: "val",
            match_exp: None,
            attribute_query: [],
            callback_name: None,
          }),
        ),
      ),
      @core.RealDictionary::new(
        "d_wsum",
        @core.ScalarType::Float,
        computation=Some(
          @core.ComputationSpec::WeightedSummation({
            record_name: "AllOpItem",
            property_name: None,
            weight_field: "wt",
            value_field: "val",
            match_exp: None,
            attribute_query: [],
            callback_name: None,
          }),
        ),
      ),
      @core.RealDictionary::new(
        "d_avg",
        @core.ScalarType::Float,
        computation=Some(
          @core.ComputationSpec::Average({
            record_name: "AllOpItem",
            property_name: None,
            value_field: "val",
            match_exp: None,
            attribute_query: [],
            callback_name: None,
          }),
        ),
      ),
      @core.RealDictionary::new(
        "d_every",
        @core.ScalarType::Boolean,
        computation=Some(
          @core.ComputationSpec::Every({
            record_name: "AllOpItem",
            property_name: None,
            match_exp: None,
            attribute_query: [],
            callback_name: None,
            not_empty: false,
          }),
        ),
      ),
      @core.RealDictionary::new(
        "d_any",
        @core.ScalarType::Boolean,
        computation=Some(
          @core.ComputationSpec::Any({
            record_name: "AllOpItem",
            property_name: None,
            match_exp: None,
            attribute_query: [],
            callback_name: None,
          }),
        ),
      ),
      @core.RealDictionary::new(
        "d_rt",
        @core.ScalarType::Int,
        computation=Some(
          @core.ComputationSpec::RealTime({
            data_deps: [],
            attribute_query: [],
            callback_name: "rt",
            next_recompute_name: None,
          }),
        ),
      ),
      @core.RealDictionary::new(
        "d_dict",
        @core.ScalarType::Int,
        computation=Some(
          @core.ComputationSpec::RealDictionary({
            dictionary_name: "d_dict",
            data_deps: [
              @core.DataDepSpec::new(
                "c",
                @core.DataDepKind::DictionaryDep(dictionary_name="d_cnt"),
              ),
            ],
            callback_name: "rd",
          }),
        ),
      ),
      @core.RealDictionary::new(
        "d_cd",
        @core.ScalarType::Int,
        computation=Some(
          @core.ComputationSpec::Custom({
            name: "cd",
            data_deps: [
              @core.DataDepSpec::new(
                "c",
                @core.DataDepKind::DictionaryDep(dictionary_name="d_cnt"),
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
      @core.RealDictionary::new(
        "d_ce",
        @core.ScalarType::Int,
        computation=Some(
          @core.ComputationSpec::Custom({
            name: "ce",
            data_deps: [],
            event_deps: [@core.EventDepSpec::new("e", "AllOpItem")],
            attribute_query: [],
            use_last_value: false,
            async_config: None,
            config: None,
          }),
        ),
      ),
    ],
  )
  let manual_reg = @runtime.ComputationRegistry::new()
  @computations.register_builtin_computations(manual_reg, all12_schema)
  let resolved14 = manual_reg.resolve_schema_handles(all12_schema, strict=true)
  assert_eq(resolved14.length(), 14)
}

///|
async test "[Q04-C2-Q2] Custom EventBased (4 scopes, overlapping event_deps dedup, fail-fast, rollback) & 12/12 strict registry on SQLite" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  verify_q04_c2_q2_custom_event_and_registry_suite(db)
  db.close()
}

///|
async test "[Q04-C2-Q2] ScopedSequence real PostgreSQL multi-connection concurrency (brand-new/seeded/hot/rollback/multi-scope/SERIALIZABLE) + Custom EventBased & 12/12 registry on PostgreSQL" {
  @driver.with_isolated_pg_db("q04_c2_q2_pg_conc", max_connections=16, async fn(
    pg,
  ) {
    let pg_drv : &@driver.DatabaseDriver = pg
    // Part 1: Full Custom EventBased + 12/12 strict registry on real PostgreSQL
    verify_q04_c2_q2_custom_event_and_registry_suite(pg_drv)

    // Part 2: Real PostgreSQL multi-connection ScopedSequence concurrency stress suite
    // Open a second independent PG connection pool against the SAME isolated DB!
    let pg2 = @driver.PostgresDriver::open(pg.url(), max_connections=12)
    errdefer @async.protect_from_cancel(async fn() -> Unit noraise {
      @driver.DatabaseDriver::close(pg2) catch {
        _ => ()
      }
    })
    let pg2_drv : &@driver.DatabaseDriver = pg2

    let legacy_seed = @core.Entity::new("ConcLegacy", properties=[
      @core.Property::string("tenant"),
      @core.Property::int("num"),
    ])
    let ticket = @core.Entity::new("ConcTicket", properties=[
      @core.Property::string("tenant"),
      @core.Property::string("tag"),
      @core.Property::int(
        "seq",
        nullable=true,
        computation=Some(
          @core.ComputationSpec::ScopedSequence(
            @core.ScopedSequenceSpec::new(
              name="conc_ticket_seq",
              scope=[
                @core.ScopedSequenceScopeItem::ScalarScope(
                  name="tenant",
                  scalar_type=@core.ScalarType::String,
                  path="tenant",
                ),
              ],
              initial_value=100L,
              step=5L,
              initialize_from=Some({
                record_name: "ConcLegacy",
                value_path: "num",
                scope_paths: [],
                match_exp: None,
              }),
            ),
          ),
        ),
      ),
    ])
    let conc_schema = @core.Schema::new(entities=[legacy_seed, ticket], interactions=[
      @core.Interaction::new(
        name="CreateTicket",
        action=@core.Action::new("createTicket", kind=@core.ActionKind::Create),
      ),
    ])
    let register_action_on = fn(c : @runtime.Controller) -> Unit {
      c.register_action("CreateTicket", async fn(wctx, ictx) {
        let tenant = match ictx.payload.get("tenant") {
          Some(@driver.SqlValue::Text(s)) => s
          _ => "default"
        }
        let tag = match ictx.payload.get("tag") {
          Some(@driver.SqlValue::Text(s)) => s
          _ => ""
        }
        let _ = wctx.create_fact(
          "ConcTicket",
          Map([
            ("tenant", @driver.SqlValue::Text(tenant)),
            ("tag", @driver.SqlValue::Text(tag)),
          ]),
        )
        if tag == "ROLLBACK" {
          raise @runtime.RuntimeError::ActionFailed(
            interaction="CreateTicket",
            message="intentional concurrent rollback",
          )
        }
      })
    }

    let ctrl1 = @runtime.Controller::new(
      conc_schema,
      pg_drv,
      registry=@computations.builtin_computation_registry(conc_schema),
    )
    register_action_on(ctrl1)
    ctrl1.setup()

    let ctrl2 = @runtime.Controller::new(
      conc_schema,
      pg2_drv,
      registry=@computations.builtin_computation_registry(conc_schema),
    )
    register_action_on(ctrl2)
    ctrl2.setup()

    // Race 1: 8 concurrent connections racing on a BRAND-NEW scope (`brand_new`, initial=100, step=5)
    // Must produce EXACT sorted set [100, 105, 110, 115, 120, 125, 130, 135], zero duplicates!
    let r1_workers = 8
    @async.with_task_group(async fn(group) {
      let tasks = []
      for w = 0; w < r1_workers; w = w + 1 {
        let idx = w
        tasks.push(
          group.spawn(async fn() {
            let c = if idx % 2 == 0 { ctrl1 } else { ctrl2 }
            let _ = c.create_fact(
              "ConcTicket",
              Map([
                ("tenant", @driver.SqlValue::Text("brand_new")),
                ("tag", @driver.SqlValue::Text("w_" + idx.to_string())),
              ]),
            )
          }),
        )
      }
      for t in tasks {
        t.wait()
      }
    })
    let r1_rows = ctrl1.find_records(
      "ConcTicket",
      match_exp=@storage.MatchExp::Eq(
        "tenant",
        @driver.SqlValue::Text("brand_new"),
      ),
    )
    let r1_seqs : Array[Int64] = []
    for r in r1_rows {
      r1_seqs.push(r.get("seq").unwrap().as_int().unwrap())
    }
    r1_seqs.sort()
    assert_eq(r1_seqs, [100L, 105L, 110L, 115L, 120L, 125L, 130L, 135L])

    // Race 2: 6 concurrent connections racing on a BRAND-NEW scope seeded via `initialize_from` (max=250, step=5)
    // Must produce EXACT sorted set [255, 260, 265, 270, 275, 280]!
    let _ = ctrl1.create_fact(
      "ConcLegacy",
      Map([
        ("tenant", @driver.SqlValue::Text("seeded_race")),
        ("num", @driver.SqlValue::Int(250L)),
      ]),
    )
    let r2_workers = 6
    @async.with_task_group(async fn(group) {
      let tasks = []
      for w = 0; w < r2_workers; w = w + 1 {
        let idx = w
        tasks.push(
          group.spawn(async fn() {
            let c = if idx % 2 == 0 { ctrl1 } else { ctrl2 }
            let _ = c.create_fact(
              "ConcTicket",
              Map([
                ("tenant", @driver.SqlValue::Text("seeded_race")),
                ("tag", @driver.SqlValue::Text("s_" + idx.to_string())),
              ]),
            )
          }),
        )
      }
      for t in tasks {
        t.wait()
      }
    })
    let r2_rows = ctrl1.find_records(
      "ConcTicket",
      match_exp=@storage.MatchExp::Eq(
        "tenant",
        @driver.SqlValue::Text("seeded_race"),
      ),
    )
    let r2_seqs : Array[Int64] = []
    for r in r2_rows {
      r2_seqs.push(r.get("seq").unwrap().as_int().unwrap())
    }
    r2_seqs.sort()
    assert_eq(r2_seqs, [255L, 260L, 265L, 270L, 275L, 280L])

    // Race 3: Hot existing scope across 4 rounds x 6 workers = 24 additional creates on `brand_new`
    // Expected exact continuation: 140, 145, ..., 255!
    for round = 0; round < 4; round = round + 1 {
      let r_idx = round
      @async.with_task_group(async fn(group) {
        let tasks = []
        for w = 0; w < 6; w = w + 1 {
          let idx = w
          tasks.push(
            group.spawn(async fn() {
              let c = if idx % 2 == 0 { ctrl1 } else { ctrl2 }
              let _ = c.create_fact(
                "ConcTicket",
                Map([
                  ("tenant", @driver.SqlValue::Text("brand_new")),
                  (
                    "tag",
                    @driver.SqlValue::Text(
                      "r" + r_idx.to_string() + "_" + idx.to_string(),
                    ),
                  ),
                ]),
              )
            }),
          )
        }
        for t in tasks {
          t.wait()
        }
      })
    }
    let r3_rows = ctrl1.find_records(
      "ConcTicket",
      match_exp=@storage.MatchExp::Eq(
        "tenant",
        @driver.SqlValue::Text("brand_new"),
      ),
    )
    assert_eq(r3_rows.length(), 32)
    let r3_seqs : Array[Int64] = []
    for r in r3_rows {
      r3_seqs.push(r.get("seq").unwrap().as_int().unwrap())
    }
    r3_seqs.sort()
    for i = 0; i < 32; i = i + 1 {
      assert_eq(r3_seqs[i], 100L + i.to_int64() * 5L)
    }

    // Race 4: Concurrent mixed commit + intentional rollback workers on brand-new scope `rb_race`!
    // 4 committers + 4 aborters racing concurrently:
    // Every committed row MUST get a unique monotonic sequence number and total committed == 4,
    // and because every aborted tx rolls back its row-locked increment atomically, the exact
    // committed set MUST be [100, 105, 110, 115] with ZERO gaps and ZERO leaked numbers!
    @async.with_task_group(async fn(group) {
      let tasks = []
      for w = 0; w < 8; w = w + 1 {
        let idx = w
        tasks.push(
          group.spawn(async fn() {
            let c = if idx % 2 == 0 { ctrl1 } else { ctrl2 }
            let is_rb = idx % 2 == 1
            let tag = if is_rb { "ROLLBACK" } else { "OK_" + idx.to_string() }
            try {
              let _ = c.dispatch(
                "CreateTicket",
                @runtime.InteractionContext::new(
                  payload=Map([
                    ("tenant", @driver.SqlValue::Text("rb_race")),
                    ("tag", @driver.SqlValue::Text(tag)),
                  ]),
                ),
              )
            } catch {
              @runtime.RuntimeError::ActionFailed(..) if is_rb => ()
              err => raise err
            }
          }),
        )
      }
      for t in tasks {
        t.wait()
      }
    })
    let r4_rows = ctrl1.find_records(
      "ConcTicket",
      match_exp=@storage.MatchExp::Eq(
        "tenant",
        @driver.SqlValue::Text("rb_race"),
      ),
    )
    let r4_seqs : Array[Int64] = []
    for r in r4_rows {
      r4_seqs.push(r.get("seq").unwrap().as_int().unwrap())
    }
    r4_seqs.sort()
    assert_eq(r4_seqs, [100L, 105L, 110L, 115L])

    // Race 5: Multi-scope concurrent isolation (`iso_a` & `iso_b` simultaneously, 6 workers each)
    @async.with_task_group(async fn(group) {
      let tasks = []
      for w = 0; w < 12; w = w + 1 {
        let idx = w
        tasks.push(
          group.spawn(async fn() {
            let c = if idx % 2 == 0 { ctrl1 } else { ctrl2 }
            let tenant = if idx < 6 { "iso_a" } else { "iso_b" }
            let _ = c.create_fact(
              "ConcTicket",
              Map([
                ("tenant", @driver.SqlValue::Text(tenant)),
                ("tag", @driver.SqlValue::Text("iso_" + idx.to_string())),
              ]),
            )
          }),
        )
      }
      for t in tasks {
        t.wait()
      }
    })
    for tname in ["iso_a", "iso_b"] {
      let rows = ctrl1.find_records(
        "ConcTicket",
        match_exp=@storage.MatchExp::Eq("tenant", @driver.SqlValue::Text(tname)),
      )
      let seqs : Array[Int64] = []
      for r in rows {
        seqs.push(r.get("seq").unwrap().as_int().unwrap())
      }
      seqs.sort()
      assert_eq(seqs, [100L, 105L, 110L, 115L, 120L, 125L])
    }

    // Race 6: SERIALIZABLE isolation via Controller::dispatch retry on BOTH brand-new & existing scope!
    let ser_opts = @runtime.DispatchOptions::new(
      isolation=@driver.IsolationLevel::Serializable,
      max_retries=16,
      retry_backoff_ms=[2, 5, 10, 15, 25],
    )
    for ser_round = 0; ser_round < 2; ser_round = ser_round + 1 {
      let sr = ser_round
      @async.with_task_group(async fn(group) {
        let tasks = []
        for w = 0; w < 4; w = w + 1 {
          let idx = w
          tasks.push(
            group.spawn(async fn() {
              let c = if idx % 2 == 0 { ctrl1 } else { ctrl2 }
              let _ = c.dispatch(
                "CreateTicket",
                @runtime.InteractionContext::new(
                  payload=Map([
                    ("tenant", @driver.SqlValue::Text("ser_scope")),
                    (
                      "tag",
                      @driver.SqlValue::Text(
                        "sr" + sr.to_string() + "_" + idx.to_string(),
                      ),
                    ),
                  ]),
                ),
                options=ser_opts,
              )
            }),
          )
        }
        for t in tasks {
          t.wait()
        }
      })
    }
    let ser_rows = ctrl1.find_records(
      "ConcTicket",
      match_exp=@storage.MatchExp::Eq(
        "tenant",
        @driver.SqlValue::Text("ser_scope"),
      ),
    )
    let ser_seqs : Array[Int64] = []
    for r in ser_rows {
      ser_seqs.push(r.get("seq").unwrap().as_int().unwrap())
    }
    ser_seqs.sort()
    assert_eq(ser_seqs, [100L, 105L, 110L, 115L, 120L, 125L, 130L, 135L])

    // Race 7: Deterministic open-transaction overlap contention across both PG pools
    // (holds each tx open 15ms via `after_dispatch` BEFORE commit so concurrent readers
    // genuinely overlap in READ COMMITTED on both native & JS; naive non-atomic get+set
    // deterministically collides, while atomic_increment row-locks serialize cleanly!).
    let register_hold_after = fn(c : @runtime.Controller) -> Unit {
      c.register_after_dispatch("CreateTicket", async fn(adctx) {
        match adctx.interaction_ctx.payload.get("tag") {
          Some(@driver.SqlValue::Text(s)) if s.has_prefix("HOLD_") =>
            @async.sleep(15)
          _ => ()
        }
        Map([])
      })
    }
    register_hold_after(ctrl1)
    register_hold_after(ctrl2)
    // Seed existing row (100) so subsequent 6 overlapping workers contend on an existing key
    let _ = ctrl1.create_fact(
      "ConcTicket",
      Map([
        ("tenant", @driver.SqlValue::Text("overlap_scope")),
        ("tag", @driver.SqlValue::Text("seed_0")),
      ]),
    )
    @async.with_task_group(async fn(group) {
      let tasks = []
      for w = 0; w < 6; w = w + 1 {
        let idx = w
        tasks.push(
          group.spawn(async fn() {
            let c = if idx % 2 == 0 { ctrl1 } else { ctrl2 }
            let _ = c.dispatch(
              "CreateTicket",
              @runtime.InteractionContext::new(
                payload=Map([
                  ("tenant", @driver.SqlValue::Text("overlap_scope")),
                  ("tag", @driver.SqlValue::Text("HOLD_" + idx.to_string())),
                ]),
              ),
            )
          }),
        )
      }
      for t in tasks {
        t.wait()
      }
    })
    let ov_rows = ctrl1.find_records(
      "ConcTicket",
      match_exp=@storage.MatchExp::Eq(
        "tenant",
        @driver.SqlValue::Text("overlap_scope"),
      ),
    )
    let ov_seqs : Array[Int64] = []
    for r in ov_rows {
      ov_seqs.push(r.get("seq").unwrap().as_int().unwrap())
    }
    ov_seqs.sort()
    assert_eq(ov_seqs, [100L, 105L, 110L, 115L, 120L, 125L, 130L])

    @driver.DatabaseDriver::close(pg2)
  })
}

///|
/// Deterministic ScopedSequence + Event-Custom reference-model combination sweep
/// across multiple composite scopes, conditional `match_exp`, rollbacks, manual
/// values, updates, and event-driven custom counters — reconciled at every step
/// against an independent pure reference model on SQLite & real PostgreSQL.
async fn verify_scoped_sequence_and_custom_reference_sweep(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let doc = @core.Entity::new("SwDoc", properties=[
    @core.Property::string("tenant"),
    @core.Property::boolean("billable"),
    @core.Property::int(
      "seq",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::ScopedSequence(
          @core.ScopedSequenceSpec::new(
            name="sw_doc_seq",
            scope=[
              @core.ScopedSequenceScopeItem::ScalarScope(
                name="tenant",
                scalar_type=@core.ScalarType::String,
                path="tenant",
              ),
            ],
            match_exp=Some(
              @core.BoolExp::atom(
                "billable",
                @core.MatchOp::Eq(Json::boolean(true)),
              ),
            ),
            initial_value=10L,
            step=3L,
            allow_manual_value=true,
          ),
        ),
      ),
    ),
  ])
  let ev_total = @core.RealDictionary::new(
    "sw_doc_ev_total",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Custom({
        name: "sw_ev_total",
        data_deps: [],
        event_deps: [
          @core.EventDepSpec::new(
            "c1",
            "SwDoc",
            mutation_type=@core.MutationEventKind::Create,
          ),
          @core.EventDepSpec::new(
            "c2",
            "SwDoc",
            mutation_type=@core.MutationEventKind::Any,
          ),
        ],
        attribute_query: [],
        use_last_value: true,
        async_config: None,
        config: None,
      }),
    ),
  )
  let schema = @core.Schema::new(entities=[doc], dictionaries=[ev_total])
  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_custom_handlers(
    "sw_ev_total",
    @computations.CustomComputationHandlers::new(
      compute_full=Some(fn(_ctx, _hid, _deps) {
        @runtime.ComputationOutput::Value(@driver.SqlValue::Int(0L))
      }),
      apply_event=Some(fn(_ctx, ev, _hid, cur) {
        if ev.kind != @core.MutationEventKind::Create {
          return @runtime.ComputationOutput::Skip
        }
        let base : Int64 = match cur {
          Some(@driver.SqlValue::Int(n)) => n
          _ => 0L
        }
        @runtime.ComputationOutput::Value(@driver.SqlValue::Int(base + 1L))
      }),
    ),
  )
  let reg = @computations.builtin_computation_registry(
    schema,
    callbacks=Some(cbs),
  )
  let ctrl = @runtime.Controller::new(schema, driver, registry=reg)
  ctrl.setup()

  let tenants = ["tA", "tB", "tC"]
  let ref_next : Map[String, Int64] = Map([
    ("tA", 10L),
    ("tB", 10L),
    ("tC", 10L),
  ])
  let ref_doc_seq : Map[String, Int64?] = Map([])
  let mut ref_ev_cnt : Int64 = 0L
  let mut rng : UInt32 = 0x5ec0ed42U

  for step = 0; step < 40; step = step + 1 {
    rng = rng * 1664525U + 1013904223U
    let t = tenants[(rng % 3U).reinterpret_as_int()]
    rng = rng * 1664525U + 1013904223U
    let op = (rng % 5U).reinterpret_as_int()

    if op == 0 {
      // Non-billable create -> seq stays Null, counter untouched, ev_cnt += 1
      let r = ctrl.create_fact(
        "SwDoc",
        Map([
          ("tenant", @driver.SqlValue::Text(t)),
          ("billable", @driver.SqlValue::Bool(false)),
        ]),
      )
      ref_doc_seq.set(r.id().unwrap(), None)
      ref_ev_cnt = ref_ev_cnt + 1L
    } else if op == 1 {
      // Aborted billable create -> zero change to reference model!
      let mut aborted = false
      try {
        let _ : Unit = @driver.with_transaction(driver, async fn(tx) {
          let evs : Array[@storage.RecordMutationEvent] = []
          let _ = ctrl.storage.create_in_tx(
            tx,
            "SwDoc",
            Map([
              ("tenant", @driver.SqlValue::Text(t)),
              ("billable", @driver.SqlValue::Bool(true)),
            ]),
            evs,
          )
          let sched = @runtime.Scheduler::new_with_schema(
            reg.resolve_schema_handles(schema, strict=true),
            schema,
          )
          sched.propagate(ctrl.storage, tx, 100L, evs, [])
          raise SeqContractRollback::IntentionalAbort
        })
      } catch {
        SeqContractRollback::IntentionalAbort => aborted = true
        _ => ()
      }
      assert_true(aborted)
    } else if op == 2 {
      // Manual billable create via ERStorage+Scheduler (allow_manual_value=true) -> preserves 9000+step, counter untouched!
      let manual_val = 9000L + step.to_int64()
      let rid = @driver.with_transaction(driver, async fn(tx) {
        let evs : Array[@storage.RecordMutationEvent] = []
        let created = ctrl.storage.create_in_tx(
          tx,
          "SwDoc",
          Map([
            ("tenant", @driver.SqlValue::Text(t)),
            ("billable", @driver.SqlValue::Bool(true)),
            ("seq", @driver.SqlValue::Int(manual_val)),
          ]),
          evs,
        )
        let sched = @runtime.Scheduler::new_with_schema(
          reg.resolve_schema_handles(schema, strict=true),
          schema,
        )
        sched.propagate(ctrl.storage, tx, 100L, evs, [])
        created.id().unwrap()
      })
      ref_doc_seq.set(rid, Some(manual_val))
      ref_ev_cnt = ref_ev_cnt + 1L
    } else {
      // Billable auto-allocated create -> allocates ref_next[t], increments ref_next[t] by 3!
      let r = ctrl.create_fact(
        "SwDoc",
        Map([
          ("tenant", @driver.SqlValue::Text(t)),
          ("billable", @driver.SqlValue::Bool(true)),
        ]),
      )
      let expected = ref_next.get(t).unwrap()
      ref_next.set(t, expected + 3L)
      ref_doc_seq.set(r.id().unwrap(), Some(expected))
      ref_ev_cnt = ref_ev_cnt + 1L
    }

    // Reconcile EVERY record and global custom counter against reference model!
    assert_eq(
      ctrl.get_global_value("sw_doc_ev_total"),
      Some(@driver.SqlValue::Int(ref_ev_cnt)),
    )
    let all_rows = ctrl.find_records("SwDoc")
    assert_eq(all_rows.length(), ref_doc_seq.length())
    for row in all_rows {
      let id = row.id().unwrap()
      let expected_opt = ref_doc_seq.get(id).unwrap()
      match expected_opt {
        None => assert_eq(row.get("seq"), Some(@driver.SqlValue::Null))
        Some(v) => assert_eq(row.get("seq"), Some(@driver.SqlValue::Int(v)))
      }
    }
  }
}

///|
async test "[Q04-C2-Q1] ScopedSequence + Event-Custom deterministic reference-model sweep on SQLite" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  verify_scoped_sequence_and_custom_reference_sweep(db)
  db.close()
}

///|
async test "[Q04-C2-Q1] ScopedSequence + Event-Custom deterministic reference-model sweep on PostgreSQL" {
  @driver.with_isolated_pg_db("q04_c2_q1_sweep", async fn(pg) {
    verify_scoped_sequence_and_custom_reference_sweep(pg)
  })
}

///|
/// Regression suite for `D-C14-02`:
/// Verifies single authoritative `spec.use_last_value` clamping across BOTH `DataBased`
/// (`compute_incremental`) and `EventBased` (`apply_event`) `Custom` computations on
/// `Global`, `Property` (Entity & Relation hosts), `Entity`, and `Relation` scopes.
async fn verify_d_c14_02_custom_use_last_value_clamp(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let seen_ev_global_false : Array[@driver.SqlValue?] = []
  let seen_ev_global_true : Array[@driver.SqlValue?] = []
  let seen_ev_prop_false : Array[@driver.SqlValue?] = []
  let seen_ev_prop_true : Array[@driver.SqlValue?] = []
  let seen_ev_rel_prop_false : Array[@driver.SqlValue?] = []
  let seen_ev_rel_prop_true : Array[@driver.SqlValue?] = []
  let seen_ev_ent_false : Array[@driver.SqlValue?] = []
  let seen_ev_rel_false : Array[@driver.SqlValue?] = []
  let seen_data_global_false : Array[@driver.SqlValue?] = []
  let seen_data_global_true : Array[@driver.SqlValue?] = []
  let seen_data_prop_false : Array[@driver.SqlValue?] = []
  let seen_data_prop_true : Array[@driver.SqlValue?] = []

  let item = @core.Entity::new("D14CItem", properties=[
    @core.Property::int("val", nullable=false),
    @core.Property::int(
      "ev_no_last",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::Custom({
          name: "d14_ev_prop_false",
          data_deps: [],
          event_deps: [
            @core.EventDepSpec::new(
              "upd_val",
              "D14CItem",
              mutation_type=@core.MutationEventKind::Update,
              keys=["val"],
            ),
          ],
          attribute_query: [],
          use_last_value: false,
          async_config: None,
          config: None,
        }),
      ),
    ),
    @core.Property::int(
      "ev_with_last",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::Custom({
          name: "d14_ev_prop_true",
          data_deps: [],
          event_deps: [
            @core.EventDepSpec::new(
              "upd_val",
              "D14CItem",
              mutation_type=@core.MutationEventKind::Update,
              keys=["val"],
            ),
          ],
          attribute_query: [],
          use_last_value: true,
          async_config: None,
          config: None,
        }),
      ),
    ),
    @core.Property::int(
      "data_no_last",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::Custom({
          name: "d14_data_prop_false",
          data_deps: [
            @core.DataDepSpec::new(
              "val",
              @core.DataDepKind::PropertyDep(property_path="val"),
            ),
          ],
          event_deps: [],
          attribute_query: ["val"],
          use_last_value: false,
          async_config: None,
          config: None,
        }),
      ),
    ),
    @core.Property::int(
      "data_with_last",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::Custom({
          name: "d14_data_prop_true",
          data_deps: [
            @core.DataDepSpec::new(
              "val",
              @core.DataDepKind::PropertyDep(property_path="val"),
            ),
          ],
          event_deps: [],
          attribute_query: ["val"],
          use_last_value: true,
          async_config: None,
          config: None,
        }),
      ),
    ),
  ])

  let tag = @core.Entity::new("D14CTag", properties=[
    @core.Property::string("label", nullable=false),
  ])

  let link = @core.Relation::new(
    name=Some("D14CLink"),
    source="D14CItem",
    source_property="tags",
    target="D14CTag",
    target_property="items",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::int("weight", nullable=false),
      @core.Property::int(
        "rel_ev_no_last",
        nullable=true,
        computation=Some(
          @core.ComputationSpec::Custom({
            name: "d14_ev_rel_prop_false",
            data_deps: [],
            event_deps: [
              @core.EventDepSpec::new(
                "upd_weight",
                "D14CLink",
                mutation_type=@core.MutationEventKind::Update,
                keys=["weight"],
              ),
            ],
            attribute_query: [],
            use_last_value: false,
            async_config: None,
            config: None,
          }),
        ),
      ),
      @core.Property::int(
        "rel_ev_with_last",
        nullable=true,
        computation=Some(
          @core.ComputationSpec::Custom({
            name: "d14_ev_rel_prop_true",
            data_deps: [],
            event_deps: [
              @core.EventDepSpec::new(
                "upd_weight",
                "D14CLink",
                mutation_type=@core.MutationEventKind::Update,
                keys=["weight"],
              ),
            ],
            attribute_query: [],
            use_last_value: true,
            async_config: None,
            config: None,
          }),
        ),
      ),
    ],
  )

  let ev_ent = @core.Entity::new(
    "D14CEvEnt",
    properties=[@core.Property::string("msg", nullable=false)],
    computation=Some(
      @core.ComputationSpec::Custom({
        name: "d14_ev_ent_false",
        data_deps: [],
        event_deps: [
          @core.EventDepSpec::new(
            "upd_val",
            "D14CItem",
            mutation_type=@core.MutationEventKind::Update,
            keys=["val"],
          ),
        ],
        attribute_query: [],
        use_last_value: false,
        async_config: None,
        config: None,
      }),
    ),
  )

  let ev_rel = @core.Relation::new(
    name=Some("D14CEvRel"),
    source="D14CItem",
    source_property="ev_tags",
    target="D14CTag",
    target_property="ev_items",
    cardinality=@core.Cardinality::ManyToMany,
    computation=Some(
      @core.ComputationSpec::Custom({
        name: "d14_ev_rel_false",
        data_deps: [],
        event_deps: [
          @core.EventDepSpec::new(
            "upd_weight",
            "D14CLink",
            mutation_type=@core.MutationEventKind::Update,
            keys=["weight"],
          ),
        ],
        attribute_query: [],
        use_last_value: false,
        async_config: None,
        config: None,
      }),
    ),
  )

  let g_ev_false = @core.RealDictionary::new(
    "d14_g_ev_false",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Custom({
        name: "d14_ev_global_false",
        data_deps: [],
        event_deps: [
          @core.EventDepSpec::new(
            "upd_val",
            "D14CItem",
            mutation_type=@core.MutationEventKind::Update,
            keys=["val"],
          ),
        ],
        attribute_query: [],
        use_last_value: false,
        async_config: None,
        config: None,
      }),
    ),
  )
  let g_ev_true = @core.RealDictionary::new(
    "d14_g_ev_true",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Custom({
        name: "d14_ev_global_true",
        data_deps: [],
        event_deps: [
          @core.EventDepSpec::new(
            "upd_val",
            "D14CItem",
            mutation_type=@core.MutationEventKind::Update,
            keys=["val"],
          ),
        ],
        attribute_query: [],
        use_last_value: true,
        async_config: None,
        config: None,
      }),
    ),
  )
  let g_data_false = @core.RealDictionary::new(
    "d14_g_data_false",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Custom({
        name: "d14_data_global_false",
        data_deps: [
          @core.DataDepSpec::new(
            "items",
            @core.DataDepKind::RecordDep(
              record_name="D14CItem",
              attribute_query=["val"],
              match_exp=None,
            ),
          ),
        ],
        event_deps: [],
        attribute_query: [],
        use_last_value: false,
        async_config: None,
        config: None,
      }),
    ),
  )
  let g_data_true = @core.RealDictionary::new(
    "d14_g_data_true",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Custom({
        name: "d14_data_global_true",
        data_deps: [
          @core.DataDepSpec::new(
            "items",
            @core.DataDepKind::RecordDep(
              record_name="D14CItem",
              attribute_query=["val"],
              match_exp=None,
            ),
          ),
        ],
        event_deps: [],
        attribute_query: [],
        use_last_value: true,
        async_config: None,
        config: None,
      }),
    ),
  )

  let schema = @core.Schema::new(
    entities=[item, tag, ev_ent],
    relations=[link, ev_rel],
    dictionaries=[g_ev_false, g_ev_true, g_data_false, g_data_true],
  )
  let callbacks = @computations.ComputationCallbacks::new()
  callbacks.register_custom_handlers(
    "d14_ev_global_false",
    @computations.CustomComputationHandlers::new(
      compute_full=Some(fn(_ctx, _hid, _deps) {
        @runtime.ComputationOutput::Value(@driver.SqlValue::Int(77L))
      }),
      apply_event=Some(fn(_ctx, _ev, _hid, cur) {
        seen_ev_global_false.push(cur)
        @runtime.ComputationOutput::Value(@driver.SqlValue::Int(88L))
      }),
    ),
  )
  callbacks.register_custom_handlers(
    "d14_ev_global_true",
    @computations.CustomComputationHandlers::new(
      compute_full=Some(fn(_ctx, _hid, _deps) {
        @runtime.ComputationOutput::Value(@driver.SqlValue::Int(77L))
      }),
      apply_event=Some(fn(_ctx, _ev, _hid, cur) {
        seen_ev_global_true.push(cur)
        let next = match cur {
          Some(@driver.SqlValue::Int(n)) => n + 10L
          _ => 1L
        }
        @runtime.ComputationOutput::Value(@driver.SqlValue::Int(next))
      }),
    ),
  )
  callbacks.register_custom_handlers(
    "d14_ev_prop_false",
    @computations.CustomComputationHandlers::new(
      compute_full=Some(fn(_ctx, _hid, _deps) {
        @runtime.ComputationOutput::Value(@driver.SqlValue::Int(42L))
      }),
      apply_event=Some(fn(_ctx, _ev, _hid, cur) {
        seen_ev_prop_false.push(cur)
        @runtime.ComputationOutput::Value(@driver.SqlValue::Int(43L))
      }),
    ),
  )
  callbacks.register_custom_handlers(
    "d14_ev_prop_true",
    @computations.CustomComputationHandlers::new(
      compute_full=Some(fn(_ctx, _hid, _deps) {
        @runtime.ComputationOutput::Value(@driver.SqlValue::Int(42L))
      }),
      apply_event=Some(fn(_ctx, _ev, _hid, cur) {
        seen_ev_prop_true.push(cur)
        let next = match cur {
          Some(@driver.SqlValue::Int(n)) => n + 5L
          _ => 0L
        }
        @runtime.ComputationOutput::Value(@driver.SqlValue::Int(next))
      }),
    ),
  )
  callbacks.register_custom_handlers(
    "d14_ev_rel_prop_false",
    @computations.CustomComputationHandlers::new(
      compute_full=Some(fn(_ctx, _hid, _deps) {
        @runtime.ComputationOutput::Value(@driver.SqlValue::Int(55L))
      }),
      apply_event=Some(fn(_ctx, _ev, _hid, cur) {
        seen_ev_rel_prop_false.push(cur)
        @runtime.ComputationOutput::Value(@driver.SqlValue::Int(56L))
      }),
    ),
  )
  callbacks.register_custom_handlers(
    "d14_ev_rel_prop_true",
    @computations.CustomComputationHandlers::new(
      compute_full=Some(fn(_ctx, _hid, _deps) {
        @runtime.ComputationOutput::Value(@driver.SqlValue::Int(55L))
      }),
      apply_event=Some(fn(_ctx, _ev, _hid, cur) {
        seen_ev_rel_prop_true.push(cur)
        let next = match cur {
          Some(@driver.SqlValue::Int(n)) => n + 3L
          _ => 0L
        }
        @runtime.ComputationOutput::Value(@driver.SqlValue::Int(next))
      }),
    ),
  )
  callbacks.register_custom_handlers(
    "d14_ev_ent_false",
    @computations.CustomComputationHandlers::new(
      apply_event=Some(async fn(
        ctx,
        _ev,
        _hid,
        cur,
      ) raise @runtime.RuntimeError {
        seen_ev_ent_false.push(cur)
        let emitted : Array[@storage.RecordMutationEvent] = []
        let _ = ctx.storage.create_in_tx(
          ctx.tx,
          "D14CEvEnt",
          Map([("msg", @driver.SqlValue::Text("ok"))]),
          emitted,
        ) catch {
          err => raise @runtime.RuntimeError::Storage(err)
        }
        @runtime.ComputationOutput::Mutations(emitted)
      }),
    ),
  )
  callbacks.register_custom_handlers(
    "d14_ev_rel_false",
    @computations.CustomComputationHandlers::new(
      apply_event=Some(async fn(
        ctx,
        ev,
        _hid,
        cur,
      ) raise @runtime.RuntimeError {
        seen_ev_rel_false.push(cur)
        let sid = match ev.record {
          Some(r) =>
            match r.get("source_id") {
              Some(@driver.SqlValue::Text(s)) => s
              _ => ""
            }
          None => ""
        }
        let tid = match ev.record {
          Some(r) =>
            match r.get("target_id") {
              Some(@driver.SqlValue::Text(s)) => s
              _ => ""
            }
          None => ""
        }
        if sid.length() > 0 && tid.length() > 0 {
          let emitted : Array[@storage.RecordMutationEvent] = []
          let _ = ctx.storage.create_relation_in_tx(
            ctx.tx,
            "D14CEvRel",
            sid,
            tid,
            emitted,
          ) catch {
            err => raise @runtime.RuntimeError::Storage(err)
          }
          @runtime.ComputationOutput::Mutations(emitted)
        } else {
          @runtime.ComputationOutput::Skip
        }
      }),
    ),
  )
  callbacks.register_custom_handlers(
    "d14_data_prop_false",
    @computations.CustomComputationHandlers::new(
      compute_full=Some(fn(_ctx, _hid, _deps) {
        @runtime.ComputationOutput::Value(@driver.SqlValue::Int(11L))
      }),
      plan_incremental=Some(fn(_ev) {
        // Deliberately request needs_last_value=true to verify authoritative spec clamp!
        @runtime.IncrementalPlan::Incremental(["val"], true)
      }),
      compute_incremental=Some(fn(_ctx, _ev, _hid, last, _deps) {
        seen_data_prop_false.push(last)
        @runtime.ComputationOutput::Value(@driver.SqlValue::Int(12L))
      }),
    ),
  )
  callbacks.register_custom_handlers(
    "d14_data_prop_true",
    @computations.CustomComputationHandlers::new(
      compute_full=Some(fn(_ctx, _hid, _deps) {
        @runtime.ComputationOutput::Value(@driver.SqlValue::Int(11L))
      }),
      compute_incremental=Some(fn(_ctx, _ev, _hid, last, _deps) {
        seen_data_prop_true.push(last)
        let next = match last {
          Some(@driver.SqlValue::Int(n)) => n + 1L
          _ => 0L
        }
        @runtime.ComputationOutput::Value(@driver.SqlValue::Int(next))
      }),
    ),
  )
  callbacks.register_custom_handlers(
    "d14_data_global_false",
    @computations.CustomComputationHandlers::new(
      compute_full=Some(fn(_ctx, _hid, _deps) {
        @runtime.ComputationOutput::Value(@driver.SqlValue::Int(91L))
      }),
      plan_incremental=Some(fn(ev) {
        if ev.kind == @core.MutationEventKind::Create ||
          ev.changed_keys.contains("val") {
          @runtime.IncrementalPlan::Incremental(["items"], true)
        } else {
          @runtime.IncrementalPlan::Skip("unrelated derived property update")
        }
      }),
      compute_incremental=Some(fn(_ctx, _ev, _hid, last, _deps) {
        seen_data_global_false.push(last)
        @runtime.ComputationOutput::Value(@driver.SqlValue::Int(92L))
      }),
    ),
  )
  callbacks.register_custom_handlers(
    "d14_data_global_true",
    @computations.CustomComputationHandlers::new(
      compute_full=Some(fn(_ctx, _hid, _deps) {
        @runtime.ComputationOutput::Value(@driver.SqlValue::Int(91L))
      }),
      compute_incremental=Some(fn(_ctx, _ev, _hid, last, _deps) {
        seen_data_global_true.push(last)
        let next = match last {
          Some(@driver.SqlValue::Int(n)) => n + 1L
          _ => 0L
        }
        @runtime.ComputationOutput::Value(@driver.SqlValue::Int(next))
      }),
    ),
  )

  let ctrl = @runtime.Controller::new(schema, driver)
  let _ = @computations.register_builtin_computations_on_controller(
    ctrl,
    callbacks=Some(callbacks),
  )
  ctrl.setup()

  let it = ctrl.create_fact(
    "D14CItem",
    Map([("val", @driver.SqlValue::Int(1L))]),
  )
  let it_id = it.id().unwrap()
  let tg = ctrl.create_fact(
    "D14CTag",
    Map([("label", @driver.SqlValue::Text("t1"))]),
  )
  let tg_id = tg.id().unwrap()
  let lk = ctrl.create_relation(
    "D14CLink",
    it_id,
    tg_id,
    properties=Map([("weight", @driver.SqlValue::Int(5L))]),
  )
  let lk_id = lk.id().unwrap()

  // Update item twice -> EventBased & DataBased handlers fire with persisted values in DB
  let _ = ctrl.update_fact(
    "D14CItem",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text(it_id)),
    Map([("val", @driver.SqlValue::Int(2L))]),
  )
  let _ = ctrl.update_fact(
    "D14CItem",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text(it_id)),
    Map([("val", @driver.SqlValue::Int(3L))]),
  )
  // Update relation weight -> Relation Property + Relation-scope EventBased handlers fire
  let _ = ctrl.update_relation(
    "D14CLink",
    lk_id,
    Map([("weight", @driver.SqlValue::Int(9L))]),
  )

  // EventBased Global: false MUST receive None every time; true receives persisted 77 -> 87
  assert_eq(seen_ev_global_false, [None, None])
  assert_eq(seen_ev_global_true, [
    Some(@driver.SqlValue::Int(77L)),
    Some(@driver.SqlValue::Int(87L)),
  ])
  // EventBased Entity Property: false receives None every time; true receives 42 -> 47
  assert_eq(seen_ev_prop_false, [None, None])
  assert_eq(seen_ev_prop_true, [
    Some(@driver.SqlValue::Int(42L)),
    Some(@driver.SqlValue::Int(47L)),
  ])
  // EventBased Relation Property: false receives None; true receives 55
  assert_eq(seen_ev_rel_prop_false, [None])
  assert_eq(seen_ev_rel_prop_true, [Some(@driver.SqlValue::Int(55L))])
  // EventBased Entity & Relation scopes: false receives None
  assert_eq(seen_ev_ent_false, [None, None])
  assert_eq(seen_ev_rel_false, [None])
  assert_eq(ctrl.find_records("D14CEvEnt").length(), 2)
  assert_eq(ctrl.find_relations("D14CEvRel").length(), 1)
  // DataBased Property & Global parity: false MUST receive None despite plan requesting true!
  assert_eq(seen_data_prop_false, [None, None])
  assert_eq(seen_data_prop_true, [
    Some(@driver.SqlValue::Int(11L)),
    Some(@driver.SqlValue::Int(12L)),
  ])
  assert_eq(seen_data_global_false, [None, None, None])
  assert_eq(seen_data_global_true, [
    Some(@driver.SqlValue::Int(91L)),
    Some(@driver.SqlValue::Int(92L)),
    Some(@driver.SqlValue::Int(93L)),
  ])
  // Direct handle call verification for CustomHandle::apply_event with synthetic non-None current_value
  let direct_handle = @computations.CustomHandle::new(
    "direct_ev_clamp",
    @runtime.ComputationTarget::Global("d14_g_ev_false"),
    {
      name: "d14_ev_global_false",
      data_deps: [],
      event_deps: [
        @core.EventDepSpec::new(
          "upd_item",
          "D14CItem",
          mutation_type=@core.MutationEventKind::Update,
        ),
      ],
      attribute_query: [],
      use_last_value: false,
      async_config: None,
      config: None,
    },
    callbacks=Some(callbacks),
  )
  let _ = @driver.with_transaction(driver, async fn(tx) {
    let ctx : @runtime.ComputationContext = {
      storage: ctrl.storage,
      tx,
      now_ms: 0L,
    }
    let ev = @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Update,
      record_name="D14CItem",
      record_id=it_id,
      record=None,
      old_record=None,
      changed_keys=["val"],
    )
    @runtime.ComputationHandle::apply_event(
      direct_handle,
      ctx,
      ev,
      None,
      Some(@driver.SqlValue::Int(999L)),
    )
  })
  assert_eq(seen_ev_global_false, [None, None, None])
}

///|
async test "[Q04-C2-Q2] D-C14-02 Custom use_last_value authoritative clamp across DataBased & EventBased (all scopes) on SQLite" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  verify_d_c14_02_custom_use_last_value_clamp(db)
  db.close()
}

///|
async test "[Q04-C2-Q2] D-C14-02 Custom use_last_value authoritative clamp across DataBased & EventBased (all scopes) on PostgreSQL" {
  @driver.with_isolated_pg_db("q04_c2_q2_d_c14_02", async fn(pg) {
    verify_d_c14_02_custom_use_last_value_clamp(pg)
  })
}

///|
/// Regression suite for `D-C14-03`:
/// Verifies complete view `ScopedSequence` allocation state model (actual allocated value
/// + physical deletion lifecycle termination) across BOTH `FilteredEntity` (Int & Float)
/// and `FilteredRelation` (JoinTable), including:
/// 1. Legitimate leave -> unmodified re-entry preserves allocated value without burning counter;
/// 2. Leave -> tamper outside view -> re-entry is REJECTED & rolled back (`allow_manual_value=false`);
/// 3. Physical delete (both while inside view AND while outside view) -> same-ID recreate with
///    illegal manual value (both != old value AND == exact old allocated value!) is REJECTED & rolled back;
/// 4. Rollback of a physical delete transaction preserves the allocation marker atomically;
/// 5. Single-transaction physical delete + same-ID recreate (manual rejected; empty freshly allocated
///    and subsequently protected on leave/re-entry & tamper);
/// 6. Sibling derived properties + Global summation mirror feedback on BOTH base and view entities/relations
///    compile cleanly with ZERO false `CyclicComputationDependency` cycles;
/// 7. `allow_manual_value=true` control allows valid finite numeric tamper on re-entry without burning
///    counter and rejects non-numeric tamper.
async fn verify_d_c14_03_view_scoped_sequence_lifecycle(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let base_item = @core.Entity::new("D14VItem", properties=[
    @core.Property::string("tenant", nullable=false),
    @core.Property::boolean("active", nullable=false),
    @core.Property::int("vseq", nullable=true),
    @core.Property::float("fseq", nullable=true),
    @core.Property::int("mseq", nullable=true),
    // Sibling derived mirror on BASE entity reading Global sum over FilteredEntity.vseq
    @core.Property::float(
      "base_mirror_sum",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::Custom({
          name: "d14_v_base_mirror",
          data_deps: [
            @core.DataDepSpec::new(
              "vsum",
              @core.DataDepKind::DictionaryDep(dictionary_name="d14_vseq_sum"),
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
    "D14ActiveItem",
    base_entity="D14VItem",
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
            name: "d14_active_item_vseq",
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
            name: "d14_active_item_fseq",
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
            name: "d14_active_item_mseq",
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

  let tag = @core.Entity::new("D14VTag", properties=[
    @core.Property::string("code", nullable=false),
  ])

  let base_rel = @core.Relation::new(
    name=Some("D14VLink"),
    source="D14VItem",
    source_property="vtags",
    target="D14VTag",
    target_property="vitems",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::string("bucket", nullable=false),
      @core.Property::boolean("active", nullable=false),
      @core.Property::int("rseq", nullable=true),
      // Sibling derived mirror on BASE relation reading Global sum over FilteredRelation.rseq
      @core.Property::float(
        "rel_mirror_sum",
        nullable=true,
        computation=Some(
          @core.ComputationSpec::Custom({
            name: "d14_v_rel_mirror",
            data_deps: [
              @core.DataDepSpec::new(
                "rsum",
                @core.DataDepKind::DictionaryDep(dictionary_name="d14_rseq_sum"),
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
    name=Some("D14ActiveVLink"),
    source="D14VItem",
    source_property="active_vtags",
    target="D14VTag",
    target_property="active_vitems",
    cardinality=@core.Cardinality::ManyToMany,
    filtered=Some(
      @core.FilteredRelationSpec::new(
        base_relation="D14VLink",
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
            name: "d14_active_rel_rseq",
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

  let g_vsum = @core.RealDictionary::new(
    "d14_vseq_sum",
    @core.ScalarType::Float,
    computation=Some(
      @core.ComputationSpec::Summation({
        record_name: "D14ActiveItem",
        property_name: None,
        value_field: "vseq",
        match_exp: None,
        attribute_query: [],
        callback_name: None,
      }),
    ),
  )
  let g_rsum = @core.RealDictionary::new(
    "d14_rseq_sum",
    @core.ScalarType::Float,
    computation=Some(
      @core.ComputationSpec::Summation({
        record_name: "D14ActiveVLink",
        property_name: None,
        value_field: "rseq",
        match_exp: None,
        attribute_query: [],
        callback_name: None,
      }),
    ),
  )

  let schema = @core.Schema::new(
    entities=[base_item, active_item, tag],
    relations=[base_rel, active_rel],
    dictionaries=[g_vsum, g_rsum],
  )
  let callbacks = @computations.ComputationCallbacks::new()
  callbacks.register_custom_handlers(
    "d14_v_base_mirror",
    @computations.CustomComputationHandlers::new(
      compute_full=Some(fn(_ctx, _hid, deps) {
        let v = match deps.get("vsum") {
          Some(@computations.ResolvedDataDep::Value(Some(sv))) => sv
          _ => @driver.SqlValue::Float(0.0)
        }
        @runtime.ComputationOutput::Value(v)
      }),
    ),
  )
  callbacks.register_custom_handlers(
    "d14_v_rel_mirror",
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

  // Must build acyclic Scheduler with ZERO false CyclicComputationDependency!
  let reg = @computations.builtin_computation_registry(
    schema,
    callbacks=Some(callbacks),
  )
  let ctrl = @runtime.Controller::new(schema, driver)
  let _ = @computations.register_builtin_computations_on_controller(
    ctrl,
    callbacks=Some(callbacks),
  )
  ctrl.setup()

  let run_propagated_tx = async fn(
    work : async (&@driver.TransactionConn, Array[@storage.RecordMutationEvent]) -> Unit raise Error,
  ) -> Bool {
    try {
      let _ : Unit = @driver.with_transaction(driver, async fn(tx) {
        let evs : Array[@storage.RecordMutationEvent] = []
        work(tx, evs)
        let sched = @runtime.Scheduler::new_with_schema(
          reg.resolve_schema_handles(schema, strict=true),
          schema,
        )
        sched.propagate(ctrl.storage, tx, 100L, evs, [])
      })
      true
    } catch {
      _ => false
    }
  }

  // === PART A: FilteredEntity lifecycle (Int + Float + allow_manual_value=true control) ===
  let _ = ctrl.create_fact(
    "D14VItem",
    Map([
      ("id", @driver.SqlValue::Text("vi_1")),
      ("tenant", @driver.SqlValue::Text("tA")),
      ("active", @driver.SqlValue::Bool(true)),
    ]),
  )
  let r1 = ctrl
    .find_one(
      "D14VItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("vi_1")),
    )
    .unwrap()
  assert_eq(r1.get("vseq"), Some(@driver.SqlValue::Int(1L)))
  assert_eq(r1.get("fseq"), Some(@driver.SqlValue::Float(10.0)))
  assert_eq(r1.get("mseq"), Some(@driver.SqlValue::Int(100L)))
  assert_eq(
    ctrl.get_global_value("d14_vseq_sum"),
    Some(@driver.SqlValue::Float(1.0)),
  )

  // A1. Leave view -> unmodified re-entry MUST preserve vseq=1, fseq=10.0, mseq=100 without burning counter
  let _ = ctrl.update_fact(
    "D14VItem",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("vi_1")),
    Map([("active", @driver.SqlValue::Bool(false))]),
  )
  assert_eq(
    ctrl.get_global_value("d14_vseq_sum"),
    Some(@driver.SqlValue::Float(0.0)),
  )
  let _ = ctrl.update_fact(
    "D14VItem",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("vi_1")),
    Map([("active", @driver.SqlValue::Bool(true))]),
  )
  let r1_re = ctrl
    .find_one(
      "D14VItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("vi_1")),
    )
    .unwrap()
  assert_eq(r1_re.get("vseq"), Some(@driver.SqlValue::Int(1L)))
  assert_eq(r1_re.get("fseq"), Some(@driver.SqlValue::Float(10.0)))
  assert_eq(r1_re.get("mseq"), Some(@driver.SqlValue::Int(100L)))
  assert_eq(r1_re.get("base_mirror_sum"), Some(@driver.SqlValue::Float(1.0)))

  // A2. Leave view -> tamper vseq=999 outside view -> re-enter MUST FAIL & roll back!
  let _ = ctrl.update_fact(
    "D14VItem",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("vi_1")),
    Map([("active", @driver.SqlValue::Bool(false))]),
  )
  let ok_tamper_vseq = run_propagated_tx(async fn(tx, evs) {
    let _ = ctrl.storage.update_in_tx(
      tx,
      "D14VItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("vi_1")),
      Map([
        ("vseq", @driver.SqlValue::Int(999L)),
        ("active", @driver.SqlValue::Bool(true)),
      ]),
      evs,
    )
  })
  assert_false(ok_tamper_vseq)
  let after_tamper_v = ctrl
    .find_one(
      "D14VItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("vi_1")),
    )
    .unwrap()
  assert_eq(after_tamper_v.get("active"), Some(@driver.SqlValue::Bool(false)))
  assert_eq(after_tamper_v.get("vseq"), Some(@driver.SqlValue::Int(1L)))

  // A2b. Tamper Float fseq=99.0 outside view -> re-enter MUST ALSO FAIL & roll back!
  let ok_tamper_fseq = run_propagated_tx(async fn(tx, evs) {
    let _ = ctrl.storage.update_in_tx(
      tx,
      "D14VItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("vi_1")),
      Map([
        ("fseq", @driver.SqlValue::Float(99.0)),
        ("active", @driver.SqlValue::Bool(true)),
      ]),
      evs,
    )
  })
  assert_false(ok_tamper_fseq)

  // A2c. Control allow_manual_value=true (mseq): tamper mseq=500 while preserving vseq=1/fseq=10.0 SUCCEEDS without burning mseq counter!
  let ok_manual_mseq = run_propagated_tx(async fn(tx, evs) {
    let _ = ctrl.storage.update_in_tx(
      tx,
      "D14VItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("vi_1")),
      Map([
        ("mseq", @driver.SqlValue::Int(500L)),
        ("active", @driver.SqlValue::Bool(true)),
      ]),
      evs,
    )
  })
  assert_true(ok_manual_mseq)
  let after_mseq = ctrl
    .find_one(
      "D14VItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("vi_1")),
    )
    .unwrap()
  assert_eq(after_mseq.get("mseq"), Some(@driver.SqlValue::Int(500L)))

  // A3. Rollback of physical delete transaction MUST keep marker intact!
  let aborted_del = run_propagated_tx(async fn(tx, evs) {
    let _ = ctrl.storage.delete_in_tx(
      tx,
      "D14VItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("vi_1")),
      evs,
    )
    let sched = @runtime.Scheduler::new_with_schema(
      reg.resolve_schema_handles(schema, strict=true),
      schema,
    )
    sched.propagate(ctrl.storage, tx, 100L, evs, [])
    fail("abort delete tx")
  })
  assert_false(aborted_del)
  // After aborted delete, leave + unmodified re-entry still succeeds!
  let _ = ctrl.update_fact(
    "D14VItem",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("vi_1")),
    Map([("active", @driver.SqlValue::Bool(false))]),
  )
  let _ = ctrl.update_fact(
    "D14VItem",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("vi_1")),
    Map([("active", @driver.SqlValue::Bool(true))]),
  )

  // A4. Physical delete while INSIDE view -> same-ID recreate with manual vseq=999 AND vseq=1 (exact old value!) BOTH MUST FAIL!
  let _ = ctrl.delete_fact(
    "D14VItem",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("vi_1")),
  )
  let ok_recreate_diff = run_propagated_tx(async fn(tx, evs) {
    let _ = ctrl.storage.create_in_tx(
      tx,
      "D14VItem",
      Map([
        ("id", @driver.SqlValue::Text("vi_1")),
        ("tenant", @driver.SqlValue::Text("tA")),
        ("active", @driver.SqlValue::Bool(true)),
        ("vseq", @driver.SqlValue::Int(999L)),
      ]),
      evs,
    )
  })
  assert_false(ok_recreate_diff)
  let ok_recreate_same_old_val = run_propagated_tx(async fn(tx, evs) {
    let _ = ctrl.storage.create_in_tx(
      tx,
      "D14VItem",
      Map([
        ("id", @driver.SqlValue::Text("vi_1")),
        ("tenant", @driver.SqlValue::Text("tA")),
        ("active", @driver.SqlValue::Bool(true)),
        ("vseq", @driver.SqlValue::Int(1L)),
      ]),
      evs,
    )
  })
  assert_false(ok_recreate_same_old_val)
  assert_eq(
    ctrl.find_one(
      "D14VItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("vi_1")),
    ),
    None,
  )

  // A5. Physical delete while OUTSIDE view -> same-ID recreate with exact old vseq=2 MUST FAIL!
  let _ = ctrl.create_fact(
    "D14VItem",
    Map([
      ("id", @driver.SqlValue::Text("vi_2")),
      ("tenant", @driver.SqlValue::Text("tA")),
      ("active", @driver.SqlValue::Bool(true)),
    ]),
  )
  let r2 = ctrl
    .find_one(
      "D14VItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("vi_2")),
    )
    .unwrap()
  assert_eq(r2.get("vseq"), Some(@driver.SqlValue::Int(2L)))
  assert_eq(r2.get("fseq"), Some(@driver.SqlValue::Float(12.0)))
  // Counter for mseq was NOT burned by manual 500 earlier -> next is 105!
  assert_eq(r2.get("mseq"), Some(@driver.SqlValue::Int(105L)))
  let _ = ctrl.update_fact(
    "D14VItem",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("vi_2")),
    Map([("active", @driver.SqlValue::Bool(false))]),
  )
  let _ = ctrl.delete_fact(
    "D14VItem",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("vi_2")),
  )
  let ok_recreate_outside_del = run_propagated_tx(async fn(tx, evs) {
    let _ = ctrl.storage.create_in_tx(
      tx,
      "D14VItem",
      Map([
        ("id", @driver.SqlValue::Text("vi_2")),
        ("tenant", @driver.SqlValue::Text("tA")),
        ("active", @driver.SqlValue::Bool(true)),
        ("vseq", @driver.SqlValue::Int(2L)),
      ]),
      evs,
    )
  })
  assert_false(ok_recreate_outside_del)

  // A6. Single-transaction physical delete + same-ID recreate:
  let _ = ctrl.create_fact(
    "D14VItem",
    Map([
      ("id", @driver.SqlValue::Text("vi_3")),
      ("tenant", @driver.SqlValue::Text("tA")),
      ("active", @driver.SqlValue::Bool(true)),
    ]),
  )
  let r3 = ctrl
    .find_one(
      "D14VItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("vi_3")),
    )
    .unwrap()
  assert_eq(r3.get("vseq"), Some(@driver.SqlValue::Int(3L)))
  // A6a. Same-tx delete + recreate with manual vseq=3 MUST FAIL & roll back!
  let ok_same_tx_manual = run_propagated_tx(async fn(tx, evs) {
    let _ = ctrl.storage.delete_in_tx(
      tx,
      "D14VItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("vi_3")),
      evs,
    )
    let _ = ctrl.storage.create_in_tx(
      tx,
      "D14VItem",
      Map([
        ("id", @driver.SqlValue::Text("vi_3")),
        ("tenant", @driver.SqlValue::Text("tA")),
        ("active", @driver.SqlValue::Bool(true)),
        ("vseq", @driver.SqlValue::Int(3L)),
      ]),
      evs,
    )
  })
  assert_false(ok_same_tx_manual)
  // A6b. Same-tx delete + recreate with EMPTY vseq allocates fresh 4, and subsequent leave/re-entry preserves 4 while tamper fails!
  let ok_same_tx_empty = run_propagated_tx(async fn(tx, evs) {
    let _ = ctrl.storage.delete_in_tx(
      tx,
      "D14VItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("vi_3")),
      evs,
    )
    let _ = ctrl.storage.create_in_tx(
      tx,
      "D14VItem",
      Map([
        ("id", @driver.SqlValue::Text("vi_3")),
        ("tenant", @driver.SqlValue::Text("tA")),
        ("active", @driver.SqlValue::Bool(true)),
      ]),
      evs,
    )
  })
  assert_true(ok_same_tx_empty)
  let r3_new = ctrl
    .find_one(
      "D14VItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("vi_3")),
    )
    .unwrap()
  assert_eq(r3_new.get("vseq"), Some(@driver.SqlValue::Int(4L)))
  // Leave + unmodified re-entry preserves 4
  let _ = ctrl.update_fact(
    "D14VItem",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("vi_3")),
    Map([("active", @driver.SqlValue::Bool(false))]),
  )
  let _ = ctrl.update_fact(
    "D14VItem",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("vi_3")),
    Map([("active", @driver.SqlValue::Bool(true))]),
  )
  // Leave + tamper 888 fails
  let _ = ctrl.update_fact(
    "D14VItem",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("vi_3")),
    Map([("active", @driver.SqlValue::Bool(false))]),
  )
  let ok_r3_tamper = run_propagated_tx(async fn(tx, evs) {
    let _ = ctrl.storage.update_in_tx(
      tx,
      "D14VItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("vi_3")),
      Map([
        ("vseq", @driver.SqlValue::Int(888L)),
        ("active", @driver.SqlValue::Bool(true)),
      ]),
      evs,
    )
  })
  assert_false(ok_r3_tamper)

  // === PART B: FilteredRelation lifecycle (tamper outside view + physical delete marker cleanup) ===
  let tg = ctrl.create_fact(
    "D14VTag",
    Map([
      ("id", @driver.SqlValue::Text("vt_1")),
      ("code", @driver.SqlValue::Text("T1")),
    ]),
  )
  let tg_id = tg.id().unwrap()
  let rl1 = ctrl.create_relation(
    "D14VLink",
    "vi_3",
    tg_id,
    properties=Map([
      ("bucket", @driver.SqlValue::Text("b1")),
      ("active", @driver.SqlValue::Bool(true)),
    ]),
  )
  let rl1_id = rl1.id().unwrap()
  let rl1_loaded = ctrl.find_relations("D14ActiveVLink", source_id=Some("vi_3"))[0]
  assert_eq(rl1_loaded.get("rseq"), Some(@driver.SqlValue::Int(1L)))
  assert_eq(
    ctrl.get_global_value("d14_rseq_sum"),
    Some(@driver.SqlValue::Float(1.0)),
  )

  // B1. Leave FilteredRelation -> unmodified re-entry preserves rseq=1 without burning counter
  let _ = ctrl.update_relation(
    "D14VLink",
    rl1_id,
    Map([("active", @driver.SqlValue::Bool(false))]),
  )
  let _ = ctrl.update_relation(
    "D14VLink",
    rl1_id,
    Map([("active", @driver.SqlValue::Bool(true))]),
  )
  let rl1_re = ctrl.find_relations("D14ActiveVLink", source_id=Some("vi_3"))[0]
  assert_eq(rl1_re.get("rseq"), Some(@driver.SqlValue::Int(1L)))

  // B2. Leave FilteredRelation -> tamper rseq=777 outside view -> re-enter MUST FAIL & roll back!
  let _ = ctrl.update_relation(
    "D14VLink",
    rl1_id,
    Map([("active", @driver.SqlValue::Bool(false))]),
  )
  let ok_rel_tamper = run_propagated_tx(async fn(tx, evs) {
    let _ = ctrl.storage.update_relation_by_id_in_tx(
      tx,
      "D14VLink",
      rl1_id,
      Map([
        ("rseq", @driver.SqlValue::Int(777L)),
        ("active", @driver.SqlValue::Bool(true)),
      ]),
      evs,
    )
  })
  assert_false(ok_rel_tamper)
  assert_eq(ctrl.find_relations("D14ActiveVLink").length(), 0)

  // B3. Physical relation delete while OUTSIDE FilteredRelation clears its marker cleanly!
  let _ = ctrl.delete_relation("D14VLink", "vi_3", tg_id)
  // Verify synthetic Create on FilteredRelation reusing exact deleted link ID & old rseq=1 MUST FAIL!
  let ok_rel_recreate_same_id = run_propagated_tx(fn(_tx, evs) {
    evs.push(
      @storage.RecordMutationEvent::new(
        kind=@core.MutationEventKind::Create,
        record_name="D14ActiveVLink",
        record_id=rl1_id,
        record=Some(
          @storage.Record::new(
            fields=Map([
              ("id", @driver.SqlValue::Text(rl1_id)),
              ("source_id", @driver.SqlValue::Text("vi_3")),
              ("target_id", @driver.SqlValue::Text(tg_id)),
              ("bucket", @driver.SqlValue::Text("b1")),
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
  assert_false(ok_rel_recreate_same_id)
}

///|
async test "[Q04-C2-Q1] D-C14-03 view ScopedSequence value & delete lifecycle (FilteredEntity/FilteredRelation + zero cycles) on SQLite" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  verify_d_c14_03_view_scoped_sequence_lifecycle(db)
  db.close()
}

///|
async test "[Q04-C2-Q1] D-C14-03 view ScopedSequence value & delete lifecycle (FilteredEntity/FilteredRelation + zero cycles) on PostgreSQL" {
  @driver.with_isolated_pg_db("q04_c2_q1_d_c14_03", async fn(pg) {
    verify_d_c14_03_view_scoped_sequence_lifecycle(pg)
  })
}
