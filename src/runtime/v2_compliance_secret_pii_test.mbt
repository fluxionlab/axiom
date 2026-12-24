///|
priv suberror ComplianceTestFault {
  InjectedFailure(String)
}

///|
/// Derived computation handle verifying that inside a transaction, `Scheduler::propagate`
/// still sees raw `@secret` column values so business derivations work normally while
/// all external channels remain strictly redacted.
priv struct SecretPresenceComputation {
  id_ : String
}

///|
impl @runtime.ComputationHandle for SecretPresenceComputation with fn id(self) {
  self.id_
}

///|
impl @runtime.ComputationHandle for SecretPresenceComputation with fn target(
  _self,
) {
  @runtime.ComputationTarget::Property(
    entity="VaultAccount",
    property="has_secret",
  )
}

///|
impl @runtime.ComputationHandle for SecretPresenceComputation with fn kind(
  _self,
) {
  @runtime.ComputationKind::DataBased
}

///|
impl @runtime.ComputationHandle for SecretPresenceComputation with fn data_dep_sources(
  _self,
) {
  ["entity:VaultAccount"]
}

///|
impl @runtime.ComputationHandle for SecretPresenceComputation with fn event_dep_sources(
  _self,
) {
  []
}

///|
impl @runtime.ComputationHandle for SecretPresenceComputation with fn plan_incremental(
  _self,
  event,
) {
  if event.record_name == "VaultAccount" &&
    event.kind != @core.MutationEventKind::Delete {
    @runtime.IncrementalPlan::Incremental([], false)
  } else {
    @runtime.IncrementalPlan::Skip("unrelated")
  }
}

///|
impl @runtime.ComputationHandle for SecretPresenceComputation with fn resolve_target_ids(
  _self,
  _ctx,
  event,
) {
  if event.record_name == "VaultAccount" && event.record_id.length() > 0 {
    [event.record_id]
  } else {
    []
  }
}

///|
impl @runtime.ComputationHandle for SecretPresenceComputation with fn compute_full(
  _self,
  ctx,
  target_id,
) {
  match target_id {
    None => @runtime.ComputationOutput::Skip
    Some(id) =>
      match
        ctx.find_one(
          "VaultAccount",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(id)),
        ) {
        Some(rec) =>
          match rec.get("password_hash") {
            Some(@driver.SqlValue::Text(s)) if s.length() > 0 =>
              @runtime.ComputationOutput::Value(@driver.SqlValue::Bool(true))
            _ =>
              @runtime.ComputationOutput::Value(@driver.SqlValue::Bool(false))
          }
        None => @runtime.ComputationOutput::Skip
      }
  }
}

///|
impl @runtime.ComputationHandle for SecretPresenceComputation with fn compute_incremental(
  _self,
  _ctx,
  event,
  _target_id,
  _last_value,
) {
  match event.record {
    Some(rec) =>
      match rec.get("password_hash") {
        Some(@driver.SqlValue::Text(s)) if s.length() > 0 =>
          @runtime.ComputationOutput::Value(@driver.SqlValue::Bool(true))
        _ => @runtime.ComputationOutput::Value(@driver.SqlValue::Bool(false))
      }
    None => @runtime.ComputationOutput::Skip
  }
}

///|
impl @runtime.ComputationHandle for SecretPresenceComputation with fn apply_event(
  _self,
  _ctx,
  _event,
  _target_id,
  _last_value,
) {
  @runtime.ComputationOutput::Skip
}

///|
/// Spy `RuntimeHook` capturing `after_commit` mutation events for `@secret` leak auditing.
priv struct SecretAuditHook {
  after_commit_events : Array[@storage.RecordMutationEvent]
}

///|
fn SecretAuditHook::new() -> SecretAuditHook {
  { after_commit_events: [], }
}

///|
impl @runtime.RuntimeHook for SecretAuditHook with fn on_setup(
  _self,
  _storage,
  _driver,
) {
  ()
}

///|
impl @runtime.RuntimeHook for SecretAuditHook with fn before_commit(
  _self,
  _tx,
  _events,
) {
  ()
}

///|
impl @runtime.RuntimeHook for SecretAuditHook with fn after_commit(
  self,
  _op_id,
  events,
) {
  for ev in events {
    self.after_commit_events.push(ev)
  }
}

///|
impl @runtime.RuntimeHook for SecretAuditHook with fn on_async_scheduled(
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
impl @runtime.RuntimeHook for SecretAuditHook with fn requires_full_old_record(
  _self,
  _record_name,
) {
  false
}

///|
/// Full-channel `@secret` leak counter scanning every external surface.
fn scan_sql_map_for_secrets(
  map : Map[String, @driver.SqlValue],
  secret_keys : Array[String],
  secret_tokens : Array[String],
  channel : String,
  leaks : Array[String],
) -> Unit {
  map.each(fn(k, v) {
    if secret_keys.contains(k) {
      leaks.push(channel + ": key '" + k + "' present")
    }
    match v {
      @driver.SqlValue::Text(s) =>
        for tok in secret_tokens {
          if s.contains(tok) {
            leaks.push(
              channel + ": token '" + tok + "' leaked in field '" + k + "'",
            )
          }
        }
      @driver.SqlValue::Decimal(d) => {
        let s = d.to_string()
        for tok in secret_tokens {
          if s.contains(tok) {
            leaks.push(
              channel + ": token '" + tok + "' leaked in decimal '" + k + "'",
            )
          }
        }
      }
      _ => ()
    }
  })
}

///|
fn scan_record_for_secrets(
  rec : @storage.Record,
  secret_keys : Array[String],
  secret_tokens : Array[String],
  channel : String,
  leaks : Array[String],
) -> Unit {
  scan_sql_map_for_secrets(
    rec.fields,
    secret_keys,
    secret_tokens,
    channel + ".fields",
    leaks,
  )
  rec.relations.each(fn(rname, hrel) {
    let scan_rr = fn(rr : @storage.RelatedRecord) -> Unit {
      scan_sql_map_for_secrets(
        rr.fields,
        secret_keys,
        secret_tokens,
        channel + ".rel(" + rname + ").fields",
        leaks,
      )
      for i = 0; i < rr.nested_nodes.length(); i = i + 1 {
        scan_sql_map_for_secrets(
          rr.nested_nodes[i].fields,
          secret_keys,
          secret_tokens,
          channel + ".rel(" + rname + ").nested[" + i.to_string() + "]",
          leaks,
        )
      }
    }
    match hrel {
      @storage.HydratedRelation::One(None) => ()
      @storage.HydratedRelation::One(Some(rr)) => scan_rr(rr)
      @storage.HydratedRelation::Many(list) =>
        for rr in list {
          scan_rr(rr)
        }
    }
  })
}

///|
fn scan_mutation_events_for_secrets(
  events : Array[@storage.RecordMutationEvent],
  secret_keys : Array[String],
  secret_tokens : Array[String],
  channel : String,
  leaks : Array[String],
) -> Unit {
  for i = 0; i < events.length(); i = i + 1 {
    let ev = events[i]
    let pfx = channel + "[" + i.to_string() + ":" + ev.record_name + "]"
    match ev.record {
      Some(r) =>
        scan_record_for_secrets(
          r,
          secret_keys,
          secret_tokens,
          pfx + ".record",
          leaks,
        )
      None => ()
    }
    match ev.old_record {
      Some(r) =>
        scan_record_for_secrets(
          r,
          secret_keys,
          secret_tokens,
          pfx + ".old_record",
          leaks,
        )
      None => ()
    }
  }
}

///|
fn scan_json_for_secrets(
  val : Json,
  secret_keys : Array[String],
  secret_tokens : Array[String],
  channel : String,
  leaks : Array[String],
) -> Unit {
  match val {
    Object(map) =>
      map.each(fn(k, v) {
        if secret_keys.contains(k) {
          leaks.push(channel + ": json key '" + k + "' present")
        }
        scan_json_for_secrets(
          v,
          secret_keys,
          secret_tokens,
          channel + "." + k,
          leaks,
        )
      })
    Array(items) =>
      for i = 0; i < items.length(); i = i + 1 {
        scan_json_for_secrets(
          items[i],
          secret_keys,
          secret_tokens,
          channel + "[" + i.to_string() + "]",
          leaks,
        )
      }
    String(s) =>
      for tok in secret_tokens {
        if s.contains(tok) {
          leaks.push(channel + ": token '" + tok + "' leaked in json string")
        }
      }
    _ => ()
  }
}

///|
fn scan_raw_text_for_secrets(
  text : String,
  secret_keys : Array[String],
  secret_tokens : Array[String],
  channel : String,
  leaks : Array[String],
  parse_json~ : Bool = false,
) -> Unit {
  for tok in secret_tokens {
    if text.contains(tok) {
      leaks.push(channel + ": token '" + tok + "' leaked")
    }
  }
  if parse_json {
    let parsed = @json.parse(text) catch { _ => return }
    scan_json_for_secrets(parsed, secret_keys, secret_tokens, channel, leaks)
  }
}

///|
fn assert_zero_secret_leaks(
  data_records : Array[@storage.Record],
  dispatch_mutations : Array[@storage.RecordMutationEvent],
  post_commit_mutations : Array[@storage.RecordMutationEvent],
  side_effect_events : Array[@storage.RecordMutationEvent],
  after_commit_events : Array[@storage.RecordMutationEvent],
  post_commit_payloads : Array[Map[String, @driver.SqlValue]],
  after_dispatch_contexts : Array[Map[String, Json]],
  telemetry_jsons : Array[String],
  interaction_event_jsons : Array[String],
  idempotency_jsons : Array[String],
  error_texts : Array[String],
  secret_keys : Array[String],
  secret_tokens : Array[String],
) -> Unit raise {
  let leaks : Array[String] = []
  for i = 0; i < data_records.length(); i = i + 1 {
    scan_record_for_secrets(
      data_records[i],
      secret_keys,
      secret_tokens,
      "DispatchResult.data[" + i.to_string() + "]",
      leaks,
    )
  }
  scan_mutation_events_for_secrets(
    dispatch_mutations, secret_keys, secret_tokens, "DispatchResult.mutations", leaks,
  )
  scan_mutation_events_for_secrets(
    post_commit_mutations, secret_keys, secret_tokens, "PostCommit.mutations", leaks,
  )
  scan_mutation_events_for_secrets(
    side_effect_events, secret_keys, secret_tokens, "RecordMutationSideEffect", leaks,
  )
  scan_mutation_events_for_secrets(
    after_commit_events, secret_keys, secret_tokens, "RuntimeHook.after_commit",
    leaks,
  )
  for i = 0; i < post_commit_payloads.length(); i = i + 1 {
    scan_sql_map_for_secrets(
      post_commit_payloads[i],
      secret_keys,
      secret_tokens,
      "PostCommit.interaction_ctx.payload[" + i.to_string() + "]",
      leaks,
    )
  }
  for i = 0; i < after_dispatch_contexts.length(); i = i + 1 {
    scan_json_for_secrets(
      Json::object(after_dispatch_contexts[i]),
      secret_keys,
      secret_tokens,
      "after_dispatch_context[" + i.to_string() + "]",
      leaks,
    )
  }
  for i = 0; i < telemetry_jsons.length(); i = i + 1 {
    scan_raw_text_for_secrets(
      telemetry_jsons[i],
      secret_keys,
      secret_tokens,
      "TelemetryEvent.payload_json[" + i.to_string() + "]",
      leaks,
      parse_json=true,
    )
  }
  for i = 0; i < interaction_event_jsons.length(); i = i + 1 {
    scan_raw_text_for_secrets(
      interaction_event_jsons[i],
      secret_keys,
      secret_tokens,
      "_InteractionEvent_.payload_json[" + i.to_string() + "]",
      leaks,
      parse_json=true,
    )
  }
  for i = 0; i < idempotency_jsons.length(); i = i + 1 {
    scan_raw_text_for_secrets(
      idempotency_jsons[i],
      secret_keys,
      secret_tokens,
      "_DispatchIdempotency_[" + i.to_string() + "]",
      leaks,
      parse_json=true,
    )
  }
  for i = 0; i < error_texts.length(); i = i + 1 {
    scan_raw_text_for_secrets(
      error_texts[i],
      secret_keys,
      secret_tokens,
      "ErrorText[" + i.to_string() + "]",
      leaks,
    )
  }
  if leaks.length() > 0 {
    fail(
      "C03-06 @secret leak audit FAILED (" +
      leaks.length().to_string() +
      " leaks): " +
      leaks.join("; "),
    )
  }
}

///|
async fn verify_secret_full_channel_redaction(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let org = @core.Entity::new("VaultOrg", properties=[
    @core.Property::string("name"),
    @core.Property::new(
      "org_api_secret",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
      sensitivity=@core.FieldSensitivity::Secret,
    ),
  ])
  let account = @core.Entity::new(
    "VaultAccount",
    properties=[
      @core.Property::string("username"),
      @core.Property::new(
        "password_hash",
        @core.PropertyKind::Scalar(@core.ScalarType::String),
        sensitivity=@core.FieldSensitivity::Secret,
      ),
      @core.Property::new(
        "api_token",
        @core.PropertyKind::Scalar(@core.ScalarType::String),
        sensitivity=@core.FieldSensitivity::Secret,
      ),
      @core.Property::boolean(
        "has_secret",
        default_value=Some(
          @core.DefaultValueSpec::literal(Json::boolean(false)),
        ),
      ),
    ],
    constraints=[
      @core.UniqueConstraint::new("uniq_vault_api_token", ["api_token"]),
    ],
    check_constraints=[
      @core.CheckConstraint::new(
        "chk_token_not_forbidden",
        @core.ScalarExpr::ne(
          @core.ScalarExpr::col("api_token"),
          @core.ScalarExpr::str("sk_forbidden_999"),
        ),
      ),
    ],
  )
  let note = @core.Entity::new("VaultNote", properties=[
    @core.Property::string("title"),
  ])
  let note_author = @core.Relation::new(
    name=Some("VaultNoteAuthor"),
    source="VaultNote",
    source_property="author",
    target="VaultAccount",
    target_property="notes",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let acc_org = @core.Relation::new(
    name=Some("VaultAccountOrg"),
    source="VaultAccount",
    source_property="org",
    target="VaultOrg",
    target_property="accounts",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let create_acc = @core.Interaction::new(
    name="create_vault_account",
    action=@core.Action::new(
      "create_vault_account",
      kind=@core.ActionKind::Create,
    ),
    visibility=@core.InteractionVisibility::Protected,
    conditions=Some(
      @core.Conditions::Single(
        @core.Condition::new(
          "check_secret_policy",
          handler_name=Some("check_secret_policy"),
        ),
      ),
    ),
    persistence=@core.EventPersistence::TelemetryStream,
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "req_id",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
        ),
        @core.PayloadItem::new(
          "username",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
        ),
        @core.PayloadItem::new(
          "password_hash",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
          sensitivity=@core.FieldSensitivity::Secret,
        ),
        @core.PayloadItem::new(
          "api_token",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
          sensitivity=@core.FieldSensitivity::Secret,
        ),
        @core.PayloadItem::new(
          "org_id",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
        ),
        @core.PayloadItem::new(
          "opt_blob",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
          required=false,
          storage_mode=@core.StorageMode::ExternalBlobRef(max_inline_bytes=0),
        ),
      ]),
    ),
    idempotency=Some(
      @core.IdempotencySpec::new(
        "payload.req_id",
        scope=@core.IdempotencyScope::InteractionScope,
      ),
    ),
  )
  let rotate_secret = @core.Interaction::public(
    name="rotate_vault_secret",
    action=@core.Action::new(
      "rotate_vault_secret",
      kind=@core.ActionKind::Update,
    ),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "account_id",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
        ),
        @core.PayloadItem::new(
          "password_hash",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
          sensitivity=@core.FieldSensitivity::Secret,
        ),
        @core.PayloadItem::new(
          "api_token",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
          sensitivity=@core.FieldSensitivity::Secret,
        ),
      ]),
    ),
  )
  let get_notes = @core.Interaction::public(
    name="get_vault_notes",
    action=@core.Action::new("get_vault_notes", kind=@core.ActionKind::Get),
    data=Some(@core.Data::new("VaultNote")),
  )
  let webhook_es = @core.EventSource::new(
    "vault_webhook_es",
    @core.interaction_event_entity_name,
    persistence=@core.EventPersistence::TelemetryStream,
    idempotency=Some(
      @core.IdempotencySpec::new(
        "payload.req_id",
        scope=@core.IdempotencyScope::EventSourceScope,
      ),
    ),
  )
  let se_spec = @core.RecordMutationSideEffect::new(
    name="se_vault_acc",
    record_name="VaultAccount",
    handler_name="se_vault_acc_handler",
    mutation_types=[@core.MutationEventKind::Any],
  )
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "vault_secret_mod",
      entities=[org, account, note],
      relations=[note_author, acc_org],
      interactions=[create_acc, rotate_secret, get_notes],
      event_sources=[webhook_es],
      side_effects=[se_spec],
    ),
  ])

  let tel_sink = @runtime.InMemoryTelemetrySink::new()
  let blob_store = @storage.InMemoryBlobStore::new()
  let audit_hook = SecretAuditHook::new()
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    clock=@runtime.ManualClock::new(initial_ms=10_000L),
    telemetry_sink=Some(tel_sink),
    blob_store=Some(blob_store),
  )
  let secret_handle : SecretPresenceComputation = { id_: "vault_has_secret", }
  ctrl.register_computation(@kernel.Cap::mint(), secret_handle)
  ctrl.register_hook(audit_hook)

  let post_commit_mutations : Array[@storage.RecordMutationEvent] = []
  let post_commit_payloads : Array[Map[String, @driver.SqlValue]] = []
  let post_commit_after_ctxs : Array[Map[String, Json]] = []
  let side_effect_events : Array[@storage.RecordMutationEvent] = []

  ctrl.register_condition("check_secret_policy", fn(cctx) raise {
    match cctx.interaction_ctx.payload.get("password_hash") {
      Some(@driver.SqlValue::Text(pw)) if pw == "pw_deny_cond_777" =>
        raise @runtime.RuntimeError::admission_denied(
          interaction="create_vault_account",
          condition="check_secret_policy",
          reason="denied password_hash=" + pw,
        )
      Some(@driver.SqlValue::Text(pw)) if pw == "pw_boom_cond_888" =>
        raise ComplianceTestFault::InjectedFailure(
          "condition crashed on password " + pw,
        )
      _ => true
    }
  })

  ctrl.register_action("create_vault_account", async fn(wctx, ctx) {
    let uname = ctx.payload.get("username").unwrap()
    let pw = ctx.payload.get("password_hash").unwrap()
    let tok = ctx.payload.get("api_token").unwrap()
    let org_id = match ctx.payload.get("org_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let acc_rec = wctx.create_fact(
      "VaultAccount",
      Map([("username", uname), ("password_hash", pw), ("api_token", tok)]),
    )
    let acc_id = acc_rec.id().unwrap()
    let _ = wctx.create_relation("VaultAccountOrg", acc_id, org_id)
    let note_rec = wctx.create_fact(
      "VaultNote",
      Map([("title", @driver.SqlValue::Text("welcome"))]),
    )
    let _ = wctx.create_relation(
      "VaultNoteAuthor",
      note_rec.id().unwrap(),
      acc_id,
    )
  })

  ctrl.register_action("rotate_vault_secret", async fn(wctx, ctx) {
    let acc_id = match ctx.payload.get("account_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let pw = ctx.payload.get("password_hash").unwrap()
    let tok = ctx.payload.get("api_token").unwrap()
    let _ = wctx.update_fact(
      "VaultAccount",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(acc_id)),
      Map([("password_hash", pw), ("api_token", tok)]),
    )
  })

  // Deliberately echo @secret keys inside nested JSON arrays/objects in `after_dispatch` to prove the
  // runtime leaves out every field called as a secret before persisting to `_DispatchIdempotency_`
  // and before returning/post-commit!
  ctrl.register_after_dispatch("create_vault_account", fn(actx) {
    let pw = match actx.interaction_ctx.payload.get("password_hash") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let tok = match actx.interaction_ctx.payload.get("api_token") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let nested_obj : Map[String, Json] = Map([])
    nested_obj.set("password_hash", Json::string(pw))
    nested_obj.set("api_token", Json::string(tok))
    nested_obj.set(
      "debug_trace",
      Json::array([
        Json::object(
          Map([
            ("api_token", Json::string(tok)),
            ("password_hash", Json::string(pw)),
          ]),
        ),
      ]),
    )
    Map([
      ("ok", Json::boolean(true)),
      ("password_hash", Json::string(pw)),
      ("nested", Json::object(nested_obj)),
    ])
  })

  ctrl.register_post_commit("create_vault_account", fn(pctx) {
    for ev in pctx.mutations {
      post_commit_mutations.push(ev)
    }
    post_commit_payloads.push(pctx.interaction_ctx.payload.to_map())
    post_commit_after_ctxs.push(pctx.after_dispatch_context)
    Some(
      Json::object(
        Map([
          ("status", Json::string("pc_ok")),
          ("api_token", Json::string("sk_live_v1_333")),
        ]),
      ),
    )
  })

  ctrl.register_side_effect_handler("se_vault_acc_handler", fn(_sctx, ev) {
    side_effect_events.push(ev)
    Some(Json::object(Map([("handled", Json::boolean(true))])))
  })

  ctrl.setup()

  let org_secret = "org_sec_alpha_111"
  let pw_v1 = "pw_secret_v1_222"
  let tok_v1 = "sk_live_v1_333"
  let pw_v2 = "pw_secret_v2_444"
  let tok_v2 = "sk_live_v2_555"
  let pw_deny = "pw_deny_cond_777"
  let pw_boom = "pw_boom_cond_888"
  let tok_forbidden = "sk_forbidden_999"

  let secret_keys = ["org_api_secret", "password_hash", "api_token"]
  let secret_tokens = [
    org_secret, pw_v1, tok_v1, pw_v2, tok_v2, pw_deny, pw_boom, tok_forbidden,
  ]

  let org_rec = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "VaultOrg",
      Map([
        ("name", @driver.SqlValue::Text("AcmeVault")),
        ("org_api_secret", @driver.SqlValue::Text(org_secret)),
      ]),
    )
  let org_id = org_rec.id().unwrap()

  // 1. Create account via dispatch (including SqlValue::Null for max_inline_bytes=0 opt_blob)
  let create_ctx = @runtime.InteractionContext::new(
    user_id=Some("actor_1"),
    payload=Map([
      ("req_id", @driver.SqlValue::Text("idem_vault_1")),
      ("username", @driver.SqlValue::Text("alice")),
      ("password_hash", @driver.SqlValue::Text(pw_v1)),
      ("api_token", @driver.SqlValue::Text(tok_v1)),
      ("org_id", @driver.SqlValue::Text(org_id)),
      ("opt_blob", @driver.SqlValue::Null),
    ]),
  )
  let create_res = ctrl.dispatch("create_vault_account", create_ctx)
  // Verify null blob boundary: SqlValue::Null was NOT offloaded as 4-byte "null" blob
  assert_eq(blob_store.put_count(), 0)

  // Verify in-tx Scheduler::propagate DID see raw password_hash and computed `has_secret = true`!
  let acc_rows = ctrl.find_records("VaultAccount")
  assert_eq(acc_rows.length(), 1)
  assert_eq(acc_rows[0].get("has_secret"), Some(@driver.SqlValue::Bool(true)))
  let acc_id = acc_rows[0].id().unwrap()

  // 2. Idempotent replay must also return redacted after_dispatch_context
  let replay_res = ctrl.dispatch("create_vault_account", create_ctx)
  assert_eq(replay_res.outcome, Some(@runtime.DispatchOutcome::Replayed))

  // 3. Rotate secret (tests BOTH `record` AND `old_record` redaction on Update mutations!)
  let rotate_res = ctrl.dispatch(
    "rotate_vault_secret",
    @runtime.InteractionContext::new(
      user_id=Some("actor_1"),
      payload=Map([
        ("account_id", @driver.SqlValue::Text(acc_id)),
        ("password_hash", @driver.SqlValue::Text(pw_v2)),
        ("api_token", @driver.SqlValue::Text(tok_v2)),
      ]),
    ),
  )

  // 4. Read 3-level AttributeQuery::Tree (VaultNote -> author -> org)
  let rq_author = @storage.RelationQuery::new("author", fields=["*"])
  let _ = rq_author.add_child(
    @storage.NestedRelationQueryNode::new("org", fields=["*"]),
  )
  let get_res = ctrl.dispatch(
    "get_vault_notes",
    @runtime.InteractionContext::new(),
    options=@runtime.DispatchOptions::new(
      query=Some(
        @runtime.GetQueryOptions::new(
          attribute_query=Some(
            @storage.AttributeQuery::Tree(fields=["*"], relations=[rq_author]),
          ),
        ),
      ),
    ),
  )
  assert_eq(get_res.data.length(), 1)
  // Verify public fields ARE preserved while secret fields were stripped
  assert_eq(
    get_res.data[0].get("title"),
    Some(@driver.SqlValue::Text("welcome")),
  )
  let author_rr = get_res.data[0].get_related_one("author").unwrap()
  assert_eq(author_rr.get("username"), Some(@driver.SqlValue::Text("alice")))
  let org_node = author_rr.get_nested_one("org").unwrap()
  assert_eq(org_node.get("name"), Some(@driver.SqlValue::Text("AcmeVault")))

  // 5. Collect error texts across admission denied, condition crash, unique violation,
  //    check violation, direct ERStorage unique violation, and BusinessTransaction Continue error!
  let error_texts : Array[String] = []
  let collect_dispatch_err = async fn(
    inter : String,
    ctx : @runtime.InteractionContext,
  ) -> Unit {
    let mut got_err = false
    try {
      let _ = ctrl.dispatch(inter, ctx)
    } catch {
      err => {
        got_err = true
        let e : Error = err
        error_texts.push(e.to_string())
      }
    }
    assert_true(got_err)
  }
  // 5a. AdmissionDenied carrying secret plaintext
  collect_dispatch_err(
    "create_vault_account",
    @runtime.InteractionContext::new(
      payload=Map([
        ("req_id", @driver.SqlValue::Text("idem_deny_1")),
        ("username", @driver.SqlValue::Text("bob")),
        ("password_hash", @driver.SqlValue::Text(pw_deny)),
        ("api_token", @driver.SqlValue::Text("sk_temp_1")),
        ("org_id", @driver.SqlValue::Text(org_id)),
      ]),
    ),
  )
  // 5b. Condition handler crash carrying secret plaintext
  collect_dispatch_err(
    "create_vault_account",
    @runtime.InteractionContext::new(
      payload=Map([
        ("req_id", @driver.SqlValue::Text("idem_boom_1")),
        ("username", @driver.SqlValue::Text("bob")),
        ("password_hash", @driver.SqlValue::Text(pw_boom)),
        ("api_token", @driver.SqlValue::Text("sk_temp_2")),
        ("org_id", @driver.SqlValue::Text(org_id)),
      ]),
    ),
  )
  // 5c. UniqueConstraintViolation on @secret column (`api_token = tok_v2`)
  collect_dispatch_err(
    "create_vault_account",
    @runtime.InteractionContext::new(
      payload=Map([
        ("req_id", @driver.SqlValue::Text("idem_dup_1")),
        ("username", @driver.SqlValue::Text("bob")),
        ("password_hash", @driver.SqlValue::Text(pw_v2)),
        ("api_token", @driver.SqlValue::Text(tok_v2)),
        ("org_id", @driver.SqlValue::Text(org_id)),
      ]),
    ),
  )
  // 5d. CheckConstraintViolation on @secret column (`api_token = tok_forbidden`)
  collect_dispatch_err(
    "create_vault_account",
    @runtime.InteractionContext::new(
      payload=Map([
        ("req_id", @driver.SqlValue::Text("idem_chk_1")),
        ("username", @driver.SqlValue::Text("bob")),
        ("password_hash", @driver.SqlValue::Text(pw_v1)),
        ("api_token", @driver.SqlValue::Text(tok_forbidden)),
        ("org_id", @driver.SqlValue::Text(org_id)),
      ]),
    ),
  )
  // 5e. Direct ERStorage::create UniqueConstraintViolation on @secret column
  let mut direct_storage_err = false
  try {
    let evs : Array[@storage.RecordMutationEvent] = []
    let _ = ctrl
      .storage(@kernel.Cap::mint())
      .create(
        @kernel.Cap::mint(),
        driver,
        "VaultAccount",
        Map([
          ("username", @driver.SqlValue::Text("charlie")),
          ("password_hash", @driver.SqlValue::Text(pw_v2)),
          ("api_token", @driver.SqlValue::Text(tok_v2)),
        ]),
        evs,
      )
  } catch {
    err => {
      direct_storage_err = true
      let e : Error = err
      error_texts.push(e.to_string())
    }
  }
  assert_true(direct_storage_err)

  // 5f. BusinessTransactionScope Continue mode error + redacted dispatch_results
  let bt_res = ctrl.run_in_business_transaction(
    @runtime.BusinessTransactionOptions::new(
      name="bt_secret_audit",
      on_dispatch_error=@runtime.BusinessTransactionOnDispatchError::Continue,
    ),
    async fn(bt) {
      let soft_err_res = bt.dispatch(
        "create_vault_account",
        @runtime.InteractionContext::new(
          payload=Map([
            ("req_id", @driver.SqlValue::Text("idem_bt_deny")),
            ("username", @driver.SqlValue::Text("dave")),
            ("password_hash", @driver.SqlValue::Text(pw_deny)),
            ("api_token", @driver.SqlValue::Text("sk_bt_temp")),
            ("org_id", @driver.SqlValue::Text(org_id)),
          ]),
        ),
      )
      match soft_err_res.error {
        Some(err) => {
          let e : Error = err
          error_texts.push(e.to_string())
        }
        None => fail("expected soft error in BusinessTransaction Continue mode")
      }
      true
    },
  )
  assert_true(bt_res.value)

  // 6. Inspect raw SQL rows in `_InteractionEvent_` and `_DispatchIdempotency_`
  let interaction_event_jsons : Array[String] = []
  let raw_ev_rows = ctrl.find_records(@core.interaction_event_entity_name)
  for r in raw_ev_rows {
    match r.get("payload_json") {
      Some(@driver.SqlValue::Text(s)) => interaction_event_jsons.push(s)
      _ => ()
    }
  }
  let idempotency_jsons : Array[String] = []
  let d = driver.dialect()
  let raw_idem_sql = "SELECT " +
    d.quote_identifier("result_json") +
    ", " +
    d.quote_identifier("context_json") +
    " FROM " +
    d.quote_identifier(@storage.dispatch_idempotency_table_name)
  let raw_idem_rows = driver.query(raw_idem_sql, [])
  assert_true(raw_idem_rows.length() >= 1)
  for r in raw_idem_rows {
    match r.get("result_json") {
      Some(@driver.SqlValue::Text(s)) => idempotency_jsons.push(s)
      _ => ()
    }
    match r.get("context_json") {
      Some(@driver.SqlValue::Text(s)) => idempotency_jsons.push(s)
      _ => ()
    }
  }

  let telemetry_jsons : Array[String] = []
  for tev in tel_sink.events() {
    telemetry_jsons.push(tev.payload_json)
  }
  assert_true(telemetry_jsons.length() >= 1)

  let all_dispatch_mutations : Array[@storage.RecordMutationEvent] = []
  for ev in create_res.mutations {
    all_dispatch_mutations.push(ev)
  }
  for ev in rotate_res.mutations {
    all_dispatch_mutations.push(ev)
  }
  // 5g. EventSource dispatch with schema @secret key in payload -> must redact telemetry & idempotency
  let es_res = ctrl.dispatch_event_source(
    "vault_webhook_es",
    @runtime.InteractionContext::new(
      user_id=Some("actor_1"),
      payload=Map([
        ("req_id", @driver.SqlValue::Text("es_idem_1")),
        ("api_token", @driver.SqlValue::Text(tok_v1)),
        ("note", @driver.SqlValue::Text("webhook_ok")),
      ]),
    ),
  )
  for ev in es_res.mutations {
    all_dispatch_mutations.push(ev)
  }
  // 5h. rerun_create_mutation_side_effects -> reconstructed Create event MUST be redacted
  let rerun_res = ctrl.rerun_create_mutation_side_effects(
    "VaultAccount", acc_id,
  )
  for ev in rerun_res.effects {
    all_dispatch_mutations.push(ev)
  }
  // Verify SideEffectResultEntry redacted the `api_token` returned by post_commit
  for entry in create_res.side_effect_results {
    match entry.outcome {
      @runtime.SideEffectExecutionOutcome::Succeeded(Some(j)) => {
        let leaks : Array[String] = []
        scan_json_for_secrets(
          j, secret_keys, secret_tokens, "SideEffectResultEntry", leaks,
        )
        assert_eq(leaks.length(), 0)
      }
      _ => ()
    }
  }
  assert_true(all_dispatch_mutations.length() >= 3)
  assert_true(post_commit_mutations.length() >= 1)
  assert_true(side_effect_events.length() >= 2)
  assert_true(audit_hook.after_commit_events.length() >= 2)

  let all_after_ctxs : Array[Map[String, Json]] = [
    create_res.after_dispatch_context,
    replay_res.after_dispatch_context,
  ]
  for c in post_commit_after_ctxs {
    all_after_ctxs.push(c)
  }

  // Run full-channel @secret leak audit oracle: MUST report strictly 0 leaks!
  assert_zero_secret_leaks(
    get_res.data,
    all_dispatch_mutations,
    post_commit_mutations,
    side_effect_events,
    audit_hook.after_commit_events,
    post_commit_payloads,
    all_after_ctxs,
    telemetry_jsons,
    interaction_event_jsons,
    idempotency_jsons,
    error_texts,
    secret_keys,
    secret_tokens,
  )

  // 7. Bad-oracle sensitivity self-checks (injecting leaks into mutations, idempotency cache,
  //    and error text MUST make the audit oracle turn RED immediately!)
  // 7a. Simulated unredacted `DispatchResult.mutations`
  let leaked_mut = @storage.RecordMutationEvent::new(
    kind=@core.MutationEventKind::Update,
    record_name="VaultAccount",
    record_id=acc_id,
    record=Some(
      @storage.Record::new(
        fields=Map([("password_hash", @driver.SqlValue::Text(pw_v2))]),
      ),
    ),
    old_record=Some(
      @storage.Record::new(
        fields=Map([("password_hash", @driver.SqlValue::Text(pw_v1))]),
      ),
    ),
  )
  let mut caught_mut_leak = false
  assert_zero_secret_leaks(
    [],
    [leaked_mut],
    [],
    [],
    [],
    [],
    [],
    [],
    [],
    [],
    [],
    secret_keys,
    secret_tokens,
  ) catch {
    _ => caught_mut_leak = true
  }
  assert_true(caught_mut_leak)

  // 7b. Simulated unredacted `_DispatchIdempotency_` cache JSON
  let mut caught_idem_leak = false
  assert_zero_secret_leaks(
    [],
    [],
    [],
    [],
    [],
    [],
    [],
    [],
    [],
    ["{\"nested\":{\"api_token\":\"" + tok_v1 + "\"}}"],
    [],
    secret_keys,
    secret_tokens,
  ) catch {
    _ => caught_idem_leak = true
  }
  assert_true(caught_idem_leak)

  // 7c. Simulated unsanitized error text
  let mut caught_err_leak = false
  assert_zero_secret_leaks(
    [],
    [],
    [],
    [],
    [],
    [],
    [],
    [],
    [],
    [],
    ["DETAIL: Key (api_token)=(" + tok_v2 + ") already exists."],
    secret_keys,
    secret_tokens,
  ) catch {
    _ => caught_err_leak = true
  }
  assert_true(caught_err_leak)
}

///|
/// Global `Count` handle tracking `PiiUser` rows for `erase_subject` propagation audit.
priv struct PiiUserCountHandle {
  id_ : String
}

///|
impl @runtime.ComputationHandle for PiiUserCountHandle with fn id(self) {
  self.id_
}

///|
impl @runtime.ComputationHandle for PiiUserCountHandle with fn target(_self) {
  @runtime.ComputationTarget::Global("total_pii_users")
}

///|
impl @runtime.ComputationHandle for PiiUserCountHandle with fn kind(_self) {
  @runtime.ComputationKind::DataBased
}

///|
impl @runtime.ComputationHandle for PiiUserCountHandle with fn data_dep_sources(
  _self,
) {
  ["entity:PiiUser"]
}

///|
impl @runtime.ComputationHandle for PiiUserCountHandle with fn event_dep_sources(
  _self,
) {
  []
}

///|
impl @runtime.ComputationHandle for PiiUserCountHandle with fn plan_incremental(
  _self,
  event,
) {
  if event.record_name == "PiiUser" {
    @runtime.IncrementalPlan::FullRecompute("recount")
  } else {
    @runtime.IncrementalPlan::Skip("unrelated")
  }
}

///|
impl @runtime.ComputationHandle for PiiUserCountHandle with fn resolve_target_ids(
  _self,
  _ctx,
  _event,
) {
  []
}

///|
impl @runtime.ComputationHandle for PiiUserCountHandle with fn compute_full(
  _self,
  ctx,
  _target_id,
) {
  let c = ctx.count("PiiUser")
  @runtime.ComputationOutput::Value(@driver.SqlValue::Int(c))
}

///|
impl @runtime.ComputationHandle for PiiUserCountHandle with fn compute_incremental(
  _self,
  _ctx,
  _event,
  _target_id,
  _last_value,
) {
  @runtime.ComputationOutput::FullRecomputeFallback("recount")
}

///|
impl @runtime.ComputationHandle for PiiUserCountHandle with fn apply_event(
  _self,
  _ctx,
  _event,
  _target_id,
  _last_value,
) {
  @runtime.ComputationOutput::Skip
}

///|
/// Global `Summation` handle tracking `PiiNote.score` for `erase_subject` propagation audit.
priv struct PiiNoteScoreSumHandle {
  id_ : String
}

///|
impl @runtime.ComputationHandle for PiiNoteScoreSumHandle with fn id(self) {
  self.id_
}

///|
impl @runtime.ComputationHandle for PiiNoteScoreSumHandle with fn target(_self) {
  @runtime.ComputationTarget::Global("total_note_score")
}

///|
impl @runtime.ComputationHandle for PiiNoteScoreSumHandle with fn kind(_self) {
  @runtime.ComputationKind::DataBased
}

///|
impl @runtime.ComputationHandle for PiiNoteScoreSumHandle with fn data_dep_sources(
  _self,
) {
  ["entity:PiiNote"]
}

///|
impl @runtime.ComputationHandle for PiiNoteScoreSumHandle with fn event_dep_sources(
  _self,
) {
  []
}

///|
impl @runtime.ComputationHandle for PiiNoteScoreSumHandle with fn plan_incremental(
  _self,
  event,
) {
  if event.record_name == "PiiNote" {
    @runtime.IncrementalPlan::FullRecompute("resum")
  } else {
    @runtime.IncrementalPlan::Skip("unrelated")
  }
}

///|
impl @runtime.ComputationHandle for PiiNoteScoreSumHandle with fn resolve_target_ids(
  _self,
  _ctx,
  _event,
) {
  []
}

///|
impl @runtime.ComputationHandle for PiiNoteScoreSumHandle with fn compute_full(
  _self,
  ctx,
  _target_id,
) {
  let rows = ctx.find_records("PiiNote")
  let mut sum : Int64 = 0L
  for r in rows {
    match r.get("score") {
      Some(@driver.SqlValue::Int(v)) => sum = sum + v
      _ => ()
    }
  }
  @runtime.ComputationOutput::Value(@driver.SqlValue::Int(sum))
}

///|
impl @runtime.ComputationHandle for PiiNoteScoreSumHandle with fn compute_incremental(
  _self,
  _ctx,
  _event,
  _target_id,
  _last_value,
) {
  @runtime.ComputationOutput::FullRecomputeFallback("resum")
}

///|
impl @runtime.ComputationHandle for PiiNoteScoreSumHandle with fn apply_event(
  _self,
  _ctx,
  _event,
  _target_id,
  _last_value,
) {
  @runtime.ComputationOutput::Skip
}

///|
/// Derived property handle mirroring `PiiUser.email` into `PiiUser.email_mirror`
/// to verify that `PiiErasureMode::Pseudonymize` cascades updates into derived columns.
priv struct PiiEmailMirrorHandle {
  id_ : String
}

///|
impl @runtime.ComputationHandle for PiiEmailMirrorHandle with fn id(self) {
  self.id_
}

///|
impl @runtime.ComputationHandle for PiiEmailMirrorHandle with fn target(_self) {
  @runtime.ComputationTarget::Property(
    entity="PiiUser",
    property="email_mirror",
  )
}

///|
impl @runtime.ComputationHandle for PiiEmailMirrorHandle with fn kind(_self) {
  @runtime.ComputationKind::DataBased
}

///|
impl @runtime.ComputationHandle for PiiEmailMirrorHandle with fn data_dep_sources(
  _self,
) {
  ["entity:PiiUser"]
}

///|
impl @runtime.ComputationHandle for PiiEmailMirrorHandle with fn event_dep_sources(
  _self,
) {
  []
}

///|
impl @runtime.ComputationHandle for PiiEmailMirrorHandle with fn plan_incremental(
  _self,
  event,
) {
  if event.record_name == "PiiUser" &&
    event.kind != @core.MutationEventKind::Delete {
    @runtime.IncrementalPlan::Incremental([], false)
  } else {
    @runtime.IncrementalPlan::Skip("unrelated")
  }
}

///|
impl @runtime.ComputationHandle for PiiEmailMirrorHandle with fn resolve_target_ids(
  _self,
  _ctx,
  event,
) {
  if event.record_name == "PiiUser" && event.record_id.length() > 0 {
    [event.record_id]
  } else {
    []
  }
}

///|
impl @runtime.ComputationHandle for PiiEmailMirrorHandle with fn compute_full(
  _self,
  ctx,
  target_id,
) {
  match target_id {
    None => @runtime.ComputationOutput::Skip
    Some(id) =>
      match
        ctx.find_one(
          "PiiUser",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(id)),
        ) {
        Some(rec) =>
          match rec.get("email") {
            Some(@driver.SqlValue::Text(e)) =>
              @runtime.ComputationOutput::Value(
                @driver.SqlValue::Text("mirror:" + e),
              )
            _ => @runtime.ComputationOutput::Skip
          }
        None => @runtime.ComputationOutput::Skip
      }
  }
}

///|
impl @runtime.ComputationHandle for PiiEmailMirrorHandle with fn compute_incremental(
  _self,
  _ctx,
  event,
  _target_id,
  _last_value,
) {
  match event.record {
    Some(rec) =>
      match rec.get("email") {
        Some(@driver.SqlValue::Text(e)) =>
          @runtime.ComputationOutput::Value(
            @driver.SqlValue::Text("mirror:" + e),
          )
        _ => @runtime.ComputationOutput::Skip
      }
    None => @runtime.ComputationOutput::Skip
  }
}

///|
impl @runtime.ComputationHandle for PiiEmailMirrorHandle with fn apply_event(
  _self,
  _ctx,
  _event,
  _target_id,
  _last_value,
) {
  @runtime.ComputationOutput::Skip
}

///|
/// Transactional `PiiErasureHook` writing to a custom shadow table `_PiiShadowOutbox_`
/// inside `tx`, with an optional fault switch to verify atomic rollback.
priv struct TransactionalPiiOutboxHook {
  mut should_fail : Bool
  calls : Array[(String, String, @runtime.PiiErasureMode)]
}

///|
fn TransactionalPiiOutboxHook::new(
  should_fail~ : Bool = false,
) -> TransactionalPiiOutboxHook {
  { should_fail, calls: [], }
}

///|
impl @runtime.PiiErasureHook for TransactionalPiiOutboxHook with fn on_erase_subject(
  self,
  tx,
  subject_kind,
  subject_id,
  mode,
) {
  self.calls.push((subject_kind, subject_id, mode))
  let d = tx.dialect()
  let del_sql = "DELETE FROM " +
    d.quote_identifier("_PiiShadowOutbox_") +
    " WHERE " +
    d.quote_identifier("subject_id") +
    " = " +
    d.placeholder(1)
  let res = tx.execute(del_sql, [@driver.SqlValue::Text(subject_id)]) catch {
    err => raise @runtime.RuntimeError::Driver(err)
  }
  if self.should_fail {
    raise @runtime.RuntimeError::ActionFailed(
      interaction="erase_subject",
      message="simulated PiiErasureHook failure for rollback atomicity",
    )
  }
  res.rows_affected.to_int()
}

///|
/// Compliance audit oracle verifying zero PII residue in internal tables and exact
/// downstream derived convergence.
fn assert_pii_erasure_audit_oracle(
  subject_id : String,
  remaining_interaction_events : Int32,
  remaining_idempotency_rows : Int32,
  actual_total_users : Int64,
  expected_total_users : Int64,
  actual_total_score : Int64,
  expected_total_score : Int64,
) -> Unit raise {
  if remaining_interaction_events != 0 {
    fail(
      "C03-07 PII erasure audit violation for '" +
      subject_id +
      "': _InteractionEvent_ residue=" +
      remaining_interaction_events.to_string(),
    )
  }
  if remaining_idempotency_rows != 0 {
    fail(
      "C03-07 PII erasure audit violation for '" +
      subject_id +
      "': _DispatchIdempotency_ residue=" +
      remaining_idempotency_rows.to_string(),
    )
  }
  if actual_total_users != expected_total_users {
    fail(
      "C03-07 PII erasure audit violation for '" +
      subject_id +
      "': downstream total_pii_users drift expected=" +
      expected_total_users.to_string() +
      " actual=" +
      actual_total_users.to_string(),
    )
  }
  if actual_total_score != expected_total_score {
    fail(
      "C03-07 PII erasure audit violation for '" +
      subject_id +
      "': downstream total_note_score drift expected=" +
      expected_total_score.to_string() +
      " actual=" +
      actual_total_score.to_string(),
    )
  }
}

///|
async fn count_internal_subject_rows(
  driver : &@driver.DatabaseDriver,
  ctrl : @runtime.Controller,
  subject_id : String,
  extra_event_ids : Array[String],
) -> (Int32, Int32) {
  let ev_rows = ctrl.find_records(@core.interaction_event_entity_name)
  let mut ev_hits = 0
  for r in ev_rows {
    let mut hit = false
    match r.get("user_id") {
      Some(@driver.SqlValue::Text(u)) if u == subject_id => hit = true
      _ => ()
    }
    match r.get("payload_json") {
      Some(@driver.SqlValue::Text(p)) if p.contains("\"" + subject_id + "\"") =>
        hit = true
      _ => ()
    }
    match r.get("result_ids_json") {
      Some(@driver.SqlValue::Text(ri)) if ri.contains("\"" + subject_id + "\"") =>
        hit = true
      _ => ()
    }
    if hit {
      ev_hits = ev_hits + 1
    }
  }
  let d = driver.dialect()
  let idem_sql = "SELECT " +
    d.quote_identifier("idempotency_key") +
    ", " +
    d.quote_identifier("result_json") +
    ", " +
    d.quote_identifier("context_json") +
    " FROM " +
    d.quote_identifier(@storage.dispatch_idempotency_table_name)
  let idem_rows = driver.query(idem_sql, [])
  let mut idem_hits = 0
  for r in idem_rows {
    let k = match r.get("idempotency_key") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let resj = match r.get("result_json") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let ctxj = match r.get("context_json") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let mut hit = k.contains(":" + subject_id + ":") ||
      ctxj.contains("\"" + subject_id + "\"") ||
      resj.contains("\"" + subject_id + "\"")
    if !hit {
      for eid in extra_event_ids {
        if resj.contains("\"" + eid + "\"") {
          hit = true
          break
        }
      }
    }
    if hit {
      idem_hits = idem_hits + 1
    }
  }
  (ev_hits, idem_hits)
}

///|
async fn verify_erase_subject_end_to_end(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let user = @core.Entity::new("PiiUser", properties=[
    @core.Property::string("status"),
    @core.Property::new(
      "email",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
      sensitivity=@core.FieldSensitivity::Pii(
        subject_kind="User",
        subject_key_path="id",
      ),
    ),
    @core.Property::new(
      "age_nullable",
      @core.PropertyKind::Scalar(@core.ScalarType::Int),
      nullable=true,
      sensitivity=@core.FieldSensitivity::Pii(
        subject_kind="User",
        subject_key_path="id",
      ),
    ),
    @core.Property::new(
      "prefs_json",
      @core.PropertyKind::Scalar(@core.ScalarType::Json),
      nullable=true,
      sensitivity=@core.FieldSensitivity::Pii(
        subject_kind="User",
        subject_key_path="id",
      ),
    ),
    @core.Property::string(
      "email_mirror",
      default_value=Some(@core.DefaultValueSpec::literal(Json::string(""))),
    ),
  ])
  let active_user = @core.Entity::filtered(
    "ActivePiiUser",
    base_entity="PiiUser",
    match_exp=@core.BoolExp::atom(
      "status",
      @core.MatchOp::eq(Json::string("active")),
    ),
  )
  let profile = @core.Entity::new("PiiProfile", properties=[
    @core.Property::new(
      "bio",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
      sensitivity=@core.FieldSensitivity::Pii(
        subject_kind="User",
        subject_key_path="owner.id",
      ),
    ),
    @core.Property::new(
      "phone",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
      sensitivity=@core.FieldSensitivity::Pii(
        subject_kind="User",
        subject_key_path="owner.id",
      ),
    ),
  ])
  let note = @core.Entity::new("PiiNote", properties=[
    @core.Property::new(
      "content",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
      sensitivity=@core.FieldSensitivity::Pii(
        subject_kind="User",
        subject_key_path="profile.owner.id",
      ),
    ),
    @core.Property::int("score"),
  ])
  let tag = @core.Entity::new("PiiTag", properties=[
    @core.Property::string("label"),
  ])
  // Note: `is_target_reliance=false` intentionally forces `erase_subject` to respect
  // children-before-parents FK topological delete ordering (PiiNote -> PiiProfile -> PiiUser)!
  let profile_owner = @core.Relation::new(
    name=Some("PiiProfileOwner"),
    source="PiiProfile",
    source_property="owner",
    target="PiiUser",
    target_property="profiles",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let note_profile = @core.Relation::new(
    name=Some("PiiNoteProfile"),
    source="PiiNote",
    source_property="profile",
    target="PiiProfile",
    target_property="notes",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let user_tag = @core.Relation::new(
    name=Some("PiiUserTag"),
    source="PiiUser",
    source_property="tags",
    target="PiiTag",
    target_property="users",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::new(
        "tag_note",
        @core.PropertyKind::Scalar(@core.ScalarType::String),
        sensitivity=@core.FieldSensitivity::Pii(
          subject_kind="User",
          subject_key_path="source",
        ),
      ),
    ],
  )
  let onboard_user = @core.Interaction::public(
    name="onboard_pii_user",
    action=@core.Action::new("onboard_pii_user", kind=@core.ActionKind::Create),
    persistence=@core.EventPersistence::TransactionalAudit(
      capture_result_ids=true,
      retention_ttl_ms=None,
    ),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "req_id",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
        ),
        @core.PayloadItem::new(
          "uid",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
        ),
        @core.PayloadItem::new(
          "email",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
        ),
        @core.PayloadItem::new(
          "bio",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
        ),
        @core.PayloadItem::new(
          "note_content",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
        ),
        @core.PayloadItem::new(
          "score",
          @core.PayloadItemType::Scalar(@core.ScalarType::Int),
        ),
        @core.PayloadItem::new(
          "tag_id",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
        ),
      ]),
    ),
    idempotency=Some(
      @core.IdempotencySpec::new(
        "payload.req_id",
        scope=@core.IdempotencyScope::InteractionScope,
      ),
    ),
  )
  let total_users_dict = @core.RealDictionary::new(
    "total_pii_users",
    @core.ScalarType::Int,
    default_value=Some(@core.DefaultValueSpec::literal(Json::number(0.0))),
  )
  let total_score_dict = @core.RealDictionary::new(
    "total_note_score",
    @core.ScalarType::Int,
    default_value=Some(@core.DefaultValueSpec::literal(Json::number(0.0))),
  )

  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "pii_erasure_mod",
      entities=[user, active_user, profile, note, tag],
      relations=[profile_owner, note_profile, user_tag],
      dictionaries=[total_users_dict, total_score_dict],
      interactions=[onboard_user],
    ),
  ])

  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    clock=@runtime.ManualClock::new(initial_ms=20_000L),
  )
  let count_handle : PiiUserCountHandle = { id_: "count_pii_users", }
  let sum_handle : PiiNoteScoreSumHandle = { id_: "sum_note_scores", }
  let mirror_handle : PiiEmailMirrorHandle = { id_: "mirror_pii_email", }
  ctrl.register_computation(@kernel.Cap::mint(), count_handle)
  ctrl.register_computation(@kernel.Cap::mint(), sum_handle)
  ctrl.register_computation(@kernel.Cap::mint(), mirror_handle)

  ctrl.register_action("onboard_pii_user", async fn(wctx, ctx) {
    let uid = match ctx.payload.get("uid") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let email = ctx.payload.get("email").unwrap()
    let bio = ctx.payload.get("bio").unwrap()
    let content = ctx.payload.get("note_content").unwrap()
    let score = ctx.payload.get("score").unwrap()
    let tag_id = match ctx.payload.get("tag_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let _ = wctx.create_fact(
      "PiiUser",
      Map([
        ("id", @driver.SqlValue::Text(uid)),
        ("status", @driver.SqlValue::Text("active")),
        ("email", email),
        ("age_nullable", @driver.SqlValue::Int(30L)),
        (
          "prefs_json",
          @driver.SqlValue::Text(
            "{\"theme\":\"dark\",\"owner\":\"" + uid + "\"}",
          ),
        ),
      ]),
    )
    let prof = wctx.create_fact(
      "PiiProfile",
      Map([("bio", bio), ("phone", @driver.SqlValue::Text("+1-555-" + uid))]),
    )
    let prof_id = prof.id().unwrap()
    let _ = wctx.create_relation("PiiProfileOwner", prof_id, uid)
    let n = wctx.create_fact(
      "PiiNote",
      Map([("content", content), ("score", score)]),
    )
    let _ = wctx.create_relation("PiiNoteProfile", n.id().unwrap(), prof_id)
    let _ = wctx.create_relation(
      "PiiUserTag",
      uid,
      tag_id,
      properties=Map([("tag_note", @driver.SqlValue::Text("note_for_" + uid))]),
    )
  })
  ctrl.register_after_dispatch("onboard_pii_user", fn(actx) {
    let uid = match actx.interaction_ctx.payload.get("uid") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    Map([("subject", Json::string(uid))])
  })

  ctrl.setup()

  // Create shadow external table simulating `_Outbox_` owned by `PiiErasureHook`
  let d = driver.dialect()
  let _ = driver.execute(
    "CREATE TABLE IF NOT EXISTS " +
    d.quote_identifier("_PiiShadowOutbox_") +
    " (" +
    d.quote_identifier("id") +
    " TEXT PRIMARY KEY, " +
    d.quote_identifier("subject_id") +
    " TEXT NOT NULL)",
    [],
  )

  let tag_rec = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("PiiTag", Map([("label", @driver.SqlValue::Text("vip"))]))
  let tag_id = tag_rec.id().unwrap()

  let seed_subject = async fn(
    uid : String,
    req_key : String,
    email : String,
    score : Int64,
  ) -> String {
    let res = ctrl.dispatch(
      "onboard_pii_user",
      @runtime.InteractionContext::new(
        user_id=Some(uid),
        payload=Map([
          ("req_id", @driver.SqlValue::Text(req_key)),
          ("uid", @driver.SqlValue::Text(uid)),
          ("email", @driver.SqlValue::Text(email)),
          ("bio", @driver.SqlValue::Text("bio of " + uid)),
          ("note_content", @driver.SqlValue::Text("secret diary of " + uid)),
          ("score", @driver.SqlValue::Int(score)),
          ("tag_id", @driver.SqlValue::Text(tag_id)),
        ]),
      ),
    )
    let _ = driver.execute(
      "INSERT INTO " +
      d.quote_identifier("_PiiShadowOutbox_") +
      " (" +
      d.quote_identifier("id") +
      ", " +
      d.quote_identifier("subject_id") +
      ") VALUES (" +
      d.placeholder(1) +
      ", " +
      d.placeholder(2) +
      ")",
      [@driver.SqlValue::Text("outbox_" + uid), @driver.SqlValue::Text(uid)],
    )
    res.event_id
  }

  // Seed 4 subjects: "u1" & bystander "u10" (prefix collision guard!), plus "u2" & "u20"
  // Notice "u1" uses an idempotency key WITHOUT "u1" in its string ("opaque_req_alpha")
  // to also prove cleanup via erased `_InteractionEvent_.id` linkage!
  let ev_u1 = seed_subject("u1", "opaque_req_alpha", "u1@example.com", 10L)
  let ev_u10 = seed_subject("u10", "req:u10:init", "u10@example.com", 20L)
  let ev_u2 = seed_subject("u2", "req:u2:init", "u2@example.com", 30L)
  let ev_u20 = seed_subject("u20", "req:u20:init", "u20@example.com", 40L)

  assert_eq(
    ctrl.get_global_value("total_pii_users"),
    Some(@driver.SqlValue::Int(4L)),
  )
  assert_eq(
    ctrl.get_global_value("total_note_score"),
    Some(@driver.SqlValue::Int(100L)),
  )

  let outbox_hook = TransactionalPiiOutboxHook::new(should_fail=true)
  ctrl.register_pii_erasure_hook(outbox_hook)

  // --- Sub-scenario A: Failing PiiErasureHook MUST atomically roll back EVERYTHING ---
  let mut hook_failed = false
  try {
    let _ = ctrl.erase_subject("User", "u2", @runtime.PiiErasureMode::delete())
  } catch {
    @runtime.RuntimeError::ActionFailed(..) => hook_failed = true
    err => {
      let e : Error = err
      fail("unexpected error on PiiErasureHook rollback test: " + e.to_string())
    }
  }
  assert_true(hook_failed)
  // Verify full atomic rollback across facts, derived globals, internal tables, and shadow outbox
  assert_eq(
    ctrl.count(
      "PiiUser",
      match_exp=@storage.MatchExp::Eq("id", @driver.SqlValue::Text("u2")),
    ),
    1L,
  )
  assert_eq(
    ctrl.count(
      "PiiNote",
      match_exp=@storage.MatchExp::Eq(
        "profile.owner.id",
        @driver.SqlValue::Text("u2"),
      ),
    ),
    1L,
  )
  assert_eq(
    ctrl.get_global_value("total_pii_users"),
    Some(@driver.SqlValue::Int(4L)),
  )
  assert_eq(
    ctrl.get_global_value("total_note_score"),
    Some(@driver.SqlValue::Int(100L)),
  )
  let (ev_u2_after_rb, idem_u2_after_rb) = count_internal_subject_rows(
    driver,
    ctrl,
    "u2",
    [ev_u2],
  )
  assert_eq(ev_u2_after_rb, 1)
  assert_eq(idem_u2_after_rb, 1)
  let shadow_after_rb = driver.query(
    "SELECT COUNT(*) AS cnt FROM " +
    d.quote_identifier("_PiiShadowOutbox_") +
    " WHERE " +
    d.quote_identifier("subject_id") +
    " = " +
    d.placeholder(1),
    [@driver.SqlValue::Text("u2")],
  )
  assert_eq(shadow_after_rb[0].get("cnt"), Some(@driver.SqlValue::Int(1L)))

  // --- Sub-scenario B: Pseudonymize("anon_u1") mode ---
  outbox_hook.should_fail = false
  let pseudo_rep = ctrl.erase_subject(
    "User",
    "u1",
    @runtime.PiiErasureMode::Pseudonymize("anon_u1"),
  )
  assert_eq(pseudo_rep.fact_rows_erased, 0)
  assert_true(pseudo_rep.fact_rows_pseudonymized >= 4) // PiiUserTag + PiiUser + PiiProfile + PiiNote
  assert_true(pseudo_rep.derived_mutations_propagated >= 1)
  assert_eq(pseudo_rep.interaction_events_erased, 1)
  assert_eq(pseudo_rep.idempotency_rows_erased, 1)
  assert_eq(pseudo_rep.hook_rows_erased, 1)

  // Verify u1 PII columns are deterministically pseudonymized & derived email_mirror cascaded!
  let u1_after = ctrl
    .find_one(
      "PiiUser",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("u1")),
    )
    .unwrap()
  assert_eq(u1_after.get("email"), Some(@driver.SqlValue::Text("anon_u1")))
  assert_eq(u1_after.get("age_nullable"), Some(@driver.SqlValue::Null))
  assert_eq(
    u1_after.get("prefs_json"),
    Some(@driver.SqlValue::Text("\"anon_u1\"")),
  )
  assert_eq(
    u1_after.get("email_mirror"),
    Some(@driver.SqlValue::Text("mirror:anon_u1")),
  )
  let p1_after = ctrl
    .find_one(
      "PiiProfile",
      @storage.MatchExp::Eq("owner.id", @driver.SqlValue::Text("u1")),
    )
    .unwrap()
  assert_eq(p1_after.get("bio"), Some(@driver.SqlValue::Text("anon_u1")))
  assert_eq(p1_after.get("phone"), Some(@driver.SqlValue::Text("anon_u1")))
  let n1_after = ctrl
    .find_one(
      "PiiNote",
      @storage.MatchExp::Eq("profile.owner.id", @driver.SqlValue::Text("u1")),
    )
    .unwrap()
  assert_eq(n1_after.get("content"), Some(@driver.SqlValue::Text("anon_u1")))
  let t1_after = ctrl.find_relations("PiiUserTag", source_id=Some("u1"))
  assert_eq(t1_after.length(), 1)
  assert_eq(
    t1_after[0].get("tag_note"),
    Some(@driver.SqlValue::Text("anon_u1")),
  )

  // Verify u1 internal tables have ZERO residue while bystander u10 is 100% untouched!
  let (ev_u1_rem, idem_u1_rem) = count_internal_subject_rows(
    driver,
    ctrl,
    "u1",
    [ev_u1],
  )
  let total_users_b = match ctrl.get_global_value("total_pii_users") {
    Some(@driver.SqlValue::Int(v)) => v
    _ => -1L
  }
  let total_score_b = match ctrl.get_global_value("total_note_score") {
    Some(@driver.SqlValue::Int(v)) => v
    _ => -1L
  }
  assert_pii_erasure_audit_oracle(
    "u1", ev_u1_rem, idem_u1_rem, total_users_b, 4L, total_score_b, 100L,
  )
  let u10_check = ctrl
    .find_one(
      "PiiUser",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("u10")),
    )
    .unwrap()
  assert_eq(
    u10_check.get("email"),
    Some(@driver.SqlValue::Text("u10@example.com")),
  )
  let (ev_u10_rem, idem_u10_rem) = count_internal_subject_rows(
    driver,
    ctrl,
    "u10",
    [ev_u10],
  )
  assert_eq(ev_u10_rem, 1)
  assert_eq(idem_u10_rem, 1)

  // --- Sub-scenario C: Erase mode (3-level FK chain PiiNote -> PiiProfile -> PiiUser + M:N) ---
  let erase_rep = ctrl.erase_subject(
    "User",
    "u2",
    @runtime.PiiErasureMode::Erase,
  )
  assert_eq(erase_rep.fact_rows_pseudonymized, 0)
  assert_true(erase_rep.fact_rows_erased >= 4) // PiiUserTag + PiiNote + PiiProfile + PiiUser
  assert_eq(erase_rep.interaction_events_erased, 1)
  assert_eq(erase_rep.idempotency_rows_erased, 1)
  assert_eq(erase_rep.hook_rows_erased, 1)

  // Verify u2 completely vanished from facts, filtered view, join table, internal tables, shadow outbox
  assert_eq(
    ctrl.count(
      "PiiUser",
      match_exp=@storage.MatchExp::Eq("id", @driver.SqlValue::Text("u2")),
    ),
    0L,
  )
  assert_eq(
    ctrl.count(
      "ActivePiiUser",
      match_exp=@storage.MatchExp::Eq("id", @driver.SqlValue::Text("u2")),
    ),
    0L,
  )
  assert_eq(
    ctrl.count(
      "PiiProfile",
      match_exp=@storage.MatchExp::Eq("owner.id", @driver.SqlValue::Text("u2")),
    ),
    0L,
  )
  assert_eq(
    ctrl.count(
      "PiiNote",
      match_exp=@storage.MatchExp::Eq(
        "profile.owner.id",
        @driver.SqlValue::Text("u2"),
      ),
    ),
    0L,
  )
  assert_eq(ctrl.find_relations("PiiUserTag", source_id=Some("u2")).length(), 0)
  let shadow_after_erase = driver.query(
    "SELECT COUNT(*) AS cnt FROM " +
    d.quote_identifier("_PiiShadowOutbox_") +
    " WHERE " +
    d.quote_identifier("subject_id") +
    " = " +
    d.placeholder(1),
    [@driver.SqlValue::Text("u2")],
  )
  assert_eq(shadow_after_erase[0].get("cnt"), Some(@driver.SqlValue::Int(0L)))

  // Verify downstream derived globals converged atomically (4 -> 3 users, 100 -> 70 score)
  let (ev_u2_rem, idem_u2_rem) = count_internal_subject_rows(
    driver,
    ctrl,
    "u2",
    [ev_u2],
  )
  let total_users_c = match ctrl.get_global_value("total_pii_users") {
    Some(@driver.SqlValue::Int(v)) => v
    _ => -1L
  }
  let total_score_c = match ctrl.get_global_value("total_note_score") {
    Some(@driver.SqlValue::Int(v)) => v
    _ => -1L
  }
  assert_pii_erasure_audit_oracle(
    "u2", ev_u2_rem, idem_u2_rem, total_users_c, 3L, total_score_c, 70L,
  )

  // Verify bystander u20 is 100% untouched
  assert_eq(
    ctrl.count(
      "PiiUser",
      match_exp=@storage.MatchExp::Eq("id", @driver.SqlValue::Text("u20")),
    ),
    1L,
  )
  let (ev_u20_rem, idem_u20_rem) = count_internal_subject_rows(
    driver,
    ctrl,
    "u20",
    [ev_u20],
  )
  assert_eq(ev_u20_rem, 1)
  assert_eq(idem_u20_rem, 1)

  // --- Bad-oracle sensitivity self-checks ---
  // Fault 1: simulated leftover `_DispatchIdempotency_` row MUST turn audit oracle RED
  let mut caught_idem_residue = false
  assert_pii_erasure_audit_oracle("u2", 0, 1, 3L, 3L, 70L, 70L) catch {
    _ => caught_idem_residue = true
  }
  assert_true(caught_idem_residue)

  // Fault 2: simulated stale downstream derived aggregate (skipping Scheduler::propagate) MUST turn RED
  let mut caught_derived_drift = false
  assert_pii_erasure_audit_oracle("u2", 0, 0, 4L, 3L, 100L, 70L) catch {
    _ => caught_derived_drift = true
  }
  assert_true(caught_derived_drift)
}

///|
async test "@sensitivity(Secret) full-channel zero-leak audit and bad-oracle self-check (SQLite)" {
  let driver = @driver.SqliteDriver::open_memory()
  verify_secret_full_channel_redaction(driver)
  @driver.DatabaseDriver::close(driver)
}

///|
async test "@sensitivity(Secret) full-channel zero-leak audit and bad-oracle self-check (PostgreSQL 18.4)" {
  @driver.with_isolated_pg_db("m03_2_secret_audit", async fn(pg) {
    verify_secret_full_channel_redaction(pg)
  })
}

///|
async test "Controller::erase_subject Erase/Pseudonymize, FK order, downstream cascade, internal zero-residue, hook rollback, and bad-oracle self-check (SQLite)" {
  let driver = @driver.SqliteDriver::open_memory()
  verify_erase_subject_end_to_end(driver)
  @driver.DatabaseDriver::close(driver)
}

///|
async test "Controller::erase_subject Erase/Pseudonymize, FK order, downstream cascade, internal zero-residue, hook rollback, and bad-oracle self-check (PostgreSQL 18.4)" {
  @driver.with_isolated_pg_db("m03_2_erase_subject", async fn(pg) {
    verify_erase_subject_end_to_end(pg)
  })
}
