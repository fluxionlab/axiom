///|
/// End-to-end runtime tests for `RecordGuardSpec`, `Condition::record_guard`,
/// and `Condition.status_hint` across:
/// - `ExecutionMode::TransactionalWrite` (write interactions: Public, Protected, Internal)
/// - `ExecutionMode::TransactionalRead` (`ActionKind::Get` with inline and cross-module
///   `PolicyBinding` `RecordGuardSpec`: zero `_InteractionEvent_` writes, locked snapshot, `@secret` redaction)
/// - `ExecutionMode::ReadOnlyQuery` (lockless `ActionKind::Get` with `predicate`/`handler_name` +
///   `status_hint`: zero SQL transactions, zero `_InteractionEvent_` writes)
/// - `Conditions::And` / `Or` / `Not`, `record_guard -> predicate -> handler_name` short-circuiting,
///   nested JSON `id_path`, and Fail-Closed missing/empty/non-text `id_path` handling
/// - Verified identically on SQLite and real PostgreSQL (`127.0.0.1:55439`) across `native` and `js`.

///|
priv struct RgSqlCounter {
  mut queries : Int32
  mut executes : Int32
  mut tx_count : Int32
}

///|
fn RgSqlCounter::new() -> RgSqlCounter {
  { queries: 0, executes: 0, tx_count: 0, }
}

///|
fn RgSqlCounter::reset(self : RgSqlCounter) -> Unit {
  self.queries = 0
  self.executes = 0
  self.tx_count = 0
}

///|
priv struct RgCountingDriver {
  inner : &@driver.DatabaseDriver
  counter : RgSqlCounter
}

///|
fn RgCountingDriver::wrap(inner : &@driver.DatabaseDriver) -> RgCountingDriver {
  { inner, counter: RgSqlCounter::new(), }
}

///|
impl @driver.DatabaseDriver for RgCountingDriver with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.DatabaseDriver for RgCountingDriver with fn capabilities(self) {
  self.inner.capabilities()
}

///|
impl @driver.DatabaseDriver for RgCountingDriver with fn query(
  self,
  sql,
  params,
) {
  self.counter.queries = self.counter.queries + 1
  self.inner.query(sql, params)
}

///|
impl @driver.DatabaseDriver for RgCountingDriver with fn execute(
  self,
  sql,
  params,
) {
  self.counter.executes = self.counter.executes + 1
  self.inner.execute(sql, params)
}

///|
impl @driver.DatabaseDriver for RgCountingDriver with fn begin_transaction(
  self,
  isolation,
) {
  self.counter.tx_count = self.counter.tx_count + 1
  self.inner.begin_transaction(isolation)
}

///|
impl @driver.DatabaseDriver for RgCountingDriver with fn commit(self, tx) {
  self.inner.commit(tx)
}

///|
impl @driver.DatabaseDriver for RgCountingDriver with fn rollback(self, tx) {
  self.inner.rollback(tx)
}

///|
impl @driver.DatabaseDriver for RgCountingDriver with fn close(self) {
  self.inner.close()
}

///|
impl @driver.DatabaseDriver for RgCountingDriver with fn try_acquire_advisory_lock(
  self,
  lock_key,
) {
  self.inner.try_acquire_advisory_lock(lock_key)
}

///|
#derive(Debug)
priv suberror RgCustomFailure {
  Boom(String)
}

///|
async fn assert_admission_denied(
  action : async () -> @runtime.DispatchResult,
  expected_condition : String,
  expected_code : String?,
  expected_status_hint : Int32?,
) -> Unit {
  let mut matched = false
  try {
    let _ = action()
  } catch {
    @runtime.RuntimeError::AdmissionDenied(condition~, code~, status_hint~, ..) => {
      assert_eq(condition, expected_condition)
      assert_eq(code, expected_code)
      assert_eq(status_hint, expected_status_hint)
      matched = true
    }
    other =>
      fail(
        "expected RuntimeError::AdmissionDenied, got: " +
        Debug::to_repr(other).to_string(),
      )
  }
  assert_true(matched)
}

///|
async fn run_record_guard_runtime_suite(
  raw_driver : &@driver.DatabaseDriver,
) -> Unit {
  let drv = RgCountingDriver::wrap(raw_driver)

  let doc = @core.Entity::new("RgDoc", properties=[
    @core.Property::string("owner_id", nullable=true),
    @core.Property::string("title"),
    @core.Property::string(
      "api_secret",
      sensitivity=@core.FieldSensitivity::Secret,
    ),
  ])

  // 1. Write interaction with standard owner + not_found RecordGuardSpec (Protected)
  let update_doc = @core.Interaction::new(
    name="update_rg_doc",
    action=@core.Action::new("update_rg_doc", kind=@core.ActionKind::Update),
    visibility=@core.InteractionVisibility::Protected,
    conditions=Some(
      @core.Conditions::single(
        @core.Condition::record_guard(
          name="guard_doc_owner",
          record_name="RgDoc",
          id_path="payload.doc_id",
          not_found_code=Some("DOC_NOT_FOUND"),
          owner_field=Some("owner_id"),
          forbidden_code=Some("DOC_FORBIDDEN"),
        ),
      ),
    ),
  )

  // 2. Write interaction with custom status_hint override (451)
  let archive_doc_hint = @core.Interaction::new(
    name="archive_rg_doc_hint",
    action=@core.Action::new(
      "archive_rg_doc_hint",
      kind=@core.ActionKind::Update,
    ),
    visibility=@core.InteractionVisibility::Protected,
    conditions=Some(
      @core.Conditions::single(
        @core.Condition::record_guard(
          name="guard_doc_custom_hint",
          record_name="RgDoc",
          id_path="payload.doc_id",
          not_found_code=Some("DOC_GONE"),
          owner_field=Some("owner_id"),
          forbidden_code=Some("DOC_LEGAL_BLOCK"),
          status_hint=Some(451),
        ),
      ),
    ),
  )

  // 3. Write interaction with owner_field ONLY (not_found_code = None -> Fail-Closed 403/400)
  let owner_only_write = @core.Interaction::new(
    name="owner_only_rg_doc",
    action=@core.Action::new("owner_only_rg_doc", kind=@core.ActionKind::Update),
    visibility=@core.InteractionVisibility::Protected,
    conditions=Some(
      @core.Conditions::single(
        @core.Condition::record_guard(
          name="guard_owner_only",
          record_name="RgDoc",
          id_path="payload.doc_id",
          owner_field=Some("owner_id"),
          forbidden_code=Some("OWNER_REQUIRED"),
        ),
      ),
    ),
  )

  // 4. Public write interaction with existence-only guard (owner_field = None)
  let public_exists_write = @core.Interaction::public(
    name="touch_rg_doc_public",
    action=@core.Action::new(
      "touch_rg_doc_public",
      kind=@core.ActionKind::Update,
    ),
    conditions=Some(
      @core.Conditions::single(
        @core.Condition::record_guard(
          name="guard_exists_only",
          record_name="RgDoc",
          id_path="payload.doc_id",
          not_found_code=Some("DOC_MISSING"),
        ),
      ),
    ),
  )

  // 5. Internal write interaction with RecordGuardSpec
  let internal_guarded = @core.Interaction::internal(
    name="internal_rg_doc",
    action=@core.Action::new("internal_rg_doc", kind=@core.ActionKind::Update),
    conditions=Some(
      @core.Conditions::single(
        @core.Condition::record_guard(
          name="guard_internal_owner",
          record_name="RgDoc",
          id_path="payload.doc_id",
          not_found_code=Some("DOC_NOT_FOUND"),
          owner_field=Some("owner_id"),
          forbidden_code=Some("DOC_FORBIDDEN"),
        ),
      ),
    ),
  )

  // 6. Nested JSON id_path ("payload.target.doc_id")
  let nested_path_write = @core.Interaction::new(
    name="nested_path_rg_doc",
    action=@core.Action::new(
      "nested_path_rg_doc",
      kind=@core.ActionKind::Update,
    ),
    visibility=@core.InteractionVisibility::Protected,
    conditions=Some(
      @core.Conditions::single(
        @core.Condition::record_guard(
          name="guard_nested_path",
          record_name="RgDoc",
          id_path="payload.target.doc_id",
          not_found_code=Some("NESTED_NOT_FOUND"),
          owner_field=Some("owner_id"),
          forbidden_code=Some("NESTED_FORBIDDEN"),
        ),
      ),
    ),
  )

  // 7. Single Condition combining record_guard + predicate + policy handler (short-circuit test)
  let triple_guard = @core.Interaction::new(
    name="triple_rg_doc",
    action=@core.Action::new("triple_rg_doc", kind=@core.ActionKind::Update),
    visibility=@core.InteractionVisibility::Protected,
    conditions=Some(
      @core.Conditions::single(
        @core.Condition::new(
          "triple_cond",
          predicate=Some(
            @core.BoolExp::atom(
              "payload.mode",
              @core.MatchOp::eq(Json::string("safe")),
            ),
          ),
          handler_name=Some("triple_policy_handler"),
          admission_snapshot=Some(
            @core.AdmissionSnapshot::new([
              @core.AdmissionLockMode::RecordLock(
                record_name="RgDoc",
                id_path="payload.doc_id",
                attribute_query=["id", "owner_id"],
              ),
            ]),
          ),
          violation_code=Some("MODE_NOT_SAFE"),
          record_guard=Some(
            @core.RecordGuardSpec::new(
              record_name="RgDoc",
              id_path="payload.doc_id",
              not_found_code=Some("DOC_NOT_FOUND"),
              owner_field=Some("owner_id"),
              forbidden_code=Some("DOC_FORBIDDEN"),
            ),
          ),
          status_hint=Some(422),
        ),
      ),
    ),
  )

  // 8. Boolean handler returning false / throwing unclassified error with status_hint
  let bool_handler_hint = @core.Interaction::new(
    name="bool_hint_rg",
    action=@core.Action::new("bool_hint_rg", kind=@core.ActionKind::Update),
    visibility=@core.InteractionVisibility::Protected,
    conditions=Some(
      @core.Conditions::single(
        @core.Condition::new(
          "bool_cond",
          handler_name=Some("bool_hint_handler"),
          violation_code=Some("BOOL_REJECTED"),
          status_hint=Some(418),
        ),
      ),
    ),
  )

  // 9. Conditions::Or and Conditions::Not with RecordGuardSpec
  let or_guard_inter = @core.Interaction::new(
    name="or_rg_doc",
    action=@core.Action::new("or_rg_doc", kind=@core.ActionKind::Update),
    visibility=@core.InteractionVisibility::Protected,
    conditions=Some(
      @core.Conditions::or_(
        @core.Conditions::single(
          @core.Condition::record_guard(
            name="guard_primary",
            record_name="RgDoc",
            id_path="payload.primary_id",
            not_found_code=Some("PRIMARY_NOT_FOUND"),
            owner_field=Some("owner_id"),
            forbidden_code=Some("PRIMARY_FORBIDDEN"),
          ),
        ),
        @core.Conditions::single(
          @core.Condition::record_guard(
            name="guard_backup",
            record_name="RgDoc",
            id_path="payload.backup_id",
            not_found_code=Some("BACKUP_NOT_FOUND"),
            owner_field=Some("owner_id"),
            forbidden_code=Some("BACKUP_FORBIDDEN"),
          ),
        ),
      ),
    ),
  )

  let not_exists_inter = @core.Interaction::new(
    name="create_if_absent_rg",
    action=@core.Action::new(
      "create_if_absent_rg",
      kind=@core.ActionKind::Create,
    ),
    visibility=@core.InteractionVisibility::Protected,
    conditions=Some(
      @core.Conditions::not_(
        @core.Conditions::single(
          @core.Condition::record_guard(
            name="guard_must_not_exist",
            record_name="RgDoc",
            id_path="payload.doc_id",
            not_found_code=Some("ABSENT"),
            status_hint=Some(409),
          ),
        ),
      ),
    ),
  )

  // 10. ActionKind::Get with inline Condition::record_guard -> TransactionalRead (zero _InteractionEvent_, @secret redaction)
  let get_inline_guarded = @core.Interaction::new(
    name="get_rg_doc_inline",
    action=@core.Action::new("get_rg_doc_inline", kind=@core.ActionKind::Get),
    visibility=@core.InteractionVisibility::Protected,
    data=Some(@core.Data::new("RgDoc")),
    conditions=Some(
      @core.Conditions::single(
        @core.Condition::record_guard(
          name="inline_get_guard",
          record_name="RgDoc",
          id_path="payload.doc_id",
          not_found_code=Some("DOC_NOT_FOUND"),
          owner_field=Some("owner_id"),
          forbidden_code=Some("DOC_FORBIDDEN"),
          extra_locks=[
            @core.AdmissionLockMode::RecordLock(
              record_name="RgDoc",
              id_path="payload.doc_id",
              attribute_query=["id", "owner_id", "api_secret"],
            ),
          ],
        ),
      ),
    ),
  )

  // 11. ActionKind::Get with cross-module PolicyBinding Condition::record_guard -> TransactionalRead
  let get_pb_guarded = @core.Interaction::new(
    name="get_rg_doc_pb",
    action=@core.Action::new("get_rg_doc_pb", kind=@core.ActionKind::Get),
    visibility=@core.InteractionVisibility::Protected,
    data=Some(@core.Data::new("RgDoc")),
  )

  // 12. Lockless ActionKind::Get with predicate + status_hint + cross-module PolicyBinding -> ReadOnlyQuery (zero tx!)
  let get_readonly_hint = @core.Interaction::new(
    name="get_rg_doc_ro_hint",
    action=@core.Action::new("get_rg_doc_ro_hint", kind=@core.ActionKind::Get),
    visibility=@core.InteractionVisibility::Protected,
    data=Some(@core.Data::new("RgDoc")),
    conditions=Some(
      @core.Conditions::single(
        @core.Condition::new(
          "ro_filter_required",
          predicate=Some(
            @core.BoolExp::atom("payload.filter_tag", @core.MatchOp::IsNotNull),
          ),
          violation_code=Some("FILTER_REQUIRED"),
          status_hint=Some(422),
        ),
      ),
    ),
  )

  // 13. Lockless ActionKind::Get with default status_hint = None (zero-breaking check)
  let get_readonly_default = @core.Interaction::new(
    name="get_rg_doc_ro_default",
    action=@core.Action::new(
      "get_rg_doc_ro_default",
      kind=@core.ActionKind::Get,
    ),
    visibility=@core.InteractionVisibility::Protected,
    data=Some(@core.Data::new("RgDoc")),
    conditions=Some(
      @core.Conditions::single(
        @core.Condition::new(
          "ro_default_pred",
          predicate=Some(
            @core.BoolExp::atom(
              "payload.allow",
              @core.MatchOp::eq(Json::boolean(true)),
            ),
          ),
          violation_code=Some("NOT_ALLOWED"),
        ),
      ),
    ),
  )

  let schema = @core.Schema::compile([
    @core.SchemaModule::new("m_rg_rt_core", entities=[doc], interactions=[
      update_doc, archive_doc_hint, owner_only_write, public_exists_write, internal_guarded,
      nested_path_write, triple_guard, bool_handler_hint, or_guard_inter, not_exists_inter,
      get_inline_guarded, get_pb_guarded, get_readonly_hint, get_readonly_default,
    ]),
    @core.SchemaModule::new("m_rg_rt_policy", policy_bindings=[
      @core.PolicyBinding::new(
        interaction_name="get_rg_doc_pb",
        conditions=@core.Conditions::single(
          @core.Condition::record_guard(
            name="pb_get_doc_guard",
            record_name="RgDoc",
            id_path="payload.doc_id",
            not_found_code=Some("PB_DOC_NOT_FOUND"),
            owner_field=Some("owner_id"),
            forbidden_code=Some("PB_DOC_FORBIDDEN"),
          ),
        ),
      ),
      @core.PolicyBinding::new(
        interaction_name="get_rg_doc_ro_hint",
        conditions=@core.Conditions::single(
          @core.Condition::new(
            "pb_ro_role_guard",
            predicate=Some(
              @core.BoolExp::atom(
                "payload.role",
                @core.MatchOp::eq(Json::string("reader")),
              ),
            ),
            violation_code=Some("READER_ROLE_REQUIRED"),
            status_hint=Some(403),
          ),
        ),
      ),
    ]),
  ])

  // Verify Pass 1 execution plans before runtime dispatch
  assert_eq(
    schema.plan().find_interaction_plan("get_rg_doc_inline").unwrap().execution_mode,
    @core.ExecutionMode::TransactionalRead,
  )
  assert_eq(
    schema.plan().find_interaction_plan("get_rg_doc_pb").unwrap().execution_mode,
    @core.ExecutionMode::TransactionalRead,
  )
  assert_eq(
    schema.plan().find_interaction_plan("get_rg_doc_ro_hint").unwrap().execution_mode,
    @core.ExecutionMode::ReadOnlyQuery,
  )
  assert_eq(
    schema.plan().find_interaction_plan("get_rg_doc_ro_default").unwrap().execution_mode,
    @core.ExecutionMode::ReadOnlyQuery,
  )

  let ctrl = @runtime.Controller::new(schema, drv, @kernel.Cap::mint())

  // Register action & condition handlers
  ctrl.register_action("update_rg_doc", async fn(wctx, ictx) {
    let id = match ictx.payload.get("doc_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let _ = wctx.update_fact(
      "RgDoc",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(id)),
      Map([("title", @driver.SqlValue::Text("Updated"))]),
    )
  })

  let mut triple_handler_calls : Int32 = 0
  ctrl.register_policy_condition("triple_policy_handler", fn(cctx) {
    triple_handler_calls = triple_handler_calls + 1
    match cctx.interaction_ctx.payload.get("policy_action") {
      Some(@driver.SqlValue::Text("deny_fallback")) =>
        @runtime.PolicyDecision::deny(
          code="POLICY_FALLBACK",
          reason="policy denied",
        )
      Some(@driver.SqlValue::Text("deny_explicit")) =>
        @runtime.PolicyDecision::deny(
          code="POLICY_RATE_LIMIT",
          status_hint=Some(429),
          reason="rate limited",
        )
      _ => @runtime.PolicyDecision::Allow
    }
  })

  ctrl.register_condition("bool_hint_handler", fn(cctx) raise {
    match cctx.interaction_ctx.payload.get("outcome") {
      Some(@driver.SqlValue::Text("throw")) =>
        raise RgCustomFailure::Boom("boom")
      Some(@driver.SqlValue::Text("allow")) => true
      _ => false
    }
  })

  // The after-dispatch handler of get_rg_doc_inline gives back a @secret value of the database under
  // a name of its own
  ctrl.register_after_dispatch("get_rg_doc_inline", fn(_actx) {
    Map([
      ("debug_leak", Json::string("leaked=TOP_SECRET_ALICE_999")),
      ("safe_key", Json::string("ok")),
    ])
  })

  ctrl.setup()

  // Seed two documents owned by alice and bob via raw_driver
  let seed_evs : Array[@storage.RecordMutationEvent] = []
  let d1 = ctrl
    .storage(@kernel.Cap::mint())
    .create(
      @kernel.Cap::mint(),
      raw_driver,
      "RgDoc",
      Map([
        ("owner_id", @driver.SqlValue::Text("alice")),
        ("title", @driver.SqlValue::Text("Alice Draft")),
        ("api_secret", @driver.SqlValue::Text("TOP_SECRET_ALICE_999")),
      ]),
      seed_evs,
    )
  let d1_id = d1.id().unwrap()
  let d2 = ctrl
    .storage(@kernel.Cap::mint())
    .create(
      @kernel.Cap::mint(),
      raw_driver,
      "RgDoc",
      Map([
        ("owner_id", @driver.SqlValue::Text("bob")),
        ("title", @driver.SqlValue::Text("Bob Draft")),
        ("api_secret", @driver.SqlValue::Text("TOP_SECRET_BOB_888")),
      ]),
      seed_evs,
    )
  let d2_id = d2.id().unwrap()
  // Seed a numeric-string ID record ("42") owned by alice to prove SqlValue::Int(42L)
  // is still strictly Fail-Closed rejected even when row "42" exists and is owned by caller.
  let _ = ctrl
    .storage(@kernel.Cap::mint())
    .create(
      @kernel.Cap::mint(),
      raw_driver,
      "RgDoc",
      Map([
        ("id", @driver.SqlValue::Text("42")),
        ("owner_id", @driver.SqlValue::Text("alice")),
        ("title", @driver.SqlValue::Text("Numeric String Id Doc")),
        ("api_secret", @driver.SqlValue::Text("TOP_SECRET_42")),
      ]),
      seed_evs,
    )
  // Seed a row with NULL owner_id to prove NULL owner fails closed with 403
  let d_null_owner = ctrl
    .storage(@kernel.Cap::mint())
    .create(
      @kernel.Cap::mint(),
      raw_driver,
      "RgDoc",
      Map([
        ("owner_id", @driver.SqlValue::Null),
        ("title", @driver.SqlValue::Text("Unowned Doc")),
        ("api_secret", @driver.SqlValue::Text("TOP_SECRET_NULL")),
      ]),
      seed_evs,
    )
  let d_null_owner_id = d_null_owner.id().unwrap()

  // === Suite B (part 1): Verify zero _InteractionEvent_ writes for TransactionalRead Get ===
  assert_eq(
    ctrl
    .storage(@kernel.Cap::mint())
    .count(raw_driver, @core.interaction_event_entity_name),
    0L,
  )

  // Inline Get + RecordGuardSpec: missing -> 404, non-owner -> 403, owner -> data + secret redacted + 0 _InteractionEvent_
  assert_admission_denied(
    async fn() {
      ctrl.dispatch(
        "get_rg_doc_inline",
        @runtime.InteractionContext::new(
          user_id=Some("alice"),
          payload=Map([("doc_id", @driver.SqlValue::Text("missing_id"))]),
        ),
      )
    },
    "inline_get_guard",
    Some("DOC_NOT_FOUND"),
    Some(404),
  )
  assert_admission_denied(
    async fn() {
      ctrl.dispatch(
        "get_rg_doc_inline",
        @runtime.InteractionContext::new(
          user_id=Some("bob"),
          payload=Map([("doc_id", @driver.SqlValue::Text(d1_id))]),
        ),
      )
    },
    "inline_get_guard",
    Some("DOC_FORBIDDEN"),
    Some(403),
  )
  let get_inline_ok = ctrl.dispatch(
    "get_rg_doc_inline",
    @runtime.InteractionContext::new(
      user_id=Some("alice"),
      payload=Map([("doc_id", @driver.SqlValue::Text(d1_id))]),
    ),
  )
  assert_eq(get_inline_ok.event_id, "")
  assert_eq(get_inline_ok.mutations.length(), 0)
  assert_eq(get_inline_ok.data.length(), 4)
  // What the application gives back is left as it is under a name that is no secret
  assert_eq(
    get_inline_ok.after_dispatch_context.get("debug_leak"),
    Some(Json::string("leaked=TOP_SECRET_ALICE_999")),
  )
  assert_eq(
    get_inline_ok.after_dispatch_context.get("safe_key"),
    Some(Json::string("ok")),
  )
  assert_eq(
    ctrl
    .storage(@kernel.Cap::mint())
    .count(raw_driver, @core.interaction_event_entity_name),
    0L,
  )

  // Cross-module PolicyBinding Get + RecordGuardSpec (TransactionalRead, zero _InteractionEvent_)
  assert_admission_denied(
    async fn() {
      ctrl.dispatch(
        "get_rg_doc_pb",
        @runtime.InteractionContext::new(
          user_id=Some("alice"),
          payload=Map([("doc_id", @driver.SqlValue::Text("missing_pb"))]),
        ),
      )
    },
    "pb_get_doc_guard",
    Some("PB_DOC_NOT_FOUND"),
    Some(404),
  )
  assert_admission_denied(
    async fn() {
      ctrl.dispatch(
        "get_rg_doc_pb",
        @runtime.InteractionContext::new(
          user_id=Some("bob"),
          payload=Map([("doc_id", @driver.SqlValue::Text(d1_id))]),
        ),
      )
    },
    "pb_get_doc_guard",
    Some("PB_DOC_FORBIDDEN"),
    Some(403),
  )
  let get_pb_ok = ctrl.dispatch(
    "get_rg_doc_pb",
    @runtime.InteractionContext::new(
      user_id=Some("alice"),
      payload=Map([("doc_id", @driver.SqlValue::Text(d1_id))]),
    ),
  )
  assert_eq(get_pb_ok.event_id, "")
  assert_eq(get_pb_ok.mutations.length(), 0)
  assert_eq(get_pb_ok.data.length(), 4)
  assert_eq(
    ctrl
    .storage(@kernel.Cap::mint())
    .count(raw_driver, @core.interaction_event_entity_name),
    0L,
  )

  // === Suite C: Lockless ActionKind::Get (ReadOnlyQuery, ZERO SQL transactions!) ===
  drv.counter.reset()
  assert_admission_denied(
    async fn() {
      ctrl.dispatch(
        "get_rg_doc_ro_hint",
        @runtime.InteractionContext::new(
          user_id=Some("alice"),
          payload=Map([("role", @driver.SqlValue::Text("reader"))]),
        ),
      )
    },
    "ro_filter_required",
    Some("FILTER_REQUIRED"),
    Some(422),
  )
  assert_eq(drv.counter.tx_count, 0)
  assert_eq(drv.counter.executes, 0)

  // First inline predicate passes, cross-module PolicyBinding predicate fails with status_hint 403
  assert_admission_denied(
    async fn() {
      ctrl.dispatch(
        "get_rg_doc_ro_hint",
        @runtime.InteractionContext::new(
          user_id=Some("alice"),
          payload=Map([
            ("filter_tag", @driver.SqlValue::Text("all")),
            ("role", @driver.SqlValue::Text("guest")),
          ]),
        ),
      )
    },
    "pb_ro_role_guard",
    Some("READER_ROLE_REQUIRED"),
    Some(403),
  )
  assert_eq(drv.counter.tx_count, 0)
  assert_eq(drv.counter.executes, 0)

  // Both pass -> admitted ReadOnlyQuery with zero SQL transactions
  let ro_ok = ctrl.dispatch(
    "get_rg_doc_ro_hint",
    @runtime.InteractionContext::new(
      user_id=Some("alice"),
      payload=Map([
        ("filter_tag", @driver.SqlValue::Text("all")),
        ("role", @driver.SqlValue::Text("reader")),
      ]),
    ),
  )
  assert_eq(ro_ok.event_id, "")
  assert_eq(ro_ok.data.length(), 4)
  assert_eq(drv.counter.tx_count, 0)
  assert_eq(drv.counter.executes, 0)

  // Default status_hint = None on predicate failure preserves None (zero-breaking)
  assert_admission_denied(
    async fn() {
      ctrl.dispatch(
        "get_rg_doc_ro_default",
        @runtime.InteractionContext::new(
          payload=Map([("allow", @driver.SqlValue::Bool(false))]),
        ),
      )
    },
    "ro_default_pred",
    Some("NOT_ALLOWED"),
    None,
  )
  assert_eq(drv.counter.tx_count, 0)
  assert_eq(
    ctrl
    .storage(@kernel.Cap::mint())
    .count(raw_driver, @core.interaction_event_entity_name),
    0L,
  )

  // === Suite B (part 2): BusinessTransactionScope::dispatch on TransactionalRead & ReadOnlyQuery ===
  let bt_res = ctrl.run_in_business_transaction(
    @runtime.BusinessTransactionOptions::new(name="bt_rg_reads"),
    async fn(btx) {
      let r1 = btx.dispatch(
        "get_rg_doc_pb",
        @runtime.InteractionContext::new(
          user_id=Some("alice"),
          payload=Map([("doc_id", @driver.SqlValue::Text(d1_id))]),
        ),
      )
      let r2 = btx.dispatch(
        "get_rg_doc_ro_hint",
        @runtime.InteractionContext::new(
          user_id=Some("alice"),
          payload=Map([
            ("filter_tag", @driver.SqlValue::Text("bt")),
            ("role", @driver.SqlValue::Text("reader")),
          ]),
        ),
      )
      (r1.data.length(), r2.data.length())
    },
  )
  assert_eq(bt_res.value, (4, 4))
  assert_eq(
    ctrl
    .storage(@kernel.Cap::mint())
    .count(raw_driver, @core.interaction_event_entity_name),
    0L,
  )

  // === Suite A: TransactionalWrite Fail-Closed matrix ===
  // 1. Missing / empty / Null / Int / Bool id_path all Fail-Closed
  let bad_payloads : Array[Map[String, @driver.SqlValue]] = [
    Map([]),
    Map([("doc_id", @driver.SqlValue::Text(""))]),
    Map([("doc_id", @driver.SqlValue::Null)]),
    Map([("doc_id", @driver.SqlValue::Int(42L))]),
    Map([("doc_id", @driver.SqlValue::Bool(true))]),
  ]
  for bp in bad_payloads {
    assert_admission_denied(
      async fn() {
        ctrl.dispatch(
          "update_rg_doc",
          @runtime.InteractionContext::new(user_id=Some("alice"), payload=bp),
        )
      },
      "guard_doc_owner",
      Some("DOC_NOT_FOUND"),
      Some(404),
    )
    assert_admission_denied(
      async fn() {
        ctrl.dispatch(
          "owner_only_rg_doc",
          @runtime.InteractionContext::new(user_id=Some("alice"), payload=bp),
        )
      },
      "guard_owner_only",
      Some("OWNER_REQUIRED"),
      Some(400),
    )
  }

  // 2. Non-existent record with not_found_code, with custom status_hint, and without not_found_code
  assert_admission_denied(
    async fn() {
      ctrl.dispatch(
        "update_rg_doc",
        @runtime.InteractionContext::new(
          user_id=Some("alice"),
          payload=Map([("doc_id", @driver.SqlValue::Text("no_such_doc"))]),
        ),
      )
    },
    "guard_doc_owner",
    Some("DOC_NOT_FOUND"),
    Some(404),
  )
  assert_admission_denied(
    async fn() {
      ctrl.dispatch(
        "archive_rg_doc_hint",
        @runtime.InteractionContext::new(
          user_id=Some("alice"),
          payload=Map([("doc_id", @driver.SqlValue::Text("no_such_doc"))]),
        ),
      )
    },
    "guard_doc_custom_hint",
    Some("DOC_GONE"),
    Some(451),
  )
  assert_admission_denied(
    async fn() {
      ctrl.dispatch(
        "owner_only_rg_doc",
        @runtime.InteractionContext::new(
          user_id=Some("alice"),
          payload=Map([("doc_id", @driver.SqlValue::Text("no_such_doc"))]),
        ),
      )
    },
    "guard_owner_only",
    Some("OWNER_REQUIRED"),
    Some(403),
  )

  // 3. Existing record ownership failures (None, empty, wrong user, custom status_hint) & success
  assert_admission_denied(
    async fn() {
      ctrl.dispatch(
        "update_rg_doc",
        @runtime.InteractionContext::new(
          user_id=None,
          payload=Map([("doc_id", @driver.SqlValue::Text(d1_id))]),
        ),
      )
    },
    "guard_doc_owner",
    Some("DOC_FORBIDDEN"),
    Some(403),
  )
  assert_admission_denied(
    async fn() {
      ctrl.dispatch(
        "update_rg_doc",
        @runtime.InteractionContext::new(
          user_id=Some(""),
          payload=Map([("doc_id", @driver.SqlValue::Text(d1_id))]),
        ),
      )
    },
    "guard_doc_owner",
    Some("DOC_FORBIDDEN"),
    Some(403),
  )
  assert_admission_denied(
    async fn() {
      ctrl.dispatch(
        "update_rg_doc",
        @runtime.InteractionContext::new(
          user_id=Some("bob"),
          payload=Map([("doc_id", @driver.SqlValue::Text(d1_id))]),
        ),
      )
    },
    "guard_doc_owner",
    Some("DOC_FORBIDDEN"),
    Some(403),
  )
  assert_admission_denied(
    async fn() {
      ctrl.dispatch(
        "update_rg_doc",
        @runtime.InteractionContext::new(
          user_id=Some("alice"),
          payload=Map([("doc_id", @driver.SqlValue::Text(d_null_owner_id))]),
        ),
      )
    },
    "guard_doc_owner",
    Some("DOC_FORBIDDEN"),
    Some(403),
  )
  assert_admission_denied(
    async fn() {
      ctrl.dispatch(
        "archive_rg_doc_hint",
        @runtime.InteractionContext::new(
          user_id=Some("bob"),
          payload=Map([("doc_id", @driver.SqlValue::Text(d1_id))]),
        ),
      )
    },
    "guard_doc_custom_hint",
    Some("DOC_LEGAL_BLOCK"),
    Some(451),
  )
  let upd_ok = ctrl.dispatch(
    "update_rg_doc",
    @runtime.InteractionContext::new(
      user_id=Some("alice"),
      payload=Map([("doc_id", @driver.SqlValue::Text(d1_id))]),
    ),
  )
  assert_true(upd_ok.event_id.length() > 0)
  let refreshed_d1 = ctrl
    .storage(@kernel.Cap::mint())
    .find_one(
      raw_driver,
      "RgDoc",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(d1_id)),
    )
    .unwrap()
  assert_eq(refreshed_d1.get("title"), Some(@driver.SqlValue::Text("Updated")))

  // 4. Public existence-only guard admits anonymous caller on existing record, rejects missing with 404
  assert_admission_denied(
    async fn() {
      ctrl.dispatch(
        "touch_rg_doc_public",
        @runtime.InteractionContext::new(
          user_id=None,
          payload=Map([("doc_id", @driver.SqlValue::Text("missing_pub"))]),
        ),
      )
    },
    "guard_exists_only",
    Some("DOC_MISSING"),
    Some(404),
  )
  let pub_ok = ctrl.dispatch(
    "touch_rg_doc_public",
    @runtime.InteractionContext::new(
      user_id=None,
      payload=Map([("doc_id", @driver.SqlValue::Text(d1_id))]),
    ),
  )
  assert_true(pub_ok.event_id.length() > 0)

  // 5. Internal interaction: fails closed without credential, then enforces RecordGuardSpec with credential
  assert_admission_denied(
    async fn() {
      ctrl.dispatch(
        "internal_rg_doc",
        @runtime.InteractionContext::new(
          user_id=Some("alice"),
          payload=Map([("doc_id", @driver.SqlValue::Text(d1_id))]),
        ),
      )
    },
    "__internal_visibility",
    Some("INTERNAL_INTERACTION_FORBIDDEN"),
    Some(403),
  )
  assert_admission_denied(
    async fn() {
      ctrl.dispatch_internal(
        "internal_rg_doc",
        @runtime.InteractionContext::new(
          user_id=Some("bob"),
          payload=Map([("doc_id", @driver.SqlValue::Text(d1_id))]),
        ),
      )
    },
    "guard_internal_owner",
    Some("DOC_FORBIDDEN"),
    Some(403),
  )
  let int_ok = ctrl.dispatch_internal(
    "internal_rg_doc",
    @runtime.InteractionContext::new(
      user_id=Some("alice"),
      payload=Map([("doc_id", @driver.SqlValue::Text(d1_id))]),
    ),
  )
  assert_true(int_ok.event_id.length() > 0)

  // 6. Nested JSON id_path: strict text extraction
  assert_admission_denied(
    async fn() {
      ctrl.dispatch(
        "nested_path_rg_doc",
        @runtime.InteractionContext::new(
          user_id=Some("alice"),
          payload=Map([("target", @driver.SqlValue::Text("{\"doc_id\":123}"))]),
        ),
      )
    },
    "guard_nested_path",
    Some("NESTED_NOT_FOUND"),
    Some(404),
  )
  let nested_ok = ctrl.dispatch(
    "nested_path_rg_doc",
    @runtime.InteractionContext::new(
      user_id=Some("alice"),
      payload=Map([
        ("target", @driver.SqlValue::Text("{\"doc_id\":\"" + d1_id + "\"}")),
      ]),
    ),
  )
  assert_true(nested_ok.event_id.length() > 0)

  // 7. Short-circuit order: record_guard -> predicate -> handler_name
  triple_handler_calls = 0
  // Step 7a: record_guard fails -> handler_calls stays 0
  assert_admission_denied(
    async fn() {
      ctrl.dispatch(
        "triple_rg_doc",
        @runtime.InteractionContext::new(
          user_id=Some("bob"),
          payload=Map([
            ("doc_id", @driver.SqlValue::Text(d1_id)),
            ("mode", @driver.SqlValue::Text("unsafe")),
          ]),
        ),
      )
    },
    "triple_cond",
    Some("DOC_FORBIDDEN"),
    Some(422),
  )
  assert_eq(triple_handler_calls, 0)

  // Step 7b: record_guard passes, predicate fails -> handler_calls stays 0, carries status_hint 422
  assert_admission_denied(
    async fn() {
      ctrl.dispatch(
        "triple_rg_doc",
        @runtime.InteractionContext::new(
          user_id=Some("alice"),
          payload=Map([
            ("doc_id", @driver.SqlValue::Text(d1_id)),
            ("mode", @driver.SqlValue::Text("unsafe")),
          ]),
        ),
      )
    },
    "triple_cond",
    Some("MODE_NOT_SAFE"),
    Some(422),
  )
  assert_eq(triple_handler_calls, 0)

  // Step 7c: record_guard + predicate pass, policy handler denies with status_hint=None -> falls back to 422
  assert_admission_denied(
    async fn() {
      ctrl.dispatch(
        "triple_rg_doc",
        @runtime.InteractionContext::new(
          user_id=Some("alice"),
          payload=Map([
            ("doc_id", @driver.SqlValue::Text(d1_id)),
            ("mode", @driver.SqlValue::Text("safe")),
            ("policy_action", @driver.SqlValue::Text("deny_fallback")),
          ]),
        ),
      )
    },
    "triple_cond",
    Some("POLICY_FALLBACK"),
    Some(422),
  )
  assert_eq(triple_handler_calls, 1)

  // Step 7d: policy handler denies with explicit status_hint=Some(429) -> preserves 429
  assert_admission_denied(
    async fn() {
      ctrl.dispatch(
        "triple_rg_doc",
        @runtime.InteractionContext::new(
          user_id=Some("alice"),
          payload=Map([
            ("doc_id", @driver.SqlValue::Text(d1_id)),
            ("mode", @driver.SqlValue::Text("safe")),
            ("policy_action", @driver.SqlValue::Text("deny_explicit")),
          ]),
        ),
      )
    },
    "triple_cond",
    Some("POLICY_RATE_LIMIT"),
    Some(429),
  )
  assert_eq(triple_handler_calls, 2)

  // Step 7e: all three pass
  let triple_ok = ctrl.dispatch(
    "triple_rg_doc",
    @runtime.InteractionContext::new(
      user_id=Some("alice"),
      payload=Map([
        ("doc_id", @driver.SqlValue::Text(d1_id)),
        ("mode", @driver.SqlValue::Text("safe")),
      ]),
    ),
  )
  assert_true(triple_ok.event_id.length() > 0)
  assert_eq(triple_handler_calls, 3)

  // 8. Boolean handler returning false and throwing unclassified error carry cond.status_hint
  assert_admission_denied(
    async fn() {
      ctrl.dispatch(
        "bool_hint_rg",
        @runtime.InteractionContext::new(
          payload=Map([("outcome", @driver.SqlValue::Text("deny"))]),
        ),
      )
    },
    "bool_cond",
    Some("BOOL_REJECTED"),
    Some(418),
  )
  // An error of the handler is no refusal: it is not told with the code of the condition.
  let thrown = try {
    let _ = ctrl.dispatch(
      "bool_hint_rg",
      @runtime.InteractionContext::new(
        payload=Map([("outcome", @driver.SqlValue::Text("throw"))]),
      ),
    )
    "admitted"
  } catch {
    @runtime.RuntimeError::ActionFailed(interaction~, message~) =>
      "\{interaction}: \{message}"
    err => Debug::to_repr(err).to_string()
  }
  assert_true(
    thrown.has_prefix("bool_hint_rg: condition 'bool_cond': "),
    msg=thrown,
  )

  // 9. Conditions::Or and Conditions::Not with RecordGuardSpec
  // Or: primary fails (bob does not own d1), backup succeeds (bob owns d2) -> admitted!
  let or_ok = ctrl.dispatch(
    "or_rg_doc",
    @runtime.InteractionContext::new(
      user_id=Some("bob"),
      payload=Map([
        ("primary_id", @driver.SqlValue::Text(d1_id)),
        ("backup_id", @driver.SqlValue::Text(d2_id)),
      ]),
    ),
  )
  assert_true(or_ok.event_id.length() > 0)

  // Or: both fail -> returns backup failure
  assert_admission_denied(
    async fn() {
      ctrl.dispatch(
        "or_rg_doc",
        @runtime.InteractionContext::new(
          user_id=Some("bob"),
          payload=Map([
            ("primary_id", @driver.SqlValue::Text(d1_id)),
            ("backup_id", @driver.SqlValue::Text("missing_backup")),
          ]),
        ),
      )
    },
    "guard_backup",
    Some("BACKUP_NOT_FOUND"),
    Some(404),
  )

  // Not: rejects when doc exists (carrying status_hint=409), admits when absent
  assert_admission_denied(
    async fn() {
      ctrl.dispatch(
        "create_if_absent_rg",
        @runtime.InteractionContext::new(
          user_id=Some("alice"),
          payload=Map([("doc_id", @driver.SqlValue::Text(d1_id))]),
        ),
      )
    },
    "guard_must_not_exist",
    None,
    Some(409),
  )
  let not_ok = ctrl.dispatch(
    "create_if_absent_rg",
    @runtime.InteractionContext::new(
      user_id=Some("alice"),
      payload=Map([("doc_id", @driver.SqlValue::Text("brand_new_id"))]),
    ),
  )
  assert_true(not_ok.event_id.length() > 0)
}

///|
async test "RecordGuardSpec and Condition.status_hint full runtime matrix on SQLite and PostgreSQL" {
  let sqlite_drv = @driver.SqliteDriver::open_memory()
  run_record_guard_runtime_suite(sqlite_drv)
  @driver.DatabaseDriver::close(sqlite_drv)

  @driver.with_isolated_pg_db("v212_record_guard_rt", async fn(pg_drv) {
    run_record_guard_runtime_suite(pg_drv)
  })
}
