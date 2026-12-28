///|
/// Vertical Slice 2 (Payment): Equivalent `on_pay_succeeded` 7-state cross-table cascade
/// + same-tx Outboxes (`payment.order.paid` & `payment.settlement.releasable`) comparison
/// between real frozen Axiom v2 (`Controller::dispatch`) and real target-owned new kernel
/// (`Engine::dispatch`) via the same `@driver.CountingDriver` on isolated PG 18.7.

///|
enum CmpPayOrder {
  Witness
}

///|
enum CmpPayLineItem {
  Witness
}

///|
enum CmpPayInventoryHold {
  Witness
}

///|
enum CmpPayFulfillmentTask {
  Witness
}

///|
enum CmpPayShipmentLeg {
  Witness
}

///|
enum CmpPaySettlementSlice {
  Witness
}

///|
enum CmpPayCommissionRecord {
  Witness
}

///|
fn build_nk_payment_module() -> @ontology.SchemaModule {
  let (auth_ord, ent_ord, (o_cust, o_amt, o_state)) = @ontology.define_entity(
    CmpPayOrder::Witness,
    "pay_order",
    fn(m) {
      let cust = m.fact_string("customer_id")
      let amt = m.fact_decimal("amount", precision=18, scale=2)
      let st = m.state_col("state", states=["paying", "paid"], initial_states=[
        "paying",
      ])
      (cust, amt, st)
    },
  )
  let t_confirm_paid = auth_ord.export_transition(
    "confirm_paid",
    from_states=Some(["paying"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_ord, o_state, "paid")]),
  )

  let (auth_li, ent_li, (_li_ord, li_state)) = @ontology.define_entity(
    CmpPayLineItem::Witness,
    "pay_line_item",
    fn(m) {
      let ord = m.fact_ref(ent_ord, "order_id")
      let st = m.state_col("state", states=["reserved", "confirmed"], initial_states=[
        "reserved",
      ])
      (ord, st)
    },
  )
  let t_confirm_li = auth_li.export_transition(
    "confirm_line_item",
    from_states=Some(["reserved"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_li, li_state, "confirmed"),
    ]),
  )

  let (auth_ih, ent_ih, (_ih_li, ih_state)) = @ontology.define_entity(
    CmpPayInventoryHold::Witness,
    "pay_inventory_hold",
    fn(m) {
      let li = m.fact_ref(ent_li, "line_item_id")
      let st = m.state_col("state", states=["locked", "committed"], initial_states=[
        "locked",
      ])
      (li, st)
    },
  )
  let t_commit_ih = auth_ih.export_transition(
    "commit_inventory_hold",
    from_states=Some(["locked"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_ih, ih_state, "committed"),
    ]),
  )

  let (auth_ft, ent_ft, (_ft_ih, ft_state)) = @ontology.define_entity(
    CmpPayFulfillmentTask::Witness,
    "pay_fulfillment_task",
    fn(m) {
      let ih = m.fact_ref(ent_ih, "hold_id")
      let st = m.state_col("state", states=["queued", "dispatched"], initial_states=[
        "queued",
      ])
      (ih, st)
    },
  )
  let t_dispatch_ft = auth_ft.export_transition(
    "dispatch_fulfillment_task",
    from_states=Some(["queued"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_ft, ft_state, "dispatched"),
    ]),
  )

  let (auth_sl, ent_sl, (_sl_ft, sl_state)) = @ontology.define_entity(
    CmpPayShipmentLeg::Witness,
    "pay_shipment_leg",
    fn(m) {
      let ft = m.fact_ref(ent_ft, "task_id")
      let st = m.state_col("state", states=["pending", "ready_to_ship"], initial_states=[
        "pending",
      ])
      (ft, st)
    },
  )
  let t_ready_sl = auth_sl.export_transition(
    "ready_shipment_leg",
    from_states=Some(["pending"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_sl, sl_state, "ready_to_ship"),
    ]),
  )

  let (auth_ss, ent_ss, (_ss_sl, ss_amt, ss_state)) = @ontology.define_entity(
    CmpPaySettlementSlice::Witness,
    "pay_settlement_slice",
    fn(m) {
      let sl = m.fact_ref(ent_sl, "shipment_id")
      let amt = m.fact_decimal("slice_amt", precision=18, scale=2)
      let st = m.state_col("state", states=["accrued", "releasable"], initial_states=[
        "accrued",
      ])
      (sl, amt, st)
    },
  )
  let t_release_ss = auth_ss.export_transition(
    "release_settlement_slice",
    from_states=Some(["accrued"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_ss, ss_state, "releasable"),
    ]),
  )

  let (auth_cr, _ent_cr, (_cr_ss, cr_state)) = @ontology.define_entity(
    CmpPayCommissionRecord::Witness,
    "pay_commission_record",
    fn(m) {
      let ss = m.fact_ref(ent_ss, "settlement_id")
      let st = m.state_col("state", states=["projected", "payable"], initial_states=[
        "projected",
      ])
      (ss, st)
    },
  )
  let t_payable_cr = auth_cr.export_transition(
    "mark_commission_payable",
    from_states=Some(["projected"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_cr, cr_state, "payable"),
    ]),
  )

  let ord_spec = auth_ord.build_spec()
  let li_spec = auth_li.build_spec(foreign_keys=[
    {
      name: "fk_cmp_li_ord",
      child_fk_col: "order_id",
      target_entity: "pay_order",
      parent_ref_col: "id",
    },
  ])
  let ih_spec = auth_ih.build_spec(foreign_keys=[
    {
      name: "fk_cmp_ih_li",
      child_fk_col: "line_item_id",
      target_entity: "pay_line_item",
      parent_ref_col: "id",
    },
  ])
  let ft_spec = auth_ft.build_spec(foreign_keys=[
    {
      name: "fk_cmp_ft_ih",
      child_fk_col: "hold_id",
      target_entity: "pay_inventory_hold",
      parent_ref_col: "id",
    },
  ])
  let sl_spec = auth_sl.build_spec(foreign_keys=[
    {
      name: "fk_cmp_sl_ft",
      child_fk_col: "task_id",
      target_entity: "pay_fulfillment_task",
      parent_ref_col: "id",
    },
  ])
  let ss_spec = auth_ss.build_spec(foreign_keys=[
    {
      name: "fk_cmp_ss_sl",
      child_fk_col: "shipment_id",
      target_entity: "pay_shipment_leg",
      parent_ref_col: "id",
    },
  ])
  let cr_spec = auth_cr.build_spec(foreign_keys=[
    {
      name: "fk_cmp_cr_ss",
      child_fk_col: "settlement_id",
      target_entity: "pay_settlement_slice",
      parent_ref_col: "id",
    },
  ])

  @ontology.SchemaModule::new(
    "m_cmp_payment",
    entities=[ord_spec, li_spec, ih_spec, ft_spec, sl_spec, ss_spec, cr_spec],
    interactions=[
      @ontology.InteractionDecl::new(
        "on_pay_succeeded",
        params=[
          {
            name: "id",
            value_type: @ontology.ColumnValueType::Text,
            required: true,
          },
        ],
        actions=[
          @ontology.bind_action(
            "a_confirm_paid",
            t_confirm_paid,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="id",
              scalar=@ontology.ScalarRef::ParamScalar("id"),
              extra_filter=None,
            ),
          ),
        ],
        outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="pay_order"),
      ),
    ],
    cascade_rules=[
      @ontology.bind_transition_on_enter(
        "r_pay_l1",
        ent_ord,
        cause_state="paid",
        t_confirm_li,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="order_id",
          scalar=@ontology.ScalarRef::CausePkScalar,
          extra_filter=None,
        ),
      ),
      @ontology.bind_transition_on_enter(
        "r_pay_l2",
        ent_li,
        cause_state="confirmed",
        t_commit_ih,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="line_item_id",
          scalar=@ontology.ScalarRef::CausePkScalar,
          extra_filter=None,
        ),
      ),
      @ontology.bind_transition_on_enter(
        "r_pay_l3",
        ent_ih,
        cause_state="committed",
        t_dispatch_ft,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="hold_id",
          scalar=@ontology.ScalarRef::CausePkScalar,
          extra_filter=None,
        ),
      ),
      @ontology.bind_transition_on_enter(
        "r_pay_l4",
        ent_ft,
        cause_state="dispatched",
        t_ready_sl,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="task_id",
          scalar=@ontology.ScalarRef::CausePkScalar,
          extra_filter=None,
        ),
      ),
      @ontology.bind_transition_on_enter(
        "r_pay_l5",
        ent_sl,
        cause_state="ready_to_ship",
        t_release_ss,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="shipment_id",
          scalar=@ontology.ScalarRef::CausePkScalar,
          extra_filter=None,
        ),
      ),
      @ontology.bind_transition_on_enter(
        "r_pay_l6",
        ent_ss,
        cause_state="releasable",
        t_payable_cr,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="settlement_id",
          scalar=@ontology.ScalarRef::CausePkScalar,
          extra_filter=None,
        ),
      ),
    ],
    outboxes=[
      @ontology.OutboxDecl::new(
        name="ob_order_paid",
        topic="payment.order.paid",
        source_entity="pay_order",
        trigger_state=Some("paid"),
        trigger_on_enter_only=true,
        payload_cols=[
          @ontology.project_field(o_cust),
          @ontology.project_field(o_amt),
        ],
      ),
      @ontology.OutboxDecl::new(
        name="ob_settlement_releasable",
        topic="payment.settlement.releasable",
        source_entity="pay_settlement_slice",
        trigger_state=Some("releasable"),
        trigger_on_enter_only=true,
        payload_cols=[@ontology.project_field(ss_amt)],
      ),
    ],
  )
}

///|
fn v2_simple_rsm_binding(
  id : String,
  host_entity : String,
  event_entity : String,
  id_col : String,
  from_st : String,
  to_st : String,
) -> @core.ComputationBinding {
  @core.ComputationBinding::new(
    id=Some(id),
    target=@core.BindingTarget::Properties(record=host_entity, properties=[
      "state",
    ]),
    spec=@core.ComputationSpec::RecordStateMachine(
      @core.RecordStateMachineSpec::new(
        state_property="state",
        states=[
          @core.StateNodeSpec::new(from_st),
          @core.StateNodeSpec::new(to_st),
        ],
        initial_state=from_st,
        transfers=[
          @core.RecordStateTransferSpec::new(
            current=from_st,
            next=to_st,
            trigger_record=event_entity,
            target_id_path=id_col,
          ),
        ],
      ),
    ),
  )
}

///|
fn build_v2_payment_schema() -> @core.Schema raise {
  let ord = @core.Entity::new("V2PayOrder", properties=[
    @core.Property::string("customer_id", nullable=false),
    @core.Property::decimal("amount", precision=18, scale=2, nullable=false),
    @core.Property::string(
      "state",
      nullable=false,
      default_value=Some(
        @core.DefaultValueSpec::literal(Json::string("paying")),
      ),
    ),
  ])
  let li = @core.Entity::new("V2PayLineItem", properties=[
    @core.Property::string("order_id", nullable=false),
    @core.Property::string(
      "state",
      nullable=false,
      default_value=Some(
        @core.DefaultValueSpec::literal(Json::string("reserved")),
      ),
    ),
  ])
  let ih = @core.Entity::new("V2PayInventoryHold", properties=[
    @core.Property::string("line_item_id", nullable=false),
    @core.Property::string(
      "state",
      nullable=false,
      default_value=Some(
        @core.DefaultValueSpec::literal(Json::string("locked")),
      ),
    ),
  ])
  let ft = @core.Entity::new("V2PayFulfillmentTask", properties=[
    @core.Property::string("hold_id", nullable=false),
    @core.Property::string(
      "state",
      nullable=false,
      default_value=Some(
        @core.DefaultValueSpec::literal(Json::string("queued")),
      ),
    ),
  ])
  let sl = @core.Entity::new("V2PayShipmentLeg", properties=[
    @core.Property::string("task_id", nullable=false),
    @core.Property::string(
      "state",
      nullable=false,
      default_value=Some(
        @core.DefaultValueSpec::literal(Json::string("pending")),
      ),
    ),
  ])
  let ss = @core.Entity::new("V2PaySettlementSlice", properties=[
    @core.Property::string("shipment_id", nullable=false),
    @core.Property::decimal("slice_amt", precision=18, scale=2, nullable=false),
    @core.Property::string(
      "state",
      nullable=false,
      default_value=Some(
        @core.DefaultValueSpec::literal(Json::string("accrued")),
      ),
    ),
  ])
  let cr = @core.Entity::new("V2PayCommissionRecord", properties=[
    @core.Property::string("settlement_id", nullable=false),
    @core.Property::string(
      "state",
      nullable=false,
      default_value=Some(
        @core.DefaultValueSpec::literal(Json::string("projected")),
      ),
    ),
  ])

  // Pure-transit state event tables required by frozen Axiom v2 RecordStateMachine
  let ord_evt = @core.Entity::new("V2PayOrderEvt", properties=[
    @core.Property::string("target_id", nullable=false),
  ])
  let li_evt = @core.Entity::new("V2PayLineItemEvt", properties=[
    @core.Property::string("target_id", nullable=false),
  ])
  let ih_evt = @core.Entity::new("V2PayInvHoldEvt", properties=[
    @core.Property::string("target_id", nullable=false),
  ])
  let ft_evt = @core.Entity::new("V2PayFulfillEvt", properties=[
    @core.Property::string("target_id", nullable=false),
  ])
  let sl_evt = @core.Entity::new("V2PayShipmentEvt", properties=[
    @core.Property::string("target_id", nullable=false),
  ])
  let ss_evt = @core.Entity::new("V2PaySettlementEvt", properties=[
    @core.Property::string("target_id", nullable=false),
  ])
  let cr_evt = @core.Entity::new("V2PayCommissionEvt", properties=[
    @core.Property::string("target_id", nullable=false),
  ])

  let ob_ord = @core.OutboxSpec::new(
    name="ob_order_paid",
    topic="payment.order.paid",
    source_record="V2PayOrder",
    mutation_types=[@core.MutationEventKind::Update],
    match_exp=Some(
      @core.BoolExp::atom("state", @core.MatchOp::eq(Json::string("paid"))),
    ),
    payload_fields=["customer_id", "amount"],
    trigger_on_enter_match=true,
  )
  let ob_ss = @core.OutboxSpec::new(
    name="ob_settlement_releasable",
    topic="payment.settlement.releasable",
    source_record="V2PaySettlementSlice",
    mutation_types=[@core.MutationEventKind::Update],
    match_exp=Some(
      @core.BoolExp::atom(
        "state",
        @core.MatchOp::eq(Json::string("releasable")),
      ),
    ),
    payload_fields=["slice_amt"],
    trigger_on_enter_match=true,
  )

  let confirm_inter = @core.Interaction::public(
    name="on_pay_succeeded",
    action=@core.Action::new(
      "on_pay_succeeded",
      kind=@core.ActionKind::Custom("on_pay_succeeded"),
    ),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "id",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
          required=true,
        ),
      ]),
    ),
  )

  @axiom.Schema::compile([
    @core.SchemaModule::new(
      "v2_cmp_payment",
      entities=[
        ord, li, ih, ft, sl, ss, cr, ord_evt, li_evt, ih_evt, ft_evt, sl_evt, ss_evt,
        cr_evt,
      ],
      interactions=[confirm_inter],
      computation_bindings=[
        v2_simple_rsm_binding(
          "rsm_ord", "V2PayOrder", "V2PayOrderEvt", "target_id", "paying", "paid",
        ),
        v2_simple_rsm_binding(
          "rsm_li", "V2PayLineItem", "V2PayLineItemEvt", "target_id", "reserved",
          "confirmed",
        ),
        v2_simple_rsm_binding(
          "rsm_ih", "V2PayInventoryHold", "V2PayInvHoldEvt", "target_id", "locked",
          "committed",
        ),
        v2_simple_rsm_binding(
          "rsm_ft", "V2PayFulfillmentTask", "V2PayFulfillEvt", "target_id", "queued",
          "dispatched",
        ),
        v2_simple_rsm_binding(
          "rsm_sl", "V2PayShipmentLeg", "V2PayShipmentEvt", "target_id", "pending",
          "ready_to_ship",
        ),
        v2_simple_rsm_binding(
          "rsm_ss", "V2PaySettlementSlice", "V2PaySettlementEvt", "target_id", "accrued",
          "releasable",
        ),
        v2_simple_rsm_binding(
          "rsm_cr", "V2PayCommissionRecord", "V2PayCommissionEvt", "target_id", "projected",
          "payable",
        ),
      ],
      outboxes=[ob_ord, ob_ss],
    ),
  ])
}

///|
async fn seed_payment_chain_pg(
  pg : &@driver.DatabaseDriver,
  tbl_ord : String,
  tbl_li : String,
  tbl_ih : String,
  tbl_ft : String,
  tbl_sl : String,
  tbl_ss : String,
  tbl_cr : String,
  oid : String,
  m : Int32,
) -> Unit {
  let _ = pg.execute(
    "INSERT INTO \"\{tbl_ord}\" (\"id\", \"customer_id\", \"amount\", \"state\") VALUES ($1::text, 'cust_1', 100.00, 'paying')",
    [@driver.SqlValue::Text(oid)],
  )
  let _ = pg.execute(
    "INSERT INTO \"\{tbl_li}\" (\"id\", \"order_id\", \"state\") SELECT $1::text || '_li_' || g, $1::text, 'reserved' FROM generate_series(1, $2::int) AS g",
    [@driver.SqlValue::Text(oid), @driver.SqlValue::Int(m.to_int64())],
  )
  let _ = pg.execute(
    "INSERT INTO \"\{tbl_ih}\" (\"id\", \"line_item_id\", \"state\") SELECT $1::text || '_ih_' || g, $1::text || '_li_' || g, 'locked' FROM generate_series(1, $2::int) AS g",
    [@driver.SqlValue::Text(oid), @driver.SqlValue::Int(m.to_int64())],
  )
  let _ = pg.execute(
    "INSERT INTO \"\{tbl_ft}\" (\"id\", \"hold_id\", \"state\") SELECT $1::text || '_ft_' || g, $1::text || '_ih_' || g, 'queued' FROM generate_series(1, $2::int) AS g",
    [@driver.SqlValue::Text(oid), @driver.SqlValue::Int(m.to_int64())],
  )
  let _ = pg.execute(
    "INSERT INTO \"\{tbl_sl}\" (\"id\", \"task_id\", \"state\") SELECT $1::text || '_sl_' || g, $1::text || '_ft_' || g, 'pending' FROM generate_series(1, $2::int) AS g",
    [@driver.SqlValue::Text(oid), @driver.SqlValue::Int(m.to_int64())],
  )
  let _ = pg.execute(
    "INSERT INTO \"\{tbl_ss}\" (\"id\", \"shipment_id\", \"slice_amt\", \"state\") SELECT $1::text || '_ss_' || g, $1::text || '_sl_' || g, 10.00, 'accrued' FROM generate_series(1, $2::int) AS g",
    [@driver.SqlValue::Text(oid), @driver.SqlValue::Int(m.to_int64())],
  )
  let _ = pg.execute(
    "INSERT INTO \"\{tbl_cr}\" (\"id\", \"settlement_id\", \"state\") SELECT $1::text || '_cr_' || g, $1::text || '_ss_' || g, 'projected' FROM generate_series(1, $2::int) AS g",
    [@driver.SqlValue::Text(oid), @driver.SqlValue::Int(m.to_int64())],
  )
}

///|
async fn assert_payment_pg_end_state(
  pg : &@driver.DatabaseDriver,
  tbl_ord : String,
  tbl_li : String,
  tbl_ih : String,
  tbl_ft : String,
  tbl_sl : String,
  tbl_ss : String,
  tbl_cr : String,
  oid : String,
  m : Int32,
  expected_ord_outbox : Int64,
  expected_ss_outbox : Int64,
) -> Unit {
  let o_rows = pg.query(
    "SELECT \"state\" FROM \"\{tbl_ord}\" WHERE \"id\" = $1::text",
    [@driver.SqlValue::Text(oid)],
  )
  assert_eq(o_rows.length(), 1)
  assert_eq(o_rows[0].get("state"), Some(@driver.SqlValue::Text("paid")))

  let checks : Array[(String, String)] = [
    (tbl_li, "confirmed"),
    (tbl_ih, "committed"),
    (tbl_ft, "dispatched"),
    (tbl_sl, "ready_to_ship"),
    (tbl_ss, "releasable"),
    (tbl_cr, "payable"),
  ]
  for pair in checks {
    let cnt = pg.query(
      "SELECT COUNT(*) FROM \"\{pair.0}\" WHERE \"id\" LIKE $1::text AND \"state\" = $2::text",
      [@driver.SqlValue::Text(oid + "_%"), @driver.SqlValue::Text(pair.1)],
    )
    assert_eq(cnt[0].get_at(0), Some(@driver.SqlValue::Int(m.to_int64())))
  }

  let ob_ord = pg.query(
    "SELECT COUNT(*) FROM \"_Outbox_\" WHERE \"topic\" = 'payment.order.paid'",
    [],
  )
  assert_eq(
    ob_ord[0].get_at(0),
    Some(@driver.SqlValue::Int(expected_ord_outbox)),
  )
  let ob_ss = pg.query(
    "SELECT COUNT(*) FROM \"_Outbox_\" WHERE \"topic\" = 'payment.settlement.releasable'",
    [],
  )
  assert_eq(ob_ss[0].get_at(0), Some(@driver.SqlValue::Int(expected_ss_outbox)))
}

///|
async fn run_payment_vertical_comparison(
  scales : Array[Int32],
) -> VerticalSliceComparison {
  let mut pg_version = ""
  let v2_rows : Array[EngineScaleMeasurement] = []
  let nk_rows : Array[EngineScaleMeasurement] = []

  // 1. Real frozen Axiom v2 (`Controller::dispatch`) via `@driver.CountingDriver`
  @driver.with_isolated_pg_db("cmp_v2_pay", max_connections=2, async fn(
    pg_raw,
  ) {
    let pg_base : &@driver.DatabaseDriver = pg_raw
    pg_version = query_pg_version(pg_base)
    let counting = @driver.CountingDriver::new(pg_base)
    let counting_dyn : &@driver.DatabaseDriver = counting
    let schema = build_v2_payment_schema()
    let managed = @axiom.new_managed_controller(schema, counting_dyn)
    managed.controller.register_action("on_pay_succeeded", async fn(
      wctx,
      ictx,
    ) {
      let oid = match ictx.payload.get("id") {
        Some(@driver.SqlValue::Text(s)) => s
        _ => abort("v2 payment on_pay_succeeded: missing id")
      }
      let _ = wctx.create_fact(
        "V2PayOrderEvt",
        Map([("target_id", @driver.SqlValue::Text(oid))]),
      )

      // Cascade stage 1 -> 6 via frozen v2 find_records + RSM state events
      let li_rows = wctx.find_records(
        "V2PayLineItem",
        match_exp=@axiom.bool_exp_to_match_exp(
          @core.BoolExp::atom("order_id", @core.MatchOp::eq(Json::string(oid))),
        ),
      )
      let li_ids : Array[@json.Json] = []
      let li_evts : Array[Map[String, @driver.SqlValue]] = []
      for r in li_rows {
        let id = r.id().unwrap()
        li_ids.push(Json::string(id))
        li_evts.push(Map([("target_id", @driver.SqlValue::Text(id))]))
      }
      if li_evts.length() > 0 {
        let _ = wctx.create_facts_batch("V2PayLineItemEvt", li_evts)
      }

      let ih_rows = wctx.find_records(
        "V2PayInventoryHold",
        match_exp=@axiom.bool_exp_to_match_exp(
          @core.BoolExp::atom("line_item_id", @core.MatchOp::in_(li_ids)),
        ),
      )
      let ih_ids : Array[@json.Json] = []
      let ih_evts : Array[Map[String, @driver.SqlValue]] = []
      for r in ih_rows {
        let id = r.id().unwrap()
        ih_ids.push(Json::string(id))
        ih_evts.push(Map([("target_id", @driver.SqlValue::Text(id))]))
      }
      if ih_evts.length() > 0 {
        let _ = wctx.create_facts_batch("V2PayInvHoldEvt", ih_evts)
      }

      let ft_rows = wctx.find_records(
        "V2PayFulfillmentTask",
        match_exp=@axiom.bool_exp_to_match_exp(
          @core.BoolExp::atom("hold_id", @core.MatchOp::in_(ih_ids)),
        ),
      )
      let ft_ids : Array[@json.Json] = []
      let ft_evts : Array[Map[String, @driver.SqlValue]] = []
      for r in ft_rows {
        let id = r.id().unwrap()
        ft_ids.push(Json::string(id))
        ft_evts.push(Map([("target_id", @driver.SqlValue::Text(id))]))
      }
      if ft_evts.length() > 0 {
        let _ = wctx.create_facts_batch("V2PayFulfillEvt", ft_evts)
      }

      let sl_rows = wctx.find_records(
        "V2PayShipmentLeg",
        match_exp=@axiom.bool_exp_to_match_exp(
          @core.BoolExp::atom("task_id", @core.MatchOp::in_(ft_ids)),
        ),
      )
      let sl_ids : Array[@json.Json] = []
      let sl_evts : Array[Map[String, @driver.SqlValue]] = []
      for r in sl_rows {
        let id = r.id().unwrap()
        sl_ids.push(Json::string(id))
        sl_evts.push(Map([("target_id", @driver.SqlValue::Text(id))]))
      }
      if sl_evts.length() > 0 {
        let _ = wctx.create_facts_batch("V2PayShipmentEvt", sl_evts)
      }

      let ss_rows = wctx.find_records(
        "V2PaySettlementSlice",
        match_exp=@axiom.bool_exp_to_match_exp(
          @core.BoolExp::atom("shipment_id", @core.MatchOp::in_(sl_ids)),
        ),
      )
      let ss_ids : Array[@json.Json] = []
      let ss_evts : Array[Map[String, @driver.SqlValue]] = []
      for r in ss_rows {
        let id = r.id().unwrap()
        ss_ids.push(Json::string(id))
        ss_evts.push(Map([("target_id", @driver.SqlValue::Text(id))]))
      }
      if ss_evts.length() > 0 {
        let _ = wctx.create_facts_batch("V2PaySettlementEvt", ss_evts)
      }

      let cr_rows = wctx.find_records(
        "V2PayCommissionRecord",
        match_exp=@axiom.bool_exp_to_match_exp(
          @core.BoolExp::atom("settlement_id", @core.MatchOp::in_(ss_ids)),
        ),
      )
      let cr_evts : Array[Map[String, @driver.SqlValue]] = []
      for r in cr_rows {
        let id = r.id().unwrap()
        cr_evts.push(Map([("target_id", @driver.SqlValue::Text(id))]))
      }
      if cr_evts.length() > 0 {
        let _ = wctx.create_facts_batch("V2PayCommissionEvt", cr_evts)
      }
    })
    managed.setup()

    let mut cum_ord_ob = 0L
    let mut cum_ss_ob = 0L
    for m in scales {
      let oid = "ord_v2_m\{m}"
      seed_payment_chain_pg(
        pg_base, "V2PayOrder", "V2PayLineItem", "V2PayInventoryHold", "V2PayFulfillmentTask",
        "V2PayShipmentLeg", "V2PaySettlementSlice", "V2PayCommissionRecord", oid,
        m,
      )
      counting.reset()
      let _ = managed.dispatch(
        "on_pay_succeeded",
        @runtime.InteractionContext::new(
          payload=Map([("id", @driver.SqlValue::Text(oid))]),
        ),
      )
      let snap = counting.snapshot()
      v2_rows.push(capture_measurement(m, snap))
      cum_ord_ob = cum_ord_ob + 1L
      cum_ss_ob = cum_ss_ob + m.to_int64()
      assert_payment_pg_end_state(
        pg_base, "V2PayOrder", "V2PayLineItem", "V2PayInventoryHold", "V2PayFulfillmentTask",
        "V2PayShipmentLeg", "V2PaySettlementSlice", "V2PayCommissionRecord", oid,
        m, cum_ord_ob, cum_ss_ob,
      )
    }

    // Reset public schema on the same isolated PG DB before measuring the new kernel
    // through the exact same `counting : @driver.CountingDriver` instance.
    let _ = pg_base.execute("DROP SCHEMA public CASCADE", [])
    let _ = pg_base.execute("CREATE SCHEMA public", [])

    // 2. Real new kernel (`Engine::dispatch`) on the exact same `counting` probe
    let plan = @plan.compile_modules([build_nk_payment_module()])
    let eng = @engine.Engine::open(counting_dyn, plan, max_retries=8)

    cum_ord_ob = 0L
    cum_ss_ob = 0L
    for m in scales {
      let oid = "ord_nk_m\{m}"
      seed_payment_chain_pg(
        pg_base, "pay_order", "pay_line_item", "pay_inventory_hold", "pay_fulfillment_task",
        "pay_shipment_leg", "pay_settlement_slice", "pay_commission_record", oid,
        m,
      )
      counting.reset()
      let _ = eng.dispatch(
        "on_pay_succeeded",
        input=@engine.DispatchInput::new(
          params=Map([("id", @driver.SqlValue::Text(oid))]),
          now_ms=2000L,
        ),
      )
      let snap = counting.snapshot()
      nk_rows.push(capture_measurement(m, snap))
      cum_ord_ob = cum_ord_ob + 1L
      cum_ss_ob = cum_ss_ob + m.to_int64()
      assert_payment_pg_end_state(
        pg_base, "pay_order", "pay_line_item", "pay_inventory_hold", "pay_fulfillment_task",
        "pay_shipment_leg", "pay_settlement_slice", "pay_commission_record", oid,
        m, cum_ord_ob, cum_ss_ob,
      )
    }
  })

  {
    slice_name: "Payment",
    fixture_id: "payment_confirm_paid_7state_cascade",
    operation_summary: "Confirm pay_order paid -> 6-layer cross-table cascade across M line-item chains (6M downstream state transitions) + same-tx order & M settlement Outbox entries",
    pg_version,
    v2_rows,
    new_kernel_rows: nk_rows,
  }
}
