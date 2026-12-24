///|
priv struct LegacyFiveArgPiiHook {
  mut should_fail : Bool
  calls : Array[(String, String, @runtime.PiiErasureMode)]
}

///|
impl @runtime.PiiErasureHook for LegacyFiveArgPiiHook with fn on_erase_subject(
  self,
  _tx,
  subject_kind,
  subject_id,
  mode,
) {
  self.calls.push((subject_kind, subject_id, mode))
  if self.should_fail {
    raise @runtime.RuntimeError::ActionFailed(
      interaction="erase_subject",
      message="simulated legacy PiiErasureHook failure for blob rollback check",
    )
  }
  1
}

///|
priv struct ContextAwarePiiHook {
  blob_store : @storage.InMemoryBlobStore
  contexts : Array[@runtime.PiiErasureHookContext]
  blobs_alive_in_tx : Array[Bool]
}

///|
impl @runtime.PiiErasureHook for ContextAwarePiiHook with fn on_erase_subject(
  _self,
  _tx,
  _subject_kind,
  _subject_id,
  _mode,
) {
  0
}

///|
impl @runtime.PiiErasureHook for ContextAwarePiiHook with fn on_erase_subject_with_context(
  self,
  _tx,
  ctx,
) {
  self.contexts.push(ctx)
  // Verify strict post-commit ordering: every scheduled external blob MUST STILL
  // exist in ExternalBlobStore while the database transaction is still open!
  for desc in ctx.external_blobs {
    self.blobs_alive_in_tx.push(self.blob_store.contains(desc.uri))
  }
  ctx.before_snapshots.length()
}

///|
priv struct FailingDeleteBlobStore {
  inner : @storage.InMemoryBlobStore
  fail_delete : Bool
}

///|
impl @storage.ExternalBlobStore for FailingDeleteBlobStore with fn put(
  self,
  uri,
  data,
) {
  @storage.ExternalBlobStore::put(self.inner, uri, data)
}

///|
impl @storage.ExternalBlobStore for FailingDeleteBlobStore with fn get(
  self,
  uri,
) {
  @storage.ExternalBlobStore::get(self.inner, uri)
}

///|
impl @storage.ExternalBlobStore for FailingDeleteBlobStore with fn delete(
  self,
  uri,
) {
  if self.fail_delete {
    raise @storage.StorageError::InvalidRecord(
      "simulated external blob delete failure for " + uri,
    )
  }
  @storage.ExternalBlobStore::delete(self.inner, uri)
}

///|
async fn verify_multi_subject_bucketing_isolation(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let user = @core.Entity::new("MsUser", properties=[
    @core.Property::string("display_name"),
  ])
  let transfer = @core.Entity::new("MsTransfer", properties=[
    @core.Property::string("sender_id"),
    @core.Property::new(
      "sender_email",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
      sensitivity=@core.FieldSensitivity::Pii(
        subject_kind="MsUser",
        subject_key_path="sender_id",
      ),
    ),
    @core.Property::new(
      "sender_tax_id",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
      sensitivity=@core.FieldSensitivity::SecretPii(
        subject_kind="MsUser",
        subject_key_path="sender_id",
      ),
    ),
    @core.Property::string("receiver_id"),
    @core.Property::new(
      "receiver_email",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
      sensitivity=@core.FieldSensitivity::Pii(
        subject_kind="MsUser",
        subject_key_path="receiver_id",
      ),
    ),
    @core.Property::new(
      "receiver_tax_id",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
      sensitivity=@core.FieldSensitivity::SecretPii(
        subject_kind="MsUser",
        subject_key_path="receiver_id",
      ),
    ),
  ])
  let peer_msg = @core.Relation::new(
    name=Some("MsPeerMessage"),
    source="MsUser",
    source_property="sent_messages",
    target="MsUser",
    target_property="received_messages",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::new(
        "sender_note",
        @core.PropertyKind::Scalar(@core.ScalarType::String),
        sensitivity=@core.FieldSensitivity::Pii(
          subject_kind="MsUser",
          subject_key_path="source_id",
        ),
      ),
      @core.Property::new(
        "receiver_note",
        @core.PropertyKind::Scalar(@core.ScalarType::String),
        sensitivity=@core.FieldSensitivity::Pii(
          subject_kind="MsUser",
          subject_key_path="target_id",
        ),
      ),
    ],
  )
  let schema = @core.Schema::compile([
    @core.SchemaModule::new("v21_ms_bucketing", entities=[user, transfer], relations=[
      peer_msg,
    ]),
  ])
  let ctrl = @runtime.Controller::new(schema, driver, @kernel.Cap::mint())
  ctrl.setup()

  for uid in ["u_alice", "u_bob", "u_carol", "u_dave"] {
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "MsUser",
        Map([
          ("id", @driver.SqlValue::Text(uid)),
          ("display_name", @driver.SqlValue::Text("Name-" + uid)),
        ]),
      )
  }

  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "MsTransfer",
      Map([
        ("id", @driver.SqlValue::Text("t_a_to_b")),
        ("sender_id", @driver.SqlValue::Text("u_alice")),
        ("sender_email", @driver.SqlValue::Text("alice@example.com")),
        ("sender_tax_id", @driver.SqlValue::Text("TAX-ALICE-1")),
        ("receiver_id", @driver.SqlValue::Text("u_bob")),
        ("receiver_email", @driver.SqlValue::Text("bob@example.com")),
        ("receiver_tax_id", @driver.SqlValue::Text("TAX-BOB-1")),
      ]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "MsTransfer",
      Map([
        ("id", @driver.SqlValue::Text("t_b_to_a")),
        ("sender_id", @driver.SqlValue::Text("u_bob")),
        ("sender_email", @driver.SqlValue::Text("bob@example.com")),
        ("sender_tax_id", @driver.SqlValue::Text("TAX-BOB-2")),
        ("receiver_id", @driver.SqlValue::Text("u_alice")),
        ("receiver_email", @driver.SqlValue::Text("alice@example.com")),
        ("receiver_tax_id", @driver.SqlValue::Text("TAX-ALICE-2")),
      ]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "MsTransfer",
      Map([
        ("id", @driver.SqlValue::Text("t_a_to_a")),
        ("sender_id", @driver.SqlValue::Text("u_alice")),
        ("sender_email", @driver.SqlValue::Text("alice-self@example.com")),
        ("sender_tax_id", @driver.SqlValue::Text("TAX-ALICE-SELF-S")),
        ("receiver_id", @driver.SqlValue::Text("u_alice")),
        ("receiver_email", @driver.SqlValue::Text("alice-self-r@example.com")),
        ("receiver_tax_id", @driver.SqlValue::Text("TAX-ALICE-SELF-R")),
      ]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "MsTransfer",
      Map([
        ("id", @driver.SqlValue::Text("t_c_to_d")),
        ("sender_id", @driver.SqlValue::Text("u_carol")),
        ("sender_email", @driver.SqlValue::Text("carol@example.com")),
        ("sender_tax_id", @driver.SqlValue::Text("TAX-CAROL")),
        ("receiver_id", @driver.SqlValue::Text("u_dave")),
        ("receiver_email", @driver.SqlValue::Text("dave@example.com")),
        ("receiver_tax_id", @driver.SqlValue::Text("TAX-DAVE")),
      ]),
    )

  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "MsPeerMessage",
      "u_alice",
      "u_bob",
      properties=Map([
        ("sender_note", @driver.SqlValue::Text("alice-private-msg")),
        ("receiver_note", @driver.SqlValue::Text("bob-private-reply")),
      ]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "MsPeerMessage",
      "u_bob",
      "u_alice",
      properties=Map([
        ("sender_note", @driver.SqlValue::Text("bob-private-msg")),
        ("receiver_note", @driver.SqlValue::Text("alice-private-reply")),
      ]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "MsPeerMessage",
      "u_alice",
      "u_alice",
      properties=Map([
        ("sender_note", @driver.SqlValue::Text("alice-self-send")),
        ("receiver_note", @driver.SqlValue::Text("alice-self-recv")),
      ]),
    )

  let rep = ctrl.erase_subject(
    "MsUser",
    "u_alice",
    @runtime.PiiErasureMode::Pseudonymize("[ANON_ALICE]"),
  )
  assert_eq(rep.fact_rows_erased, 0)
  // 3 transfer rows + 3 peer message links = 6 unique rows (self-referencing rows counted ONCE)
  assert_eq(rep.fact_rows_pseudonymized, 6)

  // t_a_to_b: ONLY sender_* pseudonymized; Bob's receiver_* MUST remain intact!
  let ab = ctrl
    .find_one(
      "MsTransfer",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("t_a_to_b")),
    )
    .unwrap()
  assert_eq(
    ab.get("sender_email"),
    Some(@driver.SqlValue::Text("[ANON_ALICE]")),
  )
  assert_eq(
    ab.get("receiver_email"),
    Some(@driver.SqlValue::Text("bob@example.com")),
  )
  let ab_raw = ctrl
    .storage(@kernel.Cap::mint())
    .find_one(
      driver,
      "MsTransfer",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("t_a_to_b")),
    )
    .unwrap()
  assert_eq(
    ab_raw.get("sender_tax_id"),
    Some(@driver.SqlValue::Text("[ANON_ALICE]")),
  )
  assert_eq(
    ab_raw.get("receiver_tax_id"),
    Some(@driver.SqlValue::Text("TAX-BOB-1")),
  )

  // t_b_to_a: ONLY receiver_* pseudonymized; Bob's sender_* MUST remain intact!
  let ba_raw = ctrl
    .storage(@kernel.Cap::mint())
    .find_one(
      driver,
      "MsTransfer",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("t_b_to_a")),
    )
    .unwrap()
  assert_eq(
    ba_raw.get("sender_email"),
    Some(@driver.SqlValue::Text("bob@example.com")),
  )
  assert_eq(
    ba_raw.get("sender_tax_id"),
    Some(@driver.SqlValue::Text("TAX-BOB-2")),
  )
  assert_eq(
    ba_raw.get("receiver_email"),
    Some(@driver.SqlValue::Text("[ANON_ALICE]")),
  )
  assert_eq(
    ba_raw.get("receiver_tax_id"),
    Some(@driver.SqlValue::Text("[ANON_ALICE]")),
  )

  // t_a_to_a: BOTH sender_* and receiver_* match u_alice -> all 4 pseudonymized!
  let aa_raw = ctrl
    .storage(@kernel.Cap::mint())
    .find_one(
      driver,
      "MsTransfer",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("t_a_to_a")),
    )
    .unwrap()
  assert_eq(
    aa_raw.get("sender_email"),
    Some(@driver.SqlValue::Text("[ANON_ALICE]")),
  )
  assert_eq(
    aa_raw.get("sender_tax_id"),
    Some(@driver.SqlValue::Text("[ANON_ALICE]")),
  )
  assert_eq(
    aa_raw.get("receiver_email"),
    Some(@driver.SqlValue::Text("[ANON_ALICE]")),
  )
  assert_eq(
    aa_raw.get("receiver_tax_id"),
    Some(@driver.SqlValue::Text("[ANON_ALICE]")),
  )

  // Bystander t_c_to_d completely untouched
  let cd_raw = ctrl
    .storage(@kernel.Cap::mint())
    .find_one(
      driver,
      "MsTransfer",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("t_c_to_d")),
    )
    .unwrap()
  assert_eq(
    cd_raw.get("sender_email"),
    Some(@driver.SqlValue::Text("carol@example.com")),
  )
  assert_eq(
    cd_raw.get("receiver_email"),
    Some(@driver.SqlValue::Text("dave@example.com")),
  )

  // Relation MsPeerMessage isolation checks
  let m_ab = ctrl.find_relations(
    "MsPeerMessage",
    source_id=Some("u_alice"),
    target_id=Some("u_bob"),
  )
  assert_eq(m_ab.length(), 1)
  assert_eq(
    m_ab[0].get("sender_note"),
    Some(@driver.SqlValue::Text("[ANON_ALICE]")),
  )
  assert_eq(
    m_ab[0].get("receiver_note"),
    Some(@driver.SqlValue::Text("bob-private-reply")),
  )

  let m_ba = ctrl.find_relations(
    "MsPeerMessage",
    source_id=Some("u_bob"),
    target_id=Some("u_alice"),
  )
  assert_eq(m_ba.length(), 1)
  assert_eq(
    m_ba[0].get("sender_note"),
    Some(@driver.SqlValue::Text("bob-private-msg")),
  )
  assert_eq(
    m_ba[0].get("receiver_note"),
    Some(@driver.SqlValue::Text("[ANON_ALICE]")),
  )

  let m_aa = ctrl.find_relations(
    "MsPeerMessage",
    source_id=Some("u_alice"),
    target_id=Some("u_alice"),
  )
  assert_eq(m_aa.length(), 1)
  assert_eq(
    m_aa[0].get("sender_note"),
    Some(@driver.SqlValue::Text("[ANON_ALICE]")),
  )
  assert_eq(
    m_aa[0].get("receiver_note"),
    Some(@driver.SqlValue::Text("[ANON_ALICE]")),
  )

  // Erase mode on u_carol deletes t_c_to_d cleanly without touching u_alice/u_bob rows
  let erase_rep = ctrl.erase_subject(
    "MsUser",
    "u_carol",
    @runtime.PiiErasureMode::Erase,
  )
  assert_eq(erase_rep.fact_rows_erased, 1)
  assert_true(
    ctrl.find_one(
      "MsTransfer",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("t_c_to_d")),
    )
    is None,
  )
  // Erase mode on u_alice deletes all 3 remaining transfer rows + 3 peer messages cleanly
  let erase_alice = ctrl.erase_subject(
    "MsUser",
    "u_alice",
    @runtime.PiiErasureMode::Erase,
  )
  assert_eq(erase_alice.fact_rows_erased, 6)
  assert_eq(ctrl.count("MsTransfer"), 0L)
  assert_eq(ctrl.find_relations("MsPeerMessage").length(), 0)
}

///|
async fn verify_pseudonymize_rsm_and_external_process_columns(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let user = @core.Entity::new("GovUser", properties=[
    @core.Property::string("name"),
  ])
  let job = @core.Entity::new("GovJob", properties=[
    @core.Property::string("owner_id"),
    @core.Property::string(
      "state",
      default_value=Some(@core.DefaultValueSpec::literal(Json::string("draft"))),
    ),
    @core.Property::int(
      "attempt_fence",
      default_value=Some(@core.DefaultValueSpec::literal(Json::number(0.0))),
    ),
    @core.Property::new(
      "rsm_actor_email",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
      nullable=true,
      sensitivity=@core.FieldSensitivity::Pii(
        subject_kind="GovUser",
        subject_key_path="owner_id",
      ),
    ),
    @core.Property::new(
      "ep_result_contact",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
      nullable=true,
      sensitivity=@core.FieldSensitivity::Pii(
        subject_kind="GovUser",
        subject_key_path="owner_id",
      ),
    ),
    @core.Property::new(
      "ep_secret_token",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
      nullable=true,
      sensitivity=@core.FieldSensitivity::SecretPii(
        subject_kind="GovUser",
        subject_key_path="owner_id",
      ),
    ),
    @core.Property::int("due_at_ms", nullable=true),
    @core.Property::new(
      "st_timeout_reason",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
      nullable=true,
      sensitivity=@core.FieldSensitivity::Pii(
        subject_kind="GovUser",
        subject_key_path="owner_id",
      ),
    ),
  ])
  let rsm = @core.RecordStateMachineSpec::new(
    state_property="state",
    states=[
      @core.StateNodeSpec::new("draft"),
      @core.StateNodeSpec::new("queued"),
      @core.StateNodeSpec::new("done"),
      @core.StateNodeSpec::new("expired"),
    ],
    initial_state="draft",
    transfers=[
      @core.RecordStateTransferSpec::new(
        current="draft",
        next="queued",
        trigger_record="GovTrigger",
        target_id_path="job_id",
        patch_fields=[
          @core.FieldPatchSpec::new(
            property="rsm_actor_email",
            expr=@core.FieldPatchExpr::EventPath("actor_email"),
          ),
        ],
      ),
    ],
    owned_properties=["rsm_actor_email"],
  )
  let trig = @core.Entity::new("GovTrigger", properties=[
    @core.Property::string("job_id"),
    @core.Property::string("actor_email"),
  ])
  let ep = @core.ExternalProcessSpec::new(
    name="gov_job_ep",
    host_entity="GovJob",
    attempt_fence_property="attempt_fence",
    outbox_topic="gov.jobs",
    state_property=Some("state"),
    trigger_state=Some("queued"),
    on_completed=[
      @core.FieldPatchSpec::new(
        property="state",
        expr=@core.FieldPatchExpr::literal(Json::string("done")),
      ),
      @core.FieldPatchSpec::new(
        property="ep_result_contact",
        expr=@core.FieldPatchExpr::OutcomePath("contact"),
      ),
      @core.FieldPatchSpec::new(
        property="ep_secret_token",
        expr=@core.FieldPatchExpr::OutcomePath("token"),
      ),
    ],
  )
  let st = @core.ScheduledTriggerSpec::new(
    name="gov_job_timeout",
    host_entity="GovJob",
    due_at_property="due_at_ms",
    on_due_patches=[
      @core.FieldPatchSpec::new(
        property="st_timeout_reason",
        expr=@core.FieldPatchExpr::literal(Json::string("timed_out")),
      ),
    ],
  )
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "v21_gov_pseudo",
      entities=[user, job, trig],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("rsm_gov_job"),
          target=@core.BindingTarget::Properties(record="GovJob", properties=[
            "state", "rsm_actor_email",
          ]),
          spec=@core.ComputationSpec::RecordStateMachine(rsm),
        ),
      ],
      external_processes=[ep],
      scheduled_triggers=[st],
    ),
  ])
  // Confirm Schema reports all 3 governed columns as derived_fields, NOT data_based_derived_fields!
  assert_true(schema.is_derived_field("GovJob", "rsm_actor_email"))
  assert_true(schema.is_derived_field("GovJob", "ep_result_contact"))
  assert_true(schema.is_derived_field("GovJob", "st_timeout_reason"))
  assert_true(!schema.is_data_based_derived_field("GovJob", "rsm_actor_email"))
  assert_true(
    !schema.is_data_based_derived_field("GovJob", "ep_result_contact"),
  )
  assert_true(
    !schema.is_data_based_derived_field("GovJob", "st_timeout_reason"),
  )

  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    @kernel.Cap::mint(),
    registry=idle_computations(),
  )
  ctrl.setup()

  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "GovUser",
      Map([
        ("id", @driver.SqlValue::Text("u_gov")),
        ("name", @driver.SqlValue::Text("Gov Owner")),
      ]),
    )
  let seed_events : Array[@storage.RecordMutationEvent] = []
  let _ = @driver.with_transaction(
    @kernel.Cap::mint(),
    driver,
    isolation=@driver.IsolationLevel::ReadCommitted,
    async fn(tx) {
      ctrl
      .storage(@kernel.Cap::mint())
      .create_in_tx(
        @kernel.Cap::mint(),
        tx,
        "GovJob",
        Map([
          ("id", @driver.SqlValue::Text("job_1")),
          ("owner_id", @driver.SqlValue::Text("u_gov")),
          ("state", @driver.SqlValue::Text("done")),
          ("attempt_fence", @driver.SqlValue::Int(1L)),
          ("rsm_actor_email", @driver.SqlValue::Text("actor@example.com")),
          ("ep_result_contact", @driver.SqlValue::Text("contact@example.com")),
          ("ep_secret_token", @driver.SqlValue::Text("ep_tok_secret_99")),
          ("st_timeout_reason", @driver.SqlValue::Text("timeout_for_u_gov")),
        ]),
        seed_events,
      )
    },
  )

  let rep = ctrl.erase_subject(
    "GovUser",
    "u_gov",
    @runtime.PiiErasureMode::Pseudonymize("[ANON_GOV]"),
  )
  assert_eq(rep.fact_rows_pseudonymized, 1)

  let raw_after = ctrl
    .storage(@kernel.Cap::mint())
    .find_one(
      driver,
      "GovJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("job_1")),
    )
    .unwrap()
  assert_eq(
    raw_after.get("rsm_actor_email"),
    Some(@driver.SqlValue::Text("[ANON_GOV]")),
  )
  assert_eq(
    raw_after.get("ep_result_contact"),
    Some(@driver.SqlValue::Text("[ANON_GOV]")),
  )
  assert_eq(
    raw_after.get("ep_secret_token"),
    Some(@driver.SqlValue::Text("[ANON_GOV]")),
  )
  assert_eq(
    raw_after.get("st_timeout_reason"),
    Some(@driver.SqlValue::Text("[ANON_GOV]")),
  )
  assert_eq(raw_after.get("state"), Some(@driver.SqlValue::Text("done")))
  assert_eq(raw_after.get("attempt_fence"), Some(@driver.SqlValue::Int(1L)))
}

///|
async fn verify_external_blob_and_context_hook_contract(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let user = @core.Entity::new("BlobUser", properties=[
    @core.Property::string("name"),
  ])
  let doc = @core.Entity::new("BlobDoc", properties=[
    @core.Property::string("owner_id"),
    @core.Property::string("title"),
    @core.Property::new(
      "owner_secret_ssn",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
      sensitivity=@core.FieldSensitivity::SecretPii(
        subject_kind="BlobUser",
        subject_key_path="owner_id",
      ),
    ),
    @core.Property::new(
      "passport_scan",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
      storage_mode=@core.StorageMode::ExternalBlobRef(max_inline_bytes=16),
      sensitivity=@core.FieldSensitivity::Pii(
        subject_kind="BlobUser",
        subject_key_path="owner_id",
      ),
    ),
    @core.Property::new(
      "secret_key_file",
      @core.PropertyKind::Scalar(@core.ScalarType::Bytes),
      nullable=true,
      storage_mode=@core.StorageMode::ExternalBlobRef(max_inline_bytes=16),
      sensitivity=@core.FieldSensitivity::SecretPii(
        subject_kind="BlobUser",
        subject_key_path="owner_id",
      ),
    ),
    @core.Property::string("counterparty_id"),
    @core.Property::new(
      "counterparty_scan",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
      storage_mode=@core.StorageMode::ExternalBlobRef(max_inline_bytes=16),
      sensitivity=@core.FieldSensitivity::Pii(
        subject_kind="BlobUser",
        subject_key_path="counterparty_id",
      ),
    ),
  ])
  let shared_att = @core.Relation::new(
    name=Some("BlobSharedAttachment"),
    source="BlobUser",
    source_property="sent_attachments",
    target="BlobUser",
    target_property="recv_attachments",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::new(
        "owner_blob",
        @core.PropertyKind::Scalar(@core.ScalarType::String),
        storage_mode=@core.StorageMode::ExternalBlobRef(max_inline_bytes=16),
        sensitivity=@core.FieldSensitivity::Pii(
          subject_kind="BlobUser",
          subject_key_path="source_id",
        ),
      ),
    ],
  )
  let schema = @core.Schema::compile([
    @core.SchemaModule::new("v21_blob_erase", entities=[user, doc], relations=[
      shared_att,
    ]),
  ])
  let blob_store = @storage.InMemoryBlobStore::new()
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    @kernel.Cap::mint(),
    blob_store=Some(blob_store),
  )
  let legacy_hook : LegacyFiveArgPiiHook = { should_fail: true, calls: [], }
  let ctx_hook : ContextAwarePiiHook = {
    blob_store,
    contexts: [],
    blobs_alive_in_tx: [],
  }
  ctrl.register_pii_erasure_hook(ctx_hook)
  ctrl.register_pii_erasure_hook(legacy_hook)
  ctrl.setup()

  for uid in ["u_b1", "u_b2", "u_b3"] {
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "BlobUser",
        Map([
          ("id", @driver.SqlValue::Text(uid)),
          ("name", @driver.SqlValue::Text("User-" + uid)),
        ]),
      )
  }

  let secret_bytes = @storage.utf8_encode_string(
    "PRIVATE_KEY_MATERIAL_FOR_U_B1_STRICTLY_SECRET_AND_OVER_16_BYTES",
  )
  let d1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "BlobDoc",
      Map([
        ("id", @driver.SqlValue::Text("doc_1")),
        ("owner_id", @driver.SqlValue::Text("u_b1")),
        ("title", @driver.SqlValue::Text("ID Scan B1")),
        ("owner_secret_ssn", @driver.SqlValue::Text("SSN-B1-999-888")),
        (
          "passport_scan",
          @driver.SqlValue::Text(
            "CONFIDENTIAL_PASSPORT_PAYLOAD_FOR_USER_B1_OVER_16_BYTES",
          ),
        ),
        ("secret_key_file", @driver.SqlValue::Bytes(secret_bytes)),
        ("counterparty_id", @driver.SqlValue::Text("u_b2")),
        (
          "counterparty_scan",
          @driver.SqlValue::Text(
            "CONFIDENTIAL_COUNTERPARTY_PAYLOAD_FOR_USER_B2_OVER_16_BYTES",
          ),
        ),
      ]),
    )
  let rel1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "BlobSharedAttachment",
      "u_b1",
      "u_b2",
      properties=Map([
        (
          "owner_blob",
          @driver.SqlValue::Text(
            "RELATION_ATTACHMENT_PAYLOAD_FOR_USER_B1_OVER_16_BYTES",
          ),
        ),
      ]),
    )
  let d3 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "BlobDoc",
      Map([
        ("id", @driver.SqlValue::Text("doc_3")),
        ("owner_id", @driver.SqlValue::Text("u_b3")),
        ("title", @driver.SqlValue::Text("ID Scan B3")),
        ("owner_secret_ssn", @driver.SqlValue::Text("SSN-B3-111-222")),
        (
          "passport_scan",
          @driver.SqlValue::Text(
            "CONFIDENTIAL_PASSPORT_PAYLOAD_FOR_USER_B3_FOR_ERASE_MODE",
          ),
        ),
        ("secret_key_file", @driver.SqlValue::Null),
        ("counterparty_id", @driver.SqlValue::Text("u_b2")),
        (
          "counterparty_scan",
          @driver.SqlValue::Text(
            "CONFIDENTIAL_COUNTERPARTY_PAYLOAD_FOR_USER_B2_DOC3_OVER_16",
          ),
        ),
      ]),
    )

  let u1_passport_desc = @storage.ExternalBlobDescriptor::parse(
    d1.get("passport_scan").unwrap().as_text().unwrap(),
  ).unwrap()
  let d1_raw = ctrl
    .storage(@kernel.Cap::mint())
    .find_one(
      driver,
      "BlobDoc",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("doc_1")),
    )
    .unwrap()
  let u1_secret_key_desc = match d1_raw.get("secret_key_file") {
    Some(@driver.SqlValue::Bytes(b)) =>
      @storage.ExternalBlobDescriptor::parse(
        @storage.utf8_decode_bytes(b).unwrap(),
      ).unwrap()
    _ => fail("expected offloaded ExternalBlobDescriptor in Bytes column")
  }
  let u2_counterparty_desc = @storage.ExternalBlobDescriptor::parse(
    d1.get("counterparty_scan").unwrap().as_text().unwrap(),
  ).unwrap()
  let u1_rel_desc = @storage.ExternalBlobDescriptor::parse(
    rel1.get("owner_blob").unwrap().as_text().unwrap(),
  ).unwrap()
  let u3_passport_desc = @storage.ExternalBlobDescriptor::parse(
    d3.get("passport_scan").unwrap().as_text().unwrap(),
  ).unwrap()

  assert_true(blob_store.contains(u1_passport_desc.uri))
  assert_true(blob_store.contains(u1_secret_key_desc.uri))
  assert_true(blob_store.contains(u1_rel_desc.uri))
  assert_true(blob_store.contains(u2_counterparty_desc.uri))
  assert_true(blob_store.contains(u3_passport_desc.uri))

  // --- Sub-test 1: PiiErasureHook failure MUST roll back DB AND preserve 100% of external blobs! ---
  let mut failed_on_hook = false
  try {
    let _ = ctrl.erase_subject(
      "BlobUser",
      "u_b1",
      @runtime.PiiErasureMode::Pseudonymize("[ANON]"),
    )
  } catch {
    @runtime.RuntimeError::ActionFailed(..) => failed_on_hook = true
    err => {
      let e : Error = err
      fail("unexpected error on hook failure rollback test: " + e.to_string())
    }
  }
  assert_true(failed_on_hook)
  assert_true(blob_store.contains(u1_passport_desc.uri))
  assert_true(
    @storage.ExternalBlobStore::get(blob_store, u1_passport_desc.uri) is Some(_),
  )
  assert_true(blob_store.contains(u1_secret_key_desc.uri))
  assert_true(blob_store.contains(u1_rel_desc.uri))
  // DB row also rolled back untouched
  let d1_after_rb = ctrl
    .storage(@kernel.Cap::mint())
    .find_one(
      driver,
      "BlobDoc",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("doc_1")),
    )
    .unwrap()
  assert_eq(
    d1_after_rb.get("passport_scan"),
    Some(@driver.SqlValue::Text(u1_passport_desc.to_json_string())),
  )

  // --- Sub-test 2: Successful Pseudonymize invokes BOTH legacy & context hooks and deletes blobs strictly post-commit ---
  legacy_hook.should_fail = false
  legacy_hook.calls.clear()
  ctx_hook.contexts.clear()
  ctx_hook.blobs_alive_in_tx.clear()

  let pseudo_rep = ctrl.erase_subject(
    "BlobUser",
    "u_b1",
    @runtime.PiiErasureMode::Pseudonymize("[ANON]"),
  )
  assert_eq(pseudo_rep.fact_rows_pseudonymized, 2) // BlobSharedAttachment + BlobDoc
  // Legacy 5-arg hook invoked via default `on_erase_subject_with_context` forwarding
  assert_eq(legacy_hook.calls.length(), 1)
  assert_eq(legacy_hook.calls[0].0, "BlobUser")
  assert_eq(legacy_hook.calls[0].1, "u_b1")
  assert_eq(
    legacy_hook.calls[0].2,
    @runtime.PiiErasureMode::Pseudonymize("[ANON]"),
  )
  // Context-aware hook received redacted pre-erasure snapshots & deduplicated external_blobs
  assert_eq(ctx_hook.contexts.length(), 1)
  let hctx = ctx_hook.contexts[0]
  assert_eq(hctx.subject_kind, "BlobUser")
  assert_eq(hctx.subject_id, "u_b1")
  assert_eq(hctx.before_snapshots.length(), 2)
  // Check BlobDoc snapshot has non-secret `title` preserved & `@secret`/`SecretPii` columns stripped!
  let mut saw_doc_snap = false
  let mut saw_rel_snap = false
  for snap in hctx.before_snapshots {
    if snap.record_name == "BlobDoc" && !snap.is_relation {
      saw_doc_snap = true
      assert_eq(snap.record_id, "doc_1")
      assert_eq(
        snap.record.get("title"),
        Some(@driver.SqlValue::Text("ID Scan B1")),
      )
      assert_true(snap.record.get("owner_secret_ssn") is None)
      assert_true(snap.record.get("secret_key_file") is None)
      assert_true(!snap.affected_columns.contains("counterparty_scan"))
      assert_true(snap.affected_columns.contains("passport_scan"))
    } else if snap.record_name == "BlobSharedAttachment" && snap.is_relation {
      saw_rel_snap = true
      assert_true(snap.affected_columns.contains("owner_blob"))
    }
  }
  assert_true(saw_doc_snap)
  assert_true(saw_rel_snap)
  // Exactly 3 deduplicated blobs scheduled (passport_scan, secret_key_file, owner_blob); counterparty NOT included
  assert_eq(hctx.external_blobs.length(), 3)
  let ctx_uris = hctx.external_blobs.map(fn(d) { d.uri })
  assert_true(ctx_uris.contains(u1_passport_desc.uri))
  assert_true(ctx_uris.contains(u1_secret_key_desc.uri))
  assert_true(ctx_uris.contains(u1_rel_desc.uri))
  assert_true(!ctx_uris.contains(u2_counterparty_desc.uri))
  // Proves blobs were STILL alive during Phase E inside tx (strict post-commit deletion!)
  assert_eq(ctx_hook.blobs_alive_in_tx, [true, true, true])
  // Proves ALL 3 blobs were reclaimed AFTER COMMIT, while counterparty blob survived!
  assert_true(!blob_store.contains(u1_passport_desc.uri))
  assert_true(
    @storage.ExternalBlobStore::get(blob_store, u1_passport_desc.uri) is None,
  )
  assert_true(!blob_store.contains(u1_secret_key_desc.uri))
  assert_true(!blob_store.contains(u1_rel_desc.uri))
  assert_true(blob_store.contains(u2_counterparty_desc.uri))

  // Verify DB state: u_b1 columns pseudonymized, counterparty_scan untouched!
  let d1_after = ctrl
    .storage(@kernel.Cap::mint())
    .find_one(
      driver,
      "BlobDoc",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("doc_1")),
    )
    .unwrap()
  assert_eq(
    d1_after.get("passport_scan"),
    Some(@driver.SqlValue::Text("[ANON]")),
  )
  assert_eq(d1_after.get("secret_key_file"), Some(@driver.SqlValue::Null))
  assert_eq(
    d1_after.get("counterparty_scan"),
    Some(@driver.SqlValue::Text(u2_counterparty_desc.to_json_string())),
  )

  // --- Sub-test 3: Erase mode collects & reclaims u_b3's blob strictly post-commit ---
  ctx_hook.contexts.clear()
  ctx_hook.blobs_alive_in_tx.clear()
  let erase_rep = ctrl.erase_subject(
    "BlobUser",
    "u_b3",
    @runtime.PiiErasureMode::Erase,
  )
  assert_eq(erase_rep.fact_rows_erased, 1)
  assert_eq(ctx_hook.contexts.length(), 1)
  assert_eq(ctx_hook.contexts[0].external_blobs.length(), 1)
  assert_eq(ctx_hook.contexts[0].external_blobs[0].uri, u3_passport_desc.uri)
  assert_eq(ctx_hook.blobs_alive_in_tx, [true])
  assert_true(!blob_store.contains(u3_passport_desc.uri))
  assert_true(
    @storage.ExternalBlobStore::get(blob_store, u3_passport_desc.uri) is None,
  )
}

///|
async fn verify_external_blob_not_deleted_is_told_beside_the_erasure(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let user = @core.Entity::new("BlobErrUser", properties=[
    @core.Property::string("name"),
  ])
  let doc = @core.Entity::new("BlobErrDoc", properties=[
    @core.Property::string("owner_id"),
    @core.Property::new(
      "scan",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
      storage_mode=@core.StorageMode::ExternalBlobRef(max_inline_bytes=8),
      sensitivity=@core.FieldSensitivity::Pii(
        subject_kind="BlobErrUser",
        subject_key_path="owner_id",
      ),
    ),
  ])
  let schema = @core.Schema::compile([
    @core.SchemaModule::new("v21_blob_del_err", entities=[user, doc]),
  ])
  let failing_store : FailingDeleteBlobStore = {
    inner: @storage.InMemoryBlobStore::new(),
    fail_delete: true,
  }
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    @kernel.Cap::mint(),
    blob_store=Some(failing_store),
  )
  ctrl.setup()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "BlobErrUser",
      Map([
        ("id", @driver.SqlValue::Text("u_err")),
        ("name", @driver.SqlValue::Text("Err User")),
      ]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "BlobErrDoc",
      Map([
        ("id", @driver.SqlValue::Text("doc_err")),
        ("owner_id", @driver.SqlValue::Text("u_err")),
        (
          "scan",
          @driver.SqlValue::Text("PAYLOAD_EXCEEDING_8_BYTES_FOR_DELETE_ERROR"),
        ),
      ]),
    )
  let scan = ctrl.find_records("BlobErrDoc")[0]
    .get("scan")
    .unwrap()
    .as_text()
    .unwrap()
  let blob = @storage.ExternalBlobDescriptor::parse(scan).unwrap().uri
  let report = ctrl.erase_subject(
    "BlobErrUser",
    "u_err",
    @runtime.PiiErasureMode::Erase,
  )
  assert_eq(report.fact_rows_erased, 1)
  assert_eq(ctrl.find_records("BlobErrDoc").length(), 0)
  assert_true(failing_store.inner.contains(blob))
  assert_eq(report.post_commit_failures.length(), 1)
  assert_eq(report.post_commit_failures[0].name, "external_blob_delete")
  assert_true(report.post_commit_failures[0].message.contains(blob))
}

///|
async fn verify_action_relation_write_secret_sanitization(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let node = @core.Entity::new("SecRelNode", properties=[
    @core.Property::string("label"),
  ])
  let edge = @core.Relation::new(
    name=Some("SecRelEdge"),
    source="SecRelNode",
    source_property="out_edges",
    target="SecRelNode",
    target_property="in_edges",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::new(
        "edge_secret",
        @core.PropertyKind::Scalar(@core.ScalarType::String),
        sensitivity=@core.FieldSensitivity::SecretPii(
          subject_kind="SecRelNode",
          subject_key_path="source_id",
        ),
      ),
    ],
  )
  let inter = @core.Interaction::public(
    name="link_secret_nodes",
    action=@core.Action::new("link_secret_nodes", kind=@core.ActionKind::Create),
  )
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "v21_sec_rel_action",
      entities=[node],
      relations=[edge],
      interactions=[inter],
    ),
  ])
  let ctrl = @runtime.Controller::new(schema, driver, @kernel.Cap::mint())
  let secret_val = "REL_SUPER_SECRET_TOKEN_XYZ_777"
  ctrl.register_action("link_secret_nodes", async fn(wctx, _ctx) {
    let _ = wctx.create_relation(
      "SecRelEdge",
      "n1",
      "n2",
      properties=Map([("edge_secret", @driver.SqlValue::Text(secret_val))]),
    )
    raise @runtime.RuntimeError::ActionFailed(
      interaction="link_secret_nodes",
      message="upstream failed while attaching " + secret_val,
    )
  })
  ctrl.setup()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "SecRelNode",
      Map([
        ("id", @driver.SqlValue::Text("n1")),
        ("label", @driver.SqlValue::Text("N1")),
      ]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "SecRelNode",
      Map([
        ("id", @driver.SqlValue::Text("n2")),
        ("label", @driver.SqlValue::Text("N2")),
      ]),
    )
  let mut caught_sanitized = false
  try {
    let _ = ctrl.dispatch(
      "link_secret_nodes",
      @runtime.InteractionContext::new(),
    )
  } catch {
    @runtime.RuntimeError::ActionFailed(message~, ..) => {
      assert_true(!message.contains(secret_val))
      assert_true(message.contains("[REDACTED]"))
      caught_sanitized = true
    }
    err => {
      let e : Error = err
      fail("expected sanitized ActionFailed error, got: " + e.to_string())
    }
  }
  assert_true(caught_sanitized)
}

///|
async test "erase_subject multi-subject (record_name, subject_key_path) bucketing isolation (SQLite)" {
  let drv = @driver.SqliteDriver::open_memory()
  verify_multi_subject_bucketing_isolation(drv)
  @driver.DatabaseDriver::close(drv)
}

///|
async test "erase_subject multi-subject (record_name, subject_key_path) bucketing isolation (PostgreSQL)" {
  @driver.with_isolated_pg_db("v21_ms_bucket_pg", async fn(pg) {
    verify_multi_subject_bucketing_isolation(pg)
  })
}

///|
async test "erase_subject Pseudonymize overwrites RSM, ExternalProcess, and ScheduledTrigger governed columns (SQLite)" {
  let drv = @driver.SqliteDriver::open_memory()
  verify_pseudonymize_rsm_and_external_process_columns(drv)
  @driver.DatabaseDriver::close(drv)
}

///|
async test "erase_subject Pseudonymize overwrites RSM, ExternalProcess, and ScheduledTrigger governed columns (PostgreSQL)" {
  @driver.with_isolated_pg_db("v21_gov_pseudo_pg", async fn(pg) {
    verify_pseudonymize_rsm_and_external_process_columns(pg)
  })
}

///|
async test "erase_subject ExternalBlobRef post-commit reclamation, rollback preservation, and PiiErasureHookContext (SQLite)" {
  let drv = @driver.SqliteDriver::open_memory()
  verify_external_blob_and_context_hook_contract(drv)
  @driver.DatabaseDriver::close(drv)
}

///|
async test "erase_subject ExternalBlobRef post-commit reclamation, rollback preservation, and PiiErasureHookContext (PostgreSQL)" {
  @driver.with_isolated_pg_db("v21_blob_hook_pg", async fn(pg) {
    verify_external_blob_and_context_hook_contract(pg)
  })
}

///|
async test "erase_subject tells of an external blob it could not delete beside the committed erasure (SQLite)" {
  let drv = @driver.SqliteDriver::open_memory()
  verify_external_blob_not_deleted_is_told_beside_the_erasure(drv)
  @driver.DatabaseDriver::close(drv)
}

///|
async test "ActionWriteContext relation write secret sanitization (SQLite)" {
  let drv = @driver.SqliteDriver::open_memory()
  verify_action_relation_write_secret_sanitization(drv)
  @driver.DatabaseDriver::close(drv)
}
