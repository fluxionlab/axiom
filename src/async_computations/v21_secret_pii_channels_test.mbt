///|
async fn run_secret_pii_outbox_and_trigger_channels_test(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let api_secret = "sk-live-secret-98765"
  let tax_secret = "TAX-ID-777-888-999"
  let extra_overlap_a = "ovlp_head_"
  let extra_overlap_b = "_tail_ovlp"
  let vault_owner = @core.Entity::new("VaultOwner", properties=[
    @core.Property::string("name"),
  ])
  let vault = @core.Entity::new("SecretVault", properties=[
    @core.Property::string("owner_id"),
    @core.Property::string("status"),
    @core.Property::int("due_at"),
    @core.Property::string("memo"),
    @core.Property::string(
      "api_key",
      sensitivity=@core.FieldSensitivity::Secret,
    ),
    @core.Property::string(
      "tax_id",
      sensitivity=@core.FieldSensitivity::SecretPii(
        subject_kind="VaultOwner",
        subject_key_path="owner_id",
      ),
    ),
  ])
  let create_vault = @core.Interaction::public(
    name="create_vault",
    action=@core.Action::new("create_vault"),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "id",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
        ),
        @core.PayloadItem::new(
          "owner_id",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
        ),
        @core.PayloadItem::new(
          "status",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
        ),
        @core.PayloadItem::new(
          "due_at",
          @core.PayloadItemType::Scalar(@core.ScalarType::Int),
        ),
        @core.PayloadItem::new(
          "memo",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
        ),
        @core.PayloadItem::new(
          "api_key",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
          sensitivity=@core.FieldSensitivity::Secret,
        ),
        @core.PayloadItem::new(
          "tax_id",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
          sensitivity=@core.FieldSensitivity::SecretPii(
            subject_kind="VaultOwner",
            subject_key_path="owner_id",
          ),
        ),
      ]),
    ),
  )
  // Trigger target interaction that echoes DB secrets WITHOUT reading via w.find_one
  // so we specifically verify ScheduledTriggerEngine::record_trigger_failure scrubs DB secrets itself.
  let on_due_echo_secret = @core.Interaction::public(
    name="on_due_echo_secret",
    action=@core.Action::new("on_due_echo_secret"),
  )
  let ob = @core.OutboxSpec::new(
    name="vault_outbox",
    topic="vault.created",
    source_record="SecretVault",
    mutation_types=[@core.MutationEventKind::Create],
    max_retries=1,
    retry_backoff_ms=1000L,
  )
  let st = @core.ScheduledTriggerSpec::new(
    name="vault_due",
    host_entity="SecretVault",
    due_at_property="due_at",
    target_interaction=Some("on_due_echo_secret"),
  )
  let schema = @core.Schema::compile(
    [
      @core.SchemaModule::new(
        "m_secret_pii_channels",
        entities=[vault_owner, vault],
        interactions=[create_vault, on_due_echo_secret],
        outboxes=[ob],
        scheduled_triggers=[st],
      ),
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
  let outbox = @async_computations.OutboxEngine::new(schema, clock~)
  outbox.attach(ctrl)
  let triggers = @async_computations.ScheduledTriggerEngine::new(
    schema,
    clock~,
    max_retries=1,
    retry_backoff_ms=1000L,
  )
  triggers.attach(ctrl)
  ctrl.register_action("create_vault", async fn(w, ctx) {
    let _ = w.create_fact("SecretVault", ctx.payload.to_map())
  })
  ctrl.register_action("on_due_echo_secret", (_w, _ctx) => {
    raise @runtime.RuntimeError::ActionFailed(
      interaction="on_due_echo_secret",
      message="remote gateway rejected api_key=" +
        api_secret +
        " tax_id=" +
        tax_secret,
    )
  })
  ctrl.setup()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "VaultOwner",
      Map([
        ("id", @driver.SqlValue::Text("owner_1")),
        ("name", @driver.SqlValue::Text("Alice")),
      ]),
    )
  let _ = ctrl.dispatch(
    "create_vault",
    @runtime.InteractionContext::new(
      payload=Map([
        ("id", @driver.SqlValue::Text("v1")),
        ("owner_id", @driver.SqlValue::Text("owner_1")),
        ("status", @driver.SqlValue::Text("active")),
        ("due_at", @driver.SqlValue::Int(2000L)),
        (
          "memo",
          @driver.SqlValue::Text(
            "echoed tax=" + tax_secret + " key=" + api_secret,
          ),
        ),
        ("api_key", @driver.SqlValue::Text(api_secret)),
        ("tax_id", @driver.SqlValue::Text(tax_secret)),
      ]),
    ),
  )

  // 1. Outbox payload strips Secret & SecretPii keys, scrubs echoed substrings in memo,
  //    AND records OutboxSubjectRef for SecretPii!
  let initial_entries = outbox.list_entries(driver)
  assert_eq(initial_entries.length(), 1)
  let payload_str = initial_entries[0].payload.stringify()
  assert_false(payload_str.contains(api_secret))
  assert_false(payload_str.contains(tax_secret))
  assert_false(payload_str.contains("api_key"))
  assert_false(payload_str.contains("tax_id"))
  assert_true(payload_str.contains("[REDACTED]"))
  assert_true(
    initial_entries[0].subject_refs.contains({
      subject_kind: "VaultOwner",
      subject_id: "owner_1",
      record_name: "SecretVault",
    }),
  )

  // 2. OutboxEngine::fail_outbox (retry attempt 1): auto-fetches DB Secret & SecretPii
  //    and scrubs both error_message and error_code even with empty caller secret_values
  let leased1 = outbox.claim_outbox_batch(driver, "w1", limit=10)
  assert_eq(leased1.length(), 1)
  let outcome1 = outbox.fail_outbox(
    driver,
    leased1[0].id,
    "w1",
    "upstream 401 rejected api_key=" +
    api_secret +
    " tax_id=" +
    tax_secret +
    " extra=ovlp_head__tail_ovlp",
    error_code=Some("ERR_" + tax_secret),
    secret_values=[extra_overlap_a, extra_overlap_b],
  )
  assert_true(
    outcome1 is @async_computations.OutboxFailOutcome::ScheduledRetry(..),
  )
  let entries_after_1 = outbox.list_entries(driver)
  let ob_err1 = entries_after_1[0].last_error.unwrap_or("")
  assert_false(ob_err1.contains(api_secret))
  assert_false(ob_err1.contains(tax_secret))
  assert_false(ob_err1.contains("ovlp_head"))
  assert_false(ob_err1.contains("tail_ovlp"))
  assert_true(ob_err1.contains("[REDACTED]"))

  // 3. OutboxEngine::fail_outbox (dead-letter attempt 2): scrubs both persisted last_error
  //    and returned MovedToDeadLetter.last_error
  clock.set(5000L)
  let leased2 = outbox.claim_outbox_batch(driver, "w2", limit=10)
  assert_eq(leased2.length(), 1)
  let outcome2 = outbox.fail_outbox(
    driver,
    leased2[0].id,
    "w2",
    "dead-letter echo tax_id=" + tax_secret,
  )
  match outcome2 {
    @async_computations.OutboxFailOutcome::MovedToDeadLetter(last_error~, ..) => {
      assert_false(last_error.contains(tax_secret))
      assert_true(last_error.contains("[REDACTED]"))
    }
    other =>
      fail(
        "expected MovedToDeadLetter, got " + Debug::to_repr(other).to_string(),
      )
  }
  let entries_after_2 = outbox.list_entries(driver)
  let ob_err2 = entries_after_2[0].last_error.unwrap_or("")
  assert_false(ob_err2.contains(tax_secret))
  assert_true(ob_err2.contains("[REDACTED]"))

  // 4. ScheduledTriggerEngine::drain_due_triggers scrubs DB Secret & SecretPii from
  //    _ScheduledTrigger_.last_error and DrainTriggerOutcome::FailedRetry.error
  let outcomes = triggers.drain_due_triggers(ctrl, lease_owner="t1")
  assert_eq(outcomes.length(), 1)
  match outcomes[0] {
    @async_computations.DrainTriggerOutcome::FailedRetry(error~, ..) => {
      assert_false(error.contains(api_secret))
      assert_false(error.contains(tax_secret))
      assert_true(error.contains("[REDACTED]"))
    }
    other =>
      fail("expected FailedRetry, got " + Debug::to_repr(other).to_string())
  }
  let trig_rows = triggers.list_triggers(driver)
  let st_err = trig_rows[0].last_error.unwrap_or("")
  assert_false(st_err.contains(api_secret))
  assert_false(st_err.contains(tax_secret))
  assert_true(st_err.contains("[REDACTED]"))

  // 5. Controller::erase_subject("VaultOwner", "owner_1", Erase) erases SecretVault AND its _Outbox_ row!
  let erase_report = ctrl.erase_subject(
    "VaultOwner",
    "owner_1",
    @runtime.PiiErasureMode::Erase,
  )
  assert_eq(erase_report.fact_rows_erased, 1)
  assert_eq(erase_report.hook_rows_erased, 1)
  assert_eq(outbox.list_entries(driver).length(), 0)
}

///|
async test "async_computations: Secret & SecretPii scrubbed across Outbox payload/last_error, ScheduledTrigger last_error, and erase_subject on SQLite & PostgreSQL" {
  let sqlite = @driver.SqliteDriver::open_memory()
  run_secret_pii_outbox_and_trigger_channels_test(sqlite)
  @driver.DatabaseDriver::close(sqlite)

  @driver.with_isolated_pg_db("v21_spii_async_channels", async fn(pg) {
    run_secret_pii_outbox_and_trigger_channels_test(pg)
  })
}
