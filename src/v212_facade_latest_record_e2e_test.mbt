///|
/// Full-stack `@axiom` facade end-to-end tests verifying:
/// 1. `wctx.create_fact` triggering both `ScopedSequence` and `RecordStateMachine`
///    inside one transaction, followed by zero-extra-SQL retrieval via
///    `DispatchResult::latest_record` and `DispatchResult::final_records`.
/// 2. Preservation of the complete original causal `DispatchResult.mutations`
///    event sequence without mutation.
/// 3. Multi-row creation, update, deletion fallback, and first-appearance order.
/// 4. `@axiom.RecordGuardSpec` + `@axiom.Condition::record_guard` enforcement
///    through the top-level `@axiom` facade on both SQLite and isolated
///    PostgreSQL (`127.0.0.1:55439`) across `native` and `js`.

///|
priv struct LatestRecSqlCounter {
  mut queries : Int32
  mut executes : Int32
  mut tx_count : Int32
}

///|
fn LatestRecSqlCounter::new() -> LatestRecSqlCounter {
  { queries: 0, executes: 0, tx_count: 0, }
}

///|
fn LatestRecSqlCounter::reset(self : LatestRecSqlCounter) -> Unit {
  self.queries = 0
  self.executes = 0
  self.tx_count = 0
}

///|
priv struct LatestRecCountingDriver {
  inner : &@axiom.DatabaseDriver
  counter : LatestRecSqlCounter
}

///|
fn LatestRecCountingDriver::wrap(
  inner : &@axiom.DatabaseDriver,
) -> LatestRecCountingDriver {
  { inner, counter: LatestRecSqlCounter::new(), }
}

///|
impl @axiom.DatabaseDriver for LatestRecCountingDriver with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @axiom.DatabaseDriver for LatestRecCountingDriver with fn capabilities(
  self,
) {
  self.inner.capabilities()
}

///|
impl @axiom.DatabaseDriver for LatestRecCountingDriver with fn query(
  self,
  sql,
  params,
) {
  self.counter.queries = self.counter.queries + 1
  self.inner.query(sql, params)
}

///|
impl @axiom.DatabaseDriver for LatestRecCountingDriver with fn execute(
  self,
  sql,
  params,
) {
  self.counter.executes = self.counter.executes + 1
  self.inner.execute(sql, params)
}

///|
impl @axiom.DatabaseDriver for LatestRecCountingDriver with fn begin_transaction(
  self,
  isolation,
) {
  self.counter.tx_count = self.counter.tx_count + 1
  self.inner.begin_transaction(isolation)
}

///|
impl @axiom.DatabaseDriver for LatestRecCountingDriver with fn commit(self, tx) {
  self.inner.commit(tx)
}

///|
impl @axiom.DatabaseDriver for LatestRecCountingDriver with fn rollback(
  self,
  tx,
) {
  self.inner.rollback(tx)
}

///|
impl @axiom.DatabaseDriver for LatestRecCountingDriver with fn close(self) {
  self.inner.close()
}

///|
async fn run_v212_facade_latest_record_e2e(
  raw_drv : &@axiom.DatabaseDriver,
) -> Unit {
  let counting_drv = LatestRecCountingDriver::wrap(raw_drv)
  let drv : &@axiom.DatabaseDriver = counting_drv

  let ticket_entity = @axiom.Entity::new("Ticket", properties=[
    @axiom.Property::string("tenant_code"),
    @axiom.Property::string("owner_id"),
    @axiom.Property::string("title"),
    @axiom.Property::int("seq_no", nullable=true),
    @axiom.Property::string("status", nullable=true),
    @axiom.Property::string("assigned_to", nullable=true),
  ])
  let signal_entity = @axiom.Entity::new("TicketSignal", properties=[
    @axiom.Property::string("ticket_id"),
    @axiom.Property::string("assignee"),
  ])

  let seq_spec = @axiom.ScopedSequenceSpec::new(
    name="ticket_tenant_seq",
    scope=[
      @axiom.ScopedSequenceScopeItem::ScalarScope(
        name="tenant_code",
        scalar_type=@axiom.ScalarType::String,
        path="tenant_code",
      ),
    ],
    initial_value=100L,
    step=1L,
  )

  let rsm_spec = @axiom.RecordStateMachineSpec::new(
    state_property="status",
    owned_properties=["assigned_to"],
    states=[
      @axiom.StateNodeSpec::new("draft"),
      @axiom.StateNodeSpec::new("active"),
      @axiom.StateNodeSpec::new("closed"),
    ],
    initial_state="draft",
    transfers=[
      @axiom.RecordStateTransferSpec::new(
        current="draft",
        next="active",
        trigger_record="TicketSignal",
        target_id_path="ticket_id",
        trigger_mutation=@axiom.MutationEventKind::Create,
        patch_fields=[
          @axiom.FieldPatchSpec::new(
            property="assigned_to",
            expr=@axiom.FieldPatchExpr::EventPath("assignee"),
          ),
        ],
      ),
      @axiom.RecordStateTransferSpec::new(
        current="active",
        next="closed",
        trigger_record=@axiom.interaction_event_entity_name,
        target_id_path="payload.ticket_id",
        trigger_mutation=@axiom.MutationEventKind::Create,
        trigger_match=Some(
          @axiom.BoolExp::atom(
            "interaction_name",
            @axiom.MatchOp::eq(Json::string("CloseTicket")),
          ),
        ),
      ),
    ],
  )

  let create_activate_inter = @axiom.Interaction::public(
    name="CreateAndActivateTicket",
    action=@axiom.Action::new(
      "CreateAndActivateTicket",
      kind=@axiom.ActionKind::Create,
    ),
    payload=Some(
      @axiom.Payload::new([
        @axiom.PayloadItem::new(
          "tenant_code",
          @axiom.PayloadItemType::Scalar(@axiom.ScalarType::String),
        ),
        @axiom.PayloadItem::new(
          "title",
          @axiom.PayloadItemType::Scalar(@axiom.ScalarType::String),
        ),
        @axiom.PayloadItem::new(
          "assignee",
          @axiom.PayloadItemType::Scalar(@axiom.ScalarType::String),
        ),
      ]),
    ),
  )

  let batch_inter = @axiom.Interaction::public(
    name="ProvisionTicketBatch",
    action=@axiom.Action::new(
      "ProvisionTicketBatch",
      kind=@axiom.ActionKind::Create,
    ),
    payload=Some(
      @axiom.Payload::new([
        @axiom.PayloadItem::new(
          "tenant_code",
          @axiom.PayloadItemType::Scalar(@axiom.ScalarType::String),
        ),
      ]),
    ),
  )

  let guard_spec : @axiom.RecordGuardSpec = @axiom.RecordGuardSpec::new(
    record_name="Ticket",
    id_path="payload.ticket_id",
    not_found_code=Some("TICKET_NOT_FOUND"),
    owner_field=Some("owner_id"),
    forbidden_code=Some("TICKET_FORBIDDEN"),
  )
  let close_inter = @axiom.Interaction::new(
    name="CloseTicket",
    action=@axiom.Action::new("CloseTicket", kind=@axiom.ActionKind::Update),
    payload=Some(
      @axiom.Payload::new([
        @axiom.PayloadItem::new(
          "ticket_id",
          @axiom.PayloadItemType::Scalar(@axiom.ScalarType::String),
        ),
      ]),
    ),
    conditions=Some(
      @axiom.Conditions::single(
        @axiom.Condition::record_guard(
          name="ticket_owner_guard",
          record_name=guard_spec.record_name,
          id_path=guard_spec.id_path,
          not_found_code=guard_spec.not_found_code,
          owner_field=guard_spec.owner_field,
          forbidden_code=guard_spec.forbidden_code,
        ),
      ),
    ),
    visibility=@axiom.InteractionVisibility::Protected,
  )

  let schema = @axiom.Schema::compile([
    @axiom.SchemaModule::new(
      "v212_facade_latest_record_mod",
      entities=[ticket_entity, signal_entity],
      interactions=[create_activate_inter, batch_inter, close_inter],
      computation_bindings=[
        @axiom.ComputationBinding::new(
          id=Some("seq_ticket_tenant"),
          target=@axiom.BindingTarget::Property(
            record="Ticket",
            property="seq_no",
          ),
          spec=@axiom.ComputationSpec::ScopedSequence(seq_spec),
        ),
        @axiom.ComputationBinding::new(
          id=Some("rsm_ticket_lifecycle"),
          target=@axiom.BindingTarget::Properties(
            record="Ticket",
            properties=ReadOnlyArray::from_array(
              rsm_spec.all_owned_properties(),
            ),
          ),
          spec=@axiom.ComputationSpec::RecordStateMachine(rsm_spec),
        ),
      ],
    ),
  ])

  let rt = @axiom.new_managed_controller(schema, drv)
  rt.setup()

  rt.controller.register_action("CreateAndActivateTicket", async fn(
    wctx,
    ictx,
  ) {
    let owner = ictx.user_id.unwrap_or("owner_default")
    let tenant = ictx.payload.get("tenant_code").unwrap().as_text().unwrap()
    let title = ictx.payload.get("title").unwrap().as_text().unwrap()
    let assignee = ictx.payload.get("assignee").unwrap().as_text().unwrap()
    let created = wctx.create_fact(
      "Ticket",
      Map([
        ("tenant_code", @axiom.SqlValue::Text(tenant)),
        ("owner_id", @axiom.SqlValue::Text(owner)),
        ("title", @axiom.SqlValue::Text(title)),
      ]),
    )
    let tid = created.id().unwrap()
    let _ = wctx.create_fact(
      "TicketSignal",
      Map([
        ("ticket_id", @axiom.SqlValue::Text(tid)),
        ("assignee", @axiom.SqlValue::Text(assignee)),
      ]),
    )
  })

  rt.controller.register_action("ProvisionTicketBatch", async fn(wctx, ictx) {
    let owner = ictx.user_id.unwrap_or("owner_default")
    let tenant = ictx.payload.get("tenant_code").unwrap().as_text().unwrap()
    let t1 = wctx.create_fact(
      "Ticket",
      Map([
        ("tenant_code", @axiom.SqlValue::Text(tenant)),
        ("owner_id", @axiom.SqlValue::Text(owner)),
        ("title", @axiom.SqlValue::Text("Batch #1")),
      ]),
    )
    let _t2 = wctx.create_fact(
      "Ticket",
      Map([
        ("tenant_code", @axiom.SqlValue::Text(tenant)),
        ("owner_id", @axiom.SqlValue::Text(owner)),
        ("title", @axiom.SqlValue::Text("Batch #2")),
      ]),
    )
    let t3 = wctx.create_fact(
      "Ticket",
      Map([
        ("tenant_code", @axiom.SqlValue::Text(tenant)),
        ("owner_id", @axiom.SqlValue::Text(owner)),
        ("title", @axiom.SqlValue::Text("Batch #3 (transient)")),
      ]),
    )
    // Activate t1 and t3, then delete t3 within the same transaction
    let _ = wctx.create_fact(
      "TicketSignal",
      Map([
        ("ticket_id", @axiom.SqlValue::Text(t1.id().unwrap())),
        ("assignee", @axiom.SqlValue::Text("lead_eng")),
      ]),
    )
    let _ = wctx.create_fact(
      "TicketSignal",
      Map([
        ("ticket_id", @axiom.SqlValue::Text(t3.id().unwrap())),
        ("assignee", @axiom.SqlValue::Text("temp_eng")),
      ]),
    )
    let _ = wctx.delete_fact(
      "Ticket",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(t3.id().unwrap())),
    )
  })

  rt.controller.register_action("CloseTicket", fn(_wctx, _ictx) { () })

  // 1. Single ticket creation triggering ScopedSequence + RecordStateMachine in one tx
  let res1 = rt.dispatch(
    "CreateAndActivateTicket",
    @axiom.InteractionContext::new(
      user_id=Some("owner_1"),
      payload=Map([
        ("tenant_code", @axiom.SqlValue::Text("TENANT_A")),
        ("title", @axiom.SqlValue::Text("Provision cluster")),
        ("assignee", @axiom.SqlValue::Text("alice")),
      ]),
    ),
  )

  // Reset SQL counters and read converged final record with strictly ZERO SQL queries
  counting_drv.counter.reset()
  let mut ticket_mut_count = 0
  let mut saw_ticket_create = false
  let mut saw_ticket_update = false
  for m in res1.mutations {
    if m.record_name == "Ticket" {
      ticket_mut_count = ticket_mut_count + 1
      match m.kind {
        @axiom.MutationEventKind::Create => saw_ticket_create = true
        @axiom.MutationEventKind::Update => saw_ticket_update = true
        _ => ()
      }
    }
  }
  assert_true(ticket_mut_count >= 2)
  assert_true(saw_ticket_create)
  assert_true(saw_ticket_update)

  let latest1 = res1.latest_record("Ticket").unwrap()
  let tid1 = latest1.id().unwrap()
  let by_id1 = res1.latest_record("Ticket", record_id=tid1).unwrap()
  let finals1 = res1.final_records("Ticket")

  // Strictly zero additional SQL executed
  assert_eq(counting_drv.counter.queries, 0)
  assert_eq(counting_drv.counter.executes, 0)
  assert_eq(counting_drv.counter.tx_count, 0)

  assert_eq(latest1, by_id1)
  assert_eq(finals1, [latest1])
  assert_eq(latest1.get("seq_no"), Some(@axiom.SqlValue::Int(100L)))
  assert_eq(latest1.get("status"), Some(@axiom.SqlValue::Text("active")))
  assert_eq(latest1.get("assigned_to"), Some(@axiom.SqlValue::Text("alice")))
  assert_eq(
    latest1.get("title"),
    Some(@axiom.SqlValue::Text("Provision cluster")),
  )

  // Confirm converged snapshot matches the committed DB row
  let persisted1 = rt
    .find_one("Ticket", @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(tid1)))
    .unwrap()
  assert_eq(persisted1.get("seq_no"), latest1.get("seq_no"))
  assert_eq(persisted1.get("status"), latest1.get("status"))
  assert_eq(persisted1.get("assigned_to"), latest1.get("assigned_to"))
  assert_eq(persisted1.get("title"), latest1.get("title"))

  // 2. Second ticket in same tenant increments ScopedSequence to 101
  let res2 = rt.dispatch(
    "CreateAndActivateTicket",
    @axiom.InteractionContext::new(
      user_id=Some("owner_1"),
      payload=Map([
        ("tenant_code", @axiom.SqlValue::Text("TENANT_A")),
        ("title", @axiom.SqlValue::Text("Rotate keys")),
        ("assignee", @axiom.SqlValue::Text("bob")),
      ]),
    ),
  )
  counting_drv.counter.reset()
  let latest2 = res2.latest_record("Ticket").unwrap()
  assert_eq(counting_drv.counter.queries, 0)
  assert_eq(counting_drv.counter.executes, 0)
  assert_eq(latest2.get("seq_no"), Some(@axiom.SqlValue::Int(101L)))
  assert_eq(latest2.get("status"), Some(@axiom.SqlValue::Text("active")))
  assert_eq(latest2.get("assigned_to"), Some(@axiom.SqlValue::Text("bob")))

  // 3. Multi-row batch: creates 3 tickets (102, 103, 104), activates t1 & t3, deletes t3
  let res_batch = rt.dispatch(
    "ProvisionTicketBatch",
    @axiom.InteractionContext::new(
      user_id=Some("owner_1"),
      payload=Map([("tenant_code", @axiom.SqlValue::Text("TENANT_A"))]),
    ),
  )
  counting_drv.counter.reset()
  let mut deleted_t3_id : String? = None
  for m in res_batch.mutations {
    if m.record_name == "Ticket" && m.kind == @axiom.MutationEventKind::Delete {
      deleted_t3_id = Some(m.record_id)
    }
  }
  let t3_id = deleted_t3_id.unwrap()
  let batch_finals = res_batch.final_records("Ticket")
  let batch_latest = res_batch.latest_record("Ticket").unwrap()
  let deleted_lookup = res_batch.latest_record("Ticket", record_id=t3_id)
  assert_eq(counting_drv.counter.queries, 0)
  assert_eq(counting_drv.counter.executes, 0)
  assert_eq(counting_drv.counter.tx_count, 0)

  // First-appearance order preserved: [t1 (102, active), t2 (103, draft)]; deleted t3 excluded
  assert_eq(batch_finals.length(), 2)
  assert_eq(batch_finals[0].get("seq_no"), Some(@axiom.SqlValue::Int(102L)))
  assert_eq(
    batch_finals[0].get("status"),
    Some(@axiom.SqlValue::Text("active")),
  )
  assert_eq(
    batch_finals[0].get("assigned_to"),
    Some(@axiom.SqlValue::Text("lead_eng")),
  )
  assert_eq(batch_finals[1].get("seq_no"), Some(@axiom.SqlValue::Int(103L)))
  assert_eq(batch_finals[1].get("status"), Some(@axiom.SqlValue::Text("draft")))
  assert_eq(deleted_lookup, None)
  // `t3` was deleted after being written; fallback `latest_record` must return surviving `t1`
  // (t1's activation update was the last surviving write after t2's create/init)
  assert_eq(batch_latest.id(), batch_finals[0].id())
  assert_eq(batch_latest.get("seq_no"), Some(@axiom.SqlValue::Int(102L)))
  assert_eq(batch_latest.get("status"), Some(@axiom.SqlValue::Text("active")))

  // 4. Follow-up CloseTicket guarded via `@axiom.RecordGuardSpec` (404 / 403 / allowed + latest_record)
  let mut saw_404 = false
  try {
    let _ = rt.dispatch(
      "CloseTicket",
      @axiom.InteractionContext::new(
        user_id=Some("owner_1"),
        payload=Map([("ticket_id", @axiom.SqlValue::Text("no_such_ticket"))]),
      ),
    )
  } catch {
    @axiom.RuntimeError::AdmissionDenied(
      code=Some("TICKET_NOT_FOUND"),
      status_hint=Some(404),
      ..
    ) => saw_404 = true
    _ => ()
  }
  assert_true(saw_404)

  let mut saw_403 = false
  try {
    let _ = rt.dispatch(
      "CloseTicket",
      @axiom.InteractionContext::new(
        user_id=Some("other_user"),
        payload=Map([("ticket_id", @axiom.SqlValue::Text(tid1))]),
      ),
    )
  } catch {
    @axiom.RuntimeError::AdmissionDenied(
      code=Some("TICKET_FORBIDDEN"),
      status_hint=Some(403),
      ..
    ) => saw_403 = true
    _ => ()
  }
  assert_true(saw_403)

  let close_res = rt.dispatch(
    "CloseTicket",
    @axiom.InteractionContext::new(
      user_id=Some("owner_1"),
      payload=Map([("ticket_id", @axiom.SqlValue::Text(tid1))]),
    ),
  )
  counting_drv.counter.reset()
  let closed_ticket = close_res.latest_record("Ticket", record_id=tid1).unwrap()
  assert_eq(counting_drv.counter.queries, 0)
  assert_eq(counting_drv.counter.executes, 0)
  assert_eq(closed_ticket.get("status"), Some(@axiom.SqlValue::Text("closed")))
  assert_eq(closed_ticket.get("seq_no"), Some(@axiom.SqlValue::Int(100L)))
}

///|
async test "Full-stack @axiom facade ScopedSequence + RecordStateMachine DispatchResult::latest_record parity on SQLite and PostgreSQL" {
  let sqlite = @axiom.SqliteDriver::open_memory()
  let sqlite_ref : &@axiom.DatabaseDriver = sqlite
  run_v212_facade_latest_record_e2e(sqlite_ref)
  sqlite_ref.close()

  @axiom.with_isolated_pg_db("v212_facade_latest", async fn(pg) {
    run_v212_facade_latest_record_e2e(pg)
  })
}
