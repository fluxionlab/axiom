///|
fn sm_test_build_decisions(
  diff : @migration.MigrationDiff,
  event_handler_ref~ : String = "default_event_handler",
  comp_overrides~ : Map[String, @migration.ComputationDecisionKind] = Map([]),
  state_mappings~ : Map[String, Map[String, String?]] = Map([]),
) -> Array[@migration.MigrationDecision] {
  let decisions : Array[@migration.MigrationDecision] = []
  for req in diff.required_decisions {
    match req {
      @migration.MigrationDecisionRequirement::Computation(
        id~,
        data_context~,
        recommended_decision~,
        reason~,
      ) => {
        let chosen = match comp_overrides.get(id) {
          Some(ov) => ov
          None =>
            match comp_overrides.get(data_context) {
              Some(ov2) => ov2
              None => recommended_decision
            }
        }
        decisions.push(
          @migration.MigrationDecision::Computation(
            id~,
            data_context~,
            decision=chosen,
            reason~,
          ),
        )
      }
      @migration.MigrationDecisionRequirement::ComputationTakeover(
        data_context~,
        computation_id~,
        target_type~,
        old_data_strategy~,
        expected_existing_count~,
        expected_host_count~,
        destructive_scope_ref~,
        reason~,
      ) =>
        decisions.push(
          @migration.MigrationDecision::ComputationTakeover(
            data_context~,
            computation_id~,
            target_type~,
            old_data_strategy~,
            expected_existing_count~,
            expected_host_count~,
            destructive_scope_ref~,
            reason~,
          ),
        )
      @migration.MigrationDecisionRequirement::EventRebuildHandler(
        data_context~,
        reason~,
      ) => {
        let skip_for_state_only = match comp_overrides.get(data_context) {
          Some(@migration.ComputationDecisionKind::StateOnly) => true
          _ => false
        }
        if !skip_for_state_only {
          decisions.push(
            @migration.MigrationDecision::EventRebuildHandler(
              data_context~,
              handler_ref=event_handler_ref,
              reason~,
            ),
          )
        }
      }
      @migration.MigrationDecisionRequirement::StateGraphMapping(
        data_context~,
        removed_state_names~,
        reason~,
        ..
      ) => {
        let mapping = match state_mappings.get(data_context) {
          Some(m) => m
          None => {
            let auto_map : Map[String, String?] = Map([])
            for rem in removed_state_names {
              auto_map.set(rem, None)
            }
            auto_map
          }
        }
        decisions.push(
          @migration.MigrationDecision::StateGraphMapping(
            data_context~,
            mapping~,
            reason~,
          ),
        )
      }
      @migration.MigrationDecisionRequirement::AsyncCompletionHandler(
        data_context~,
        reason~,
      ) =>
        decisions.push(
          @migration.MigrationDecision::AsyncCompletionHandler(
            data_context~,
            handler_ref="default_async_handler",
            reason~,
          ),
        )
      @migration.MigrationDecisionRequirement::DestructiveScope(
        data_context~,
        record_name~,
        ids~,
        reason~,
      ) =>
        decisions.push(
          @migration.MigrationDecision::DestructiveScope(
            data_context~,
            record_name~,
            ids=ids.copy(),
            reason~,
          ),
        )
      @migration.MigrationDecisionRequirement::EmptyFactRecordRemoval(
        record_name~,
        table_name~,
        expected_count~,
        reason~,
      ) =>
        decisions.push(
          @migration.MigrationDecision::EmptyFactRecordRemoval(
            record_name~,
            table_name~,
            expected_count~,
            reason~,
          ),
        )
      @migration.MigrationDecisionRequirement::ScopedSequenceSeed(
        id~,
        data_context~,
        sequence_name~,
        host_record~,
        target_property~,
        scope_signature~,
        value_path~,
        mode~,
        reason~,
      ) =>
        decisions.push(
          @migration.MigrationDecision::ScopedSequenceSeed(
            id~,
            data_context~,
            sequence_name~,
            host_record~,
            target_property~,
            scope_signature~,
            value_path~,
            mode~,
            reason~,
          ),
        )
      @migration.MigrationDecisionRequirement::ScopedSequenceNoSeed(
        id~,
        data_context~,
        sequence_name~,
        host_record~,
        target_property~,
        scope_signature~,
        expected_host_count~,
        reason~,
      ) =>
        decisions.push(
          @migration.MigrationDecision::ScopedSequenceNoSeed(
            id~,
            data_context~,
            sequence_name~,
            host_record~,
            target_property~,
            scope_signature~,
            expected_host_count~,
            reason~,
          ),
        )
      @migration.MigrationDecisionRequirement::ConstraintRemoval(
        table_name~,
        physical_name~,
        constraint_kind~,
        previous_definition~,
        record_name~,
        constraint_name~,
        reason~,
      ) =>
        decisions.push(
          @migration.MigrationDecision::ConstraintRemoval(
            table_name~,
            physical_name~,
            constraint_kind~,
            previous_definition~,
            record_name~,
            constraint_name~,
            reason~,
          ),
        )
    }
  }
  decisions
}

///|
async fn sm_reset_driver_tables(driver : &@driver.DatabaseDriver) -> Unit {
  let cat = @migration.introspect_database_catalog(driver)
  let d = driver.dialect()
  match d {
    @driver.Dialect::Sqlite => {
      let _ = driver.execute("PRAGMA foreign_keys = OFF", [])
      for tbl in cat.table_names {
        let _ = driver.execute(
          "DROP TABLE IF EXISTS " + d.quote_identifier(tbl),
          [],
        )
      }
      let _ = driver.execute("PRAGMA foreign_keys = ON", [])
    }
    @driver.Dialect::Postgres => {
      let _ = driver.execute("DROP SCHEMA public CASCADE", [])
      let _ = driver.execute("CREATE SCHEMA public", [])
    }
  }
}

///|
fn build_sm_schema(
  prop_states : Array[(String, String?)],
  prop_initial : String,
  prop_transfers : Array[(String, String, String)],
  global_states : Array[(String, String?)],
  global_initial : String,
  global_transfers : Array[(String, String, String)],
  include_relation_sm~ : Bool = false,
  rel_states~ : Array[(String, String?)] = [],
  rel_initial~ : String = "waiting",
  rel_transfers~ : Array[(String, String, String)] = [],
) -> @core.Schema raise {
  let p_nodes = prop_states.map(fn(pair) {
    match pair.1 {
      Some(cb) => @core.StateNodeSpec::new(pair.0, compute_value_name=Some(cb))
      None => @core.StateNodeSpec::new(pair.0)
    }
  })
  let p_trs = prop_transfers.map(fn(t) {
    @core.StateTransferSpec::new(
      current=t.0,
      next=t.1,
      trigger_record="TicketSignal",
      trigger_mutation=@core.MutationEventKind::Create,
      trigger_match=Some(
        @core.BoolExp::atom("action", @core.MatchOp::Eq(Json::string(t.2))),
      ),
      target_id_path="record.ticket_id",
    )
  })
  let g_nodes = global_states.map(fn(pair) {
    match pair.1 {
      Some(cb) => @core.StateNodeSpec::new(pair.0, compute_value_name=Some(cb))
      None => @core.StateNodeSpec::new(pair.0)
    }
  })
  let g_trs = global_transfers.map(fn(t) {
    @core.StateTransferSpec::new(
      current=t.0,
      next=t.1,
      trigger_record="GlobalSignal",
      trigger_mutation=@core.MutationEventKind::Create,
      trigger_match=Some(
        @core.BoolExp::atom("action", @core.MatchOp::Eq(Json::string(t.2))),
      ),
      target_id_path="id",
    )
  })
  let ticket = @core.Entity::new("Ticket", properties=[
    @core.Property::string("title"),
    @core.Property::string(
      "status",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::StateMachine(
          @core.StateMachineSpec::new(
            states=p_nodes,
            transfers=p_trs,
            initial_state=prop_initial,
          ),
        ),
      ),
    ),
  ])
  let ticket_signal = @core.Entity::new("TicketSignal", properties=[
    @core.Property::string("ticket_id"),
    @core.Property::string("action"),
  ])
  let global_signal = @core.Entity::new("GlobalSignal", properties=[
    @core.Property::string("action"),
  ])
  let entities : Array[@core.Entity] = [ticket, ticket_signal, global_signal]
  let relations : Array[@core.Relation] = []
  if include_relation_sm {
    let reviewer = @core.Entity::new("Reviewer", properties=[
      @core.Property::string("name"),
    ])
    let rel_signal = @core.Entity::new("ReviewSignal", properties=[
      @core.Property::string("link_id"),
      @core.Property::string("action"),
    ])
    entities.push(reviewer)
    entities.push(rel_signal)
    let r_nodes = rel_states.map(fn(pair) {
      match pair.1 {
        Some(cb) =>
          @core.StateNodeSpec::new(pair.0, compute_value_name=Some(cb))
        None => @core.StateNodeSpec::new(pair.0)
      }
    })
    let r_trs = rel_transfers.map(fn(t) {
      @core.StateTransferSpec::new(
        current=t.0,
        next=t.1,
        trigger_record="ReviewSignal",
        trigger_mutation=@core.MutationEventKind::Create,
        trigger_match=Some(
          @core.BoolExp::atom("action", @core.MatchOp::Eq(Json::string(t.2))),
        ),
        target_id_path="record.link_id",
      )
    })
    relations.push(
      @core.Relation::new(
        name=Some("TicketReview"),
        source="Ticket",
        source_property="reviewers",
        target="Reviewer",
        target_property="tickets",
        cardinality=@core.Cardinality::ManyToMany,
        properties=[
          @core.Property::string(
            "stage",
            nullable=true,
            computation=Some(
              @core.ComputationSpec::StateMachine(
                @core.StateMachineSpec::new(
                  states=r_nodes,
                  transfers=r_trs,
                  initial_state=rel_initial,
                ),
              ),
            ),
          ),
        ],
      ),
    )
  }
  let wf_dict = @core.RealDictionary::new(
    "workflowPhase",
    @core.ScalarType::String,
    computation=Some(
      @core.ComputationSpec::StateMachine(
        @core.StateMachineSpec::new(
          states=g_nodes,
          transfers=g_trs,
          initial_state=global_initial,
        ),
      ),
    ),
  )
  @core.Schema::new(entities~, relations~, dictionaries=[wf_dict])
}

///|
async fn read_sm_persisted_state(
  controller : @runtime.Controller,
  handle_id : String,
  host_id : String?,
) -> String? {
  let key = @migration.sm_migration_state_key(handle_id, host_id)
  match controller.get_global_value(key) {
    Some(@driver.SqlValue::Text(s)) => Some(s)
    _ => None
  }
}

///|
async fn write_corrupt_sm_persisted_state(
  driver : &@driver.DatabaseDriver,
  handle_id : String,
  host_id : String?,
  corrupt_state : String,
) -> Unit {
  let key = @migration.sm_migration_state_key(handle_id, host_id)
  let d = driver.dialect()
  let sql = "INSERT INTO " +
    d.quote_identifier(@storage.real_dictionary_table_name) +
    " (" +
    d.quote_identifier("key") +
    ", " +
    d.quote_identifier("value_type") +
    ", " +
    d.quote_identifier("value_text") +
    ") VALUES (" +
    d.placeholder(1) +
    ", " +
    d.placeholder(2) +
    ", " +
    d.placeholder(3) +
    ") ON CONFLICT (" +
    d.quote_identifier("key") +
    ") DO UPDATE SET " +
    d.quote_identifier("value_type") +
    " = EXCLUDED." +
    d.quote_identifier("value_type") +
    ", " +
    d.quote_identifier("value_text") +
    " = EXCLUDED." +
    d.quote_identifier("value_text")
  let _ = driver.execute(sql, [
    @driver.SqlValue::Text(key),
    @driver.SqlValue::Text("text"),
    @driver.SqlValue::Text(corrupt_state),
  ])
}

///|
async fn run_c2_e3_suite(driver : &@driver.DatabaseDriver) -> Unit {
  let engine = @migration.MigrationEngine::new()
  let clock = @runtime.ManualClock::new(initial_ms=1700000000000L)

  // =========================================================================
  // 1. Non-initial rename (`approved -> accepted`) on Property + Global + Relation
  //    with Changed + EventRebuildHandler reading hctx.persisted_state, plus
  //    post-migration transition verification against a clean fresh-install twin.
  // =========================================================================
  sm_reset_driver_tables(driver)
  let s1 = build_sm_schema(
    [("pending", None), ("approved", None), ("archived", None)],
    "pending",
    [("pending", "approved", "approve"), ("approved", "archived", "archive")],
    [("pending", None), ("approved", None), ("archived", None)],
    "pending",
    [("pending", "approved", "advance"), ("approved", "archived", "retreat")],
    include_relation_sm=true,
    rel_states=[("waiting", None), ("in_review", None), ("done", None)],
    rel_initial="waiting",
    rel_transfers=[
      ("waiting", "in_review", "start"),
      ("in_review", "done", "finish"),
    ],
  )
  let c1 = @runtime.Controller::new(s1, driver, clock~)
  @computations.register_builtin_computations_on_controller(c1)
  let _ = engine.setup(c1, options=@migration.SetupMigrationOptions::install())

  let t_pending = c1.create_fact(
    "Ticket",
    Map([("title", @driver.SqlValue::Text("stays-pending"))]),
  )
  let t_approved = c1.create_fact(
    "Ticket",
    Map([("title", @driver.SqlValue::Text("was-approved"))]),
  )
  let t_pending_id = t_pending.id().unwrap_or("")
  let t_approved_id = t_approved.id().unwrap_or("")
  let rev1 = c1.create_fact(
    "Reviewer",
    Map([("name", @driver.SqlValue::Text("Bob"))]),
  )
  let rev1_id = rev1.id().unwrap_or("")
  let link1 = c1.create_relation("TicketReview", t_approved_id, rev1_id)
  let link1_id = link1.id().unwrap_or("")

  // Advance t_approved -> approved, global -> approved, link1 -> in_review
  let _ = c1.create_fact(
    "TicketSignal",
    Map([
      ("ticket_id", @driver.SqlValue::Text(t_approved_id)),
      ("action", @driver.SqlValue::Text("approve")),
    ]),
  )
  let _ = c1.create_fact(
    "GlobalSignal",
    Map([("action", @driver.SqlValue::Text("advance"))]),
  )
  let _ = c1.create_fact(
    "ReviewSignal",
    Map([
      ("link_id", @driver.SqlValue::Text(link1_id)),
      ("action", @driver.SqlValue::Text("start")),
    ]),
  )
  assert_eq(
    read_sm_persisted_state(c1, "Ticket.status", Some(t_pending_id)),
    Some("pending"),
  )
  assert_eq(
    read_sm_persisted_state(c1, "Ticket.status", Some(t_approved_id)),
    Some("approved"),
  )
  assert_eq(
    read_sm_persisted_state(c1, "global:workflowPhase", None),
    Some("approved"),
  )
  assert_eq(
    read_sm_persisted_state(c1, "TicketReview.stage", Some(link1_id)),
    Some("in_review"),
  )

  // v2: approved -> accepted (Property + Global), in_review -> active (Relation)
  let s2 = build_sm_schema(
    [("pending", None), ("accepted", None), ("archived", None)],
    "pending",
    [("pending", "accepted", "approve"), ("accepted", "archived", "archive")],
    [("pending", None), ("accepted", None), ("archived", None)],
    "pending",
    [("pending", "accepted", "advance"), ("accepted", "archived", "retreat")],
    include_relation_sm=true,
    rel_states=[("waiting", None), ("active", None), ("done", None)],
    rel_initial="waiting",
    rel_transfers=[
      ("waiting", "active", "start"),
      ("active", "done", "finish"),
    ],
  )
  let c2 = @runtime.Controller::new(s2, driver, clock~)
  @computations.register_builtin_computations_on_controller(c2)
  let diff12 = engine.generate_migration_diff(c2)
  let seen_handler_states : Array[String] = []
  let er_map : Map[String, @migration.EventRebuildHandlerFn] = Map([
    (
      "sm_from_persisted",
      fn(hctx) {
        let _ = hctx.controller.now_ms()
        let st = hctx.persisted_state.unwrap_or("missing")
        seen_handler_states.push(hctx.data_context + "=" + st)
        Some(@driver.SqlValue::Text(st))
      },
    ),
  ])
  let appr12 = @migration.approve_migration_diff(
    diff12,
    sm_test_build_decisions(
      diff12,
      event_handler_ref="sm_from_persisted",
      state_mappings=Map([
        ("Ticket.status", Map([("approved", Some("accepted"))])),
        ("global:workflowPhase", Map([("approved", Some("accepted"))])),
        ("TicketReview.stage", Map([("in_review", Some("active"))])),
      ]),
    ),
  )
  let _ = engine.migrate(
    c2,
    options=@migration.MigrationOptions::new(
      approved_diff=Some(appr12),
      handlers=@migration.MigrationHandlers::new(event_rebuild=er_map),
    ),
  )

  // Verify EventRebuildHandler observed ALREADY-REMAPPED persisted states inside tx!
  assert_true(seen_handler_states.contains("Ticket.status=accepted"))
  assert_true(seen_handler_states.contains("Ticket.status=pending"))
  assert_true(seen_handler_states.contains("global:workflowPhase=accepted"))
  assert_true(seen_handler_states.contains("TicketReview.stage=active"))

  // Verify persisted __axiom_sm__ keys AND output columns/dict
  assert_eq(
    read_sm_persisted_state(c2, "Ticket.status", Some(t_approved_id)),
    Some("accepted"),
  )
  assert_eq(
    read_sm_persisted_state(c2, "Ticket.status", Some(t_pending_id)),
    Some("pending"),
  )
  assert_eq(
    read_sm_persisted_state(c2, "global:workflowPhase", None),
    Some("accepted"),
  )
  assert_eq(
    read_sm_persisted_state(c2, "TicketReview.stage", Some(link1_id)),
    Some("active"),
  )
  let m_approved = c2
    .find_one(
      "Ticket",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t_approved_id)),
    )
    .unwrap()
  assert_eq(m_approved.get("status"), Some(@driver.SqlValue::Text("accepted")))
  let m_pending = c2
    .find_one(
      "Ticket",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t_pending_id)),
    )
    .unwrap()
  assert_eq(m_pending.get("status"), Some(@driver.SqlValue::Text("pending")))
  assert_eq(
    c2.get_global_value("workflowPhase"),
    Some(@driver.SqlValue::Text("accepted")),
  )

  // Post-migration transitions must work from remapped states!
  let _ = c2.create_fact(
    "TicketSignal",
    Map([
      ("ticket_id", @driver.SqlValue::Text(t_approved_id)),
      ("action", @driver.SqlValue::Text("archive")),
    ]),
  )
  let _ = c2.create_fact(
    "TicketSignal",
    Map([
      ("ticket_id", @driver.SqlValue::Text(t_pending_id)),
      ("action", @driver.SqlValue::Text("approve")),
    ]),
  )
  let _ = c2.create_fact(
    "GlobalSignal",
    Map([("action", @driver.SqlValue::Text("retreat"))]),
  )
  let _ = c2.create_fact(
    "ReviewSignal",
    Map([
      ("link_id", @driver.SqlValue::Text(link1_id)),
      ("action", @driver.SqlValue::Text("finish")),
    ]),
  )
  assert_eq(
    read_sm_persisted_state(c2, "Ticket.status", Some(t_approved_id)),
    Some("archived"),
  )
  assert_eq(
    c2
    .find_one(
      "Ticket",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t_approved_id)),
    )
    .unwrap()
    .get("status"),
    Some(@driver.SqlValue::Text("archived")),
  )
  assert_eq(
    read_sm_persisted_state(c2, "Ticket.status", Some(t_pending_id)),
    Some("accepted"),
  )
  assert_eq(
    read_sm_persisted_state(c2, "global:workflowPhase", None),
    Some("archived"),
  )
  assert_eq(
    c2.get_global_value("workflowPhase"),
    Some(@driver.SqlValue::Text("archived")),
  )
  assert_eq(
    read_sm_persisted_state(c2, "TicketReview.stage", Some(link1_id)),
    Some("done"),
  )

  // =========================================================================
  // 2. Initial state rename (`pending -> queued`) + removed state fallback
  //    (`archived -> None` => resets to new `initial_state = "queued"`)
  //    while keeping untouched legal state (`accepted`) intact!
  //    Also verify StateOnly + mapping (NO EventRebuildHandler required!).
  // =========================================================================
  let t_fresh_pending = c2.create_fact(
    "Ticket",
    Map([("title", @driver.SqlValue::Text("fresh-pending"))]),
  )
  let t_fresh_pending_id = t_fresh_pending.id().unwrap_or("")
  // Now: t_fresh_pending = "pending", t_pending = "accepted", t_approved = "archived", global = "archived"
  let s3 = build_sm_schema(
    [("queued", None), ("accepted", None)],
    "queued",
    [("queued", "accepted", "approve")],
    [("queued", None), ("accepted", None)],
    "queued",
    [("queued", "accepted", "advance")],
    include_relation_sm=true,
    rel_states=[("waiting", None), ("active", None), ("done", None)],
    rel_initial="waiting",
    rel_transfers=[
      ("waiting", "active", "start"),
      ("active", "done", "finish"),
    ],
  )
  let c3 = @runtime.Controller::new(s3, driver, clock~)
  @computations.register_builtin_computations_on_controller(c3)
  let diff23 = engine.generate_migration_diff(c3)
  let appr23 = @migration.approve_migration_diff(
    diff23,
    sm_test_build_decisions(
      diff23,
      comp_overrides=Map([
        ("Ticket.status", @migration.ComputationDecisionKind::StateOnly),
        ("global:workflowPhase", @migration.ComputationDecisionKind::StateOnly),
      ]),
      state_mappings=Map([
        (
          "Ticket.status",
          Map([("pending", Some("queued")), ("archived", None)]),
        ),
        (
          "global:workflowPhase",
          Map([("pending", Some("queued")), ("archived", None)]),
        ),
      ]),
    ),
  )
  // StateOnly requires ZERO EventRebuildHandler!
  let _ = engine.migrate(
    c3,
    options=@migration.MigrationOptions::new(approved_diff=Some(appr23)),
  )
  // t_fresh_pending: pending -> queued
  assert_eq(
    read_sm_persisted_state(c3, "Ticket.status", Some(t_fresh_pending_id)),
    Some("queued"),
  )
  assert_eq(
    c3
    .find_one(
      "Ticket",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t_fresh_pending_id)),
    )
    .unwrap()
    .get("status"),
    Some(@driver.SqlValue::Text("queued")),
  )
  // t_approved: archived -> None => new initial_state ("queued")!
  assert_eq(
    read_sm_persisted_state(c3, "Ticket.status", Some(t_approved_id)),
    Some("queued"),
  )
  assert_eq(
    c3
    .find_one(
      "Ticket",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t_approved_id)),
    )
    .unwrap()
    .get("status"),
    Some(@driver.SqlValue::Text("queued")),
  )
  // t_pending: already legal ("accepted") -> NOT reset!
  assert_eq(
    read_sm_persisted_state(c3, "Ticket.status", Some(t_pending_id)),
    Some("accepted"),
  )
  // global: archived -> None => new initial_state ("queued")!
  assert_eq(
    read_sm_persisted_state(c3, "global:workflowPhase", None),
    Some("queued"),
  )
  assert_eq(
    c3.get_global_value("workflowPhase"),
    Some(@driver.SqlValue::Text("queued")),
  )
  // Post-migration dispatch from None-fallback state ("queued" -> "accepted") works!
  let _ = c3.create_fact(
    "TicketSignal",
    Map([
      ("ticket_id", @driver.SqlValue::Text(t_approved_id)),
      ("action", @driver.SqlValue::Text("approve")),
    ]),
  )
  let _ = c3.create_fact(
    "GlobalSignal",
    Map([("action", @driver.SqlValue::Text("advance"))]),
  )
  assert_eq(
    read_sm_persisted_state(c3, "Ticket.status", Some(t_approved_id)),
    Some("accepted"),
  )
  assert_eq(
    read_sm_persisted_state(c3, "global:workflowPhase", None),
    Some("accepted"),
  )

  // =========================================================================
  // 3. StateMachine WITH `compute_value` (Property + Global) under StateOnly
  //    + `handlers.state_values`: remaps __axiom_sm__ AND computes & writes
  //    aligned compute_value output!
  // =========================================================================
  sm_reset_driver_tables(driver)
  let cbs_cv1 = @computations.ComputationCallbacks::new()
  cbs_cv1.register_state_value("val_draft", fn(_prev, _ev) {
    @driver.SqlValue::Text("CODE:draft")
  })
  cbs_cv1.register_state_value("val_review", fn(_prev, _ev) {
    @driver.SqlValue::Text("CODE:review")
  })
  cbs_cv1.register_state_value("val_done", fn(_prev, _ev) {
    @driver.SqlValue::Text("CODE:done")
  })
  let scv1 = build_sm_schema(
    [
      ("draft", Some("val_draft")),
      ("review", Some("val_review")),
      ("done", Some("val_done")),
    ],
    "draft",
    [("draft", "review", "submit"), ("review", "done", "complete")],
    [
      ("draft", Some("val_draft")),
      ("review", Some("val_review")),
      ("done", Some("val_done")),
    ],
    "draft",
    [("draft", "review", "submit"), ("review", "done", "complete")],
  )
  let c_cv1 = @runtime.Controller::new(scv1, driver, clock~)
  @computations.register_builtin_computations_on_controller(
    c_cv1,
    callbacks=Some(cbs_cv1),
  )
  let _ = engine.setup(
    c_cv1,
    options=@migration.SetupMigrationOptions::install(),
  )
  let cv_t = c_cv1.create_fact(
    "Ticket",
    Map([("title", @driver.SqlValue::Text("cv-ticket"))]),
  )
  let cv_t_id = cv_t.id().unwrap_or("")
  let _ = c_cv1.create_fact(
    "TicketSignal",
    Map([
      ("ticket_id", @driver.SqlValue::Text(cv_t_id)),
      ("action", @driver.SqlValue::Text("submit")),
    ]),
  )
  let _ = c_cv1.create_fact(
    "GlobalSignal",
    Map([("action", @driver.SqlValue::Text("submit"))]),
  )
  assert_eq(
    c_cv1
    .find_one(
      "Ticket",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(cv_t_id)),
    )
    .unwrap()
    .get("status"),
    Some(@driver.SqlValue::Text("CODE:review")),
  )
  assert_eq(
    c_cv1.get_global_value("workflowPhase"),
    Some(@driver.SqlValue::Text("CODE:review")),
  )

  // v2: review -> vetting with compute_value "val_vetting" -> "CODE:vetting"
  let cbs_cv2 = @computations.ComputationCallbacks::new()
  cbs_cv2.register_state_value("val_draft", fn(_prev, _ev) {
    @driver.SqlValue::Text("CODE:draft")
  })
  cbs_cv2.register_state_value("val_vetting", fn(_prev, _ev) {
    @driver.SqlValue::Text("CODE:vetting")
  })
  cbs_cv2.register_state_value("val_done", fn(_prev, _ev) {
    @driver.SqlValue::Text("CODE:done")
  })
  let scv2 = build_sm_schema(
    [
      ("draft", Some("val_draft")),
      ("vetting", Some("val_vetting")),
      ("done", Some("val_done")),
    ],
    "draft",
    [("draft", "vetting", "submit"), ("vetting", "done", "complete")],
    [
      ("draft", Some("val_draft")),
      ("vetting", Some("val_vetting")),
      ("done", Some("val_done")),
    ],
    "draft",
    [("draft", "vetting", "submit"), ("vetting", "done", "complete")],
  )
  let c_cv2 = @runtime.Controller::new(scv2, driver, clock~)
  @computations.register_builtin_computations_on_controller(
    c_cv2,
    callbacks=Some(cbs_cv2),
  )
  let diff_cv = engine.generate_migration_diff(c_cv2)
  let appr_cv = @migration.approve_migration_diff(
    diff_cv,
    sm_test_build_decisions(
      diff_cv,
      comp_overrides=Map([
        ("Ticket.status", @migration.ComputationDecisionKind::StateOnly),
        ("global:workflowPhase", @migration.ComputationDecisionKind::StateOnly),
      ]),
      state_mappings=Map([
        ("Ticket.status", Map([("review", Some("vetting"))])),
        ("global:workflowPhase", Map([("review", Some("vetting"))])),
      ]),
    ),
  )
  let sv_map : Map[String, @migration.StateValueMigrationFn] = Map([
    (
      "val_vetting",
      fn(_prev, _ev) { @driver.SqlValue::Text("CODE:vetting") },
    ),
  ])
  let _ = engine.migrate(
    c_cv2,
    options=@migration.MigrationOptions::new(
      approved_diff=Some(appr_cv),
      handlers=@migration.MigrationHandlers::new(state_values=sv_map),
    ),
  )
  assert_eq(
    read_sm_persisted_state(c_cv2, "Ticket.status", Some(cv_t_id)),
    Some("vetting"),
  )
  assert_eq(
    c_cv2
    .find_one(
      "Ticket",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(cv_t_id)),
    )
    .unwrap()
    .get("status"),
    Some(@driver.SqlValue::Text("CODE:vetting")),
  )
  assert_eq(
    read_sm_persisted_state(c_cv2, "global:workflowPhase", None),
    Some("vetting"),
  )
  assert_eq(
    c_cv2.get_global_value("workflowPhase"),
    Some(@driver.SqlValue::Text("CODE:vetting")),
  )
  // Post-migration transition vetting -> done computes "CODE:done"!
  let _ = c_cv2.create_fact(
    "TicketSignal",
    Map([
      ("ticket_id", @driver.SqlValue::Text(cv_t_id)),
      ("action", @driver.SqlValue::Text("complete")),
    ]),
  )
  assert_eq(
    c_cv2
    .find_one(
      "Ticket",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(cv_t_id)),
    )
    .unwrap()
    .get("status"),
    Some(@driver.SqlValue::Text("CODE:done")),
  )

  // =========================================================================
  // 4. Persisted-state legality guard (`InvalidPersistedState`):
  //    (a) state-only on Property with corrupted state -> fail-fast + rollback
  //    (b) Changed (rebuild_output=true) on Property with corrupted state -> fail-fast + rollback
  //    (c) state-only on Global with corrupted state -> fail-fast + rollback
  //    (d) after repairing corrupted state -> migration succeeds!
  // =========================================================================
  let valid_t = c_cv2.create_fact(
    "Ticket",
    Map([("title", @driver.SqlValue::Text("valid-ticket"))]),
  )
  let valid_t_id = valid_t.id().unwrap_or("")
  let _ = c_cv2.create_fact(
    "TicketSignal",
    Map([
      ("ticket_id", @driver.SqlValue::Text(valid_t_id)),
      ("action", @driver.SqlValue::Text("submit")),
    ]),
  )
  // Corrupt `cv_t`'s persisted state to an out-of-graph state `"corrupt_ghost"`
  write_corrupt_sm_persisted_state(
    driver,
    "Ticket.status",
    Some(cv_t_id),
    "corrupt_ghost",
  )
  let hash_before_corrupt = @migration.load_migration_manifest(driver)
    .unwrap()
    .model_hash

  // v3: vetting -> verified (triggers StateGraphMapping for vetting, while cv_t has "corrupt_ghost")
  let scv3 = build_sm_schema(
    [
      ("draft", Some("val_draft")),
      ("verified", Some("val_vetting")),
      ("done", Some("val_done")),
    ],
    "draft",
    [("draft", "verified", "submit"), ("verified", "done", "complete")],
    [
      ("draft", Some("val_draft")),
      ("verified", Some("val_vetting")),
      ("done", Some("val_done")),
    ],
    "draft",
    [("draft", "verified", "submit"), ("verified", "done", "complete")],
  )
  let c_cv3 = @runtime.Controller::new(scv3, driver, clock~)
  @computations.register_builtin_computations_on_controller(
    c_cv3,
    callbacks=Some(cbs_cv2),
  )
  let diff_cv3 = engine.generate_migration_diff(c_cv3)

  // (4a) state-only MUST NOT skip persisted-state legality guard!
  let appr_cv3_so = @migration.approve_migration_diff(
    diff_cv3,
    sm_test_build_decisions(
      diff_cv3,
      comp_overrides=Map([
        ("Ticket.status", @migration.ComputationDecisionKind::StateOnly),
        ("global:workflowPhase", @migration.ComputationDecisionKind::StateOnly),
      ]),
      state_mappings=Map([
        ("Ticket.status", Map([("vetting", Some("verified"))])),
        ("global:workflowPhase", Map([("vetting", Some("verified"))])),
      ]),
    ),
  )
  let mut caught_so_invalid = false
  try {
    let _ = engine.migrate(
      c_cv3,
      options=@migration.MigrationOptions::new(
        approved_diff=Some(appr_cv3_so),
        handlers=@migration.MigrationHandlers::new(state_values=sv_map),
      ),
    )
  } catch {
    @migration.MigrationError::InvalidPersistedState(
      data_context~,
      host_id~,
      persisted_state~,
      allowed_states~,
      ..
    ) => {
      assert_eq(data_context, "Ticket.status")
      assert_eq(host_id, cv_t_id)
      assert_eq(persisted_state, "corrupt_ghost")
      assert_eq(allowed_states, ["done", "draft", "verified"])
      caught_so_invalid = true
    }
    err =>
      fail("expected InvalidPersistedState under state-only, got: " + err.message())
  }
  assert_true(caught_so_invalid)
  // Verify atomic rollback: valid_t was NOT remapped and manifest hash is still v2!
  assert_eq(
    read_sm_persisted_state(c_cv2, "Ticket.status", Some(valid_t_id)),
    Some("vetting"),
  )
  assert_eq(
    @migration.load_migration_manifest(driver).unwrap().model_hash,
    hash_before_corrupt,
  )

  // (4b) Changed (rebuild_output=true) MUST ALSO fail fast BEFORE EventRebuildHandler runs!
  let mut handler_ran_on_corrupt = false
  let er_corrupt : Map[String, @migration.EventRebuildHandlerFn] = Map([
    (
      "fail_if_called",
      fn(_hctx) {
        handler_ran_on_corrupt = true
        Some(@driver.SqlValue::Text("CODE:draft"))
      },
    ),
  ])
  let appr_cv3_ch = @migration.approve_migration_diff(
    diff_cv3,
    sm_test_build_decisions(
      diff_cv3,
      event_handler_ref="fail_if_called",
      state_mappings=Map([
        ("Ticket.status", Map([("vetting", Some("verified"))])),
        ("global:workflowPhase", Map([("vetting", Some("verified"))])),
      ]),
    ),
  )
  let mut caught_ch_invalid = false
  try {
    let _ = engine.migrate(
      c_cv3,
      options=@migration.MigrationOptions::new(
        approved_diff=Some(appr_cv3_ch),
        handlers=@migration.MigrationHandlers::new(
          event_rebuild=er_corrupt,
          state_values=sv_map,
        ),
      ),
    )
  } catch {
    @migration.MigrationError::InvalidPersistedState(
      data_context~,
      host_id~,
      persisted_state~,
      ..
    ) => {
      assert_eq(data_context, "Ticket.status")
      assert_eq(host_id, cv_t_id)
      assert_eq(persisted_state, "corrupt_ghost")
      caught_ch_invalid = true
    }
    err =>
      fail("expected InvalidPersistedState under Changed, got: " + err.message())
  }
  assert_true(caught_ch_invalid)
  assert_false(handler_ran_on_corrupt)

  // (4c) Repair Property state, corrupt Global state -> fail-fast on Global under state-only!
  write_corrupt_sm_persisted_state(driver, "Ticket.status", Some(cv_t_id), "done")
  write_corrupt_sm_persisted_state(
    driver,
    "global:workflowPhase",
    None,
    "corrupt_global",
  )
  let mut caught_global_invalid = false
  try {
    let _ = engine.migrate(
      c_cv3,
      options=@migration.MigrationOptions::new(
        approved_diff=Some(appr_cv3_so),
        handlers=@migration.MigrationHandlers::new(state_values=sv_map),
      ),
    )
  } catch {
    @migration.MigrationError::InvalidPersistedState(
      data_context~,
      host_id~,
      persisted_state~,
      allowed_states~,
      ..
    ) => {
      assert_eq(data_context, "global:workflowPhase")
      assert_eq(host_id, "__global__")
      assert_eq(persisted_state, "corrupt_global")
      assert_eq(allowed_states, ["done", "draft", "verified"])
      caught_global_invalid = true
    }
    err =>
      fail(
        "expected InvalidPersistedState on global state-only, got: " +
        err.message(),
      )
  }
  assert_true(caught_global_invalid)
  assert_eq(
    @migration.load_migration_manifest(driver).unwrap().model_hash,
    hash_before_corrupt,
  )

  // (4d) Repair Global state -> retry succeeds cleanly!
  write_corrupt_sm_persisted_state(driver, "global:workflowPhase", None, "vetting")
  let _ = engine.migrate(
    c_cv3,
    options=@migration.MigrationOptions::new(
      approved_diff=Some(appr_cv3_so),
      handlers=@migration.MigrationHandlers::new(state_values=sv_map),
    ),
  )
  assert_eq(
    read_sm_persisted_state(c_cv3, "Ticket.status", Some(valid_t_id)),
    Some("verified"),
  )
  assert_eq(
    read_sm_persisted_state(c_cv3, "global:workflowPhase", None),
    Some("verified"),
  )

  // (4e) No state-graph change (transfer action changed only, so NO StateGraphMapping decision):
  //      corrupted persisted state MUST STILL fail fast with InvalidPersistedState under StateOnly!
  write_corrupt_sm_persisted_state(
    driver,
    "Ticket.status",
    Some(valid_t_id),
    "corrupt_no_mapping",
  )
  let scv4 = build_sm_schema(
    [
      ("draft", Some("val_draft")),
      ("verified", Some("val_vetting")),
      ("done", Some("val_done")),
    ],
    "draft",
    [("draft", "verified", "submit_v4"), ("verified", "done", "complete")],
    [
      ("draft", Some("val_draft")),
      ("verified", Some("val_vetting")),
      ("done", Some("val_done")),
    ],
    "draft",
    [("draft", "verified", "submit"), ("verified", "done", "complete")],
  )
  let c_cv4 = @runtime.Controller::new(scv4, driver, clock~)
  @computations.register_builtin_computations_on_controller(
    c_cv4,
    callbacks=Some(cbs_cv2),
  )
  let diff_cv4 = engine.generate_migration_diff(c_cv4)
  // Confirm zero StateGraphMapping requirements in diff_cv4
  for req in diff_cv4.required_decisions {
    match req {
      @migration.MigrationDecisionRequirement::StateGraphMapping(..) =>
        fail("transfer-only change must not require StateGraphMapping")
      _ => ()
    }
  }
  let appr_cv4_so = @migration.approve_migration_diff(
    diff_cv4,
    sm_test_build_decisions(
      diff_cv4,
      comp_overrides=Map([
        ("Ticket.status", @migration.ComputationDecisionKind::StateOnly),
      ]),
    ),
  )
  let mut caught_no_map_corrupt = false
  try {
    let _ = engine.migrate(
      c_cv4,
      options=@migration.MigrationOptions::new(approved_diff=Some(appr_cv4_so)),
    )
  } catch {
    @migration.MigrationError::InvalidPersistedState(
      data_context="Ticket.status",
      host_id~,
      persisted_state="corrupt_no_mapping",
      ..
    ) => {
      assert_eq(host_id, valid_t_id)
      caught_no_map_corrupt = true
    }
    err =>
      fail(
        "expected InvalidPersistedState on transfer-only state-only migration, got: " +
        err.message(),
      )
  }
  assert_true(caught_no_map_corrupt)

  // (5) Fresh-install twin equivalence check: fresh v2 DB produces identical post-transition states
  let twin_drv = @driver.SqliteDriver::open_memory()
  let twin_ctrl = @runtime.Controller::new(s2, twin_drv, clock~)
  @computations.register_builtin_computations_on_controller(twin_ctrl)
  let _ = engine.setup(
    twin_ctrl,
    options=@migration.SetupMigrationOptions::install(),
  )
  let twin_t1 = twin_ctrl.create_fact(
    "Ticket",
    Map([("title", @driver.SqlValue::Text("twin-1"))]),
  )
  let twin_t1_id = twin_t1.id().unwrap_or("")
  let _ = twin_ctrl.create_fact(
    "TicketSignal",
    Map([
      ("ticket_id", @driver.SqlValue::Text(twin_t1_id)),
      ("action", @driver.SqlValue::Text("approve")),
    ]),
  )
  let _ = twin_ctrl.create_fact(
    "TicketSignal",
    Map([
      ("ticket_id", @driver.SqlValue::Text(twin_t1_id)),
      ("action", @driver.SqlValue::Text("archive")),
    ]),
  )
  assert_eq(
    read_sm_persisted_state(twin_ctrl, "Ticket.status", Some(twin_t1_id)),
    Some("archived"),
  )
  assert_eq(
    twin_ctrl
    .find_one(
      "Ticket",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(twin_t1_id)),
    )
    .unwrap()
    .get("status"),
    Some(@driver.SqlValue::Text("archived")),
  )
  @driver.DatabaseDriver::close(twin_drv)
}

///|
priv struct SimSpyHook {
  mut before_commit_calls : Int32
  mut after_commit_calls : Int32
}

///|
impl @runtime.RuntimeHook for SimSpyHook with on_setup(
  _self,
  _storage,
  _driver,
) {
  ()
}

///|
impl @runtime.RuntimeHook for SimSpyHook with before_commit(
  self,
  _tx,
  _events,
) {
  self.before_commit_calls = self.before_commit_calls + 1
}

///|
impl @runtime.RuntimeHook for SimSpyHook with after_commit(
  self,
  _interaction,
  _events,
) {
  self.after_commit_calls = self.after_commit_calls + 1
}

///|
impl @runtime.RuntimeHook for SimSpyHook with on_async_scheduled(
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
async fn run_c2_e4_suite(driver : &@driver.DatabaseDriver) -> Unit {
  let clock = @runtime.ManualClock::new(initial_ms=1700000100000L)

  // =========================================================================
  // 1. Chained Transform shrink + Transform value-change -> FilteredEntity exit
  //    -> downstream Transform cascade deletion + downstream Count,
  //    plus simulation rollback zero-residue / zero-hook verification & twin equivalence!
  // =========================================================================
  sm_reset_driver_tables(driver)
  let build_chain_schema = fn(
    add_extra_table : Bool,
  ) -> @core.Schema raise {
    let order = @core.Entity::new("Order", properties=[
      @core.Property::string("code"),
      @core.Property::int("amount"),
    ])
    let bonus = @core.Entity::new(
      "Bonus",
      properties=[
        @core.Property::string("tag"),
        @core.Property::int("pts"),
      ],
      computation=Some(
        @core.ComputationSpec::Transform({
          track: @core.TransformTrack::DataTrack(
            record_name="Order",
            attribute_query=["code", "amount"],
          ),
          callback_name: "order_to_bonus",
          async_config: None,
        }),
      ),
    )
    let high_bonus = @core.Entity::filtered(
      "HighBonus",
      base_entity="Bonus",
      match_exp=@core.BoolExp::atom("pts", @core.MatchOp::Gte(Json::number(50.0))),
    )
    let vip_reward = @core.Entity::new(
      "VipReward",
      properties=[@core.Property::string("label")],
      computation=Some(
        @core.ComputationSpec::Transform({
          track: @core.TransformTrack::DataTrack(
            record_name="HighBonus",
            attribute_query=["tag", "pts"],
          ),
          callback_name: "high_bonus_to_vip",
          async_config: None,
        }),
      ),
    )
    let entities : Array[@core.Entity] = [order, bonus, high_bonus, vip_reward]
    if add_extra_table {
      entities.push(
        @core.Entity::new("SimAuditCheck", properties=[
          @core.Property::string("note"),
        ]),
      )
    }
    let vip_count = @core.RealDictionary::new(
      "vipRewardCount",
      @core.ScalarType::Int,
      computation=Some(
        @core.ComputationSpec::Count(
          @core.CountSpec::new(record_name="VipReward"),
        ),
      ),
    )
    @core.Schema::new(entities~, dictionaries=[vip_count])
  }

  let cbs_ch_v1 = @computations.ComputationCallbacks::new()
  cbs_ch_v1.register_transform_data("order_to_bonus", fn(_ctx, rec) {
    let code = rec.get("code").bind(@driver.SqlValue::as_text).unwrap_or("")
    let amt = rec.get("amount").bind(@driver.SqlValue::as_int).unwrap_or(0L)
    [
      @computations.TransformRowOutput::entity(
        Map([
          ("tag", @driver.SqlValue::Text("b_" + code)),
          ("pts", @driver.SqlValue::Int(amt)),
        ]),
      ),
    ]
  })
  cbs_ch_v1.register_transform_data("high_bonus_to_vip", fn(_ctx, rec) {
    let tag = rec.get("tag").bind(@driver.SqlValue::as_text).unwrap_or("")
    [
      @computations.TransformRowOutput::entity(
        Map([("label", @driver.SqlValue::Text("vip_" + tag))]),
      ),
    ]
  })

  let engine_ch_v1 = @migration.MigrationEngine::new(
    function_versions=Map([
      ("entity:Bonus", "v1"),
      ("entity:VipReward", "v1"),
    ]),
  )
  let c_ch1 = @runtime.Controller::new(build_chain_schema(false), driver, clock~)
  @computations.register_builtin_computations_on_controller(
    c_ch1,
    callbacks=Some(cbs_ch_v1),
  )
  let _ = engine_ch_v1.setup(
    c_ch1,
    options=@migration.SetupMigrationOptions::install(),
  )
  let _ = c_ch1.create_fact(
    "Order",
    Map([
      ("code", @driver.SqlValue::Text("O1")),
      ("amount", @driver.SqlValue::Int(100L)),
    ]),
  )
  let _ = c_ch1.create_fact(
    "Order",
    Map([
      ("code", @driver.SqlValue::Text("O2")),
      ("amount", @driver.SqlValue::Int(60L)),
    ]),
  )
  let _ = c_ch1.create_fact(
    "Order",
    Map([
      ("code", @driver.SqlValue::Text("O3")),
      ("amount", @driver.SqlValue::Int(20L)),
    ]),
  )
  assert_eq(c_ch1.find_records("Bonus").length(), 3)
  assert_eq(c_ch1.find_records("VipReward").length(), 2)
  assert_eq(
    c_ch1.get_global_value("vipRewardCount"),
    Some(@driver.SqlValue::Int(2L)),
  )
  let mut b3_id = ""
  for r in c_ch1.find_records("Bonus") {
    if r.get("tag") == Some(@driver.SqlValue::Text("b_O3")) {
      b3_id = r.id().unwrap_or("")
    }
  }
  let mut vr2_id = ""
  for r in c_ch1.find_records("VipReward") {
    if r.get("label") == Some(@driver.SqlValue::Text("vip_b_O2")) {
      vr2_id = r.id().unwrap_or("")
    }
  }
  assert_true(b3_id.length() > 0 && vr2_id.length() > 0)

  // v2: O3 shrinks out (deletes b3), O2 drops pts 60->10 (exits HighBonus -> cascade deletes vr2!),
  //     and adds a new table SimAuditCheck to verify simulation ROLLBACK leaves ZERO DDL residue!
  let cbs_ch_v2 = @computations.ComputationCallbacks::new()
  cbs_ch_v2.register_transform_data("order_to_bonus", fn(_ctx, rec) {
    let code = rec.get("code").bind(@driver.SqlValue::as_text).unwrap_or("")
    let amt = rec.get("amount").bind(@driver.SqlValue::as_int).unwrap_or(0L)
    if amt < 50L {
      []
    } else {
      let pts = if code == "O2" { 10L } else { amt }
      [
        @computations.TransformRowOutput::entity(
          Map([
            ("tag", @driver.SqlValue::Text("b_" + code)),
            ("pts", @driver.SqlValue::Int(pts)),
          ]),
        ),
      ]
    }
  })
  cbs_ch_v2.register_transform_data("high_bonus_to_vip", fn(_ctx, rec) {
    let tag = rec.get("tag").bind(@driver.SqlValue::as_text).unwrap_or("")
    [
      @computations.TransformRowOutput::entity(
        Map([("label", @driver.SqlValue::Text("vip_" + tag))]),
      ),
    ]
  })
  let engine_ch_v2 = @migration.MigrationEngine::new(
    function_versions=Map([
      ("entity:Bonus", "v2"),
      ("entity:VipReward", "v1"),
    ]),
  )
  let c_ch2 = @runtime.Controller::new(build_chain_schema(true), driver, clock~)
  @computations.register_builtin_computations_on_controller(
    c_ch2,
    callbacks=Some(cbs_ch_v2),
  )
  let spy_hook : SimSpyHook = { before_commit_calls: 0, after_commit_calls: 0 }
  c_ch2.register_hook(spy_hook)

  let diff_ch = engine_ch_v2.generate_migration_diff(c_ch2)

  // Verify simulation rollback left ZERO DDL/DML/side-effect residue!
  assert_eq(spy_hook.before_commit_calls, 0)
  assert_eq(spy_hook.after_commit_calls, 0)
  let cat_after_sim = @migration.introspect_database_catalog(driver)
  assert_false(cat_after_sim.tables.contains("SimAuditCheck"))
  assert_eq(c_ch1.find_records("Bonus").length(), 3)
  assert_eq(c_ch1.find_records("VipReward").length(), 2)
  assert_eq(
    c_ch1.get_global_value("vipRewardCount"),
    Some(@driver.SqlValue::Int(2L)),
  )

  // Verify BOTH direct shrink (`entity:Bonus` -> [b3_id]) AND cascade deletion (`entity:VipReward` -> [vr2_id]) discovered!
  let mut saw_bonus_scope = false
  let mut saw_vip_scope = false
  for req in diff_ch.required_decisions {
    match req {
      @migration.MigrationDecisionRequirement::DestructiveScope(
        data_context="entity:Bonus",
        record_name=Some("Bonus"),
        ids~,
        ..
      ) => {
        assert_eq(ids, [b3_id])
        saw_bonus_scope = true
      }
      @migration.MigrationDecisionRequirement::DestructiveScope(
        data_context="entity:VipReward",
        record_name=Some("VipReward"),
        ids~,
        ..
      ) => {
        assert_eq(ids, [vr2_id])
        saw_vip_scope = true
      }
      _ => ()
    }
  }
  assert_true(saw_bonus_scope)
  assert_true(saw_vip_scope)

  // Omitting downstream `entity:VipReward` destructive scope MUST fail with DestructiveComputedOutput!
  let ch_missing_vip = sm_test_build_decisions(diff_ch).filter(fn(d) {
    match d {
      @migration.MigrationDecision::DestructiveScope(
        data_context="entity:VipReward",
        ..
      ) => false
      _ => true
    }
  })
  let mut rejected_missing_vip = false
  try {
    let _ = engine_ch_v2.migrate(
      c_ch2,
      options=@migration.MigrationOptions::new(
        approved_diff=Some(
          @migration.approve_migration_diff(diff_ch, ch_missing_vip),
        ),
      ),
    )
  } catch {
    @migration.MigrationError::DestructiveComputedOutput(
      data_context="entity:VipReward",
      ..
    ) => rejected_missing_vip = true
    err =>
      fail(
        "expected DestructiveComputedOutput for omitted VipReward cascade scope, got: " +
        err.message(),
      )
  }
  assert_true(rejected_missing_vip)
  assert_eq(c_ch1.find_records("VipReward").length(), 2)

  // Approving exact IDs succeeds and matches fresh-install twin!
  let appr_ch = @migration.approve_migration_diff(
    diff_ch,
    sm_test_build_decisions(diff_ch),
  )
  let plan_ch = engine_ch_v2.migrate(
    c_ch2,
    options=@migration.MigrationOptions::new(approved_diff=Some(appr_ch)),
  )
  assert_eq(plan_ch.deletion_scope.length(), 2)
  assert_eq(c_ch2.find_records("Bonus").length(), 2)
  assert_eq(c_ch2.find_records("HighBonus").length(), 1)
  assert_eq(c_ch2.find_records("VipReward").length(), 1)
  assert_eq(
    c_ch2.get_global_value("vipRewardCount"),
    Some(@driver.SqlValue::Int(1L)),
  )
  // Fresh-install v2 twin equivalence verification (field-by-field Bonus, HighBonus, VipReward, Count)
  let twin_ch_drv = @driver.SqliteDriver::open_memory()
  let twin_ch = @runtime.Controller::new(
    build_chain_schema(true),
    twin_ch_drv,
    clock~,
  )
  @computations.register_builtin_computations_on_controller(
    twin_ch,
    callbacks=Some(cbs_ch_v2),
  )
  let _ = engine_ch_v2.setup(
    twin_ch,
    options=@migration.SetupMigrationOptions::install(),
  )
  for pair in [("O1", 100L), ("O2", 60L), ("O3", 20L)] {
    let _ = twin_ch.create_fact(
      "Order",
      Map([
        ("code", @driver.SqlValue::Text(pair.0)),
        ("amount", @driver.SqlValue::Int(pair.1)),
      ]),
    )
  }
  let mig_bonus_pairs = c_ch2
    .find_records("Bonus")
    .map(fn(r) {
      r.get("tag").bind(@driver.SqlValue::as_text).unwrap_or("") +
      ":" +
      r.get("pts").bind(@driver.SqlValue::as_int).unwrap_or(0L).to_string()
    })
  mig_bonus_pairs.sort()
  let twin_bonus_pairs = twin_ch
    .find_records("Bonus")
    .map(fn(r) {
      r.get("tag").bind(@driver.SqlValue::as_text).unwrap_or("") +
      ":" +
      r.get("pts").bind(@driver.SqlValue::as_int).unwrap_or(0L).to_string()
    })
  twin_bonus_pairs.sort()
  assert_eq(mig_bonus_pairs, twin_bonus_pairs)
  assert_eq(
    c_ch2.find_records("VipReward").map(fn(r) {
      r.get("label").bind(@driver.SqlValue::as_text).unwrap_or("")
    }),
    twin_ch.find_records("VipReward").map(fn(r) {
      r.get("label").bind(@driver.SqlValue::as_text).unwrap_or("")
    }),
  )
  assert_eq(
    c_ch2.get_global_value("vipRewardCount"),
    twin_ch.get_global_value("vipRewardCount"),
  )
  @driver.DatabaseDriver::close(twin_ch_drv)

  // =========================================================================
  // 2. Data-based `_isDeleted_` on existing Entity (with is_target_reliance
  //    child cascade + downstream Count) AND existing JoinTable Relation!
  // =========================================================================
  sm_reset_driver_tables(driver)
  let proj_v1 = @core.Entity::new("Project", properties=[
    @core.Property::string("name"),
    @core.Property::string("state"),
  ])
  let task_v1 = @core.Entity::new("Task", properties=[
    @core.Property::string("title"),
  ])
  let member_v1 = @core.Entity::new("Member", properties=[
    @core.Property::string("handle"),
  ])
  let rel_pt = @core.Relation::new(
    name=Some("ProjectTask"),
    source="Project",
    source_property="tasks",
    target="Task",
    target_property="project",
    cardinality=@core.Cardinality::OneToMany,
    is_target_reliance=true,
  )
  let rel_pm_v1 = @core.Relation::new(
    name=Some("Membership"),
    source="Project",
    source_property="members",
    target="Member",
    target_property="projects",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[@core.Property::boolean("expired")],
  )
  let task_cnt = @core.RealDictionary::new(
    "taskCount",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(@core.CountSpec::new(record_name="Task")),
    ),
  )
  let mem_cnt = @core.RealDictionary::new(
    "membershipCount",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(
        @core.CountSpec::new(record_name="Membership"),
      ),
    ),
  )
  let s_rel_v1 = @core.Schema::new(
    entities=[proj_v1, task_v1, member_v1],
    relations=[rel_pt, rel_pm_v1],
    dictionaries=[task_cnt, mem_cnt],
  )
  let engine = @migration.MigrationEngine::new()
  let c_r1 = @runtime.Controller::new(s_rel_v1, driver, clock~)
  @computations.register_builtin_computations_on_controller(c_r1)
  let _ = engine.setup(c_r1, options=@migration.SetupMigrationOptions::install())

  let p_arch = c_r1.create_fact(
    "Project",
    Map([
      ("name", @driver.SqlValue::Text("Old")),
      ("state", @driver.SqlValue::Text("archived")),
    ]),
  )
  let p_live = c_r1.create_fact(
    "Project",
    Map([
      ("name", @driver.SqlValue::Text("Active")),
      ("state", @driver.SqlValue::Text("active")),
    ]),
  )
  let p_arch_id = p_arch.id().unwrap_or("")
  let p_live_id = p_live.id().unwrap_or("")
  let t1 = c_r1.create_fact(
    "Task",
    Map([("title", @driver.SqlValue::Text("T1"))]),
  )
  let t2 = c_r1.create_fact(
    "Task",
    Map([("title", @driver.SqlValue::Text("T2"))]),
  )
  let t3 = c_r1.create_fact(
    "Task",
    Map([("title", @driver.SqlValue::Text("T3"))]),
  )
  let _ = c_r1.create_relation("ProjectTask", p_arch_id, t1.id().unwrap_or(""))
  let _ = c_r1.create_relation("ProjectTask", p_arch_id, t2.id().unwrap_or(""))
  let _ = c_r1.create_relation("ProjectTask", p_live_id, t3.id().unwrap_or(""))
  let m1 = c_r1.create_fact(
    "Member",
    Map([("handle", @driver.SqlValue::Text("alice"))]),
  )
  let m2 = c_r1.create_fact(
    "Member",
    Map([("handle", @driver.SqlValue::Text("bob"))]),
  )
  let link_exp = c_r1.create_relation(
    "Membership",
    p_live_id,
    m1.id().unwrap_or(""),
    properties=Map([("expired", @driver.SqlValue::Bool(true))]),
  )
  let link_act = c_r1.create_relation(
    "Membership",
    p_live_id,
    m2.id().unwrap_or(""),
    properties=Map([("expired", @driver.SqlValue::Bool(false))]),
  )
  let link_exp_id = link_exp.id().unwrap_or("")
  let link_act_id = link_act.id().unwrap_or("")
  assert_eq(c_r1.get_global_value("taskCount"), Some(@driver.SqlValue::Int(3L)))
  assert_eq(
    c_r1.get_global_value("membershipCount"),
    Some(@driver.SqlValue::Int(2L)),
  )

  // v2: add `_isDeleted_` on Project (state == "archived") and on Membership (expired == true)
  let proj_v2 = @core.Entity::new("Project", properties=[
    @core.Property::string("name"),
    @core.Property::string("state"),
    @core.Property::boolean(
      @core.hard_deletion_property_name,
      nullable=true,
      computation=Some(
        @core.ComputationSpec::Transform({
          track: @core.TransformTrack::DataTrack(
            record_name="Project",
            attribute_query=["state"],
          ),
          callback_name: "proj_is_archived",
          async_config: None,
        }),
      ),
    ),
  ])
  let rel_pm_v2 = @core.Relation::new(
    name=Some("Membership"),
    source="Project",
    source_property="members",
    target="Member",
    target_property="projects",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::boolean("expired"),
      @core.Property::boolean(
        @core.hard_deletion_property_name,
        nullable=true,
        computation=Some(
          @core.ComputationSpec::Transform({
            track: @core.TransformTrack::DataTrack(
              record_name="Membership",
              attribute_query=["expired"],
            ),
            callback_name: "mem_is_expired",
            async_config: None,
          }),
        ),
      ),
    ],
  )
  let cbs_r2 = @computations.ComputationCallbacks::new()
  cbs_r2.register_transform_property("proj_is_archived", fn(_ctx, rec_opt) {
    match rec_opt {
      Some(r) =>
        Some(
          @driver.SqlValue::Bool(
            r.get("state") == Some(@driver.SqlValue::Text("archived")),
          ),
        )
      None => Some(@driver.SqlValue::Bool(false))
    }
  })
  cbs_r2.register_transform_property("mem_is_expired", fn(_ctx, rec_opt) {
    match rec_opt {
      Some(r) =>
        Some(
          @driver.SqlValue::Bool(
            r.get("expired") == Some(@driver.SqlValue::Bool(true)),
          ),
        )
      None => Some(@driver.SqlValue::Bool(false))
    }
  })
  let s_rel_v2 = @core.Schema::new(
    entities=[proj_v2, task_v1, member_v1],
    relations=[rel_pt, rel_pm_v2],
    dictionaries=[task_cnt, mem_cnt],
  )
  let c_r2 = @runtime.Controller::new(s_rel_v2, driver, clock~)
  @computations.register_builtin_computations_on_controller(
    c_r2,
    callbacks=Some(cbs_r2),
  )
  let diff_r2 = engine.generate_migration_diff(c_r2)
  let mut saw_proj_exact = false
  let mut saw_mem_exact = false
  for req in diff_r2.required_decisions {
    match req {
      @migration.MigrationDecisionRequirement::DestructiveScope(
        data_context="Project._isDeleted_",
        record_name=Some("Project"),
        ids~,
        ..
      ) => {
        // Must ONLY contain p_arch_id (NOT p_live_id, NOT reliant Task IDs!)
        assert_eq(ids, [p_arch_id])
        saw_proj_exact = true
      }
      @migration.MigrationDecisionRequirement::DestructiveScope(
        data_context="Membership._isDeleted_",
        record_name=Some("Membership"),
        ids~,
        ..
      ) => {
        assert_eq(ids, [link_exp_id])
        saw_mem_exact = true
      }
      _ => ()
    }
  }
  assert_true(saw_proj_exact)
  assert_true(saw_mem_exact)

  let appr_r2 = @migration.approve_migration_diff(
    diff_r2,
    sm_test_build_decisions(diff_r2),
  )
  let _ = engine.migrate(
    c_r2,
    options=@migration.MigrationOptions::new(approved_diff=Some(appr_r2)),
  )
  // Reliance cascade removed t1 & t2, leaving only t3; Membership removed link_exp, leaving link_act!
  assert_eq(c_r2.find_records("Project").length(), 1)
  assert_eq(c_r2.find_records("Task").length(), 1)
  assert_eq(c_r2.get_global_value("taskCount"), Some(@driver.SqlValue::Int(1L)))
  let rem_links = c_r2.find_relations("Membership")
  assert_eq(rem_links.length(), 1)
  assert_eq(rem_links[0].id(), Some(link_act_id))
  assert_eq(
    c_r2.get_global_value("membershipCount"),
    Some(@driver.SqlValue::Int(1L)),
  )

  // =========================================================================
  // 3. Approval necessity invariant:
  //    (a) Newly created host populated by same-migration Transform AND
  //        filtered by `_isDeleted_` requires ZERO destructive-scope approval!
  //    (b) `state-only` on existing-host `_isDeleted_` requires ZERO approval,
  //        accepts empty leftover `ids=[]`, and REJECTS non-empty approval!
  // =========================================================================
  sm_reset_driver_tables(driver)
  let mirror_src_v1 = @core.Entity::new("MirrorSrc", properties=[
    @core.Property::string("label"),
  ])
  let c_m1 = @runtime.Controller::new(
    @core.Schema::new(entities=[mirror_src_v1]),
    driver,
    clock~,
  )
  @computations.register_builtin_computations_on_controller(c_m1)
  let _ = engine.setup(c_m1, options=@migration.SetupMigrationOptions::install())
  for lbl in ["keep-1", "gone-1", "keep-2", "gone-2"] {
    let _ = c_m1.create_fact(
      "MirrorSrc",
      Map([("label", @driver.SqlValue::Text(lbl))]),
    )
  }

  // (3a) Brand-new Mirror entity populated by Transform + hard-deleted by _isDeleted_
  let mirror_ent = @core.Entity::new(
    "Mirror",
    properties=[
      @core.Property::string("label"),
      @core.Property::boolean(
        @core.hard_deletion_property_name,
        nullable=true,
        computation=Some(
          @core.ComputationSpec::Transform({
            track: @core.TransformTrack::DataTrack(
              record_name="Mirror",
              attribute_query=["label"],
            ),
            callback_name: "mirror_is_gone",
            async_config: None,
          }),
        ),
      ),
    ],
    computation=Some(
      @core.ComputationSpec::Transform({
        track: @core.TransformTrack::DataTrack(
          record_name="MirrorSrc",
          attribute_query=["label"],
        ),
        callback_name: "src_to_mirror",
        async_config: None,
      }),
    ),
  )
  let cbs_m2 = @computations.ComputationCallbacks::new()
  cbs_m2.register_transform_data("src_to_mirror", fn(_ctx, rec) {
    let lbl = rec.get("label").bind(@driver.SqlValue::as_text).unwrap_or("")
    [
      @computations.TransformRowOutput::entity(
        Map([("label", @driver.SqlValue::Text(lbl))]),
      ),
    ]
  })
  cbs_m2.register_transform_property("mirror_is_gone", fn(_ctx, rec_opt) {
    match rec_opt {
      Some(r) => {
        let lbl = r.get("label").bind(@driver.SqlValue::as_text).unwrap_or("")
        Some(@driver.SqlValue::Bool(lbl.has_prefix("gone")))
      }
      None => Some(@driver.SqlValue::Bool(false))
    }
  })
  let c_m2 = @runtime.Controller::new(
    @core.Schema::new(entities=[mirror_src_v1, mirror_ent]),
    driver,
    clock~,
  )
  @computations.register_builtin_computations_on_controller(
    c_m2,
    callbacks=Some(cbs_m2),
  )
  let diff_m2 = engine.generate_migration_diff(c_m2)
  // ZERO DestructiveScope requirements or safety scopes for newly created Mirror!
  assert_eq(diff_m2.safety.destructive_scopes.length(), 0)
  for req in diff_m2.required_decisions {
    match req {
      @migration.MigrationDecisionRequirement::DestructiveScope(..) =>
        fail("newly created Mirror host must not require DestructiveScope")
      _ => ()
    }
  }
  let appr_m2 = @migration.approve_migration_diff(
    diff_m2,
    sm_test_build_decisions(diff_m2),
  )
  let dry_m2 = engine.migrate(
    c_m2,
    options=@migration.MigrationOptions::new(
      approved_diff=Some(appr_m2),
      dry_run=true,
    ),
  )
  assert_eq(dry_m2.deletion_scope.length(), 0)
  let _ = engine.migrate(
    c_m2,
    options=@migration.MigrationOptions::new(approved_diff=Some(appr_m2)),
  )
  let mirror_labels = c_m2
    .find_records("Mirror")
    .map(fn(r) { r.get("label").bind(@driver.SqlValue::as_text).unwrap_or("") })
  mirror_labels.sort()
  assert_eq(mirror_labels, ["keep-1", "keep-2"])
  // Post-migration live write: gone-3 mirrored and hard-deleted immediately; keep-3 retained!
  let _ = c_m2.create_fact(
    "MirrorSrc",
    Map([("label", @driver.SqlValue::Text("gone-3"))]),
  )
  let _ = c_m2.create_fact(
    "MirrorSrc",
    Map([("label", @driver.SqlValue::Text("keep-3"))]),
  )
  let mirror_labels_after = c_m2
    .find_records("Mirror")
    .map(fn(r) { r.get("label").bind(@driver.SqlValue::as_text).unwrap_or("") })
  mirror_labels_after.sort()
  assert_eq(mirror_labels_after, ["keep-1", "keep-2", "keep-3"])

  // (3b) `state-only` on existing-host `_isDeleted_` (MirrorSrc)
  let mirror_src_v3 = @core.Entity::new("MirrorSrc", properties=[
    @core.Property::string("label"),
    @core.Property::boolean(
      @core.hard_deletion_property_name,
      nullable=true,
      computation=Some(
        @core.ComputationSpec::Transform({
          track: @core.TransformTrack::DataTrack(
            record_name="MirrorSrc",
            attribute_query=["label"],
          ),
          callback_name: "mirror_is_gone",
          async_config: None,
        }),
      ),
    ),
  ])
  let c_m3 = @runtime.Controller::new(
    @core.Schema::new(entities=[mirror_src_v3, mirror_ent]),
    driver,
    clock~,
  )
  @computations.register_builtin_computations_on_controller(
    c_m3,
    callbacks=Some(cbs_m2),
  )
  let diff_m3 = engine.generate_migration_diff(c_m3)
  let src_rows = c_m2.find_records("MirrorSrc")
  let some_src_id = src_rows[0].id().unwrap_or("")

  // StateOnly with non-empty DestructiveScope MUST be rejected!
  let so_non_empty = [
    @migration.MigrationDecision::Computation(
      id="MirrorSrc._isDeleted_",
      data_context="MirrorSrc._isDeleted_",
      decision=@migration.ComputationDecisionKind::StateOnly,
      reason="keep existing rows",
    ),
    @migration.MigrationDecision::DestructiveScope(
      data_context="MirrorSrc._isDeleted_",
      record_name=Some("MirrorSrc"),
      ids=[some_src_id],
      reason="stale non-empty approval",
    ),
  ]
  let mut rejected_so_non_empty = false
  try {
    let _ = engine.migrate(
      c_m3,
      options=@migration.MigrationOptions::new(
        approved_diff=Some(
          @migration.approve_migration_diff(diff_m3, so_non_empty),
        ),
      ),
    )
  } catch {
    @migration.MigrationError::DestructiveComputedOutput(..) =>
      rejected_so_non_empty = true
    err =>
      fail(
        "expected DestructiveComputedOutput for non-empty scope on state-only, got: " +
        err.message(),
      )
  }
  assert_true(rejected_so_non_empty)

  // StateOnly with empty leftover DestructiveScope (ids=[]) succeeds without deleting rows!
  let so_empty = [
    @migration.MigrationDecision::Computation(
      id="MirrorSrc._isDeleted_",
      data_context="MirrorSrc._isDeleted_",
      decision=@migration.ComputationDecisionKind::StateOnly,
      reason="keep existing rows",
    ),
    @migration.MigrationDecision::DestructiveScope(
      data_context="MirrorSrc._isDeleted_",
      record_name=Some("MirrorSrc"),
      ids=[],
      reason="empty leftover scope",
    ),
  ]
  let dry_so_empty = engine.migrate(
    c_m3,
    options=@migration.MigrationOptions::new(
      approved_diff=Some(@migration.approve_migration_diff(diff_m3, so_empty)),
      dry_run=true,
    ),
  )
  assert_eq(dry_so_empty.deletion_scope.length(), 0)

  // StateOnly with NO DestructiveScope decision succeeds and deletes 0 rows!
  let so_none = [
    @migration.MigrationDecision::Computation(
      id="MirrorSrc._isDeleted_",
      data_context="MirrorSrc._isDeleted_",
      decision=@migration.ComputationDecisionKind::StateOnly,
      reason="keep existing rows",
    ),
  ]
  let _ = engine.migrate(
    c_m3,
    options=@migration.MigrationOptions::new(
      approved_diff=Some(@migration.approve_migration_diff(diff_m3, so_none)),
    ),
  )
  assert_eq(c_m3.find_records("MirrorSrc").length(), 6)

  // =========================================================================
  // 4. Event-based (StateMachine) `_isDeleted_` on existing host:
  //    analytic fallback -> empty estimate rejected -> execution-time TOCTOU
  //    bidirectional audit (`assert_executed_deletions_approved`) rolls back
  //    ENTIRE transaction -> exact deterministic approval commits!
  // =========================================================================
  sm_reset_driver_tables(driver)
  let h_v1 = @core.Entity::new("GuardHost", properties=[
    @core.Property::string("name"),
  ])
  let c_g1 = @runtime.Controller::new(
    @core.Schema::new(entities=[h_v1]),
    driver,
    clock~,
  )
  @computations.register_builtin_computations_on_controller(c_g1)
  let _ = engine.setup(c_g1, options=@migration.SetupMigrationOptions::install())
  let ga = c_g1.create_fact(
    "GuardHost",
    Map([("name", @driver.SqlValue::Text("stored-a"))]),
  )
  let gb = c_g1.create_fact(
    "GuardHost",
    Map([("name", @driver.SqlValue::Text("stored-b"))]),
  )
  let ga_id = ga.id().unwrap_or("")
  let gb_id = gb.id().unwrap_or("")
  let g1_hash = @migration.load_migration_manifest(driver).unwrap().model_hash

  let h_v2 = @core.Entity::new("GuardHost", properties=[
    @core.Property::string("name"),
    @core.Property::boolean(
      @core.hard_deletion_property_name,
      nullable=true,
      computation=Some(
        @core.ComputationSpec::StateMachine(
          @core.StateMachineSpec::new(
            states=[
              @core.StateNodeSpec::new("alive"),
              @core.StateNodeSpec::new("deleted"),
            ],
            transfers=[],
            initial_state="alive",
          ),
        ),
      ),
    ),
  ])
  let c_g2 = @runtime.Controller::new(
    @core.Schema::new(entities=[h_v2]),
    driver,
    clock~,
  )
  @computations.register_builtin_computations_on_controller(c_g2)

  // (4a) generate_migration_diff WITHOUT handlers -> analytic fallback (ids=[], count=2)
  let diff_g2 = engine.generate_migration_diff(c_g2)
  assert_eq(diff_g2.safety.destructive_scopes.length(), 1)
  assert_eq(diff_g2.safety.destructive_scopes[0].ids, [])
  assert_eq(diff_g2.safety.destructive_scopes[0].count, 2)

  let det_handlers = @migration.MigrationHandlers::new(
    event_rebuild=Map([
      (
        "mark_stored_a",
        fn(hctx) {
          match hctx.record {
            Some(r) =>
              Some(
                @driver.SqlValue::Bool(
                  r.get("name") == Some(@driver.SqlValue::Text("stored-a")),
                ),
              )
            None => Some(@driver.SqlValue::Bool(false))
          }
        },
      ),
    ]),
  )

  // (4b) Approving analytic empty ids=[] MUST be rejected when handler actually deletes stored-a!
  let appr_g2_empty = @migration.approve_migration_diff(
    diff_g2,
    sm_test_build_decisions(diff_g2, event_handler_ref="mark_stored_a"),
  )
  let mut rejected_g2_empty = false
  try {
    let _ = engine.migrate(
      c_g2,
      options=@migration.MigrationOptions::new(
        approved_diff=Some(appr_g2_empty),
        handlers=det_handlers,
      ),
    )
  } catch {
    @migration.MigrationError::DestructiveComputedOutput(missing_ids~, ..) => {
      assert_eq(missing_ids, [ga_id])
      rejected_g2_empty = true
    }
    err =>
      fail(
        "expected DestructiveComputedOutput for empty estimate on event _isDeleted_, got: " +
        err.message(),
      )
  }
  assert_true(rejected_g2_empty)
  assert_eq(c_g1.find_records("GuardHost").length(), 2)

  // (4c) Execution-time TOCTOU bidirectional audit (`assert_executed_deletions_approved`):
  //      Simulation run deletes ONLY `stored-a` (matching approval `[ga_id]`), then during
  //      the REAL `SERIALIZABLE` transaction the handler ALSO tries to delete `stored-b`!
  //      `assert_executed_deletions_approved` MUST raise `DestructiveComputedOutput` with
  //      `unexpected_ids == [gb_id]` and ROLL BACK the ENTIRE transaction (both rows + v1 manifest intact!).
  let appr_g2_exact = @migration.approve_migration_diff(
    diff_g2,
    sm_test_build_decisions(diff_g2, event_handler_ref="toctou_handler").map(fn(
      d,
    ) {
      match d {
        @migration.MigrationDecision::DestructiveScope(
          data_context~,
          record_name~,
          reason~,
          ..
        ) =>
          @migration.MigrationDecision::DestructiveScope(
            data_context~,
            record_name~,
            ids=[ga_id],
            reason~,
          )
        other => other
      }
    }),
  )
  let mut call_counter : Int32 = 0
  let toctou_handlers = @migration.MigrationHandlers::new(
    event_rebuild=Map([
      (
        "toctou_handler",
        fn(hctx) {
          call_counter = call_counter + 1
          // First 2 invocations = simulation (2 rows): only stored-a -> true
          // Subsequent invocations = real execution: BOTH stored-a AND stored-b -> true!
          if call_counter <= 2 {
            match hctx.record {
              Some(r) =>
                Some(
                  @driver.SqlValue::Bool(
                    r.get("name") == Some(@driver.SqlValue::Text("stored-a")),
                  ),
                )
              None => Some(@driver.SqlValue::Bool(false))
            }
          } else {
            Some(@driver.SqlValue::Bool(true))
          }
        },
      ),
    ]),
  )
  let mut caught_toctou = false
  try {
    let _ = engine.migrate(
      c_g2,
      options=@migration.MigrationOptions::new(
        approved_diff=Some(appr_g2_exact),
        handlers=toctou_handlers,
      ),
    )
  } catch {
    @migration.MigrationError::DestructiveComputedOutput(
      data_context~,
      unexpected_ids~,
      missing_ids~,
      ..
    ) => {
      assert_eq(data_context, "GuardHost._isDeleted_")
      assert_eq(unexpected_ids, [gb_id])
      assert_eq(missing_ids, [])
      caught_toctou = true
    }
    err =>
      fail(
        "expected DestructiveComputedOutput from execution-time TOCTOU audit, got: " +
        err.message(),
      )
  }
  assert_true(caught_toctou)
  // Full transactional rollback verified: BOTH rows still exist & manifest still at v1!
  let after_rollback_names = c_g1
    .find_records("GuardHost")
    .map(fn(r) { r.get("name").bind(@driver.SqlValue::as_text).unwrap_or("") })
  after_rollback_names.sort()
  assert_eq(after_rollback_names, ["stored-a", "stored-b"])
  assert_eq(
    @migration.load_migration_manifest(driver).unwrap().model_hash,
    g1_hash,
  )

  // (4c-2) Bidirectional execution-time TOCTOU (`missing_ids`):
  //        Simulation deletes BOTH `[ga_id, gb_id]` (matching approval `[ga_id, gb_id]`),
  //        then real execution deletes ONLY `ga_id` -> `assert_executed_deletions_approved`
  //        MUST raise `DestructiveComputedOutput` with `missing_ids == [gb_id]`, `unexpected_ids == []`
  //        and roll back the ENTIRE transaction!
  let both_g_ids = [ga_id, gb_id]
  both_g_ids.sort()
  let appr_g2_both = @migration.approve_migration_diff(
    diff_g2,
    sm_test_build_decisions(diff_g2, event_handler_ref="toctou_shrink").map(fn(
      d,
    ) {
      match d {
        @migration.MigrationDecision::DestructiveScope(
          data_context~,
          record_name~,
          reason~,
          ..
        ) =>
          @migration.MigrationDecision::DestructiveScope(
            data_context~,
            record_name~,
            ids=both_g_ids.copy(),
            reason~,
          )
        other => other
      }
    }),
  )
  let mut shrink_calls : Int32 = 0
  let toctou_shrink_handlers = @migration.MigrationHandlers::new(
    event_rebuild=Map([
      (
        "toctou_shrink",
        fn(hctx) {
          shrink_calls = shrink_calls + 1
          if shrink_calls <= 2 {
            Some(@driver.SqlValue::Bool(true))
          } else {
            match hctx.record {
              Some(r) =>
                Some(
                  @driver.SqlValue::Bool(
                    r.get("name") == Some(@driver.SqlValue::Text("stored-a")),
                  ),
                )
              None => Some(@driver.SqlValue::Bool(false))
            }
          }
        },
      ),
    ]),
  )
  let mut caught_toctou_missing = false
  try {
    let _ = engine.migrate(
      c_g2,
      options=@migration.MigrationOptions::new(
        approved_diff=Some(appr_g2_both),
        handlers=toctou_shrink_handlers,
      ),
    )
  } catch {
    @migration.MigrationError::DestructiveComputedOutput(
      data_context="GuardHost._isDeleted_",
      unexpected_ids~,
      missing_ids~,
      ..
    ) => {
      assert_eq(unexpected_ids, [])
      assert_eq(missing_ids, [gb_id])
      caught_toctou_missing = true
    }
    err =>
      fail(
        "expected DestructiveComputedOutput with missing_ids from TOCTOU shrink, got: " +
        err.message(),
      )
  }
  assert_true(caught_toctou_missing)
  assert_eq(c_g1.find_records("GuardHost").length(), 2)
  assert_eq(
    @migration.load_migration_manifest(driver).unwrap().model_hash,
    g1_hash,
  )

  // (4d) Exact approval with deterministic handler commits cleanly!
  let appr_g2_det = @migration.approve_migration_diff(
    diff_g2,
    sm_test_build_decisions(diff_g2, event_handler_ref="mark_stored_a").map(fn(
      d,
    ) {
      match d {
        @migration.MigrationDecision::DestructiveScope(
          data_context~,
          record_name~,
          reason~,
          ..
        ) =>
          @migration.MigrationDecision::DestructiveScope(
            data_context~,
            record_name~,
            ids=[ga_id],
            reason~,
          )
        other => other
      }
    }),
  )
  let plan_g2 = engine.migrate(
    c_g2,
    options=@migration.MigrationOptions::new(
      approved_diff=Some(appr_g2_det),
      handlers=det_handlers,
    ),
  )
  assert_eq(plan_g2.deletion_scope.length(), 1)
  assert_eq(plan_g2.deletion_scope[0].ids, [ga_id])
  let final_names = c_g2
    .find_records("GuardHost")
    .map(fn(r) { r.get("name").bind(@driver.SqlValue::as_text).unwrap_or("") })
  assert_eq(final_names, ["stored-b"])

  // =========================================================================
  // 5. Entity & Relation ComputationTakeover destructive scope audit:
  //    wrong IDs rejected without data loss; exact IDs discard & rebuild!
  // =========================================================================
  sm_reset_driver_tables(driver)
  let tk_src = @core.Entity::new("TkSrc", properties=[
    @core.Property::string("code"),
  ])
  let tk_ent_v1 = @core.Entity::new("TkSum", properties=[
    @core.Property::string("label"),
  ])
  let tk_tag = @core.Entity::new("TkTag", properties=[
    @core.Property::string("tag"),
  ])
  let tk_rel_v1 = @core.Relation::new(
    name=Some("TkLink"),
    source="TkSrc",
    source_property="tags",
    target="TkTag",
    target_property="srcs",
    cardinality=@core.Cardinality::ManyToMany,
  )
  let c_tk1 = @runtime.Controller::new(
    @core.Schema::new(entities=[tk_src, tk_ent_v1, tk_tag], relations=[
      tk_rel_v1,
    ]),
    driver,
    clock~,
  )
  @computations.register_builtin_computations_on_controller(c_tk1)
  let _ = engine.setup(c_tk1, options=@migration.SetupMigrationOptions::install())
  let s1 = c_tk1.create_fact(
    "TkSrc",
    Map([("code", @driver.SqlValue::Text("A"))]),
  )
  let s2 = c_tk1.create_fact(
    "TkSrc",
    Map([("code", @driver.SqlValue::Text("B"))]),
  )
  let tg1 = c_tk1.create_fact(
    "TkTag",
    Map([("tag", @driver.SqlValue::Text("primary"))]),
  )
  let old_sum1 = c_tk1.create_fact(
    "TkSum",
    Map([("label", @driver.SqlValue::Text("legacy-1"))]),
  )
  let old_sum2 = c_tk1.create_fact(
    "TkSum",
    Map([("label", @driver.SqlValue::Text("legacy-2"))]),
  )
  let old_link1 = c_tk1.create_relation(
    "TkLink",
    s1.id().unwrap_or(""),
    tg1.id().unwrap_or(""),
  )
  let old_sum_ids = [old_sum1.id().unwrap_or(""), old_sum2.id().unwrap_or("")]
  old_sum_ids.sort()
  let old_link_id = old_link1.id().unwrap_or("")
  let tg1_id = tg1.id().unwrap_or("")

  let tk_ent_v2 = @core.Entity::new(
    "TkSum",
    properties=[@core.Property::string("label")],
    computation=Some(
      @core.ComputationSpec::Transform({
        track: @core.TransformTrack::DataTrack(
          record_name="TkSrc",
          attribute_query=["code"],
        ),
        callback_name: "tk_build_sum",
        async_config: None,
      }),
    ),
  )
  let tk_rel_v2 = @core.Relation::new(
    name=Some("TkLink"),
    source="TkSrc",
    source_property="tags",
    target="TkTag",
    target_property="srcs",
    cardinality=@core.Cardinality::ManyToMany,
    computation=Some(
      @core.ComputationSpec::Transform({
        track: @core.TransformTrack::DataTrack(
          record_name="TkSrc",
          attribute_query=["code"],
        ),
        callback_name: "tk_build_link",
        async_config: None,
      }),
    ),
  )
  let cbs_tk2 = @computations.ComputationCallbacks::new()
  cbs_tk2.register_transform_data("tk_build_sum", fn(_ctx, rec) {
    let code = rec.get("code").bind(@driver.SqlValue::as_text).unwrap_or("")
    [
      @computations.TransformRowOutput::entity(
        Map([("label", @driver.SqlValue::Text("derived-" + code))]),
      ),
    ]
  })
  cbs_tk2.register_transform_data("tk_build_link", fn(_ctx, rec) {
    let sid = rec.id().unwrap_or("")
    [@computations.TransformRowOutput::relation(source_id=sid, target_id=tg1_id)]
  })
  let c_tk2 = @runtime.Controller::new(
    @core.Schema::new(entities=[tk_src, tk_ent_v2, tk_tag], relations=[
      tk_rel_v2,
    ]),
    driver,
    clock~,
  )
  @computations.register_builtin_computations_on_controller(
    c_tk2,
    callbacks=Some(cbs_tk2),
  )
  let diff_tk = engine.generate_migration_diff(c_tk2)

  // Verify exact takeover scopes discovered for both entity:TkSum and relation:TkLink
  let mut saw_tk_ent = false
  let mut saw_tk_rel = false
  for req in diff_tk.required_decisions {
    match req {
      @migration.MigrationDecisionRequirement::DestructiveScope(
        data_context="entity:TkSum",
        ids~,
        ..
      ) => {
        assert_eq(ids, old_sum_ids)
        saw_tk_ent = true
      }
      @migration.MigrationDecisionRequirement::DestructiveScope(
        data_context="relation:TkLink",
        ids~,
        ..
      ) => {
        assert_eq(ids, [old_link_id])
        saw_tk_rel = true
      }
      _ => ()
    }
  }
  assert_true(saw_tk_ent)
  assert_true(saw_tk_rel)

  // Wrong takeover destructive scope IDs MUST be rejected with DestructiveComputedOutput and 0 data loss!
  let bad_tk_decs = sm_test_build_decisions(diff_tk).map(fn(d) {
    match d {
      @migration.MigrationDecision::DestructiveScope(
        data_context="entity:TkSum",
        record_name~,
        reason~,
        ..
      ) =>
        @migration.MigrationDecision::DestructiveScope(
          data_context="entity:TkSum",
          record_name~,
          ids=[old_sum_ids[0]],
          reason~,
        )
      other => other
    }
  })
  let mut rejected_tk_wrong = false
  try {
    let _ = engine.migrate(
      c_tk2,
      options=@migration.MigrationOptions::new(
        approved_diff=Some(@migration.approve_migration_diff(diff_tk, bad_tk_decs)),
      ),
    )
  } catch {
    @migration.MigrationError::DestructiveComputedOutput(
      data_context="entity:TkSum",
      ..
    ) => rejected_tk_wrong = true
    err =>
      fail(
        "expected DestructiveComputedOutput for partial takeover IDs, got: " +
        err.message(),
      )
  }
  assert_true(rejected_tk_wrong)
  assert_eq(c_tk1.find_records("TkSum").length(), 2)

  // Approve exact takeover scopes -> discards legacy rows/links and rebuilds from TkSrc!
  let appr_tk = @migration.approve_migration_diff(
    diff_tk,
    sm_test_build_decisions(diff_tk),
  )
  let _ = engine.migrate(
    c_tk2,
    options=@migration.MigrationOptions::new(approved_diff=Some(appr_tk)),
  )
  let new_sum_labels = c_tk2
    .find_records("TkSum")
    .map(fn(r) { r.get("label").bind(@driver.SqlValue::as_text).unwrap_or("") })
  new_sum_labels.sort()
  assert_eq(new_sum_labels, ["derived-A", "derived-B"])
  let new_links = c_tk2.find_relations("TkLink")
  assert_eq(new_links.length(), 2)
  ignore(s2)
}

///|
async test "[Q07-C2-E3] StateMachine state-graph migration remapping, compute_value alignment, event-rebuild integration, and persisted-state legality guard on SQLite and real PostgreSQL" {
  let sqlite_drv = @driver.SqliteDriver::open_memory()
  run_c2_e3_suite(sqlite_drv)
  @driver.DatabaseDriver::close(sqlite_drv)

  @driver.with_isolated_pg_db("q07_c2_e3", async fn(pg_drv) {
    run_c2_e3_suite(pg_drv)
  })
}

///|
async test "[Q07-C2-E4] cascade-aware destructive deletion scope simulation, approval necessity invariant, and runtime bidirectional audit on SQLite and real PostgreSQL" {
  let sqlite_drv = @driver.SqliteDriver::open_memory()
  run_c2_e4_suite(sqlite_drv)
  @driver.DatabaseDriver::close(sqlite_drv)

  @driver.with_isolated_pg_db("q07_c2_e4", async fn(pg_drv) {
    run_c2_e4_suite(pg_drv)
  })
}
