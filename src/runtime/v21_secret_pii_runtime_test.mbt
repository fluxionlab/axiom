///|
async fn run_secret_pii_runtime_channels_and_erasure(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let ssn_alice = "SSN-ALICE-555-1234"
  let tok_alice = "oauth_live_alice_999"
  let customer = @core.Entity::new("Customer", properties=[
    @core.Property::string("display_name"),
    @core.Property::string(
      "national_id",
      sensitivity=@core.FieldSensitivity::SecretPii(
        subject_kind="Customer",
        subject_key_path="id",
      ),
    ),
    @core.Property::string(
      "oauth_token",
      sensitivity=@core.FieldSensitivity::SecretPii(
        subject_kind="Customer",
        subject_key_path="id",
      ),
    ),
  ])
  let create_customer = @core.Interaction::public(
    name="create_customer",
    action=@core.Action::new("create_customer"),
    persistence=@core.EventPersistence::TransactionalAudit(
      capture_result_ids=true,
      retention_ttl_ms=None,
    ),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "id",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
        ),
        @core.PayloadItem::new(
          "display_name",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
        ),
        @core.PayloadItem::new(
          "national_id",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
          sensitivity=@core.FieldSensitivity::SecretPii(
            subject_kind="Customer",
            subject_key_path="id",
          ),
        ),
        @core.PayloadItem::new(
          "oauth_token",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
          sensitivity=@core.FieldSensitivity::SecretPii(
            subject_kind="Customer",
            subject_key_path="id",
          ),
        ),
      ]),
    ),
  )
  let list_customers = @core.Interaction::public(
    name="list_customers",
    action=@core.Action::new("list_customers", kind=@core.ActionKind::Get),
    data=Some(@core.Data::new("Customer")),
  )
  let verify_token_fail = @core.Interaction::public(
    name="verify_token_fail",
    action=@core.Action::new("verify_token_fail"),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "customer_id",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
        ),
      ]),
    ),
  )
  let guarded_check = @core.Interaction::new(
    name="guarded_check",
    action=@core.Action::new("guarded_check"),
    visibility=@core.InteractionVisibility::Protected,
    conditions=Some(
      @core.Conditions::single(
        @core.Condition::new(
          "check_secret_token",
          handler_name=Some("check_secret_token"),
        ),
      ),
    ),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "customer_id",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
        ),
      ]),
    ),
  )
  let schema = @core.Schema::compile(
    [
      @core.SchemaModule::new("m_runtime_spii", entities=[customer], interactions=[
        create_customer, list_customers, verify_token_fail, guarded_check,
      ]),
    ],
    options=@core.CompileOptions::strict(),
  )
  let clock = @runtime.ManualClock::new(initial_ms=1000L)
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    @kernel.Cap::mint(),
    clock~,
  )
  let seen_post_commit : Array[String] = []
  ctrl.register_post_commit("create_customer", pctx => {
    for ev in pctx.mutations {
      match ev.record {
        Some(r) => {
          assert_eq(r.get("national_id"), None)
          assert_eq(r.get("oauth_token"), None)
          seen_post_commit.push(ev.record_id)
        }
        None => ()
      }
    }
    assert_eq(pctx.interaction_ctx.payload.get("national_id"), None)
    assert_eq(pctx.interaction_ctx.payload.get("oauth_token"), None)
    None
  })
  ctrl.register_action("create_customer", async fn(w, ctx) {
    let _ = w.create_fact("Customer", ctx.payload.to_map())
  })
  ctrl.register_action("verify_token_fail", async fn(w, ctx) {
    let cid = match ctx.payload.get("customer_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let rec = w
      .find_one(
        "Customer",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(cid)),
      )
      .unwrap()
    let raw_ssn = match rec.get("national_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let raw_tok = match rec.get("oauth_token") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    raise @runtime.RuntimeError::ActionFailed(
      interaction="verify_token_fail",
      message="mismatch for national_id=" + raw_ssn + " token=" + raw_tok,
    )
  })
  ctrl.register_condition("check_secret_token", async fn(cctx) {
    let cid = match cctx.interaction_ctx.payload.get("customer_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let rec = cctx
      .find_one(
        "Customer",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(cid)),
      )
      .unwrap()
    let raw_tok = match rec.get("oauth_token") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    raise @runtime.RuntimeError::admission_denied(
      interaction="guarded_check",
      condition="check_secret_token",
      reason="denied oauth_token=" + raw_tok,
    )
  })
  ctrl.setup()

  // 1. Dispatch create: mutations, post-commit, and persisted _InteractionEvent_ strip SecretPii
  let create_res = ctrl.dispatch(
    "create_customer",
    @runtime.InteractionContext::new(
      user_id=Some("c_alice"),
      payload=Map([
        ("id", @driver.SqlValue::Text("c_alice")),
        ("display_name", @driver.SqlValue::Text("Alice")),
        ("national_id", @driver.SqlValue::Text(ssn_alice)),
        ("oauth_token", @driver.SqlValue::Text(tok_alice)),
      ]),
    ),
  )
  assert_true(seen_post_commit.contains("c_alice"))
  for ev in create_res.mutations {
    if ev.record_name == "Customer" {
      let r = ev.record.unwrap()
      assert_eq(r.get("display_name"), Some(@driver.SqlValue::Text("Alice")))
      assert_eq(r.get("national_id"), None)
      assert_eq(r.get("oauth_token"), None)
    }
  }
  let ie_rows = ctrl
    .storage(@kernel.Cap::mint())
    .find(driver, @core.interaction_event_entity_name)
  assert_eq(ie_rows.length(), 1)
  let ie_payload = match ie_rows[0].get("payload_json") {
    Some(@driver.SqlValue::Text(s)) => s
    _ => ""
  }
  assert_false(ie_payload.contains(ssn_alice))
  assert_false(ie_payload.contains(tok_alice))

  // 2. Read-only Get response strips SecretPii columns
  let get_res = ctrl.dispatch(
    "list_customers",
    @runtime.InteractionContext::new(),
  )
  assert_eq(get_res.data.length(), 1)
  assert_eq(
    get_res.data[0].get("display_name"),
    Some(@driver.SqlValue::Text("Alice")),
  )
  assert_eq(get_res.data[0].get("national_id"), None)
  assert_eq(get_res.data[0].get("oauth_token"), None)

  // 3. ActionFailed concatenating SecretPii values read from DB (not in payload) is scrubbed
  let mut action_err_msg : String? = None
  try {
    let _ = ctrl.dispatch(
      "verify_token_fail",
      @runtime.InteractionContext::new(
        payload=Map([("customer_id", @driver.SqlValue::Text("c_alice"))]),
      ),
    )
  } catch {
    @runtime.RuntimeError::ActionFailed(message~, ..) =>
      action_err_msg = Some(message)
    err => fail("unexpected error: " + Debug::to_repr(err).to_string())
  }
  let msg = action_err_msg.unwrap()
  assert_false(msg.contains(ssn_alice))
  assert_false(msg.contains(tok_alice))
  assert_true(msg.contains("[REDACTED]"))

  // 4. AdmissionDenied concatenating SecretPii read from DB in ConditionCheckContext is scrubbed
  let mut cond_err_msg : String? = None
  try {
    let _ = ctrl.dispatch(
      "guarded_check",
      @runtime.InteractionContext::new(
        payload=Map([("customer_id", @driver.SqlValue::Text("c_alice"))]),
      ),
    )
  } catch {
    @runtime.RuntimeError::AdmissionDenied(reason~, ..) =>
      cond_err_msg = Some(reason)
    err => fail("unexpected error: " + Debug::to_repr(err).to_string())
  }
  let cmsg = cond_err_msg.unwrap()
  assert_false(cmsg.contains(tok_alice))
  assert_true(cmsg.contains("[REDACTED]"))

  // 5. BusinessTransactionScope reading SecretPii via find_one & failing scrubs RuntimeError
  let mut bt_err_msg : String? = None
  try {
    let _ : @runtime.BusinessTransactionResult[Unit] = ctrl.run_in_business_transaction(
      @runtime.BusinessTransactionOptions::new(name="bt_read_spii_fail"),
      async fn(bt) -> Unit {
        let rec = bt
          .find_one(
            "Customer",
            @storage.MatchExp::Eq("id", @driver.SqlValue::Text("c_alice")),
          )
          .unwrap()
        let raw_ssn = match rec.get("national_id") {
          Some(@driver.SqlValue::Text(s)) => s
          _ => ""
        }
        raise @runtime.RuntimeError::ActionFailed(
          interaction="bt_read_spii_fail",
          message="bt leaked national_id=" + raw_ssn,
        )
      },
    )
  } catch {
    @runtime.RuntimeError::ActionFailed(message~, ..) =>
      bt_err_msg = Some(message)
    err => fail("unexpected error: " + Debug::to_repr(err).to_string())
  }
  let bmsg = bt_err_msg.unwrap()
  assert_false(bmsg.contains(ssn_alice))
  assert_true(bmsg.contains("[REDACTED]"))

  // 6. erase_subject Pseudonymize overwrites SecretPii columns in DB AND cleans _InteractionEvent_
  let pseudo_report = ctrl.erase_subject(
    "Customer",
    "c_alice",
    @runtime.PiiErasureMode::Pseudonymize("anon-token"),
  )
  assert_eq(pseudo_report.fact_rows_pseudonymized, 1)
  let raw_after_pseudo = ctrl
    .storage(@kernel.Cap::mint())
    .find_one(
      driver,
      "Customer",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("c_alice")),
    )
    .unwrap()
  assert_eq(
    raw_after_pseudo.get("display_name"),
    Some(@driver.SqlValue::Text("Alice")),
  )
  assert_eq(
    raw_after_pseudo.get("national_id"),
    Some(@driver.SqlValue::Text("anon-token")),
  )
  assert_eq(
    raw_after_pseudo.get("oauth_token"),
    Some(@driver.SqlValue::Text("anon-token")),
  )

  // 7. erase_subject Erase deletes the SecretPii subject row
  let erase_report = ctrl.erase_subject(
    "Customer",
    "c_alice",
    @runtime.PiiErasureMode::Erase,
  )
  assert_eq(erase_report.fact_rows_erased, 1)
  assert_eq(
    ctrl
    .storage(@kernel.Cap::mint())
    .find_one(
      driver,
      "Customer",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("c_alice")),
    ),
    None,
  )
}

///|
async test "runtime: SecretPii full-channel redaction, RuntimeError scrubbing, and erase_subject on SQLite & PostgreSQL" {
  let sqlite = @driver.SqliteDriver::open_memory()
  run_secret_pii_runtime_channels_and_erasure(sqlite)
  @driver.DatabaseDriver::close(sqlite)

  @driver.with_isolated_pg_db("v21_spii_runtime", async fn(pg) {
    run_secret_pii_runtime_channels_and_erasure(pg)
  })
}
