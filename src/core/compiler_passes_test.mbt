///|
/// Backward-inference compiler passes verification suite:
/// - Pass 1..Pass 6 positive & negative matrices (conflict errors, liveness, auto-upgrade,
///   four-dimensional routing, pre-update `live_old_columns`, `@secret`/`@pii`/`ExternalBlobRef`,
///   automatic secondary index synthesis & left-prefix subsumption, static isolation & replica routing,
/// legacy cyclic schema safety, and explainable diagnostics);
/// - 40-seed deterministic `mulberry32` multi-module schema invariant checker.

///|
priv struct Prng {
  mut state : UInt32
}

///|
fn Prng::new(seed : Int32) -> Prng {
  { state: seed.reinterpret_as_uint(), }
}

///|
fn Prng::next_u32(self : Prng) -> UInt32 {
  // mulberry32 deterministic generator
  self.state = self.state + 0x6D2B79F5U
  let mut t = self.state
  t = (t ^ (t >> 15)) * (t | 1U)
  t = t ^ (t + (t ^ (t >> 7)) * (t | 61U))
  t ^ (t >> 14)
}

///|
fn Prng::next_bool(self : Prng) -> Bool {
  (self.next_u32() & 1U) == 1U
}

///|
fn compile_err(modules : Array[@core.SchemaModule]) -> @core.SchemaError? {
  try {
    let _ = @core.Schema::compile(modules)
    None
  } catch {
    e => Some(e)
  }
}

///|
fn has_index_covering_columns(
  record_name : String,
  target_cols : Array[String],
  explicit_btree_full : Array[(String, Array[String])],
  inferred : Array[@core.InferredIndexSpec],
) -> Bool {
  let check_cols = fn(cov : Array[String]) -> Bool {
    if cov.length() < target_cols.length() {
      return false
    }
    for i = 0; i < target_cols.length(); i = i + 1 {
      if cov[i] != target_cols[i] {
        return false
      }
    }
    true
  }
  for pair in explicit_btree_full {
    if pair.0 == record_name && check_cols(pair.1) {
      return true
    }
  }
  for inf in inferred {
    if inf.owner_record == record_name &&
      inf.index.where_clause is None &&
      inf.index.index_method == @core.IndexMethod::BTree &&
      check_cols([..inf.index.columns]) {
      return true
    }
  }
  false
}

///|
fn cols_is_left_prefix(prefix : Array[String], full : Array[String]) -> Bool {
  if full.length() < prefix.length() {
    return false
  }
  for i = 0; i < prefix.length(); i = i + 1 {
    if full[i] != prefix[i] {
      return false
    }
  }
  true
}

///|
test "Compiler Pass 1: Get read-only fast path, auto-upgrade via external binding/ports, locks, audit, telemetry, and ephemeral" {
  let doc = @core.Entity::new("Document", properties=[
    @core.Property::string("title"),
    @core.Property::int("read_count"),
    @core.Property::string("status"),
  ])
  let job = @core.Entity::new("ReportJob", properties=[
    @core.Property::string("state"),
    @core.Property::int("attempt_fence"),
  ])

  let get_doc = @core.Interaction::public(
    name="GetDoc",
    action=@core.Action::new("get", kind=@core.ActionKind::Get),
    data=Some(@core.Data::new("Document")),
    read_consistency=@core.ReadConsistency::Replica(max_staleness_ms=Some(500L)),
  )
  let list_docs = @core.Interaction::public(
    name="ListDocs",
    action=@core.Action::new("list", kind=@core.ActionKind::Get),
    data=Some(@core.Data::new("Document")),
  )
  let get_locked = @core.Interaction::new(
    name="GetDocLocked",
    action=@core.Action::new("get_locked", kind=@core.ActionKind::Get),
    data=Some(@core.Data::new("Document")),
  )
  let get_idempotent = @core.Interaction::public(
    name="GetDocIdempotent",
    action=@core.Action::new("get_idem", kind=@core.ActionKind::Get),
    data=Some(@core.Data::new("Document")),
    idempotency=Some(@core.IdempotencySpec::new("payload.requestId")),
  )
  let get_audited = @core.Interaction::public(
    name="GetDocAudited",
    action=@core.Action::new("get_audit", kind=@core.ActionKind::Get),
    data=Some(@core.Data::new("Document")),
    persistence=@core.EventPersistence::TransactionalAudit(
      capture_result_ids=true,
      retention_ttl_ms=Some(86400000L),
    ),
  )
  let get_telemetry = @core.Interaction::public(
    name="GetDocTelemetry",
    action=@core.Action::new("get_tel", kind=@core.ActionKind::Get),
    data=Some(@core.Data::new("Document")),
    persistence=@core.EventPersistence::TelemetryStream,
    read_consistency=@core.ReadConsistency::Replica(max_staleness_ms=None),
  )
  let get_for_outbox = @core.Interaction::public(
    name="GetDocForOutbox",
    action=@core.Action::new("get_ob", kind=@core.ActionKind::Get),
    data=Some(@core.Data::new("Document")),
  )
  let get_for_ep = @core.Interaction::public(
    name="GetDocForEp",
    action=@core.Action::new("get_ep", kind=@core.ActionKind::Get),
    data=Some(@core.Data::new("Document")),
  )
  let write_ephemeral = @core.Interaction::public(
    name="TouchCursor",
    action=@core.Action::new("touch", kind=@core.ActionKind::Update),
    data=Some(@core.Data::new("Document")),
    persistence=@core.EventPersistence::Ephemeral,
  )
  let write_default = @core.Interaction::public(
    name="CreateDoc",
    action=@core.Action::new("create", kind=@core.ActionKind::Create),
    data=Some(@core.Data::new("Document")),
  )
  let write_telemetry = @core.Interaction::public(
    name="PingDoc",
    action=@core.Action::new("ping", kind=@core.ActionKind::Update),
    data=Some(@core.Data::new("Document")),
    persistence=@core.EventPersistence::TelemetryStream,
  )

  let policy_mod = @core.SchemaModule::new("policies", policy_bindings=[
    @core.PolicyBinding::new(
      interaction_name="GetDocLocked",
      conditions=@core.Conditions::single(
        @core.Condition::new(
          "lock_doc",
          handler_name=Some("check_doc_access"),
          admission_snapshot=Some(
            @core.AdmissionSnapshot::new([
              @core.AdmissionLockMode::RecordLock(
                record_name="Document",
                id_path="payload.docId",
                attribute_query=["id"],
              ),
            ]),
          ),
        ),
      ),
    ),
  ])

  let vocab_mod = @core.SchemaModule::new(
    "vocab",
    entities=[doc, job],
    interactions=[
      get_doc, list_docs, get_locked, get_idempotent, get_audited, get_telemetry,
      get_for_outbox, get_for_ep, write_ephemeral, write_default, write_telemetry,
    ],
    event_sources=[
      @core.EventSource::new("DocWebhook", "Document"),
      @core.EventSource::new(
        "DocEphemeralHook",
        "Document",
        persistence=@core.EventPersistence::Ephemeral,
      ),
      @core.EventSource::new(
        "DocTelemetryHook",
        "Document",
        persistence=@core.EventPersistence::TelemetryStream,
      ),
    ],
  )

  // Phase A: Before attaching external ComputationBinding on GetDoc -> GetDoc is ReadOnlyQuery + Replica!
  let base_schema = @core.Schema::compile([vocab_mod, policy_mod])
  let base_plan = base_schema.plan()

  let p_get_doc = base_plan.find_interaction_plan("GetDoc").unwrap()
  assert_eq(p_get_doc.execution_mode, @core.ExecutionMode::ReadOnlyQuery)
  assert_eq(p_get_doc.persist_interaction_event, false)
  assert_eq(p_get_doc.run_retention_hook, false)
  assert_eq(p_get_doc.skip_scheduler_wakeup, true)
  assert_eq(p_get_doc.isolation, @core.ExecutionIsolation::ReadOnly)
  assert_eq(p_get_doc.route_to_read_replica, true)
  assert_eq(p_get_doc.retain_payload_after_commit, false)

  let p_list = base_plan.find_interaction_plan("ListDocs").unwrap()
  assert_eq(p_list.execution_mode, @core.ExecutionMode::ReadOnlyQuery)
  assert_eq(p_list.persist_interaction_event, false)
  assert_eq(p_list.route_to_read_replica, false)
  assert_eq(p_list.skip_scheduler_wakeup, true)

  // Get with AdmissionSnapshot lock from external PolicyBinding -> TransactionalRead, persist=false
  let p_locked = base_plan.find_interaction_plan("GetDocLocked").unwrap()
  assert_eq(p_locked.execution_mode, @core.ExecutionMode::TransactionalRead)
  assert_eq(p_locked.persist_interaction_event, false)
  assert_eq(p_locked.run_retention_hook, false)
  assert_eq(p_locked.isolation, @core.ExecutionIsolation::ReadCommitted)
  assert_eq(p_locked.route_to_read_replica, false)

  // Get with IdempotencySpec -> TransactionalRead, persist=false, retain_payload=true
  let p_idem = base_plan.find_interaction_plan("GetDocIdempotent").unwrap()
  assert_eq(p_idem.execution_mode, @core.ExecutionMode::TransactionalRead)
  assert_eq(p_idem.persist_interaction_event, false)
  assert_eq(p_idem.retain_payload_after_commit, true)

  // Get with TransactionalAudit -> TransactionalWrite, persist=true, capture_result_ids=true, skip_scheduler=true
  let p_audit = base_plan.find_interaction_plan("GetDocAudited").unwrap()
  assert_eq(p_audit.execution_mode, @core.ExecutionMode::TransactionalWrite)
  assert_eq(p_audit.persist_interaction_event, true)
  assert_eq(p_audit.capture_result_ids, true)
  assert_eq(p_audit.audit_retention_ttl_ms, Some(86400000L))
  assert_eq(p_audit.skip_scheduler_wakeup, true)

  // Get with TelemetryStream -> ReadOnlyQuery, persist=false, emit_telemetry=true, replica=true
  let p_tel = base_plan.find_interaction_plan("GetDocTelemetry").unwrap()
  assert_eq(p_tel.execution_mode, @core.ExecutionMode::ReadOnlyQuery)
  assert_eq(p_tel.persist_interaction_event, false)
  assert_eq(p_tel.emit_telemetry, true)
  assert_eq(p_tel.route_to_read_replica, true)
  assert_eq(p_tel.retain_payload_after_commit, true)

  // Write Ephemeral -> TransactionalWrite, persist=false
  let p_w_eph = base_plan.find_interaction_plan("TouchCursor").unwrap()
  assert_eq(p_w_eph.execution_mode, @core.ExecutionMode::TransactionalWrite)
  assert_eq(p_w_eph.persist_interaction_event, false)
  assert_eq(p_w_eph.retain_payload_after_commit, false)

  // Write Auto -> TransactionalWrite, persist=true
  let p_w_def = base_plan.find_interaction_plan("CreateDoc").unwrap()
  assert_eq(p_w_def.execution_mode, @core.ExecutionMode::TransactionalWrite)
  assert_eq(p_w_def.persist_interaction_event, true)

  // Write TelemetryStream without consumers -> persist=false, emit_telemetry=true
  let p_w_tel = base_plan.find_interaction_plan("PingDoc").unwrap()
  assert_eq(p_w_tel.persist_interaction_event, false)
  assert_eq(p_w_tel.emit_telemetry, true)

  // EventSource plans
  let es_auto = base_plan.find_event_source_plan("DocWebhook").unwrap()
  assert_eq(es_auto.persist_event, true)
  assert_eq(es_auto.skip_scheduler_wakeup, true)
  let es_eph = base_plan.find_event_source_plan("DocEphemeralHook").unwrap()
  assert_eq(es_eph.persist_event, false)
  let es_tel = base_plan.find_event_source_plan("DocTelemetryHook").unwrap()
  assert_eq(es_tel.persist_event, false)
  assert_eq(es_tel.emit_telemetry, true)

  // Phase B: Attach external ComputationBinding subscribing to GetDoc + Outbox on GetDocForOutbox + ExternalProcess on GetDocForEp
  let rules_mod = @core.SchemaModule::new(
    "analytics",
    computation_bindings=[
      @core.ComputationBinding::new(
        id=Some("doc_read_counter"),
        target=@core.BindingTarget::Property(
          record="Document",
          property="read_count",
        ),
        spec=@core.ComputationSpec::Count(
          @core.CountSpec::new(
            record_name=@core.interaction_event_entity_name,
            match_exp=Some(
              @core.BoolExp::atom(
                "interaction_name",
                @core.MatchOp::eq(Json::string("GetDoc")),
              ),
            ),
          ),
        ),
      ),
    ],
    outboxes=[
      @core.OutboxSpec::new(
        name="ob_get_doc",
        topic="doc.viewed",
        source_record="Document",
        interaction_names=["GetDocForOutbox"],
      ),
    ],
    external_processes=[
      @core.ExternalProcessSpec::new(
        name="ep_get_doc",
        host_entity="ReportJob",
        attempt_fence_property="attempt_fence",
        outbox_topic="report.gen",
        trigger_interaction_names=["GetDocForEp"],
      ),
    ],
  )
  let upgraded_schema = @core.Schema::compile([vocab_mod, policy_mod, rules_mod])
  let up_plan = upgraded_schema.plan()

  // GetDoc auto-upgraded without touching vocab_mod!
  let up_get_doc = up_plan.find_interaction_plan("GetDoc").unwrap()
  assert_eq(up_get_doc.execution_mode, @core.ExecutionMode::TransactionalWrite)
  assert_eq(up_get_doc.persist_interaction_event, true)
  assert_eq(up_get_doc.run_retention_hook, true)
  assert_eq(up_get_doc.skip_scheduler_wakeup, false)
  assert_eq(up_get_doc.isolation, @core.ExecutionIsolation::ReadCommitted)
  assert_eq(up_get_doc.route_to_read_replica, false)
  assert_eq(up_get_doc.direct_subscriber_ids, ["doc_read_counter"])
  assert_eq(up_get_doc.reachable_computation_ids, ["doc_read_counter"])

  // Unsubscribed sibling ListDocs stays zero-write ReadOnlyQuery!
  let up_list = up_plan.find_interaction_plan("ListDocs").unwrap()
  assert_eq(up_list.execution_mode, @core.ExecutionMode::ReadOnlyQuery)
  assert_eq(up_list.persist_interaction_event, false)
  assert_eq(up_list.skip_scheduler_wakeup, true)

  // Outbox & ExternalProcess consumers also auto-upgrade their target Get interactions
  let up_ob = up_plan.find_interaction_plan("GetDocForOutbox").unwrap()
  assert_eq(up_ob.execution_mode, @core.ExecutionMode::TransactionalWrite)
  assert_eq(up_ob.persist_interaction_event, true)
  assert_eq(up_ob.direct_subscriber_ids, ["outbox:ob_get_doc"])

  let up_ep = up_plan.find_interaction_plan("GetDocForEp").unwrap()
  assert_eq(up_ep.execution_mode, @core.ExecutionMode::TransactionalWrite)
  assert_eq(up_ep.persist_interaction_event, true)
  assert_eq(up_ep.direct_subscriber_ids, ["external_process:ep_get_doc"])
}

///|
test "Compiler Pass 1 negative matrix: ConflictingPersistenceAnnotation and ConflictingReadConsistencyAnnotation" {
  let doc = @core.Entity::new("Document", properties=[
    @core.Property::string("status"),
    @core.Property::int("attempt_fence"),
  ])
  let eph_it = @core.Interaction::public(
    name="EphAction",
    action=@core.Action::new("eph", kind=@core.ActionKind::Create),
    data=Some(@core.Data::new("Document")),
    persistence=@core.EventPersistence::Ephemeral,
  )

  // 1. Ephemeral + StateMachine subscriber -> ConflictingPersistenceAnnotation
  let sm_err = compile_err([
    @core.SchemaModule::new("m1", entities=[doc], interactions=[eph_it]),
    @core.SchemaModule::new("m2", computation_bindings=[
      @core.ComputationBinding::new(
        target=@core.BindingTarget::Property(
          record="Document",
          property="status",
        ),
        spec=@core.ComputationSpec::StateMachine(
          @core.StateMachineSpec::new(
            states=[
              @core.StateNodeSpec::new("a"),
              @core.StateNodeSpec::new("b"),
            ],
            initial_state="a",
            transfers=[
              @core.StateTransferSpec::new(
                current="a",
                next="b",
                trigger_record=@core.interaction_event_entity_name,
                target_id_path="payload.id",
                trigger_match=Some(
                  @core.BoolExp::atom(
                    "interaction_name",
                    @core.MatchOp::eq(Json::string("EphAction")),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ]),
  ])
  match sm_err {
    Some(@core.SchemaError::ConflictingPersistenceAnnotation(interaction~, ..)) =>
      assert_eq(interaction, "EphAction")
    _ => fail("expected ConflictingPersistenceAnnotation for StateMachine")
  }

  // 2. Ephemeral + OutboxSpec subscriber -> ConflictingPersistenceAnnotation
  let ob_err = compile_err([
    @core.SchemaModule::new("m1", entities=[doc], interactions=[eph_it], outboxes=[
      @core.OutboxSpec::new(
        name="ob_eph",
        topic="t",
        source_record="Document",
        interaction_names=["EphAction"],
      ),
    ]),
  ])
  match ob_err {
    Some(@core.SchemaError::ConflictingPersistenceAnnotation(interaction~, ..)) =>
      assert_eq(interaction, "EphAction")
    _ => fail("expected ConflictingPersistenceAnnotation for OutboxSpec")
  }

  // 3. Ephemeral + ExternalProcessSpec subscriber -> ConflictingPersistenceAnnotation
  let ep_err = compile_err([
    @core.SchemaModule::new("m1", entities=[doc], interactions=[eph_it], external_processes=[
      @core.ExternalProcessSpec::new(
        name="ep_eph",
        host_entity="Document",
        attempt_fence_property="attempt_fence",
        outbox_topic="t",
        trigger_interaction_names=["EphAction"],
      ),
    ]),
  ])
  match ep_err {
    Some(@core.SchemaError::ConflictingPersistenceAnnotation(interaction~, ..)) =>
      assert_eq(interaction, "EphAction")
    _ =>
      fail("expected ConflictingPersistenceAnnotation for ExternalProcessSpec")
  }

  // 4. Ephemeral + RecordMutationSideEffect on _InteractionEvent_ -> ConflictingPersistenceAnnotation
  let se_err = compile_err([
    @core.SchemaModule::new("m1", entities=[doc], interactions=[eph_it], side_effects=[
      @core.RecordMutationSideEffect::new(
        name="se_ev",
        record_name=@core.interaction_event_entity_name,
        handler_name="on_ev",
        mutation_types=[@core.MutationEventKind::Create],
      ),
    ]),
  ])
  match se_err {
    Some(@core.SchemaError::ConflictingPersistenceAnnotation(interaction~, ..)) =>
      assert_eq(interaction, "EphAction")
    _ =>
      fail(
        "expected ConflictingPersistenceAnnotation for RecordMutationSideEffect",
      )
  }

  // 5. Ephemeral EventSource + active consumer -> ConflictingPersistenceAnnotation
  let es_err = compile_err([
    @core.SchemaModule::new(
      "m1",
      entities=[doc],
      event_sources=[
        @core.EventSource::new(
          "EphHook",
          "Document",
          persistence=@core.EventPersistence::Ephemeral,
        ),
      ],
      outboxes=[
        @core.OutboxSpec::new(
          name="ob_doc",
          topic="doc.created",
          source_record="Document",
          mutation_types=[@core.MutationEventKind::Create],
        ),
      ],
    ),
  ])
  match es_err {
    Some(@core.SchemaError::ConflictingPersistenceAnnotation(interaction~, ..)) =>
      assert_eq(interaction, "EphHook")
    _ => fail("expected ConflictingPersistenceAnnotation for EventSource")
  }

  // 6. Get + Replica + inline AdmissionSnapshot -> ConflictingReadConsistencyAnnotation
  let lock_snap = @core.AdmissionSnapshot::new([
    @core.AdmissionLockMode::RecordLock(
      record_name="Document",
      id_path="payload.id",
      attribute_query=["id"],
    ),
  ])
  let rep_lock_err = compile_err([
    @core.SchemaModule::new("m1", entities=[doc], interactions=[
      @core.Interaction::public(
        name="GetRepLock",
        action=@core.Action::new("get", kind=@core.ActionKind::Get),
        data=Some(@core.Data::new("Document")),
        admission_snapshot=Some(lock_snap),
        read_consistency=@core.ReadConsistency::Replica(
          max_staleness_ms=Some(100L),
        ),
      ),
    ]),
  ])
  match rep_lock_err {
    Some(
      @core.SchemaError::ConflictingReadConsistencyAnnotation(interaction~, ..),
    ) => assert_eq(interaction, "GetRepLock")
    _ => fail("expected ConflictingReadConsistencyAnnotation for inline lock")
  }

  // 7. Get + Replica + external PolicyBinding lock -> ConflictingReadConsistencyAnnotation
  let rep_pb_err = compile_err([
    @core.SchemaModule::new("m1", entities=[doc], interactions=[
      @core.Interaction::new(
        name="GetRepPolicyLock",
        action=@core.Action::new("get", kind=@core.ActionKind::Get),
        data=Some(@core.Data::new("Document")),
        read_consistency=@core.ReadConsistency::Replica(max_staleness_ms=None),
      ),
    ]),
    @core.SchemaModule::new("m2", policy_bindings=[
      @core.PolicyBinding::new(
        interaction_name="GetRepPolicyLock",
        conditions=@core.Conditions::single(
          @core.Condition::new(
            "c1",
            handler_name=Some("guard"),
            admission_snapshot=Some(lock_snap),
          ),
        ),
      ),
    ]),
  ])
  match rep_pb_err {
    Some(
      @core.SchemaError::ConflictingReadConsistencyAnnotation(interaction~, ..),
    ) => assert_eq(interaction, "GetRepPolicyLock")
    _ =>
      fail(
        "expected ConflictingReadConsistencyAnnotation for external PolicyBinding lock",
      )
  }

  // 8. Get + Replica + IdempotencySpec -> ConflictingReadConsistencyAnnotation
  let rep_idem_err = compile_err([
    @core.SchemaModule::new("m1", entities=[doc], interactions=[
      @core.Interaction::public(
        name="GetRepIdem",
        action=@core.Action::new("get", kind=@core.ActionKind::Get),
        data=Some(@core.Data::new("Document")),
        idempotency=Some(@core.IdempotencySpec::new("payload.reqId")),
        read_consistency=@core.ReadConsistency::Replica(max_staleness_ms=None),
      ),
    ]),
  ])
  match rep_idem_err {
    Some(
      @core.SchemaError::ConflictingReadConsistencyAnnotation(interaction~, ..),
    ) => assert_eq(interaction, "GetRepIdem")
    _ =>
      fail("expected ConflictingReadConsistencyAnnotation for IdempotencySpec")
  }

  // 9. Ephemeral + Transform(EventTrack) & Custom(event_deps) -> ConflictingPersistenceAnnotation
  let tr_err = compile_err([
    @core.SchemaModule::new("m1", entities=[doc], interactions=[eph_it]),
    @core.SchemaModule::new("m2", computation_bindings=[
      @core.ComputationBinding::new(
        target=@core.BindingTarget::Entity("Document"),
        spec=@core.ComputationSpec::Transform(
          @core.TransformSpec::new(
            track=@core.TransformTrack::EventTrack(event_deps=[
              @core.EventDepSpec::new("ev", @core.interaction_event_entity_name),
            ]),
            callback_name="cb",
          ),
        ),
      ),
    ]),
  ])
  match tr_err {
    Some(@core.SchemaError::ConflictingPersistenceAnnotation(interaction~, ..)) =>
      assert_eq(interaction, "EphAction")
    _ =>
      fail(
        "expected ConflictingPersistenceAnnotation for Transform(EventTrack)",
      )
  }
  let custom_ev_err = compile_err([
    @core.SchemaModule::new("m1", entities=[doc], interactions=[eph_it]),
    @core.SchemaModule::new("m2", computation_bindings=[
      @core.ComputationBinding::new(
        target=@core.BindingTarget::Property(
          record="Document",
          property="status",
        ),
        spec=@core.ComputationSpec::Custom(
          @core.CustomComputationSpec::new(name="ev_listener", event_deps=[
            @core.EventDepSpec::new("ev", @core.interaction_event_entity_name),
          ]),
        ),
      ),
    ]),
  ])
  match custom_ev_err {
    Some(@core.SchemaError::ConflictingPersistenceAnnotation(interaction~, ..)) =>
      assert_eq(interaction, "EphAction")
    _ =>
      fail("expected ConflictingPersistenceAnnotation for Custom(event_deps)")
  }
}

///|
test "Compiler Pass 2: interaction-name extraction lattice, 4D routing, and wildcard safety" {
  // Lattice checks for extract_constrained_interaction_names
  assert_eq(@core.extract_constrained_interaction_names(None), None)
  assert_eq(
    @core.extract_constrained_interaction_names(Some(@core.BoolExp::True)),
    None,
  )
  assert_eq(
    @core.extract_constrained_interaction_names(Some(@core.BoolExp::False)),
    Some([]),
  )
  assert_eq(
    @core.extract_constrained_interaction_names(
      Some(
        @core.BoolExp::and_(
          @core.BoolExp::atom(
            "interaction_name",
            @core.MatchOp::eq(Json::string("Submit")),
          ),
          @core.BoolExp::atom("amount", @core.MatchOp::gt(Json::number(0.0))),
        ),
      ),
    ),
    Some(["Submit"]),
  )
  assert_eq(
    @core.extract_constrained_interaction_names(
      Some(
        @core.BoolExp::or_(
          @core.BoolExp::atom(
            "interaction_name",
            @core.MatchOp::eq(Json::string("Approve")),
          ),
          @core.BoolExp::atom(
            "interaction_name",
            @core.MatchOp::in_([Json::string("Submit"), Json::string("Approve")]),
          ),
        ),
      ),
    ),
    Some(["Approve", "Submit"]),
  )
  // Or with unrestricted branch MUST widen to None (wildcard) to guarantee zero missed triggers
  assert_eq(
    @core.extract_constrained_interaction_names(
      Some(
        @core.BoolExp::or_(
          @core.BoolExp::atom(
            "interaction_name",
            @core.MatchOp::eq(Json::string("Approve")),
          ),
          @core.BoolExp::atom("role", @core.MatchOp::eq(Json::string("admin"))),
        ),
      ),
    ),
    None,
  )
  assert_eq(
    @core.extract_constrained_interaction_names(
      Some(
        @core.BoolExp::not_(
          @core.BoolExp::atom(
            "interaction_name",
            @core.MatchOp::eq(Json::string("Ping")),
          ),
        ),
      ),
    ),
    None,
  )

  // Routing plan checks for narrow RSM vs wildcard SM + dead-listener pruning
  let order = @core.Entity::new("Order", properties=[
    @core.Property::string("status"),
    @core.Property::string("approved_by"),
    @core.Property::string("legacy_state"),
    @core.Property::int("amount"),
  ])
  let audit = @core.Entity::new("AuditLog", properties=[
    @core.Property::string("msg"),
  ])

  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "m1",
      entities=[order, audit],
      interactions=[
        @core.Interaction::public(
          name="SubmitOrder",
          action=@core.Action::new("submit", kind=@core.ActionKind::Custom("s")),
        ),
        @core.Interaction::public(
          name="ApproveOrder",
          action=@core.Action::new(
            "approve",
            kind=@core.ActionKind::Custom("a"),
          ),
        ),
        @core.Interaction::public(
          name="WriteAudit",
          action=@core.Action::new("write", kind=@core.ActionKind::Create),
          data=Some(@core.Data::new("AuditLog")),
        ),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("narrow_rsm"),
          target=@core.BindingTarget::Properties(record="Order", properties=[
            "status", "approved_by",
          ]),
          spec=@core.ComputationSpec::RecordStateMachine(
            @core.RecordStateMachineSpec::new(
              state_property="status",
              owned_properties=["approved_by"],
              states=[
                @core.StateNodeSpec::new("draft"),
                @core.StateNodeSpec::new("submitted"),
                @core.StateNodeSpec::new("approved"),
              ],
              initial_state="draft",
              transfers=[
                @core.RecordStateTransferSpec::new(
                  current="draft",
                  next="submitted",
                  trigger_record=@core.interaction_event_entity_name,
                  target_id_path="payload.orderId",
                  trigger_match=Some(
                    @core.BoolExp::atom(
                      "interaction_name",
                      @core.MatchOp::eq(Json::string("SubmitOrder")),
                    ),
                  ),
                ),
                @core.RecordStateTransferSpec::new(
                  current="submitted",
                  next="approved",
                  trigger_record="Order",
                  trigger_mutation=@core.MutationEventKind::Update,
                  trigger_keys=["amount"],
                  target_id_path="id",
                ),
              ],
            ),
          ),
        ),
        @core.ComputationBinding::new(
          id=Some("wildcard_sm"),
          target=@core.BindingTarget::Property(
            record="Order",
            property="legacy_state",
          ),
          spec=@core.ComputationSpec::StateMachine(
            @core.StateMachineSpec::new(
              states=[
                @core.StateNodeSpec::new("s0"),
                @core.StateNodeSpec::new("s1"),
              ],
              initial_state="s0",
              transfers=[
                @core.StateTransferSpec::new(
                  current="s0",
                  next="s1",
                  trigger_record=@core.interaction_event_entity_name,
                  target_id_path="payload.orderId",
                  trigger_match=Some(
                    @core.BoolExp::atom(
                      "interaction_name",
                      @core.MatchOp::eq(Json::string("ApproveOrder")),
                    ),
                  ),
                ),
                // Second branch lacks interaction_name constraint -> wildcard fallback!
                @core.StateTransferSpec::new(
                  current="s1",
                  next="s0",
                  trigger_record=@core.interaction_event_entity_name,
                  target_id_path="payload.orderId",
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  ])

  let plan = schema.plan()
  let r_narrow = plan.find_computation_route("narrow_rsm").unwrap()
  assert_eq(r_narrow.interaction_names, ["SubmitOrder"])
  assert_eq(r_narrow.wildcard_interaction, false)
  let mut found_order_upd = false
  for w in r_narrow.record_watches {
    if w.record_name == "Order" &&
      w.mutation_kind == @core.MutationEventKind::Update {
      assert_eq(w.watched_fields, ["amount"])
      found_order_upd = true
    }
  }
  assert_true(found_order_upd)

  let r_wild = plan.find_computation_route("wildcard_sm").unwrap()
  assert_eq(r_wild.wildcard_interaction, true)
  assert_eq(r_wild.interaction_names, ["ApproveOrder"])

  // SubmitOrder is directly subscribed by BOTH narrow_rsm and wildcard_sm
  let p_submit = plan.find_interaction_plan("SubmitOrder").unwrap()
  assert_eq(p_submit.direct_subscriber_ids, ["narrow_rsm", "wildcard_sm"])
  assert_eq(p_submit.skip_scheduler_wakeup, false)
  // ApproveOrder is subscribed by wildcard_sm only (NOT narrow_rsm)
  let p_approve = plan.find_interaction_plan("ApproveOrder").unwrap()
  assert_eq(p_approve.direct_subscriber_ids, ["wildcard_sm"])
}

///|
test "Compiler Pass 3 & Pass 4: live_old_columns, view propagation, @secret, @pii, ExternalBlobRef, and payload pruning" {
  let account = @core.Entity::new("Account", properties=[
    @core.Property::string("code"),
    @core.Property::decimal("total_spend", precision=18, scale=2),
    @core.Property::int("max_score"),
    @core.Property::string("latest_note"),
    @core.Property::string(
      "owner_email",
      sensitivity=@core.FieldSensitivity::Pii(
        subject_kind="User",
        subject_key_path="id",
      ),
    ),
    @core.Property::string(
      "api_token",
      sensitivity=@core.FieldSensitivity::Secret,
    ),
    @core.Property::string(
      "avatar_blob",
      storage_mode=@core.StorageMode::ExternalBlobRef(max_inline_bytes=4096),
    ),
  ])
  let active_account = @core.Entity::filtered(
    "ActiveAccount",
    base_entity="Account",
    match_exp=@core.BoolExp::atom(
      "code",
      @core.MatchOp::ne(Json::string("DISABLED")),
    ),
  )
  let entry = @core.Entity::new("LedgerEntry", properties=[
    @core.Property::string("account_code"),
    @core.Property::decimal("amount", precision=18, scale=2),
    @core.Property::int("score"),
    @core.Property::timestamp("recorded_at"),
    @core.Property::int("seq_tie"),
    @core.Property::string("note"),
    @core.Property::string("status"),
    @core.Property::string("unrelated_memo"),
  ])
  let paid_entry = @core.Entity::filtered(
    "PaidEntry",
    base_entity="LedgerEntry",
    match_exp=@core.BoolExp::atom(
      "status",
      @core.MatchOp::eq(Json::string("paid")),
    ),
  )
  let node = @core.Entity::new("DriveNode", properties=[
    @core.Property::string("version_id"),
    @core.Property::string("resolved_title"),
    @core.Property::int("resolved_size"),
  ])
  let version = @core.Entity::new("DriveVersion", properties=[
    @core.Property::string("title"),
    @core.Property::int("size_bytes"),
    @core.Property::string("checksum"),
  ])
  let plain = @core.Entity::new("PlainNote", properties=[
    @core.Property::string("body"),
  ])
  let audited_rec = @core.Entity::new("AuditedRec", properties=[
    @core.Property::string("val"),
  ])
  let outbox_rec = @core.Entity::new("OutboxRec", properties=[
    @core.Property::string("title"),
    @core.Property::int("rev"),
  ])

  let rel = @core.Relation::new(
    name=Some("AccountEntries"),
    source="Account",
    source_property="entries",
    target="LedgerEntry",
    target_property="account",
    cardinality=@core.Cardinality::OneToMany,
  )

  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "domain",
      entities=[
        account, active_account, entry, paid_entry, node, version, plain, audited_rec,
        outbox_rec,
      ],
      relations=[rel],
      interactions=[
        @core.Interaction::public(
          name="UploadDoc",
          action=@core.Action::new("upload", kind=@core.ActionKind::Create),
          payload=Some(
            @core.Payload::new([
              @core.PayloadItem::new(
                "secret_key",
                @core.PayloadItemType::Scalar(@core.ScalarType::String),
                sensitivity=@core.FieldSensitivity::Secret,
              ),
              @core.PayloadItem::new(
                "raw_snapshot",
                @core.PayloadItemType::Scalar(@core.ScalarType::Bytes),
                storage_mode=@core.StorageMode::ExternalBlobRef(
                  max_inline_bytes=16384,
                ),
              ),
            ]),
          ),
        ),
        @core.Interaction::public(
          name="ReadPlain",
          action=@core.Action::new("read", kind=@core.ActionKind::Get),
          data=Some(@core.Data::new("PlainNote")),
          payload=Some(
            @core.Payload::new([
              @core.PayloadItem::new(
                "auth_token",
                @core.PayloadItemType::Scalar(@core.ScalarType::String),
                sensitivity=@core.FieldSensitivity::Secret,
              ),
            ]),
          ),
        ),
      ],
      computation_bindings=[
        // Keyed Summation over FilteredEntity PaidEntry -> propagates amount + account_code + status to LedgerEntry!
        @core.ComputationBinding::new(
          target=@core.BindingTarget::Property(
            record="Account",
            property="total_spend",
          ),
          spec=@core.ComputationSpec::Summation(
            @core.SummationSpec::new(
              record_name="PaidEntry",
              value_field="amount",
            ),
          ),
          join_key=Some(
            @core.JoinKeySpec::equi_join([
              @core.KeyEquiJoinPair::new(
                host_property="code",
                source_property="account_code",
              ),
            ]),
          ),
        ),
        // Max via inline FK relation property "entries" -> adds inline FK "account" + "score" on LedgerEntry!
        @core.ComputationBinding::new(
          target=@core.BindingTarget::Property(
            record="Account",
            property="max_score",
          ),
          spec=@core.ComputationSpec::Max(
            @core.MaxSpec::new(
              record_name="LedgerEntry",
              property_name=Some("entries"),
              value_field="score",
            ),
          ),
        ),
        // LatestBy with tie_breaker -> adds recorded_at, seq_tie, note
        @core.ComputationBinding::new(
          target=@core.BindingTarget::Property(
            record="Account",
            property="latest_note",
          ),
          spec=@core.ComputationSpec::LatestBy(
            @core.LatestBySpec::new(
              record_name="LedgerEntry",
              property_name=Some("entries"),
              order_field="recorded_at",
              value_field="note",
              tie_breaker_field=Some("seq_tie"),
            ),
          ),
        ),
        // Lookup DriveNode -> DriveVersion
        @core.ComputationBinding::new(
          target=@core.BindingTarget::Properties(record="DriveNode", properties=[
            "resolved_title", "resolved_size",
          ]),
          spec=@core.ComputationSpec::Lookup(
            @core.LookupSpec::new(
              pointer_property="version_id",
              target_entity="DriveVersion",
              projections=[
                @core.LookupProjectionField::new(
                  host_property="resolved_title",
                  target_property="title",
                ),
                @core.LookupProjectionField::new(
                  host_property="resolved_size",
                  target_property="size_bytes",
                ),
              ],
            ),
          ),
        ),
      ],
      side_effects=[
        @core.RecordMutationSideEffect::new(
          name="se_audit",
          record_name="AuditedRec",
          handler_name="audit_h",
          mutation_types=[@core.MutationEventKind::Update],
        ),
      ],
      outboxes=[
        @core.OutboxSpec::new(
          name="ob_full_old",
          topic="ob.changed",
          source_record="OutboxRec",
          mutation_types=[@core.MutationEventKind::Update],
          include_old_record=true,
        ),
      ],
    ),
  ])

  let plan = schema.plan()

  // Pass 3: PlainNote has empty live_old_columns & full=false (blind UPDATE eligible!)
  let rp_plain = plan.find_record_plan("PlainNote").unwrap()
  assert_eq(rp_plain.live_old_columns, [])
  assert_eq(rp_plain.requires_full_old_record_snapshot, false)

  // Pass 3: LedgerEntry has exact required columns (NOT unrelated_memo!)
  let rp_entry = plan.find_record_plan("LedgerEntry").unwrap()
  assert_eq(rp_entry.requires_full_old_record_snapshot, false)
  assert_true(rp_entry.live_old_columns.contains("account_code"))
  assert_true(rp_entry.live_old_columns.contains("account"))
  assert_true(rp_entry.live_old_columns.contains("amount"))
  assert_true(rp_entry.live_old_columns.contains("score"))
  assert_true(rp_entry.live_old_columns.contains("recorded_at"))
  assert_true(rp_entry.live_old_columns.contains("seq_tie"))
  assert_true(rp_entry.live_old_columns.contains("note"))
  assert_true(rp_entry.live_old_columns.contains("status"))
  assert_false(rp_entry.live_old_columns.contains("unrelated_memo"))

  // Pass 3: Lookup host & target liveness
  let rp_node = plan.find_record_plan("DriveNode").unwrap()
  assert_eq(rp_node.live_old_columns, ["version_id"])
  let rp_ver = plan.find_record_plan("DriveVersion").unwrap()
  assert_eq(rp_ver.live_old_columns, ["id", "size_bytes", "title"])
  assert_false(rp_ver.live_old_columns.contains("checksum"))

  // Pass 3: Update side effect & Outbox include_old_record (with empty payload_fields) require full old snapshot
  assert_eq(
    plan.find_record_plan("AuditedRec").unwrap().requires_full_old_record_snapshot,
    true,
  )
  assert_eq(
    plan.find_record_plan("OutboxRec").unwrap().requires_full_old_record_snapshot,
    true,
  )

  // Pass 4: Account secrets, PII, ExternalBlobRef, AND inheritance on FilteredEntity ActiveAccount!
  let rp_acc = plan.find_record_plan("Account").unwrap()
  assert_eq(rp_acc.redacted_secret_columns, ["api_token"])
  assert_eq(rp_acc.pii_bindings.length(), 1)
  assert_eq(rp_acc.pii_bindings[0].column, "owner_email")
  assert_eq(rp_acc.pii_bindings[0].subject_kind, "User")
  assert_eq(rp_acc.external_blob_columns.length(), 1)
  assert_eq(rp_acc.external_blob_columns[0].column, "avatar_blob")
  assert_eq(rp_acc.external_blob_columns[0].max_inline_bytes, 4096)

  let rp_active_acc = plan.find_record_plan("ActiveAccount").unwrap()
  assert_eq(rp_active_acc.redacted_secret_columns, ["api_token"])
  assert_eq(rp_active_acc.pii_bindings.length(), 1)
  assert_eq(rp_active_acc.external_blob_columns.length(), 1)

  let user_piis = plan.pii_bindings_for_subject("User")
  assert_eq(user_piis.length(), 2) // Account + ActiveAccount

  // Pass 4: Interaction payload redaction & blob offload & retain_payload_after_commit
  let p_upload = plan.find_interaction_plan("UploadDoc").unwrap()
  assert_eq(p_upload.redacted_payload_items, ["secret_key"])
  assert_eq(p_upload.external_blob_payload_items, ["raw_snapshot"])
  assert_eq(p_upload.retain_payload_after_commit, true)

  let p_read_plain = plan.find_interaction_plan("ReadPlain").unwrap()
  assert_eq(p_read_plain.redacted_payload_items, ["auth_token"])
  assert_eq(p_read_plain.retain_payload_after_commit, false)
}

///|
test "Compiler Pass 5: automatic secondary index synthesis and strict left-prefix subsumption deduplication" {
  let org = @core.Entity::new("Org", properties=[
    @core.Property::string("code"),
    @core.Property::int("max_priority"),
    @core.Property::string("latest_msg"),
  ])
  let task = @core.Entity::new(
    "Task",
    properties=[
      @core.Property::string("org_code"),
      @core.Property::string("tenant_id"),
      @core.Property::string("slug"),
      @core.Property::string("email"),
      @core.Property::string("tags"),
      @core.Property::string("parent_id"),
      @core.Property::string("status"),
      @core.Property::int("priority"),
      @core.Property::timestamp("created_at"),
      @core.Property::timestamp("due_at"),
      @core.Property::string("message"),
      @core.Property::string("ref_code"),
      @core.Property::string("ref_label"),
    ],
    // Explicit UniqueConstraint on (tenant_id, slug) MUST subsume candidate (tenant_id)
    constraints=[
      @core.UniqueConstraint::new("uq_tenant_slug", ["tenant_id", "slug"]),
    ],
    // Partial index on (email) WHERE status == 'open' MUST NOT eat full B-Tree candidate (email)
    // GIN index on (tags) MUST NOT eat full B-Tree candidate (tags)
    indexes=[
      @core.IndexSpec::new(
        "idx_partial_email",
        ["email"],
        where_clause=Some(
          @core.BoolExp::atom("status", @core.MatchOp::eq(Json::string("open"))),
        ),
      ),
      @core.IndexSpec::new(
        "idx_tags_gin",
        ["tags"],
        index_method=@core.IndexMethod::Gin,
      ),
    ],
    retention=Some(
      @core.EntityRetention::Cap(
        partition_by=["tenant_id"],
        retain_latest=50,
        order_by=["created_at"],
        ttl=None,
      ),
    ),
  )
  let catalog = @core.Entity::new("CatalogItem", properties=[
    @core.Property::string("sku"),
    @core.Property::string("label"),
  ])
  let active_task = @core.Entity::filtered(
    "ActiveTask",
    base_entity="Task",
    match_exp=@core.BoolExp::and_(
      @core.BoolExp::atom("email", @core.MatchOp::eq(Json::string("a@b.com"))),
      @core.BoolExp::hierarchy_match(
        parent_key="parent_id",
        root_id=Json::string("root"),
      ),
    ),
  )

  let rel = @core.Relation::new(
    name=Some("OrgTasks"),
    source="Org",
    source_property="tasks",
    target="Task",
    target_property="org",
    cardinality=@core.Cardinality::OneToMany,
  )

  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "m1",
      entities=[org, task, catalog, active_task],
      relations=[rel],
      interactions=[
        @core.Interaction::new(
          name="QueryTasks",
          action=@core.Action::new("q", kind=@core.ActionKind::Get),
          data=Some(
            @core.Data::new(
              "Task",
              policy=Some(
                @core.DataPolicy::new(
                  match_exp=Some(
                    @core.BoolExp::atom(
                      "tags",
                      @core.MatchOp::eq(Json::string("urgent")),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
      policy_bindings=[
        @core.PolicyBinding::new(
          interaction_name="QueryTasks",
          conditions=@core.Conditions::single(
            @core.Condition::new(
              "tenant_only",
              predicate=Some(
                @core.BoolExp::atom(
                  "tenant_id",
                  @core.MatchOp::eq(Json::string("t1")),
                ),
              ),
            ),
          ),
        ),
      ],
      computation_bindings=[
        // Max via KeyEquiJoin -> synthesizes composite (org_code, priority) which MUST subsume (org_code)
        @core.ComputationBinding::new(
          target=@core.BindingTarget::Property(
            record="Org",
            property="max_priority",
          ),
          spec=@core.ComputationSpec::Max(
            @core.MaxSpec::new(
              record_name="Task",
              value_field="priority",
              join_key=Some(
                @core.JoinKeySpec::equi_join([
                  @core.KeyEquiJoinPair::new(
                    host_property="code",
                    source_property="org_code",
                  ),
                ]),
              ),
            ),
          ),
        ),
        // LatestBy via inline FK relation "tasks" -> synthesizes composite (org, created_at), subsuming single inline FK (org)!
        @core.ComputationBinding::new(
          target=@core.BindingTarget::Property(
            record="Org",
            property="latest_msg",
          ),
          spec=@core.ComputationSpec::LatestBy(
            @core.LatestBySpec::new(
              record_name="Task",
              property_name=Some("tasks"),
              order_field="created_at",
              value_field="message",
            ),
          ),
        ),
        // Lookup by non-PK target_key "sku" -> synthesizes Task(ref_code) and CatalogItem(sku)
        @core.ComputationBinding::new(
          target=@core.BindingTarget::Property(
            record="Task",
            property="ref_label",
          ),
          spec=@core.ComputationSpec::Lookup(
            @core.LookupSpec::new(
              pointer_property="ref_code",
              target_entity="CatalogItem",
              target_key="sku",
              projections=[
                @core.LookupProjectionField::new(
                  host_property="ref_label",
                  target_property="label",
                ),
              ],
            ),
          ),
        ),
      ],
      scheduled_triggers=[
        @core.ScheduledTriggerSpec::new(
          name="task_deadline",
          host_entity="Task",
          due_at_property="due_at",
        ),
      ],
    ),
  ])

  let plan = schema.plan()
  let task_indexes = plan.inferred_indexes_for("Task")
  let task_col_sets = task_indexes.map(fn(ix) { ix.index.columns })

  // 1. UniqueConstraint (tenant_id, slug) subsumed single-column (tenant_id)!
  assert_false(task_col_sets.contains(["tenant_id"]))
  // 2. EntityRetention::Cap (tenant_id, created_at) is NOT subsumed by (tenant_id, slug) -> kept!
  assert_true(task_col_sets.contains(["tenant_id", "created_at"]))
  // 3. Partial explicit index on (email) did NOT eat full B-Tree candidate (email)!
  assert_true(task_col_sets.contains(["email"]))
  // 4. GIN explicit index on (tags) did NOT eat full B-Tree candidate (tags)!
  assert_true(task_col_sets.contains(["tags"]))
  // 5. HierarchyMatch parent_key synthesized (parent_id)
  assert_true(task_col_sets.contains(["parent_id"]))
  // 6. Max synthesized composite (org_code, priority) and subsumed any standalone (org_code)
  assert_true(task_col_sets.contains(["org_code", "priority"]))
  assert_false(task_col_sets.contains(["org_code"]))
  // 7. LatestBy over inline FK synthesized (org, created_at) and subsumed standalone inline FK (org)!
  assert_true(task_col_sets.contains(["org", "created_at"]))
  assert_false(task_col_sets.contains(["org"]))
  // 8. Lookup synthesized host (ref_code) and target CatalogItem(sku)
  assert_true(task_col_sets.contains(["ref_code"]))
  assert_eq(
    plan.inferred_indexes_for("CatalogItem").map(fn(ix) { ix.index.columns }),
    [["sku"]],
  )
  // 9. ScheduledTrigger synthesized (due_at)
  assert_true(task_col_sets.contains(["due_at"]))
  // 10. Every inferred index has non-empty provenance reason and valid identifier name
  for ix in plan.inferred_indexes {
    assert_true(ix.reason.length() > 0)
    assert_true(@core.is_valid_identifier(ix.index.name))
  }
}

///|
test "Compiler Pass 6 & diagnostics: static isolation, multi-hop closure, legacy cyclic safety, and explain()" {
  let order = @core.Entity::new("Order", properties=[
    @core.Property::int("amount"),
    @core.Property::string("status"),
  ])
  let paid_order = @core.Entity::filtered(
    "PaidOrder",
    base_entity="Order",
    match_exp=@core.BoolExp::atom(
      "status",
      @core.MatchOp::eq(Json::string("paid")),
    ),
  )
  let summary = @core.Entity::new("Summary", properties=[
    @core.Property::int("paid_count"),
    @core.Property::int("risk_score"),
  ])
  let projection = @core.Entity::new("OrderMirror", properties=[
    @core.Property::int("amount"),
  ])
  let note = @core.Entity::new("Note", properties=[
    @core.Property::string("text"),
  ])

  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "m1",
      entities=[order, paid_order, summary, projection, note],
      interactions=[
        @core.Interaction::public(
          name="CreateOrder",
          action=@core.Action::new(
            "create_order",
            kind=@core.ActionKind::Create,
          ),
          data=Some(@core.Data::new("Order")),
        ),
        @core.Interaction::public(
          name="CreateNote",
          action=@core.Action::new("create_note", kind=@core.ActionKind::Create),
          data=Some(@core.Data::new("Note")),
        ),
        @core.Interaction::public(
          name="GetOrderReplica",
          action=@core.Action::new("get", kind=@core.ActionKind::Get),
          data=Some(@core.Data::new("Order")),
          read_consistency=@core.ReadConsistency::Replica(
            max_staleness_ms=Some(200L),
          ),
        ),
      ],
      event_sources=[
        @core.EventSource::new("OrderImport", "Order"),
        @core.EventSource::new("NoteImport", "Note"),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("paid_count_bind"),
          target=@core.BindingTarget::Property(
            record="Summary",
            property="paid_count",
          ),
          spec=@core.ComputationSpec::Count(
            @core.CountSpec::new(record_name="PaidOrder"),
          ),
        ),
        // Downstream Custom with requires_serializable = true
        @core.ComputationBinding::new(
          id=Some("risk_score_bind"),
          target=@core.BindingTarget::Property(
            record="Summary",
            property="risk_score",
          ),
          spec=@core.ComputationSpec::Custom(
            @core.CustomComputationSpec::new(name="risk_calc", data_deps=[
              @core.DataDepSpec::new(
                "s",
                @core.DataDepKind::RecordDep(
                  record_name="Summary",
                  attribute_query=["paid_count"],
                  match_exp=None,
                ),
              ),
            ]),
          ),
          requires_serializable=true,
        ),
        // DataTrack positional Transform on Note -> escalates CreateNote & NoteImport to Serializable!
        @core.ComputationBinding::new(
          id=Some("note_data_transform"),
          target=@core.BindingTarget::Entity("OrderMirror"),
          spec=@core.ComputationSpec::Transform(
            @core.TransformSpec::new(
              track=@core.TransformTrack::DataTrack(record_name="Note", attribute_query=[
                "text",
              ]),
              callback_name="mirror_note",
            ),
          ),
        ),
      ],
    ),
  ])

  let plan = schema.plan()

  // CreateOrder -> PaidOrder -> paid_count_bind -> risk_score_bind (requires_serializable=true) => Serializable!
  let p_order = plan.find_interaction_plan("CreateOrder").unwrap()
  assert_eq(p_order.isolation, @core.ExecutionIsolation::Serializable)
  assert_eq(p_order.route_to_read_replica, false)
  assert_eq(p_order.reachable_computation_ids, [
    "paid_count_bind", "risk_score_bind",
  ])

  // CreateNote -> note_data_transform (Transform DataTrack) => Serializable!
  let p_note = plan.find_interaction_plan("CreateNote").unwrap()
  assert_eq(p_note.isolation, @core.ExecutionIsolation::Serializable)
  assert_eq(p_note.reachable_computation_ids, ["note_data_transform"])

  // GetOrderReplica -> ReadOnly + Replica
  let p_get = plan.find_interaction_plan("GetOrderReplica").unwrap()
  assert_eq(p_get.isolation, @core.ExecutionIsolation::ReadOnly)
  assert_eq(p_get.route_to_read_replica, true)

  // EventSources inherit Pass 6 static isolation
  assert_eq(
    plan.find_event_source_plan("OrderImport").unwrap().isolation,
    @core.ExecutionIsolation::Serializable,
  )
  assert_eq(
    plan.find_event_source_plan("NoteImport").unwrap().isolation,
    @core.ExecutionIsolation::Serializable,
  )

  // Explainable compilation snapshot determinism & completeness
  let explained = schema.explain_plan()
  assert_eq(explained, plan.explain())
  assert_true(explained.contains("CompiledSchemaPlan("))
  assert_true(explained.contains("interactions: 3"))
  assert_true(explained.contains("event_sources: 2"))
  assert_true(explained.contains("computation_routes: 3"))
  assert_true(explained.contains("records: 5"))
  assert_true(explained.contains("inferred_indexes:"))
  assert_true(explained.contains("topological_order:"))
  assert_true(explained.contains("CreateOrder"))
  assert_true(explained.contains("isolation=Serializable"))

  // Legacy cyclic schema compiled via Schema::new terminates safely in all 6 passes!
  // (Mutual property-level Summation cycle CycA.v <-> CycB.v)
  let cyc_a = @core.Entity::new("CycA", properties=[
    @core.Property::int(
      "v",
      computation=Some(
        @core.ComputationSpec::Summation(
          @core.SummationSpec::new(record_name="CycB", value_field="v"),
        ),
      ),
    ),
  ])
  let cyc_b = @core.Entity::new("CycB", properties=[
    @core.Property::int(
      "v",
      computation=Some(
        @core.ComputationSpec::Summation(
          @core.SummationSpec::new(record_name="CycA", value_field="v"),
        ),
      ),
    ),
  ])
  let cyc_schema = @core.Schema::new(entities=[cyc_a, cyc_b], interactions=[
    @core.Interaction::new(
      name="TouchA",
      action=@core.Action::new("touch", kind=@core.ActionKind::Create),
      data=Some(@core.Data::new("CycA")),
    ),
  ])
  let cyc_plan = cyc_schema.plan()
  assert_eq(cyc_plan.topological_order.length(), 2)
  assert_eq(
    cyc_plan.find_interaction_plan("TouchA").unwrap().reachable_computation_ids.length(),
    2,
  )
}

///|
fn verify_seed_multi_module_invariants(seed : Int32) -> Unit raise Error {
  let rng = Prng::new(seed * 7919 + 17)
  let tag = "s" + seed.to_string()

  // Build deterministic multi-module schema with varied annotations, constraints, indexes, bindings, and ports
  let use_secret = rng.next_bool()
  let use_pii = rng.next_bool()
  let use_blob = rng.next_bool()
  let use_unique_tc = rng.next_bool()
  let use_partial_idx = rng.next_bool()
  let use_gin_idx = rng.next_bool()
  let use_retention_cap = rng.next_bool()
  let subscribe_get_read = rng.next_bool()
  let get_replica = rng.next_bool()
  let get_telemetry = rng.next_bool()
  let use_outbox_on_get2 = rng.next_bool()
  let use_side_effect_upd = rng.next_bool()
  let use_serializable_custom = rng.next_bool()
  let use_data_track = rng.next_bool()
  let use_ephemeral_write = rng.next_bool()
  let use_wild_star = rng.next_bool()
  let use_tight_blob_peer = rng.next_bool()

  let item_constraints : Array[@core.UniqueConstraint] = []
  if use_unique_tc {
    item_constraints.push(
      @core.UniqueConstraint::new("uq_tenant_code", ["tenant_id", "code"]),
    )
  }
  let item_indexes : Array[@core.IndexSpec] = []
  if use_partial_idx {
    item_indexes.push(
      @core.IndexSpec::new(
        "idx_partial_tag",
        ["tag"],
        where_clause=Some(
          @core.BoolExp::atom("active", @core.MatchOp::eq(Json::boolean(true))),
        ),
      ),
    )
  }
  if use_gin_idx {
    item_indexes.push(
      @core.IndexSpec::new(
        "idx_gin_label",
        ["label"],
        index_method=@core.IndexMethod::Gin,
      ),
    )
  }

  let host_props : Array[@core.Property] = [
    @core.Property::string("group_key"),
    @core.Property::int("item_sum"),
    @core.Property::int("min_price"),
    @core.Property::string("latest_label"),
    @core.Property::string("ref_id"),
    @core.Property::string("ref_title"),
    @core.Property::int("read_hits"),
    @core.Property::int("custom_metric"),
    @core.Property::int("wild_metric"),
    @core.Property::int("m2m_tag_count"),
    @core.Property::string(
      "secret_col",
      sensitivity=if use_secret {
        @core.FieldSensitivity::Secret
      } else {
        @core.FieldSensitivity::Public
      },
    ),
    @core.Property::string(
      "pii_col",
      sensitivity=if use_pii {
        @core.FieldSensitivity::Pii(
          subject_kind="Account",
          subject_key_path="id",
        )
      } else {
        @core.FieldSensitivity::Public
      },
    ),
    @core.Property::string(
      "blob_col",
      storage_mode=if use_blob {
        @core.StorageMode::ExternalBlobRef(max_inline_bytes=8192)
      } else {
        @core.StorageMode::Inline
      },
    ),
  ]

  let host_ent = @core.Entity::new("Host_" + tag, properties=host_props)
  let item_ent = @core.Entity::new(
    "Item_" + tag,
    properties=[
      @core.Property::string("tenant_id"),
      @core.Property::string("code"),
      @core.Property::string("tag"),
      @core.Property::string("label"),
      @core.Property::string("parent_id"),
      @core.Property::boolean("active"),
      @core.Property::int("price"),
      @core.Property::timestamp("ts"),
      @core.Property::string("unused_note"),
    ],
    constraints=item_constraints,
    indexes=item_indexes,
    retention=if use_retention_cap {
      Some(
        @core.EntityRetention::Cap(
          partition_by=["tenant_id"],
          retain_latest=20,
          order_by=["ts"],
          ttl=None,
        ),
      )
    } else {
      None
    },
  )
  let active_item_ent = @core.Entity::filtered(
    "ActiveItem_" + tag,
    base_entity="Item_" + tag,
    match_exp=@core.BoolExp::atom(
      "active",
      @core.MatchOp::eq(Json::boolean(true)),
    ),
  )
  let ref_ent = @core.Entity::new("Ref_" + tag, properties=[
    @core.Property::string("ext_key"),
    @core.Property::string("title"),
  ])
  let mirror_ent = @core.Entity::new("Mirror_" + tag, properties=[
    @core.Property::string("label"),
  ])
  let unsub_ent = @core.Entity::new("Unsub_" + tag, properties=[
    @core.Property::string("memo"),
  ])
  let peer_host_ent = @core.Entity::new("PeerHost_" + tag, properties=[
    @core.Property::string("group_key"),
    @core.Property::string("secret_col"),
    @core.Property::string("pii_col"),
    @core.Property::string(
      "blob_col",
      storage_mode=if use_tight_blob_peer {
        @core.StorageMode::ExternalBlobRef(max_inline_bytes=2048)
      } else {
        @core.StorageMode::Inline
      },
    ),
  ])
  let merged_host_ent = @core.Entity::merged(
    "AllHosts_" + tag,
    input_entities=[host_ent.name, peer_host_ent.name],
    common_properties=[
      @core.Property::string("group_key"),
      @core.Property::string("secret_col"),
      @core.Property::string("pii_col"),
      @core.Property::string("blob_col"),
    ],
  )
  let filtered_merged_host_ent = @core.Entity::filtered(
    "ActiveHosts_" + tag,
    base_entity=merged_host_ent.name,
    match_exp=@core.BoolExp::atom("group_key", @core.MatchOp::IsNotNull),
  )
  let wild_src_ent = @core.Entity::new("WildSrc_" + tag, properties=[
    @core.Property::string("status"),
    @core.Property::int("weight"),
  ])
  let tag_ent = @core.Entity::new("Tag_" + tag, properties=[
    @core.Property::string("name"),
  ])

  let host_name = host_ent.name
  let item_name = item_ent.name
  let active_item_name = active_item_ent.name
  let ref_name = ref_ent.name
  let mirror_name = mirror_ent.name
  let unsub_name = unsub_ent.name
  let peer_host_name = peer_host_ent.name
  let merged_host_name = merged_host_ent.name
  let filtered_merged_host_name = filtered_merged_host_ent.name
  let wild_src_name = wild_src_ent.name
  let tag_name = tag_ent.name

  let rel_name = "HostItems_" + tag
  let rel = @core.Relation::new(
    name=Some(rel_name),
    source=host_name,
    source_property="items",
    target=item_name,
    target_property="host",
    cardinality=@core.Cardinality::OneToMany,
  )
  let m2m_rel_name = "HostTags_" + tag
  let m2m_rel = @core.Relation::new(
    name=Some(m2m_rel_name),
    source=host_name,
    source_property="tags",
    target=tag_name,
    target_property="hosts",
    cardinality=@core.Cardinality::ManyToMany,
  )

  let get1 = @core.Interaction::public(
    name="GetOne_" + tag,
    action=@core.Action::new("g1", kind=@core.ActionKind::Get),
    data=Some(
      @core.Data::new(
        item_name,
        policy=Some(
          @core.DataPolicy::new(
            match_exp=Some(
              @core.BoolExp::and_(
                @core.BoolExp::atom("tag", @core.MatchOp::eq(Json::string("v"))),
                @core.BoolExp::atom(
                  "label",
                  @core.MatchOp::eq(Json::string("x")),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
    persistence=if get_telemetry && !subscribe_get_read {
      @core.EventPersistence::TelemetryStream
    } else {
      @core.EventPersistence::Auto
    },
    read_consistency=if get_replica {
      @core.ReadConsistency::Replica(max_staleness_ms=Some(1000L))
    } else {
      @core.ReadConsistency::Primary
    },
  )
  let get2 = @core.Interaction::new(
    name="GetTwo_" + tag,
    action=@core.Action::new("g2", kind=@core.ActionKind::Get),
    data=Some(
      @core.Data::new(
        item_name,
        policy=Some(
          @core.DataPolicy::new(
            match_exp=Some(
              @core.BoolExp::hierarchy_match(
                parent_key="parent_id",
                root_id=Json::string("r"),
              ),
            ),
          ),
        ),
      ),
    ),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "tok",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
          sensitivity=@core.FieldSensitivity::Secret,
        ),
      ]),
    ),
  )
  let create_item = @core.Interaction::public(
    name="CreateItem_" + tag,
    action=@core.Action::new("ci", kind=@core.ActionKind::Create),
    data=Some(@core.Data::new(item_name)),
  )
  let write_unsub = @core.Interaction::public(
    name="WriteUnsub_" + tag,
    action=@core.Action::new("wu", kind=@core.ActionKind::Create),
    data=Some(@core.Data::new(unsub_name)),
    persistence=if use_ephemeral_write {
      @core.EventPersistence::Ephemeral
    } else {
      @core.EventPersistence::Auto
    },
  )

  let bindings : Array[@core.ComputationBinding] = [
    @core.ComputationBinding::new(
      id=Some("sum_" + tag),
      target=@core.BindingTarget::Property(
        record=host_name,
        property="item_sum",
      ),
      spec=@core.ComputationSpec::Summation(
        @core.SummationSpec::new(
          record_name=active_item_name,
          value_field="price",
        ),
      ),
      join_key=Some(
        @core.JoinKeySpec::equi_join([
          @core.KeyEquiJoinPair::new(
            host_property="group_key",
            source_property="tenant_id",
          ),
        ]),
      ),
    ),
    @core.ComputationBinding::new(
      id=Some("min_" + tag),
      target=@core.BindingTarget::Property(
        record=host_name,
        property="min_price",
      ),
      spec=@core.ComputationSpec::Min(
        @core.MinSpec::new(
          record_name=item_name,
          value_field="price",
          join_key=Some(
            @core.JoinKeySpec::equi_join([
              @core.KeyEquiJoinPair::new(
                host_property="group_key",
                source_property="tenant_id",
              ),
            ]),
          ),
        ),
      ),
    ),
    @core.ComputationBinding::new(
      id=Some("latest_" + tag),
      target=@core.BindingTarget::Property(
        record=host_name,
        property="latest_label",
      ),
      spec=@core.ComputationSpec::LatestBy(
        @core.LatestBySpec::new(
          record_name=item_name,
          property_name=Some("items"),
          order_field="ts",
          value_field="label",
        ),
      ),
    ),
    @core.ComputationBinding::new(
      id=Some("lookup_" + tag),
      target=@core.BindingTarget::Property(
        record=host_name,
        property="ref_title",
      ),
      spec=@core.ComputationSpec::Lookup(
        @core.LookupSpec::new(
          pointer_property="ref_id",
          target_entity=ref_name,
          target_key="ext_key",
          projections=[
            @core.LookupProjectionField::new(
              host_property="ref_title",
              target_property="title",
            ),
          ],
        ),
      ),
    ),
    @core.ComputationBinding::new(
      id=Some("custom_" + tag),
      target=@core.BindingTarget::Property(
        record=host_name,
        property="custom_metric",
      ),
      spec=@core.ComputationSpec::Custom(
        @core.CustomComputationSpec::new(name="c_" + tag, data_deps=[
          @core.DataDepSpec::new(
            "h",
            @core.DataDepKind::PropertyDep(property_path="item_sum"),
          ),
        ]),
      ),
      requires_serializable=use_serializable_custom,
    ),
    // Wildcard attribute_query dimension: RecordDep with [] or ["*"] + match_exp=Some(...)
    @core.ComputationBinding::new(
      id=Some("wild_" + tag),
      target=@core.BindingTarget::Property(
        record=host_name,
        property="wild_metric",
      ),
      spec=@core.ComputationSpec::Custom(
        @core.CustomComputationSpec::new(name="w_" + tag, data_deps=[
          @core.DataDepSpec::new(
            "ws",
            @core.DataDepKind::RecordDep(
              record_name=wild_src_name,
              attribute_query=if use_wild_star { ["*"] } else { [] },
              match_exp=Some(
                @core.BoolExp::atom(
                  "status",
                  @core.MatchOp::eq(Json::string("live")),
                ),
              ),
            ),
          ),
        ]),
      ),
    ),
    // ManyToMany join-table property_name dimension: legacy property_name over ManyToMany join table
    @core.ComputationBinding::new(
      id=Some("m2m_cnt_" + tag),
      target=@core.BindingTarget::Property(
        record=host_name,
        property="m2m_tag_count",
      ),
      spec=@core.ComputationSpec::Count(
        @core.CountSpec::new(record_name=tag_name, property_name=Some("tags")),
      ),
    ),
  ]
  if subscribe_get_read {
    bindings.push(
      @core.ComputationBinding::new(
        id=Some("hits_" + tag),
        target=@core.BindingTarget::Property(
          record=host_name,
          property="read_hits",
        ),
        spec=@core.ComputationSpec::Count(
          @core.CountSpec::new(
            record_name=@core.interaction_event_entity_name,
            match_exp=Some(
              @core.BoolExp::atom(
                "interaction_name",
                @core.MatchOp::eq(Json::string(get1.name)),
              ),
            ),
          ),
        ),
      ),
    )
  }
  if use_data_track {
    bindings.push(
      @core.ComputationBinding::new(
        id=Some("mirror_" + tag),
        target=@core.BindingTarget::Entity(mirror_name),
        spec=@core.ComputationSpec::Transform(
          @core.TransformSpec::new(
            track=@core.TransformTrack::DataTrack(record_name=item_name, attribute_query=[
              "label",
            ]),
            callback_name="cb_" + tag,
          ),
        ),
      ),
    )
  }

  let outboxes : Array[@core.OutboxSpec] = []
  if use_outbox_on_get2 {
    outboxes.push(
      @core.OutboxSpec::new(
        name="ob_" + tag,
        topic="t." + tag,
        source_record=item_name,
        interaction_names=[get2.name],
      ),
    )
  }
  let side_effects : Array[@core.RecordMutationSideEffect] = []
  if use_side_effect_upd {
    side_effects.push(
      @core.RecordMutationSideEffect::new(
        name="se_" + tag,
        record_name=unsub_name,
        handler_name="h_" + tag,
        mutation_types=[@core.MutationEventKind::Update],
      ),
    )
  }

  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "vocab_" + tag,
      entities=[
        host_ent, item_ent, active_item_ent, ref_ent, mirror_ent, unsub_ent, peer_host_ent,
        merged_host_ent, filtered_merged_host_ent, wild_src_ent, tag_ent,
      ],
      relations=[rel, m2m_rel],
      interactions=[get1, get2, create_item, write_unsub],
      event_sources=[@core.EventSource::new("Es_" + tag, item_name)],
    ),
    @core.SchemaModule::new("rules_" + tag, computation_bindings=bindings),
    @core.SchemaModule::new("policies_" + tag, policy_bindings=[
      @core.PolicyBinding::new(
        interaction_name=get2.name,
        conditions=@core.Conditions::single(
          @core.Condition::new(
            "p_" + tag,
            predicate=Some(
              @core.BoolExp::atom(
                "payload.tenant_id",
                @core.MatchOp::eq(Json::string("t")),
              ),
            ),
          ),
        ),
      ),
    ]),
    @core.SchemaModule::new("ports_" + tag, outboxes~, side_effects~),
  ])

  let plan = schema.plan()

  // Invariant 1: 1-to-1 coverage
  if plan.interaction_plans.length() != schema.interactions.length() {
    fail("seed=\{seed}: interaction_plans count mismatch")
  }
  if plan.event_source_plans.length() != schema.event_sources.length() {
    fail("seed=\{seed}: event_source_plans count mismatch")
  }
  if plan.computation_routes.length() != schema.computation_bindings.length() {
    fail("seed=\{seed}: computation_routes count mismatch")
  }
  if plan.record_plans.length() !=
    schema.entities.length() + schema.relations.length() {
    fail("seed=\{seed}: record_plans count mismatch")
  }

  // Invariant 2, 3, 4, 5, 9: Per-interaction Pass 1/2/4/6 invariants
  let binding_map : Map[String, @core.ComputationBinding] = Map([])
  for b in schema.computation_bindings {
    binding_map[b.id] = b
  }
  for p in plan.interaction_plans {
    if p.direct_subscriber_ids.length() > 0 {
      if !p.persist_interaction_event ||
        p.execution_mode != @core.ExecutionMode::TransactionalWrite {
        fail(
          "seed=\{seed}: subscribed interaction '\{p.interaction_name}' failed to upgrade",
        )
      }
    }
    if p.persistence == @core.EventPersistence::Ephemeral {
      if p.persist_interaction_event || p.direct_subscriber_ids.length() > 0 {
        fail(
          "seed=\{seed}: ephemeral interaction '\{p.interaction_name}' violated invariant",
        )
      }
    }
    let expected_replica = p.isolation == @core.ExecutionIsolation::ReadOnly &&
      p.read_consistency is @core.ReadConsistency::Replica(_)
    if p.route_to_read_replica != expected_replica {
      fail("seed=\{seed}: replica routing mismatch on '\{p.interaction_name}'")
    }
    let mut expect_serializable = false
    for cid in p.reachable_computation_ids {
      match binding_map.get(cid) {
        Some(b) =>
          if b.requires_serializable {
            expect_serializable = true
          } else {
            match b.spec {
              Transform(t) =>
                match t.track {
                  DataTrack(..) => expect_serializable = true
                  EventTrack(..) => ()
                }
              _ => ()
            }
          }
        None => fail("seed=\{seed}: unknown reachable computation id '\{cid}'")
      }
    }
    let expected_iso = if p.execution_mode == @core.ExecutionMode::ReadOnlyQuery {
      @core.ExecutionIsolation::ReadOnly
    } else if expect_serializable {
      @core.ExecutionIsolation::Serializable
    } else {
      @core.ExecutionIsolation::ReadCommitted
    }
    if p.isolation != expected_iso {
      fail("seed=\{seed}: isolation mismatch on '\{p.interaction_name}'")
    }
  }

  // Exact GetOne check
  let p_g1 = plan.find_interaction_plan(get1.name).unwrap()
  if subscribe_get_read {
    if !p_g1.persist_interaction_event ||
      p_g1.execution_mode != @core.ExecutionMode::TransactionalWrite {
      fail("seed=\{seed}: subscribed GetOne did not auto-upgrade")
    }
  } else if p_g1.execution_mode != @core.ExecutionMode::ReadOnlyQuery ||
    p_g1.persist_interaction_event ||
    !p_g1.skip_scheduler_wakeup {
    fail(
      "seed=\{seed}: unsubscribed GetOne did not take ReadOnlyQuery fast path",
    )
  }

  // Exact GetTwo outbox check
  let p_g2 = plan.find_interaction_plan(get2.name).unwrap()
  if use_outbox_on_get2 != p_g2.persist_interaction_event {
    fail("seed=\{seed}: GetTwo outbox liveness mismatch")
  }
  if p_g2.redacted_payload_items != ["tok"] {
    fail("seed=\{seed}: GetTwo @secret payload redaction missing")
  }

  // Exact CreateItem Pass 6 check
  let p_ci = plan.find_interaction_plan(create_item.name).unwrap()
  let ci_expect_ser = use_serializable_custom || use_data_track
  let ci_expected_iso = if ci_expect_ser {
    @core.ExecutionIsolation::Serializable
  } else {
    @core.ExecutionIsolation::ReadCommitted
  }
  if p_ci.isolation != ci_expected_iso {
    fail("seed=\{seed}: CreateItem Pass 6 isolation mismatch")
  }

  // Invariant 6: Pass 3 live_old_columns
  let rp_item = plan.find_record_plan(item_name).unwrap()
  for required_col in ["tenant_id", "price", "ts", "label", "active", "host"] {
    if !rp_item.live_old_columns.contains(required_col) {
      fail("seed=\{seed}: Item missing live_old_column '\{required_col}'")
    }
  }
  if rp_item.live_old_columns.contains("unused_note") {
    fail("seed=\{seed}: Item falsely marked unused_note as live_old")
  }
  let rp_host = plan.find_record_plan(host_name).unwrap()
  if !rp_host.live_old_columns.contains("ref_id") {
    fail(
      "seed=\{seed}: Host missing Lookup pointer_property ref_id in live_old_columns",
    )
  }
  let rp_ref = plan.find_record_plan(ref_name).unwrap()
  if !rp_ref.live_old_columns.contains("ext_key") ||
    !rp_ref.live_old_columns.contains("title") {
    fail("seed=\{seed}: Ref missing Lookup target columns in live_old_columns")
  }
  let rp_unsub = plan.find_record_plan(unsub_name).unwrap()
  if rp_unsub.requires_full_old_record_snapshot != use_side_effect_upd {
    fail("seed=\{seed}: Unsub full old snapshot mismatch")
  }

  // Invariant 7: Pass 4 @secret / @pii / @storageMode (including MergedEntity & Filtered-over-Merged!)
  if rp_host.redacted_secret_columns.contains("secret_col") != use_secret {
    fail("seed=\{seed}: Host @secret mismatch")
  }
  if (rp_host.pii_bindings.length() == 1) != use_pii {
    fail("seed=\{seed}: Host @pii mismatch")
  }
  let expect_merged_blob = use_blob || use_tight_blob_peer
  // The column is one with that of the peer, which is merged with it
  if (rp_host.external_blob_columns.length() == 1) != expect_merged_blob {
    fail("seed=\{seed}: Host @storageMode mismatch")
  }
  let expect_merged_blob_bytes = if use_tight_blob_peer { 2048 } else { 8192 }
  for vname in [merged_host_name, filtered_merged_host_name] {
    let rp_v = plan.find_record_plan(vname).unwrap()
    if rp_v.redacted_secret_columns.contains("secret_col") != use_secret {
      fail("seed=\{seed}: view '\{vname}' lost @secret annotation")
    }
    if (rp_v.pii_bindings.length() == 1) != use_pii {
      fail("seed=\{seed}: view '\{vname}' lost @pii annotation")
    }
    if (rp_v.external_blob_columns.length() == 1) != expect_merged_blob {
      fail("seed=\{seed}: view '\{vname}' lost @storageMode annotation")
    }
    if expect_merged_blob &&
      rp_v.external_blob_columns[0].max_inline_bytes != expect_merged_blob_bytes {
      fail(
        "seed=\{seed}: view '\{vname}' did not take conservative min max_inline_bytes",
      )
    }
  }

  // Invariant 7b (wildcard attribute_query): No literal "*" ever in watched_fields; WildSrc has wildcard Update [] & full old snapshot!
  for cr in plan.computation_routes {
    for w in cr.record_watches {
      if w.watched_fields.contains("*") {
        fail(
          "seed=\{seed}: literal '*' leaked into watched_fields of \{cr.binding_id}",
        )
      }
    }
  }
  let wild_route = plan.find_computation_route("wild_" + tag).unwrap()
  let mut wild_upd_ok = false
  for w in wild_route.record_watches {
    if w.record_name == wild_src_name &&
      w.mutation_kind == @core.MutationEventKind::Update &&
      w.watched_fields.length() == 0 {
      wild_upd_ok = true
    }
  }
  if !wild_upd_ok {
    fail("seed=\{seed}: WildSrc RecordDep Update watch was not wildcard []")
  }
  if !plan.find_record_plan(wild_src_name).unwrap().requires_full_old_record_snapshot {
    fail("seed=\{seed}: WildSrc missing requires_full_old_record_snapshot")
  }

  // Invariant 7c (ManyToMany join-table liveness): ManyToMany join-table relation via property_name marks source/target live
  let rp_m2m = plan.find_record_plan(m2m_rel_name).unwrap()
  if !rp_m2m.live_old_columns.contains("source") ||
    !rp_m2m.live_old_columns.contains("target") {
    fail(
      "seed=\{seed}: ManyToMany relation '\{m2m_rel_name}' missing source/target live_old_columns",
    )
  }

  // Invariant 8: Pass 5 zero redundant left-prefix & coverage of Min/LatestBy/Lookup/Hierarchy
  let explicit_full_btree : Array[(String, Array[String])] = [
    (host_name, ["id"]),
    (item_name, ["id"]),
    (ref_name, ["id"]),
    (mirror_name, ["id"]),
    (unsub_name, ["id"]),
    (peer_host_name, ["id"]),
    (wild_src_name, ["id"]),
    (tag_name, ["id"]),
    (m2m_rel_name, ["id"]),
  ]
  if use_unique_tc {
    explicit_full_btree.push((item_name, ["tenant_id", "code"]))
  }
  let seen_names : Map[String, Bool] = Map([])
  for i = 0; i < plan.inferred_indexes.length(); i = i + 1 {
    let a = plan.inferred_indexes[i]
    if !@core.is_valid_identifier(a.index.name) ||
      seen_names.contains(a.index.name) {
      fail(
        "seed=\{seed}: invalid or duplicate inferred index name '\{a.index.name}'",
      )
    }
    seen_names[a.index.name] = true
    if a.reason.length() == 0 {
      fail("seed=\{seed}: empty reason on inferred index '\{a.index.name}'")
    }
    // Never subsumed by explicit full BTree / UniqueConstraint / PK
    for ek in explicit_full_btree {
      if ek.0 == a.owner_record &&
        a.index.where_clause is None &&
        cols_is_left_prefix([..a.index.columns], ek.1) {
        fail(
          "seed=\{seed}: inferred index \{a.index.name} redundantly subsumed by explicit index",
        )
      }
    }
    // Never mutually left-prefix redundant within inferred_indexes
    for j = 0; j < plan.inferred_indexes.length(); j = j + 1 {
      if i != j {
        let b = plan.inferred_indexes[j]
        if a.owner_record == b.owner_record &&
          a.index.where_clause == b.index.where_clause &&
          a.index.index_method == @core.IndexMethod::BTree &&
          b.index.index_method == @core.IndexMethod::BTree &&
          cols_is_left_prefix([..a.index.columns], [..b.index.columns]) {
          fail(
            "seed=\{seed}: redundant left-prefix pair \{a.index.name} vs \{b.index.name}",
          )
        }
      }
    }
  }
  // Must cover Min(tenant_id, price), LatestBy(host, ts), HierarchyMatch(parent_id), Lookup target Ref(ext_key), full BTree (tag) and (label) despite partial/GIN explicit indexes!
  for
    required in [
      (item_name, ["tenant_id", "price"]),
      (item_name, ["host", "ts"]),
      (item_name, ["parent_id"]),
      (item_name, ["tag"]),
      (ref_name, ["ext_key"]),
    ] {
    if !has_index_covering_columns(
        required.0,
        required.1,
        explicit_full_btree,
        [..plan.inferred_indexes],
      ) {
      let cols_str = required.1.join(",")
      fail(
        "seed=\{seed}: missing inferred/explicit index covering \{required.0}(\{cols_str})",
      )
    }
  }

  // Invariant 10: explain() determinism & non-empty content
  let exp = schema.explain_plan()
  if exp != plan.explain() ||
    !exp.contains(get1.name) ||
    !exp.contains(item_name) {
    fail("seed=\{seed}: explain_plan() determinism/content failed")
  }
}

///|
test "Compiler edge cases: EntityIdentity subsumption, Retention::Ttl, KeyedProjection, ScopedSequence, ExternalProcess, and Outbox _InteractionEvent_ narrowing" {
  let item = @core.Entity::new(
    "WorkItem",
    properties=[
      @core.Property::string("org_id"),
      @core.Property::string("slug"),
      @core.Property::string("state"),
      @core.Property::int("attempt_fence"),
      @core.Property::timestamp("expires_at"),
      @core.Property::int("seq_no"),
      @core.Property::string("payload_a"),
      @core.Property::string("payload_b"),
    ],
    identity=Some(@core.EntityIdentity::new("id_org_slug", ["org_id", "slug"])),
    retention=Some(
      @core.EntityRetention::Ttl(
        partition_by=["org_id"],
        ttl=@core.RetentionTtl::new(
          timestamp_property="expires_at",
          max_age_ms=3600000L,
        ),
      ),
    ),
  )
  let proj_view = @core.Entity::new("WorkSummary", properties=[
    @core.Property::string("org_id"),
    @core.Property::string("summary_text"),
  ])
  let raw_src = @core.Entity::new("RawFeed", properties=[
    @core.Property::string("body"),
  ])
  let raw_view = @core.Entity::new("RawView", properties=[
    @core.Property::string("k"),
  ])

  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "m1",
      entities=[item, proj_view, raw_src, raw_view],
      interactions=[
        @core.Interaction::public(
          name="GetWork",
          action=@core.Action::new("gw", kind=@core.ActionKind::Get),
          data=Some(
            @core.Data::new(
              "WorkItem",
              policy=Some(
                @core.DataPolicy::new(
                  match_exp=Some(
                    @core.BoolExp::atom(
                      "org_id",
                      @core.MatchOp::eq(Json::string("o1")),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        @core.Interaction::public(
          name="ListWork",
          action=@core.Action::new("lw", kind=@core.ActionKind::Get),
          data=Some(@core.Data::new("WorkItem")),
        ),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("rsm_work"),
          target=@core.BindingTarget::Property(
            record="WorkItem",
            property="state",
          ),
          spec=@core.ComputationSpec::RecordStateMachine(
            @core.RecordStateMachineSpec::new(
              state_property="state",
              states=[
                @core.StateNodeSpec::new("pending"),
                @core.StateNodeSpec::new("running"),
                @core.StateNodeSpec::new("done"),
              ],
              initial_state="pending",
              transfers=[],
            ),
          ),
        ),
        @core.ComputationBinding::new(
          id=Some("seq_work"),
          target=@core.BindingTarget::Property(
            record="WorkItem",
            property="seq_no",
          ),
          spec=@core.ComputationSpec::ScopedSequence(
            @core.ScopedSequenceSpec::new(name="work_seq", scope=[
              @core.ScopedSequenceScopeItem::ScalarScope(
                name="org",
                scalar_type=@core.ScalarType::String,
                path="org_id",
              ),
            ]),
          ),
        ),
        // KeyedProjection with explicit attribute_query -> live_old_columns = ["payload_a"], full = false!
        @core.ComputationBinding::new(
          id=Some("kp_work"),
          target=@core.BindingTarget::Entity("WorkSummary"),
          spec=@core.ComputationSpec::KeyedProjection(
            @core.KeyedProjectionSpec::single_source(
              record_name="WorkItem",
              key_properties=["org_id"],
              callback_name="proj_work",
              attribute_query=["payload_a"],
            ),
          ),
        ),
        // KeyedProjection with empty attribute_query -> requires_full_old_record_snapshot = true on RawFeed!
        @core.ComputationBinding::new(
          id=Some("kp_raw"),
          target=@core.BindingTarget::Entity("RawView"),
          spec=@core.ComputationSpec::KeyedProjection(
            @core.KeyedProjectionSpec::single_source(
              record_name="RawFeed",
              key_properties=["k"],
              callback_name="proj_raw",
            ),
          ),
        ),
      ],
      outboxes=[
        // Narrow _InteractionEvent_ outbox matching ONLY GetWork (not ListWork)
        @core.OutboxSpec::new(
          name="ob_get_work_ev",
          topic="work.viewed",
          source_record=@core.interaction_event_entity_name,
          mutation_types=[@core.MutationEventKind::Create],
          match_exp=Some(
            @core.BoolExp::atom(
              "interaction_name",
              @core.MatchOp::eq(Json::string("GetWork")),
            ),
          ),
        ),
        // Update outbox with include_old_record=true and explicit payload_fields=["payload_b"] -> adds payload_b without forcing full=true!
        @core.OutboxSpec::new(
          name="ob_work_upd",
          topic="work.updated",
          source_record="WorkItem",
          mutation_types=[@core.MutationEventKind::Update],
          payload_fields=["payload_b"],
          include_old_record=true,
        ),
      ],
      external_processes=[
        @core.ExternalProcessSpec::new(
          name="ep_work",
          host_entity="WorkItem",
          attempt_fence_property="attempt_fence",
          outbox_topic="work.exec",
          state_property=Some("state"),
          trigger_state=Some("pending"),
          on_started=[
            @core.FieldPatchSpec::new(
              property="state",
              expr=@core.FieldPatchExpr::literal(Json::string("running")),
            ),
          ],
          on_completed=[
            @core.FieldPatchSpec::new(
              property="state",
              expr=@core.FieldPatchExpr::literal(Json::string("done")),
            ),
          ],
        ),
      ],
    ),
  ])

  let plan = schema.plan()

  // Outbox on _InteractionEvent_ with match_exp upgraded GetWork ONLY (ListWork stays ReadOnlyQuery!)
  let p_gw = plan.find_interaction_plan("GetWork").unwrap()
  assert_eq(p_gw.execution_mode, @core.ExecutionMode::TransactionalWrite)
  assert_eq(p_gw.persist_interaction_event, true)
  assert_eq(p_gw.direct_subscriber_ids, ["outbox:ob_get_work_ev"])
  let p_lw = plan.find_interaction_plan("ListWork").unwrap()
  assert_eq(p_lw.execution_mode, @core.ExecutionMode::ReadOnlyQuery)
  assert_eq(p_lw.persist_interaction_event, false)

  // Pass 3: WorkItem has exact live_old_columns (payload_a, payload_b, state) and full=false; RawFeed has full=true!
  let rp_work = plan.find_record_plan("WorkItem").unwrap()
  assert_eq(rp_work.requires_full_old_record_snapshot, false)
  assert_true(rp_work.live_old_columns.contains("payload_a"))
  assert_true(rp_work.live_old_columns.contains("payload_b"))
  assert_true(rp_work.live_old_columns.contains("state"))
  let rp_raw = plan.find_record_plan("RawFeed").unwrap()
  assert_eq(rp_raw.requires_full_old_record_snapshot, true)

  // Pass 5: EntityIdentity (org_id, slug) subsumed single-column (org_id) from DataPolicy & ScopedSequence!
  let work_idx_cols = plan
    .inferred_indexes_for("WorkItem")
    .map(fn(ix) { ix.index.columns })
  assert_false(work_idx_cols.contains(["org_id"]))
  // EntityRetention::Ttl synthesized (org_id, expires_at)
  assert_true(work_idx_cols.contains(["org_id", "expires_at"]))
  // ExternalProcess trigger_state synthesized (state)
  assert_true(work_idx_cols.contains(["state"]))
  // KeyedProjection synthesized key_properties index on WorkSummary(org_id) and RawView(k)
  assert_eq(
    plan.inferred_indexes_for("WorkSummary").map(fn(ix) { ix.index.columns }),
    [["org_id"]],
  )
  assert_eq(
    plan.inferred_indexes_for("RawView").map(fn(ix) { ix.index.columns }),
    [["k"]],
  )
}

///|
test "compiler pass regression: Pass 4 conservative propagation across MergedEntity, MergedRelation, and nested Filtered-over-Merged views" {
  let internal_user = @core.Entity::new("InternalUser", properties=[
    @core.Property::string("name"),
    @core.Property::string(
      "api_token",
      sensitivity=@core.FieldSensitivity::Secret,
    ),
    @core.Property::string(
      "email",
      sensitivity=@core.FieldSensitivity::Pii(
        subject_kind="User",
        subject_key_path="id",
      ),
    ),
    @core.Property::string(
      "bio",
      storage_mode=@core.StorageMode::ExternalBlobRef(max_inline_bytes=4096),
    ),
  ])
  let partner_user = @core.Entity::new("PartnerUser", properties=[
    @core.Property::string("name"),
    @core.Property::string("api_token"),
    @core.Property::string(
      "email",
      sensitivity=@core.FieldSensitivity::Pii(
        subject_kind="Partner",
        subject_key_path="partner_id",
      ),
    ),
    @core.Property::string("partner_id"),
    @core.Property::string(
      "bio",
      storage_mode=@core.StorageMode::ExternalBlobRef(max_inline_bytes=1024),
    ),
  ])
  // common_properties intentionally re-declares api_token/email/bio as Public/Inline:
  // Pass 4 MUST NOT downgrade stricter annotations from input entities!
  let all_users = @core.Entity::merged(
    "AllUsers",
    input_entities=["InternalUser", "PartnerUser"],
    common_properties=[
      @core.Property::string("name"),
      @core.Property::string("api_token"),
      @core.Property::string("email"),
      @core.Property::string("bio"),
    ],
  )
  let active_all_users = @core.Entity::filtered(
    "ActiveAllUsers",
    base_entity="AllUsers",
    match_exp=@core.BoolExp::atom("name", @core.MatchOp::ne(Json::string(""))),
  )
  let ext_base = @core.Entity::new("ExtBase", properties=[
    @core.Property::string("name"),
    @core.Property::string(
      "api_token",
      sensitivity=@core.FieldSensitivity::Secret,
    ),
    @core.Property::string(
      "email",
      sensitivity=@core.FieldSensitivity::Pii(
        subject_kind="User",
        subject_key_path="id",
      ),
    ),
    @core.Property::string(
      "bio",
      storage_mode=@core.StorageMode::ExternalBlobRef(max_inline_bytes=4096),
    ),
  ])
  let ext_peer = @core.Entity::new("ExtPeer", properties=[
    @core.Property::string("name"),
    @core.Property::string("api_token"),
    @core.Property::string(
      "email",
      sensitivity=@core.FieldSensitivity::Pii(
        subject_kind="Partner",
        subject_key_path="partner_id",
      ),
    ),
    @core.Property::string("partner_id"),
    @core.Property::string(
      "bio",
      storage_mode=@core.StorageMode::ExternalBlobRef(max_inline_bytes=1024),
    ),
  ])
  let filtered_ext_base = @core.Entity::filtered(
    "FilteredExtBase",
    base_entity="ExtBase",
    match_exp=@core.BoolExp::atom("name", @core.MatchOp::IsNotNull),
  )
  let merged_over_filtered = @core.Entity::merged(
    "MergedOverFiltered",
    input_entities=["FilteredExtBase", "ExtPeer"],
    common_properties=[
      @core.Property::string("api_token"),
      @core.Property::string("email"),
      @core.Property::string("bio"),
    ],
  )

  let rel_a = @core.Relation::new(
    name=Some("EdgeA"),
    source="InternalUser",
    source_property="links_a",
    target="PartnerUser",
    target_property="back_a",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::string(
        "secret_note",
        sensitivity=@core.FieldSensitivity::Secret,
      ),
      @core.Property::string(
        "contact",
        sensitivity=@core.FieldSensitivity::Pii(
          subject_kind="User",
          subject_key_path="source",
        ),
      ),
      @core.Property::string(
        "payload_blob",
        storage_mode=@core.StorageMode::ExternalBlobRef(max_inline_bytes=2048),
      ),
    ],
  )
  let rel_b = @core.Relation::new(
    name=Some("EdgeB"),
    source="InternalUser",
    source_property="links_b",
    target="PartnerUser",
    target_property="back_b",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::string("secret_note"),
      @core.Property::string("contact"),
      @core.Property::string(
        "payload_blob",
        storage_mode=@core.StorageMode::ExternalBlobRef(max_inline_bytes=512),
      ),
    ],
  )
  let merged_rel = @core.Relation::merged(
    name="AllEdges",
    input_relations=["EdgeA", "EdgeB"],
    source="InternalUser",
    source_property="all_links",
    target="PartnerUser",
    target_property="all_backs",
    cardinality=@core.Cardinality::ManyToMany,
    common_properties=[
      @core.Property::string("secret_note"),
      @core.Property::string("contact"),
      @core.Property::string("payload_blob"),
    ],
  )
  let filtered_merged_rel = @core.Relation::filtered(
    name="FilteredAllEdges",
    base_relation="AllEdges",
    source="InternalUser",
    source_property="f_links",
    target="PartnerUser",
    target_property="f_backs",
    cardinality=@core.Cardinality::ManyToMany,
    match_exp=@core.BoolExp::atom("secret_note", @core.MatchOp::IsNotNull),
  )

  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "m1",
      entities=[
        internal_user, partner_user, all_users, active_all_users, ext_base, ext_peer,
        filtered_ext_base, merged_over_filtered,
      ],
      relations=[rel_a, rel_b, merged_rel, filtered_merged_rel],
    ),
  ])
  let plan = schema.plan()

  for view_name in ["AllUsers", "ActiveAllUsers", "MergedOverFiltered"] {
    let rp = plan.find_record_plan(view_name).unwrap()
    assert_eq(rp.redacted_secret_columns, ["api_token"])
    assert_eq(rp.pii_bindings.length(), 2)
    assert_eq(rp.external_blob_columns.length(), 1)
    assert_eq(rp.external_blob_columns[0].column, "bio")
    // Conservative min(4096, 1024) = 1024
    assert_eq(rp.external_blob_columns[0].max_inline_bytes, 1024)
  }

  for rel_view in ["AllEdges", "FilteredAllEdges"] {
    let rp = plan.find_record_plan(rel_view).unwrap()
    assert_eq(rp.redacted_secret_columns, ["secret_note"])
    assert_eq(rp.pii_bindings.length(), 1)
    assert_eq(rp.pii_bindings[0].column, "contact")
    assert_eq(rp.external_blob_columns.length(), 1)
    assert_eq(rp.external_blob_columns[0].column, "payload_blob")
    // Conservative min(2048, 512) = 512
    assert_eq(rp.external_blob_columns[0].max_inline_bytes, 512)
  }
}

///|
test "compiler pass regression: Pass 2 wildcard routing and Pass 3 full old snapshot for empty and '*' attribute_query with match_exp" {
  let ticket = @core.Entity::new("Ticket", properties=[
    @core.Property::string("status"),
    @core.Property::int("priority"),
  ])
  let item_cb = @core.Entity::new("CallbackItem", properties=[
    @core.Property::string("status"),
    @core.Property::int("score"),
  ])
  let kp_src = @core.Entity::new("KpSource", properties=[
    @core.Property::string("status"),
    @core.Property::string("body"),
  ])
  let kp_dst = @core.Entity::new("KpView", properties=[
    @core.Property::string("k"),
  ])
  let dt_src = @core.Entity::new("DtSource", properties=[
    @core.Property::string("body"),
  ])
  let dt_dst = @core.Entity::new("DtView", properties=[
    @core.Property::string("body"),
  ])
  let host = @core.Entity::new("Dashboard", properties=[
    @core.Property::int("custom_open"),
    @core.Property::int("cb_count"),
    @core.Property::int("rt_val"),
    @core.Property::int("decl_count"),
    @core.Property::string("host_col"),
  ])
  let decl_src = @core.Entity::new("DeclSource", properties=[
    @core.Property::string("status"),
    @core.Property::string("memo"),
  ])

  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "m1",
      entities=[ticket, item_cb, kp_src, kp_dst, dt_src, dt_dst, host, decl_src],
      computation_bindings=[
        // 1. Custom RecordDep with attribute_query=[] AND match_exp=Some(...) -> wildcard Update [] & full old snapshot!
        @core.ComputationBinding::new(
          id=Some("custom_rec_dep"),
          target=@core.BindingTarget::Property(
            record="Dashboard",
            property="custom_open",
          ),
          spec=@core.ComputationSpec::Custom(
            @core.CustomComputationSpec::new(name="c_open", data_deps=[
              @core.DataDepSpec::new(
                "t",
                @core.DataDepKind::RecordDep(
                  record_name="Ticket",
                  attribute_query=[],
                  match_exp=Some(
                    @core.BoolExp::atom(
                      "status",
                      @core.MatchOp::eq(Json::string("open")),
                    ),
                  ),
                ),
              ),
            ]),
          ),
        ),
        // 2. Callback Count with attribute_query=[] AND match_exp=Some(...) -> wildcard Update [] & full old snapshot!
        @core.ComputationBinding::new(
          id=Some("cb_count_bind"),
          target=@core.BindingTarget::Property(
            record="Dashboard",
            property="cb_count",
          ),
          spec=@core.ComputationSpec::Count(
            @core.CountSpec::new(
              record_name="CallbackItem",
              match_exp=Some(
                @core.BoolExp::atom(
                  "status",
                  @core.MatchOp::eq(Json::string("active")),
                ),
              ),
              callback_name=Some("filter_cb"),
            ),
          ),
        ),
        // 3. KeyedProjection with attribute_query=["*"] AND match_exp=Some(...) -> wildcard Update [] (never ["*"]!) & full old snapshot!
        @core.ComputationBinding::new(
          id=Some("kp_star"),
          target=@core.BindingTarget::Entity("KpView"),
          spec=@core.ComputationSpec::KeyedProjection(
            @core.KeyedProjectionSpec::single_source(
              record_name="KpSource",
              key_properties=["k"],
              callback_name="proj_star",
              attribute_query=["*"],
              match_exp=Some(
                @core.BoolExp::atom(
                  "status",
                  @core.MatchOp::eq(Json::string("ok")),
                ),
              ),
            ),
          ),
        ),
        // 4. Transform(DataTrack) with attribute_query=["*"] -> wildcard Update [] & full old snapshot!
        @core.ComputationBinding::new(
          id=Some("dt_star"),
          target=@core.BindingTarget::Entity("DtView"),
          spec=@core.ComputationSpec::Transform(
            @core.TransformSpec::new(
              track=@core.TransformTrack::DataTrack(record_name="DtSource", attribute_query=[
                "*",
              ]),
              callback_name="dt_cb",
            ),
          ),
        ),
        // 5. RealTime with host attribute_query=["*"] -> host wildcard Update [] & host full old snapshot!
        @core.ComputationBinding::new(
          id=Some("rt_star"),
          target=@core.BindingTarget::Property(
            record="Dashboard",
            property="rt_val",
          ),
          spec=@core.ComputationSpec::RealTime(
            @core.RealTimeSpec::new(callback_name="rt_cb", attribute_query=["*"]),
          ),
        ),
        // 6. Control: declarative Count (no callback, no "*") keeps exact narrowing ["status"] & full=false!
        @core.ComputationBinding::new(
          id=Some("decl_count_bind"),
          target=@core.BindingTarget::Property(
            record="Dashboard",
            property="decl_count",
          ),
          spec=@core.ComputationSpec::Count(
            @core.CountSpec::new(
              record_name="DeclSource",
              match_exp=Some(
                @core.BoolExp::atom(
                  "status",
                  @core.MatchOp::eq(Json::string("open")),
                ),
              ),
            ),
          ),
        ),
      ],
    ),
  ])
  let plan = schema.plan()

  let get_upd_fields = fn(binding_id : String, rec : String) -> Array[String]? {
    let route = plan.find_computation_route(binding_id).unwrap()
    for w in route.record_watches {
      if w.record_name == rec &&
        w.mutation_kind == @core.MutationEventKind::Update {
        return Some([..w.watched_fields])
      }
    }
    None
  }

  assert_eq(get_upd_fields("custom_rec_dep", "Ticket"), Some([]))
  assert_eq(
    plan.find_record_plan("Ticket").unwrap().requires_full_old_record_snapshot,
    true,
  )

  assert_eq(get_upd_fields("cb_count_bind", "CallbackItem"), Some([]))
  assert_eq(
    plan.find_record_plan("CallbackItem").unwrap().requires_full_old_record_snapshot,
    true,
  )

  assert_eq(get_upd_fields("kp_star", "KpSource"), Some([]))
  assert_eq(
    plan.find_record_plan("KpSource").unwrap().requires_full_old_record_snapshot,
    true,
  )

  assert_eq(get_upd_fields("dt_star", "DtSource"), Some([]))
  assert_eq(
    plan.find_record_plan("DtSource").unwrap().requires_full_old_record_snapshot,
    true,
  )

  assert_eq(get_upd_fields("rt_star", "Dashboard"), Some([]))
  assert_eq(
    plan.find_record_plan("Dashboard").unwrap().requires_full_old_record_snapshot,
    true,
  )

  // Control: declarative Count without callback stays precisely narrowed!
  assert_eq(get_upd_fields("decl_count_bind", "DeclSource"), Some(["status"]))
  let rp_decl = plan.find_record_plan("DeclSource").unwrap()
  assert_eq(rp_decl.requires_full_old_record_snapshot, false)
  assert_eq(rp_decl.live_old_columns, ["status"])
}

///|
test "compiler pass regression: Pass 3 relation join-table source/target liveness via property_name and Pass 2 Lookup RelationPath FK watch" {
  let task = @core.Entity::new("AdvTask", properties=[
    @core.Property::int("tag_count"),
    @core.Property::int("reviewer_count"),
    @core.Property::string("owner_id"),
    @core.Property::string("owner_name"),
  ])
  let tag = @core.Entity::new("AdvTag", properties=[
    @core.Property::string("label"),
  ])
  let owner = @core.Entity::new("AdvOwner", properties=[
    @core.Property::string("name"),
  ])
  let m2m_rel = @core.Relation::new(
    name=Some("AdvTaskTags"),
    source="AdvTask",
    source_property="tags",
    target="AdvTag",
    target_property="tasks",
    cardinality=@core.Cardinality::ManyToMany,
  )
  let fk_rel = @core.Relation::new(
    name=Some("AdvTaskOwner"),
    source="AdvTask",
    source_property="owner_ref",
    target="AdvOwner",
    target_property="owned_tasks",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let prop_rel = @core.Relation::new(
    name=Some("AdvTaskReviewers"),
    source="AdvTask",
    source_property="reviewers",
    target="AdvOwner",
    target_property="reviewed_tasks",
    cardinality=@core.Cardinality::ManyToOne,
    properties=[@core.Property::string("role")],
  )

  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "m1",
      entities=[task, tag, owner],
      relations=[m2m_rel, fk_rel, prop_rel],
      computation_bindings=[
        // Legacy property_name over ManyToMany join table -> MUST mark source/target live on AdvTaskTags!
        @core.ComputationBinding::new(
          id=Some("task_tag_count"),
          target=@core.BindingTarget::Property(
            record="AdvTask",
            property="tag_count",
          ),
          spec=@core.ComputationSpec::Count(
            @core.CountSpec::new(
              record_name="AdvTag",
              property_name=Some("tags"),
            ),
          ),
        ),
        // Legacy property_name over ManyToOne-with-properties (join table!) -> MUST mark source/target live on AdvTaskReviewers!
        @core.ComputationBinding::new(
          id=Some("task_reviewer_count"),
          target=@core.BindingTarget::Property(
            record="AdvTask",
            property="reviewer_count",
          ),
          spec=@core.ComputationSpec::Count(
            @core.CountSpec::new(
              record_name="AdvOwner",
              property_name=Some("reviewers"),
            ),
          ),
        ),
        // Lookup with JoinKeySpec::RelationPath over inline FK relation -> MUST watch inline FK property "owner_ref" on AdvTask!
        @core.ComputationBinding::new(
          id=Some("task_owner_lookup"),
          target=@core.BindingTarget::Property(
            record="AdvTask",
            property="owner_name",
          ),
          spec=@core.ComputationSpec::Lookup(
            @core.LookupSpec::new(
              pointer_property="owner_id",
              target_entity="AdvOwner",
              projections=[
                @core.LookupProjectionField::new(
                  host_property="owner_name",
                  target_property="name",
                ),
              ],
              join_key=Some(
                @core.JoinKeySpec::relation_path(
                  "AdvTaskOwner",
                  direction=@core.JoinDirection::FromSource,
                ),
              ),
            ),
          ),
        ),
      ],
    ),
  ])
  let plan = schema.plan()

  let rp_m2m = plan.find_record_plan("AdvTaskTags").unwrap()
  assert_true(rp_m2m.live_old_columns.contains("source"))
  assert_true(rp_m2m.live_old_columns.contains("target"))

  let rp_prop_rel = plan.find_record_plan("AdvTaskReviewers").unwrap()
  assert_true(rp_prop_rel.live_old_columns.contains("source"))
  assert_true(rp_prop_rel.live_old_columns.contains("target"))

  let route_lk = plan.find_computation_route("task_owner_lookup").unwrap()
  let mut watched_owner_ref = false
  for w in route_lk.record_watches {
    if w.record_name == "AdvTask" &&
      w.mutation_kind == @core.MutationEventKind::Update {
      if w.watched_fields.contains("owner_ref") &&
        w.watched_fields.contains("owner_id") {
        watched_owner_ref = true
      }
    }
  }
  assert_true(watched_owner_ref)
  assert_true(
    plan.find_record_plan("AdvTask").unwrap().live_old_columns.contains(
      "owner_ref",
    ),
  )
}

///|
test "Compiler 40-seed deterministic mulberry32 multi-module compiler invariant checker" {
  for seed = 1; seed <= 40; seed = seed + 1 {
    verify_seed_multi_module_invariants(seed)
  }
}

///|
test "EventDepSpec::for_interactions prevents wildcard interaction pollution and explains wildcard listeners" {
  let doc = @core.Entity::new("RouteDoc", properties=[
    @core.Property::string("title"),
  ])
  let log_item = @core.Entity::new("RouteLog", properties=[
    @core.Property::string("summary"),
  ])
  let custom_log = @core.Entity::new("RouteCustomLog", properties=[
    @core.Property::string("note"),
  ])
  let get_docs = @core.Interaction::public(
    name="GetRouteDocs",
    action=@core.Action::new("getRouteDocs", kind=@core.ActionKind::Get),
    data=Some(@core.Data::new("RouteDoc")),
    read_consistency=@core.ReadConsistency::Replica(max_staleness_ms=None),
  )
  let ephem_ping = @core.Interaction::public(
    name="PingRouteHealth",
    action=@core.Action::new("ping", kind=@core.ActionKind::Get),
    data=Some(@core.Data::new("RouteDoc")),
    persistence=@core.EventPersistence::Ephemeral,
  )
  let publish_doc = @core.Interaction::public(
    name="PublishRouteDoc",
    action=@core.Action::new("publish", kind=@core.ActionKind::Create),
    data=Some(@core.Data::new("RouteDoc")),
  )
  let archive_doc = @core.Interaction::public(
    name="ArchiveRouteDoc",
    action=@core.Action::new("archive", kind=@core.ActionKind::Create),
    data=Some(@core.Data::new("RouteDoc")),
  )

  let exact_schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "exact_routing",
      entities=[doc, log_item, custom_log],
      interactions=[get_docs, ephem_ping, publish_doc, archive_doc],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("tf_publish_log"),
          target=@core.BindingTarget::Entity("RouteLog"),
          spec=@core.ComputationSpec::Transform(
            @core.TransformSpec::new(
              track=@core.TransformTrack::EventTrack(event_deps=[
                @core.EventDepSpec::for_interactions("pub_ev", [
                  "PublishRouteDoc",
                ]),
              ]),
              callback_name="emit_publish_log",
            ),
          ),
        ),
        @core.ComputationBinding::new(
          id=Some("custom_archive_log"),
          target=@core.BindingTarget::Entity("RouteCustomLog"),
          spec=@core.ComputationSpec::Custom(
            @core.CustomComputationSpec::new(name="emit_archive_log", event_deps=[
              @core.EventDepSpec::for_interactions("arch_ev", [
                "ArchiveRouteDoc",
              ]),
            ]),
          ),
        ),
      ],
    ),
  ])
  let plan = exact_schema.plan()
  assert_eq(plan.wildcard_interaction_listeners(), [])
  assert_true(plan.explain().contains("wildcard_interaction_listeners: []"))

  let get_plan = plan.find_interaction_plan("GetRouteDocs").unwrap()
  assert_eq(get_plan.execution_mode, @core.ExecutionMode::ReadOnlyQuery)
  assert_false(get_plan.persist_interaction_event)
  assert_true(get_plan.route_to_read_replica)
  assert_true(get_plan.skip_scheduler_wakeup)
  assert_eq(get_plan.direct_subscriber_ids, [])

  let ping_plan = plan.find_interaction_plan("PingRouteHealth").unwrap()
  assert_eq(ping_plan.execution_mode, @core.ExecutionMode::ReadOnlyQuery)
  assert_false(ping_plan.persist_interaction_event)

  let pub_plan = plan.find_interaction_plan("PublishRouteDoc").unwrap()
  assert_eq(pub_plan.direct_subscriber_ids, ["tf_publish_log"])
  let arch_plan = plan.find_interaction_plan("ArchiveRouteDoc").unwrap()
  assert_eq(arch_plan.direct_subscriber_ids, ["custom_archive_log"])

  let tf_route = plan.find_computation_route("tf_publish_log").unwrap()
  assert_false(tf_route.wildcard_interaction)
  assert_eq(tf_route.interaction_names, ["PublishRouteDoc"])

  let custom_route = plan.find_computation_route("custom_archive_log").unwrap()
  assert_false(custom_route.wildcard_interaction)
  assert_eq(custom_route.interaction_names, ["ArchiveRouteDoc"])

  // Wildcard EventDepSpec without interaction_names must be surfaced in wildcard_interaction_listeners & explain()
  let wild_schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "wild_routing",
      entities=[doc, log_item],
      interactions=[get_docs, publish_doc],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("wild_all_interactions"),
          target=@core.BindingTarget::Entity("RouteLog"),
          spec=@core.ComputationSpec::Transform(
            @core.TransformSpec::new(
              track=@core.TransformTrack::EventTrack(event_deps=[
                @core.EventDepSpec::new(
                  "any_ev", @core.interaction_event_entity_name,
                ),
              ]),
              callback_name="emit_all_log",
            ),
          ),
        ),
      ],
    ),
  ])
  let wild_plan = wild_schema.plan()
  assert_eq(wild_plan.wildcard_interaction_listeners(), [
    "wild_all_interactions",
  ])
  assert_true(
    wild_plan
    .explain()
    .contains("wildcard_interaction_listeners: [wild_all_interactions]"),
  )
  assert_eq(
    wild_plan.find_interaction_plan("GetRouteDocs").unwrap().execution_mode,
    @core.ExecutionMode::TransactionalWrite,
  )

  // Unknown interaction name in EventDepSpec.interaction_names must be rejected at compile time
  let mut rejected_unknown = false
  try {
    let _ = @core.Schema::compile([
      @core.SchemaModule::new(
        "bad_ref",
        entities=[doc, log_item],
        interactions=[publish_doc],
        computation_bindings=[
          @core.ComputationBinding::new(
            id=Some("bad_tf"),
            target=@core.BindingTarget::Entity("RouteLog"),
            spec=@core.ComputationSpec::Transform(
              @core.TransformSpec::new(
                track=@core.TransformTrack::EventTrack(event_deps=[
                  @core.EventDepSpec::for_interactions("bad_ev", [
                    "DoesNotExist",
                  ]),
                ]),
                callback_name="emit_bad",
              ),
            ),
          ),
        ],
      ),
    ])
  } catch {
    @core.SchemaError::UnknownReference(
      owner_kind="EventDepSpec",
      ref_kind="Interaction",
      ref_name="DoesNotExist",
      ..
    ) => rejected_unknown = true
    err => raise err
  }
  assert_true(rejected_unknown)
}

///|
test "AdmissionLockMode::HierarchyLock validation, Pass 1 lock upgrade, and Pass 5 parent_key index synthesis" {
  let folder = @core.Entity::new("DynFolder", properties=[
    @core.Property::string("parent_id", nullable=true),
    @core.Property::string("title"),
  ])
  let move_folder = @core.Interaction::public(
    name="MoveDynFolder",
    action=@core.Action::new("moveDynFolder", kind=@core.ActionKind::Update),
    data=Some(@core.Data::new("DynFolder")),
    admission_snapshot=Some(
      @core.AdmissionSnapshot::new([
        @core.AdmissionLockMode::hierarchy_lock(
          record_name="DynFolder",
          parent_key="parent_id",
          root_id_path="payload.root_id",
          attribute_query=["id", "parent_id"],
        ),
      ]),
    ),
  )
  let get_locked_folder = @core.Interaction::public(
    name="GetLockedDynFolder",
    action=@core.Action::new("getLocked", kind=@core.ActionKind::Get),
    data=Some(@core.Data::new("DynFolder")),
    admission_snapshot=Some(
      @core.AdmissionSnapshot::new([
        @core.AdmissionLockMode::HierarchyLock(
          record_name="DynFolder",
          parent_key="parent_id",
          root_id_path="payload.root_id",
          direction=@core.HierarchyDirection::Descendants,
          include_self=true,
          max_depth=32,
          attribute_query=["id"],
        ),
      ]),
    ),
  )

  let schema = @core.Schema::compile([
    @core.SchemaModule::new("dyn_hierarchy_mod", entities=[folder], interactions=[
      move_folder, get_locked_folder,
    ]),
  ])
  let plan = schema.plan()
  let has_parent_idx = plan
    .inferred_indexes_for("DynFolder")
    .iter()
    .any(fn(i) { i.index.columns == ["parent_id"] })
  assert_true(has_parent_idx)
  assert_eq(
    plan.find_interaction_plan("GetLockedDynFolder").unwrap().execution_mode,
    @core.ExecutionMode::TransactionalRead,
  )

  // Invalid root_id_path rejected
  let mut bad_path_rejected = false
  try {
    let bad_it = @core.Interaction::public(
      name="BadPathMove",
      action=@core.Action::new("badPath", kind=@core.ActionKind::Update),
      data=Some(@core.Data::new("DynFolder")),
      admission_snapshot=Some(
        @core.AdmissionSnapshot::new([
          @core.AdmissionLockMode::hierarchy_lock(
            record_name="DynFolder",
            parent_key="parent_id",
            root_id_path="payload..bad",
          ),
        ]),
      ),
    )
    let _ = @core.Schema::compile([
      @core.SchemaModule::new("bad_path_mod", entities=[folder], interactions=[
        bad_it,
      ]),
    ])
  } catch {
    @core.SchemaError::InvalidInteraction(interaction="BadPathMove", ..) =>
      bad_path_rejected = true
    err => raise err
  }
  assert_true(bad_path_rejected)

  // Unknown parent_key rejected
  let mut bad_parent_rejected = false
  try {
    let bad_it = @core.Interaction::public(
      name="BadParentMove",
      action=@core.Action::new("badParent", kind=@core.ActionKind::Update),
      data=Some(@core.Data::new("DynFolder")),
      admission_snapshot=Some(
        @core.AdmissionSnapshot::new([
          @core.AdmissionLockMode::hierarchy_lock(
            record_name="DynFolder",
            parent_key="no_such_parent",
            root_id_path="payload.root_id",
          ),
        ]),
      ),
    )
    let _ = @core.Schema::compile([
      @core.SchemaModule::new("bad_parent_mod", entities=[folder], interactions=[
        bad_it,
      ]),
    ])
  } catch {
    @core.SchemaError::UnknownReference(..) => bad_parent_rejected = true
    err => raise err
  }
  assert_true(bad_parent_rejected)

  // Non-positive max_depth rejected
  let mut bad_depth_rejected = false
  try {
    let bad_it = @core.Interaction::public(
      name="BadDepthMove",
      action=@core.Action::new("badDepth", kind=@core.ActionKind::Update),
      data=Some(@core.Data::new("DynFolder")),
      admission_snapshot=Some(
        @core.AdmissionSnapshot::new([
          @core.AdmissionLockMode::hierarchy_lock(
            record_name="DynFolder",
            parent_key="parent_id",
            root_id_path="payload.root_id",
            max_depth=0,
          ),
        ]),
      ),
    )
    let _ = @core.Schema::compile([
      @core.SchemaModule::new("bad_depth_mod", entities=[folder], interactions=[
        bad_it,
      ]),
    ])
  } catch {
    @core.SchemaError::InvalidInteraction(interaction="BadDepthMove", ..) =>
      bad_depth_rejected = true
    err => raise err
  }
  assert_true(bad_depth_rejected)
}

///|
test "condition_predicate_no_redundant_table_index: pure payload Condition.predicate does not synthesize table indexes while DataPolicy and AdmissionSnapshot still do" {
  let order = @core.Entity::new("Order", properties=[
    @core.Property::string("status"),
    @core.Property::string("customer_tier"),
    @core.Property::string("region"),
    @core.Property::decimal("amount", precision=18, scale=4),
    @core.Property::bytes("attachment", nullable=true),
  ])
  let folder = @core.Entity::new("Folder", properties=[
    @core.Property::string("parent_id", nullable=true),
    @core.Property::string("name"),
  ])
  let submit_order = @core.Interaction::new(
    name="SubmitOrder",
    action=@core.Action::new("submitOrder", kind=@core.ActionKind::Create),
    data=Some(
      @core.Data::new(
        "Order",
        policy=Some(
          @core.DataPolicy::new(
            match_exp=Some(
              @core.BoolExp::atom(
                "region",
                @core.MatchOp::eq(Json::string("us")),
              ),
            ),
          ),
        ),
      ),
    ),
    visibility=@core.InteractionVisibility::Protected,
  )
  let cond_payload_only = @core.Condition::new(
    "payload_tier_guard",
    predicate=Some(
      @core.BoolExp::and_(
        @core.BoolExp::atom("status", @core.MatchOp::eq(Json::string("open"))),
        @core.BoolExp::atom(
          "customer_tier",
          @core.MatchOp::eq(Json::string("vip")),
        ),
      ),
    ),
  )
  let cond_with_snapshot = @core.Condition::new(
    "folder_lock_guard",
    predicate=Some(
      @core.BoolExp::atom("amount", @core.MatchOp::gt(Json::string("0.0000"))),
    ),
    admission_snapshot=Some(
      @core.AdmissionSnapshot::new([
        @core.AdmissionLockMode::hierarchy_lock(
          record_name="Folder",
          parent_key="parent_id",
          root_id_path="payload.folder_id",
        ),
      ]),
    ),
  )
  let schema = @core.Schema::compile([
    @core.SchemaModule::new("order_mod", entities=[order, folder], interactions=[
      submit_order,
    ]),
    @core.SchemaModule::new("policy_mod", policy_bindings=[
      @core.PolicyBinding::new(
        interaction_name="SubmitOrder",
        conditions=@core.Conditions::and_(
          @core.Conditions::single(cond_payload_only),
          @core.Conditions::single(cond_with_snapshot),
        ),
      ),
    ]),
  ])
  let plan = schema.plan()
  let order_indexes = plan.inferred_indexes_for("Order")
  let has_region_idx = order_indexes
    .iter()
    .any(fn(i) { i.index.columns == ["region"] })
  assert_true(has_region_idx)
  for inf in order_indexes {
    assert_false(inf.index.columns.contains("status"))
    assert_false(inf.index.columns.contains("customer_tier"))
    assert_false(inf.index.columns.contains("amount"))
  }
  let folder_indexes = plan.inferred_indexes_for("Folder")
  assert_true(
    folder_indexes.iter().any(fn(i) { i.index.columns == ["parent_id"] }),
  )

  // Verify Property::bytes and ScopedSequenceInitializer::new convenience constructors
  let bytes_prop = @core.Property::bytes("raw_payload", nullable=false)
  assert_eq(
    bytes_prop.kind,
    @core.PropertyKind::Scalar(@core.ScalarType::Bytes),
  )
  assert_false(bytes_prop.nullable)
  let seq_init = @core.ScopedSequenceInitializer::new(
    record_name="Order",
    value_path="seq_no",
    scope_paths=[("region", "region")],
  )
  assert_eq(seq_init.record_name, "Order")
  assert_eq(seq_init.value_path, "seq_no")
  assert_eq(seq_init.scope_paths, [("region", "region")])
  assert_eq(seq_init.match_exp, None)
}

///|
test "AdmissionLockMode::RelatedRecordLock: compile validation, negative controls, Pass 5 index inference, and Pass 6 locked records" {
  let parent = @core.Entity::new("RelParent", properties=[
    @core.Property::string("status"),
    @core.Property::int("quota"),
  ])
  let child = @core.Entity::new("RelChild", properties=[
    @core.Property::string("title"),
    @core.Property::string("scalar_parent_id", nullable=true),
  ])
  let active_child = @core.Entity::filtered(
    "ActiveRelChild",
    base_entity="RelChild",
    match_exp=@core.BoolExp::atom("title", @core.MatchOp::IsNotNull),
  )
  let tag_ent = @core.Entity::new("RelTag", properties=[
    @core.Property::string("label"),
  ])
  let parent_child_rel = @core.Relation::new(
    name=Some("ParentChildren"),
    source="RelParent",
    source_property="children",
    target="RelChild",
    target_property="parent_ref",
    cardinality=@core.Cardinality::OneToMany,
  )
  let m2m_rel = @core.Relation::new(
    name=Some("ChildTags"),
    source="RelChild",
    source_property="tags",
    target="RelTag",
    target_property="children",
    cardinality=@core.Cardinality::ManyToMany,
  )
  let join_prop_rel = @core.Relation::new(
    name=Some("ChildLinks"),
    source="RelChild",
    source_property="linked_parent",
    target="RelParent",
    target_property="linked_children",
    cardinality=@core.Cardinality::ManyToOne,
    properties=[@core.Property::string("role")],
  )
  let summary = @core.Entity::new("ParentSummary", properties=[
    @core.Property::int("total_quota"),
  ])

  // Positive compile: scalar FK on FilteredEntity + inline OneToMany FK on base entity + Pass 6 Serializable reachability via parent_record_name
  let update_with_related_lock = @core.Interaction::public(
    name="UpdateWithRelatedLock",
    action=@core.Action::new("upd", kind=@core.ActionKind::Update),
    admission_snapshot=Some(
      @core.AdmissionSnapshot::new([
        @core.AdmissionLockMode::related_record_lock(
          child_record_name="ActiveRelChild",
          child_id_path="payload.child_id",
          foreign_key_field="scalar_parent_id",
          parent_record_name="RelParent",
          child_attribute_query=["title"],
          parent_attribute_query=["quota"],
        ),
        @core.AdmissionLockMode::related_record_lock(
          child_record_name="RelChild",
          child_id_path="payload.child_id",
          foreign_key_field="parent_ref",
          parent_record_name="RelParent",
        ),
      ]),
    ),
  )
  let get_with_related_lock = @core.Interaction::public(
    name="GetWithRelatedLock",
    action=@core.Action::new("get", kind=@core.ActionKind::Get),
    data=Some(@core.Data::new("RelChild")),
    admission_snapshot=Some(
      @core.AdmissionSnapshot::new([
        @core.AdmissionLockMode::related_record_lock(
          child_record_name="RelChild",
          child_id_path="payload.child_id",
          foreign_key_field="scalar_parent_id",
          parent_record_name="RelParent",
        ),
      ]),
    ),
  )
  let compiled = @core.Schema::compile([
    @core.SchemaModule::new(
      "related_lock_mod",
      entities=[parent, child, active_child, tag_ent, summary],
      relations=[parent_child_rel, m2m_rel, join_prop_rel],
      interactions=[update_with_related_lock, get_with_related_lock],
      computation_bindings=[
        // Attach a Custom computation depending ONLY on RelParent (forces Serializable when RelParent is locked!)
        @core.ComputationBinding::new(
          id=Some("parent_custom_summary"),
          target=@core.BindingTarget::Property(
            record="ParentSummary",
            property="total_quota",
          ),
          requires_serializable=true,
          spec=@core.ComputationSpec::Custom(
            @core.CustomComputationSpec::new(name="parent_custom_summary", data_deps=[
              @core.DataDepSpec::new(
                "parents",
                @core.DataDepKind::RecordDep(
                  record_name="RelParent",
                  match_exp=None,
                  attribute_query=["quota"],
                ),
              ),
            ]),
          ),
        ),
      ],
    ),
  ])
  let plan = compiled.plan()

  // Pass 5: scalar_parent_id inferred on physical RelChild even when declared via FilteredEntity ActiveRelChild,
  // and parent_ref inline FK column also inferred on RelChild.
  let child_indexes = plan.inferred_indexes_for("RelChild")
  assert_true(
    child_indexes.iter().any(fn(i) { i.index.columns == ["scalar_parent_id"] }),
  )
  assert_true(
    child_indexes.iter().any(fn(i) { i.index.columns == ["parent_ref"] }),
  )

  // Pass 6: UpdateWithRelatedLock has data=None and only RelParent has a Custom computation;
  // because collect_admission_locked_records_from_snapshot emits BOTH child and parent,
  // Pass 6 discovers parent_custom_summary and escalates to Serializable!
  let upd_plan = plan.find_interaction_plan("UpdateWithRelatedLock").unwrap()
  assert_true(
    upd_plan.reachable_computation_ids.contains("parent_custom_summary"),
  )
  assert_eq(upd_plan.isolation, @core.ExecutionIsolation::Serializable)

  // Pass 1: Get + RelatedRecordLock compiles to TransactionalRead (never zero-lock ReadOnlyQuery)
  let get_plan = plan.find_interaction_plan("GetWithRelatedLock").unwrap()
  assert_eq(get_plan.execution_mode, @core.ExecutionMode::TransactionalRead)

  // Negative controls:
  let compile_with_lock = fn(
    lock : @core.AdmissionLockMode,
    is_replica_get : Bool,
  ) -> Result[Unit, @core.SchemaError] {
    let it = @core.Interaction::public(
      name="NegLockInteraction",
      action=@core.Action::new(
        "neg",
        kind=if is_replica_get {
          @core.ActionKind::Get
        } else {
          @core.ActionKind::Update
        },
      ),
      data=if is_replica_get { Some(@core.Data::new("RelChild")) } else { None },
      read_consistency=if is_replica_get {
        @core.ReadConsistency::Replica(max_staleness_ms=Some(500L))
      } else {
        @core.ReadConsistency::Primary
      },
      admission_snapshot=Some(@core.AdmissionSnapshot::new([lock])),
    )
    try {
      let _ = @core.Schema::compile([
        @core.SchemaModule::new(
          "neg_mod",
          entities=[parent, child, active_child, tag_ent],
          relations=[parent_child_rel, m2m_rel, join_prop_rel],
          interactions=[it],
        ),
      ])
      Ok(())
    } catch {
      err => Err(err)
    }
  }

  // 1. Unknown child_record_name
  match
    compile_with_lock(
      @core.AdmissionLockMode::related_record_lock(
        child_record_name="MissingChild",
        child_id_path="payload.id",
        foreign_key_field="scalar_parent_id",
        parent_record_name="RelParent",
      ),
      false,
    ) {
    Err(@core.SchemaError::UnknownReference(ref_name="MissingChild", ..)) => ()
    _ => fail("expected UnknownReference(MissingChild)")
  }

  // 2. Unknown parent_record_name
  match
    compile_with_lock(
      @core.AdmissionLockMode::related_record_lock(
        child_record_name="RelChild",
        child_id_path="payload.id",
        foreign_key_field="scalar_parent_id",
        parent_record_name="MissingParent",
      ),
      false,
    ) {
    Err(@core.SchemaError::UnknownReference(ref_name="MissingParent", ..)) => ()
    _ => fail("expected UnknownReference(MissingParent)")
  }

  // 3. Join-table Relation passed as child_record_name or parent_record_name
  match
    compile_with_lock(
      @core.AdmissionLockMode::related_record_lock(
        child_record_name="ChildTags",
        child_id_path="payload.id",
        foreign_key_field="source",
        parent_record_name="RelParent",
      ),
      false,
    ) {
    Err(@core.SchemaError::UnknownReference(ref_name="ChildTags", ..)) => ()
    _ => fail("expected UnknownReference(ChildTags)")
  }

  // 4. Invalid child_id_path
  match
    compile_with_lock(
      @core.AdmissionLockMode::related_record_lock(
        child_record_name="RelChild",
        child_id_path="payload..bad",
        foreign_key_field="scalar_parent_id",
        parent_record_name="RelParent",
      ),
      false,
    ) {
    Err(@core.SchemaError::InvalidInteraction(..)) => ()
    _ => fail("expected InvalidInteraction for child_id_path")
  }

  // 5. Invalid foreign_key_field identifier (dotted)
  match
    compile_with_lock(
      @core.AdmissionLockMode::related_record_lock(
        child_record_name="RelChild",
        child_id_path="payload.id",
        foreign_key_field="parent.id",
        parent_record_name="RelParent",
      ),
      false,
    ) {
    Err(@core.SchemaError::InvalidInteraction(..)) => ()
    _ => fail("expected InvalidInteraction for dotted foreign_key_field")
  }

  // 6. Unknown foreign_key_field on child
  match
    compile_with_lock(
      @core.AdmissionLockMode::related_record_lock(
        child_record_name="RelChild",
        child_id_path="payload.id",
        foreign_key_field="nonexistent_fk",
        parent_record_name="RelParent",
      ),
      false,
    ) {
    Err(
      @core.SchemaError::UnknownReference(
        ref_name="RelChild.nonexistent_fk",
        ..
      ),
    ) => ()
    _ => fail("expected UnknownReference(RelChild.nonexistent_fk)")
  }

  // 7. Reverse 1:n collection side ("children" on RelParent) is NOT an inline FK
  match
    compile_with_lock(
      @core.AdmissionLockMode::related_record_lock(
        child_record_name="RelParent",
        child_id_path="payload.id",
        foreign_key_field="children",
        parent_record_name="RelChild",
      ),
      false,
    ) {
    Err(@core.SchemaError::UnknownReference(ref_name="RelParent.children", ..)) =>
      ()
    _ => fail("expected UnknownReference(RelParent.children)")
  }

  // 8. ManyToMany ("tags") and join-table ManyToOne-with-props ("linked_parent") are NOT inline FKs
  match
    compile_with_lock(
      @core.AdmissionLockMode::related_record_lock(
        child_record_name="RelChild",
        child_id_path="payload.id",
        foreign_key_field="tags",
        parent_record_name="RelTag",
      ),
      false,
    ) {
    Err(@core.SchemaError::UnknownReference(ref_name="RelChild.tags", ..)) => ()
    _ => fail("expected UnknownReference(RelChild.tags)")
  }
  match
    compile_with_lock(
      @core.AdmissionLockMode::related_record_lock(
        child_record_name="RelChild",
        child_id_path="payload.id",
        foreign_key_field="linked_parent",
        parent_record_name="RelParent",
      ),
      false,
    ) {
    Err(
      @core.SchemaError::UnknownReference(ref_name="RelChild.linked_parent", ..),
    ) => ()
    _ => fail("expected UnknownReference(RelChild.linked_parent)")
  }

  // 9. Get + Replica + RelatedRecordLock rejected by Pass 1
  match
    compile_with_lock(
      @core.AdmissionLockMode::related_record_lock(
        child_record_name="RelChild",
        child_id_path="payload.id",
        foreign_key_field="scalar_parent_id",
        parent_record_name="RelParent",
      ),
      true,
    ) {
    Err(@core.SchemaError::ConflictingReadConsistencyAnnotation(..)) => ()
    _ =>
      fail(
        "expected ConflictingReadConsistencyAnnotation for Replica+RelatedRecordLock",
      )
  }
}
