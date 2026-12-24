///|
/// Minimal schema for issue #19: one fact entity and a `Custom` write
/// interaction that has neither an action handler nor any event subscriber.
fn handler_closure_baseline_schema() -> @core.Schema raise @core.SchemaError {
  let note = @core.Entity::new("HcNote", properties=[
    @core.Property::string("title", nullable=false),
  ])
  let ghost = @core.Interaction::new(
    name="HcGhost",
    action=@core.Action::new("hc_ghost", kind=@core.ActionKind::Custom("ghost")),
    visibility=@core.InteractionVisibility::Public,
  )
  @core.Schema::compile([
    @core.SchemaModule::new("handler_closure_baseline", entities=[note], interactions=[
      ghost,
    ]),
  ])
}

///|
/// Characterizes the pre-existing behavior described in issue #19: dispatching a
/// handler-less, unsubscribed `Custom` interaction commits successfully and the
/// only mutation is the persisted interaction event row; registering a handler
/// whose name matches no compiled interaction is silently accepted.
async fn run_handler_closure_baseline(drv : &@driver.DatabaseDriver) -> Unit {
  let schema = handler_closure_baseline_schema()
  assert_eq(schema.plan.subscribers_for_interaction("HcGhost"), [])
  let ctrl = @runtime.Controller::new(schema, drv)
  ctrl.setup()
  // A handler for a name that matches no compiled interaction is accepted.
  ctrl.register_action("HcGhostTypo", async fn(wctx, _ctx) {
    let _ = wctx.create_fact(
      "HcNote",
      Map([("title", @driver.SqlValue::Text("never"))]),
    )
  })
  let res = ctrl.dispatch("HcGhost", @runtime.InteractionContext::new())
  assert_eq(res.interaction_name, "HcGhost")
  assert_false(res.read_only)
  for m in res.mutations {
    assert_eq(m.record_name, @core.interaction_event_entity_name)
  }
  assert_eq(ctrl.count("HcNote"), 0L)
}

///|
async test "issue 19 baseline: handler-less Custom dispatch is a silent no-op (sqlite + pg)" {
  let sq : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  run_handler_closure_baseline(sq)
  sq.close()
  let _ : Unit = @driver.with_isolated_pg_db("hc_baseline", max_connections=2, async fn(
    pg,
  ) {
    let pg_drv : &@driver.DatabaseDriver = pg
    run_handler_closure_baseline(pg_drv)
  })
}

///|
fn hc_custom(name : String) -> @core.Interaction {
  @core.Interaction::new(
    name~,
    action=@core.Action::new(name, kind=@core.ActionKind::Custom(name)),
    visibility=@core.InteractionVisibility::Public,
  )
}

///|
/// Schema covering every classification of `Controller::handler_closure_violations`.
fn handler_closure_matrix_schema() -> @core.Schema raise @core.SchemaError {
  let note = @core.Entity::new("HcNote", properties=[
    @core.Property::string("title", nullable=false),
    @core.Property::string("status"),
  ])
  let rsm = @core.RecordStateMachineSpec::new(
    state_property="status",
    states=[@core.StateNodeSpec::new("open"), @core.StateNodeSpec::new("done")],
    initial_state="open",
    transfers=[
      @core.RecordStateTransferSpec::new(
        current="open",
        next="done",
        trigger_record=@core.interaction_event_entity_name,
        target_id_path="payload.note_id",
        trigger_match=Some(
          @core.BoolExp::atom(
            "interaction_name",
            @core.MatchOp::eq(Json::string("HcRsmDriven")),
          ),
        ),
      ),
    ],
  )
  @core.Schema::compile([
    @core.SchemaModule::new(
      "handler_closure_matrix",
      entities=[note],
      interactions=[
        hc_custom("HcGhost"),
        hc_custom("HcHandled"),
        hc_custom("HcRsmDriven"),
        hc_custom("HcWildcardOnly"),
        @core.Interaction::new(
          name="HcCreate",
          action=@core.Action::new("hc_create", kind=@core.ActionKind::Create),
          visibility=@core.InteractionVisibility::Public,
        ),
        @core.Interaction::new(
          name="HcRead",
          action=@core.Action::new("hc_read", kind=@core.ActionKind::Get),
          data=Some(@core.Data::new("HcNote")),
          visibility=@core.InteractionVisibility::Public,
        ),
      ],
      side_effects=[
        // Wildcard consumer of every default-entity interaction event: covers nothing.
        @core.RecordMutationSideEffect::new(
          name="hc_every_event",
          record_name=@core.interaction_event_entity_name,
          handler_name="hc_every_event",
          mutation_types=[@core.MutationEventKind::Create],
        ),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("hc_note_status"),
          target=@core.BindingTarget::Property(
            record="HcNote",
            property="status",
          ),
          spec=@core.ComputationSpec::RecordStateMachine(rsm),
        ),
      ],
    ),
  ])
}

///|
fn hc_violation(
  name : String,
  kind : @runtime.HandlerClosureViolationKind,
) -> @runtime.HandlerClosureViolation {
  { interaction_name: name, kind, }
}

///|
/// The check is a pure read of the compiled plan and the handler registry, so it is
/// exercised against both drivers without `setup` (no SQL is issued).
fn run_handler_closure_matrix(drv : &@driver.DatabaseDriver) -> Unit raise {
  let schema = handler_closure_matrix_schema()
  let ctrl = @runtime.Controller::new(schema, drv)
  ctrl.register_action("HcHandled", fn(_wctx, _ctx) { () })
  ctrl.register_action("HcGhostTypo", fn(_wctx, _ctx) { () })

  // Missing handler (unsubscribed / wildcard-only Custom) and unmatched handler name.
  // Not reported: HcHandled (handler), HcRsmDriven (named RSM trigger),
  // HcCreate (non-Custom kind), HcRead (Get).
  assert_eq(ctrl.handler_closure_violations(), [
    hc_violation("HcGhost", MissingHandler),
    hc_violation("HcGhostTypo", UnmatchedHandler),
    hc_violation("HcWildcardOnly", MissingHandler),
  ])
  let msg = try {
    ctrl.verify_handler_closure()
    ""
  } catch {
    @runtime.RuntimeError::Unsupported(m) => m
    _ => "unexpected error"
  }
  assert_eq(
    msg, "Controller handler closure check failed; violations: HcGhost (missing handler), HcGhostTypo (unmatched handler), HcWildcardOnly (missing handler)",
  )

  // `ignore` suppresses named entries of either kind.
  assert_eq(
    ctrl.handler_closure_violations(ignore=["HcWildcardOnly", "HcGhostTypo"]),
    [hc_violation("HcGhost", MissingHandler)],
  )

  // Registering the missing handler closes it; verify passes once only ignored remain.
  ctrl.register_action("HcGhost", fn(_wctx, _ctx) { () })
  ctrl.verify_handler_closure(ignore=["HcWildcardOnly", "HcGhostTypo"])
  assert_eq(ctrl.handler_closure_violations(), [
    hc_violation("HcGhostTypo", UnmatchedHandler),
    hc_violation("HcWildcardOnly", MissingHandler),
  ])
}

///|
async test "issue 19: handler_closure_violations reports missing and unmatched handlers (sqlite + pg)" {
  let sq : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  run_handler_closure_matrix(sq)
  sq.close()
  let _ : Unit = @driver.with_isolated_pg_db("hc_matrix", max_connections=2, fn(
    pg,
  ) raise {
    let pg_drv : &@driver.DatabaseDriver = pg
    run_handler_closure_matrix(pg_drv)
  })
}

///|
/// The check is opt-in: `setup` and `dispatch` keep succeeding for a schema with
/// violations until `verify_handler_closure` is called explicitly.
async fn run_handler_closure_opt_in(drv : &@driver.DatabaseDriver) -> Unit {
  let ctrl = @runtime.Controller::new(handler_closure_baseline_schema(), drv)
  ctrl.setup()
  let _ = ctrl.dispatch("HcGhost", @runtime.InteractionContext::new())
  assert_eq(ctrl.handler_closure_violations(), [
    hc_violation("HcGhost", MissingHandler),
  ])
  let raised = try {
    ctrl.verify_handler_closure()
    false
  } catch {
    @runtime.RuntimeError::Unsupported(_) => true
    _ => false
  }
  assert_true(raised)
}

///|
async test "issue 19: handler closure check is opt-in and never changes setup/dispatch (sqlite + pg)" {
  let sq : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  run_handler_closure_opt_in(sq)
  sq.close()
  let _ : Unit = @driver.with_isolated_pg_db("hc_opt_in", max_connections=2, async fn(
    pg,
  ) {
    let pg_drv : &@driver.DatabaseDriver = pg
    run_handler_closure_opt_in(pg_drv)
  })
}

///|
/// Review follow-up schema: ports declared on business records, hook-only
/// interactions, an event source, and an `auto_erase_subject` interaction.
fn handler_closure_review_schema() -> @core.Schema raise @core.SchemaError {
  let doc = @core.Entity::new("HcDoc", properties=[
    @core.Property::string("title"),
    @core.Property::string("job_state"),
    @core.Property::int("attempt_fence"),
  ])
  let user = @core.Entity::new("HcUser", properties=[
    @core.Property::string(
      "email",
      sensitivity=@core.FieldSensitivity::Pii(
        subject_kind="HcUser",
        subject_key_path="id",
      ),
    ),
  ])
  @core.Schema::compile([
    @core.SchemaModule::new(
      "handler_closure_review",
      entities=[doc, user],
      event_sources=[@core.EventSource::new("hc_webhook", "HcDoc")],
      interactions=[
        hc_custom("HcEditDoc"),
        hc_custom("HcStartJob"),
        hc_custom("HcPostCommitOnly"),
        hc_custom("HcAfterDispatchOnly"),
        @core.Interaction::new(
          name="HcEraseUser",
          action=@core.Action::new(
            "hc_erase_user",
            kind=@core.ActionKind::Custom("hc_erase_user"),
          ),
          visibility=@core.InteractionVisibility::Public,
          auto_erase_subject=Some(
            @core.AutoEraseSubjectSpec::new(
              subject_kind="HcUser",
              subject_id_path="payload.user_id",
            ),
          ),
        ),
      ],
      outboxes=[
        // Fires only when HcEditDoc updates an HcDoc row; without a handler it never does.
        @core.OutboxSpec::new(
          name="hc_doc_update",
          topic="hc.doc",
          source_record="HcDoc",
          mutation_types=[@core.MutationEventKind::Update],
          interaction_names=["HcEditDoc"],
        ),
      ],
      external_processes=[
        // Starts only when HcStartJob moves an HcDoc host row into `queued`.
        @core.ExternalProcessSpec::new(
          name="hc_doc_job",
          host_entity="HcDoc",
          attempt_fence_property="attempt_fence",
          outbox_topic="hc.job",
          state_property=Some("job_state"),
          trigger_state=Some("queued"),
          trigger_interaction_names=["HcStartJob"],
        ),
      ],
    ),
  ])
}

///|
fn run_handler_closure_review_matrix(
  drv : &@driver.DatabaseDriver,
) -> Unit raise {
  let ctrl = @runtime.Controller::new(handler_closure_review_schema(), drv)
  // Hook-only interactions count as handled.
  ctrl.register_post_commit("HcPostCommitOnly", fn(_pc) { None })
  ctrl.register_after_dispatch("HcAfterDispatchOnly", fn(_ad) { Map([]) })
  // Hooks may be keyed by an EventSource name.
  ctrl.register_after_dispatch("hc_webhook", fn(_ad) { Map([]) })
  ctrl.register_post_commit("hc_webhook", fn(_pc) { None })
  // Hook names matching nothing are unmatched; a name typo'd in two registries is
  // reported once.
  ctrl.register_post_commit("HcPostCommitTypo", fn(_pc) { None })
  ctrl.register_action("HcDocTypo", fn(_wctx, _ctx) { () })
  ctrl.register_after_dispatch("HcDocTypo", fn(_ad) { Map([]) })

  // Not reported: HcPostCommitOnly / HcAfterDispatchOnly (hooks), HcEraseUser
  // (auto_erase_subject). Reported: business-record outbox / external process
  // naming a handler-less interaction never fire.
  assert_eq(ctrl.handler_closure_violations(), [
    hc_violation("HcDocTypo", UnmatchedHandler),
    hc_violation("HcEditDoc", MissingHandler),
    hc_violation("HcPostCommitTypo", UnmatchedHandler),
    hc_violation("HcStartJob", MissingHandler),
  ])

  // Registering the write handlers closes the missing entries.
  ctrl.register_action("HcEditDoc", fn(_wctx, _ctx) { () })
  ctrl.register_action("HcStartJob", fn(_wctx, _ctx) { () })
  ctrl.verify_handler_closure(ignore=["HcDocTypo", "HcPostCommitTypo"])
}

///|
async test "issue 19: business-record ports, hooks and auto_erase_subject in handler closure (sqlite + pg)" {
  let sq : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  run_handler_closure_review_matrix(sq)
  sq.close()
  let _ : Unit = @driver.with_isolated_pg_db("hc_review", max_connections=2, fn(
    pg,
  ) raise {
    let pg_drv : &@driver.DatabaseDriver = pg
    run_handler_closure_review_matrix(pg_drv)
  })
}
