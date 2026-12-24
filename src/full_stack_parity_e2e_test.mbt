///|
/// Full-stack 7-subsystem E2E domain application
/// (**Multi-Merchant Order Fulfillment & Risk Approval**) implemented exclusively
/// through the top-level `@axiom` facade, verifying byte-for-byte
/// 4-quadrant canonical snapshot parity across `{SQLite, PostgreSQL} × {native, js}`.

///|
fn e2e_canonical_number(n : Double) -> String {
  if n.is_nan() || n.is_inf() {
    "null"
  } else {
    let as_i64 = n.to_int64()
    if as_i64.to_double() == n &&
      n >= -9007199254740991.0 &&
      n <= 9007199254740991.0 {
      as_i64.to_string()
    } else {
      // Round to 6 decimal places to eliminate any tiny native/js dtoa formatting noise
      // while preserving exact decimal fractional values.
      let scaled = (n * 1000000.0).round().to_int64()
      let neg = scaled < 0L
      let abs_scaled = if neg { -scaled } else { scaled }
      let int_part = abs_scaled / 1000000L
      let mut frac_part = abs_scaled % 1000000L
      if frac_part == 0L {
        (if neg { "-" } else { "" }) + int_part.to_string()
      } else {
        let mut digits = 6
        while frac_part % 10L == 0L && digits > 0 {
          frac_part = frac_part / 10L
          digits = digits - 1
        }
        let frac_raw = frac_part.to_string()
        let pad_len = digits - frac_raw.length()
        let buf = StringBuilder()
        if neg {
          buf.write_char('-')
        }
        buf.write_string(int_part.to_string())
        buf.write_char('.')
        for _ in 0..<pad_len {
          buf.write_char('0')
        }
        buf.write_string(frac_raw)
        buf.to_string()
      }
    }
  }
}

///|
fn e2e_lex_compare(a : String, b : String) -> Int32 {
  let la = a.length()
  let lb = b.length()
  let min_len = if la < lb { la } else { lb }
  for i in 0..<min_len {
    let ca = a.code_unit_at(i).to_int()
    let cb = b.code_unit_at(i).to_int()
    if ca != cb {
      return ca.compare(cb)
    }
  }
  la.compare(lb)
}

///|
fn e2e_canonical_json_stringify(j : Json) -> String {
  match j {
    Null => "null"
    True => "true"
    False => "false"
    Number(n, ..) => e2e_canonical_number(n)
    String(_) => j.stringify()
    Array(items) => {
      let buf = StringBuilder()
      buf.write_char('[')
      for i, item in items {
        if i > 0 {
          buf.write_char(',')
        }
        buf.write_string(e2e_canonical_json_stringify(item))
      }
      buf.write_char(']')
      buf.to_string()
    }
    Object(map) => {
      let keys : Array[String] = []
      for k, _ in map {
        keys.push(k)
      }
      keys.sort_by(e2e_lex_compare)
      let buf = StringBuilder()
      buf.write_char('{')
      for i, k in keys {
        if i > 0 {
          buf.write_char(',')
        }
        buf.write_string(Json::string(k).stringify())
        buf.write_char(':')
        buf.write_string(e2e_canonical_json_stringify(map.get(k).unwrap()))
      }
      buf.write_char('}')
      buf.to_string()
    }
  }
}

///|
fn e2e_sql_to_json(val : @axiom.SqlValue?) -> Json {
  match val {
    None => Json::null()
    Some(@axiom.SqlValue::Null) => Json::null()
    Some(@axiom.SqlValue::Bool(b)) => Json::boolean(b)
    Some(@axiom.SqlValue::Int(i)) => Json::number(i.to_double())
    Some(@axiom.SqlValue::Float(f)) => Json::number(f)
    Some(@axiom.SqlValue::Decimal(d)) => Json::string(d.to_string())
    Some(@axiom.SqlValue::Text(s)) => Json::string(s)
    Some(@axiom.SqlValue::Bytes(bytes)) =>
      Json::string("bytes:" + bytes.length().to_string())
  }
}

///|
fn e2e_sql_str(val : @axiom.SqlValue?) -> String {
  match val {
    Some(@axiom.SqlValue::Text(s)) => s
    _ => ""
  }
}

///|
fn e2e_sql_int(val : @axiom.SqlValue?) -> Int64 {
  match val {
    Some(@axiom.SqlValue::Int(i)) => i
    Some(@axiom.SqlValue::Float(f)) => f.to_int64()
    _ => 0L
  }
}

///|
fn e2e_sql_float(val : @axiom.SqlValue?) -> Double {
  match val {
    Some(@axiom.SqlValue::Float(f)) => f
    Some(@axiom.SqlValue::Int(i)) => i.to_double()
    _ => 0.0
  }
}

///|
fn e2e_sql_bool(val : @axiom.SqlValue?) -> Bool {
  match val {
    Some(@axiom.SqlValue::Bool(b)) => b
    Some(@axiom.SqlValue::Int(i)) => i != 0L
    _ => false
  }
}

///|
fn e2e_map_id(id_to_logical : Map[String, String], raw_id : String) -> String {
  match id_to_logical.get(raw_id) {
    Some(logical) => logical
    None => "raw:" + raw_id
  }
}

///|
fn build_risk_approval_specs() -> (
  @axiom.Entity,
  @axiom.RecordStateMachineSpec,
  @axiom.ExternalProcessSpec,
) {
  let entity = @axiom.Entity::new(
    "RiskApprovalCase",
    properties=[
      @axiom.Property::string("order_no"),
      @axiom.Property::string("status", nullable=true),
      @axiom.Property::string("reviewer", nullable=true),
      @axiom.Property::string("decision_note", nullable=true),
      @axiom.Property::int(
        "version",
        default_value=Some(@axiom.DefaultValueSpec::literal(Json::number(0.0))),
      ),
      @axiom.Property::int(
        "attempt_fence",
        default_value=Some(@axiom.DefaultValueSpec::literal(Json::number(0.0))),
      ),
    ],
    constraints=[
      @axiom.UniqueConstraint::new("uq_risk_case_order", ["order_no"]),
    ],
  )
  let rsm = @axiom.RecordStateMachineSpec::new(
    state_property="status",
    owned_properties=["reviewer", "decision_note"],
    version_property=Some("version"),
    expected_version_path=Some("payload.expected_version"),
    cas_conflict_policy=@axiom.CasConflictPolicy::FailWithConflict,
    states=[
      @axiom.StateNodeSpec::new("draft"),
      @axiom.StateNodeSpec::new("screening"),
      @axiom.StateNodeSpec::new("approved"),
      @axiom.StateNodeSpec::new("rejected"),
    ],
    initial_state="draft",
    transfers=[
      @axiom.RecordStateTransferSpec::new(
        current="draft",
        next="screening",
        trigger_record=@axiom.interaction_event_entity_name,
        target_id_path="payload.case_id",
        trigger_mutation=@axiom.MutationEventKind::Create,
        trigger_match=Some(
          @axiom.BoolExp::atom(
            "interaction_name",
            @axiom.MatchOp::eq(Json::string("submit_review")),
          ),
        ),
        patch_fields=[
          @axiom.FieldPatchSpec::new(
            property="reviewer",
            expr=@axiom.FieldPatchExpr::EventPath("payload.reviewer"),
          ),
        ],
      ),
    ],
  )
  let ep = @axiom.ExternalProcessSpec::new(
    name="risk_screening_proc",
    host_entity="RiskApprovalCase",
    attempt_fence_property="attempt_fence",
    outbox_topic="risk.approval.screening",
    state_property=Some("status"),
    trigger_state=Some("screening"),
    input_projection=["order_no", "reviewer"],
    timeout_ms=Some(60000L),
    on_completed=[
      @axiom.FieldPatchSpec::new(
        property="status",
        expr=@axiom.FieldPatchExpr::literal(Json::string("approved")),
      ),
      @axiom.FieldPatchSpec::new(
        property="decision_note",
        expr=@axiom.FieldPatchExpr::OutcomePath("note"),
      ),
    ],
    on_failed=[
      @axiom.FieldPatchSpec::new(
        property="status",
        expr=@axiom.FieldPatchExpr::literal(Json::string("rejected")),
      ),
      @axiom.FieldPatchSpec::new(
        property="decision_note",
        expr=@axiom.FieldPatchExpr::OutcomePath("note"),
      ),
    ],
  )
  (entity, rsm, ep)
}

///|
fn build_fulfillment_schema(is_v2~ : Bool) -> @axiom.Schema raise Error {
  let merchant_props : Array[@axiom.Property] = [
    @axiom.Property::string("code"),
    @axiom.Property::string("name"),
    @axiom.Property::int(
      "order_count",
      computation=Some(
        @axiom.ComputationSpec::Count(
          @axiom.CountSpec::new(
            record_name="Order",
            property_name=Some("orders"),
          ),
        ),
      ),
    ),
    @axiom.Property::float(
      "total_amount",
      computation=Some(
        @axiom.ComputationSpec::Summation({
          record_name: "Order",
          property_name: Some("orders"),
          value_field: "amount",
          match_exp: None,
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @axiom.Property::float(
      "weighted_risk",
      computation=Some(
        @axiom.ComputationSpec::WeightedSummation({
          record_name: "Order",
          property_name: Some("orders"),
          weight_field: "risk_weight",
          value_field: "amount",
          match_exp: None,
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @axiom.Property::float(
      "avg_amount",
      computation=Some(
        @axiom.ComputationSpec::Average({
          record_name: "Order",
          property_name: Some("orders"),
          value_field: "amount",
          match_exp: None,
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @axiom.Property::boolean(
      "all_settled",
      computation=Some(
        @axiom.ComputationSpec::Every({
          record_name: "Order",
          property_name: Some("orders"),
          match_exp: Some(
            @axiom.BoolExp::atom(
              "status",
              @axiom.MatchOp::eq(Json::string("settled")),
            ),
          ),
          attribute_query: ["status"],
          callback_name: None,
          not_empty: true,
        }),
      ),
    ),
    @axiom.Property::boolean(
      "has_high_value",
      computation=Some(
        @axiom.ComputationSpec::Any({
          record_name: "Order",
          property_name: Some("orders"),
          match_exp: Some(
            @axiom.BoolExp::atom(
              "amount",
              @axiom.MatchOp::gte(Json::number(1000.0)),
            ),
          ),
          attribute_query: ["amount"],
          callback_name: None,
        }),
      ),
    ),
  ]
  if is_v2 {
    merchant_props.push(
      @axiom.Property::int(
        "high_value_order_count",
        computation=Some(
          @axiom.ComputationSpec::Count(
            @axiom.CountSpec::new(
              record_name="Order",
              property_name=Some("orders"),
              match_exp=Some(
                @axiom.BoolExp::atom(
                  "amount",
                  @axiom.MatchOp::gte(Json::number(1000.0)),
                ),
              ),
              attribute_query=["amount"],
            ),
          ),
        ),
      ),
    )
  }

  let merchant_entity = @axiom.Entity::new(
    "Merchant",
    properties=merchant_props,
    constraints=[@axiom.UniqueConstraint::new("uq_merchant_code", ["code"])],
  )

  let order_sm = @axiom.StateMachineSpec::new(
    states=[
      @axiom.StateNodeSpec::new("pending"),
      @axiom.StateNodeSpec::new("approved"),
      @axiom.StateNodeSpec::new("settled"),
      @axiom.StateNodeSpec::new("rejected"),
    ],
    initial_state="pending",
    transfers=[
      @axiom.StateTransferSpec::new(
        current="pending",
        next="approved",
        trigger_record=@axiom.interaction_event_entity_name,
        target_id_path="payload.order_id",
        trigger_mutation=@axiom.MutationEventKind::Create,
        trigger_match=Some(
          @axiom.BoolExp::atom(
            "interaction_name",
            @axiom.MatchOp::eq(Json::string("approveOrder")),
          ),
        ),
      ),
      @axiom.StateTransferSpec::new(
        current="approved",
        next="settled",
        trigger_record=@axiom.interaction_event_entity_name,
        target_id_path="payload.order_id",
        trigger_mutation=@axiom.MutationEventKind::Create,
        trigger_match=Some(
          @axiom.BoolExp::atom(
            "interaction_name",
            @axiom.MatchOp::eq(Json::string("settleOrder")),
          ),
        ),
      ),
      @axiom.StateTransferSpec::new(
        current="pending",
        next="rejected",
        trigger_record=@axiom.interaction_event_entity_name,
        target_id_path="payload.order_id",
        trigger_mutation=@axiom.MutationEventKind::Create,
        trigger_match=Some(
          @axiom.BoolExp::atom(
            "interaction_name",
            @axiom.MatchOp::eq(Json::string("rejectOrder")),
          ),
        ),
      ),
    ],
  )

  let order_props : Array[@axiom.Property] = [
    @axiom.Property::string("case_title"),
    @axiom.Property::int("severity"),
    @axiom.Property::string("order_no"),
    @axiom.Property::string("merchant_code"),
    @axiom.Property::int("amount"),
    @axiom.Property::float("risk_weight"),
    @axiom.Property::int("sla_deadline_ms"),
    @axiom.Property::string("credit_mode"),
  ]
  if is_v2 {
    order_props.push(
      @axiom.Property::string(
        "currency",
        default_value=Some(
          @axiom.DefaultValueSpec::literal(Json::string("USD")),
        ),
      ),
    )
  }
  order_props.push(
    @axiom.Property::string(
      "status",
      computation=Some(@axiom.ComputationSpec::StateMachine(order_sm)),
    ),
  )
  order_props.push(
    @axiom.Property::int(
      "invoice_no",
      nullable=true,
      computation=Some(
        @axiom.ComputationSpec::ScopedSequence(
          @axiom.ScopedSequenceSpec::new(
            name="merchant_invoice_seq",
            scope=[
              @axiom.ScopedSequenceScopeItem::ScalarScope(
                name="merchant_code",
                scalar_type=@axiom.ScalarType::String,
                path="merchant_code",
              ),
            ],
            initial_value=1001L,
            step=1L,
          ),
        ),
      ),
    ),
  )
  order_props.push(
    @axiom.Property::string(
      "sla_state",
      nullable=true,
      computation=Some(
        @axiom.ComputationSpec::RealTime({
          data_deps: [],
          attribute_query: ["sla_deadline_ms"],
          callback_name: "order_sla_state",
          next_recompute_name: Some("order_sla_next"),
        }),
      ),
    ),
  )
  order_props.push(
    @axiom.Property::int(
      "external_credit_score",
      nullable=true,
      computation=Some(
        @axiom.ComputationSpec::Custom({
          name: "async_external_credit_score",
          data_deps: [],
          event_deps: [],
          attribute_query: ["amount", "credit_mode"],
          use_last_value: false,
          async_config: Some(@axiom.AsyncConfig::new()),
          config: None,
        }),
      ),
    ),
  )

  let order_entity = @axiom.Entity::new("Order", properties=order_props, constraints=[
    @axiom.UniqueConstraint::new("uq_order_no", ["order_no"]),
  ])

  let dispute_entity = @axiom.Entity::new("Dispute", properties=[
    @axiom.Property::string("case_title"),
    @axiom.Property::int("severity"),
    @axiom.Property::string("dispute_code"),
    @axiom.Property::string("reason"),
  ])

  let high_value_order = @axiom.Entity::filtered(
    "HighValueOrder",
    base_entity="Order",
    match_exp=@axiom.BoolExp::atom(
      "amount",
      @axiom.MatchOp::gte(Json::number(1000.0)),
    ),
  )

  let review_case = @axiom.Entity::merged(
    "ReviewCase",
    input_entities=["Order", "Dispute"],
    common_properties=[
      @axiom.Property::string("case_title"),
      @axiom.Property::int("severity"),
    ],
  )

  let risk_tag_entity = @axiom.Entity::new(
    "RiskTag",
    properties=[
      @axiom.Property::string("code"),
      @axiom.Property::string("label"),
    ],
    constraints=[@axiom.UniqueConstraint::new("uq_risk_tag_code", ["code"])],
  )

  let shipment_entity = @axiom.Entity::new("Shipment", properties=[
    @axiom.Property::string("tracking_no"),
    @axiom.Property::string("carrier"),
  ])

  let payment_receipt_entity = @axiom.Entity::new(
    "PaymentReceipt",
    properties=[
      @axiom.Property::string("merchant_code"),
      @axiom.Property::string("external_tx_id"),
      @axiom.Property::int("paid_amount"),
    ],
    identity=Some(
      @axiom.EntityIdentity::new("receipt_natural_key", [
        "merchant_code", "external_tx_id",
      ]),
    ),
  )

  // Relations: 1:n, n:n (with prop priority), 1:1 (reliance cascade), n:n self-symmetric
  let merchant_orders = @axiom.Relation::new(
    name=Some("MerchantOrders"),
    source="Merchant",
    source_property="orders",
    target="Order",
    target_property="merchant",
    cardinality=@axiom.Cardinality::OneToMany,
  )
  let order_risk_tags = @axiom.Relation::new(
    name=Some("OrderRiskTags"),
    source="Order",
    source_property="risk_tags",
    target="RiskTag",
    target_property="orders",
    cardinality=@axiom.Cardinality::ManyToMany,
    properties=[@axiom.Property::int("priority")],
  )
  let order_shipment = @axiom.Relation::new(
    name=Some("OrderShipment"),
    source="Order",
    source_property="shipment",
    target="Shipment",
    target_property="order",
    cardinality=@axiom.Cardinality::OneToOne,
    is_target_reliance=true,
  )
  let merchant_partners = @axiom.Relation::new(
    name=Some("MerchantPartners"),
    source="Merchant",
    source_property="partners",
    target="Merchant",
    target_property="partners",
    cardinality=@axiom.Cardinality::ManyToMany,
    is_symmetric=true,
    properties=[@axiom.Property::string("tier", nullable=true)],
  )

  // Dictionaries
  let dicts : Array[@axiom.RealDictionary] = [
    @axiom.RealDictionary::new(
      "platform_gmv",
      @axiom.ScalarType::Float,
      computation=Some(
        @axiom.ComputationSpec::Summation({
          record_name: "Order",
          property_name: None,
          value_field: "amount",
          match_exp: None,
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
  ]
  if is_v2 {
    dicts.push(
      @axiom.RealDictionary::new(
        "v2_high_value_count",
        @axiom.ScalarType::Int,
        computation=Some(
          @axiom.ComputationSpec::Count(
            @axiom.CountSpec::new(record_name="HighValueOrder"),
          ),
        ),
      ),
    )
  }

  // Interactions
  let create_order = @axiom.Interaction::public(
    name="createOrder",
    action=@axiom.Action::new("createOrder", kind=@axiom.ActionKind::Create),
    conditions=Some(
      @axiom.Conditions::single(
        @axiom.Condition::new("positive_amount", handler_name=Some("pos_amt")),
      ),
    ),
  )
  let update_order_amount = @axiom.Interaction::public(
    name="updateOrderAmount",
    action=@axiom.Action::new(
      "updateOrderAmount",
      kind=@axiom.ActionKind::Update,
    ),
  )
  let approve_order = @axiom.Interaction::public(
    name="approveOrder",
    action=@axiom.Action::new(
      "approveOrder",
      kind=@axiom.ActionKind::Custom("approveOrder"),
    ),
  )
  let settle_order = @axiom.Interaction::public(
    name="settleOrder",
    action=@axiom.Action::new(
      "settleOrder",
      kind=@axiom.ActionKind::Custom("settleOrder"),
    ),
  )
  let reject_order = @axiom.Interaction::public(
    name="rejectOrder",
    action=@axiom.Action::new(
      "rejectOrder",
      kind=@axiom.ActionKind::Custom("rejectOrder"),
    ),
  )
  let delete_order = @axiom.Interaction::public(
    name="deleteOrder",
    action=@axiom.Action::new("deleteOrder", kind=@axiom.ActionKind::Delete),
  )
  let file_dispute = @axiom.Interaction::public(
    name="fileDispute",
    action=@axiom.Action::new("fileDispute", kind=@axiom.ActionKind::Create),
  )
  let record_payment_receipt = @axiom.Interaction::public(
    name="recordPaymentReceipt",
    action=@axiom.Action::new(
      "recordPaymentReceipt",
      kind=@axiom.ActionKind::Create,
    ),
  )
  let submit_review = @axiom.Interaction::public(
    name="submit_review",
    action=@axiom.Action::new(
      "submit_review",
      kind=@axiom.ActionKind::Custom("submit_review"),
    ),
  )

  let (risk_case_entity, risk_rsm, risk_ep) = build_risk_approval_specs()

  @axiom.Schema::compile([
    @axiom.SchemaModule::new(
      "fulfillment_parity_mod",
      entities=[
        merchant_entity, order_entity, dispute_entity, high_value_order, review_case,
        risk_tag_entity, shipment_entity, payment_receipt_entity, risk_case_entity,
      ],
      relations=[
        merchant_orders, order_risk_tags, order_shipment, merchant_partners,
      ],
      dictionaries=dicts,
      interactions=[
        create_order, update_order_amount, approve_order, settle_order, reject_order,
        delete_order, file_dispute, record_payment_receipt, submit_review,
      ],
      computation_bindings=[
        @axiom.ComputationBinding::new(
          id=Some("rsm_risk_approval_case"),
          target=@axiom.BindingTarget::Properties(
            record="RiskApprovalCase",
            properties=ReadOnlyArray::from_array(
              risk_rsm.all_owned_properties(),
            ),
          ),
          spec=@axiom.ComputationSpec::RecordStateMachine(risk_rsm),
        ),
      ],
      external_processes=[risk_ep],
    ),
  ])
}

///|
fn build_fulfillment_callbacks() -> @axiom.ComputationCallbacks {
  let cbs = @axiom.ComputationCallbacks::new()
  cbs.register_realtime_value("order_sla_state", fn(_ctx, now_ms, deps) {
    let deadline = match deps.host_record() {
      Some(h) => e2e_sql_int(h.get("sla_deadline_ms"))
      None => 0L
    }
    if now_ms < deadline {
      @axiom.SqlValue::Text("on_time")
    } else {
      @axiom.SqlValue::Text("breached")
    }
  })
  cbs.register_realtime_next("order_sla_next", fn(_ctx, now_ms, deps) {
    let deadline = match deps.host_record() {
      Some(h) => e2e_sql_int(h.get("sla_deadline_ms"))
      None => 0L
    }
    if now_ms < deadline {
      Some(deadline)
    } else {
      None
    }
  })
  cbs
}

///|
fn build_fulfillment_async_engine() -> @axiom.AsyncComputationEngine raise Error {
  let async_engine = @axiom.AsyncComputationEngine::new()
  async_engine.register(
    @axiom.AsyncComputationDef::new(
      "property:Order.external_credit_score",
      @axiom.ComputationTarget::Property(
        entity="Order",
        property="external_credit_score",
      ),
      data_dep_sources=["Order", "Order.amount", "Order.credit_mode"],
      watched_properties=Map([("Order", ["amount", "credit_mode"])]),
      compute=async fn(ctx, host_id) {
        let oid = match host_id {
          Some(id) => id
          None => return @axiom.AsyncComputeOutcome::Skip
        }
        let rec = ctx.find_one(
          "Order",
          @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(oid)),
        ) catch {
          _ => None
        }
        match rec {
          None => @axiom.AsyncComputeOutcome::Skip
          Some(r) => {
            let mode = e2e_sql_str(r.get("credit_mode"))
            let amt = e2e_sql_int(r.get("amount"))
            let order_no = e2e_sql_str(r.get("order_no"))
            if mode == "sync" {
              @axiom.AsyncComputeOutcome::SyncValue(
                @axiom.SqlValue::Int(700L + amt / 10L),
              )
            } else if mode == "async_batch" {
              @axiom.AsyncComputeOutcome::Async(
                args=Json::object(
                  Map([
                    ("order_no", Json::string(order_no)),
                    ("amount", Json::number(amt.to_double())),
                    ("mode", Json::string("batch")),
                  ]),
                ),
                freshness_key=Some("credit:batch-v1"),
              )
            } else if mode == "async" {
              @axiom.AsyncComputeOutcome::Async(
                args=Json::object(
                  Map([
                    ("order_no", Json::string(order_no)),
                    ("amount", Json::number(amt.to_double())),
                    ("mode", Json::string("single")),
                  ]),
                ),
                freshness_key=None,
              )
            } else {
              @axiom.AsyncComputeOutcome::Skip
            }
          }
        }
      },
      async_return=fn(_rctx, result_opt, _args) {
        match result_opt {
          Some(Number(score, ..)) =>
            @axiom.AsyncReturnApplyResult::Value(
              @axiom.SqlValue::Int(score.to_int64()),
            )
          _ => @axiom.AsyncReturnApplyResult::NoOp
        }
      },
    ),
  )
  async_engine
}

///|
fn register_fulfillment_handlers(
  ctrl : @axiom.Controller,
  is_v2~ : Bool,
) -> Unit raise {
  ctrl.register_condition("pos_amt", fn(cctx) {
    match cctx.interaction_ctx.payload.get("amount") {
      Some(@axiom.SqlValue::Int(v)) => v > 0L
      _ => false
    }
  })

  ctrl.register_action("createOrder", async fn(wctx, ictx) {
    let mid = e2e_sql_str(ictx.payload.get("merchant_id"))
    let mcode = e2e_sql_str(ictx.payload.get("merchant_code"))
    let order_no = e2e_sql_str(ictx.payload.get("order_no"))
    let case_title = e2e_sql_str(ictx.payload.get("case_title"))
    let severity = e2e_sql_int(ictx.payload.get("severity"))
    let amount = e2e_sql_int(ictx.payload.get("amount"))
    let risk_weight = e2e_sql_float(ictx.payload.get("risk_weight"))
    let sla_deadline_ms = e2e_sql_int(ictx.payload.get("sla_deadline_ms"))
    let credit_mode = e2e_sql_str(ictx.payload.get("credit_mode"))
    let fields : Map[String, @axiom.SqlValue] = Map([
      ("case_title", @axiom.SqlValue::Text(case_title)),
      ("severity", @axiom.SqlValue::Int(severity)),
      ("order_no", @axiom.SqlValue::Text(order_no)),
      ("merchant_code", @axiom.SqlValue::Text(mcode)),
      ("amount", @axiom.SqlValue::Int(amount)),
      ("risk_weight", @axiom.SqlValue::Float(risk_weight)),
      ("sla_deadline_ms", @axiom.SqlValue::Int(sla_deadline_ms)),
      ("credit_mode", @axiom.SqlValue::Text(credit_mode)),
    ])
    if is_v2 {
      match ictx.payload.get("currency") {
        Some(@axiom.SqlValue::Text(cur)) =>
          fields["currency"] = @axiom.SqlValue::Text(cur)
        _ => ()
      }
    }
    let ord = wctx.create_fact("Order", fields)
    let oid = ord.id().unwrap()
    let _ = wctx.create_relation("MerchantOrders", mid, oid)
    match ictx.payload.get("tracking_no") {
      Some(@axiom.SqlValue::Text(trk)) => {
        let carrier = e2e_sql_str(ictx.payload.get("carrier"))
        let ship = wctx.create_fact(
          "Shipment",
          Map([
            ("tracking_no", @axiom.SqlValue::Text(trk)),
            ("carrier", @axiom.SqlValue::Text(carrier)),
          ]),
        )
        let _ = wctx.create_relation("OrderShipment", oid, ship.id().unwrap())
      }
      _ => ()
    }
  })

  ctrl.register_action("updateOrderAmount", async fn(wctx, ictx) {
    let oid = e2e_sql_str(ictx.payload.get("order_id"))
    let amount = e2e_sql_int(ictx.payload.get("amount"))
    let patch : Map[String, @axiom.SqlValue] = Map([
      ("amount", @axiom.SqlValue::Int(amount)),
    ])
    match ictx.payload.get("credit_mode") {
      Some(@axiom.SqlValue::Text(mode)) =>
        patch["credit_mode"] = @axiom.SqlValue::Text(mode)
      _ => ()
    }
    let _ = wctx.update_fact(
      "Order",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(oid)),
      patch,
    )
  })

  ctrl.register_action("approveOrder", fn(_wctx, _ictx) { () })
  ctrl.register_action("settleOrder", fn(_wctx, _ictx) { () })
  ctrl.register_action("rejectOrder", fn(_wctx, _ictx) { () })

  ctrl.register_action("deleteOrder", async fn(wctx, ictx) {
    let oid = e2e_sql_str(ictx.payload.get("order_id"))
    let _ = wctx.delete_fact(
      "Order",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(oid)),
    )
  })

  ctrl.register_action("fileDispute", async fn(wctx, ictx) {
    let _ = wctx.create_fact(
      "Dispute",
      Map([
        ("case_title", ictx.payload.get("case_title").unwrap()),
        ("severity", ictx.payload.get("severity").unwrap()),
        ("dispute_code", ictx.payload.get("dispute_code").unwrap()),
        ("reason", ictx.payload.get("reason").unwrap()),
      ]),
    )
  })

  ctrl.register_action("recordPaymentReceipt", async fn(wctx, ictx) {
    let _ = wctx.create_fact(
      "PaymentReceipt",
      Map([
        ("merchant_code", ictx.payload.get("merchant_code").unwrap()),
        ("external_tx_id", ictx.payload.get("external_tx_id").unwrap()),
        ("paid_amount", ictx.payload.get("paid_amount").unwrap()),
      ]),
    )
  })

  ctrl.register_action("submit_review", fn(_wctx, _ictx) { () })
}

///|
/// Executes the complete 7-subsystem Multi-Merchant Order Fulfillment & Risk
/// Approval scenario against `driver` (SQLite or PostgreSQL) and returns a
/// canonical key-sorted JSON snapshot string covering all domain records,
/// derived values, views, relations, sequences, v2 RecordStateMachine +
/// ExternalProcess workflows, async tasks, and V1->V2 migration state.
async fn run_fulfillment_parity_scenario(
  driver : &@axiom.DatabaseDriver,
) -> String raise Error {
  let clock = @axiom.ManualClock::new(initial_ms=1700000000000L)
  let callbacks = build_fulfillment_callbacks()
  let schema_v1 = build_fulfillment_schema(is_v2=false)
  let async_engine = build_fulfillment_async_engine()
  let migration_engine = @axiom.MigrationEngine::new()

  let ctrl_v1 = @axiom.Controller::new(
    schema_v1,
    driver,
    clock~,
    registry=@axiom.builtin_computation_registry(
      schema_v1,
      callbacks=Some(callbacks),
    ),
    config=@axiom.ControllerConfig::default(),
  )
  let outbox_v1 = @axiom.OutboxEngine::new(schema_v1, clock~)
  let trigger_v1 = @axiom.ScheduledTriggerEngine::new(schema_v1, clock~)
  let ep_v1 = @axiom.ExternalProcessEngine::new(schema_v1, clock~)
  outbox_v1.attach(ctrl_v1)
  trigger_v1.attach(ctrl_v1)
  ep_v1.attach(ctrl_v1)
  async_engine.attach(ctrl_v1)
  register_fulfillment_handlers(ctrl_v1, is_v2=false)

  // 1. V1 install with MigrationEngine
  let setup_v1 = migration_engine.setup(
    ctrl_v1,
    options=@axiom.SetupMigrationOptions::install(),
  )
  assert_true(setup_v1.installed)
  let v1_model_hash = setup_v1.model_hash

  // 2. Create Merchants, Symmetric Partner Link, and RiskTags
  let m_alpha = ctrl_v1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Merchant",
      Map([
        ("code", @axiom.SqlValue::Text("M-ALPHA")),
        ("name", @axiom.SqlValue::Text("Alpha Trading")),
      ]),
    )
  let m_beta = ctrl_v1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Merchant",
      Map([
        ("code", @axiom.SqlValue::Text("M-BETA")),
        ("name", @axiom.SqlValue::Text("Beta Logistics")),
      ]),
    )
  let m_gamma = ctrl_v1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Merchant",
      Map([
        ("code", @axiom.SqlValue::Text("M-GAMMA")),
        ("name", @axiom.SqlValue::Text("Gamma Retail")),
      ]),
    )
  let alpha_id = m_alpha.id().unwrap()
  let beta_id = m_beta.id().unwrap()
  let gamma_id = m_gamma.id().unwrap()

  // n:n self-symmetric relation MerchantPartners
  let _ = ctrl_v1
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "MerchantPartners",
      alpha_id,
      beta_id,
      properties=Map([("tier", @axiom.SqlValue::Text("gold"))]),
    )
  // Verify symmetry from BOTH sides via hydrated relation query
  let alpha_hydrated = ctrl_v1
    .find_one(
      "Merchant",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(alpha_id)),
      query=@axiom.AttributeQuery::Tree(fields=["code"], relations=[
        @axiom.RelationQuery::new("partners", fields=["code"]),
      ]),
    )
    .unwrap()
  let beta_hydrated = ctrl_v1
    .find_one(
      "Merchant",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(beta_id)),
      query=@axiom.AttributeQuery::Tree(fields=["code"], relations=[
        @axiom.RelationQuery::new("partners", fields=["code"]),
      ]),
    )
    .unwrap()
  let alpha_partners = alpha_hydrated.get_related_many("partners").unwrap()
  let beta_partners = beta_hydrated.get_related_many("partners").unwrap()
  assert_eq(alpha_partners.length(), 1)
  assert_eq(beta_partners.length(), 1)
  assert_eq(e2e_sql_str(alpha_partners[0].get("code")), "M-BETA")
  assert_eq(e2e_sql_str(beta_partners[0].get("code")), "M-ALPHA")

  let tag_high = ctrl_v1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "RiskTag",
      Map([
        ("code", @axiom.SqlValue::Text("HIGH_AMT")),
        ("label", @axiom.SqlValue::Text("High Amount")),
      ]),
    )
  let tag_xborder = ctrl_v1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "RiskTag",
      Map([
        ("code", @axiom.SqlValue::Text("CROSS_BORDER")),
        ("label", @axiom.SqlValue::Text("Cross Border")),
      ]),
    )
  let tag_high_id = tag_high.id().unwrap()
  let tag_xborder_id = tag_xborder.id().unwrap()

  // 3. Entity.identity idempotent set observation (PaymentReceipt)
  let _ = ctrl_v1.dispatch(
    "recordPaymentReceipt",
    @axiom.InteractionContext::new(
      payload=Map([
        ("merchant_code", @axiom.SqlValue::Text("M-ALPHA")),
        ("external_tx_id", @axiom.SqlValue::Text("TX-001")),
        ("paid_amount", @axiom.SqlValue::Int(400L)),
      ]),
    ),
  )
  // Duplicate natural key observes existing record and preserves initial paid_amount=400
  let _ = ctrl_v1.dispatch(
    "recordPaymentReceipt",
    @axiom.InteractionContext::new(
      payload=Map([
        ("merchant_code", @axiom.SqlValue::Text("M-ALPHA")),
        ("external_tx_id", @axiom.SqlValue::Text("TX-001")),
        ("paid_amount", @axiom.SqlValue::Int(999L)),
      ]),
    ),
  )
  // Distinct natural key creates second receipt
  let _ = ctrl_v1.dispatch(
    "recordPaymentReceipt",
    @axiom.InteractionContext::new(
      payload=Map([
        ("merchant_code", @axiom.SqlValue::Text("M-BETA")),
        ("external_tx_id", @axiom.SqlValue::Text("TX-001")),
        ("paid_amount", @axiom.SqlValue::Int(1200L)),
      ]),
    ),
  )
  let all_receipts = ctrl_v1.find_records("PaymentReceipt")
  assert_eq(all_receipts.length(), 2)

  // Verify admission denial on negative amount
  let mut admission_denied = false
  try {
    let _ = ctrl_v1.dispatch(
      "createOrder",
      @axiom.InteractionContext::new(
        payload=Map([
          ("merchant_id", @axiom.SqlValue::Text(alpha_id)),
          ("merchant_code", @axiom.SqlValue::Text("M-ALPHA")),
          ("order_no", @axiom.SqlValue::Text("ORD-BAD")),
          ("case_title", @axiom.SqlValue::Text("Invalid")),
          ("severity", @axiom.SqlValue::Int(1L)),
          ("amount", @axiom.SqlValue::Int(-50L)),
          ("risk_weight", @axiom.SqlValue::Float(1.0)),
          ("sla_deadline_ms", @axiom.SqlValue::Int(1700000010000L)),
          ("credit_mode", @axiom.SqlValue::Text("sync")),
        ]),
      ),
    )
  } catch {
    @axiom.RuntimeError::AdmissionDenied(interaction="createOrder", ..) =>
      admission_denied = true
    _ => ()
  }
  assert_true(admission_denied)

  // 4. Create V1 Orders + Shipments (1:1 reliance) + RiskTags (n:n with priority)
  let _ = ctrl_v1.dispatch(
    "createOrder",
    @axiom.InteractionContext::new(
      payload=Map([
        ("merchant_id", @axiom.SqlValue::Text(alpha_id)),
        ("merchant_code", @axiom.SqlValue::Text("M-ALPHA")),
        ("order_no", @axiom.SqlValue::Text("ORD-A1")),
        ("case_title", @axiom.SqlValue::Text("Order A1 Fulfillment")),
        ("severity", @axiom.SqlValue::Int(1L)),
        ("amount", @axiom.SqlValue::Int(400L)),
        ("risk_weight", @axiom.SqlValue::Float(0.5)),
        ("sla_deadline_ms", @axiom.SqlValue::Int(1700000010000L)),
        ("credit_mode", @axiom.SqlValue::Text("sync")),
        ("tracking_no", @axiom.SqlValue::Text("TRK-A1")),
        ("carrier", @axiom.SqlValue::Text("DHL")),
      ]),
    ),
  )
  let _ = ctrl_v1.dispatch(
    "createOrder",
    @axiom.InteractionContext::new(
      payload=Map([
        ("merchant_id", @axiom.SqlValue::Text(alpha_id)),
        ("merchant_code", @axiom.SqlValue::Text("M-ALPHA")),
        ("order_no", @axiom.SqlValue::Text("ORD-A2")),
        ("case_title", @axiom.SqlValue::Text("Order A2 High Value")),
        ("severity", @axiom.SqlValue::Int(2L)),
        ("amount", @axiom.SqlValue::Int(1200L)),
        ("risk_weight", @axiom.SqlValue::Float(1.5)),
        ("sla_deadline_ms", @axiom.SqlValue::Int(1700000050000L)),
        ("credit_mode", @axiom.SqlValue::Text("async_batch")),
        ("tracking_no", @axiom.SqlValue::Text("TRK-A2")),
        ("carrier", @axiom.SqlValue::Text("FEDEX")),
      ]),
    ),
  )
  let _ = ctrl_v1.dispatch(
    "createOrder",
    @axiom.InteractionContext::new(
      payload=Map([
        ("merchant_id", @axiom.SqlValue::Text(beta_id)),
        ("merchant_code", @axiom.SqlValue::Text("M-BETA")),
        ("order_no", @axiom.SqlValue::Text("ORD-B1")),
        ("case_title", @axiom.SqlValue::Text("Order B1 Cross-Border")),
        ("severity", @axiom.SqlValue::Int(2L)),
        ("amount", @axiom.SqlValue::Int(1600L)),
        ("risk_weight", @axiom.SqlValue::Float(2.0)),
        ("sla_deadline_ms", @axiom.SqlValue::Int(1700000020000L)),
        ("credit_mode", @axiom.SqlValue::Text("async_batch")),
        ("tracking_no", @axiom.SqlValue::Text("TRK-B1")),
        ("carrier", @axiom.SqlValue::Text("UPS")),
      ]),
    ),
  )
  // ORD-G1 on M-GAMMA: low-value, stays pending so snapshot verifies both true/false
  // branches of Every(all_settled), Any(has_high_value), and high_value_order_count=0
  let _ = ctrl_v1.dispatch(
    "createOrder",
    @axiom.InteractionContext::new(
      payload=Map([
        ("merchant_id", @axiom.SqlValue::Text(gamma_id)),
        ("merchant_code", @axiom.SqlValue::Text("M-GAMMA")),
        ("order_no", @axiom.SqlValue::Text("ORD-G1")),
        ("case_title", @axiom.SqlValue::Text("Order G1 Standard")),
        ("severity", @axiom.SqlValue::Int(1L)),
        ("amount", @axiom.SqlValue::Int(250L)),
        ("risk_weight", @axiom.SqlValue::Float(0.25)),
        ("sla_deadline_ms", @axiom.SqlValue::Int(1700000080000L)),
        ("credit_mode", @axiom.SqlValue::Text("sync")),
      ]),
    ),
  )
  // ORD-A3 will be rejected & deleted to verify 1:1 reliance cascade delete of TRK-A3
  let _ = ctrl_v1.dispatch(
    "createOrder",
    @axiom.InteractionContext::new(
      payload=Map([
        ("merchant_id", @axiom.SqlValue::Text(alpha_id)),
        ("merchant_code", @axiom.SqlValue::Text("M-ALPHA")),
        ("order_no", @axiom.SqlValue::Text("ORD-A3")),
        ("case_title", @axiom.SqlValue::Text("Order A3 Cancelled")),
        ("severity", @axiom.SqlValue::Int(1L)),
        ("amount", @axiom.SqlValue::Int(800L)),
        ("risk_weight", @axiom.SqlValue::Float(1.0)),
        ("sla_deadline_ms", @axiom.SqlValue::Int(1700000060000L)),
        ("credit_mode", @axiom.SqlValue::Text("sync")),
        ("tracking_no", @axiom.SqlValue::Text("TRK-A3")),
        ("carrier", @axiom.SqlValue::Text("TNT")),
      ]),
    ),
  )

  let ord_a1 = ctrl_v1
    .find_one(
      "Order",
      @axiom.MatchExp::Eq("order_no", @axiom.SqlValue::Text("ORD-A1")),
    )
    .unwrap()
  let ord_a2 = ctrl_v1
    .find_one(
      "Order",
      @axiom.MatchExp::Eq("order_no", @axiom.SqlValue::Text("ORD-A2")),
    )
    .unwrap()
  let ord_a3 = ctrl_v1
    .find_one(
      "Order",
      @axiom.MatchExp::Eq("order_no", @axiom.SqlValue::Text("ORD-A3")),
    )
    .unwrap()
  let ord_b1 = ctrl_v1
    .find_one(
      "Order",
      @axiom.MatchExp::Eq("order_no", @axiom.SqlValue::Text("ORD-B1")),
    )
    .unwrap()
  let ord_a1_id = ord_a1.id().unwrap()
  let ord_a2_id = ord_a2.id().unwrap()
  let ord_a3_id = ord_a3.id().unwrap()
  let ord_b1_id = ord_b1.id().unwrap()

  // Verify ScopedSequence per merchant_code & sync AsyncComputeOutcome::SyncValue
  assert_eq(e2e_sql_int(ord_a1.get("invoice_no")), 1001L)
  assert_eq(e2e_sql_int(ord_a2.get("invoice_no")), 1002L)
  assert_eq(e2e_sql_int(ord_a3.get("invoice_no")), 1003L)
  assert_eq(e2e_sql_int(ord_b1.get("invoice_no")), 1001L)
  assert_eq(e2e_sql_int(ord_a1.get("external_credit_score")), 740L)
  assert_eq(e2e_sql_int(ord_a3.get("external_credit_score")), 780L)

  // Attach n:n OrderRiskTags with priority property
  let _ = ctrl_v1
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "OrderRiskTags",
      ord_a2_id,
      tag_high_id,
      properties=Map([("priority", @axiom.SqlValue::Int(1L))]),
    )
  let _ = ctrl_v1
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "OrderRiskTags",
      ord_a2_id,
      tag_xborder_id,
      properties=Map([("priority", @axiom.SqlValue::Int(2L))]),
    )
  let _ = ctrl_v1
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "OrderRiskTags",
      ord_b1_id,
      tag_high_id,
      properties=Map([("priority", @axiom.SqlValue::Int(1L))]),
    )

  // Reject and delete ORD-A3 -> verifies StateMachine reject + 1:1 reliance cascade delete of TRK-A3
  let _ = ctrl_v1.dispatch(
    "rejectOrder",
    @axiom.InteractionContext::new(
      payload=Map([("order_id", @axiom.SqlValue::Text(ord_a3_id))]),
    ),
  )
  let ord_a3_rejected = ctrl_v1
    .find_one(
      "Order",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(ord_a3_id)),
    )
    .unwrap()
  assert_eq(e2e_sql_str(ord_a3_rejected.get("status")), "rejected")

  let _ = ctrl_v1.dispatch(
    "deleteOrder",
    @axiom.InteractionContext::new(
      payload=Map([("order_id", @axiom.SqlValue::Text(ord_a3_id))]),
    ),
  )
  assert_true(
    ctrl_v1.find_one(
      "Shipment",
      @axiom.MatchExp::Eq("tracking_no", @axiom.SqlValue::Text("TRK-A3")),
    )
    is None,
  )

  // File a Dispute -> populates second branch of MergedEntity ReviewCase
  let _ = ctrl_v1.dispatch(
    "fileDispute",
    @axiom.InteractionContext::new(
      payload=Map([
        ("dispute_code", @axiom.SqlValue::Text("DSP-1")),
        ("case_title", @axiom.SqlValue::Text("Chargeback on A1")),
        ("severity", @axiom.SqlValue::Int(3L)),
        ("reason", @axiom.SqlValue::Text("duplicate_charge")),
      ]),
    ),
  )
  let review_cases_v1 = ctrl_v1.find_records("ReviewCase")
  assert_eq(review_cases_v1.length(), 5) // 4 Orders (A1, A2, B1, G1) + 1 Dispute

  // 5. AsyncComputationEngine stale-task skip + fresh Applied:
  //    ORD-A2 (T1) and ORD-B1 (T2) both share freshness_key="credit:batch-v1" (T1.id < T2.id).
  //    Delivering T1 first must return Skipped(StaleTask); delivering T2 returns Applied!
  let async_comp_id = "property:Order.external_credit_score"
  let batch_tasks = async_engine.list_tasks(driver, async_comp_id)
  assert_eq(batch_tasks.length(), 2)
  batch_tasks.sort_by(fn(a, b) { a.id.compare(b.id) })
  let t_old = batch_tasks[0]
  let t_new = batch_tasks[1]
  assert_eq(t_old.status, @axiom.AsyncTaskStatus::Pending)
  assert_eq(t_new.status, @axiom.AsyncTaskStatus::Pending)

  let _ = async_engine.complete_task_as_worker(
    driver,
    async_comp_id,
    t_old.id,
    Json::number(610.0),
  )
  let _ = async_engine.complete_task_as_worker(
    driver,
    async_comp_id,
    t_new.id,
    Json::number(880.0),
  )
  let stale_outcome = async_engine.handle_async_return(
    ctrl_v1,
    async_comp_id,
    t_old.id,
  )
  assert_eq(
    stale_outcome,
    @axiom.AsyncReturnOutcome::Skipped(@axiom.AsyncReturnSkipReason::StaleTask),
  )
  let fresh_outcome = async_engine.handle_async_return(
    ctrl_v1,
    async_comp_id,
    t_new.id,
  )
  assert_true(
    fresh_outcome is @axiom.AsyncReturnOutcome::Applied(post_commit_failures=[]),
  )
  let ord_b1_scored = ctrl_v1
    .find_one(
      "Order",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(ord_b1_id)),
    )
    .unwrap()
  assert_eq(e2e_sql_int(ord_b1_scored.get("external_credit_score")), 880L)

  // Update ORD-A2 amount (1200 -> 1600) with per-record async mode -> spawns T3 and applies 895
  let _ = ctrl_v1.dispatch(
    "updateOrderAmount",
    @axiom.InteractionContext::new(
      payload=Map([
        ("order_id", @axiom.SqlValue::Text(ord_a2_id)),
        ("amount", @axiom.SqlValue::Int(1600L)),
        ("credit_mode", @axiom.SqlValue::Text("async")),
      ]),
    ),
  )

  // 6. StateMachine transitions + Every/Any/Count/Summation/WeightedSummation/Average check
  let _ = ctrl_v1.dispatch(
    "approveOrder",
    @axiom.InteractionContext::new(
      payload=Map([("order_id", @axiom.SqlValue::Text(ord_a1_id))]),
    ),
  )
  let _ = ctrl_v1.dispatch(
    "settleOrder",
    @axiom.InteractionContext::new(
      payload=Map([("order_id", @axiom.SqlValue::Text(ord_a1_id))]),
    ),
  )
  let _ = ctrl_v1.dispatch(
    "approveOrder",
    @axiom.InteractionContext::new(
      payload=Map([("order_id", @axiom.SqlValue::Text(ord_a2_id))]),
    ),
  )
  let _ = ctrl_v1.dispatch(
    "settleOrder",
    @axiom.InteractionContext::new(
      payload=Map([("order_id", @axiom.SqlValue::Text(ord_a2_id))]),
    ),
  )
  let _ = ctrl_v1.dispatch(
    "approveOrder",
    @axiom.InteractionContext::new(
      payload=Map([("order_id", @axiom.SqlValue::Text(ord_b1_id))]),
    ),
  )

  // Verify M-ALPHA aggregates before V2 migration
  let alpha_v1 = ctrl_v1
    .find_one(
      "Merchant",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(alpha_id)),
    )
    .unwrap()
  assert_eq(e2e_sql_int(alpha_v1.get("order_count")), 2L)
  assert_eq(e2e_sql_float(alpha_v1.get("total_amount")), 2000.0)
  assert_eq(e2e_sql_float(alpha_v1.get("avg_amount")), 1000.0)
  assert_eq(e2e_sql_float(alpha_v1.get("weighted_risk")), 2600.0)
  assert_true(e2e_sql_bool(alpha_v1.get("all_settled")))
  assert_true(e2e_sql_bool(alpha_v1.get("has_high_value")))

  // 7. RealTime SLA boundary advance via ManualClock
  clock.advance(15000L) // t = 1700000015000L (> ORD-A1 deadline 1700000010000L)
  let _ = ctrl_v1.recompute_time_dependent()
  let ord_a1_after_tick = ctrl_v1
    .find_one(
      "Order",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(ord_a1_id)),
    )
    .unwrap()
  let ord_b1_after_tick = ctrl_v1
    .find_one(
      "Order",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(ord_b1_id)),
    )
    .unwrap()
  assert_eq(e2e_sql_str(ord_a1_after_tick.get("sla_state")), "breached")
  assert_eq(e2e_sql_str(ord_b1_after_tick.get("sla_state")), "on_time")

  // 8. Axiom v2 RecordStateMachine + ExternalProcess + Outbox risk screening workflow
  //    (both approved & rejected branches, optimistic version CAS, and stale fence protection!)
  let case1 = ctrl_v1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "RiskApprovalCase",
      Map([("order_no", @axiom.SqlValue::Text("ORD-A2"))]),
    )
  let case1_id = case1.id().unwrap()

  // Verify stale optimistic version CAS fails with structured ConcurrencyConflict
  let mut saw_cas_conflict = false
  try {
    let _ = ctrl_v1.dispatch(
      "submit_review",
      @axiom.InteractionContext::new(
        user_id=Some("ops_1"),
        payload=Map([
          ("case_id", @axiom.SqlValue::Text(case1_id)),
          ("reviewer", @axiom.SqlValue::Text("compliance_1")),
          ("expected_version", @axiom.SqlValue::Int(99L)),
        ]),
      ),
    )
  } catch {
    @axiom.RuntimeError::ConcurrencyConflict(
      kind=@axiom.ConcurrencyConflictKind::VersionConflict,
      ..
    ) => saw_cas_conflict = true
    _ => ()
  }
  assert_true(saw_cas_conflict)

  // Flow 1: submit_review (version 0 -> 1) -> ExternalProcess attempt_fence=1 -> Completed (approved)
  let _ = ctrl_v1.dispatch(
    "submit_review",
    @axiom.InteractionContext::new(
      user_id=Some("ops_1"),
      payload=Map([
        ("case_id", @axiom.SqlValue::Text(case1_id)),
        ("reviewer", @axiom.SqlValue::Text("compliance_1")),
        ("expected_version", @axiom.SqlValue::Int(0L)),
      ]),
    ),
  )
  let outbox_case1 = outbox_v1.claim_outbox_batch(
    driver,
    "risk-worker-1",
    topic=Some("risk.approval.screening"),
    limit=10,
  )
  assert_eq(outbox_case1.length(), 1)
  assert_true(outbox_v1.ack_outbox(driver, outbox_case1[0].id, "risk-worker-1"))

  let stale_case1_settle = @axiom.settle_external_process(
    ctrl_v1,
    "risk_screening_proc",
    case1_id,
    99L,
    @axiom.ExternalProcessOutcome::Completed(
      Map([("note", Json::string("stale_worker"))]),
    ),
  )
  assert_true(
    stale_case1_settle is @axiom.SettleOutcome::StaleAttemptIgnored(..),
  )

  let applied_case1_settle = @axiom.settle_external_process(
    ctrl_v1,
    "risk_screening_proc",
    case1_id,
    1L,
    @axiom.ExternalProcessOutcome::Completed(
      Map([("note", Json::string("dual_signoff_approved"))]),
    ),
  )
  assert_true(applied_case1_settle is @axiom.SettleOutcome::Applied(..))

  // Flow 2: submit_review -> ExternalProcess attempt_fence=1 -> Failed (rejected)
  let case2 = ctrl_v1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "RiskApprovalCase",
      Map([("order_no", @axiom.SqlValue::Text("ORD-B1"))]),
    )
  let case2_id = case2.id().unwrap()
  let _ = ctrl_v1.dispatch(
    "submit_review",
    @axiom.InteractionContext::new(
      user_id=Some("ops_2"),
      payload=Map([
        ("case_id", @axiom.SqlValue::Text(case2_id)),
        ("reviewer", @axiom.SqlValue::Text("risk_2")),
        ("expected_version", @axiom.SqlValue::Int(0L)),
      ]),
    ),
  )
  let outbox_case2 = outbox_v1.claim_outbox_batch(
    driver,
    "risk-worker-2",
    topic=Some("risk.approval.screening"),
    limit=10,
  )
  assert_eq(outbox_case2.length(), 1)
  assert_true(outbox_v1.ack_outbox(driver, outbox_case2[0].id, "risk-worker-2"))

  let applied_case2_settle = @axiom.settle_external_process(
    ctrl_v1,
    "risk_screening_proc",
    case2_id,
    1L,
    @axiom.ExternalProcessOutcome::Failed(
      Map([("note", Json::string("risk_policy_rejected"))]),
    ),
  )
  assert_true(applied_case2_settle is @axiom.SettleOutcome::Applied(..))

  // 9. Complete ORD-A2's single-record async task T3 + cleanup_async_tasks
  let v1_tasks = async_engine.list_tasks(driver, async_comp_id)
  assert_eq(v1_tasks.length(), 3)
  v1_tasks.sort_by(fn(a, b) { a.id.compare(b.id) })
  let t_a2 = v1_tasks[2]
  assert_eq(t_a2.status, @axiom.AsyncTaskStatus::Pending)
  let _ = async_engine.complete_task_as_worker(
    driver,
    async_comp_id,
    t_a2.id,
    Json::number(895.0),
  )
  let t_a2_outcome = async_engine.handle_async_return(
    ctrl_v1,
    async_comp_id,
    t_a2.id,
  )
  assert_true(
    t_a2_outcome is @axiom.AsyncReturnOutcome::Applied(post_commit_failures=[]),
  )

  let ord_a2_scored = ctrl_v1
    .find_one(
      "Order",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(ord_a2_id)),
    )
    .unwrap()
  assert_eq(e2e_sql_int(ord_a2_scored.get("external_credit_score")), 895L)

  // Capture pre-cleanup async task statuses (1 Skipped stale + 2 Applied)
  let v1_tasks_after_return = async_engine.list_tasks(driver, async_comp_id)
  v1_tasks_after_return.sort_by(fn(a, b) { a.id.compare(b.id) })
  let v1_task_statuses : Array[Json] = []
  for t in v1_tasks_after_return {
    v1_task_statuses.push(
      Json::object(
        Map([
          ("status", Json::string(t.status.to_db_string())),
          ("args", t.args),
          (
            "result",
            match t.result {
              Some(r) => r
              None => Json::null()
            },
          ),
        ]),
      ),
    )
  }

  // Cleanup terminal tasks (Applied + Skipped)
  let cleanup_reports = async_engine.cleanup_async_tasks(ctrl_v1, statuses=[
    @axiom.AsyncTaskStatus::Applied,
    @axiom.AsyncTaskStatus::Skipped,
  ])
  assert_eq(cleanup_reports.length(), 1)
  assert_eq(cleanup_reports[0].removed, 3L)
  let remaining_after_cleanup = async_engine.list_tasks(driver, async_comp_id)
  assert_eq(remaining_after_cleanup.length(), 0)

  // 10. Online Schema Migration (V1 -> V2): add Order.currency ("USD" backfill)
  //     + Merchant.high_value_order_count + v2_high_value_count dictionary
  clock.advance(10000L) // t = 1700000025000L (> ORD-B1 deadline 1700000020000L)
  let schema_v2 = build_fulfillment_schema(is_v2=true)
  let ctrl_v2 = @axiom.Controller::new(
    schema_v2,
    driver,
    clock~,
    registry=@axiom.builtin_computation_registry(
      schema_v2,
      callbacks=Some(callbacks),
    ),
    config=@axiom.ControllerConfig::default(),
  )
  let outbox_v2 = @axiom.OutboxEngine::new(schema_v2, clock~)
  let trigger_v2 = @axiom.ScheduledTriggerEngine::new(schema_v2, clock~)
  let ep_v2 = @axiom.ExternalProcessEngine::new(schema_v2, clock~)
  outbox_v2.attach(ctrl_v2)
  trigger_v2.attach(ctrl_v2)
  ep_v2.attach(ctrl_v2)
  async_engine.attach(ctrl_v2)
  register_fulfillment_handlers(ctrl_v2, is_v2=true)

  let diff_v2 = migration_engine.generate_migration_diff(ctrl_v2)
  let decisions_v2 : Array[@axiom.MigrationDecision] = []
  for req in diff_v2.required_decisions {
    match req {
      @axiom.MigrationDecisionRequirement::Computation(
        id~,
        data_context~,
        recommended_decision~,
        ..
      ) =>
        decisions_v2.push(
          @axiom.MigrationDecision::Computation(
            id~,
            data_context~,
            decision=recommended_decision,
            reason="approve V2 additive derived computations",
          ),
        )
      _ => ()
    }
  }
  let approved_v2 = @axiom.approve_migration_diff(diff_v2, decisions_v2)
  let plan_v2 = migration_engine.migrate(
    ctrl_v2,
    options=@axiom.MigrationOptions::new(approved_diff=Some(approved_v2)),
  )
  assert_eq(plan_v2.fact_property_backfills.length(), 1)

  // Verify V2 backfill immediately after migrate
  let ord_a1_post_mig = ctrl_v2
    .find_one(
      "Order",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(ord_a1_id)),
    )
    .unwrap()
  assert_eq(e2e_sql_str(ord_a1_post_mig.get("currency")), "USD")
  assert_eq(e2e_sql_int(ctrl_v2.get_global_value("v2_high_value_count")), 2L)

  // 11. Post-Migration V2 Dispatch + Post-Commit Hook + BusinessTransaction + RealTime Tick + Async Delivery
  let post_commit_log : Array[String] = []
  ctrl_v2.register_post_commit("createOrder", fn(pctx) {
    let ono = e2e_sql_str(pctx.interaction_ctx.payload.get("order_no"))
    post_commit_log.push("committed:" + ono)
    Some(Json::string("notified:" + ono))
  })
  let _ = ctrl_v2.recompute_time_dependent() // ORD-B1 now breaches SLA at 1700000025000L

  let d_v2_create = ctrl_v2.dispatch(
    "createOrder",
    @axiom.InteractionContext::new(
      payload=Map([
        ("merchant_id", @axiom.SqlValue::Text(beta_id)),
        ("merchant_code", @axiom.SqlValue::Text("M-BETA")),
        ("order_no", @axiom.SqlValue::Text("ORD-B2")),
        ("case_title", @axiom.SqlValue::Text("Order B2 V2 EUR")),
        ("severity", @axiom.SqlValue::Int(2L)),
        ("amount", @axiom.SqlValue::Int(1000L)),
        ("risk_weight", @axiom.SqlValue::Float(1.0)),
        ("sla_deadline_ms", @axiom.SqlValue::Int(1700000090000L)),
        ("credit_mode", @axiom.SqlValue::Text("async")),
        ("currency", @axiom.SqlValue::Text("EUR")),
        ("tracking_no", @axiom.SqlValue::Text("TRK-B2")),
        ("carrier", @axiom.SqlValue::Text("EMS")),
      ]),
    ),
  )
  assert_true(@axiom.is_post_commit_phase_complete(d_v2_create))
  assert_eq(post_commit_log, ["committed:ORD-B2"])
  let ord_b2 = ctrl_v2
    .find_one(
      "Order",
      @axiom.MatchExp::Eq("order_no", @axiom.SqlValue::Text("ORD-B2")),
    )
    .unwrap()
  let ord_b2_id = ord_b2.id().unwrap()
  // ScopedSequence continues across V1 -> V2 migration for M-BETA: 1001 -> 1002
  assert_eq(e2e_sql_int(ord_b2.get("invoice_no")), 1002L)
  assert_eq(e2e_sql_str(ord_b2.get("currency")), "EUR")

  // Complete V2 async credit score task for ORD-B2
  let v2_tasks = async_engine.list_tasks(driver, async_comp_id)
  assert_eq(v2_tasks.length(), 1)
  let _ = async_engine.complete_task_as_worker(
    driver,
    async_comp_id,
    v2_tasks[0].id,
    Json::number(915.0),
  )
  let v2_async_outcome = async_engine.handle_async_return(
    ctrl_v2,
    async_comp_id,
    v2_tasks[0].id,
  )
  assert_true(
    v2_async_outcome
    is @axiom.AsyncReturnOutcome::Applied(post_commit_failures=[]),
  )

  // Settle ORD-B1 and approve+settle ORD-B2 atomically inside BusinessTransactionScope
  let bt_settle = ctrl_v2.run_in_business_transaction(
    @axiom.BusinessTransactionOptions::new(name="settle_beta_batch"),
    async fn(scope) {
      let _ = scope.dispatch(
        "settleOrder",
        @axiom.InteractionContext::new(
          payload=Map([("order_id", @axiom.SqlValue::Text(ord_b1_id))]),
        ),
      )
      let _ = scope.dispatch(
        "approveOrder",
        @axiom.InteractionContext::new(
          payload=Map([("order_id", @axiom.SqlValue::Text(ord_b2_id))]),
        ),
      )
      let _ = scope.dispatch(
        "settleOrder",
        @axiom.InteractionContext::new(
          payload=Map([("order_id", @axiom.SqlValue::Text(ord_b2_id))]),
        ),
      )
      "settled_3"
    },
  )
  assert_eq(bt_settle.value, "settled_3")
  assert_eq(bt_settle.dispatch_results.length(), 3)

  // Assert final ground-truth aggregates across all 3 merchants & global dictionaries
  let gamma_final = ctrl_v2
    .find_one(
      "Merchant",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(gamma_id)),
    )
    .unwrap()
  assert_eq(e2e_sql_int(gamma_final.get("order_count")), 1L)
  assert_eq(e2e_sql_float(gamma_final.get("total_amount")), 250.0)
  assert_eq(e2e_sql_float(gamma_final.get("weighted_risk")), 62.5)
  assert_eq(e2e_sql_float(gamma_final.get("avg_amount")), 250.0)
  assert_false(e2e_sql_bool(gamma_final.get("all_settled")))
  assert_false(e2e_sql_bool(gamma_final.get("has_high_value")))
  assert_eq(e2e_sql_int(gamma_final.get("high_value_order_count")), 0L)
  assert_eq(e2e_sql_float(ctrl_v2.get_global_value("platform_gmv")), 4850.0)
  assert_eq(e2e_sql_int(ctrl_v2.get_global_value("v2_high_value_count")), 3L)

  // 12. Build Canonical Deterministic JSON Snapshot across ALL 8 subsystems
  let id_to_logical : Map[String, String] = Map([])
  let merchants = ctrl_v2.find_records("Merchant")
  merchants.sort_by(fn(a, b) {
    e2e_lex_compare(e2e_sql_str(a.get("code")), e2e_sql_str(b.get("code")))
  })
  for m in merchants {
    id_to_logical[m.id().unwrap()] = "Merchant:" + e2e_sql_str(m.get("code"))
  }

  let orders = ctrl_v2.find_records("Order")
  orders.sort_by(fn(a, b) {
    e2e_lex_compare(
      e2e_sql_str(a.get("order_no")),
      e2e_sql_str(b.get("order_no")),
    )
  })
  for o in orders {
    id_to_logical[o.id().unwrap()] = "Order:" + e2e_sql_str(o.get("order_no"))
  }

  let disputes = ctrl_v2.find_records("Dispute")
  disputes.sort_by(fn(a, b) {
    e2e_lex_compare(
      e2e_sql_str(a.get("dispute_code")),
      e2e_sql_str(b.get("dispute_code")),
    )
  })
  for d in disputes {
    id_to_logical[d.id().unwrap()] = "Dispute:" +
      e2e_sql_str(d.get("dispute_code"))
  }

  let risk_tags = ctrl_v2.find_records("RiskTag")
  risk_tags.sort_by(fn(a, b) {
    e2e_lex_compare(e2e_sql_str(a.get("code")), e2e_sql_str(b.get("code")))
  })
  for rt in risk_tags {
    id_to_logical[rt.id().unwrap()] = "RiskTag:" + e2e_sql_str(rt.get("code"))
  }

  let shipments = ctrl_v2.find_records("Shipment")
  shipments.sort_by(fn(a, b) {
    e2e_lex_compare(
      e2e_sql_str(a.get("tracking_no")),
      e2e_sql_str(b.get("tracking_no")),
    )
  })
  for s in shipments {
    id_to_logical[s.id().unwrap()] = "Shipment:" +
      e2e_sql_str(s.get("tracking_no"))
  }

  let receipts = ctrl_v2.find_records("PaymentReceipt")
  receipts.sort_by(fn(a, b) {
    let ka = e2e_sql_str(a.get("merchant_code")) +
      "#" +
      e2e_sql_str(a.get("external_tx_id"))
    let kb = e2e_sql_str(b.get("merchant_code")) +
      "#" +
      e2e_sql_str(b.get("external_tx_id"))
    e2e_lex_compare(ka, kb)
  })
  for r in receipts {
    let k = e2e_sql_str(r.get("merchant_code")) +
      "#" +
      e2e_sql_str(r.get("external_tx_id"))
    id_to_logical[r.id().unwrap()] = "PaymentReceipt:" + k
  }

  // Serialize Merchants
  let merchants_json : Array[Json] = []
  for m in merchants {
    merchants_json.push(
      Json::object(
        Map([
          ("code", e2e_sql_to_json(m.get("code"))),
          ("name", e2e_sql_to_json(m.get("name"))),
          ("order_count", e2e_sql_to_json(m.get("order_count"))),
          ("total_amount", e2e_sql_to_json(m.get("total_amount"))),
          ("weighted_risk", e2e_sql_to_json(m.get("weighted_risk"))),
          ("avg_amount", e2e_sql_to_json(m.get("avg_amount"))),
          ("all_settled", e2e_sql_to_json(m.get("all_settled"))),
          ("has_high_value", e2e_sql_to_json(m.get("has_high_value"))),
          (
            "high_value_order_count",
            e2e_sql_to_json(m.get("high_value_order_count")),
          ),
        ]),
      ),
    )
  }

  // Serialize Orders
  let orders_json : Array[Json] = []
  for o in orders {
    orders_json.push(
      Json::object(
        Map([
          ("order_no", e2e_sql_to_json(o.get("order_no"))),
          ("merchant_code", e2e_sql_to_json(o.get("merchant_code"))),
          ("case_title", e2e_sql_to_json(o.get("case_title"))),
          ("severity", e2e_sql_to_json(o.get("severity"))),
          ("amount", e2e_sql_to_json(o.get("amount"))),
          ("risk_weight", e2e_sql_to_json(o.get("risk_weight"))),
          ("currency", e2e_sql_to_json(o.get("currency"))),
          ("status", e2e_sql_to_json(o.get("status"))),
          ("invoice_no", e2e_sql_to_json(o.get("invoice_no"))),
          ("sla_deadline_ms", e2e_sql_to_json(o.get("sla_deadline_ms"))),
          ("sla_state", e2e_sql_to_json(o.get("sla_state"))),
          ("credit_mode", e2e_sql_to_json(o.get("credit_mode"))),
          (
            "external_credit_score",
            e2e_sql_to_json(o.get("external_credit_score")),
          ),
        ]),
      ),
    )
  }

  // Serialize FilteredEntity HighValueOrder
  let hv_orders = ctrl_v2.find_records("HighValueOrder")
  let hv_order_nos : Array[String] = []
  for hvo in hv_orders {
    hv_order_nos.push(e2e_sql_str(hvo.get("order_no")))
  }
  hv_order_nos.sort_by(e2e_lex_compare)
  let hv_orders_json : Array[Json] = hv_order_nos.map(fn(s) { Json::string(s) })

  // Serialize MergedEntity ReviewCase
  let review_cases = ctrl_v2.find_records("ReviewCase")
  review_cases.sort_by(fn(a, b) {
    let ka = e2e_sql_str(a.get(@axiom.merged_type_column_name)) +
      ":" +
      e2e_sql_str(a.get("case_title"))
    let kb = e2e_sql_str(b.get(@axiom.merged_type_column_name)) +
      ":" +
      e2e_sql_str(b.get("case_title"))
    e2e_lex_compare(ka, kb)
  })
  let review_cases_json : Array[Json] = []
  for rc in review_cases {
    review_cases_json.push(
      Json::object(
        Map([
          ("type", e2e_sql_to_json(rc.get(@axiom.merged_type_column_name))),
          ("case_title", e2e_sql_to_json(rc.get("case_title"))),
          ("severity", e2e_sql_to_json(rc.get("severity"))),
        ]),
      ),
    )
  }

  // Serialize Disputes, RiskTags, Shipments, PaymentReceipts
  let disputes_json : Array[Json] = []
  for d in disputes {
    disputes_json.push(
      Json::object(
        Map([
          ("dispute_code", e2e_sql_to_json(d.get("dispute_code"))),
          ("case_title", e2e_sql_to_json(d.get("case_title"))),
          ("severity", e2e_sql_to_json(d.get("severity"))),
          ("reason", e2e_sql_to_json(d.get("reason"))),
        ]),
      ),
    )
  }

  let risk_tags_json : Array[Json] = []
  for rt in risk_tags {
    risk_tags_json.push(
      Json::object(
        Map([
          ("code", e2e_sql_to_json(rt.get("code"))),
          ("label", e2e_sql_to_json(rt.get("label"))),
        ]),
      ),
    )
  }

  let shipments_json : Array[Json] = []
  for s in shipments {
    shipments_json.push(
      Json::object(
        Map([
          ("tracking_no", e2e_sql_to_json(s.get("tracking_no"))),
          ("carrier", e2e_sql_to_json(s.get("carrier"))),
        ]),
      ),
    )
  }

  let receipts_json : Array[Json] = []
  for r in receipts {
    receipts_json.push(
      Json::object(
        Map([
          ("merchant_code", e2e_sql_to_json(r.get("merchant_code"))),
          ("external_tx_id", e2e_sql_to_json(r.get("external_tx_id"))),
          ("paid_amount", e2e_sql_to_json(r.get("paid_amount"))),
        ]),
      ),
    )
  }

  // Serialize Relations using deterministic logical keys
  let rel_merchant_orders = ctrl_v2.find_relations("MerchantOrders")
  let merchant_orders_entries : Array[(String, Json)] = []
  for rel in rel_merchant_orders {
    let s_key = e2e_map_id(id_to_logical, e2e_sql_str(rel.get("source_id")))
    let t_key = e2e_map_id(id_to_logical, e2e_sql_str(rel.get("target_id")))
    merchant_orders_entries.push(
      (
        s_key + "->" + t_key,
        Json::object(
          Map([
            ("merchant", Json::string(s_key)),
            ("order", Json::string(t_key)),
          ]),
        ),
      ),
    )
  }
  merchant_orders_entries.sort_by(fn(a, b) { e2e_lex_compare(a.0, b.0) })
  let merchant_orders_json : Array[Json] = merchant_orders_entries.map(fn(p) {
    p.1
  })

  let rel_order_tags = ctrl_v2.find_relations("OrderRiskTags")
  let order_tags_entries : Array[(String, Json)] = []
  for rel in rel_order_tags {
    let s_key = e2e_map_id(id_to_logical, e2e_sql_str(rel.get("source_id")))
    let t_key = e2e_map_id(id_to_logical, e2e_sql_str(rel.get("target_id")))
    let sort_k = s_key + "->" + t_key
    order_tags_entries.push(
      (
        sort_k,
        Json::object(
          Map([
            ("order", Json::string(s_key)),
            ("tag", Json::string(t_key)),
            ("priority", e2e_sql_to_json(rel.get("priority"))),
          ]),
        ),
      ),
    )
  }
  order_tags_entries.sort_by(fn(a, b) { e2e_lex_compare(a.0, b.0) })
  let order_tags_json : Array[Json] = order_tags_entries.map(fn(p) { p.1 })

  let rel_shipments = ctrl_v2.find_relations("OrderShipment")
  let order_ship_entries : Array[(String, Json)] = []
  for rel in rel_shipments {
    let s_key = e2e_map_id(id_to_logical, e2e_sql_str(rel.get("source_id")))
    let t_key = e2e_map_id(id_to_logical, e2e_sql_str(rel.get("target_id")))
    order_ship_entries.push(
      (
        s_key + "->" + t_key,
        Json::object(
          Map([
            ("order", Json::string(s_key)),
            ("shipment", Json::string(t_key)),
          ]),
        ),
      ),
    )
  }
  order_ship_entries.sort_by(fn(a, b) { e2e_lex_compare(a.0, b.0) })
  let order_ship_json : Array[Json] = order_ship_entries.map(fn(p) { p.1 })

  let rel_partners = ctrl_v2.find_relations("MerchantPartners")
  let partner_entries : Array[(String, Json)] = []
  for rel in rel_partners {
    let a_key = e2e_map_id(id_to_logical, e2e_sql_str(rel.get("source_id")))
    let b_key = e2e_map_id(id_to_logical, e2e_sql_str(rel.get("target_id")))
    let (lo, hi) = if e2e_lex_compare(a_key, b_key) <= 0 {
      (a_key, b_key)
    } else {
      (b_key, a_key)
    }
    partner_entries.push(
      (
        lo + "<->" + hi,
        Json::object(
          Map([
            ("merchant_a", Json::string(lo)),
            ("merchant_b", Json::string(hi)),
            ("tier", e2e_sql_to_json(rel.get("tier"))),
          ]),
        ),
      ),
    )
  }
  partner_entries.sort_by(fn(a, b) { e2e_lex_compare(a.0, b.0) })
  let partners_json : Array[Json] = partner_entries.map(fn(p) { p.1 })

  // Serialize Async Tasks (final V2 state + V1 lifecycle outcomes)
  let v2_tasks_final = async_engine.list_tasks(driver, async_comp_id)
  v2_tasks_final.sort_by(fn(a, b) { a.id.compare(b.id) })
  let v2_tasks_json : Array[Json] = []
  for t in v2_tasks_final {
    let host_logical = match t.host_record_id {
      Some(hid) => Json::string(e2e_map_id(id_to_logical, hid))
      None => Json::null()
    }
    v2_tasks_json.push(
      Json::object(
        Map([
          ("host", host_logical),
          ("status", Json::string(t.status.to_db_string())),
          ("args", t.args),
          (
            "result",
            match t.result {
              Some(r) => r
              None => Json::null()
            },
          ),
        ]),
      ),
    )
  }

  // Serialize v2 RiskApprovalCase records & acknowledged Outbox entries
  let risk_cases = ctrl_v2.find_records("RiskApprovalCase")
  risk_cases.sort_by(fn(a, b) {
    e2e_lex_compare(
      e2e_sql_str(a.get("order_no")),
      e2e_sql_str(b.get("order_no")),
    )
  })
  let risk_cases_json : Array[Json] = []
  for rc in risk_cases {
    risk_cases_json.push(
      Json::object(
        Map([
          ("order_no", e2e_sql_to_json(rc.get("order_no"))),
          ("status", e2e_sql_to_json(rc.get("status"))),
          ("reviewer", e2e_sql_to_json(rc.get("reviewer"))),
          ("decision_note", e2e_sql_to_json(rc.get("decision_note"))),
          ("version", e2e_sql_to_json(rc.get("version"))),
          ("attempt_fence", e2e_sql_to_json(rc.get("attempt_fence"))),
        ]),
      ),
    )
  }
  let acked_outbox = outbox_v2.list_entries(
    driver,
    topic=Some("risk.approval.screening"),
    status=Some(@axiom.OutboxStatus::Acked),
  )
  assert_eq(acked_outbox.length(), 2)
  let risk_approvals_json = Json::object(
    Map([
      ("cases", Json::array(risk_cases_json)),
      ("acked_outbox_count", Json::number(acked_outbox.length().to_double())),
    ]),
  )

  // Serialize Migration manifest & runs
  let loaded_manifest = @axiom.load_migration_manifest(driver).unwrap()
  let migration_runs = @axiom.list_migration_runs(driver)
  let runs_json : Array[Json] = []
  for run in migration_runs {
    runs_json.push(
      Json::object(
        Map([
          ("id", Json::string(run.id)),
          ("target_model_hash", Json::string(run.target_model_hash)),
          ("approved_diff_hash", Json::string(run.approved_diff_hash)),
          ("phase", Json::string(run.phase.as_str())),
          ("status", Json::string(run.status.as_str())),
          ("updated_at", Json::number(run.updated_at.to_double())),
        ]),
      ),
    )
  }

  let snapshot = Json::object(
    Map([
      ("merchants", Json::array(merchants_json)),
      ("orders", Json::array(orders_json)),
      ("disputes", Json::array(disputes_json)),
      ("risk_tags", Json::array(risk_tags_json)),
      ("high_value_orders", Json::array(hv_orders_json)),
      ("review_cases", Json::array(review_cases_json)),
      ("shipments", Json::array(shipments_json)),
      ("payment_receipts", Json::array(receipts_json)),
      (
        "relations",
        Json::object(
          Map([
            ("merchant_orders", Json::array(merchant_orders_json)),
            ("order_risk_tags", Json::array(order_tags_json)),
            ("order_shipments", Json::array(order_ship_json)),
            ("merchant_partners", Json::array(partners_json)),
          ]),
        ),
      ),
      (
        "post_commit_log",
        Json::array(post_commit_log.map(fn(s) { Json::string(s) })),
      ),
      (
        "dictionaries",
        Json::object(
          Map([
            (
              "platform_gmv",
              e2e_sql_to_json(ctrl_v2.get_global_value("platform_gmv")),
            ),
            (
              "v2_high_value_count",
              e2e_sql_to_json(ctrl_v2.get_global_value("v2_high_value_count")),
            ),
          ]),
        ),
      ),
      ("risk_approvals", risk_approvals_json),
      (
        "async_computations",
        Json::object(
          Map([
            ("v1_stale_outcome", Json::string("Skipped:stale-task")),
            ("v1_fresh_outcome", Json::string("Applied")),
            ("v1_pre_cleanup_tasks", Json::array(v1_task_statuses)),
            (
              "v1_cleanup_removed",
              Json::number(cleanup_reports[0].removed.to_double()),
            ),
            ("v2_final_tasks", Json::array(v2_tasks_json)),
          ]),
        ),
      ),
      (
        "migration",
        Json::object(
          Map([
            ("v1_model_hash", Json::string(v1_model_hash)),
            ("v2_model_hash", Json::string(loaded_manifest.model_hash)),
            ("diff_hash", Json::string(plan_v2.approved_diff_hash)),
            (
              "fact_backfill_count",
              Json::number(plan_v2.fact_property_backfills.length().to_double()),
            ),
            (
              "rebuild_count",
              Json::number(plan_v2.rebuild_plan.length().to_double()),
            ),
            ("runs", Json::array(runs_json)),
          ]),
        ),
      ),
    ]),
  )

  e2e_canonical_json_stringify(snapshot)
}

///|
/// Full-stack 7-subsystem E2E via `@axiom` facade on SQLite.
async test "full-stack 7-subsystem E2E via @axiom facade on SQLite" {
  let sqlite = @axiom.SqliteDriver::open_memory()
  let snap = run_fulfillment_parity_scenario(sqlite)
  println("AXIOM_Q06_SNAPSHOT:sqlite=" + snap)
  @axiom.close_driver(sqlite)
}

///|
/// Full-stack 7-subsystem E2E via `@axiom` facade on PostgreSQL
/// (`127.0.0.1:55439` isolated temporary database with automatic cleanup) plus
/// direct SQLite vs PostgreSQL byte-for-byte canonical snapshot equality check.
async test "full-stack 7-subsystem E2E via @axiom facade on PostgreSQL" {
  let sqlite = @axiom.SqliteDriver::open_memory()
  let sqlite_snap = run_fulfillment_parity_scenario(sqlite)
  @axiom.close_driver(sqlite)
  let pg_snap = @axiom.with_isolated_pg_db("q06_c3_e2_parity", async fn(pg) {
    run_fulfillment_parity_scenario(pg)
  })
  assert_eq(pg_snap, sqlite_snap)
  println("AXIOM_Q06_SNAPSHOT:postgres=" + pg_snap)
}
