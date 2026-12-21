// Tests for EventPersistence::TransactionalAudit native transaction-level batch audit callbacks.
// Covers SQLite and real PostgreSQL (127.0.0.1:55439):
// - 4 multi-frame coalescing rules (Create+Update, Create+Delete net elimination, Update+Update, Update+Delete)
// - Relation deltas (`is_relation == true`) and internal `_InteractionEvent_`/`_DispatchIdempotency_` filtering
// - `@secret` and `SecretPii` redaction across `old_record`, `record`, `interaction_ctx`, and raised errors
// - `TransactionalAuditContext` implementing `RecordReader` (generic + trait object), `create_fact`/`create_facts_batch`
//   in the same transaction with zero recursion, and explicit `NestedDispatch` rejection
// - Automatic `FullSnapshot` upgrade on `TransactionalAudit` dispatches & business transactions
// - `run_in_business_transaction` single pre-commit batching, `SAVEPOINT` rollback exclusion,
//   `Continue` failure exclusion, callback error full rollback, and non-`TransactionalAudit` silence.

///|
fn build_tx_audit_schema() -> @core.Schema raise Error {
  let account = @core.Entity::new("AuditAccount", properties=[
    @core.Property::string("name"),
    @core.Property::int("balance"),
    @core.Property::string(
      "api_key",
      nullable=true,
      sensitivity=@core.FieldSensitivity::Secret,
    ),
    @core.Property::string(
      "tax_id",
      nullable=true,
      sensitivity=@core.FieldSensitivity::SecretPii(
        subject_kind="AuditAccount",
        subject_key_path="id",
      ),
    ),
  ])
  let tag = @core.Entity::new("AuditTag", properties=[
    @core.Property::string("label"),
  ])
  let audit_log = @core.Entity::new("AuditBatchLog", properties=[
    @core.Property::string("interaction_name"),
    @core.Property::string("event_id"),
    @core.Property::string("user_id", nullable=true),
    @core.Property::int("delta_count"),
    @core.Property::string("summary"),
  ])
  let account_tag_rel = @core.Relation::new(
    name=Some("AuditAccountTag"),
    source="AuditAccount",
    target="AuditTag",
    source_property="tags",
    target_property="accounts",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[@core.Property::string("note", nullable=true)],
  )

  let audited_multi = @core.Interaction::public(
    name="AuditedMultiFrame",
    action=@core.Action::new(
      "AuditedMultiFrame",
      kind=@core.ActionKind::Custom("AuditedMultiFrame"),
    ),
    persistence=@core.EventPersistence::TransactionalAudit(
      capture_result_ids=true,
      retention_ttl_ms=None,
    ),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "secret_token",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
          required=false,
          sensitivity=@core.FieldSensitivity::Secret,
        ),
        @core.PayloadItem::new(
          "tag",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
          required=false,
        ),
      ]),
    ),
    idempotency=Some(@core.IdempotencySpec::new("metadata.idem_key")),
  )

  let audited_step_a = @core.Interaction::public(
    name="AuditedStepA",
    action=@core.Action::new(
      "AuditedStepA",
      kind=@core.ActionKind::Custom("AuditedStepA"),
    ),
    persistence=@core.EventPersistence::TransactionalAudit(
      capture_result_ids=false,
      retention_ttl_ms=None,
    ),
  )

  let audited_step_b = @core.Interaction::public(
    name="AuditedStepB",
    action=@core.Action::new(
      "AuditedStepB",
      kind=@core.ActionKind::Custom("AuditedStepB"),
    ),
    persistence=@core.EventPersistence::TransactionalAudit(
      capture_result_ids=false,
      retention_ttl_ms=None,
    ),
  )

  let audited_fail = @core.Interaction::public(
    name="AuditedFailAction",
    action=@core.Action::new(
      "AuditedFailAction",
      kind=@core.ActionKind::Custom("AuditedFailAction"),
    ),
    persistence=@core.EventPersistence::TransactionalAudit(
      capture_result_ids=false,
      retention_ttl_ms=None,
    ),
  )

  let auto_update = @core.Interaction::public(
    name="AutoUpdate",
    action=@core.Action::new(
      "AutoUpdate",
      kind=@core.ActionKind::Custom("AutoUpdate"),
    ),
    persistence=@core.EventPersistence::Auto,
  )

  let telemetry_update = @core.Interaction::public(
    name="TelemetryUpdate",
    action=@core.Action::new(
      "TelemetryUpdate",
      kind=@core.ActionKind::Custom("TelemetryUpdate"),
    ),
    persistence=@core.EventPersistence::TelemetryStream,
  )

  let ephemeral_update = @core.Interaction::public(
    name="EphemeralUpdate",
    action=@core.Action::new(
      "EphemeralUpdate",
      kind=@core.ActionKind::Custom("EphemeralUpdate"),
    ),
    persistence=@core.EventPersistence::Ephemeral,
  )

  @core.Schema::compile([
    @core.SchemaModule::new(
      "tx_audit_mod",
      entities=[account, tag, audit_log],
      relations=[account_tag_rel],
      interactions=[
        audited_multi, audited_step_a, audited_step_b, audited_fail, auto_update,
        telemetry_update, ephemeral_update,
      ],
    ),
  ])
}

///|
async fn[R : @runtime.RecordReader] audit_generic_count_accounts(
  reader : R,
) -> (Int64, Int64) raise @runtime.RuntimeError {
  let cnt = reader.count("AuditAccount", match_exp=@storage.MatchExp::All)
  (cnt, reader.now_ms())
}

///|
async fn audit_dyn_find_account(
  reader : &@runtime.RecordReader,
  id : String,
) -> @storage.Record? raise @runtime.RuntimeError {
  reader.find_one(
    "AuditAccount",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text(id)),
    query=@storage.AttributeQuery::All,
  )
}

///|
async fn run_tx_audit_single_dispatch_suite(
  driver : &@driver.DatabaseDriver,
) -> Unit raise Error {
  let schema = build_tx_audit_schema()
  let clock = @runtime.ManualClock::new(initial_ms=1720000000000L)
  let ctrl = @runtime.Controller::new(schema, driver, clock~)
  ctrl.setup()

  // Seed existing accounts C (for Update+Update), D (for Update+Delete), and a Tag
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "AuditAccount",
      Map([
        ("id", @driver.SqlValue::Text("acc_c")),
        ("name", @driver.SqlValue::Text("orig_c")),
        ("balance", @driver.SqlValue::Int(100L)),
        ("api_key", @driver.SqlValue::Text("SEC_ORIG_C")),
        ("tax_id", @driver.SqlValue::Text("TAX_ORIG_C")),
      ]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "AuditAccount",
      Map([
        ("id", @driver.SqlValue::Text("acc_d")),
        ("name", @driver.SqlValue::Text("orig_d")),
        ("balance", @driver.SqlValue::Int(50L)),
        ("api_key", @driver.SqlValue::Text("SEC_ORIG_D")),
        ("tax_id", @driver.SqlValue::Text("TAX_ORIG_D")),
      ]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "AuditTag",
      Map([
        ("id", @driver.SqlValue::Text("tag_1")),
        ("label", @driver.SqlValue::Text("vip")),
      ]),
    )

  ctrl.register_action("AuditedMultiFrame", async fn(wctx, _ictx) {
    // 1. Create + Update -> Create(None, final)
    let _ = wctx.create_fact(
      "AuditAccount",
      Map([
        ("id", @driver.SqlValue::Text("acc_a")),
        ("name", @driver.SqlValue::Text("draft_a")),
        ("balance", @driver.SqlValue::Int(10L)),
        ("api_key", @driver.SqlValue::Text("SEC_A_1")),
        ("tax_id", @driver.SqlValue::Text("TAX_A_1")),
      ]),
    )
    let _ = wctx.update_fact(
      "AuditAccount",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("acc_a")),
      Map([
        ("name", @driver.SqlValue::Text("final_a")),
        ("balance", @driver.SqlValue::Int(25L)),
      ]),
    )

    // 2. Create + Delete -> net eliminated
    let _ = wctx.create_fact(
      "AuditAccount",
      Map([
        ("id", @driver.SqlValue::Text("acc_b")),
        ("name", @driver.SqlValue::Text("ephemeral_b")),
        ("balance", @driver.SqlValue::Int(999L)),
      ]),
    )
    let _ = wctx.delete_fact(
      "AuditAccount",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("acc_b")),
    )

    // 3. Update + Update -> Update(first_old, final, union_keys)
    let _ = wctx.update_fact(
      "AuditAccount",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("acc_c")),
      Map([
        ("name", @driver.SqlValue::Text("mid_c")),
        ("balance", @driver.SqlValue::Int(200L)),
      ]),
    )
    let _ = wctx.update_fact(
      "AuditAccount",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("acc_c")),
      Map([
        ("balance", @driver.SqlValue::Int(350L)),
        ("api_key", @driver.SqlValue::Text("SEC_NEW_C")),
      ]),
    )

    // 4. Update + Delete -> Delete(first_old, None)
    let _ = wctx.update_fact(
      "AuditAccount",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("acc_d")),
      Map([("balance", @driver.SqlValue::Int(75L))]),
    )
    let _ = wctx.delete_fact(
      "AuditAccount",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("acc_d")),
    )

    // 5. Relation Create + Update -> Create(None, final) with is_relation = true
    let link = wctx.create_relation(
      "AuditAccountTag",
      "acc_c",
      "tag_1",
      properties=Map([("note", @driver.SqlValue::Text("init"))]),
    )
    let link_id = link.id().unwrap()
    let _ = wctx.update_relation(
      "AuditAccountTag",
      link_id,
      Map([("note", @driver.SqlValue::Text("updated"))]),
    )
  })

  ctrl.register_action("AutoUpdate", async fn(wctx, _ictx) {
    let _ = wctx.update_fact(
      "AuditAccount",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("acc_c")),
      Map([("balance", @driver.SqlValue::Int(351L))]),
    )
  })
  ctrl.register_action("TelemetryUpdate", async fn(wctx, _ictx) {
    let _ = wctx.update_fact(
      "AuditAccount",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("acc_c")),
      Map([("balance", @driver.SqlValue::Int(352L))]),
    )
  })
  ctrl.register_action("EphemeralUpdate", async fn(wctx, _ictx) {
    let _ = wctx.update_fact(
      "AuditAccount",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("acc_c")),
      Map([("balance", @driver.SqlValue::Int(353L))]),
    )
  })
  ctrl.register_action("AuditedFailAction", async fn(wctx, _ictx) {
    let _ = wctx.update_fact(
      "AuditAccount",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("acc_c")),
      Map([("balance", @driver.SqlValue::Int(9999L))]),
    )
    wctx.reject(code="ACTION_REJECTED", message="intentional failure")
  })

  let captured_calls : Ref[Int32] = Ref(0)
  let captured_deltas : Array[@runtime.AuditRecordDelta] = []
  let captured_user : Ref[String?] = Ref(None)
  let captured_inter : Ref[String] = Ref("")
  let captured_ev_id : Ref[String] = Ref("")
  let captured_payload_secret : Ref[@driver.SqlValue?] = Ref(None)
  let saw_nested_dispatch_err : Ref[Bool] = Ref(false)
  let fail_audit_callback : Ref[Bool] = Ref(false)

  ctrl.register_transactional_audit_callback(
    async fn(actx) {
      captured_calls.val = captured_calls.val + 1
      captured_user.val = actx.user_id
      captured_inter.val = actx.interaction_name
      captured_ev_id.val = actx.event_id
      captured_payload_secret.val = actx.interaction_ctx.payload.get(
        "secret_token",
      )
      captured_deltas.clear()
      for d in actx.deltas {
        captured_deltas.push(d)
      }

      // Verify RecordReader works both generically and via trait object inside live tx
      let (cnt, ts) = audit_generic_count_accounts(actx)
      assert_eq(cnt, 2L) // acc_a + acc_c survive; acc_b and acc_d deleted
      assert_eq(ts, 1720000000000L)
      let found_c = audit_dyn_find_account(actx, "acc_c")
      assert_true(found_c is Some(_))
      assert_eq(
        found_c.unwrap().get("balance"),
        Some(@driver.SqlValue::Int(350L)),
      )

      // Verify NestedDispatch is explicitly rejected
      let mut got_nested = false
      try {
        let _ = actx.dispatch("AutoUpdate", @runtime.InteractionContext::new())
      } catch {
        @runtime.RuntimeError::NestedDispatch(..) => got_nested = true
        _ => fail("expected NestedDispatch")
      }
      saw_nested_dispatch_err.val = got_nested

      // Write independent audit table rows inside the SAME transaction (no recursion!)
      let _ = actx.create_fact(
        "AuditBatchLog",
        Map([
          ("interaction_name", @driver.SqlValue::Text(actx.interaction_name)),
          ("event_id", @driver.SqlValue::Text(actx.event_id)),
          (
            "user_id",
            match actx.user_id {
              Some(u) => @driver.SqlValue::Text(u)
              None => @driver.SqlValue::Null
            },
          ),
          (
            "delta_count",
            @driver.SqlValue::Int(actx.deltas.length().to_int64()),
          ),
          ("summary", @driver.SqlValue::Text("primary")),
        ]),
      )
      let _ = actx.create_facts_batch("AuditBatchLog", [
        Map([
          ("interaction_name", @driver.SqlValue::Text(actx.interaction_name)),
          ("event_id", @driver.SqlValue::Text(actx.event_id)),
          ("user_id", @driver.SqlValue::Null),
          (
            "delta_count",
            @driver.SqlValue::Int(actx.deltas.length().to_int64()),
          ),
          ("summary", @driver.SqlValue::Text("batch-1")),
        ]),
      ])

      if fail_audit_callback.val {
        raise @runtime.RuntimeError::ActionFailed(
          interaction=actx.interaction_name,
          message="audit failed leaking SEC_NEW_C",
        )
      }
    },
    name="primary_batch_audit",
  )

  // Non-TransactionalAudit interactions MUST NOT trigger callback
  let _ = ctrl.dispatch("AutoUpdate", @runtime.InteractionContext::new())
  let _ = ctrl.dispatch("TelemetryUpdate", @runtime.InteractionContext::new())
  let _ = ctrl.dispatch("EphemeralUpdate", @runtime.InteractionContext::new())
  assert_eq(captured_calls.val, 0)

  // Failed action MUST NOT trigger callback
  let mut saw_action_rej = false
  try {
    let _ = ctrl.dispatch(
      "AuditedFailAction",
      @runtime.InteractionContext::new(),
    )
  } catch {
    @runtime.RuntimeError::ActionRejected(code="ACTION_REJECTED", ..) =>
      saw_action_rej = true
    _ => fail("expected ActionRejected")
  }
  assert_true(saw_action_rej)
  assert_eq(captured_calls.val, 0)

  // Reset acc_c balance back to 100L before the multi-frame dispatch
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "AuditAccount",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("acc_c")),
      Map([("balance", @driver.SqlValue::Int(100L))]),
    )

  // Dispatch AuditedMultiFrame with idempotency key and secret payload
  let ictx = @runtime.InteractionContext::new(
    user_id=Some("actor_42"),
    payload=Map([
      ("secret_token", @driver.SqlValue::Text("PAYLOAD_SECRET_XYZ")),
      ("tag", @driver.SqlValue::Text("ok")),
    ]),
    metadata=Map([("idem_key", @driver.SqlValue::Text("audit-idem-1"))]),
  )
  let res = ctrl.dispatch("AuditedMultiFrame", ictx)
  assert_eq(res.outcome, Some(@runtime.DispatchOutcome::Applied))
  assert_eq(captured_calls.val, 1)
  assert_true(saw_nested_dispatch_err.val)
  assert_eq(captured_user.val, Some("actor_42"))
  assert_eq(captured_inter.val, "AuditedMultiFrame")
  assert_eq(captured_ev_id.val, res.event_id)
  // Secret payload item must be redacted in interaction_ctx
  assert_true(
    captured_payload_secret.val !=
    Some(@driver.SqlValue::Text("PAYLOAD_SECRET_XYZ")),
  )

  // Exactly 4 deltas in first-appearance order: acc_a (Create), acc_c (Update), acc_d (Delete), AuditAccountTag (Create rel)
  // acc_b (Create+Delete) is net eliminated; _InteractionEvent_ and _DispatchIdempotency_ are filtered out!
  assert_eq(captured_deltas.length(), 4)

  // Delta 0: acc_a (Create + Update -> Create(None, final))
  let d0 = captured_deltas[0]
  assert_eq(d0.record_name, "AuditAccount")
  assert_eq(d0.record_id, "acc_a")
  assert_false(d0.is_relation)
  assert_eq(d0.kind, @core.MutationEventKind::Create)
  assert_true(d0.old_record is None)
  let d0_rec = d0.record.unwrap()
  assert_eq(d0_rec.get("name"), Some(@driver.SqlValue::Text("final_a")))
  assert_eq(d0_rec.get("balance"), Some(@driver.SqlValue::Int(25L)))
  assert_true(d0_rec.get("api_key") != Some(@driver.SqlValue::Text("SEC_A_1")))
  assert_true(d0_rec.get("tax_id") != Some(@driver.SqlValue::Text("TAX_A_1")))

  // Delta 1: acc_c (Update + Update -> Update(first_old, final, union_keys))
  let d1 = captured_deltas[1]
  assert_eq(d1.record_name, "AuditAccount")
  assert_eq(d1.record_id, "acc_c")
  assert_false(d1.is_relation)
  assert_eq(d1.kind, @core.MutationEventKind::Update)
  let d1_old = d1.old_record.unwrap()
  let d1_rec = d1.record.unwrap()
  assert_eq(d1_old.get("name"), Some(@driver.SqlValue::Text("orig_c")))
  assert_eq(d1_old.get("balance"), Some(@driver.SqlValue::Int(100L)))
  assert_true(
    d1_old.get("api_key") != Some(@driver.SqlValue::Text("SEC_ORIG_C")),
  )
  assert_true(
    d1_old.get("tax_id") != Some(@driver.SqlValue::Text("TAX_ORIG_C")),
  )
  assert_eq(d1_rec.get("name"), Some(@driver.SqlValue::Text("mid_c")))
  assert_eq(d1_rec.get("balance"), Some(@driver.SqlValue::Int(350L)))
  assert_true(
    d1_rec.get("api_key") != Some(@driver.SqlValue::Text("SEC_NEW_C")),
  )
  assert_true(d1.changed_keys.contains("name"))
  assert_true(d1.changed_keys.contains("balance"))
  assert_true(d1.changed_keys.contains("api_key"))

  // Delta 2: acc_d (Update + Delete -> Delete(first_old, None))
  let d2 = captured_deltas[2]
  assert_eq(d2.record_name, "AuditAccount")
  assert_eq(d2.record_id, "acc_d")
  assert_false(d2.is_relation)
  assert_eq(d2.kind, @core.MutationEventKind::Delete)
  let d2_old = d2.old_record.unwrap()
  assert_eq(d2_old.get("name"), Some(@driver.SqlValue::Text("orig_d")))
  assert_eq(d2_old.get("balance"), Some(@driver.SqlValue::Int(50L)))
  assert_true(
    d2_old.get("api_key") != Some(@driver.SqlValue::Text("SEC_ORIG_D")),
  )
  assert_true(
    d2_old.get("tax_id") != Some(@driver.SqlValue::Text("TAX_ORIG_D")),
  )
  assert_true(d2.record is None)

  // Delta 3: AuditAccountTag relation (Create + Update -> Create(None, final), is_relation = true)
  let d3 = captured_deltas[3]
  assert_eq(d3.record_name, "AuditAccountTag")
  assert_true(d3.is_relation)
  assert_eq(d3.kind, @core.MutationEventKind::Create)
  assert_true(d3.old_record is None)
  assert_eq(
    d3.record.unwrap().get("note"),
    Some(@driver.SqlValue::Text("updated")),
  )

  // Verify audit table rows were committed atomically (primary + batch-1 = 2)
  assert_eq(ctrl.count("AuditBatchLog"), 2L)

  // Replayed idempotent dispatch MUST NOT re-trigger audit callback
  let replay_res = ctrl.dispatch("AuditedMultiFrame", ictx)
  assert_eq(replay_res.outcome, Some(@runtime.DispatchOutcome::Replayed))
  assert_eq(captured_calls.val, 1)
  assert_eq(ctrl.count("AuditBatchLog"), 2L)

  // Negative control: audit callback raising error rolls back BOTH business writes AND audit rows,
  // and sanitizes leaked secret text from error!
  fail_audit_callback.val = true
  ctrl.register_action("AuditedStepA", async fn(wctx, _ictx) {
    let _ = wctx.update_fact(
      "AuditAccount",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("acc_c")),
      Map([
        ("balance", @driver.SqlValue::Int(777L)),
        ("api_key", @driver.SqlValue::Text("SEC_NEW_C")),
      ]),
    )
  })
  let mut saw_audit_rollback_err = false
  let mut err_msg_clean = false
  try {
    let _ = ctrl.dispatch("AuditedStepA", @runtime.InteractionContext::new())
  } catch {
    @runtime.RuntimeError::ActionFailed(message~, ..) => {
      saw_audit_rollback_err = true
      err_msg_clean = !message.contains("SEC_NEW_C")
    }
    _ => fail("expected sanitized ActionFailed")
  }
  assert_true(saw_audit_rollback_err)
  assert_true(err_msg_clean)
  // Both business mutation (balance 777) and audit log inserts were rolled back!
  let acc_c_after_rb = ctrl
    .find_one(
      "AuditAccount",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("acc_c")),
    )
    .unwrap()
  assert_eq(acc_c_after_rb.get("balance"), Some(@driver.SqlValue::Int(350L)))
  assert_eq(ctrl.count("AuditBatchLog"), 2L)
}

///|
async fn run_tx_audit_business_tx_suite(
  driver : &@driver.DatabaseDriver,
) -> Unit raise Error {
  let schema = build_tx_audit_schema()
  let clock = @runtime.ManualClock::new(initial_ms=1720000010000L)
  let ctrl = @runtime.Controller::new(schema, driver, clock~)
  ctrl.setup()

  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "AuditAccount",
      Map([
        ("id", @driver.SqlValue::Text("bt_x")),
        ("name", @driver.SqlValue::Text("v1")),
        ("balance", @driver.SqlValue::Int(10L)),
        ("api_key", @driver.SqlValue::Text("BT_SECRET_1")),
      ]),
    )

  ctrl.register_action("AutoUpdate", async fn(wctx, _ictx) {
    let _ = wctx.update_fact(
      "AuditAccount",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("bt_x")),
      Map([("balance", @driver.SqlValue::Int(15L))]),
    )
  })
  ctrl.register_action("AuditedStepA", async fn(wctx, ictx) {
    let tag = ictx.payload
      .get("mode")
      .unwrap_or(@driver.SqlValue::Text("ok"))
      .as_text()
      .unwrap_or("ok")
    if tag == "sp_rollback" {
      let _ = wctx.update_fact(
        "AuditAccount",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("bt_x")),
        Map([("balance", @driver.SqlValue::Int(999L))]),
      )
      let _ = wctx.create_fact(
        "AuditAccount",
        Map([
          ("id", @driver.SqlValue::Text("bt_sp_ghost")),
          ("name", @driver.SqlValue::Text("ghost")),
          ("balance", @driver.SqlValue::Int(0L)),
        ]),
      )
    } else {
      let _ = wctx.update_fact(
        "AuditAccount",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("bt_x")),
        Map([
          ("name", @driver.SqlValue::Text("v3")),
          ("balance", @driver.SqlValue::Int(30L)),
        ]),
      )
      let _ = wctx.create_fact(
        "AuditAccount",
        Map([
          ("id", @driver.SqlValue::Text("bt_temp")),
          ("name", @driver.SqlValue::Text("temp")),
          ("balance", @driver.SqlValue::Int(5L)),
        ]),
      )
    }
  })
  ctrl.register_action("AuditedStepB", async fn(wctx, _ictx) {
    let _ = wctx.update_fact(
      "AuditAccount",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("bt_x")),
      Map([
        ("name", @driver.SqlValue::Text("v4")),
        ("balance", @driver.SqlValue::Int(40L)),
      ]),
    )
    let _ = wctx.delete_fact(
      "AuditAccount",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("bt_temp")),
    )
  })
  ctrl.register_action("AuditedFailAction", async fn(wctx, _ictx) {
    let _ = wctx.create_fact(
      "AuditAccount",
      Map([
        ("id", @driver.SqlValue::Text("bt_continue_ghost")),
        ("name", @driver.SqlValue::Text("cg")),
        ("balance", @driver.SqlValue::Int(1L)),
      ]),
    )
    wctx.reject(code="SOFT_FAIL", message="continue mode failure")
  })

  let bt_audit_calls : Ref[Int32] = Ref(0)
  let bt_deltas : Array[@runtime.AuditRecordDelta] = []
  let bt_inter_names : Array[String] = []
  let bt_name_seen : Ref[String?] = Ref(None)
  let bt_user_seen : Ref[String?] = Ref(None)
  let fail_bt_audit : Ref[Bool] = Ref(false)

  ctrl.register_transactional_audit_callback(
    async fn(actx) {
      bt_audit_calls.val = bt_audit_calls.val + 1
      bt_name_seen.val = actx.business_transaction_name
      bt_user_seen.val = actx.user_id
      bt_deltas.clear()
      for d in actx.deltas {
        bt_deltas.push(d)
      }
      bt_inter_names.clear()
      for n in actx.interaction_names {
        bt_inter_names.push(n)
      }
      let _ = actx.create_fact(
        "AuditBatchLog",
        Map([
          ("interaction_name", @driver.SqlValue::Text(actx.interaction_name)),
          ("event_id", @driver.SqlValue::Text(actx.event_id)),
          ("user_id", @driver.SqlValue::Text(actx.user_id.unwrap_or(""))),
          (
            "delta_count",
            @driver.SqlValue::Int(actx.deltas.length().to_int64()),
          ),
          ("summary", @driver.SqlValue::Text("bt-audit")),
        ]),
      )
      if fail_bt_audit.val {
        raise @runtime.RuntimeError::ActionFailed(
          interaction=actx.interaction_name,
          message="bt audit failure",
        )
      }
    },
    name="bt_batch_audit",
  )

  // Case A: BT containing ONLY Auto interaction -> audit callback NOT invoked
  let _ = ctrl.run_in_business_transaction(
    @runtime.BusinessTransactionOptions::new(name="bt_auto_only"),
    async fn(bt) {
      let _ = bt.dispatch("AutoUpdate", @runtime.InteractionContext::new())
      ()
    },
  )
  assert_eq(bt_audit_calls.val, 0)

  // Case B: BT where ONLY TransactionalAudit dispatch is inside a rolled-back SAVEPOINT -> NOT invoked
  let _ = ctrl.run_in_business_transaction(
    @runtime.BusinessTransactionOptions::new(name="bt_sp_only"),
    async fn(bt) {
      let mut sp_failed = false
      try {
        let _ : Unit = bt.with_savepoint(async fn(sp) {
          let _ = sp.dispatch(
            "AuditedStepA",
            @runtime.InteractionContext::new(
              payload=Map([("mode", @driver.SqlValue::Text("sp_rollback"))]),
            ),
          )
          raise @runtime.RuntimeError::ActionFailed(
            interaction="sp",
            message="abort savepoint",
          )
        })
      } catch {
        _ => sp_failed = true
      }
      assert_true(sp_failed)
      ()
    },
  )
  assert_eq(bt_audit_calls.val, 0)

  // Case C: Multi-step BT with direct write + AuditedStepA + rolled-back SAVEPOINT + Continue soft-failure + AuditedStepB
  let _ = ctrl.run_in_business_transaction(
    @runtime.BusinessTransactionOptions::new(
      name="bt_full_batch",
      on_dispatch_error=@runtime.BusinessTransactionOnDispatchError::Continue,
    ),
    async fn(bt) {
      // Direct write updates bt_x balance 15 -> 20
      let _ = bt.update_fact(
        "AuditAccount",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("bt_x")),
        Map([("balance", @driver.SqlValue::Int(20L))]),
      )
      // AuditedStepA updates bt_x -> (v3, 30) and creates bt_temp
      let r1 = bt.dispatch(
        "AuditedStepA",
        @runtime.InteractionContext::new(user_id=Some("bt_actor")),
      )
      assert_true(r1.error is None)

      // Rolled-back savepoint updates bt_x -> 999 and creates bt_sp_ghost (must NOT appear!)
      let mut caught_sp = false
      try {
        let _ : Unit = bt.with_savepoint(async fn(sp) {
          let _ = sp.dispatch(
            "AuditedStepA",
            @runtime.InteractionContext::new(
              payload=Map([("mode", @driver.SqlValue::Text("sp_rollback"))]),
            ),
          )
          raise @runtime.RuntimeError::ActionFailed(
            interaction="sp",
            message="rollback sp",
          )
        })
      } catch {
        _ => caught_sp = true
      }
      assert_true(caught_sp)

      // Continue-mode failed AuditedFailAction (must NOT appear!)
      let r_fail = bt.dispatch(
        "AuditedFailAction",
        @runtime.InteractionContext::new(),
      )
      assert_true(r_fail.error is Some(_))

      // AuditedStepB updates bt_x -> (v4, 40) and deletes bt_temp (net eliminates bt_temp!)
      let r2 = bt.dispatch(
        "AuditedStepB",
        @runtime.InteractionContext::new(user_id=Some("bt_actor")),
      )
      assert_true(r2.error is None)
      ()
    },
  )

  // Callback invoked ONCE right before outer COMMIT!
  assert_eq(bt_audit_calls.val, 1)
  assert_eq(bt_name_seen.val, Some("bt_full_batch"))
  assert_eq(bt_user_seen.val, Some("bt_actor"))
  assert_eq(bt_inter_names, ["AuditedStepA", "AuditedStepB"])
  // Only bt_x survives in deltas! bt_temp eliminated, bt_sp_ghost & bt_continue_ghost excluded!
  assert_eq(bt_deltas.length(), 1)
  let dx = bt_deltas[0]
  assert_eq(dx.record_name, "AuditAccount")
  assert_eq(dx.record_id, "bt_x")
  assert_eq(dx.kind, @core.MutationEventKind::Update)
  // First-frame old_record captured BEFORE direct write (v1, 15L) with secret redacted!
  let dx_old = dx.old_record.unwrap()
  let dx_new = dx.record.unwrap()
  assert_eq(dx_old.get("name"), Some(@driver.SqlValue::Text("v1")))
  assert_eq(dx_old.get("balance"), Some(@driver.SqlValue::Int(15L)))
  assert_true(
    dx_old.get("api_key") != Some(@driver.SqlValue::Text("BT_SECRET_1")),
  )
  assert_eq(dx_new.get("name"), Some(@driver.SqlValue::Text("v4")))
  assert_eq(dx_new.get("balance"), Some(@driver.SqlValue::Int(40L)))
  assert_eq(ctrl.count("AuditBatchLog"), 1L)

  // Case D: Audit callback error rolls back the ENTIRE outer business transaction!
  fail_bt_audit.val = true
  let mut saw_bt_rb = false
  try {
    let _ = ctrl.run_in_business_transaction(
      @runtime.BusinessTransactionOptions::new(name="bt_audit_fail"),
      async fn(bt) {
        let _ = bt.dispatch(
          "AuditedStepA",
          @runtime.InteractionContext::new(user_id=Some("bt_actor")),
        )
        ()
      },
    )
  } catch {
    @runtime.RuntimeError::ActionFailed(..) => saw_bt_rb = true
    _ => fail("expected ActionFailed rollback")
  }
  assert_true(saw_bt_rb)
  // bt_x remains (v4, 40L), bt_temp was NOT created, AuditBatchLog count remains 1L
  let x_after = ctrl
    .find_one(
      "AuditAccount",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("bt_x")),
    )
    .unwrap()
  assert_eq(x_after.get("balance"), Some(@driver.SqlValue::Int(40L)))
  assert_true(
    ctrl.find_one(
      "AuditAccount",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("bt_temp")),
    )
    is None,
  )
  assert_eq(ctrl.count("AuditBatchLog"), 1L)
}

///|
async test "TransactionalAudit batch callback single dispatch and redaction (SQLite)" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  run_tx_audit_single_dispatch_suite(db)
  db.close()
}

///|
async test "TransactionalAudit batch callback business transaction and SAVEPOINT isolation (SQLite)" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  run_tx_audit_business_tx_suite(db)
  db.close()
}

///|
async test "TransactionalAudit batch callback single dispatch and business transaction (PostgreSQL)" {
  let _ : Unit = @driver.with_isolated_pg_db("v21_tx_audit_pg", async fn(pg) {
    run_tx_audit_single_dispatch_suite(pg)
  })
  let _ : Unit = @driver.with_isolated_pg_db("v21_tx_audit_bt_pg", async fn(
    pg,
  ) {
    run_tx_audit_business_tx_suite(pg)
  })
}
