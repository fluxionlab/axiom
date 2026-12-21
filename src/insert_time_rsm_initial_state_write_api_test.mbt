// Insert-time materialization of `RecordStateMachine` initial state and initial
// version on the write APIs that no other test exercises on a record with a
// state machine:
//
// - `ActionWriteContext::create_relation` (a handler inserting a link);
// - `BusinessTransactionScope::create_relation`;
// - `StorageTransactionScope::create_fact` and `create_facts_batch`;
// - `TransactionalAuditContext::create_fact` and `create_facts_batch`.
//
// These paths already materialized the initial values before every runtime
// insert went through the row-insert entry; the tests keep each of them bound
// to it. The state columns are declared `nullable=false`, so a path that skips
// the entry fails the insert. The shared helpers live in
// `insert_time_rsm_initial_state_test.mbt` and
// `insert_time_rsm_initial_state_paths_test.mbt`.

///|
fn itrsw_schema() -> @core.Schema raise @core.SchemaError {
  let doc = @core.Entity::new("WaDoc", properties=[
    @core.Property::string("title"),
    @core.Property::string("priority", nullable=true),
    @core.Property::string("status", nullable=false),
    @core.Property::int("version", nullable=false),
  ])
  let side_a = @core.Entity::new("WaA", properties=[
    @core.Property::string("title"),
  ])
  let side_b = @core.Entity::new("WaB", properties=[
    @core.Property::string("title"),
  ])
  let pin = @core.Relation::new(
    name=Some("WaPin"),
    source="WaA",
    source_property="pins",
    target="WaB",
    target_property="pinned_by",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::string("label"),
      @core.Property::string("priority", nullable=true),
      @core.Property::string("status", nullable=false),
      @core.Property::int("version", nullable=false),
    ],
  )
  @core.Schema::compile([
    @core.SchemaModule::new(
      "itrsw_mod",
      entities=[doc, side_a, side_b],
      relations=[pin],
      interactions=[
        @core.Interaction::public(
          name="PinWa",
          action=@core.Action::new("pinWa", kind=@core.ActionKind::Create),
          payload=Some(
            @core.Payload::new([
              itrs_string_item("a_id"),
              itrs_string_item("b_id"),
              itrs_string_item("label"),
              itrs_string_item("priority", required=false),
            ]),
          ),
        ),
        @core.Interaction::public(
          name="AuditedPing",
          action=@core.Action::new(
            "auditedPing",
            kind=@core.ActionKind::Custom("auditedPing"),
          ),
          payload=Some(@core.Payload::new([itrs_string_item("title")])),
          persistence=@core.EventPersistence::TransactionalAudit(
            capture_result_ids=false,
            retention_ttl_ms=None,
          ),
        ),
        itrs_advance_interaction("CloseWaDoc"),
        itrs_advance_interaction("CloseWaPin"),
      ],
      computation_bindings=[
        itrs_state_machine_binding("itrsw_doc_rsm", "WaDoc", "CloseWaDoc"),
        itrs_state_machine_binding("itrsw_pin_rsm", "WaPin", "CloseWaPin"),
      ],
    ),
  ])
}

///|
async fn itrsw_run(drv : &@driver.DatabaseDriver) -> Unit {
  let schema = itrsw_schema()
  let ctrl = @runtime.Controller::new(
    schema,
    drv,
    registry=@computations.builtin_computation_registry(schema),
  )
  ctrl.register_action("PinWa", async fn(wctx, ictx) {
    let text = fn(k : String) {
      match ictx.payload.get(k) {
        Some(@driver.SqlValue::Text(s)) => s
        _ => ""
      }
    }
    let props : Map[String, @driver.SqlValue] = Map([
      ("label", itrs_text(text("label"))),
    ])
    match ictx.payload.get("priority") {
      Some(@driver.SqlValue::Text(p)) => props.set("priority", itrs_text(p))
      _ => ()
    }
    let _ = wctx.create_relation(
      "WaPin",
      text("a_id"),
      text("b_id"),
      properties=props,
    )
  })
  ctrl.register_action("AuditedPing", async fn(wctx, ictx) {
    let _ = wctx.create_fact(
      "WaA",
      Map([
        ("title", ictx.payload.get("title").unwrap_or(@driver.SqlValue::Null)),
      ]),
    )
  })
  ctrl.register_transactional_audit_callback(
    async fn(actx) {
      if actx.interaction_name == "AuditedPing" {
        let _ = actx.create_fact(
          "WaDoc",
          Map([("title", itrs_text("audit-1"))]),
        )
        let _ = actx.create_facts_batch("WaDoc", [
          Map([("title", itrs_text("audit-2"))]),
          Map([
            ("title", itrs_text("audit-3")),
            ("priority", itrs_text("urgent")),
          ]),
        ])
      }
    },
    name="itrsw_audit",
  )
  ctrl.setup()
  let a = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("WaA", Map([("title", itrs_text("a"))]))
    .id()
    .unwrap()
  let b1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("WaB", Map([("title", itrs_text("b1"))]))
    .id()
    .unwrap()
  let b2 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("WaB", Map([("title", itrs_text("b2"))]))
    .id()
    .unwrap()
  let b3 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("WaB", Map([("title", itrs_text("b3"))]))
    .id()
    .unwrap()

  // `ActionWriteContext::create_relation`.
  let plain = itrsp_dispatch(
    ctrl,
    "PinWa",
    Map([
      ("a_id", itrs_text(a)),
      ("b_id", itrs_text(b1)),
      ("label", itrs_text("handler")),
    ]),
  )
  assert_eq(
    itrsp_shape(plain.mutations, "WaPin"),
    "Create(status=open,version=0)",
  )
  let urgent = itrsp_dispatch(
    ctrl,
    "PinWa",
    Map([
      ("a_id", itrs_text(a)),
      ("b_id", itrs_text(b2)),
      ("label", itrs_text("handler-urgent")),
      ("priority", itrs_text("urgent")),
    ]),
  )
  assert_eq(
    itrsp_shape(urgent.mutations, "WaPin"),
    "Create(status=escalated,version=0)",
  )

  // `BusinessTransactionScope::create_relation`.
  let _ = ctrl.run_in_business_transaction(
    @runtime.BusinessTransactionOptions::new(name="itrsw_btx"),
    async fn(scope) {
      let _ = scope.create_relation(
        "WaPin",
        a,
        b3,
        properties=Map([("label", itrs_text("btx"))]),
      )
    },
  )
  assert_eq(
    itrsp_stored(ctrl, "WaPin", "label", relation=true),
    "btx:open:0;handler:open:0;handler-urgent:escalated:0",
  )

  // `StorageTransactionScope::create_fact` and `create_facts_batch`.
  ctrl.run_in_storage_transaction(async fn(scope) {
    let _ = scope.create_fact("WaDoc", Map([("title", itrs_text("stx-1"))]))
    let _ = scope.create_facts_batch("WaDoc", [
      Map([("title", itrs_text("stx-2"))]),
      Map([("title", itrs_text("stx-3")), ("priority", itrs_text("urgent"))]),
    ])
  })
  assert_eq(
    itrsp_stored(ctrl, "WaDoc", "title"),
    "stx-1:open:0;stx-2:open:0;stx-3:escalated:0",
  )

  // `TransactionalAuditContext::create_fact` and `create_facts_batch`.
  let _ = itrsp_dispatch(
    ctrl,
    "AuditedPing",
    Map([("title", itrs_text("audited"))]),
  )
  assert_eq(
    itrsp_stored(ctrl, "WaDoc", "title"),
    "stx-1:open:0;stx-2:open:0;audit-1:open:0;audit-2:open:0;stx-3:escalated:0;audit-3:escalated:0",
  )
}

///|
async test "insert-time RSM initial state write APIs: relation links, storage transaction and transactional audit inserts (sqlite)" {
  itrsp_on_sqlite(async fn(drv) { itrsw_run(drv) })
}

///|
async test "insert-time RSM initial state write APIs: relation links, storage transaction and transactional audit inserts (pg)" {
  itrsp_on_pg("itrsw", async fn(drv) { itrsw_run(drv) })
}
