///|
/// Full-stack `@axiom` end-to-end verification of `OutboxSpec.trigger_on_enter_match`
/// across `RecordStateMachine` transitions, `ExternalProcessSpec::settle_external_process`,
/// direct non-status column updates, and `Controller::erase_subject(..., Pseudonymize("ANON"))`
/// on both SQLite and isolated PostgreSQL (`127.0.0.1:55439`).

///|
fn count_entries_by_outbox(
  entries : Array[@axiom.OutboxEntry],
  name : String,
) -> Int32 {
  let mut n = 0
  for e in entries {
    if e.spec_name == name {
      n = n + 1
    }
  }
  n
}

///|
async fn run_v212_rsm_and_ep_outbox_edge_e2e(
  drv : &@axiom.DatabaseDriver,
) -> Unit {
  let account = @axiom.Entity::new("Subscriber", properties=[
    @axiom.Property::string(
      "email",
      sensitivity=@axiom.FieldSensitivity::Pii(
        subject_kind="Subscriber",
        subject_key_path="id",
      ),
    ),
  ])
  let work_item = @axiom.Entity::new("WorkItem", properties=[
    @axiom.Property::string("subscriber_id"),
    @axiom.Property::string(
      "subscriber_email",
      sensitivity=@axiom.FieldSensitivity::Pii(
        subject_kind="Subscriber",
        subject_key_path="subscriber_id",
      ),
    ),
    @axiom.Property::string(
      "status",
      default_value=Some(
        @axiom.DefaultValueSpec::Literal(Json::string("draft")),
      ),
    ),
    @axiom.Property::int(
      "attempt_fence",
      default_value=Some(@axiom.DefaultValueSpec::Literal(Json::number(0.0))),
    ),
    @axiom.Property::string("note", nullable=true),
    @axiom.Property::string("artifact_uri", nullable=true),
  ])

  let rsm = @axiom.RecordStateMachineSpec::new(
    state_property="status",
    states=[
      @axiom.StateNodeSpec::new("draft"),
      @axiom.StateNodeSpec::new("queued"),
      @axiom.StateNodeSpec::new("approved"),
      @axiom.StateNodeSpec::new("reopened"),
    ],
    initial_state="draft",
    transfers=[
      @axiom.RecordStateTransferSpec::new(
        current="draft",
        next="queued",
        trigger_record=@axiom.interaction_event_entity_name,
        target_id_path="payload.item_id",
        trigger_match=Some(
          @axiom.BoolExp::atom(
            "interaction_name",
            @axiom.MatchOp::Eq(Json::string("QueueWorkItem")),
          ),
        ),
      ),
      @axiom.RecordStateTransferSpec::new(
        current="draft",
        next="approved",
        trigger_record=@axiom.interaction_event_entity_name,
        target_id_path="payload.item_id",
        trigger_match=Some(
          @axiom.BoolExp::atom(
            "interaction_name",
            @axiom.MatchOp::Eq(Json::string("ApproveWorkItem")),
          ),
        ),
      ),
      @axiom.RecordStateTransferSpec::new(
        current="approved",
        next="reopened",
        trigger_record=@axiom.interaction_event_entity_name,
        target_id_path="payload.item_id",
        trigger_match=Some(
          @axiom.BoolExp::atom(
            "interaction_name",
            @axiom.MatchOp::Eq(Json::string("ReopenWorkItem")),
          ),
        ),
      ),
      @axiom.RecordStateTransferSpec::new(
        current="reopened",
        next="approved",
        trigger_record=@axiom.interaction_event_entity_name,
        target_id_path="payload.item_id",
        trigger_match=Some(
          @axiom.BoolExp::atom(
            "interaction_name",
            @axiom.MatchOp::Eq(Json::string("ApproveWorkItem")),
          ),
        ),
      ),
    ],
  )

  let ep = @axiom.ExternalProcessSpec::new(
    name="proc_work_item",
    host_entity="WorkItem",
    attempt_fence_property="attempt_fence",
    outbox_topic="work.dispatch",
    state_property=Some("status"),
    trigger_state=Some("queued"),
    input_projection=["subscriber_id", "note"],
    on_completed=[
      @axiom.FieldPatchSpec::new(
        property="status",
        expr=@axiom.FieldPatchExpr::Literal(Json::string("approved")),
      ),
      @axiom.FieldPatchSpec::new(
        property="artifact_uri",
        expr=@axiom.FieldPatchExpr::OutcomePath("uri"),
      ),
    ],
  )

  let approved_match = @axiom.BoolExp::atom(
    "status",
    @axiom.MatchOp::Eq(Json::string("approved")),
  )
  let ob_edge = @axiom.OutboxSpec::new(
    name="ob_work_approved_edge",
    topic="work.approved.edge",
    source_record="WorkItem",
    mutation_types=[@axiom.MutationEventKind::Update],
    match_exp=Some(approved_match),
    payload_fields=["status", "artifact_uri", "subscriber_email", "note"],
    trigger_on_enter_match=true,
  )
  let ob_cdc = @axiom.OutboxSpec::new(
    name="ob_work_approved_cdc",
    topic="work.approved.cdc",
    source_record="WorkItem",
    mutation_types=[@axiom.MutationEventKind::Update],
    match_exp=Some(approved_match),
    payload_fields=["status", "artifact_uri", "subscriber_email", "note"],
    include_old_record=true,
    trigger_on_enter_match=false,
  )

  let make_item_interaction = fn(name : String) -> @axiom.Interaction {
    @axiom.Interaction::new(
      name~,
      action=@axiom.Action::new(name, kind=@axiom.ActionKind::Custom(name)),
      payload=Some(
        @axiom.Payload::new([
          @axiom.PayloadItem::new(
            "item_id",
            @axiom.PayloadItemType::Scalar(@axiom.ScalarType::String),
            required=true,
          ),
        ]),
      ),
      visibility=@axiom.InteractionVisibility::Public,
    )
  }

  let schema = @axiom.Schema::compile([
    @axiom.SchemaModule::new(
      "v212_rsm_ep_outbox_mod",
      entities=[account, work_item],
      interactions=[
        make_item_interaction("QueueWorkItem"),
        make_item_interaction("ApproveWorkItem"),
        make_item_interaction("ReopenWorkItem"),
      ],
      computation_bindings=[
        @axiom.ComputationBinding::new(
          id=Some("rsm_work_item_status"),
          target=@axiom.BindingTarget::Property(
            record="WorkItem",
            property="status",
          ),
          spec=@axiom.ComputationSpec::RecordStateMachine(rsm),
        ),
      ],
      external_processes=[ep],
      outboxes=[ob_edge, ob_cdc],
    ),
  ])

  let rt = @axiom.new_managed_controller(schema, drv)
  let outbox = rt.outbox.unwrap()
  let ep_engine = rt.external_processes.unwrap()
  rt.controller.register_action("QueueWorkItem", fn(_wctx, _ictx) { () })
  rt.controller.register_action("ApproveWorkItem", fn(_wctx, _ictx) { () })
  rt.controller.register_action("ReopenWorkItem", fn(_wctx, _ictx) { () })
  rt.setup()

  let _ = rt.controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Subscriber",
      Map([
        ("id", @axiom.SqlValue::Text("sub_1")),
        ("email", @axiom.SqlValue::Text("bob@example.com")),
      ]),
    )

  // Path A: RecordStateMachine transition `draft -> approved`, unrelated column update,
  //         `approved -> reopened -> approved` re-entry.
  let _ = rt.controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "WorkItem",
      Map([
        ("id", @axiom.SqlValue::Text("wi_rsm")),
        ("subscriber_id", @axiom.SqlValue::Text("sub_1")),
        ("subscriber_email", @axiom.SqlValue::Text("bob@example.com")),
        ("note", @axiom.SqlValue::Text("rsm-init")),
      ]),
    )
  let _ = rt.controller.dispatch(
    "ApproveWorkItem",
    @axiom.InteractionContext::new(
      payload=Map([("item_id", @axiom.SqlValue::Text("wi_rsm"))]),
    ),
  )
  let e1 = outbox.list_entries(drv)
  assert_eq(count_entries_by_outbox(e1, "ob_work_approved_edge"), 1)
  assert_eq(count_entries_by_outbox(e1, "ob_work_approved_cdc"), 1)

  // Unrelated column update on RSM-approved row -> 0 duplicate rising-edge
  let _ = rt.controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "WorkItem",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("wi_rsm")),
      Map([("note", @axiom.SqlValue::Text("rsm-note-2"))]),
    )
  let e2 = outbox.list_entries(drv)
  assert_eq(count_entries_by_outbox(e2, "ob_work_approved_edge"), 1)
  assert_eq(count_entries_by_outbox(e2, "ob_work_approved_cdc"), 2)

  // Reopen -> Approve again via RSM -> exactly +1 rising-edge
  let _ = rt.controller.dispatch(
    "ReopenWorkItem",
    @axiom.InteractionContext::new(
      payload=Map([("item_id", @axiom.SqlValue::Text("wi_rsm"))]),
    ),
  )
  let _ = rt.controller.dispatch(
    "ApproveWorkItem",
    @axiom.InteractionContext::new(
      payload=Map([("item_id", @axiom.SqlValue::Text("wi_rsm"))]),
    ),
  )
  let e3 = outbox.list_entries(drv)
  assert_eq(count_entries_by_outbox(e3, "ob_work_approved_edge"), 2)
  assert_eq(count_entries_by_outbox(e3, "ob_work_approved_cdc"), 3)

  // Path B: RSM `draft -> queued` triggers ExternalProcess -> `settle_external_process`
  //         transitions `queued -> approved` -> +1 rising-edge (total 3), then unrelated
  //         update + `erase_subject(Pseudonymize("ANON"))` -> strictly 0 duplicate rising-edge
  let _ = rt.controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "WorkItem",
      Map([
        ("id", @axiom.SqlValue::Text("wi_ep")),
        ("subscriber_id", @axiom.SqlValue::Text("sub_1")),
        ("subscriber_email", @axiom.SqlValue::Text("bob@example.com")),
        ("note", @axiom.SqlValue::Text("ep-init")),
      ]),
    )
  let _ = rt.controller.dispatch(
    "QueueWorkItem",
    @axiom.InteractionContext::new(
      payload=Map([("item_id", @axiom.SqlValue::Text("wi_ep"))]),
    ),
  )
  let queued_row = rt.controller
    .find_one(
      "WorkItem",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("wi_ep")),
    )
    .unwrap()
  let fence = match queued_row.get("attempt_fence") {
    Some(@axiom.SqlValue::Int(i)) => i
    _ => fail("expected attempt_fence >= 1 after QueueWorkItem")
  }
  assert_true(fence >= 1L)

  let settled = ep_engine.settle_external_process(
    rt.controller,
    "proc_work_item",
    "wi_ep",
    fence,
    @axiom.ExternalProcessOutcome::Completed(
      Map([("uri", Json::string("https://cdn.example.invalid/item.bin"))]),
    ),
  )
  match settled {
    @axiom.SettleOutcome::Applied(..) => ()
    other =>
      fail(
        "expected Applied settle outcome, got: " +
        Debug::to_repr(other).to_string(),
      )
  }
  let e4 = outbox.list_entries(drv)
  assert_eq(count_entries_by_outbox(e4, "ob_work_approved_edge"), 3)
  assert_eq(count_entries_by_outbox(e4, "ob_work_approved_cdc"), 4)

  // Unrelated column update on EP-settled row -> 0 duplicate rising-edge
  let _ = rt.controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "WorkItem",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("wi_ep")),
      Map([("note", @axiom.SqlValue::Text("ep-post-settle"))]),
    )
  let e5 = outbox.list_entries(drv)
  assert_eq(count_entries_by_outbox(e5, "ob_work_approved_edge"), 3)
  assert_eq(count_entries_by_outbox(e5, "ob_work_approved_cdc"), 5)

  // Pseudonymize subject `sub_1` (touches BOTH `wi_rsm` and `wi_ep` which are in `approved`)
  // -> rising-edge stays strictly 3 (0 duplicate); default CDC receives 2 sanitized updates (total 7)
  let rep = rt.controller.erase_subject(
    "Subscriber",
    "sub_1",
    @axiom.PiiErasureMode::Pseudonymize("ANON"),
  )
  assert_true(rep.fact_rows_pseudonymized >= 3)

  let e6 = outbox.list_entries(drv)
  assert_eq(count_entries_by_outbox(e6, "ob_work_approved_edge"), 3)
  assert_eq(count_entries_by_outbox(e6, "ob_work_approved_cdc"), 7)
  let mut cdc_anon_hits = 0
  for e in e6 {
    let p_str = e.payload.stringify()
    let o_str = match e.old_record {
      Some(oj) => oj.stringify()
      None => ""
    }
    assert_false(p_str.contains("bob@example.com"))
    assert_false(o_str.contains("bob@example.com"))
    if e.spec_name == "ob_work_approved_cdc" && p_str.contains("ANON") {
      cdc_anon_hits = cdc_anon_hits + 1
    }
  }
  assert_true(cdc_anon_hits >= 2)
}

///|
async test "Full-stack RSM + ExternalProcess + PII Pseudonymize rising-edge outbox parity on SQLite and real PostgreSQL" {
  let sqlite = @axiom.SqliteDriver::open_memory()
  let sqlite_ref : &@axiom.DatabaseDriver = sqlite
  run_v212_rsm_and_ep_outbox_edge_e2e(sqlite_ref)
  sqlite_ref.close()

  @axiom.with_isolated_pg_db("v212_rsm_ob_edge", async fn(pg) {
    run_v212_rsm_and_ep_outbox_edge_e2e(pg)
  })
}
