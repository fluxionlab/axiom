///|
/// Application-supplied record IDs: a create that carries a non-empty Text `id` stores the record
/// under that ID, so non-enumerable IDs need no framework strategy. This pins the behaviour end to
/// end through the `@axiom` facade on SQLite and PostgreSQL: action handlers (`create_fact`,
/// `create_facts_batch`, `create_relation`), n:1 / n:n relations and hydration, relation-path
/// `Count`, pointer `Lookup`, `RecordStateMachine` targeting by payload ID, `_Outbox_`
/// `record_id`, `erase_subject`, and `KeyedProjection` output rows that carry their own `id`.

///|
fn explicit_id_schema() -> @axiom.Schema raise @axiom.SchemaError {
  let customer = @axiom.Entity::new("XCustomer", properties=[
    @axiom.Property::string("name"),
    @axiom.Property::int("order_cnt", nullable=true),
  ])
  let order = @axiom.Entity::new("XOrder", properties=[
    @axiom.Property::string("code"),
    @axiom.Property::int("amount"),
    @axiom.Property::string("customer_ref"),
    @axiom.Property::string(
      "state",
      default_value=Some(
        @axiom.DefaultValueSpec::literal(Json::string("draft")),
      ),
    ),
    @axiom.Property::new(
      "contact",
      @axiom.PropertyKind::Scalar(@axiom.ScalarType::String),
      nullable=true,
      sensitivity=@axiom.FieldSensitivity::Pii(
        subject_kind="XCustomer",
        subject_key_path="customer_ref",
      ),
    ),
  ])
  let label = @axiom.Entity::new("XLabel", properties=[
    @axiom.Property::string("name"),
  ])
  let invoice = @axiom.Entity::new("XInvoice", properties=[
    @axiom.Property::string("customer_ref"),
    @axiom.Property::string("customer_name", nullable=true),
  ])
  let summary = @axiom.Entity::new("XOrderSummary", properties=[
    @axiom.Property::string("code"),
    @axiom.Property::int("amount"),
  ])
  let order_customer = @axiom.Relation::new(
    name=Some("XOrder_customer_orders_XCustomer"),
    source="XOrder",
    source_property="customer",
    target="XCustomer",
    target_property="orders",
    cardinality=@axiom.Cardinality::ManyToOne,
  )
  let order_labels = @axiom.Relation::new(
    name=Some("XOrder_labels_orders_XLabel"),
    source="XOrder",
    source_property="labels",
    target="XLabel",
    target_property="orders",
    cardinality=@axiom.Cardinality::ManyToMany,
  )
  let place = @axiom.Interaction::public(
    name="XPlaceOrder",
    action=@axiom.Action::new("XPlaceOrder", kind=@axiom.ActionKind::Update),
    payload=Some(
      @axiom.Payload::new([
        @axiom.PayloadItem::new(
          "order_id",
          @axiom.PayloadItemType::Scalar(@axiom.ScalarType::String),
          required=true,
        ),
      ]),
    ),
  )
  let open_orders = @axiom.Interaction::public(
    name="XOpenOrders",
    action=@axiom.Action::new("XOpenOrders"),
  )
  let rsm = @axiom.RecordStateMachineSpec::new(
    state_property="state",
    states=[
      @axiom.StateNodeSpec::new("draft"),
      @axiom.StateNodeSpec::new("placed"),
    ],
    initial_state="draft",
    transfers=[
      @axiom.RecordStateTransferSpec::new(
        current="draft",
        next="placed",
        trigger_record=@axiom.interaction_event_entity_name,
        trigger_match=Some(
          @axiom.BoolExp::atom(
            "interaction_name",
            @axiom.MatchOp::eq(Json::string("XPlaceOrder")),
          ),
        ),
        target_id_path="payload.order_id",
      ),
    ],
  )
  @axiom.Schema::compile([
    @axiom.SchemaModule::new(
      "explicit_ids",
      entities=[customer, order, label, invoice, summary],
      relations=[order_customer, order_labels],
      interactions=[place, open_orders],
      computation_bindings=[
        @axiom.ComputationBinding::new(
          id=Some("x_order_cnt"),
          target=@axiom.BindingTarget::Property(
            record="XCustomer",
            property="order_cnt",
          ),
          spec=@axiom.ComputationSpec::Count(
            @axiom.CountSpec::new(
              record_name="XOrder",
              property_name=Some("orders"),
            ),
          ),
        ),
        @axiom.ComputationBinding::new(
          id=Some("x_invoice_lookup"),
          target=@axiom.BindingTarget::Properties(record="XInvoice", properties=[
            "customer_name",
          ]),
          spec=@axiom.ComputationSpec::Lookup(
            @axiom.LookupSpec::new(
              pointer_property="customer_ref",
              target_entity="XCustomer",
              projections=[
                @axiom.LookupProjectionField::new(
                  host_property="customer_name",
                  target_property="name",
                ),
              ],
            ),
          ),
        ),
        @axiom.ComputationBinding::new(
          id=Some("x_order_rsm"),
          target=@axiom.BindingTarget::Properties(record="XOrder", properties=[
            "state",
          ]),
          spec=@axiom.ComputationSpec::RecordStateMachine(rsm),
        ),
        @axiom.ComputationBinding::new(
          id=Some("x_order_summary"),
          target=@axiom.BindingTarget::Entity("XOrderSummary"),
          spec=@axiom.ComputationSpec::KeyedProjection(
            @axiom.KeyedProjectionSpec::single_source(
              record_name="XOrder",
              key_properties=["code"],
              callback_name="x_project_summary",
              attribute_query=["code", "amount"],
            ),
          ),
        ),
      ],
      outboxes=[
        @axiom.OutboxSpec::new(
          name="x_order_created",
          topic="x.orders.created",
          source_record="XOrder",
          mutation_types=[@axiom.MutationEventKind::Create],
          payload_fields=["amount"],
        ),
      ],
    ),
  ])
}

///|
fn x_text(v : @axiom.SqlValue?) -> String {
  match v {
    Some(@axiom.SqlValue::Text(s)) => s
    _ => ""
  }
}

///|
async fn run_explicit_record_id_e2e(drv : &@axiom.DatabaseDriver) -> Unit {
  // Non-enumerable application IDs (UUID text and prefixed random strings).
  let cus_id = "3f2b8c1e-9d4a-4e7b-a1c2-5d6e7f809a1b"
  let ord_a = "ord_Q7vK2mX9pL4w"
  let ord_b = "ord_z81HcR0tYb5n"
  let ord_c = "ord_Me3sTq6NxuJa"
  let lbl_id = "lbl_8nF2kP0vW1rZ"
  let inv_id = "inv_c4E7hU9yB2dS"

  let schema = explicit_id_schema()
  let callbacks = @axiom.ComputationCallbacks::new()
  callbacks.register_keyed_projection("x_project_summary", fn(
    _ctx,
    _alias,
    rec,
    _deps,
  ) {
    let code = x_text(rec.get("code"))
    [
      @axiom.TransformRowOutput::entity(
        Map([
          ("id", @axiom.SqlValue::Text("sum_" + code)),
          ("code", @axiom.SqlValue::Text(code)),
          ("amount", rec.get("amount").unwrap()),
        ]),
      ),
    ]
  })
  let rt = @axiom.new_managed_controller(
    schema,
    drv,
    clock=(
      @axiom.ManualClock::new(initial_ms=1_700_000_000_000L) : &@axiom.Clock),
    callbacks=Some(callbacks),
  )
  let ctrl = rt.controller
  let outbox = rt.outbox.unwrap()
  ctrl.register_action("XPlaceOrder", fn(_ctx, _ictx) { () })
  ctrl.register_action("XOpenOrders", async fn(ctx, _ictx) {
    let _ = ctx.create_fact(
      "XOrder",
      Map([
        ("id", @axiom.SqlValue::Text(ord_a)),
        ("code", @axiom.SqlValue::Text("A")),
        ("amount", @axiom.SqlValue::Int(10L)),
        ("customer_ref", @axiom.SqlValue::Text(cus_id)),
        ("customer", @axiom.SqlValue::Text(cus_id)),
        ("contact", @axiom.SqlValue::Text("a@example.test")),
      ]),
    )
    let _ = ctx.create_facts_batch("XOrder", [
      Map([
        ("id", @axiom.SqlValue::Text(ord_b)),
        ("code", @axiom.SqlValue::Text("B")),
        ("amount", @axiom.SqlValue::Int(20L)),
        ("customer_ref", @axiom.SqlValue::Text(cus_id)),
        ("customer", @axiom.SqlValue::Text(cus_id)),
      ]),
      Map([
        ("id", @axiom.SqlValue::Text(ord_c)),
        ("code", @axiom.SqlValue::Text("C")),
        ("amount", @axiom.SqlValue::Int(30L)),
        ("customer_ref", @axiom.SqlValue::Text(cus_id)),
        ("customer", @axiom.SqlValue::Text(cus_id)),
      ]),
    ])
    let _ = ctx.create_relation("XOrder_labels_orders_XLabel", ord_a, lbl_id)
  })
  rt.setup()

  let cus = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "XCustomer",
      Map([
        ("id", @axiom.SqlValue::Text(cus_id)),
        ("name", @axiom.SqlValue::Text("Alice")),
      ]),
    )
  assert_eq(cus.id(), Some(cus_id))
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "XLabel",
      Map([
        ("id", @axiom.SqlValue::Text(lbl_id)),
        ("name", @axiom.SqlValue::Text("vip")),
      ]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "XInvoice",
      Map([
        ("id", @axiom.SqlValue::Text(inv_id)),
        ("customer_ref", @axiom.SqlValue::Text(cus_id)),
      ]),
    )
  let opened = ctrl.dispatch("XOpenOrders", @axiom.InteractionContext::new())
  assert_true(opened.error is None)

  // Relation-path Count and pointer Lookup converge on application IDs.
  let cus_db = ctrl
    .find_one(
      "XCustomer",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(cus_id)),
    )
    .unwrap()
  assert_eq(cus_db.get("order_cnt"), Some(@axiom.SqlValue::Int(3L)))
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "XCustomer",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(cus_id)),
      Map([("name", @axiom.SqlValue::Text("Alicia"))]),
    )
  let inv = ctrl
    .find_one(
      "XInvoice",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(inv_id)),
    )
    .unwrap()
  assert_eq(inv.get("customer_name"), Some(@axiom.SqlValue::Text("Alicia")))

  // Hydration across n:1 and n:n.
  let orders = ctrl.find_records(
    "XOrder",
    match_exp=@axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(ord_a)),
    query=@axiom.AttributeQuery::Tree(fields=["id"], relations=[
      @axiom.RelationQuery::new("customer", fields=["id", "name"]),
      @axiom.RelationQuery::new("labels", fields=["id"]),
    ]),
  )
  assert_eq(
    x_text(orders[0].get_related_one("customer").unwrap().get("id")),
    cus_id,
  )
  assert_eq(
    orders[0]
    .get_related_many("labels")
    .unwrap()
    .map(fn(r) { x_text(r.get("id")) }),
    [lbl_id],
  )

  // RecordStateMachine targets the record by an application ID carried in the payload.
  let placed = ctrl.dispatch(
    "XPlaceOrder",
    @axiom.InteractionContext::new(
      payload=Map([("order_id", @axiom.SqlValue::Text(ord_b))]),
    ),
  )
  assert_true(placed.error is None)
  let ob_db = ctrl
    .find_one("XOrder", @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(ord_b)))
    .unwrap()
  assert_eq(ob_db.get("state"), Some(@axiom.SqlValue::Text("placed")))

  // KeyedProjection output rows may carry their own `id`.
  let sum_a = ctrl.find_one(
    "XOrderSummary",
    @axiom.MatchExp::Eq("code", @axiom.SqlValue::Text("A")),
  )
  assert_eq(sum_a.unwrap().id(), Some("sum_A"))

  // `_Outbox_` rows carry the application IDs.
  let claimed = outbox.claim_outbox_batch(drv, "w_explicit", limit=10)
  let ob_ids = claimed.map(fn(e) { e.record_id })
  ob_ids.sort_by(fn(a, b) { a.lexical_compare(b) })
  let expected = [ord_a, ord_b, ord_c]
  expected.sort_by(fn(a, b) { a.lexical_compare(b) })
  assert_eq(ob_ids, expected)

  // PII erasure resolves the subject by its application ID.
  let rep = ctrl.erase_subject(
    "XCustomer",
    cus_id,
    @axiom.PiiErasureMode::Pseudonymize("[ANON]"),
  )
  assert_eq(rep.fact_rows_pseudonymized, 3)
  let oa = ctrl
    .find_one("XOrder", @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(ord_a)))
    .unwrap()
  assert_eq(oa.get("contact"), Some(@axiom.SqlValue::Text("[ANON]")))

  // Application IDs coexist with automatic `rec_<n>` IDs (explicit non-`rec_` IDs are not
  // observed by the sequence).
  let auto = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("XLabel", Map([("name", @axiom.SqlValue::Text("auto"))]))
  assert_true(auto.id().unwrap().has_prefix("rec_"))

  // Ordering by id is byte-wise on both dialects.
  let by_id = ctrl.find_records(
    "XOrder",
    modifier=Some(@axiom.Modifier::new(order_by=[@axiom.OrderBy::asc("id")])),
  )
  assert_eq(by_id.map(fn(r) { r.id().unwrap() }), expected)
}

///|
async test "application-supplied record IDs work end to end through the facade on SQLite" {
  let drv : &@axiom.DatabaseDriver = @axiom.SqliteDriver::open_memory()
  run_explicit_record_id_e2e(drv)
}

///|
async test "application-supplied record IDs work end to end through the facade on PostgreSQL" {
  let _ : Unit = @axiom.with_isolated_pg_db("xid_e2e", max_connections=4, async fn(
    pg,
  ) {
    let drv : &@axiom.DatabaseDriver = pg
    run_explicit_record_id_e2e(drv)
  })
}
