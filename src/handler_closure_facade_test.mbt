///|
/// Issue #19 facade end-to-end: an event-only `Custom` interaction consumed by a
/// named `RecordStateMachine` transfer needs no action handler and passes the
/// handler closure check, while dispatching it really transitions state; a
/// handler-less, unsubscribed `Custom` interaction is reported.
async fn run_handler_closure_facade_e2e(drv : &@axiom.DatabaseDriver) -> Unit {
  let rsm = @axiom.RecordStateMachineSpec::new(
    state_property="status",
    states=[
      @axiom.StateNodeSpec::new("open"),
      @axiom.StateNodeSpec::new("closed"),
    ],
    initial_state="open",
    transfers=[
      @axiom.RecordStateTransferSpec::new(
        current="open",
        next="closed",
        trigger_record=@axiom.interaction_event_entity_name,
        target_id_path="payload.ticket_id",
        trigger_match=Some(
          @axiom.BoolExp::atom(
            "interaction_name",
            @axiom.MatchOp::eq(Json::string("HcfCloseTicket")),
          ),
        ),
      ),
    ],
  )
  let ticket_payload = @axiom.Payload::new([
    @axiom.PayloadItem::new(
      "ticket_id",
      @axiom.PayloadItemType::Scalar(@axiom.ScalarType::String),
      required=true,
    ),
  ])
  let custom = fn(name : String) -> @axiom.Interaction {
    @axiom.Interaction::new(
      name~,
      action=@axiom.Action::new(name, kind=@axiom.ActionKind::Custom(name)),
      payload=Some(ticket_payload),
      visibility=@axiom.InteractionVisibility::Public,
    )
  }
  let schema = @axiom.Schema::compile([
    @axiom.SchemaModule::new(
      "hcf_mod",
      entities=[
        @axiom.Entity::new("HcfTicket", properties=[
          @axiom.Property::string("title"),
          @axiom.Property::string("status"),
        ]),
      ],
      interactions=[custom("HcfCloseTicket"), custom("HcfForgotten")],
      computation_bindings=[
        @axiom.ComputationBinding::new(
          id=Some("hcf_ticket_status"),
          target=@axiom.BindingTarget::Property(
            record="HcfTicket",
            property="status",
          ),
          spec=@axiom.ComputationSpec::RecordStateMachine(rsm),
        ),
      ],
    ),
  ])
  let rt = @axiom.new_managed_controller(schema, drv)
  rt.setup()

  let violations : Array[@axiom.HandlerClosureViolation] = rt.controller.handler_closure_violations()
  assert_eq(violations, [
    {
      interaction_name: "HcfForgotten",
      kind: @axiom.HandlerClosureViolationKind::MissingHandler,
    },
  ])
  rt.controller.verify_handler_closure(ignore=["HcfForgotten"])

  let _ = rt.controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "HcfTicket",
      Map([
        ("id", @axiom.SqlValue::Text("t1")),
        ("title", @axiom.SqlValue::Text("ticket")),
      ]),
    )
  let _ = rt.controller.dispatch(
    "HcfCloseTicket",
    @axiom.InteractionContext::new(
      payload=Map([("ticket_id", @axiom.SqlValue::Text("t1"))]),
    ),
  )
  let rec = rt.controller
    .find_one(
      "HcfTicket",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("t1")),
    )
    .unwrap()
  assert_eq(rec.get("status"), Some(@axiom.SqlValue::Text("closed")))
}

///|
async test "issue 19 facade: RSM-driven Custom interaction passes handler closure (sqlite + pg)" {
  let sq : &@axiom.DatabaseDriver = @axiom.SqliteDriver::open_memory()
  run_handler_closure_facade_e2e(sq)
  sq.close()
  let _ : Unit = @axiom.with_isolated_pg_db("hc_facade", max_connections=4, async fn(
    pg,
  ) {
    let pg_drv : &@axiom.DatabaseDriver = pg
    run_handler_closure_facade_e2e(pg_drv)
  })
}
