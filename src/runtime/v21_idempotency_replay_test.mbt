///|
priv struct ReplayHookSpy {
  mut before_commit_calls : Int32
  mut after_commit_calls : Int32
}

///|
fn ReplayHookSpy::new() -> ReplayHookSpy {
  { before_commit_calls: 0, after_commit_calls: 0, }
}

///|
impl @runtime.RuntimeHook for ReplayHookSpy with fn on_setup(
  _self,
  _storage,
  _driver,
) {
  ()
}

///|
impl @runtime.RuntimeHook for ReplayHookSpy with fn before_commit(
  self,
  _tx,
  _events,
) {
  self.before_commit_calls = self.before_commit_calls + 1
}

///|
impl @runtime.RuntimeHook for ReplayHookSpy with fn after_commit(
  self,
  _op_id,
  _events,
) {
  self.after_commit_calls = self.after_commit_calls + 1
}

///|
impl @runtime.RuntimeHook for ReplayHookSpy with fn on_async_scheduled(
  _self,
  _ctx,
  _cid,
  _target,
  _tid,
  _payload,
) {
  ()
}

///|
impl @runtime.RuntimeHook for ReplayHookSpy with fn requires_full_old_record(
  _self,
  _record_name,
) {
  true
}

///|
fn assert_no_secret_in_json(
  val : Json,
  forbidden_keys : Array[String],
  forbidden_tokens : Array[String],
  path : String,
) -> Unit raise {
  match val {
    Object(map) =>
      map.each(fn(k, v) raise {
        if forbidden_keys.contains(k) {
          fail("forbidden secret key '" + k + "' found at " + path)
        }
        assert_no_secret_in_json(
          v,
          forbidden_keys,
          forbidden_tokens,
          path + "." + k,
        )
      })
    Array(items) =>
      for i = 0; i < items.length(); i = i + 1 {
        assert_no_secret_in_json(
          items[i],
          forbidden_keys,
          forbidden_tokens,
          path + "[" + i.to_string() + "]",
        )
      }
    String(s) =>
      for tok in forbidden_tokens {
        if s.contains(tok) {
          fail("forbidden secret token '" + tok + "' found at " + path)
        }
      }
    _ => ()
  }
}

///|
fn build_idempotency_replay_schema() -> @core.Schema raise {
  let ledger = @core.Entity::new("IdemLedgerEntry", properties=[
    @core.Property::string("code", nullable=false),
    @core.Property::decimal("amount", precision=18, scale=4),
    @core.Property::int("external_seq"),
    @core.Property::boolean("settled"),
    @core.Property::float("score"),
    @core.Property::bytes("digest"),
    @core.Property::string("optional_note"),
    @core.Property::json("meta_json"),
    @core.Property::string(
      "email",
      sensitivity=@core.FieldSensitivity::Pii(
        subject_kind="IdemLedgerEntry",
        subject_key_path="id",
      ),
    ),
    @core.Property::string(
      "api_secret",
      sensitivity=@core.FieldSensitivity::Secret,
    ),
    @core.Property::string(
      "national_id",
      sensitivity=@core.FieldSensitivity::SecretPii(
        subject_kind="IdemLedgerEntry",
        subject_key_path="id",
      ),
    ),
  ])

  let webhook_event = @core.Entity::new("IdemWebhookEvent", properties=[
    @core.Property::string("external_id", nullable=false),
    @core.Property::decimal("amount", precision=18, scale=4),
    @core.Property::int("sequence_id"),
    @core.Property::boolean("verified"),
    @core.Property::bytes("signature"),
    @core.Property::string(
      "email",
      sensitivity=@core.FieldSensitivity::Pii(
        subject_kind="IdemWebhookEvent",
        subject_key_path="id",
      ),
    ),
    @core.Property::string(
      "webhook_secret",
      sensitivity=@core.FieldSensitivity::Secret,
    ),
    @core.Property::string(
      "tax_id",
      sensitivity=@core.FieldSensitivity::SecretPii(
        subject_kind="IdemWebhookEvent",
        subject_key_path="id",
      ),
    ),
    @core.Property::int("created_at"),
  ])

  let create_entry = @core.Interaction::public(
    name="create_idem_ledger_entry",
    action=@core.Action::new(
      "create_idem_ledger_entry",
      kind=@core.ActionKind::Create,
    ),
    idempotency=Some(
      @core.IdempotencySpec::new(
        "payload.idem_key",
        scope=@core.IdempotencyScope::InteractionScope,
      ),
    ),
  )

  let update_entry = @core.Interaction::public(
    name="update_idem_ledger_entry",
    action=@core.Action::new(
      "update_idem_ledger_entry",
      kind=@core.ActionKind::Update,
    ),
    idempotency=Some(
      @core.IdempotencySpec::new(
        "payload.idem_key",
        scope=@core.IdempotencyScope::InteractionScope,
      ),
    ),
  )

  let delete_entry = @core.Interaction::public(
    name="delete_idem_ledger_entry",
    action=@core.Action::new(
      "delete_idem_ledger_entry",
      kind=@core.ActionKind::Delete,
    ),
    idempotency=Some(
      @core.IdempotencySpec::new(
        "payload.idem_key",
        scope=@core.IdempotencyScope::InteractionScope,
      ),
    ),
  )

  let webhook_es = @core.EventSource::new(
    "idem_webhook_source",
    "IdemWebhookEvent",
    idempotency=Some(
      @core.IdempotencySpec::new(
        "payload.external_id",
        scope=@core.IdempotencyScope::EventSourceScope,
      ),
    ),
  )

  let se_ledger = @core.RecordMutationSideEffect::new(
    name="se_idem_ledger",
    record_name="IdemLedgerEntry",
    handler_name="se_idem_ledger_handler",
    mutation_types=[@core.MutationEventKind::Any],
  )
  let se_webhook = @core.RecordMutationSideEffect::new(
    name="se_idem_webhook",
    record_name="IdemWebhookEvent",
    handler_name="se_idem_webhook_handler",
    mutation_types=[@core.MutationEventKind::Create],
  )

  @core.Schema::compile([
    @core.SchemaModule::new(
      "idem_replay_mod",
      entities=[ledger, webhook_event],
      interactions=[create_entry, update_entry, delete_entry],
      event_sources=[webhook_es],
      side_effects=[se_ledger, se_webhook],
    ),
  ])
}

///|
async fn run_dispatch_idempotency_replay_suite(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let schema = build_idempotency_replay_schema()
  let hook = ReplayHookSpy::new()
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    @kernel.Cap::mint(),
    clock=@runtime.ManualClock::new(initial_ms=50_000L),
  )
  ctrl.register_hook(hook)

  let create_runs = Ref(0)
  let update_runs = Ref(0)
  let delete_runs = Ref(0)
  let after_create_runs = Ref(0)
  let post_commit_runs = Ref(0)
  let se_runs = Ref(0)

  ctrl.register_action("create_idem_ledger_entry", async fn(wctx, ctx) {
    create_runs.val = create_runs.val + 1
    let fields : Map[String, @driver.SqlValue] = Map([])
    ctx.payload.each(fn(k, v) { if k != "idem_key" { fields.set(k, v) } })
    let _ = wctx.create_fact("IdemLedgerEntry", fields)
  })
  ctrl.register_after_dispatch("create_idem_ledger_entry", fn(actx) {
    after_create_runs.val = after_create_runs.val + 1
    let mut created_id = ""
    for ev in actx.mutations {
      if ev.record_name == "IdemLedgerEntry" {
        created_id = ev.record_id
      }
    }
    Map([
      ("created_id", Json::string(created_id)),
      ("api_secret", Json::string("sk-after-dispatch-should-redact")),
      ("ok", Json::boolean(true)),
    ])
  })
  ctrl.register_post_commit("create_idem_ledger_entry", fn(_pctx) {
    post_commit_runs.val = post_commit_runs.val + 1
    None
  })
  ctrl.register_side_effect_handler("se_idem_ledger_handler", fn(_sctx, _ev) {
    se_runs.val = se_runs.val + 1
    None
  })

  ctrl.register_action("update_idem_ledger_entry", async fn(wctx, ctx) {
    update_runs.val = update_runs.val + 1
    let id = ctx.payload.get("target_id").unwrap().as_text().unwrap()
    let patch : Map[String, @driver.SqlValue] = Map([])
    ctx.payload.each(fn(k, v) {
      if k != "idem_key" && k != "target_id" {
        patch.set(k, v)
      }
    })
    let _ = wctx.update_fact(
      "IdemLedgerEntry",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(id)),
      patch,
    )
  })
  ctrl.register_after_dispatch("update_idem_ledger_entry", fn(_actx) {
    Map([("rotated", Json::boolean(true))])
  })

  ctrl.register_action("delete_idem_ledger_entry", async fn(wctx, ctx) {
    delete_runs.val = delete_runs.val + 1
    let id = ctx.payload.get("target_id").unwrap().as_text().unwrap()
    let _ = wctx.delete_fact(
      "IdemLedgerEntry",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(id)),
    )
  })

  ctrl.register_side_effect_handler("se_idem_webhook_handler", fn(_sctx, _ev) {
    None
  })

  ctrl.setup()

  let big_int : Int64 = 9007199254740995L
  let neg_big_int : Int64 = -9223372036854775807L - 1L
  let dec_amount = @core.DecimalValue::from_string("1234567890.1250")
  let dec_updated = @core.DecimalValue::from_string("-42.0500")
  let raw_bytes = Bytes::from_array([
    b'\x00', b'\xde', b'\xad', b'\xbe', b'\xef', b'\xff',
  ])
  let sec_v1 = "sk-live-secret-v1-alpha"
  let nid_v1 = "NID-SECRETPII-v1-alpha"
  let sec_v2 = "sk-live-secret-v2-beta"
  let nid_v2 = "NID-SECRETPII-v2-beta"
  let nested_sec = "sk-nested-json-secret-gamma"

  // 1. Create dispatch + idempotent replay
  let create_ctx = @runtime.InteractionContext::new(
    user_id=Some("actor-idem-1"),
    payload=Map([
      ("idem_key", @driver.SqlValue::Text("idem-create-1")),
      ("code", @driver.SqlValue::Text("ORD-2026-001")),
      ("amount", @driver.SqlValue::Decimal(dec_amount)),
      ("external_seq", @driver.SqlValue::Int(big_int)),
      ("settled", @driver.SqlValue::Bool(true)),
      ("score", @driver.SqlValue::Float(3.25)),
      ("digest", @driver.SqlValue::Bytes(raw_bytes)),
      ("optional_note", @driver.SqlValue::Null),
      (
        "meta_json",
        @driver.SqlValue::Text("{\"tier\":\"pro\",\"flags\":[true,2]}"),
      ),
      ("email", @driver.SqlValue::Text("alice@pii.example")),
      ("api_secret", @driver.SqlValue::Text(sec_v1)),
      ("national_id", @driver.SqlValue::Text(nid_v1)),
    ]),
  )
  let r1 = ctrl.dispatch("create_idem_ledger_entry", create_ctx)
  assert_eq(r1.outcome, Some(@runtime.DispatchOutcome::Applied))
  assert_true(r1.event_id.length() > 0)
  assert_true(r1.mutations.length() >= 1)
  assert_eq(create_runs.val, 1)
  assert_eq(after_create_runs.val, 1)
  assert_eq(post_commit_runs.val, 1)
  assert_eq(se_runs.val, 1)
  assert_eq(hook.before_commit_calls, 1)
  assert_eq(hook.after_commit_calls, 1)

  let r1_replay = ctrl.dispatch("create_idem_ledger_entry", create_ctx)
  assert_eq(r1_replay.outcome, Some(@runtime.DispatchOutcome::Replayed))
  assert_eq(r1_replay.event_id, r1.event_id)
  assert_eq(r1_replay.mutations, r1.mutations)
  assert_eq(r1_replay.after_dispatch_context, r1.after_dispatch_context)
  assert_eq(r1_replay.after_dispatch_context.get("api_secret"), None)
  assert_eq(
    r1_replay.after_dispatch_context.get("ok"),
    Some(Json::boolean(true)),
  )
  assert_eq(
    r1_replay.post_commit_phase.status,
    @runtime.PostCommitPhaseStatus::NotRun,
  )
  assert_eq(r1_replay.side_effect_results.length(), 0)
  // Zero duplicate execution of actions, after_dispatch, post_commit, side effects, hooks
  assert_eq(create_runs.val, 1)
  assert_eq(after_create_runs.val, 1)
  assert_eq(post_commit_runs.val, 1)
  assert_eq(se_runs.val, 1)
  assert_eq(hook.before_commit_calls, 1)
  assert_eq(hook.after_commit_calls, 1)

  // Verify exact restored SqlValue types and @secret/@secretPii absence vs @pii retention
  let mut ledger_ev_opt : @storage.RecordMutationEvent? = None
  for ev in r1_replay.mutations {
    if ev.record_name == "IdemLedgerEntry" {
      ledger_ev_opt = Some(ev)
    }
  }
  let ledger_ev = match ledger_ev_opt {
    Some(ev) => ev
    None =>
      fail(
        "expected IdemLedgerEntry mutation in replayed DispatchResult.mutations",
      )
  }
  assert_eq(ledger_ev.kind, @core.MutationEventKind::Create)
  let rec = ledger_ev.record.unwrap()
  assert_eq(rec.get("code"), Some(@driver.SqlValue::Text("ORD-2026-001")))
  assert_eq(rec.get("amount"), Some(@driver.SqlValue::Decimal(dec_amount)))
  assert_eq(rec.get("external_seq"), Some(@driver.SqlValue::Int(big_int)))
  assert_eq(rec.get("settled"), Some(@driver.SqlValue::Bool(true)))
  assert_eq(rec.get("score"), Some(@driver.SqlValue::Float(3.25)))
  assert_eq(rec.get("digest"), Some(@driver.SqlValue::Bytes(raw_bytes)))
  assert_eq(rec.get("optional_note"), Some(@driver.SqlValue::Null))
  assert_eq(
    rec.get("meta_json"),
    Some(@driver.SqlValue::Text("{\"tier\":\"pro\",\"flags\":[true,2]}")),
  )
  assert_eq(rec.get("email"), Some(@driver.SqlValue::Text("alice@pii.example")))
  assert_eq(rec.get("api_secret"), None)
  assert_eq(rec.get("national_id"), None)
  let entry_id = ledger_ev.record_id

  // 2. Update dispatch (tests BOTH `record` and `old_record` redaction, `Int64::min`, empty `Bytes`, nested JSON secret scrubbing)
  let update_ctx = @runtime.InteractionContext::new(
    user_id=Some("actor-idem-1"),
    payload=Map([
      ("idem_key", @driver.SqlValue::Text("idem-update-1")),
      ("target_id", @driver.SqlValue::Text(entry_id)),
      ("amount", @driver.SqlValue::Decimal(dec_updated)),
      ("external_seq", @driver.SqlValue::Int(neg_big_int)),
      ("settled", @driver.SqlValue::Bool(false)),
      ("digest", @driver.SqlValue::Bytes(Bytes::from_array([]))),
      (
        "meta_json",
        @driver.SqlValue::Text(
          "{\"api_secret\":\"" + nested_sec + "\",\"label\":\"rotated\"}",
        ),
      ),
      ("api_secret", @driver.SqlValue::Text(sec_v2)),
      ("national_id", @driver.SqlValue::Text(nid_v2)),
    ]),
  )
  let u1 = ctrl.dispatch("update_idem_ledger_entry", update_ctx)
  assert_eq(u1.outcome, Some(@runtime.DispatchOutcome::Applied))
  assert_eq(update_runs.val, 1)

  let u1_replay = ctrl.dispatch("update_idem_ledger_entry", update_ctx)
  assert_eq(u1_replay.outcome, Some(@runtime.DispatchOutcome::Replayed))
  assert_eq(u1_replay.event_id, u1.event_id)
  assert_eq(update_runs.val, 1)
  assert_eq(
    u1_replay.after_dispatch_context.get("rotated"),
    Some(Json::boolean(true)),
  )
  let mut upd_ev_opt : @storage.RecordMutationEvent? = None
  for ev in u1_replay.mutations {
    if ev.record_name == "IdemLedgerEntry" {
      upd_ev_opt = Some(ev)
    }
  }
  let upd_ev = upd_ev_opt.unwrap()
  assert_eq(upd_ev.kind, @core.MutationEventKind::Update)
  assert_eq(upd_ev.record_id, entry_id)
  assert_true(upd_ev.changed_keys.contains("amount"))
  let upd_rec = upd_ev.record.unwrap()
  assert_eq(upd_rec.get("amount"), Some(@driver.SqlValue::Decimal(dec_updated)))
  assert_eq(
    upd_rec.get("external_seq"),
    Some(@driver.SqlValue::Int(neg_big_int)),
  )
  assert_eq(upd_rec.get("settled"), Some(@driver.SqlValue::Bool(false)))
  assert_eq(
    upd_rec.get("digest"),
    Some(@driver.SqlValue::Bytes(Bytes::from_array([]))),
  )
  assert_eq(upd_rec.get("api_secret"), None)
  assert_eq(upd_rec.get("national_id"), None)
  let upd_meta = upd_rec.get("meta_json").unwrap().as_text().unwrap()
  assert_false(upd_meta.contains(nested_sec))
  assert_false(upd_meta.contains("api_secret"))
  assert_true(upd_meta.contains("rotated"))
  let upd_old = upd_ev.old_record.unwrap()
  assert_eq(upd_old.get("amount"), Some(@driver.SqlValue::Decimal(dec_amount)))
  assert_eq(upd_old.get("api_secret"), None)
  assert_eq(upd_old.get("national_id"), None)
  assert_eq(
    upd_old.get("email"),
    Some(@driver.SqlValue::Text("alice@pii.example")),
  )

  // 3. Delete dispatch (tests `record == None`, `old_record == Some(...)` with secrets stripped)
  let delete_ctx = @runtime.InteractionContext::new(
    user_id=Some("actor-idem-1"),
    payload=Map([
      ("idem_key", @driver.SqlValue::Text("idem-delete-1")),
      ("target_id", @driver.SqlValue::Text(entry_id)),
    ]),
  )
  let d1 = ctrl.dispatch("delete_idem_ledger_entry", delete_ctx)
  assert_eq(d1.outcome, Some(@runtime.DispatchOutcome::Applied))
  let d1_replay = ctrl.dispatch("delete_idem_ledger_entry", delete_ctx)
  assert_eq(d1_replay.outcome, Some(@runtime.DispatchOutcome::Replayed))
  assert_eq(d1_replay.event_id, d1.event_id)
  assert_eq(delete_runs.val, 1)
  let mut del_ev_opt : @storage.RecordMutationEvent? = None
  for ev in d1_replay.mutations {
    if ev.record_name == "IdemLedgerEntry" {
      del_ev_opt = Some(ev)
    }
  }
  let del_ev = del_ev_opt.unwrap()
  assert_eq(del_ev.kind, @core.MutationEventKind::Delete)
  assert_eq(del_ev.record_id, entry_id)
  assert_eq(del_ev.record, None)
  let del_old = del_ev.old_record.unwrap()
  assert_eq(del_old.get("api_secret"), None)
  assert_eq(del_old.get("national_id"), None)
  assert_eq(
    del_old.get("email"),
    Some(@driver.SqlValue::Text("alice@pii.example")),
  )

  // 4. Raw SQL negative control: inspect _DispatchIdempotency_.result_json & context_json directly
  let d = driver.dialect()
  let raw_sql = "SELECT " +
    d.quote_identifier("result_json") +
    ", " +
    d.quote_identifier("context_json") +
    " FROM " +
    d.quote_identifier(@storage.dispatch_idempotency_table_name)
  let raw_rows = driver.query(raw_sql, [])
  assert_eq(raw_rows.length(), 3)
  let forbidden_keys = ["api_secret", "national_id"]
  let forbidden_tokens = [
    sec_v1, nid_v1, sec_v2, nid_v2, nested_sec, "sk-after-dispatch-should-redact",
  ]
  for row in raw_rows {
    match row.get("result_json") {
      Some(@driver.SqlValue::Text(rj)) => {
        for tok in forbidden_tokens {
          assert_false(rj.contains(tok))
        }
        let parsed = @json.parse(rj)
        assert_no_secret_in_json(
          parsed, forbidden_keys, forbidden_tokens, "_DispatchIdempotency_.result_json",
        )
      }
      _ => fail("expected non-null result_json in _DispatchIdempotency_")
    }
    match row.get("context_json") {
      Some(@driver.SqlValue::Text(cj)) => {
        for tok in forbidden_tokens {
          assert_false(cj.contains(tok))
        }
        let parsed = @json.parse(cj)
        assert_no_secret_in_json(
          parsed, forbidden_keys, forbidden_tokens, "_DispatchIdempotency_.context_json",
        )
      }
      _ => ()
    }
  }

  // 5. Legacy _DispatchIdempotency_ row without "mutations" key must replay cleanly with mutations=[]
  let legacy_key = "idem-legacy-row-no-mutations"
  let legacy_ns = "interaction:create_idem_ledger_entry"
  let legacy_hash = @storage.dispatch_idempotency_key_hash(legacy_key)
  let ins_sql = "INSERT INTO " +
    d.quote_identifier(@storage.dispatch_idempotency_table_name) +
    " (" +
    d.quote_identifier("namespace") +
    ", " +
    d.quote_identifier("key_hash") +
    ", " +
    d.quote_identifier("idempotency_key") +
    ", " +
    d.quote_identifier("state") +
    ", " +
    d.quote_identifier("result_json") +
    ", " +
    d.quote_identifier("context_json") +
    ", " +
    d.quote_identifier("created_at") +
    ") VALUES (" +
    d.placeholder(1) +
    ", " +
    d.placeholder(2) +
    ", " +
    d.placeholder(3) +
    ", 'succeeded', " +
    d.placeholder(4) +
    ", " +
    d.placeholder(5) +
    ", " +
    d.placeholder(6) +
    ")"
  let _ = driver.execute(ins_sql, [
    @driver.SqlValue::Text(legacy_ns),
    @driver.SqlValue::Text(legacy_hash),
    @driver.SqlValue::Text(legacy_key),
    @driver.SqlValue::Text(
      "{\"event_id\":\"ev_legacy_42\",\"interaction_name\":\"create_idem_ledger_entry\"}",
    ),
    @driver.SqlValue::Text("{\"legacy_flag\":true}"),
    @driver.SqlValue::Int(1000L),
  ])
  let legacy_replay = ctrl.dispatch(
    "create_idem_ledger_entry",
    @runtime.InteractionContext::new(
      payload=Map([
        ("idem_key", @driver.SqlValue::Text(legacy_key)),
        ("code", @driver.SqlValue::Text("SHOULD-NOT-RUN")),
      ]),
    ),
  )
  assert_eq(legacy_replay.outcome, Some(@runtime.DispatchOutcome::Replayed))
  assert_eq(legacy_replay.event_id, "ev_legacy_42")
  assert_eq(legacy_replay.mutations.length(), 0)
  assert_eq(
    legacy_replay.after_dispatch_context.get("legacy_flag"),
    Some(Json::boolean(true)),
  )
  assert_eq(create_runs.val, 1)
}

///|
async fn run_event_source_and_bt_idempotency_replay_suite(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let schema = build_idempotency_replay_schema()
  let hook = ReplayHookSpy::new()
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    @kernel.Cap::mint(),
    clock=@runtime.ManualClock::new(initial_ms=60_000L),
  )
  ctrl.register_hook(hook)

  let bt_action_runs = Ref(0)
  let bt_post_commit_runs = Ref(0)
  let bt_se_runs = Ref(0)
  let es_after_runs = Ref(0)
  let es_post_commit_runs = Ref(0)
  let es_se_runs = Ref(0)

  ctrl.register_action("create_idem_ledger_entry", async fn(wctx, ctx) {
    bt_action_runs.val = bt_action_runs.val + 1
    let fields : Map[String, @driver.SqlValue] = Map([])
    ctx.payload.each(fn(k, v) { if k != "idem_key" { fields.set(k, v) } })
    let _ = wctx.create_fact("IdemLedgerEntry", fields)
  })
  ctrl.register_after_dispatch("create_idem_ledger_entry", fn(actx) {
    let mut created_id = ""
    for ev in actx.mutations {
      if ev.record_name == "IdemLedgerEntry" {
        created_id = ev.record_id
      }
    }
    Map([("bt_created_id", Json::string(created_id))])
  })
  ctrl.register_post_commit("create_idem_ledger_entry", fn(_pctx) {
    bt_post_commit_runs.val = bt_post_commit_runs.val + 1
    None
  })
  ctrl.register_side_effect_handler("se_idem_ledger_handler", fn(_sctx, _ev) {
    bt_se_runs.val = bt_se_runs.val + 1
    None
  })

  ctrl.register_after_dispatch("idem_webhook_source", fn(actx) {
    es_after_runs.val = es_after_runs.val + 1
    Map([
      ("es_event_id", Json::string(actx.event_id)),
      ("webhook_secret", Json::string("whsec-should-redact")),
    ])
  })
  ctrl.register_post_commit("idem_webhook_source", fn(_pctx) {
    es_post_commit_runs.val = es_post_commit_runs.val + 1
    None
  })
  ctrl.register_side_effect_handler("se_idem_webhook_handler", fn(_sctx, _ev) {
    es_se_runs.val = es_se_runs.val + 1
    None
  })

  ctrl.setup()

  // A. Controller::dispatch_event_source idempotent replay
  let es_dec = @core.DecimalValue::from_string("889900.7500")
  let es_big_int : Int64 = 9007199254740999L
  let es_sig = Bytes::from_array([b'\x12', b'\x34', b'\xab', b'\xcd'])
  let es_sec = "whsec-top-secret-555"
  let es_tax = "TAX-SECRETPII-444"
  let es_ctx = @runtime.InteractionContext::new(
    payload=Map([
      ("external_id", @driver.SqlValue::Text("wh-evt-1001")),
      ("amount", @driver.SqlValue::Decimal(es_dec)),
      ("sequence_id", @driver.SqlValue::Int(es_big_int)),
      ("verified", @driver.SqlValue::Bool(true)),
      ("signature", @driver.SqlValue::Bytes(es_sig)),
      ("email", @driver.SqlValue::Text("webhook@pii.example")),
      ("webhook_secret", @driver.SqlValue::Text(es_sec)),
      ("tax_id", @driver.SqlValue::Text(es_tax)),
    ]),
  )
  let es1 = ctrl.dispatch_event_source("idem_webhook_source", es_ctx)
  assert_eq(es1.outcome, Some(@runtime.DispatchOutcome::Applied))
  assert_true(es1.event_id.length() > 0)
  assert_eq(es1.mutations.length(), 1)
  assert_eq(es_after_runs.val, 1)
  assert_eq(es_post_commit_runs.val, 1)
  assert_eq(es_se_runs.val, 1)

  let es2 = ctrl.dispatch_event_source("idem_webhook_source", es_ctx)
  assert_eq(es2.outcome, Some(@runtime.DispatchOutcome::Replayed))
  assert_eq(es2.event_id, es1.event_id)
  assert_eq(es2.mutations, es1.mutations)
  assert_eq(es2.after_dispatch_context, es1.after_dispatch_context)
  assert_eq(es2.after_dispatch_context.get("webhook_secret"), None)
  assert_eq(
    es2.after_dispatch_context.get("es_event_id"),
    Some(Json::string(es1.event_id)),
  )
  assert_eq(
    es2.post_commit_phase.status,
    @runtime.PostCommitPhaseStatus::NotRun,
  )
  assert_eq(es2.side_effect_results.length(), 0)
  assert_eq(es_after_runs.val, 1)
  assert_eq(es_post_commit_runs.val, 1)
  assert_eq(es_se_runs.val, 1)

  let es_rec = es2.mutations[0].record.unwrap()
  assert_eq(es_rec.get("amount"), Some(@driver.SqlValue::Decimal(es_dec)))
  assert_eq(es_rec.get("sequence_id"), Some(@driver.SqlValue::Int(es_big_int)))
  assert_eq(es_rec.get("verified"), Some(@driver.SqlValue::Bool(true)))
  assert_eq(es_rec.get("signature"), Some(@driver.SqlValue::Bytes(es_sig)))
  assert_eq(
    es_rec.get("email"),
    Some(@driver.SqlValue::Text("webhook@pii.example")),
  )
  assert_eq(es_rec.get("webhook_secret"), None)
  assert_eq(es_rec.get("tax_id"), None)

  // Legacy EventSource row without "mutations" key
  let d = driver.dialect()
  let es_legacy_key = "wh-evt-legacy-1"
  let es_legacy_ns = "event_source:idem_webhook_source"
  let es_legacy_hash = @storage.dispatch_idempotency_key_hash(es_legacy_key)
  let ins_sql = "INSERT INTO " +
    d.quote_identifier(@storage.dispatch_idempotency_table_name) +
    " (" +
    d.quote_identifier("namespace") +
    ", " +
    d.quote_identifier("key_hash") +
    ", " +
    d.quote_identifier("idempotency_key") +
    ", " +
    d.quote_identifier("state") +
    ", " +
    d.quote_identifier("result_json") +
    ", " +
    d.quote_identifier("context_json") +
    ", " +
    d.quote_identifier("created_at") +
    ") VALUES (" +
    d.placeholder(1) +
    ", " +
    d.placeholder(2) +
    ", " +
    d.placeholder(3) +
    ", 'succeeded', " +
    d.placeholder(4) +
    ", " +
    d.placeholder(5) +
    ", " +
    d.placeholder(6) +
    ")"
  let _ = driver.execute(ins_sql, [
    @driver.SqlValue::Text(es_legacy_ns),
    @driver.SqlValue::Text(es_legacy_hash),
    @driver.SqlValue::Text(es_legacy_key),
    @driver.SqlValue::Text(
      "{\"event_id\":\"ev_es_legacy_9\",\"interaction_name\":\"idem_webhook_source\"}",
    ),
    @driver.SqlValue::Text("{\"legacy_es\":true}"),
    @driver.SqlValue::Int(1000L),
  ])
  let es_legacy = ctrl.dispatch_event_source(
    "idem_webhook_source",
    @runtime.InteractionContext::new(
      payload=Map([("external_id", @driver.SqlValue::Text(es_legacy_key))]),
    ),
  )
  assert_eq(es_legacy.outcome, Some(@runtime.DispatchOutcome::Replayed))
  assert_eq(es_legacy.event_id, "ev_es_legacy_9")
  assert_eq(es_legacy.mutations.length(), 0)
  assert_eq(
    es_legacy.after_dispatch_context.get("legacy_es"),
    Some(Json::boolean(true)),
  )

  // B. BusinessTransactionScope::dispatch idempotent replay (both in-tx and post-commit!)
  let bt_dec = @core.DecimalValue::from_string("555.0250")
  let bt_big_int : Int64 = 9007199254741003L
  let bt_bytes = Bytes::from_array([b'\xfe', b'\xed', b'\xfa', b'\xce'])
  let bt_sec = "sk-bt-secret-888"
  let bt_nid = "NID-BT-SECRETPII-999"
  let bt_ctx = @runtime.InteractionContext::new(
    user_id=Some("actor-bt-1"),
    payload=Map([
      ("idem_key", @driver.SqlValue::Text("bt-idem-1")),
      ("code", @driver.SqlValue::Text("BT-ORD-1")),
      ("amount", @driver.SqlValue::Decimal(bt_dec)),
      ("external_seq", @driver.SqlValue::Int(bt_big_int)),
      ("settled", @driver.SqlValue::Bool(true)),
      ("digest", @driver.SqlValue::Bytes(bt_bytes)),
      ("email", @driver.SqlValue::Text("bt@pii.example")),
      ("api_secret", @driver.SqlValue::Text(bt_sec)),
      ("national_id", @driver.SqlValue::Text(bt_nid)),
    ]),
  )
  let bt_out = ctrl.run_in_business_transaction(
    @runtime.BusinessTransactionOptions::new(name="bt_idem_replay"),
    async fn(bt) {
      let r1 = bt.dispatch("create_idem_ledger_entry", bt_ctx)
      assert_eq(r1.outcome, Some(@runtime.DispatchOutcome::Applied))
      assert_true(r1.mutations.length() >= 1)
      assert_eq(bt.deferred_count(), 1)

      // Same-transaction replay inside BusinessTransactionScope
      let r1_same_tx = bt.dispatch("create_idem_ledger_entry", bt_ctx)
      assert_eq(r1_same_tx.outcome, Some(@runtime.DispatchOutcome::Replayed))
      assert_eq(r1_same_tx.event_id, r1.event_id)
      assert_eq(r1_same_tx.mutations, r1.mutations)
      assert_eq(r1_same_tx.after_dispatch_context, r1.after_dispatch_context)
      assert_eq(bt.deferred_count(), 1)
      r1
    },
  )
  let bt_r1 = bt_out.value
  assert_eq(bt_action_runs.val, 1)
  assert_eq(bt_post_commit_runs.val, 1)
  assert_eq(bt_se_runs.val, 1)

  // Replay via a new BusinessTransactionScope after commit
  let bt_out_2 = ctrl.run_in_business_transaction(
    @runtime.BusinessTransactionOptions::new(name="bt_idem_replay_2"),
    async fn(bt2) {
      let r_replay = bt2.dispatch("create_idem_ledger_entry", bt_ctx)
      assert_eq(r_replay.outcome, Some(@runtime.DispatchOutcome::Replayed))
      assert_eq(r_replay.event_id, bt_r1.event_id)
      assert_eq(r_replay.mutations, bt_r1.mutations)
      assert_eq(r_replay.after_dispatch_context, bt_r1.after_dispatch_context)
      assert_eq(bt2.deferred_count(), 0)
      r_replay
    },
  )
  let bt_r2 = bt_out_2.value
  assert_eq(bt_action_runs.val, 1)
  assert_eq(bt_post_commit_runs.val, 1)
  assert_eq(bt_se_runs.val, 1)

  let mut bt_ledger_ev_opt : @storage.RecordMutationEvent? = None
  for ev in bt_r2.mutations {
    if ev.record_name == "IdemLedgerEntry" {
      bt_ledger_ev_opt = Some(ev)
    }
  }
  let bt_rec = bt_ledger_ev_opt.unwrap().record.unwrap()
  assert_eq(bt_rec.get("amount"), Some(@driver.SqlValue::Decimal(bt_dec)))
  assert_eq(bt_rec.get("external_seq"), Some(@driver.SqlValue::Int(bt_big_int)))
  assert_eq(bt_rec.get("settled"), Some(@driver.SqlValue::Bool(true)))
  assert_eq(bt_rec.get("digest"), Some(@driver.SqlValue::Bytes(bt_bytes)))
  assert_eq(bt_rec.get("email"), Some(@driver.SqlValue::Text("bt@pii.example")))
  assert_eq(bt_rec.get("api_secret"), None)
  assert_eq(bt_rec.get("national_id"), None)

  // Raw SQL check on _DispatchIdempotency_ for BOTH EventSource and BusinessTransaction rows
  let raw_sql = "SELECT " +
    d.quote_identifier("result_json") +
    ", " +
    d.quote_identifier("context_json") +
    " FROM " +
    d.quote_identifier(@storage.dispatch_idempotency_table_name)
  let raw_rows = driver.query(raw_sql, [])
  assert_true(raw_rows.length() >= 2)
  let forbidden_keys = ["api_secret", "national_id", "webhook_secret", "tax_id"]
  let forbidden_tokens = [es_sec, es_tax, bt_sec, bt_nid, "whsec-should-redact"]
  for row in raw_rows {
    match row.get("result_json") {
      Some(@driver.SqlValue::Text(rj)) => {
        for tok in forbidden_tokens {
          assert_false(rj.contains(tok))
        }
        assert_no_secret_in_json(
          @json.parse(rj),
          forbidden_keys,
          forbidden_tokens,
          "_DispatchIdempotency_.result_json",
        )
      }
      _ => ()
    }
    match row.get("context_json") {
      Some(@driver.SqlValue::Text(cj)) => {
        for tok in forbidden_tokens {
          assert_false(cj.contains(tok))
        }
        assert_no_secret_in_json(
          @json.parse(cj),
          forbidden_keys,
          forbidden_tokens,
          "_DispatchIdempotency_.context_json",
        )
      }
      _ => ()
    }
  }
}

///|
async test "runtime: Controller::dispatch idempotent replay restores lossless mutations, redacts secrets, and keeps legacy rows compatible (SQLite + PostgreSQL)" {
  let sqlite = @driver.SqliteDriver::open_memory()
  run_dispatch_idempotency_replay_suite(sqlite)
  @driver.DatabaseDriver::close(sqlite)

  @driver.with_isolated_pg_db("v21_idem_replay_dispatch", async fn(pg) {
    run_dispatch_idempotency_replay_suite(pg)
  })
}

///|
async test "runtime: EventSource and BusinessTransactionScope idempotent replay restore lossless mutations and redact secrets (SQLite + PostgreSQL)" {
  let sqlite = @driver.SqliteDriver::open_memory()
  run_event_source_and_bt_idempotency_replay_suite(sqlite)
  @driver.DatabaseDriver::close(sqlite)

  @driver.with_isolated_pg_db("v21_idem_replay_es_bt", async fn(pg) {
    run_event_source_and_bt_idempotency_replay_suite(pg)
  })
}

///|
async test "runtime: idempotency result codec wire keys remain intact even when schema declares secret columns named t/v/fields/record" {
  let tricky = @core.Entity::new("TrickyWireKeyEntity", properties=[
    @core.Property::string("label", nullable=false),
    @core.Property::int("count"),
    @core.Property::string("v", sensitivity=@core.FieldSensitivity::Secret),
    @core.Property::string("t", sensitivity=@core.FieldSensitivity::Secret),
    @core.Property::string(
      "fields",
      sensitivity=@core.FieldSensitivity::SecretPii(
        subject_kind="TrickyWireKeyEntity",
        subject_key_path="id",
      ),
    ),
    @core.Property::string("record", sensitivity=@core.FieldSensitivity::Secret),
  ])
  let inter = @core.Interaction::public(
    name="create_tricky",
    action=@core.Action::new("create_tricky", kind=@core.ActionKind::Create),
    idempotency=Some(
      @core.IdempotencySpec::new(
        "payload.idem_key",
        scope=@core.IdempotencyScope::InteractionScope,
      ),
    ),
  )
  let schema = @core.Schema::compile([
    @core.SchemaModule::new("tricky_wire_mod", entities=[tricky], interactions=[
      inter,
    ]),
  ])
  let driver = @driver.SqliteDriver::open_memory()
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    @kernel.Cap::mint(),
    clock=@runtime.ManualClock::new(initial_ms=70_000L),
  )
  ctrl.register_action("create_tricky", async fn(wctx, ctx) {
    let fields : Map[String, @driver.SqlValue] = Map([])
    ctx.payload.each(fn(k, v) { if k != "idem_key" { fields.set(k, v) } })
    let _ = wctx.create_fact("TrickyWireKeyEntity", fields)
  })
  ctrl.setup()

  let ctx = @runtime.InteractionContext::new(
    payload=Map([
      ("idem_key", @driver.SqlValue::Text("tricky-k-1")),
      ("label", @driver.SqlValue::Text("safe-label")),
      ("count", @driver.SqlValue::Int(9007199254741111L)),
      ("v", @driver.SqlValue::Text("secret-v-token")),
      ("t", @driver.SqlValue::Text("secret-t-token")),
      ("fields", @driver.SqlValue::Text("secret-fields-token")),
      ("record", @driver.SqlValue::Text("secret-record-token")),
    ]),
  )
  let r1 = ctrl.dispatch("create_tricky", ctx)
  let r2 = ctrl.dispatch("create_tricky", ctx)
  assert_eq(r2.outcome, Some(@runtime.DispatchOutcome::Replayed))
  assert_eq(r2.event_id, r1.event_id)
  assert_eq(r2.mutations, r1.mutations)
  let mut found = false
  for ev in r2.mutations {
    if ev.record_name == "TrickyWireKeyEntity" {
      found = true
      let rec = ev.record.unwrap()
      assert_eq(rec.get("label"), Some(@driver.SqlValue::Text("safe-label")))
      assert_eq(
        rec.get("count"),
        Some(@driver.SqlValue::Int(9007199254741111L)),
      )
      assert_eq(rec.get("v"), None)
      assert_eq(rec.get("t"), None)
      assert_eq(rec.get("fields"), None)
      assert_eq(rec.get("record"), None)
    }
  }
  assert_true(found)
  let drv : &@driver.DatabaseDriver = driver
  let d = drv.dialect()
  let rows = drv.query(
    "SELECT " +
    d.quote_identifier("result_json") +
    " FROM " +
    d.quote_identifier(@storage.dispatch_idempotency_table_name),
    [],
  )
  assert_eq(rows.length(), 1)
  let rj = rows[0].get("result_json").unwrap().as_text().unwrap()
  assert_false(rj.contains("secret-v-token"))
  assert_false(rj.contains("secret-t-token"))
  assert_false(rj.contains("secret-fields-token"))
  assert_false(rj.contains("secret-record-token"))
  @driver.DatabaseDriver::close(driver)
}
