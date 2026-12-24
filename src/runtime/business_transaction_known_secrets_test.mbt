///|
/// Every secret value the kernel has come to know in a business transaction is redacted from
/// the errors the transaction and its savepoints hand to their caller, whatever became of the
/// savepoint or the dispatch it came from. What the `after_dispatch` and `post_commit` handlers
/// give back is no error: it is without what is called as a secret, and otherwise as they gave it.
/// The values are those the scope's read methods return, those in the payload of a dispatch, and those a dispatch reads or writes, for its
/// admission or in its handler.

///|
/// Raises `leaked <text>` from a hook once a test has put a text in the matching field.
priv struct TellingHook {
  mut after_commit : String?
  mut in_retention : String?
}

///|
fn raise_told(told : String?) -> Unit raise @runtime.RuntimeError {
  match told {
    Some(text) =>
      raise @runtime.RuntimeError::ActionFailed(
        interaction="told",
        message="leaked " + text,
      )
    None => ()
  }
}

///|
impl @runtime.RuntimeHook for TellingHook with fn on_setup(
  _self,
  _storage,
  _driver,
) {
  ()
}

///|
impl @runtime.RuntimeHook for TellingHook with fn requires_full_old_record(
  _self,
  _record_name,
) {
  false
}

///|
impl @runtime.RuntimeHook for TellingHook with fn before_commit(
  self,
  _tx,
  events,
) {
  // Only the retention run of these tests deletes rows
  if events.iter().any(fn(ev) { ev.kind == @core.MutationEventKind::Delete }) {
    raise_told(self.in_retention)
  }
}

///|
impl @runtime.RuntimeHook for TellingHook with fn after_commit(
  self,
  _op_id,
  _events,
) {
  raise_told(self.after_commit)
}

///|
impl @runtime.RuntimeHook for TellingHook with fn on_async_scheduled(
  _self,
  _ctx,
  _comp_id,
  _target,
  _host_id,
  _payload,
) {
  ()
}

///|
fn known_secrets_schema() -> @core.Schema raise @core.SchemaError {
  let secret = fn(name : String) {
    @core.Property::string(
      name,
      nullable=true,
      sensitivity=@core.FieldSensitivity::Secret,
    )
  }
  let vault = @core.Entity::new("ReadVault", properties=[
    @core.Property::string("label"),
    secret("token"),
  ])
  let reader = @core.Entity::new("VaultReader", properties=[
    @core.Property::string("name"),
  ])
  let grant = @core.Relation::new(
    name=Some("VaultGrant"),
    source="ReadVault",
    target="VaultReader",
    source_property="readers",
    target_property="vaults",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[secret("pass_phrase")],
  )
  let write = fn(name : String) {
    @core.Interaction::new(
      name~,
      action=@core.Action::new(name, kind=@core.ActionKind::Update),
      payload=Some(
        @core.Payload::new([
          @core.PayloadItem::new(
            "token",
            @core.PayloadItemType::Scalar(@core.ScalarType::String),
            sensitivity=@core.FieldSensitivity::Secret,
          ),
          @core.PayloadItem::new(
            "fail",
            @core.PayloadItemType::Scalar(@core.ScalarType::Boolean),
          ),
        ]),
      ),
      visibility=@core.InteractionVisibility::Public,
      persistence=@core.EventPersistence::TransactionalAudit(
        capture_result_ids=false,
        retention_ttl_ms=Some(1L),
      ),
    )
  }
  let vault_open = @core.Conditions::single(
    @core.Condition::new("vault_open", handler_name=Some("vault_open")),
  )
  let list_readers = @core.Interaction::new(
    name="ListReaders",
    action=@core.Action::new("list_readers", kind=@core.ActionKind::Get),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "token",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
          sensitivity=@core.FieldSensitivity::Secret,
        ),
      ]),
    ),
    data=Some(
      @core.Data::new(
        "VaultReader",
        policy=Some(@core.DataPolicy::new(attribute_query=["id", "name"])),
      ),
    ),
    conditions=Some(vault_open),
    visibility=@core.InteractionVisibility::Protected,
  )
  let once = @core.Interaction::new(
    name="LabelOnce",
    action=@core.Action::new("label_once", kind=@core.ActionKind::Update),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "key",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
          required=true,
        ),
      ]),
    ),
    visibility=@core.InteractionVisibility::Public,
    idempotency=Some(@core.IdempotencySpec::new("payload.key")),
  )
  let guarded = @core.Interaction::new(
    name="GuardedStep",
    action=@core.Action::new("guarded_step", kind=@core.ActionKind::Update),
    conditions=Some(vault_open),
    visibility=@core.InteractionVisibility::Protected,
  )
  @core.Schema::compile([
    @core.SchemaModule::new(
      "known_secrets_mod",
      entities=[vault, reader],
      relations=[grant],
      interactions=[
        write("StoreToken"),
        write("PeekToken"),
        write("MintToken"),
        list_readers,
        once,
        guarded,
      ],
      side_effects=[
        @core.RecordMutationSideEffect::new(
          name="vault_changed",
          record_name="ReadVault",
          handler_name="vault_changed",
          mutation_types=[@core.MutationEventKind::Update],
        ),
      ],
    ),
  ])
}

///|
fn secret_text(rec : @storage.Record, column : String) -> String {
  match rec.get(column) {
    Some(@driver.SqlValue::Text(s)) => s
    _ => abort("the read did not return the secret column " + column)
  }
}

///|
priv struct KnownSecrets {
  ctrl : @runtime.Controller
  clock : @runtime.ManualClock
  hook : TellingHook
  /// The secret value the last handler or condition read or wrote.
  seen : Ref[String]
  /// What the admission condition answers, and whether it fails with the value it read instead.
  admits : Ref[Bool]
  condition_tells : Ref[Bool]
  /// What the handler of `GuardedStep`, the audit callback, and the post-commit handler fail with.
  step_tells : Ref[String?]
  audit_tells : Ref[String?]
  post_commit_tells : Ref[String?]
  side_effect_tells : Ref[String?]
  /// What the post-commit handler returns.
  post_commit_gives : Ref[String?]
}

///|
async fn open_known_secrets(driver : &@driver.DatabaseDriver) -> KnownSecrets {
  let clock = @runtime.ManualClock::new(initial_ms=1_000_000L)
  let ctrl = @runtime.Controller::new(
    known_secrets_schema(),
    driver,
    @kernel.Cap::mint(),
    clock~,
    config=@runtime.ControllerConfig::new(run_retention_after_dispatch=true),
  )
  let hook : TellingHook = { after_commit: None, in_retention: None, }
  let seen : Ref[String] = Ref("")
  let admits : Ref[Bool] = Ref(true)
  let condition_tells : Ref[Bool] = Ref(false)
  let step_tells : Ref[String?] = Ref(None)
  let audit_tells : Ref[String?] = Ref(None)
  let post_commit_tells : Ref[String?] = Ref(None)
  let side_effect_tells : Ref[String?] = Ref(None)
  let post_commit_gives : Ref[String?] = Ref(None)
  let v1 = @storage.MatchExp::Eq("id", @driver.SqlValue::Text("v1"))
  let fail_if_asked = fn(
    ictx : @runtime.InteractionContext,
  ) -> Unit raise @runtime.RuntimeError {
    if ictx.payload.get("fail") == Some(@driver.SqlValue::Bool(true)) {
      raise @runtime.RuntimeError::ActionFailed(
        interaction="asked",
        message="asked to fail",
      )
    }
  }
  ctrl.register_hook(hook)
  ctrl.register_action("StoreToken", async fn(wctx, ictx) {
    let _ = wctx.update_fact(
      "ReadVault",
      v1,
      Map([("token", ictx.payload.get("token").unwrap())]),
    )
    fail_if_asked(ictx)
  })
  ctrl.register_action("PeekToken", async fn(wctx, ictx) {
    seen.val = secret_text(wctx.find_one("ReadVault", v1).unwrap(), "token")
    let _ = wctx.update_fact(
      "ReadVault",
      v1,
      Map([("label", @driver.SqlValue::Text("peeked"))]),
    )
    fail_if_asked(ictx)
  })
  ctrl.register_action("MintToken", async fn(wctx, ictx) {
    seen.val = "minted-4242"
    let _ = wctx.update_fact(
      "ReadVault",
      v1,
      Map([("token", @driver.SqlValue::Text(seen.val))]),
    )
    fail_if_asked(ictx)
  })
  ctrl.register_action("GuardedStep", (_wctx, _ictx) => {
    raise_told(step_tells.val)
  })
  ctrl.register_condition("vault_open", async fn(cctx) {
    seen.val = secret_text(cctx.find_one("ReadVault", v1).unwrap(), "token")
    if condition_tells.val {
      raise @runtime.RuntimeError::admission_denied(
        interaction="told",
        condition="vault_open",
        reason="leaked " + seen.val,
      )
    }
    admits.val
  })
  ctrl.register_after_dispatch("ListReaders", actx => {
    match actx.interaction_ctx.payload.get("token") {
      Some(@driver.SqlValue::Text(token)) =>
        Map(
          [
            ("given", Json::string(token)),
            ("read", Json::string(seen.val)),
            ("token", Json::string("known by its name")),
            ..match actx.interaction_ctx.metadata.get("held") {
              Some(@driver.SqlValue::Text(held)) =>
                [("held", Json::string(held))]
              _ => []
            },
          ],
        )
      _ => Map([])
    }
  })
  ctrl.register_transactional_audit_callback(
    _actx => raise_told(audit_tells.val),
    name="known_secrets_audit",
  )
  ctrl.register_post_commit("PeekToken", _pctx => {
    raise_told(post_commit_tells.val)
    post_commit_gives.val.map(text => Json::string(text))
  })
  ctrl.register_side_effect_handler("vault_changed", (_sctx, _ev) => {
    match side_effect_tells.val {
      // An error of the application's own, as `fail` raises it
      Some(text) => fail("leaked " + text)
      None => None
    }
  })
  // Writes the value the application holds to a column that is not secret, and gives it back
  ctrl.register_action("LabelOnce", async fn(wctx, _ictx) {
    let _ = wctx.update_fact(
      "ReadVault",
      v1,
      Map([("label", @driver.SqlValue::Text(seen.val))]),
    )
  })
  ctrl.register_after_dispatch("LabelOnce", _actx => {
    Map([("held", Json::string(seen.val))])
  })
  ctrl.setup()
  let seed = ctrl.test_writer(@test_support.TestCap::mint())
  let _ = seed.create_fact(
    "ReadVault",
    Map([
      ("id", @driver.SqlValue::Text("v1")),
      ("label", @driver.SqlValue::Text("first")),
      ("token", @driver.SqlValue::Text("tok-7f3a91")),
    ]),
  )
  let _ = seed.create_fact(
    "VaultReader",
    Map([
      ("id", @driver.SqlValue::Text("r1")),
      ("name", @driver.SqlValue::Text("ann")),
    ]),
  )
  let _ = seed.create_relation(
    "VaultGrant",
    "v1",
    "r1",
    properties=Map([("pass_phrase", @driver.SqlValue::Text("phrase-55c0de"))]),
  )
  {
    ctrl,
    clock,
    hook,
    seen,
    admits,
    condition_tells,
    step_tells,
    audit_tells,
    post_commit_tells,
    side_effect_tells,
    post_commit_gives,
  }
}

///|
/// The ways a secret value becomes known inside a transaction. Each gives back the value the
/// application holds afterwards.
fn known_secret_sources(
  env : KnownSecrets,
) -> Array[(String, async (@runtime.BusinessTransactionScope) -> String)] {
  let v1 = @storage.MatchExp::Eq("id", @driver.SqlValue::Text("v1"))
  let sources : Array[
    (String, async (@runtime.BusinessTransactionScope) -> String),
  ] = [
    (
      "find_records",
      async fn(bt) { secret_text(bt.find_records("ReadVault")[0], "token") },
    ),
    (
      "find_one",
      async fn(bt) {
        secret_text(bt.find_one("ReadVault", v1).unwrap(), "token")
      },
    ),
    (
      "lock_records",
      async fn(bt) {
        let locked = bt.lock_records([
          @runtime.LockRecordTarget::new("ReadVault", "v1"),
        ])
        secret_text(locked[0], "token")
      },
    ),
    (
      "find_relations",
      async fn(bt) {
        secret_text(bt.find_relations("VaultGrant")[0], "pass_phrase")
      },
    ),
    (
      "find_page",
      async fn(bt) {
        let page = bt.find_page(
          "ReadVault",
          page=@storage.PageRequest::Offset(offset=0, limit=5),
        )
        secret_text(page.items[0], "token")
      },
    ),
  ]
  for fails in [false, true] {
    let suffix = if fails { ", dispatch failed" } else { "" }
    let run = async fn(
      bt : @runtime.BusinessTransactionScope,
      name : String,
      token : String?,
    ) -> Unit {
      let payload = Map([("fail", @driver.SqlValue::Bool(fails))])
      match token {
        Some(t) => payload.set("token", @driver.SqlValue::Text(t))
        None => ()
      }
      let res = bt.dispatch(name, @runtime.InteractionContext::new(payload~))
      assert_eq(res.error is Some(_), fails)
    }
    sources.push(
      (
        "payload" + suffix,
        async fn(bt) {
          run(bt, "StoreToken", Some("paid-in-77"))
          "paid-in-77"
        },
      ),
    )
    sources.push(
      (
        "read by the handler" + suffix,
        async fn(bt) {
          run(bt, "PeekToken", None)
          env.seen.val
        },
      ),
    )
    sources.push(
      (
        "written by the handler" + suffix,
        async fn(bt) {
          run(bt, "MintToken", None)
          env.seen.val
        },
      ),
    )
  }
  let ask = async fn(
    bt : @runtime.BusinessTransactionScope,
    name : String,
    admits : Bool,
    field : String?,
  ) -> String {
    env.admits.val = admits
    defer {
      env.admits.val = true
    }
    let query = match field {
      Some(f) =>
        Some(
          @runtime.GetQueryOptions::new(
            attribute_query=Some(@storage.AttributeQuery::Fields([f])),
          ),
        )
      None => None
    }
    let res = bt.dispatch(name, @runtime.InteractionContext::new(), query~)
    let refused = res.error is Some(@runtime.RuntimeError::AdmissionDenied(..))
    assert_eq(refused, !admits || field is Some(_))
    env.seen.val
  }
  sources.push(
    (
      "read by the condition of a read-only Get",
      async fn(bt) { ask(bt, "ListReaders", true, None) },
    ),
  )
  sources.push(
    (
      "read by the condition of a read-only Get, condition refused",
      async fn(bt) { ask(bt, "ListReaders", false, None) },
    ),
  )
  sources.push(
    (
      "read by the condition of a read-only Get, data policy refused",
      async fn(bt) { ask(bt, "ListReaders", true, Some("vaults")) },
    ),
  )
  sources.push(
    (
      "read by the condition of a write",
      async fn(bt) { ask(bt, "GuardedStep", true, None) },
    ),
  )
  sources.push(
    (
      "read by the condition of a write, condition refused",
      async fn(bt) { ask(bt, "GuardedStep", false, None) },
    ),
  )
  sources
}

///|
async fn run_failing_tx(
  env : KnownSecrets,
  body : async (@runtime.BusinessTransactionScope) -> String,
) -> String {
  try {
    let _ : @runtime.BusinessTransactionResult[Unit] = env.ctrl.run_in_business_transaction(
      @runtime.BusinessTransactionOptions::new(
        name="known_secrets",
        on_dispatch_error=@runtime.BusinessTransactionOnDispatchError::Continue,
      ),
      async fn(bt) { raise_told(Some(body(bt))) },
    )
    fail("the transaction was expected to fail")
  } catch {
    @runtime.RuntimeError::ActionFailed(message~, ..) => message
    err => raise err
  }
}

///|
/// Runs `body` in a savepoint that fails with what `body` returns, and gives back the message
/// the savepoint hands to the transaction body.
async fn run_failing_savepoint(
  bt : @runtime.BusinessTransactionScope,
  body : async (@runtime.BusinessTransactionScope) -> String,
) -> String {
  try {
    let _ : Unit = bt.with_savepoint(async fn(sp) { raise_told(Some(body(sp))) })
    fail("the savepoint was expected to fail")
  } catch {
    @runtime.RuntimeError::ActionFailed(message~, ..) => message
    err => raise err
  }
}

///|
/// Each source against the four errors that can carry its value. Gives back the cells whose
/// message still holds something other than the redaction mark.
async fn leaking_cells(
  env : KnownSecrets,
  sources : Array[(String, async (@runtime.BusinessTransactionScope) -> String)],
) -> Array[String] {
  let leaks : Array[String] = []
  let check = fn(name : String, place : String, message : String) {
    if message != "leaked [REDACTED]" {
      leaks.push(name + " | " + place + " | " + message)
    }
  }
  for source in sources {
    let (name, become_known) = source
    check(name, "transaction body", run_failing_tx(env, become_known))
    let from_savepoint : Ref[String] = Ref("")
    let _ = run_failing_tx(env, async fn(bt) {
      from_savepoint.val = run_failing_savepoint(bt, become_known)
      "done"
    })
    check(name, "savepoint", from_savepoint.val)
    check(
      name,
      "transaction body after the savepoint was rolled back",
      run_failing_tx(env, async fn(bt) {
        let held : Ref[String] = Ref("")
        let _ = run_failing_savepoint(bt, async fn(sp) {
          held.val = become_known(sp)
          "nothing"
        })
        held.val
      }),
    )
    let from_dispatch : Ref[String] = Ref("")
    let _ = run_failing_tx(env, async fn(bt) {
      env.step_tells.val = Some(become_known(bt))
      defer {
        env.step_tells.val = None
      }
      match
        bt.dispatch("GuardedStep", @runtime.InteractionContext::new()).error {
        Some(@runtime.RuntimeError::ActionFailed(message~, ..)) =>
          from_dispatch.val = message
        _ => fail("the later dispatch was expected to fail")
      }
      "done"
    })
    check(name, "a later dispatch", from_dispatch.val)
  }
  leaks
}

///|
/// The errors that come from what the kernel calls rather than from the body: an admission
/// condition, the audit callback before COMMIT, the hooks and handlers after it, and the retention run.
async fn leaking_callbacks(env : KnownSecrets) -> Array[String] {
  let leaks : Array[String] = []
  let check = fn(place : String, message : String) {
    if message != "leaked [REDACTED]" {
      leaks.push(place + " | " + message)
    }
  }
  // The body reads the pass phrase; the dispatch that follows neither reads nor writes it
  let run = async fn(
    tell : (String?) -> Unit,
  ) -> @runtime.BusinessTransactionResult[Unit] {
    defer tell(None)
    env.ctrl.run_in_business_transaction(
      @runtime.BusinessTransactionOptions::new(name="known_secrets_callbacks"),
      async fn(bt) {
        tell(
          Some(secret_text(bt.find_relations("VaultGrant")[0], "pass_phrase")),
        )
        let _ = bt.dispatch("PeekToken", @runtime.InteractionContext::new())
      },
    )
  }
  // A dispatch whose own condition fails with the value it has just read
  for name in ["GuardedStep", "ListReaders"] {
    let own : Ref[String] = Ref("")
    let _ = run_failing_tx(env, async fn(bt) {
      env.condition_tells.val = true
      defer {
        env.condition_tells.val = false
      }
      match bt.dispatch(name, @runtime.InteractionContext::new()).error {
        Some(@runtime.RuntimeError::AdmissionDenied(reason~, ..)) =>
          own.val = reason
        _ => fail("the dispatch was expected to fail")
      }
      "done"
    })
    check("condition of " + name, own.val)
  }
  let message_of = async fn(tell : (String?) -> Unit) -> String {
    try {
      let _ = run(tell)
      "no error"
    } catch {
      @runtime.RuntimeError::ActionFailed(message~, ..) => message
      err => raise err
    }
  }
  check("audit callback", message_of(fn(t) { env.audit_tells.val = t }))
  let phase = run(fn(t) { env.hook.after_commit = t }).dispatch_results[0].post_commit_phase
  assert_eq(phase.failures.length(), 1)
  check("after_commit hook", phase.failures[0].message)
  let phase = run(fn(t) { env.post_commit_tells.val = t }).dispatch_results[0].post_commit_phase
  assert_eq(phase.failures.length(), 1)
  check("post_commit handler", phase.failures[0].message)
  let phase = run(fn(t) { env.side_effect_tells.val = t }).dispatch_results[0].post_commit_phase
  assert_eq(phase.failures.length(), 1)
  // `fail` puts its place in the source before the message
  check(
    "side effect handler",
    match phase.failures[0].message.find("leaked") {
      Some(at) => phase.failures[0].message[at:].to_owned()
      None => phase.failures[0].message
    },
  )
  let mut given_back : String? = None
  let given = run(fn(t) {
      env.post_commit_gives.val = t
      if t is Some(_) {
        given_back = t
      }
    }).dispatch_results[0].side_effect_results
  match given[0].outcome {
    @runtime.SideEffectExecutionOutcome::Succeeded(Some(String(text))) =>
      assert_eq(Some(text), given_back)
    _ => fail("the post_commit handler was expected to give back a text")
  }
  // By default a dispatch that fails raises to the body, and the transaction is aborted
  let raised : Ref[String] = Ref("")
  try {
    let _ : @runtime.BusinessTransactionResult[Unit] = env.ctrl.run_in_business_transaction(
      @runtime.BusinessTransactionOptions::new(name="known_secrets_abort"),
      async fn(bt) {
        env.step_tells.val = Some(
          secret_text(bt.find_relations("VaultGrant")[0], "pass_phrase"),
        )
        defer {
          env.step_tells.val = None
        }
        let _ = bt.dispatch("GuardedStep", @runtime.InteractionContext::new()) catch {
          @runtime.RuntimeError::ActionFailed(message~, ..) as err => {
            raised.val = message
            raise err
          }
          err => raise err
        }
      },
    )
    fail("the transaction was expected to fail")
  } catch {
    @runtime.RuntimeError::ActionFailed(..) => ()
    err => raise err
  }
  check("a dispatch that aborts the transaction", raised.val)
  // The same for a dispatch refused before it is attempted, by what the body itself gave it
  let unknown : Ref[String] = Ref("")
  try {
    let _ : @runtime.BusinessTransactionResult[Unit] = env.ctrl.run_in_business_transaction(
      @runtime.BusinessTransactionOptions::new(name="known_secrets_unknown"),
      async fn(bt) {
        let phrase = secret_text(
          bt.find_relations("VaultGrant")[0],
          "pass_phrase",
        )
        let _ = bt.dispatch(
          "leaked " + phrase,
          @runtime.InteractionContext::new(),
        ) catch {
          @runtime.RuntimeError::UnknownInteraction(name) as err => {
            unknown.val = name
            raise err
          }
          err => raise err
        }
      },
    )
    fail("the transaction was expected to fail")
  } catch {
    @runtime.RuntimeError::UnknownInteraction(_) => ()
    err => raise err
  }
  check("a dispatch refused before it is attempted", unknown.val)
  env.clock.advance(10L)
  match run(fn(t) { env.hook.in_retention = t }).entity_retention {
    Some(@runtime.EntityRetentionHookOutcome::Failed(error~, message~)) => {
      match error {
        @runtime.RuntimeError::ActionFailed(message~, ..) =>
          check("retention run, error", message)
        err => raise err
      }
      if message.contains("phrase-55c0de") {
        leaks.push("retention run, message | " + message)
      }
    }
    _ => fail("the retention run was expected to fail")
  }
  leaks
}

///|
/// What a read-only Get hands back from its `after_dispatch` handler, dispatched alone and
/// inside a transaction: the value in its payload and the value its condition read, which it gives
/// another name, as they are, and nothing under the name of a secret.
async fn check_get_hands_back_nothing_called_as_a_secret(
  env : KnownSecrets,
) -> Unit {
  let ctx = @runtime.InteractionContext::new(
    payload=Map([("token", @driver.SqlValue::Text("paid-in-88"))]),
  )
  let alone = env.ctrl.dispatch("ListReaders", ctx)
  let expected = Map([
    ("given", Json::string("paid-in-88")),
    ("read", Json::string(env.seen.val)),
  ])
  assert_true(alone.read_only)
  assert_eq(alone.after_dispatch_context, expected)
  let _ = env.ctrl.run_in_business_transaction(
    @runtime.BusinessTransactionOptions::new(name="known_secrets_get"),
    async fn(bt) {
      let inside = bt.dispatch("ListReaders", ctx)
      assert_true(inside.read_only)
      assert_eq(inside.after_dispatch_context, expected)
    },
  )
}

///|
/// What a dispatch hands back, and what it keeps for a replay, of a value its action has written
/// to a column that is not secret and its handler has given back under a name that is not: the same
/// as was written and given. The transaction knows the value to be secret.
async fn check_later_dispatch_gives_back_what_was_given(
  env : KnownSecrets,
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let expected = Map([("held", Json::string("phrase-55c0de"))])
  let once = @runtime.InteractionContext::new(
    payload=Map([("key", @driver.SqlValue::Text("k1"))]),
  )
  let given : Array[Map[String, Json]] = []
  let from_get : Ref[Map[String, Json]] = Ref(Map([]))
  let _ = env.ctrl.run_in_business_transaction(
    @runtime.BusinessTransactionOptions::new(name="known_secrets_later"),
    async fn(bt) {
      let phrase = secret_text(
        bt.find_relations("VaultGrant")[0],
        "pass_phrase",
      )
      env.seen.val = phrase
      let first = bt.dispatch("LabelOnce", once)
      assert_eq(first.outcome, Some(@runtime.DispatchOutcome::Applied))
      given.push(first.after_dispatch_context)
      let replayed = bt.dispatch("LabelOnce", once)
      assert_eq(replayed.outcome, Some(@runtime.DispatchOutcome::Replayed))
      given.push(replayed.after_dispatch_context)
      from_get.val = bt.dispatch(
          "ListReaders",
          @runtime.InteractionContext::new(
            // Not the value itself: the payload would tell the dispatch that it is secret
            payload=Map([("token", @driver.SqlValue::Text("paid-in-99"))]),
            metadata=Map([("held", @driver.SqlValue::Text(phrase))]),
          ),
        ).after_dispatch_context
    },
  )
  assert_eq(given, [expected, expected])
  assert_eq(from_get.val.get("held"), Some(Json::string("phrase-55c0de")))
  let kept = driver.query(
    "SELECT \"result_json\", \"context_json\" FROM \"_DispatchIdempotency_\"",
    [],
  )
  assert_eq(kept.length(), 1)
  for column in ["result_json", "context_json"] {
    guard kept[0].get(column) is Some(@driver.SqlValue::Text(text)) else {
      fail("no " + column)
    }
    assert_true(text.contains("phrase-55c0de"))
  }
}

///|
async fn run_known_secrets_suite(driver : &@driver.DatabaseDriver) -> Unit {
  let env = open_known_secrets(driver)
  let leaks = leaking_cells(env, known_secret_sources(env))
  leaks.append(leaking_callbacks(env))
  assert_eq(leaks, [])
  check_get_hands_back_nothing_called_as_a_secret(env)
}

///|
async fn run_later_dispatch_suite(driver : &@driver.DatabaseDriver) -> Unit {
  check_later_dispatch_gives_back_what_was_given(
    open_known_secrets(driver),
    driver,
  )
}

///|
async test "known secret values: no error of a business transaction carries one (SQLite)" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  run_known_secrets_suite(db)
  db.close()
}

///|
async test "known secret values: no error of a business transaction carries one (PostgreSQL)" {
  @driver.with_isolated_pg_db("bt_known_secrets", async fn(pg) {
    run_known_secrets_suite(pg)
  })
}

///|
async test "known secret values: a later dispatch gives back what was given (SQLite)" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  run_later_dispatch_suite(db)
  db.close()
}

///|
async test "known secret values: a later dispatch gives back what was given (PostgreSQL)" {
  @driver.with_isolated_pg_db("bt_later_dispatch_secrets", async fn(pg) {
    run_later_dispatch_suite(pg)
  })
}
