///|
priv struct CountingBeforeCommitHook {
  mut before_commit_calls : Int32
  mut last_event_count : Int32
  mut blob_alive_during_before_commit : Bool
  blob_store : @storage.InMemoryBlobStore?
  probe_blob_uri : String?
}

///|
impl @runtime.RuntimeHook for CountingBeforeCommitHook with fn on_setup(
  _self,
  _storage,
  _driver,
) {
  ()
}

///|
impl @runtime.RuntimeHook for CountingBeforeCommitHook with fn before_commit(
  self,
  _tx,
  events,
) {
  self.before_commit_calls = self.before_commit_calls + 1
  self.last_event_count = events.length()
  match (self.blob_store, self.probe_blob_uri) {
    (Some(store), Some(uri)) => {
      let exists = @storage.ExternalBlobStore::get(store, uri) catch {
        _ => None
      }
      self.blob_alive_during_before_commit = exists is Some(_)
    }
    _ => ()
  }
}

///|
impl @runtime.RuntimeHook for CountingBeforeCommitHook with fn after_commit(
  _self,
  _interaction_name,
  _events,
) {
  ()
}

///|
impl @runtime.RuntimeHook for CountingBeforeCommitHook with fn on_async_scheduled(
  _self,
  _ctx,
  _comp,
  _target,
  _rid,
  _args,
) {
  ()
}

///|
priv struct ControllableErasureHook {
  mut calls : Int32
  mut should_fail : Bool
  mut blob_alive_during_hook : Bool
  blob_store : @storage.InMemoryBlobStore?
}

///|
impl @runtime.PiiErasureHook for ControllableErasureHook with fn on_erase_subject(
  self,
  _tx,
  _subject_kind,
  subject_id,
  _mode,
) {
  self.calls = self.calls + 1
  if self.should_fail {
    raise @runtime.RuntimeError::ActionFailed(
      interaction="erase_subject",
      message="injected PiiErasureHook failure for " + subject_id,
    )
  }
  1
}

///|
impl @runtime.PiiErasureHook for ControllableErasureHook with fn on_erase_subject_with_context(
  self,
  _tx,
  ctx,
) {
  self.calls = self.calls + 1
  match self.blob_store {
    Some(store) =>
      if ctx.external_blobs.length() > 0 {
        let b = @storage.ExternalBlobStore::get(
          store,
          ctx.external_blobs[0].uri,
        ) catch {
          _ => None
        }
        self.blob_alive_during_hook = b is Some(_)
      }
    None => ()
  }
  if self.should_fail {
    raise @runtime.RuntimeError::ActionFailed(
      interaction="erase_subject",
      message="injected PiiErasureHook failure for " + ctx.subject_id,
    )
  }
  1
}

///|
async fn run_post_commit_borrow_suite(driver : &@driver.DatabaseDriver) -> Unit {
  let user_ent = @core.Entity::new("PcUser", properties=[
    @core.Property::string(
      "email",
      sensitivity=@core.FieldSensitivity::Pii(
        subject_kind="PcUser",
        subject_key_path="id",
      ),
    ),
  ])
  let note_ent = @core.Entity::new("PcNote", properties=[
    @core.Property::string("body"),
  ])
  let es_ent = @core.Entity::new("PcFollowupEvent", properties=[
    @core.Property::string("tag"),
    @core.Property::string("event_source_name", nullable=true),
  ])
  let followup_es = @core.EventSource::new(
    "PcFollowupSource",
    "PcFollowupEvent",
    persistence=@core.EventPersistence::TransactionalAudit(
      capture_result_ids=false,
      retention_ttl_ms=None,
    ),
  )
  let trigger_inter = @core.Interaction::public(
    name="PcTrigger",
    action=@core.Action::new("PcTrigger", kind=@core.ActionKind::Create),
  )
  let child_inter = @core.Interaction::public(
    name="PcChildNote",
    action=@core.Action::new("PcChildNote", kind=@core.ActionKind::Create),
  )
  let loop_inter = @core.Interaction::public(
    name="PcSelfLoop",
    action=@core.Action::new("PcSelfLoop", kind=@core.ActionKind::Create),
  )
  let nested_check_inter = @core.Interaction::new(
    name="PcNestedRedline",
    action=@core.Action::new("PcNestedRedline", kind=@core.ActionKind::Create),
    visibility=@core.InteractionVisibility::Protected,
    conditions=Some(
      @core.Conditions::single(
        @core.Condition::new("nested_cond", handler_name=Some("nested_cond")),
      ),
    ),
  )

  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "pc_borrow_mod",
      entities=[user_ent, note_ent, es_ent],
      event_sources=[followup_es],
      interactions=[trigger_inter, child_inter, loop_inter, nested_check_inter],
    ),
  ])
  let clock = @runtime.ManualClock::new(initial_ms=10000L)
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    @kernel.Cap::mint(),
    clock~,
  )
  let mut cond_nested_rejected = false
  ctrl.register_condition("nested_cond", fn(cctx) {
    try {
      let _ = cctx.dispatch("PcChildNote", @runtime.InteractionContext::new())
    } catch {
      @runtime.RuntimeError::NestedDispatch(..) => cond_nested_rejected = true
      err => abort("unexpected cond error: " + Debug::to_repr(err).to_string())
    }
    true
  })
  ctrl.setup()

  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "PcUser",
      Map([
        ("id", @driver.SqlValue::Text("u_pc_1")),
        ("email", @driver.SqlValue::Text("pc@example.com")),
      ]),
    )

  ctrl.register_action("PcTrigger", async fn(wctx, _ictx) {
    let _ = wctx.create_fact(
      "PcNote",
      Map([("body", @driver.SqlValue::Text("outer-note"))]),
    )
  })
  ctrl.register_action("PcChildNote", async fn(wctx, ictx) {
    let body = ictx.payload.get("body").unwrap().as_text().unwrap()
    let _ = wctx.create_fact(
      "PcNote",
      Map([("body", @driver.SqlValue::Text(body))]),
    )
  })

  // Zero-cycle post_commit closure: captures NO Controller reference, uses stack-borrowed `pctx`!
  let mut erase_rows_seen = 0
  ctrl.register_post_commit(
    "PcTrigger",
    async fn(pctx) {
      let child_res = pctx.dispatch(
        "PcChildNote",
        @runtime.InteractionContext::new(
          payload=Map([("body", @driver.SqlValue::Text("from-post-commit"))]),
        ),
      )
      assert_true(child_res.event_id.length() > 0)
      let es_res = pctx.dispatch_event_source(
        "PcFollowupSource",
        @runtime.InteractionContext::new(
          payload=Map([("tag", @driver.SqlValue::Text("pc-es-tag"))]),
        ),
      )
      assert_true(es_res.event_id.length() > 0)
      let rep = pctx.erase_subject(
        "PcUser",
        "u_pc_1",
        @runtime.PiiErasureMode::Erase,
      )
      erase_rows_seen = rep.fact_rows_erased
      Some(Json::string("ok"))
    },
    name="pc_borrow_handler",
  )

  let res = ctrl.dispatch("PcTrigger", @runtime.InteractionContext::new())
  assert_true(@runtime.is_post_commit_phase_complete(res))
  assert_eq(erase_rows_seen, 1)
  // Verify follow-up interaction, EventSource, and erasure all took effect post-commit
  let notes = ctrl.find_records("PcNote")
  assert_eq(notes.length(), 2)
  let es_rows = ctrl.find_records("PcFollowupEvent")
  assert_eq(es_rows.length(), 1)
  assert_eq(es_rows[0].get("tag"), Some(@driver.SqlValue::Text("pc-es-tag")))
  assert_true(
    ctrl.find_one(
      "PcUser",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("u_pc_1")),
    )
    is None,
  )

  // Recursion depth guard (max_post_commit_dispatch_depth == 16)
  let mut loop_runs = 0
  ctrl.register_action("PcSelfLoop", fn(_wctx, _ictx) { loop_runs += 1 })
  let mut deepest_failure_msg = ""
  ctrl.register_post_commit(
    "PcSelfLoop",
    async fn(pctx) {
      let sub = pctx.dispatch("PcSelfLoop", @runtime.InteractionContext::new())
      if !@runtime.is_post_commit_phase_complete(sub) &&
        sub.post_commit_phase.failures.length() > 0 &&
        deepest_failure_msg.length() == 0 {
        deepest_failure_msg = sub.post_commit_phase.failures[0].message
      }
      None
    },
    name="pc_self_loop",
  )
  let loop_res = ctrl.dispatch("PcSelfLoop", @runtime.InteractionContext::new())
  // Initial dispatch (depth 0) + 16 nested post_commit dispatches (depths 1..16) = 17 executions;
  // at depth 16, pctx.dispatch is rejected by the guard!
  assert_eq(loop_runs, @runtime.max_post_commit_dispatch_depth + 1)
  assert_true(deepest_failure_msg.contains("recursion depth limit (16)"))
  assert_true(@runtime.is_post_commit_phase_complete(loop_res))

  // Architecture red-line negative controls: ConditionCheckContext, ActionWriteContext,
  // and AfterDispatchContext MUST still forbid NestedDispatch.
  let mut action_nested_rejected = false
  let mut after_nested_rejected = false
  ctrl.register_action("PcNestedRedline", fn(wctx, _ictx) {
    try {
      let _ = wctx.dispatch("PcChildNote", @runtime.InteractionContext::new())
    } catch {
      @runtime.RuntimeError::NestedDispatch(..) => action_nested_rejected = true
      err =>
        abort("unexpected action error: " + Debug::to_repr(err).to_string())
    }
  })
  ctrl.register_after_dispatch("PcNestedRedline", fn(actx) {
    try {
      let _ = actx.dispatch("PcChildNote", @runtime.InteractionContext::new())
    } catch {
      @runtime.RuntimeError::NestedDispatch(..) => after_nested_rejected = true
      err => abort("unexpected after error: " + Debug::to_repr(err).to_string())
    }
    Map([])
  })
  let _ = ctrl.dispatch("PcNestedRedline", @runtime.InteractionContext::new())
  assert_true(cond_nested_rejected)
  assert_true(action_nested_rejected)
  assert_true(after_nested_rejected)
}

///|
async fn run_same_tx_auto_erase_and_blob_lifecycle_suite(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let user_ent = @core.Entity::new("AeUser", properties=[
    @core.Property::string(
      "email",
      sensitivity=@core.FieldSensitivity::Pii(
        subject_kind="AeUser",
        subject_key_path="id",
      ),
    ),
    @core.Property::string(
      "avatar_blob",
      nullable=true,
      sensitivity=@core.FieldSensitivity::Pii(
        subject_kind="AeUser",
        subject_key_path="id",
      ),
      storage_mode=@core.StorageMode::ExternalBlobRef(max_inline_bytes=8),
    ),
  ])
  let deletion_log_ent = @core.Entity::new("AeDeletionLog", properties=[
    @core.Property::string("note"),
  ])

  let prior_action_inter = @core.Interaction::public(
    name="AePriorAction",
    action=@core.Action::new("AePriorAction", kind=@core.ActionKind::Create),
    idempotency=Some(
      @core.IdempotencySpec::new(
        "payload.idem_key",
        scope=@core.IdempotencyScope::CustomScope("ae_prior"),
      ),
    ),
  )
  let delete_account_decl = @core.Interaction::public(
    name="AeDeleteAccountDecl",
    action=@core.Action::new(
      "AeDeleteAccountDecl",
      kind=@core.ActionKind::Delete,
    ),
    persistence=@core.EventPersistence::TransactionalAudit(
      capture_result_ids=true,
      retention_ttl_ms=None,
    ),
    idempotency=Some(
      @core.IdempotencySpec::new(
        "payload.idem_key",
        scope=@core.IdempotencyScope::CustomScope("ae_del"),
      ),
    ),
    auto_erase_subject=Some(
      @core.AutoEraseSubjectSpec::new(
        subject_kind="AeUser",
        subject_id_path="user_id",
        mode=@core.AutoEraseMode::Erase,
      ),
    ),
  )
  let delete_account_imp = @core.Interaction::public(
    name="AeDeleteAccountImp",
    action=@core.Action::new(
      "AeDeleteAccountImp",
      kind=@core.ActionKind::Delete,
    ),
  )
  let pseudo_account_decl = @core.Interaction::public(
    name="AePseudoAccountDecl",
    action=@core.Action::new(
      "AePseudoAccountDecl",
      kind=@core.ActionKind::Update,
    ),
    auto_erase_subject=Some(
      @core.AutoEraseSubjectSpec::new(
        subject_kind="AeUser",
        subject_id_path="payload.target_uid",
        mode=@core.AutoEraseMode::Pseudonymize("[ANON_V21]"),
      ),
    ),
  )

  let schema = @core.Schema::compile([
    @core.SchemaModule::new("ae_mod", entities=[user_ent, deletion_log_ent], interactions=[
      prior_action_inter, delete_account_decl, delete_account_imp, pseudo_account_decl,
    ]),
  ])
  let blob_store = @storage.InMemoryBlobStore::new()
  let clock = @runtime.ManualClock::new(initial_ms=20000L)
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    @kernel.Cap::mint(),
    clock~,
    blob_store=Some(blob_store),
  )
  let bc_hook : CountingBeforeCommitHook = {
    before_commit_calls: 0,
    last_event_count: 0,
    blob_alive_during_before_commit: false,
    blob_store: Some(blob_store),
    probe_blob_uri: None,
  }
  let erase_hook : ControllableErasureHook = {
    calls: 0,
    should_fail: false,
    blob_alive_during_hook: false,
    blob_store: Some(blob_store),
  }
  ctrl.register_hook(bc_hook)
  ctrl.register_pii_erasure_hook(erase_hook)
  ctrl.setup()

  ctrl.register_action("AePriorAction", fn(_wctx, _ictx) { () })
  ctrl.register_action("AeDeleteAccountDecl", async fn(wctx, ictx) {
    let note = match ictx.payload.get("note") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => "account-closed"
    }
    let _ = wctx.create_fact(
      "AeDeletionLog",
      Map([("note", @driver.SqlValue::Text(note))]),
    )
  })
  ctrl.register_action("AeDeleteAccountImp", async fn(wctx, ictx) {
    let uid = ictx.payload.get("uid").unwrap().as_text().unwrap()
    let _ = wctx.create_fact(
      "AeDeletionLog",
      Map([("note", @driver.SqlValue::Text("imp:" + uid))]),
    )
    wctx.schedule_erase_subject("AeUser", uid, @runtime.PiiErasureMode::Erase)
  })
  ctrl.register_action("AePseudoAccountDecl", async fn(wctx, _ictx) {
    let _ = wctx.create_fact(
      "AeDeletionLog",
      Map([("note", @driver.SqlValue::Text("pseudo-log"))]),
    )
  })

  // Helper to create user with offloaded blob and return blob URI
  let create_user_with_blob = async fn(
    uid : String,
    payload : String,
  ) -> String {
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "AeUser",
        Map([
          ("id", @driver.SqlValue::Text(uid)),
          ("email", @driver.SqlValue::Text(uid + "@example.com")),
          ("avatar_blob", @driver.SqlValue::Text(payload)),
        ]),
      )
    let raw_row = ctrl
      .storage(@kernel.Cap::mint())
      .find_one(
        driver,
        "AeUser",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(uid)),
      )
      .unwrap()
    let blob_text = raw_row.get("avatar_blob").unwrap().as_text().unwrap()
    @storage.ExternalBlobDescriptor::parse(blob_text).unwrap().uri
  }

  // --- 1. Declarative auto_erase_subject: atomic commit, event & idempotency preservation,
  //        single before_commit, and strictly post-commit blob deletion ---
  let uri1 = create_user_with_blob(
    "u_ae_1", "large-avatar-payload-for-user-u_ae_1",
  )
  assert_true(@storage.ExternalBlobStore::get(blob_store, uri1) is Some(_))

  // Create a prior interaction event & idempotency row mentioning u_ae_1
  let prior_res = ctrl.dispatch(
    "AePriorAction",
    @runtime.InteractionContext::new(
      user_id=Some("u_ae_1"),
      payload=Map([("idem_key", @driver.SqlValue::Text("prior:u_ae_1"))]),
    ),
  )
  assert_true(prior_res.event_id.length() > 0)

  // Reset counters and arm probe URI
  bc_hook.before_commit_calls = 0
  bc_hook.blob_alive_during_before_commit = false
  erase_hook.calls = 0
  erase_hook.blob_alive_during_hook = false
  let bc_probe_hook : CountingBeforeCommitHook = {
    before_commit_calls: 0,
    last_event_count: 0,
    blob_alive_during_before_commit: false,
    blob_store: Some(blob_store),
    probe_blob_uri: Some(uri1),
  }
  ctrl.register_hook(bc_probe_hook)

  let del_ctx = @runtime.InteractionContext::new(
    user_id=Some("u_ae_1"),
    payload=Map([
      ("idem_key", @driver.SqlValue::Text("del:u_ae_1")),
      ("note", @driver.SqlValue::Text("closed-u1")),
    ]),
  )
  let del_res = ctrl.dispatch("AeDeleteAccountDecl", del_ctx)
  assert_eq(del_res.outcome, Some(@runtime.DispatchOutcome::Applied))
  assert_true(del_res.event_id.length() > 0)
  // Single before_commit call (NOT called twice!) with merged events
  assert_eq(bc_probe_hook.before_commit_calls, 1)
  assert_true(bc_probe_hook.last_event_count >= 3)
  // Blob was STILL alive during PiiErasureHook AND before_commit (before SQL COMMIT),
  // and deleted strictly AFTER COMMIT!
  assert_true(erase_hook.blob_alive_during_hook)
  assert_true(bc_probe_hook.blob_alive_during_before_commit)
  assert_true(@storage.ExternalBlobStore::get(blob_store, uri1) is None)
  // Business write & erasure both committed atomically
  assert_true(
    ctrl.find_one(
      "AeUser",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("u_ae_1")),
    )
    is None,
  )
  assert_eq(
    ctrl
    .find_records(
      "AeDeletionLog",
      match_exp=@storage.MatchExp::Eq(
        "note",
        @driver.SqlValue::Text("closed-u1"),
      ),
    )
    .length(),
    1,
  )
  // Prior _InteractionEvent_ erased, but in-flight _InteractionEvent_ PRESERVED with result_ids_json!
  assert_true(
    ctrl.find_one(
      @core.interaction_event_entity_name,
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(prior_res.event_id)),
    )
    is None,
  )
  let cur_ev_row = ctrl
    .find_one(
      @core.interaction_event_entity_name,
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(del_res.event_id)),
    )
    .unwrap()
  let rids_json = cur_ev_row.get("result_ids_json").unwrap().as_text().unwrap()
  assert_true(rids_json.contains("u_ae_1"))
  // Replay with same idempotency key returns Replayed (in-flight idempotency row was preserved!)
  let replay_res = ctrl.dispatch("AeDeleteAccountDecl", del_ctx)
  assert_eq(replay_res.outcome, Some(@runtime.DispatchOutcome::Replayed))
  assert_eq(replay_res.event_id, del_res.event_id)
  assert_eq(
    ctrl
    .find_records(
      "AeDeletionLog",
      match_exp=@storage.MatchExp::Eq(
        "note",
        @driver.SqlValue::Text("closed-u1"),
      ),
    )
    .length(),
    1,
  )

  // --- 2. Atomicity & rollback negative control: PiiErasureHook fails -> action write AND
  //        erasure BOTH roll back, and external blob remains intact! ---
  let uri2 = create_user_with_blob(
    "u_ae_2", "large-avatar-payload-for-user-u_ae_2",
  )
  erase_hook.should_fail = true
  let mut hook_failed = false
  try {
    let _ = ctrl.dispatch(
      "AeDeleteAccountDecl",
      @runtime.InteractionContext::new(
        user_id=Some("u_ae_2"),
        payload=Map([
          ("idem_key", @driver.SqlValue::Text("del:u_ae_2")),
          ("note", @driver.SqlValue::Text("must-rollback-u2")),
        ]),
      ),
    )
  } catch {
    @runtime.RuntimeError::ActionFailed(..) => hook_failed = true
    err =>
      abort("unexpected rollback error: " + Debug::to_repr(err).to_string())
  }
  assert_true(hook_failed)
  erase_hook.should_fail = false
  // User, deletion log, and external blob all rolled back / untouched!
  assert_true(
    ctrl.find_one(
      "AeUser",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("u_ae_2")),
    )
    is Some(_),
  )
  assert_eq(
    ctrl
    .find_records(
      "AeDeletionLog",
      match_exp=@storage.MatchExp::Eq(
        "note",
        @driver.SqlValue::Text("must-rollback-u2"),
      ),
    )
    .length(),
    0,
  )
  assert_true(@storage.ExternalBlobStore::get(blob_store, uri2) is Some(_))

  // --- 3. Missing subject_id_path fails closed and rolls back ---
  let mut missing_sid_err = false
  try {
    let _ = ctrl.dispatch(
      "AeDeleteAccountDecl",
      @runtime.InteractionContext::new(
        user_id=None,
        payload=Map([
          ("idem_key", @driver.SqlValue::Text("del:missing")),
          ("note", @driver.SqlValue::Text("must-rollback-missing")),
        ]),
      ),
    )
  } catch {
    @runtime.RuntimeError::InvalidPayload(..) => missing_sid_err = true
    err =>
      abort("unexpected missing sid err: " + Debug::to_repr(err).to_string())
  }
  assert_true(missing_sid_err)
  assert_eq(
    ctrl
    .find_records(
      "AeDeletionLog",
      match_exp=@storage.MatchExp::Eq(
        "note",
        @driver.SqlValue::Text("must-rollback-missing"),
      ),
    )
    .length(),
    0,
  )

  // --- 4. Declarative Pseudonymize mode ---
  let uri3 = create_user_with_blob(
    "u_ae_3", "large-avatar-payload-for-user-u_ae_3",
  )
  let _ = ctrl.dispatch(
    "AePseudoAccountDecl",
    @runtime.InteractionContext::new(
      payload=Map([("target_uid", @driver.SqlValue::Text("u_ae_3"))]),
    ),
  )
  let pseudo_user = ctrl
    .find_one(
      "AeUser",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("u_ae_3")),
    )
    .unwrap()
  assert_eq(
    pseudo_user.get("email"),
    Some(@driver.SqlValue::Text("[ANON_V21]")),
  )
  assert_true(@storage.ExternalBlobStore::get(blob_store, uri3) is None)

  // --- 5. BusinessTransactionScope strict post-commit Blob lifecycle ---
  // 5a: `with_savepoint` rollback -> blob MUST NOT be deleted even when outer BT commits!
  let uri_sp = create_user_with_blob(
    "u_bt_sp", "large-avatar-payload-for-bt-savepoint",
  )
  let uri_keep = create_user_with_blob(
    "u_bt_commit", "large-avatar-payload-for-bt-commit",
  )
  let mut blob_alive_mid_bt = false
  let _ = ctrl.run_in_business_transaction(
    @runtime.BusinessTransactionOptions::new(name="bt_sp_and_commit"),
    async fn(bt) {
      let mut sp_caught = false
      try {
        let _ : Unit = bt.with_savepoint(async fn(inner) {
          let _ = inner.dispatch(
            "AeDeleteAccountImp",
            @runtime.InteractionContext::new(
              payload=Map([("uid", @driver.SqlValue::Text("u_bt_sp"))]),
            ),
          )
          raise @runtime.RuntimeError::ActionFailed(
            interaction="sp_abort",
            message="abort inner savepoint",
          )
        })
      } catch {
        @runtime.RuntimeError::ActionFailed(..) => sp_caught = true
        err => raise err
      }
      assert_true(sp_caught)
      // Now erase u_bt_commit in outer BT; its blob MUST stay alive until outer COMMIT!
      let _ = bt.dispatch(
        "AeDeleteAccountImp",
        @runtime.InteractionContext::new(
          payload=Map([("uid", @driver.SqlValue::Text("u_bt_commit"))]),
        ),
      )
      blob_alive_mid_bt = (@storage.ExternalBlobStore::get(blob_store, uri_keep) catch {
          _ => None
        })
        is Some(_)
    },
  )
  assert_true(blob_alive_mid_bt)
  // Rolled-back savepoint user & blob intact; committed user & blob erased/deleted!
  assert_true(
    ctrl.find_one(
      "AeUser",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("u_bt_sp")),
    )
    is Some(_),
  )
  assert_true(@storage.ExternalBlobStore::get(blob_store, uri_sp) is Some(_))
  assert_true(
    ctrl.find_one(
      "AeUser",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("u_bt_commit")),
    )
    is None,
  )
  assert_true(@storage.ExternalBlobStore::get(blob_store, uri_keep) is None)

  // 5b: `Continue` soft failure in BT -> blob MUST NOT be deleted!
  let uri_cont = create_user_with_blob(
    "u_bt_cont", "large-avatar-payload-for-bt-continue",
  )
  erase_hook.should_fail = true
  let _ = ctrl.run_in_business_transaction(
    @runtime.BusinessTransactionOptions::new(
      name="bt_continue_soft_fail",
      on_dispatch_error=@runtime.BusinessTransactionOnDispatchError::Continue,
    ),
    async fn(bt) {
      let soft_res = bt.dispatch(
        "AeDeleteAccountImp",
        @runtime.InteractionContext::new(
          payload=Map([("uid", @driver.SqlValue::Text("u_bt_cont"))]),
        ),
      )
      assert_true(soft_res.error is Some(_))
    },
  )
  erase_hook.should_fail = false
  assert_true(
    ctrl.find_one(
      "AeUser",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("u_bt_cont")),
    )
    is Some(_),
  )
  assert_true(@storage.ExternalBlobStore::get(blob_store, uri_cont) is Some(_))

  // 5c: Outer BT rollback after successful inner dispatch -> DB rows & blob MUST stay intact!
  let uri_outer_rb = create_user_with_blob(
    "u_bt_outer_rb", "large-avatar-payload-for-bt-outer-rb",
  )
  let mut outer_rb_caught = false
  try {
    let _ : @runtime.BusinessTransactionResult[Unit] = ctrl.run_in_business_transaction(
      @runtime.BusinessTransactionOptions::new(name="bt_outer_rb"),
      async fn(bt) {
        let _ = bt.dispatch(
          "AeDeleteAccountImp",
          @runtime.InteractionContext::new(
            payload=Map([("uid", @driver.SqlValue::Text("u_bt_outer_rb"))]),
          ),
        )
        raise @runtime.RuntimeError::ActionFailed(
          interaction="bt_outer_rb",
          message="abort outer bt",
        )
      },
    )
  } catch {
    @runtime.RuntimeError::ActionFailed(..) => outer_rb_caught = true
    err => abort("unexpected outer rb err: " + Debug::to_repr(err).to_string())
  }
  assert_true(outer_rb_caught)
  assert_true(
    ctrl.find_one(
      "AeUser",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("u_bt_outer_rb")),
    )
    is Some(_),
  )
  assert_true(
    @storage.ExternalBlobStore::get(blob_store, uri_outer_rb) is Some(_),
  )
}

///|
async fn run_internal_visibility_suite(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let job_ent = @core.Entity::new("IntJob", properties=[
    @core.Property::string("title"),
    @core.Property::string("status", nullable=true),
    @core.Property::string("result_note", nullable=true),
    @core.Property::int(
      "attempt_fence",
      default_value=Some(@core.DefaultValueSpec::literal(Json::number(0.0))),
    ),
  ])
  let ep = @core.ExternalProcessSpec::new(
    name="int_job_ep",
    host_entity="IntJob",
    attempt_fence_property="attempt_fence",
    outbox_topic="int.job.topic",
    state_property=Some("status"),
    trigger_state=Some("running"),
    on_completed=[
      @core.FieldPatchSpec::new(
        property="status",
        expr=@core.FieldPatchExpr::literal(Json::string("done")),
      ),
      @core.FieldPatchSpec::new(
        property="result_note",
        expr=@core.FieldPatchExpr::OutcomePath("note"),
      ),
    ],
    co_owned_properties=["result_note"],
  )
  let internal_write = @core.Interaction::internal(
    name="InternalWriteJob",
    action=@core.Action::new("InternalWriteJob", kind=@core.ActionKind::Update),
    data=Some(@core.Data::new("IntJob")),
  )
  let internal_get = @core.Interaction::internal(
    name="InternalReadJobs",
    action=@core.Action::new("InternalReadJobs", kind=@core.ActionKind::Get),
    data=Some(@core.Data::new("IntJob")),
    persistence=@core.EventPersistence::Auto,
  )
  let internal_guarded = @core.Interaction::internal(
    name="InternalGuardedWrite",
    action=@core.Action::new(
      "InternalGuardedWrite",
      kind=@core.ActionKind::Update,
    ),
    conditions=Some(
      @core.Conditions::single(
        @core.Condition::new(
          "allow_flag",
          handler_name=Some("check_allow_flag"),
          violation_code=Some("INTERNAL_GUARD_BLOCKED"),
        ),
      ),
    ),
  )

  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "internal_vis_mod",
      entities=[job_ent],
      interactions=[internal_write, internal_get, internal_guarded],
      external_processes=[ep],
    ),
  ])
  let ctrl = @runtime.Controller::new(schema, driver, @kernel.Cap::mint())
  let mut allow_flag = false
  ctrl.register_condition("check_allow_flag", fn(_cctx) { allow_flag })
  ctrl.setup()

  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "IntJob",
      Map([
        ("id", @driver.SqlValue::Text("j_int_1")),
        ("title", @driver.SqlValue::Text("initial")),
      ]),
    )

  ctrl.register_action("InternalWriteJob", async fn(wctx, ictx) {
    let guarded = match ictx.payload.get("guarded") {
      Some(@driver.SqlValue::Bool(b)) => b
      _ => true
    }
    let note = match ictx.payload.get("note") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => "updated-by-internal"
    }
    let match_exp = if guarded {
      @storage.MatchExp::And(
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("j_int_1")),
        @storage.MatchExp::Eq("attempt_fence", @driver.SqlValue::Int(0L)),
      )
    } else {
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("j_int_1"))
    }
    let _ = wctx.update_fact(
      "IntJob",
      match_exp,
      Map([("result_note", @driver.SqlValue::Text(note))]),
    )
  })
  ctrl.register_action("InternalGuardedWrite", async fn(wctx, _ictx) {
    let _ = wctx.update_fact(
      "IntJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("j_int_1")),
      Map([("title", @driver.SqlValue::Text("guarded-ok"))]),
    )
  })

  // 1. External dispatch to Internal write interaction -> Fail-Closed AdmissionDenied(403)
  let mut ext_write_denied = false
  try {
    let _ = ctrl.dispatch(
      "InternalWriteJob",
      @runtime.InteractionContext::new(),
    )
  } catch {
    @runtime.RuntimeError::AdmissionDenied(
      interaction~,
      code~,
      status_hint~,
      ..
    ) => {
      assert_eq(interaction, "InternalWriteJob")
      assert_eq(code, Some("INTERNAL_INTERACTION_FORBIDDEN"))
      assert_eq(status_hint, Some(403))
      ext_write_denied = true
    }
    err => abort("unexpected ext write err: " + Debug::to_repr(err).to_string())
  }
  assert_true(ext_write_denied)
  // Zero _InteractionEvent_ rows written on fail-closed reject
  assert_eq(ctrl.count(@core.interaction_event_entity_name), 0L)

  // 2. External dispatch to Internal ReadOnlyQuery Get interaction -> Fail-Closed AdmissionDenied(403)
  let mut ext_get_denied = false
  try {
    let _ = ctrl.dispatch(
      "InternalReadJobs",
      @runtime.InteractionContext::new(),
    )
  } catch {
    @runtime.RuntimeError::AdmissionDenied(
      interaction~,
      code~,
      status_hint~,
      ..
    ) => {
      assert_eq(interaction, "InternalReadJobs")
      assert_eq(code, Some("INTERNAL_INTERACTION_FORBIDDEN"))
      assert_eq(status_hint, Some(403))
      ext_get_denied = true
    }
    err => abort("unexpected ext get err: " + Debug::to_repr(err).to_string())
  }
  assert_true(ext_get_denied)

  // 3. External BusinessTransactionScope::dispatch without credential -> Fail-Closed AdmissionDenied(403)
  let mut bt_ext_denied = false
  try {
    let _ = ctrl.run_in_business_transaction(
      @runtime.BusinessTransactionOptions::new(name="bt_int_deny"),
      async fn(bt) {
        let _ = bt.dispatch(
          "InternalWriteJob",
          @runtime.InteractionContext::new(),
        )
      },
    )
  } catch {
    @runtime.RuntimeError::AdmissionDenied(code~, status_hint~, ..) => {
      assert_eq(code, Some("INTERNAL_INTERACTION_FORBIDDEN"))
      assert_eq(status_hint, Some(403))
      bt_ext_denied = true
    }
    err => abort("unexpected bt ext err: " + Debug::to_repr(err).to_string())
  }
  assert_true(bt_ext_denied)

  // 4. Authorized dispatch_internal -> succeeds (including guarded co_owned_property write!)
  let ok_write = ctrl.dispatch_internal(
    "InternalWriteJob",
    @runtime.InteractionContext::new(
      payload=Map([
        ("guarded", @driver.SqlValue::Bool(true)),
        ("note", @driver.SqlValue::Text("guarded-coowned")),
      ]),
    ),
    credential=@runtime.InternalDispatchCredential::system("system:test"),
  )
  assert_true(ok_write.event_id.length() > 0)
  let loaded = ctrl
    .find_one(
      "IntJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("j_int_1")),
    )
    .unwrap()
  assert_eq(
    loaded.get("result_note"),
    Some(@driver.SqlValue::Text("guarded-coowned")),
  )

  // 4b. Negative control: unguarded co_owned_property write inside Internal interaction STILL forbidden!
  let mut unguarded_forbidden = false
  try {
    let _ = ctrl.dispatch_internal(
      "InternalWriteJob",
      @runtime.InteractionContext::new(
        payload=Map([
          ("guarded", @driver.SqlValue::Bool(false)),
          ("note", @driver.SqlValue::Text("unguarded")),
        ]),
      ),
    )
  } catch {
    @runtime.RuntimeError::DerivedFieldWriteForbidden(entity~, field~) => {
      assert_eq(entity, "IntJob")
      assert_eq(field, "result_note")
      unguarded_forbidden = true
    }
    err => abort("unexpected unguarded err: " + Debug::to_repr(err).to_string())
  }
  assert_true(unguarded_forbidden)

  // 5. Authorized ReadOnlyQuery Get interaction -> succeeds!
  let ok_get = ctrl.dispatch_internal(
    "InternalReadJobs",
    @runtime.InteractionContext::new(),
  )
  assert_true(ok_get.read_only)
  assert_eq(ok_get.data.length(), 1)

  // 6. Authorized BusinessTransactionScope::dispatch_internal -> succeeds!
  let _ = ctrl.run_in_business_transaction(
    @runtime.BusinessTransactionOptions::new(name="bt_int_allow"),
    async fn(bt) {
      let r = bt.dispatch_internal(
        "InternalWriteJob",
        @runtime.InteractionContext::new(
          payload=Map([
            ("guarded", @driver.SqlValue::Bool(true)),
            ("note", @driver.SqlValue::Text("from-bt-internal")),
          ]),
        ),
      )
      assert_true(r.event_id.length() > 0)
    },
  )
  assert_eq(
    ctrl
    .find_one(
      "IntJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("j_int_1")),
    )
    .unwrap()
    .get("result_note"),
    Some(@driver.SqlValue::Text("from-bt-internal")),
  )

  // 7. Internal interaction with optional condition: denied when false, allowed when true!
  let mut cond_denied = false
  try {
    let _ = ctrl.dispatch_internal(
      "InternalGuardedWrite",
      @runtime.InteractionContext::new(),
    )
  } catch {
    @runtime.RuntimeError::AdmissionDenied(code~, ..) => {
      assert_eq(code, Some("INTERNAL_GUARD_BLOCKED"))
      cond_denied = true
    }
    err => abort("unexpected cond deny err: " + Debug::to_repr(err).to_string())
  }
  assert_true(cond_denied)

  allow_flag = true
  let _ = ctrl.dispatch_internal(
    "InternalGuardedWrite",
    @runtime.InteractionContext::new(),
  )
  assert_eq(
    ctrl
    .find_one(
      "IntJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("j_int_1")),
    )
    .unwrap()
    .get("title"),
    Some(@driver.SqlValue::Text("guarded-ok")),
  )
}

///|
async test "PostCommitContext stack-scoped borrow (dispatch, dispatch_event_source, erase_subject, depth guard, NestedDispatch redline) on SQLite and PostgreSQL" {
  let s_drv = @driver.SqliteDriver::open_memory()
  run_post_commit_borrow_suite(s_drv)
  @driver.DatabaseDriver::close(s_drv)

  @driver.with_isolated_pg_db("v21_post_commit_borrow", async fn(p_drv) {
    run_post_commit_borrow_suite(p_drv)
  })
}

///|
async test "Same-transaction tail-phase auto erase_subject and strict post-commit ExternalBlob reclamation (dispatch & BusinessTransactionScope) on SQLite and PostgreSQL" {
  let s_drv = @driver.SqliteDriver::open_memory()
  run_same_tx_auto_erase_and_blob_lifecycle_suite(s_drv)
  @driver.DatabaseDriver::close(s_drv)

  @driver.with_isolated_pg_db("v21_auto_erase_blob", async fn(p_drv) {
    run_same_tx_auto_erase_and_blob_lifecycle_suite(p_drv)
  })
}

///|
async test "InteractionVisibility::Internal Fail-Closed gate, credentialed dispatch, optional conditions, and co_owned guard on SQLite and PostgreSQL" {
  let s_drv = @driver.SqliteDriver::open_memory()
  run_internal_visibility_suite(s_drv)
  @driver.DatabaseDriver::close(s_drv)

  @driver.with_isolated_pg_db("v21_internal_vis", async fn(p_drv) {
    run_internal_visibility_suite(p_drv)
  })
}
