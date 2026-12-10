// Native Perceus zero-cycle memory stability stress test (`D-05`, `REQ-07`).
//
// Exercises full create-run-destroy lifecycle of the complete Axiom v2 engine suite
// strictly through the top-level `@axiom` facade:
// - Multi-module `@axiom.Schema::compile` & `CompiledSchemaPlan`
// - `SqliteDriver::open_memory()` & `Controller`
// - `LookupSpec`, `KeyedProjectionSpec`, `RecordStateMachineSpec`
// - `OutboxEngine`, `ScheduledTriggerEngine`, `ExternalProcessEngine`
// - `MigrationEngine`, `@secret` redaction, `@pii` `erase_subject`, and `close_driver`
//
// Emits `AXIOM_V2_PERCEUS:iters=<N>,dispatches=<D>` for external multi-window
// `/usr/bin/time -l` RSS and Peak Memory Footprint verification (`200` vs `600` iters).

///|
fn parse_perceus_iters() -> Int32 {
  match @axiom.get_env("AXIOM_PERCEUS_ITERS") {
    None => 200
    Some(raw) => {
      let mut acc = 0
      let mut valid = raw.length() > 0
      for c in raw {
        if c >= '0' && c <= '9' {
          acc = acc * 10 + (c.to_int() - '0'.to_int())
        } else {
          valid = false
          break
        }
      }
      if valid && acc > 0 {
        acc
      } else {
        200
      }
    }
  }
}

///|
fn perceus_build_v2_schema() -> @axiom.Schema raise Error {
  let user_entity = @axiom.Entity::new("User", properties=[
    @axiom.Property::string(
      "email",
      sensitivity=@axiom.FieldSensitivity::Pii(
        subject_kind="User",
        subject_key_path="id",
      ),
    ),
    @axiom.Property::string(
      "api_token",
      sensitivity=@axiom.FieldSensitivity::Secret,
    ),
  ])

  let asset_version = @axiom.Entity::new("AssetVersion", properties=[
    @axiom.Property::string("label"),
    @axiom.Property::int("duration_ms"),
  ])

  let asset_node = @axiom.Entity::new("AssetNode", properties=[
    @axiom.Property::string(
      "owner_user_id",
      nullable=true,
      sensitivity=@axiom.FieldSensitivity::Pii(
        subject_kind="User",
        subject_key_path="owner_user_id",
      ),
    ),
    @axiom.Property::string("version_id", nullable=true),
    @axiom.Property::string("display_label", nullable=true),
    @axiom.Property::int("display_duration_ms", nullable=true),
  ])

  let asset_summary = @axiom.Entity::new("AssetSummary", properties=[
    @axiom.Property::string("owner_user_id"),
    @axiom.Property::string("node_id"),
    @axiom.Property::string("summary_label"),
  ])

  let render_job = @axiom.Entity::new("RenderJob", properties=[
    @axiom.Property::string("prompt"),
    @axiom.Property::string("status", nullable=true),
    @axiom.Property::string("reviewer", nullable=true),
    @axiom.Property::string("output_url", nullable=true),
    @axiom.Property::int(
      "attempt_fence",
      default_value=Some(@axiom.DefaultValueSpec::Literal(Json::number(0.0))),
    ),
    @axiom.Property::int(
      "postprocess_fence",
      default_value=Some(@axiom.DefaultValueSpec::Literal(Json::number(0.0))),
    ),
  ])

  let create_user = @axiom.Interaction::public(
    name="CreateUser",
    action=@axiom.Action::new("CreateUser", kind=@axiom.ActionKind::Create),
    data=Some(@axiom.Data::new("User")),
    payload=Some(
      @axiom.Payload::new([
        @axiom.PayloadItem::new(
          "email",
          @axiom.PayloadItemType::Scalar(@axiom.ScalarType::String),
        ),
        @axiom.PayloadItem::new(
          "api_token",
          @axiom.PayloadItemType::Scalar(@axiom.ScalarType::String),
          sensitivity=@axiom.FieldSensitivity::Secret,
        ),
      ]),
    ),
  )

  let create_asset_node = @axiom.Interaction::public(
    name="CreateAssetNode",
    action=@axiom.Action::new("CreateAssetNode", kind=@axiom.ActionKind::Create),
    data=Some(@axiom.Data::new("AssetNode")),
  )

  let get_asset_node = @axiom.Interaction::public(
    name="GetAssetNode",
    action=@axiom.Action::new("GetAssetNode", kind=@axiom.ActionKind::Get),
    data=Some(@axiom.Data::new("AssetNode")),
    persistence=@axiom.EventPersistence::Auto,
    read_consistency=@axiom.ReadConsistency::Replica(
      max_staleness_ms=Some(5000L),
    ),
  )

  let submit_job = @axiom.Interaction::public(
    name="SubmitRenderJob",
    action=@axiom.Action::new(
      "SubmitRenderJob",
      kind=@axiom.ActionKind::Custom("SubmitRenderJob"),
    ),
  )

  let rsm = @axiom.RecordStateMachineSpec::new(
    state_property="status",
    owned_properties=["reviewer", "output_url"],
    states=[
      @axiom.StateNodeSpec::new("draft"),
      @axiom.StateNodeSpec::new("queued"),
      @axiom.StateNodeSpec::new("postprocessing"),
      @axiom.StateNodeSpec::new("completed"),
      @axiom.StateNodeSpec::new("expired"),
    ],
    initial_state="draft",
    transfers=[
      @axiom.RecordStateTransferSpec::new(
        current="draft",
        next="queued",
        trigger_record=@axiom.interaction_event_entity_name,
        target_id_path="payload.job_id",
        trigger_mutation=@axiom.MutationEventKind::Create,
        trigger_match=Some(
          @axiom.BoolExp::atom(
            "interaction_name",
            @axiom.MatchOp::Eq(Json::string("SubmitRenderJob")),
          ),
        ),
        patch_fields=[
          @axiom.FieldPatchSpec::new(
            property="reviewer",
            expr=@axiom.FieldPatchExpr::EventPath("payload.reviewer"),
          ),
        ],
      ),
    ],
  )

  let ep_spec = @axiom.ExternalProcessSpec::new(
    name="perceus_render_proc",
    host_entity="RenderJob",
    attempt_fence_property="attempt_fence",
    outbox_topic="perceus.render",
    state_property=Some("status"),
    trigger_state=Some("queued"),
    input_projection=["prompt", "reviewer"],
    timeout_ms=Some(5000L),
    on_completed=[
      @axiom.FieldPatchSpec::new(
        property="status",
        expr=@axiom.FieldPatchExpr::Literal(Json::string("postprocessing")),
      ),
      @axiom.FieldPatchSpec::new(
        property="output_url",
        expr=@axiom.FieldPatchExpr::OutcomePath("url"),
      ),
    ],
    on_expired=[
      @axiom.FieldPatchSpec::new(
        property="status",
        expr=@axiom.FieldPatchExpr::Literal(Json::string("expired")),
      ),
    ],
  )

  let postprocess_ep_spec = @axiom.ExternalProcessSpec::new(
    name="perceus_postprocess_proc",
    host_entity="RenderJob",
    attempt_fence_property="postprocess_fence",
    outbox_topic="perceus.postprocess",
    state_property=Some("status"),
    trigger_state=Some("postprocessing"),
    input_projection=["output_url"],
    on_completed=[
      @axiom.FieldPatchSpec::new(
        property="status",
        expr=@axiom.FieldPatchExpr::Literal(Json::string("completed")),
      ),
    ],
  )

  let asset_outbox = @axiom.OutboxSpec::new(
    name="perceus_asset_outbox",
    topic="perceus.asset.events",
    source_record="AssetNode",
    mutation_types=[
      @axiom.MutationEventKind::Create,
      @axiom.MutationEventKind::Delete,
    ],
    include_old_record=true,
  )

  let core_mod = @axiom.SchemaModule::new(
    "perceus_core_mod",
    entities=[user_entity, asset_version, asset_node],
    interactions=[create_user, create_asset_node, get_asset_node],
    outboxes=[asset_outbox],
  )

  let workflow_mod = @axiom.SchemaModule::new(
    "perceus_workflow_mod",
    entities=[asset_summary, render_job],
    interactions=[submit_job],
    computation_bindings=[
      @axiom.ComputationBinding::new(
        id=Some("perceus_node_version_lookup"),
        target=@axiom.BindingTarget::Properties(record="AssetNode", properties=[
          "display_label", "display_duration_ms",
        ]),
        spec=@axiom.ComputationSpec::Lookup(
          @axiom.LookupSpec::new(
            pointer_property="version_id",
            target_entity="AssetVersion",
            projections=[
              @axiom.LookupProjectionField::new(
                host_property="display_label",
                target_property="label",
              ),
              @axiom.LookupProjectionField::new(
                host_property="display_duration_ms",
                target_property="duration_ms",
              ),
            ],
          ),
        ),
      ),
      @axiom.ComputationBinding::new(
        id=Some("perceus_asset_summary_kp"),
        target=@axiom.BindingTarget::Entity("AssetSummary"),
        spec=@axiom.ComputationSpec::KeyedProjection(
          @axiom.KeyedProjectionSpec::new(
            sources=[
              @axiom.KeyedProjectionSourceSpec::new(
                alias_name="node",
                record_name="AssetNode",
                attribute_query=["id", "owner_user_id", "display_label"],
              ),
            ],
            key_properties=["owner_user_id", "node_id"],
            callback_name="perceus_asset_summary_proj",
          ),
        ),
      ),
      @axiom.ComputationBinding::new(
        id=Some("perceus_render_job_rsm"),
        target=@axiom.BindingTarget::Properties(
          record="RenderJob",
          properties=rsm.all_owned_properties(),
        ),
        spec=@axiom.ComputationSpec::RecordStateMachine(rsm),
      ),
    ],
    external_processes=[ep_spec, postprocess_ep_spec],
  )

  @axiom.Schema::compile([core_mod, workflow_mod])
}

///|
async fn run_perceus_v2_lifecycle_iteration(iter : Int32) -> Int32 {
  let mut dispatches = 0

  // 1. Multi-module Open Schema compile & CompiledSchemaPlan introspection
  let schema = perceus_build_v2_schema()
  let compiled_plan = schema.plan()
  let get_plan = compiled_plan.find_interaction_plan("GetAssetNode").unwrap()
  assert_eq(get_plan.execution_mode, @axiom.ExecutionMode::ReadOnlyQuery)
  assert_false(get_plan.persist_interaction_event)
  assert_true(compiled_plan.inferred_indexes.length() >= 1)

  // 2. Instantiate SqliteDriver, Controller, and all Axiom v2 engines
  let db = @axiom.SqliteDriver::open_memory()
  let clock = @axiom.ManualClock::new(
    initial_ms=1700000000000L + iter.to_int64() * 20000L,
  )
  let callbacks = @axiom.ComputationCallbacks::new()
  callbacks.register_keyed_projection("perceus_asset_summary_proj", fn(
    _ctx,
    _alias_name,
    rec,
    _deps,
  ) {
    match (rec.get("owner_user_id"), rec.get("id")) {
      (Some(@axiom.SqlValue::Text(uid)), Some(@axiom.SqlValue::Text(nid))) => {
        let lbl = match rec.get("display_label") {
          Some(@axiom.SqlValue::Text(s)) => s
          _ => "pending"
        }
        [
          @axiom.TransformRowOutput::entity(
            Map([
              ("owner_user_id", @axiom.SqlValue::Text(uid)),
              ("node_id", @axiom.SqlValue::Text(nid)),
              ("summary_label", @axiom.SqlValue::Text(lbl)),
            ]),
          ),
        ]
      }
      _ => []
    }
  })
  let managed = @axiom.new_managed_controller(
    schema,
    db,
    clock~,
    callbacks=Some(callbacks),
    config=@axiom.ControllerConfig::default(),
  )
  let ctrl = managed.controller
  let outbox_engine = managed.outbox.unwrap()

  ctrl.register_action("CreateUser", async fn(wctx, ictx) {
    let email = ictx.payload.get("email").unwrap().as_text().unwrap()
    let token = ictx.payload.get("api_token").unwrap().as_text().unwrap()
    let _ = wctx.create_fact(
      "User",
      Map([
        ("email", @axiom.SqlValue::Text(email)),
        ("api_token", @axiom.SqlValue::Text(token)),
      ]),
    )
  })
  ctrl.register_action("CreateAssetNode", async fn(wctx, ictx) {
    let uid = ictx.payload.get("owner_user_id").unwrap().as_text().unwrap()
    let vid = ictx.payload.get("version_id").unwrap().as_text().unwrap()
    let _ = wctx.create_fact(
      "AssetNode",
      Map([
        ("owner_user_id", @axiom.SqlValue::Text(uid)),
        ("version_id", @axiom.SqlValue::Text(vid)),
      ]),
    )
  })
  ctrl.register_action("SubmitRenderJob", fn(_wctx, _ictx) { () })

  // 3. Install schema & baseline manifest via MigrationEngine
  let migration_engine = @axiom.MigrationEngine::new()
  let setup_outcome = migration_engine.setup(
    ctrl,
    options=@axiom.SetupMigrationOptions::install(),
  )
  assert_true(setup_outcome.installed)

  // 4. Execute transactional dispatches exercising @secret, Lookup, KeyedProjection & ReadOnlyQuery
  let user_res = ctrl.dispatch(
    "CreateUser",
    @axiom.InteractionContext::new(
      payload=Map([
        ("email", @axiom.SqlValue::Text("u-\{iter}@mesh.example")),
        ("api_token", @axiom.SqlValue::Text("sec-tok-\{iter}")),
      ]),
    ),
  )
  dispatches += 1
  let mut user_id = ""
  for m in user_res.mutations {
    if m.record_name == "User" {
      user_id = m.record_id
      break
    }
  }
  assert_true(user_id.length() > 0)

  let ver = ctrl.create_fact(
    "AssetVersion",
    Map([
      ("label", @axiom.SqlValue::Text("v-\{iter}")),
      ("duration_ms", @axiom.SqlValue::Int(4200L)),
    ]),
  )
  let ver_id = ver.id().unwrap()

  let node_res = ctrl.dispatch(
    "CreateAssetNode",
    @axiom.InteractionContext::new(
      payload=Map([
        ("owner_user_id", @axiom.SqlValue::Text(user_id)),
        ("version_id", @axiom.SqlValue::Text(ver_id)),
      ]),
    ),
  )
  dispatches += 1
  let mut node_id = ""
  for m in node_res.mutations {
    if m.record_name == "AssetNode" {
      node_id = m.record_id
      break
    }
  }
  assert_true(node_id.length() > 0)

  // Verify Lookup multi-column projection & KeyedProjection convergence
  let loaded_node = ctrl
    .find_one(
      "AssetNode",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(node_id)),
    )
    .unwrap()
  assert_eq(
    loaded_node.get("display_label"),
    Some(@axiom.SqlValue::Text("v-\{iter}")),
  )
  assert_eq(
    loaded_node.get("display_duration_ms"),
    Some(@axiom.SqlValue::Int(4200L)),
  )
  let summaries = ctrl.storage.find(
    db,
    "AssetSummary",
    match_exp=@axiom.MatchExp::Eq("node_id", @axiom.SqlValue::Text(node_id)),
  )
  assert_eq(summaries.length(), 1)

  // Verify zero-write Auto Get ReadOnlyQuery dispatch
  let get_res = ctrl.dispatch(
    "GetAssetNode",
    @axiom.InteractionContext::new(),
    options=@axiom.DispatchOptions::new(
      query=Some(
        @axiom.GetQueryOptions::new(
          match_exp=Some(
            @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(node_id)),
          ),
        ),
      ),
    ),
  )
  dispatches += 1
  assert_true(get_res.read_only)
  assert_eq(get_res.data.length(), 1)

  // 5. RecordStateMachine + ExternalProcess + OutboxEngine + ScheduledTriggerEngine
  let job = ctrl.create_fact(
    "RenderJob",
    Map([("prompt", @axiom.SqlValue::Text("frame-\{iter}"))]),
  )
  let job_id = job.id().unwrap()
  let _ = ctrl.dispatch(
    "SubmitRenderJob",
    @axiom.InteractionContext::new(
      payload=Map([
        ("job_id", @axiom.SqlValue::Text(job_id)),
        ("reviewer", @axiom.SqlValue::Text("ops")),
      ]),
    ),
  )
  dispatches += 1

  let claimed = outbox_engine.claim_outbox_batch(
    db,
    "perceus-worker",
    topic=Some("perceus.render"),
    limit=10,
  )
  assert_eq(claimed.length(), 1)
  assert_true(outbox_engine.ack_outbox(db, claimed[0].id, "perceus-worker"))

  if iter % 2 == 0 {
    // Even iterations: test stale attempt_fence rejection + valid settlement
    let stale = @axiom.settle_external_process(
      ctrl,
      "perceus_render_proc",
      job_id,
      99L,
      @axiom.ExternalProcessOutcome::Completed(
        Map([("url", Json::string("https://stale.example/out.mp4"))]),
      ),
    )
    assert_true(stale is @axiom.SettleOutcome::StaleAttemptIgnored(..))
    let applied = @axiom.settle_external_process(
      ctrl,
      "perceus_render_proc",
      job_id,
      1L,
      @axiom.ExternalProcessOutcome::Completed(
        Map([("url", Json::string("https://cdn.example/out-\{iter}.mp4"))]),
      ),
    )
    assert_true(applied is @axiom.SettleOutcome::Applied(..))
    // Verify same-tx chained ExternalProcess (perceus_render_proc -> perceus_postprocess_proc)
    let chained_outbox = outbox_engine.claim_outbox_batch(
      db,
      "perceus-postprocess-worker",
      topic=Some("perceus.postprocess"),
      limit=10,
    )
    assert_eq(chained_outbox.length(), 1)
    assert_true(
      outbox_engine.ack_outbox(
        db,
        chained_outbox[0].id,
        "perceus-postprocess-worker",
      ),
    )
    let post_applied = managed.settle_external_process(
      "perceus_postprocess_proc",
      job_id,
      1L,
      @axiom.ExternalProcessOutcome::Completed(Map([])),
    )
    assert_true(post_applied is @axiom.SettleOutcome::Applied(..))
    let settled = ctrl
      .find_one(
        "RenderJob",
        @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(job_id)),
      )
      .unwrap()
    assert_eq(settled.get("status"), Some(@axiom.SqlValue::Text("completed")))
    assert_eq(settled.get("postprocess_fence"), Some(@axiom.SqlValue::Int(1L)))
  } else {
    // Odd iterations: advance ManualClock past timeout_ms and fire ScheduledTrigger
    clock.advance(6000L)
    let drained = @axiom.drain_due_triggers(
      ctrl,
      now_ms=Some(@axiom.Clock::now_ms(clock)),
      limit=10,
      lease_owner="perceus-timer",
    )
    assert_eq(drained.length(), 1)
    assert_true(drained[0] is @axiom.DrainTriggerOutcome::Fired(..))
    let expired = ctrl
      .find_one(
        "RenderJob",
        @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(job_id)),
      )
      .unwrap()
    assert_eq(expired.get("status"), Some(@axiom.SqlValue::Text("expired")))
  }

  // 6. Cross-table PII erasure + Scheduler cascade + manifest check
  let erase_rep = ctrl.erase_subject(
    "User",
    user_id,
    @axiom.PiiErasureMode::Erase,
  )
  assert_true(erase_rep.fact_rows_erased >= 2)
  assert_eq(
    ctrl.storage
    .find(
      db,
      "AssetSummary",
      match_exp=@axiom.MatchExp::Eq("node_id", @axiom.SqlValue::Text(node_id)),
    )
    .length(),
    0,
  )
  assert_true(@axiom.load_migration_manifest(db) is Some(_))

  // 7. Explicitly close SQLite handle before Perceus drops all handles
  managed.close()
  dispatches
}

///|
async test "[Q06-C3-P1] native Perceus Axiom v2 high-frequency lifecycle stress without cycle leaks" {
  let iters = parse_perceus_iters()
  let mut total_dispatches = 0
  for i = 0; i < iters; i = i + 1 {
    total_dispatches += run_perceus_v2_lifecycle_iteration(i)
  }
  assert_true(total_dispatches >= iters * 2)
  println("AXIOM_V2_PERCEUS:iters=\{iters},dispatches=\{total_dispatches}")
}
