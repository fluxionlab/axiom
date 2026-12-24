///|
priv struct FacadeContextPiiSpy {
  blob_store : @axiom.InMemoryBlobStore
  contexts : Array[@axiom.PiiErasureHookContext]
  alive_during_tx : Array[Bool]
}

///|
impl @axiom.PiiErasureHook for FacadeContextPiiSpy with fn on_erase_subject(
  _self,
  _tx,
  _subject_kind,
  _subject_id,
  _mode,
) {
  0
}

///|
impl @axiom.PiiErasureHook for FacadeContextPiiSpy with fn on_erase_subject_with_context(
  self,
  _tx,
  ctx,
) {
  self.contexts.push(ctx)
  for b in ctx.external_blobs {
    self.alive_during_tx.push(self.blob_store.contains(b.uri))
  }
  ctx.before_snapshots.length()
}

///|
async fn verify_e2e_rsm_ep_outbox_blob_pseudonymize(
  driver : &@axiom.DatabaseDriver,
) -> Unit {
  let user = @axiom.Entity::new("E2eUser", properties=[
    @axiom.Property::string("display_name"),
    @axiom.Property::int(
      "job_count",
      default_value=Some(@axiom.DefaultValueSpec::literal(Json::number(0.0))),
    ),
  ])
  let job = @axiom.Entity::new("E2eJob", properties=[
    @axiom.Property::string("owner_id"),
    @axiom.Property::string(
      "state",
      default_value=Some(
        @axiom.DefaultValueSpec::literal(Json::string("draft")),
      ),
    ),
    @axiom.Property::int(
      "attempt_fence",
      default_value=Some(@axiom.DefaultValueSpec::literal(Json::number(0.0))),
    ),
    @axiom.Property::new(
      "rsm_actor_email",
      @axiom.PropertyKind::Scalar(@axiom.ScalarType::String),
      nullable=true,
      sensitivity=@axiom.FieldSensitivity::Pii(
        subject_kind="E2eUser",
        subject_key_path="owner_id",
      ),
    ),
    @axiom.Property::new(
      "ep_result_contact",
      @axiom.PropertyKind::Scalar(@axiom.ScalarType::String),
      nullable=true,
      sensitivity=@axiom.FieldSensitivity::Pii(
        subject_kind="E2eUser",
        subject_key_path="owner_id",
      ),
    ),
    @axiom.Property::new(
      "ep_secret_token",
      @axiom.PropertyKind::Scalar(@axiom.ScalarType::String),
      nullable=true,
      sensitivity=@axiom.FieldSensitivity::SecretPii(
        subject_kind="E2eUser",
        subject_key_path="owner_id",
      ),
    ),
    @axiom.Property::new(
      "ep_artifact_blob",
      @axiom.PropertyKind::Scalar(@axiom.ScalarType::String),
      nullable=true,
      storage_mode=@axiom.StorageMode::ExternalBlobRef(max_inline_bytes=16),
      sensitivity=@axiom.FieldSensitivity::Pii(
        subject_kind="E2eUser",
        subject_key_path="owner_id",
      ),
    ),
  ])
  let submit_inter = @axiom.Interaction::public(
    name="submit_e2e_job",
    action=@axiom.Action::new("submit_e2e_job", kind=@axiom.ActionKind::Update),
    persistence=@axiom.EventPersistence::TransactionalAudit(
      capture_result_ids=true,
      retention_ttl_ms=None,
    ),
    payload=Some(
      @axiom.Payload::new([
        @axiom.PayloadItem::new(
          "job_id",
          @axiom.PayloadItemType::Scalar(@axiom.ScalarType::String),
          required=true,
        ),
        @axiom.PayloadItem::new(
          "actor_email",
          @axiom.PayloadItemType::Scalar(@axiom.ScalarType::String),
          required=true,
        ),
      ]),
    ),
  )
  let rsm = @axiom.RecordStateMachineSpec::new(
    state_property="state",
    states=[
      @axiom.StateNodeSpec::new("draft"),
      @axiom.StateNodeSpec::new("queued"),
      @axiom.StateNodeSpec::new("completed"),
    ],
    initial_state="draft",
    transfers=[
      @axiom.RecordStateTransferSpec::new(
        current="draft",
        next="queued",
        trigger_record=@axiom.interaction_event_entity_name,
        trigger_match=Some(
          @axiom.BoolExp::atom(
            "interaction_name",
            @axiom.MatchOp::eq(Json::string("submit_e2e_job")),
          ),
        ),
        target_id_path="payload.job_id",
        patch_fields=[
          @axiom.FieldPatchSpec::new(
            property="rsm_actor_email",
            expr=@axiom.FieldPatchExpr::EventPath("payload.actor_email"),
          ),
        ],
      ),
    ],
    owned_properties=["rsm_actor_email"],
  )
  let ep = @axiom.ExternalProcessSpec::new(
    name="e2e_job_runner",
    host_entity="E2eJob",
    attempt_fence_property="attempt_fence",
    outbox_topic="e2e.job.run",
    state_property=Some("state"),
    trigger_state=Some("queued"),
    on_completed=[
      @axiom.FieldPatchSpec::new(
        property="state",
        expr=@axiom.FieldPatchExpr::literal(Json::string("completed")),
      ),
      @axiom.FieldPatchSpec::new(
        property="ep_result_contact",
        expr=@axiom.FieldPatchExpr::OutcomePath("contact"),
      ),
      @axiom.FieldPatchSpec::new(
        property="ep_secret_token",
        expr=@axiom.FieldPatchExpr::OutcomePath("secret_token"),
      ),
      @axiom.FieldPatchSpec::new(
        property="ep_artifact_blob",
        expr=@axiom.FieldPatchExpr::OutcomePath("artifact"),
      ),
    ],
  )
  let count_binding = @axiom.ComputationBinding::new(
    id=Some("e2e_user_job_count"),
    target=@axiom.BindingTarget::Property(
      record="E2eUser",
      property="job_count",
    ),
    spec=@axiom.ComputationSpec::Count(
      @axiom.CountSpec::new(record_name="E2eJob"),
    ),
    join_key=Some(
      @axiom.JoinKeySpec::equi_join([
        @axiom.KeyEquiJoinPair::new(
          host_property="id",
          source_property="owner_id",
        ),
      ]),
    ),
  )

  let schema = @axiom.Schema::compile(
    [
      @axiom.SchemaModule::new(
        "v21_e2e_rsm_ep_pseudo",
        entities=[user, job],
        interactions=[submit_inter],
        computation_bindings=[
          @axiom.ComputationBinding::new(
            id=Some("e2e_job_rsm"),
            target=@axiom.BindingTarget::Properties(record="E2eJob", properties=[
              "state", "rsm_actor_email",
            ]),
            spec=@axiom.ComputationSpec::RecordStateMachine(rsm),
          ),
          count_binding,
        ],
        external_processes=[ep],
      ),
    ],
    options=@axiom.CompileOptions::new(enforce_pii_subject_entities=true),
  )

  let clock = @axiom.ManualClock::new(initial_ms=1_700_000_000_000L)
  let blob_store = @axiom.InMemoryBlobStore::new()
  let rt = @axiom.new_managed_controller(
    schema,
    driver,
    clock~,
    blob_store=Some(blob_store),
  )
  let ctx_spy : FacadeContextPiiSpy = {
    blob_store,
    contexts: [],
    alive_during_tx: [],
  }
  rt.controller.register_pii_erasure_hook(ctx_spy)
  rt.controller.register_action("submit_e2e_job", fn(_wctx, _ctx) { () })
  rt.setup()

  let _ = rt.controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "E2eUser",
      Map([
        ("id", @axiom.SqlValue::Text("u_e2e")),
        ("display_name", @axiom.SqlValue::Text("Alice E2E")),
      ]),
    )
  let _ = rt.controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "E2eJob",
      Map([
        ("id", @axiom.SqlValue::Text("job_e2e_1")),
        ("owner_id", @axiom.SqlValue::Text("u_e2e")),
      ]),
    )
  let u_before = rt
    .find_one(
      "E2eUser",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("u_e2e")),
    )
    .unwrap()
  assert_eq(u_before.get("job_count"), Some(@axiom.SqlValue::Int(1L)))

  // 1. Dispatch interaction -> REAL RecordStateMachineHandle transitions draft -> queued,
  //    writes RSM-governed PII column `rsm_actor_email`, and triggers REAL ExternalProcessEngine!
  let disp = rt.dispatch(
    "submit_e2e_job",
    @axiom.InteractionContext::new(
      user_id=Some("u_e2e"),
      payload=Map([
        ("job_id", @axiom.SqlValue::Text("job_e2e_1")),
        ("actor_email", @axiom.SqlValue::Text("alice.rsm@example.com")),
      ]),
    ),
  )
  assert_true(disp.error is None)

  let queued_job = rt.controller
    .storage(@kernel.Cap::mint())
    .find_one(
      driver,
      "E2eJob",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("job_e2e_1")),
    )
    .unwrap()
  assert_eq(queued_job.get("state"), Some(@axiom.SqlValue::Text("queued")))
  assert_eq(
    queued_job.get("rsm_actor_email"),
    Some(@axiom.SqlValue::Text("alice.rsm@example.com")),
  )
  let fence = queued_job.get("attempt_fence").unwrap().as_int().unwrap()
  assert_eq(fence, 1L)

  // 2. Settle REAL ExternalProcess -> writes EP-governed PII, SecretPii, and ExternalBlobRef columns!
  let settle_res = rt.settle_external_process(
    "e2e_job_runner",
    "job_e2e_1",
    fence,
    @axiom.ExternalProcessOutcome::Completed(
      Map([
        ("contact", Json::string("alice.ep@example.com")),
        ("secret_token", Json::string("EP_SECRET_TOKEN_12345")),
        (
          "artifact",
          Json::string(
            "LARGE_EXTERNAL_PROCESS_ARTIFACT_FOR_ALICE_EXCEEDING_16_BYTES",
          ),
        ),
      ]),
    ),
  )
  assert_true(settle_res is @axiom.SettleOutcome::Applied(..))

  let done_raw = rt.controller
    .storage(@kernel.Cap::mint())
    .find_one(
      driver,
      "E2eJob",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("job_e2e_1")),
    )
    .unwrap()
  assert_eq(done_raw.get("state"), Some(@axiom.SqlValue::Text("completed")))
  assert_eq(
    done_raw.get("ep_result_contact"),
    Some(@axiom.SqlValue::Text("alice.ep@example.com")),
  )
  assert_eq(
    done_raw.get("ep_secret_token"),
    Some(@axiom.SqlValue::Text("EP_SECRET_TOKEN_12345")),
  )
  let artifact_desc = @axiom.ExternalBlobDescriptor::parse(
    done_raw.get("ep_artifact_blob").unwrap().as_text().unwrap(),
  ).unwrap()
  assert_true(blob_store.contains(artifact_desc.uri))

  // 3. Execute Controller::erase_subject(Pseudonymize) -> overwrites RSM + EP + SecretPii + ExternalBlobRef
  //    columns, passes redacted pre-erasure snapshot & blob descriptor to PiiErasureHookContext,
  //    reclaims ExternalBlobRef strictly post-commit, and keeps DataBased Count accurate!
  let rep = rt.controller.erase_subject(
    "E2eUser",
    "u_e2e",
    @axiom.PiiErasureMode::Pseudonymize("[ANON_E2E]"),
  )
  assert_eq(rep.fact_rows_pseudonymized, 1)

  let after_raw = rt.controller
    .storage(@kernel.Cap::mint())
    .find_one(
      driver,
      "E2eJob",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("job_e2e_1")),
    )
    .unwrap()
  assert_eq(
    after_raw.get("rsm_actor_email"),
    Some(@axiom.SqlValue::Text("[ANON_E2E]")),
  )
  assert_eq(
    after_raw.get("ep_result_contact"),
    Some(@axiom.SqlValue::Text("[ANON_E2E]")),
  )
  assert_eq(
    after_raw.get("ep_secret_token"),
    Some(@axiom.SqlValue::Text("[ANON_E2E]")),
  )
  assert_eq(
    after_raw.get("ep_artifact_blob"),
    Some(@axiom.SqlValue::Text("[ANON_E2E]")),
  )
  assert_eq(after_raw.get("state"), Some(@axiom.SqlValue::Text("completed")))
  assert_eq(after_raw.get("attempt_fence"), Some(@axiom.SqlValue::Int(1L)))

  // DataBased Count column remains accurate
  let u_after = rt
    .find_one(
      "E2eUser",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("u_e2e")),
    )
    .unwrap()
  assert_eq(u_after.get("job_count"), Some(@axiom.SqlValue::Int(1L)))

  // Context hook received redacted snapshot (ep_secret_token stripped!) & artifact blob descriptor
  assert_eq(ctx_spy.contexts.length(), 1)
  let hctx = ctx_spy.contexts[0]
  assert_eq(hctx.before_snapshots.length(), 1)
  let snap = hctx.before_snapshots[0]
  assert_eq(snap.record_name, "E2eJob")
  assert_eq(snap.record_id, "job_e2e_1")
  assert_eq(
    snap.record.get("rsm_actor_email"),
    Some(@axiom.SqlValue::Text("alice.rsm@example.com")),
  )
  assert_true(snap.record.get("ep_secret_token") is None)
  assert_eq(hctx.external_blobs.length(), 1)
  assert_eq(hctx.external_blobs[0].uri, artifact_desc.uri)
  // Blob was still alive inside tx and deleted strictly after commit!
  assert_eq(ctx_spy.alive_during_tx, [true])
  assert_true(!blob_store.contains(artifact_desc.uri))
}

///|
async test "v21 E2E ManagedRuntime: RSM + ExternalProcess + Outbox + ExternalBlobRef + PiiErasureHookContext (SQLite)" {
  let drv = @axiom.SqliteDriver::open_memory()
  verify_e2e_rsm_ep_outbox_blob_pseudonymize(drv)
  @axiom.close_driver(drv)
}

///|
async test "v21 E2E ManagedRuntime: RSM + ExternalProcess + Outbox + ExternalBlobRef + PiiErasureHookContext (PostgreSQL)" {
  @axiom.with_isolated_pg_db("v21_e2e_rsm_ep_pii", async fn(pg) {
    verify_e2e_rsm_ep_outbox_blob_pseudonymize(pg)
  })
}
