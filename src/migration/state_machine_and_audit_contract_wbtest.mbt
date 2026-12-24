///|
fn sm_test_build_decisions(
  diff : MigrationDiff,
  event_handler_ref~ : String = "default_event_handler",
  comp_overrides~ : Map[String, ComputationDecisionKind] = Map([]),
  state_mappings~ : Map[String, Map[String, String?]] = Map([]),
) -> Array[MigrationDecision] {
  let decisions : Array[MigrationDecision] = []
  for req in diff.required_decisions {
    match req {
      MigrationDecisionRequirement::Computation(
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
          MigrationDecision::Computation(
            id~,
            data_context~,
            decision=chosen,
            reason~,
          ),
        )
      }
      MigrationDecisionRequirement::ComputationTakeover(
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
          MigrationDecision::ComputationTakeover(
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
      MigrationDecisionRequirement::EventRebuildHandler(data_context~, reason~) => {
        let skip_for_state_only = match comp_overrides.get(data_context) {
          Some(ComputationDecisionKind::StateOnly) => true
          _ => false
        }
        if !skip_for_state_only {
          decisions.push(
            MigrationDecision::EventRebuildHandler(
              data_context~,
              handler_ref=event_handler_ref,
              reason~,
            ),
          )
        }
      }
      MigrationDecisionRequirement::StateGraphMapping(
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
          MigrationDecision::StateGraphMapping(data_context~, mapping~, reason~),
        )
      }
      MigrationDecisionRequirement::AsyncCompletionHandler(
        data_context~,
        reason~,
      ) =>
        decisions.push(
          MigrationDecision::AsyncCompletionHandler(
            data_context~,
            handler_ref="default_async_handler",
            reason~,
          ),
        )
      MigrationDecisionRequirement::DestructiveScope(
        data_context~,
        record_name~,
        ids~,
        reason~,
      ) =>
        decisions.push(
          MigrationDecision::DestructiveScope(
            data_context~,
            record_name~,
            ids=ids.copy(),
            reason~,
          ),
        )
      MigrationDecisionRequirement::EmptyFactRecordRemoval(
        record_name~,
        table_name~,
        expected_count~,
        reason~,
      ) =>
        decisions.push(
          MigrationDecision::EmptyFactRecordRemoval(
            record_name~,
            table_name~,
            expected_count~,
            reason~,
          ),
        )
      MigrationDecisionRequirement::ScopedSequenceSeed(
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
          MigrationDecision::ScopedSequenceSeed(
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
      MigrationDecisionRequirement::ScopedSequenceNoSeed(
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
          MigrationDecision::ScopedSequenceNoSeed(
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
      MigrationDecisionRequirement::ConstraintRemoval(
        table_name~,
        physical_name~,
        constraint_kind~,
        previous_definition~,
        record_name~,
        constraint_name~,
        reason~,
      ) =>
        decisions.push(
          MigrationDecision::ConstraintRemoval(
            table_name~,
            physical_name~,
            constraint_kind~,
            previous_definition~,
            record_name~,
            constraint_name~,
            reason~,
          ),
        )
      // What a test does not expect has no decision.
      _ => ()
    }
  }
  decisions
}

///|
async fn sm_reset_driver_tables(driver : &@driver.DatabaseDriver) -> Unit {
  let cat = introspect_database_catalog(driver)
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
        @core.BoolExp::atom("action", @core.MatchOp::eq(Json::string(t.2))),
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
        @core.BoolExp::atom("action", @core.MatchOp::eq(Json::string(t.2))),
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
          @core.BoolExp::atom("action", @core.MatchOp::eq(Json::string(t.2))),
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
  let key = sm_migration_state_key(handle_id, host_id)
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
  let key = sm_migration_state_key(handle_id, host_id)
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
  let engine = MigrationEngine::new()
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
  let _ = engine.setup(c1, options=SetupMigrationOptions::install())

  let t_pending = c1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Ticket",
      Map([("title", @driver.SqlValue::Text("stays-pending"))]),
    )
  let t_approved = c1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Ticket",
      Map([("title", @driver.SqlValue::Text("was-approved"))]),
    )
  let t_pending_id = t_pending.id().unwrap_or("")
  let t_approved_id = t_approved.id().unwrap_or("")
  let rev1 = c1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Reviewer", Map([("name", @driver.SqlValue::Text("Bob"))]))
  let rev1_id = rev1.id().unwrap_or("")
  let link1 = c1
    .test_writer(@test_support.TestCap::mint())
    .create_relation("TicketReview", t_approved_id, rev1_id)
  let link1_id = link1.id().unwrap_or("")

  // Advance t_approved -> approved, global -> approved, link1 -> in_review
  let _ = c1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "TicketSignal",
      Map([
        ("ticket_id", @driver.SqlValue::Text(t_approved_id)),
        ("action", @driver.SqlValue::Text("approve")),
      ]),
    )
  let _ = c1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "GlobalSignal",
      Map([("action", @driver.SqlValue::Text("advance"))]),
    )
  let _ = c1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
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
    rel_transfers=[("waiting", "active", "start"), ("active", "done", "finish")],
  )
  let c2 = @runtime.Controller::new(s2, driver, clock~)
  @computations.register_builtin_computations_on_controller(c2)
  let diff12 = engine.generate_migration_diff(c2)
  let seen_handler_states : Array[String] = []
  let er_map : Map[String, EventRebuildHandlerFn] = Map([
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
  let appr12 = approve_migration_diff(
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
    options=MigrationOptions::new(
      approved_diff=Some(appr12),
      handlers=MigrationHandlers::new(event_rebuild=er_map),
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
  let _ = c2
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "TicketSignal",
      Map([
        ("ticket_id", @driver.SqlValue::Text(t_approved_id)),
        ("action", @driver.SqlValue::Text("archive")),
      ]),
    )
  let _ = c2
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "TicketSignal",
      Map([
        ("ticket_id", @driver.SqlValue::Text(t_pending_id)),
        ("action", @driver.SqlValue::Text("approve")),
      ]),
    )
  let _ = c2
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "GlobalSignal",
      Map([("action", @driver.SqlValue::Text("retreat"))]),
    )
  let _ = c2
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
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
  let t_fresh_pending = c2
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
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
    rel_transfers=[("waiting", "active", "start"), ("active", "done", "finish")],
  )
  let c3 = @runtime.Controller::new(s3, driver, clock~)
  @computations.register_builtin_computations_on_controller(c3)
  let diff23 = engine.generate_migration_diff(c3)
  let appr23 = approve_migration_diff(
    diff23,
    sm_test_build_decisions(
      diff23,
      comp_overrides=Map([
        ("Ticket.status", ComputationDecisionKind::StateOnly),
        ("global:workflowPhase", ComputationDecisionKind::StateOnly),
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
    options=MigrationOptions::new(approved_diff=Some(appr23)),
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
  let _ = c3
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "TicketSignal",
      Map([
        ("ticket_id", @driver.SqlValue::Text(t_approved_id)),
        ("action", @driver.SqlValue::Text("approve")),
      ]),
    )
  let _ = c3
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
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
  let _ = engine.setup(c_cv1, options=SetupMigrationOptions::install())
  let cv_t = c_cv1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Ticket",
      Map([("title", @driver.SqlValue::Text("cv-ticket"))]),
    )
  let cv_t_id = cv_t.id().unwrap_or("")
  let _ = c_cv1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "TicketSignal",
      Map([
        ("ticket_id", @driver.SqlValue::Text(cv_t_id)),
        ("action", @driver.SqlValue::Text("submit")),
      ]),
    )
  let _ = c_cv1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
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
  let appr_cv = approve_migration_diff(
    diff_cv,
    sm_test_build_decisions(
      diff_cv,
      comp_overrides=Map([
        ("Ticket.status", ComputationDecisionKind::StateOnly),
        ("global:workflowPhase", ComputationDecisionKind::StateOnly),
      ]),
      state_mappings=Map([
        ("Ticket.status", Map([("review", Some("vetting"))])),
        ("global:workflowPhase", Map([("review", Some("vetting"))])),
      ]),
    ),
  )
  let sv_map : Map[String, StateValueMigrationFn] = Map([
    ("val_vetting", fn(_prev, _ev) { @driver.SqlValue::Text("CODE:vetting") }),
  ])
  let _ = engine.migrate(
    c_cv2,
    options=MigrationOptions::new(
      approved_diff=Some(appr_cv),
      handlers=MigrationHandlers::new(state_values=sv_map),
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
  let _ = c_cv2
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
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
  let valid_t = c_cv2
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Ticket",
      Map([("title", @driver.SqlValue::Text("valid-ticket"))]),
    )
  let valid_t_id = valid_t.id().unwrap_or("")
  let _ = c_cv2
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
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
  let hash_before_corrupt = load_migration_manifest(driver).unwrap().model_hash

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
  let appr_cv3_so = approve_migration_diff(
    diff_cv3,
    sm_test_build_decisions(
      diff_cv3,
      comp_overrides=Map([
        ("Ticket.status", ComputationDecisionKind::StateOnly),
        ("global:workflowPhase", ComputationDecisionKind::StateOnly),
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
      options=MigrationOptions::new(
        approved_diff=Some(appr_cv3_so),
        handlers=MigrationHandlers::new(state_values=sv_map),
      ),
    )
  } catch {
    MigrationError::InvalidPersistedState(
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
      fail(
        "expected InvalidPersistedState under state-only, got: " + err.message(),
      )
  }
  assert_true(caught_so_invalid)
  // Verify atomic rollback: valid_t was NOT remapped and manifest hash is still v2!
  assert_eq(
    read_sm_persisted_state(c_cv2, "Ticket.status", Some(valid_t_id)),
    Some("vetting"),
  )
  assert_eq(
    load_migration_manifest(driver).unwrap().model_hash,
    hash_before_corrupt,
  )

  // (4b) Changed (rebuild_output=true) MUST ALSO fail fast BEFORE EventRebuildHandler runs!
  let mut handler_ran_on_corrupt = false
  let er_corrupt : Map[String, EventRebuildHandlerFn] = Map([
    (
      "fail_if_called",
      fn(_hctx) {
        handler_ran_on_corrupt = true
        Some(@driver.SqlValue::Text("CODE:draft"))
      },
    ),
  ])
  let appr_cv3_ch = approve_migration_diff(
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
      options=MigrationOptions::new(
        approved_diff=Some(appr_cv3_ch),
        handlers=MigrationHandlers::new(
          event_rebuild=er_corrupt,
          state_values=sv_map,
        ),
      ),
    )
  } catch {
    MigrationError::InvalidPersistedState(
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
      fail(
        "expected InvalidPersistedState under Changed, got: " + err.message(),
      )
  }
  assert_true(caught_ch_invalid)
  assert_false(handler_ran_on_corrupt)

  // (4c) Repair Property state, corrupt Global state -> fail-fast on Global under state-only!
  write_corrupt_sm_persisted_state(
    driver,
    "Ticket.status",
    Some(cv_t_id),
    "done",
  )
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
      options=MigrationOptions::new(
        approved_diff=Some(appr_cv3_so),
        handlers=MigrationHandlers::new(state_values=sv_map),
      ),
    )
  } catch {
    MigrationError::InvalidPersistedState(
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
    load_migration_manifest(driver).unwrap().model_hash,
    hash_before_corrupt,
  )

  // (4d) Repair Global state -> retry succeeds cleanly!
  write_corrupt_sm_persisted_state(
    driver,
    "global:workflowPhase",
    None,
    "vetting",
  )
  let _ = engine.migrate(
    c_cv3,
    options=MigrationOptions::new(
      approved_diff=Some(appr_cv3_so),
      handlers=MigrationHandlers::new(state_values=sv_map),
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
      MigrationDecisionRequirement::StateGraphMapping(..) =>
        fail("transfer-only change must not require StateGraphMapping")
      _ => ()
    }
  }
  let appr_cv4_so = approve_migration_diff(
    diff_cv4,
    sm_test_build_decisions(
      diff_cv4,
      comp_overrides=Map([("Ticket.status", ComputationDecisionKind::StateOnly)]),
    ),
  )
  let mut caught_no_map_corrupt = false
  try {
    let _ = engine.migrate(
      c_cv4,
      options=MigrationOptions::new(approved_diff=Some(appr_cv4_so)),
    )
  } catch {
    MigrationError::InvalidPersistedState(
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
  let _ = engine.setup(twin_ctrl, options=SetupMigrationOptions::install())
  let twin_t1 = twin_ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Ticket", Map([("title", @driver.SqlValue::Text("twin-1"))]))
  let twin_t1_id = twin_t1.id().unwrap_or("")
  let _ = twin_ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "TicketSignal",
      Map([
        ("ticket_id", @driver.SqlValue::Text(twin_t1_id)),
        ("action", @driver.SqlValue::Text("approve")),
      ]),
    )
  let _ = twin_ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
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

  // Regression suite for StateOnly StateGraphMapping propagation
  run_c2_e3_def_c7_02_regressions(driver)
  // Structural regression suite for StateGraphMapping destructive-scope auditing
  run_c2_e3_def_c8_01_regressions(driver)
}

///|
async fn run_c2_e3_def_c7_02_regressions(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let clock = @runtime.ManualClock::new(initial_ms=1700000200000L)
  let engine = MigrationEngine::new()

  // =========================================================================
  // Case (a): Property StateMachine `StateOnly + StateGraphMapping` (NO EventRebuildHandler)
  //   -> unchanged FilteredEntity(PendingTask) -> Count(PendingTask) + downstream Transform(TaskCard)
  //   -> post-migration transition converges Count to 0 (never -1!) + twin equivalence.
  // =========================================================================
  sm_reset_driver_tables(driver)
  let build_task_schema = fn(
    states : Array[String],
    initial_state : String,
    transfers : Array[(String, String, String)],
  ) -> @core.Schema raise {
    let nodes = states.map(fn(s) { @core.StateNodeSpec::new(s) })
    let trs = transfers.map(fn(t) {
      @core.StateTransferSpec::new(
        current=t.0,
        next=t.1,
        trigger_record="TaskSignal",
        trigger_mutation=@core.MutationEventKind::Create,
        trigger_match=Some(
          @core.BoolExp::atom("action", @core.MatchOp::eq(Json::string(t.2))),
        ),
        target_id_path="record.task_id",
      )
    })
    let task_ent = @core.Entity::new("Task", properties=[
      @core.Property::string("title"),
      @core.Property::string(
        "status",
        nullable=true,
        computation=Some(
          @core.ComputationSpec::StateMachine(
            @core.StateMachineSpec::new(
              states=nodes,
              transfers=trs,
              initial_state~,
            ),
          ),
        ),
      ),
    ])
    let task_sig = @core.Entity::new("TaskSignal", properties=[
      @core.Property::string("task_id"),
      @core.Property::string("action"),
    ])
    let pending_task = @core.Entity::filtered(
      "PendingTask",
      base_entity="Task",
      match_exp=@core.BoolExp::atom(
        "status",
        @core.MatchOp::eq(Json::string("pending")),
      ),
    )
    let task_card = @core.Entity::new(
      "TaskCard",
      properties=[@core.Property::string("label")],
      computation=Some(
        @core.ComputationSpec::Transform({
          track: @core.TransformTrack::DataTrack(record_name="Task", attribute_query=[
            "title", "status",
          ]),
          callback_name: "build_approved_card",
          async_config: None,
        }),
      ),
    )
    let pending_count = @core.RealDictionary::new(
      "pendingCount",
      @core.ScalarType::Int,
      computation=Some(
        @core.ComputationSpec::Count({
          record_name: "PendingTask",
          property_name: None,
          attribute_query: [],
          match_exp: None,
          callback_name: None,
        }),
      ),
    )
    @core.Schema::new(entities=[task_ent, task_sig, pending_task, task_card], dictionaries=[
      pending_count,
    ])
  }
  let make_card_cbs = fn() {
    let cbs = @computations.ComputationCallbacks::new()
    cbs.register_transform_data("build_approved_card", fn(_ctx, rec) {
      let st = rec.get("status").bind(@driver.SqlValue::as_text).unwrap_or("")
      let title = rec.get("title").bind(@driver.SqlValue::as_text).unwrap_or("")
      if st == "approved" {
        [
          @computations.TransformRowOutput::entity(
            Map([("label", @driver.SqlValue::Text(title + ":" + st))]),
          ),
        ]
      } else {
        []
      }
    })
    cbs
  }

  let s_task_v1 = build_task_schema(
    ["draft", "approved", "pending", "archived"],
    "draft",
    [
      ("draft", "approved", "approve"),
      ("draft", "pending", "pend"),
      ("approved", "archived", "archive"),
      ("pending", "archived", "archive"),
    ],
  )
  let c_task1 = @runtime.Controller::new(s_task_v1, driver, clock~)
  @computations.register_builtin_computations_on_controller(
    c_task1,
    callbacks=Some(make_card_cbs()),
  )
  let _ = engine.setup(c_task1, options=SetupMigrationOptions::install())
  let t1 = c_task1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Task", Map([("title", @driver.SqlValue::Text("alpha"))]))
  let t1_id = t1.id().unwrap_or("")
  let t2 = c_task1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Task", Map([("title", @driver.SqlValue::Text("beta"))]))
  let t2_id = t2.id().unwrap_or("")
  let _ = c_task1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "TaskSignal",
      Map([
        ("task_id", @driver.SqlValue::Text(t1_id)),
        ("action", @driver.SqlValue::Text("approve")),
      ]),
    )
  assert_eq(
    c_task1.get_global_value("pendingCount"),
    Some(@driver.SqlValue::Int(0L)),
  )
  let cards_v1 = c_task1.find_records("TaskCard")
  assert_eq(cards_v1.length(), 1)
  let card1_id = cards_v1[0].id().unwrap_or("")

  // v2 removes "approved" and sets initial_state = "pending"; approve Task.status as StateOnly + StateGraphMapping(approved -> None = pending)
  let s_task_v2 = build_task_schema(
    ["draft", "pending", "archived"],
    "pending",
    [("draft", "pending", "pend"), ("pending", "archived", "archive")],
  )
  let c_task2 = @runtime.Controller::new(s_task_v2, driver, clock~)
  @computations.register_builtin_computations_on_controller(
    c_task2,
    callbacks=Some(make_card_cbs()),
  )
  let diff_task = engine.generate_migration_diff(c_task2)
  let mut saw_card_scope_req = false
  for req in diff_task.required_decisions {
    match req {
      MigrationDecisionRequirement::DestructiveScope(
        data_context="entity:TaskCard",
        ..
      ) => saw_card_scope_req = true
      _ => ()
    }
  }
  assert_true(saw_card_scope_req)

  let task_overrides : Map[String, ComputationDecisionKind] = Map([
    ("Task.status", ComputationDecisionKind::StateOnly),
  ])
  let task_sm_maps : Map[String, Map[String, String?]] = Map([
    ("Task.status", Map([("approved", None)])),
  ])
  let task_decs_exact = sm_test_build_decisions(
    diff_task,
    comp_overrides=task_overrides,
    state_mappings=task_sm_maps,
  ).map(fn(d) {
    match d {
      MigrationDecision::DestructiveScope(
        data_context="entity:TaskCard",
        record_name~,
        reason~,
        ..
      ) =>
        MigrationDecision::DestructiveScope(
          data_context="entity:TaskCard",
          record_name~,
          ids=[card1_id],
          reason~,
        )
      other => other
    }
  })
  // Dry-run must prove: Task.status is rebuild_output=false (no EventRebuildHandler!),
  // downstream global:pendingCount & entity:TaskCard are rebuild_output=true,
  // and exact cascade deletion scope identifies [card1_id]!
  let appr_task = approve_migration_diff(diff_task, task_decs_exact)
  let task_dry = engine.migrate(
    c_task2,
    options=MigrationOptions::new(approved_diff=Some(appr_task), dry_run=true),
  )
  let mut saw_sm_state_only = false
  let mut saw_pending_rebuild = false
  let mut saw_card_rebuild = false
  for item in task_dry.rebuild_plan {
    if item.data_context == "Task.status" {
      assert_eq(item.rebuild_state, true)
      assert_eq(item.rebuild_output, false)
      saw_sm_state_only = true
    } else if item.data_context == "global:pendingCount" {
      assert_eq(item.rebuild_output, true)
      saw_pending_rebuild = true
    } else if item.data_context == "entity:TaskCard" {
      assert_eq(item.rebuild_output, true)
      saw_card_rebuild = true
    }
  }
  assert_true(saw_sm_state_only)
  assert_true(saw_pending_rebuild)
  assert_true(saw_card_rebuild)
  let mut saw_card_dry_id = false
  for ds in task_dry.deletion_scope {
    if ds.data_context == "entity:TaskCard" {
      assert_eq(ds.ids, [card1_id])
      saw_card_dry_id = true
    }
  }
  assert_true(saw_card_dry_id)

  // Wrong DestructiveScope IDs for downstream Transform must be rejected and rolled back!
  let bad_task_decs = task_decs_exact.map(fn(d) {
    match d {
      MigrationDecision::DestructiveScope(
        data_context="entity:TaskCard",
        record_name~,
        reason~,
        ..
      ) =>
        MigrationDecision::DestructiveScope(
          data_context="entity:TaskCard",
          record_name~,
          ids=[],
          reason~,
        )
      other => other
    }
  })
  let mut rejected_card_bad_ids = false
  try {
    let _ = engine.migrate(
      c_task2,
      options=MigrationOptions::new(
        approved_diff=Some(approve_migration_diff(diff_task, bad_task_decs)),
      ),
    )
  } catch {
    MigrationError::DestructiveComputedOutput(
      data_context="entity:TaskCard",
      ..
    ) => rejected_card_bad_ids = true
    err =>
      fail(
        "expected DestructiveComputedOutput for downstream TaskCard bad ids, got: " +
        err.message(),
      )
  }
  assert_true(rejected_card_bad_ids)
  assert_eq(c_task1.find_records("TaskCard").length(), 1)

  // Execute approved migration WITHOUT any EventRebuildHandler!
  let _ = engine.migrate(
    c_task2,
    options=MigrationOptions::new(approved_diff=Some(appr_task)),
  )
  assert_eq(
    c_task2
    .find_one(
      "Task",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t1_id)),
    )
    .unwrap()
    .get("status"),
    Some(@driver.SqlValue::Text("pending")),
  )
  assert_eq(
    c_task2
    .find_one(
      "Task",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t2_id)),
    )
    .unwrap()
    .get("status"),
    Some(@driver.SqlValue::Text("draft")),
  )
  assert_eq(
    c_task2.get_global_value("pendingCount"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(c_task2.find_records("TaskCard").length(), 0)

  // Post-migration transition pending -> archived MUST converge pendingCount to 0 (NOT -1!)
  let _ = c_task2
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "TaskSignal",
      Map([
        ("task_id", @driver.SqlValue::Text(t1_id)),
        ("action", @driver.SqlValue::Text("archive")),
      ]),
    )
  assert_eq(
    c_task2
    .find_one(
      "Task",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t1_id)),
    )
    .unwrap()
    .get("status"),
    Some(@driver.SqlValue::Text("archived")),
  )
  assert_eq(
    c_task2.get_global_value("pendingCount"),
    Some(@driver.SqlValue::Int(0L)),
  )

  // Fresh-install twin equivalence check for Case (a)
  let twin_drv = @driver.SqliteDriver::open_memory()
  let twin_c = @runtime.Controller::new(s_task_v2, twin_drv, clock~)
  @computations.register_builtin_computations_on_controller(
    twin_c,
    callbacks=Some(make_card_cbs()),
  )
  let _ = engine.setup(twin_c, options=SetupMigrationOptions::install())
  let tt1 = twin_c
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Task", Map([("title", @driver.SqlValue::Text("alpha"))]))
  let _ = twin_c
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "TaskSignal",
      Map([
        ("task_id", @driver.SqlValue::Text(tt1.id().unwrap_or(""))),
        ("action", @driver.SqlValue::Text("archive")),
      ]),
    )
  assert_eq(
    twin_c.get_global_value("pendingCount"),
    c_task2.get_global_value("pendingCount"),
  )
  assert_eq(
    twin_c.find_records("TaskCard").length(),
    c_task2.find_records("TaskCard").length(),
  )
  @driver.DatabaseDriver::close(twin_drv)

  // =========================================================================
  // Case (b): StateOnly + StateGraphMapping -> unchanged downstream `_isDeleted_`
  //   -> `is_target_reliance` SubTask -> Count(SubTask), with exact simulation & audit!
  // =========================================================================
  sm_reset_driver_tables(driver)
  let build_del_sm_schema = fn(
    states : Array[String],
    transfers : Array[(String, String, String)],
  ) -> @core.Schema raise {
    let nodes = states.map(fn(s) { @core.StateNodeSpec::new(s) })
    let trs = transfers.map(fn(t) {
      @core.StateTransferSpec::new(
        current=t.0,
        next=t.1,
        trigger_record="DelSignal",
        trigger_mutation=@core.MutationEventKind::Create,
        trigger_match=Some(
          @core.BoolExp::atom("action", @core.MatchOp::eq(Json::string(t.2))),
        ),
        target_id_path="record.job_id",
      )
    })
    let job_ent = @core.Entity::new("DelJob", properties=[
      @core.Property::string("name"),
      @core.Property::string(
        "status",
        nullable=true,
        computation=Some(
          @core.ComputationSpec::StateMachine(
            @core.StateMachineSpec::new(
              states=nodes,
              transfers=trs,
              initial_state="active",
            ),
          ),
        ),
      ),
      @core.Property::boolean(
        @core.hard_deletion_property_name,
        nullable=true,
        computation=Some(
          @core.ComputationSpec::Transform({
            track: @core.TransformTrack::DataTrack(record_name="DelJob", attribute_query=[
              "status",
            ]),
            callback_name: "delete_doomed_job",
            async_config: None,
          }),
        ),
      ),
    ])
    let sub_ent = @core.Entity::new("DelSub", properties=[
      @core.Property::string("label"),
    ])
    let sig_ent = @core.Entity::new("DelSignal", properties=[
      @core.Property::string("job_id"),
      @core.Property::string("action"),
    ])
    let job_sub_rel = @core.Relation::new(
      name=Some("DelJobSub"),
      source="DelJob",
      source_property="subs",
      target="DelSub",
      target_property="job",
      cardinality=@core.Cardinality::OneToMany,
      is_target_reliance=true,
    )
    let sub_cnt = @core.RealDictionary::new(
      "delSubCount",
      @core.ScalarType::Int,
      computation=Some(
        @core.ComputationSpec::Count({
          record_name: "DelSub",
          property_name: None,
          attribute_query: [],
          match_exp: None,
          callback_name: None,
        }),
      ),
    )
    @core.Schema::new(
      entities=[job_ent, sub_ent, sig_ent],
      relations=[job_sub_rel],
      dictionaries=[sub_cnt],
    )
  }
  let make_del_job_cbs = fn() {
    let cbs = @computations.ComputationCallbacks::new()
    cbs.register_transform_property("delete_doomed_job", fn(_ctx, rec_opt) {
      let st = match rec_opt {
        Some(r) => r.get("status").bind(@driver.SqlValue::as_text).unwrap_or("")
        None => ""
      }
      Some(@driver.SqlValue::Bool(st == "doomed"))
    })
    cbs
  }

  let s_del_v1 = build_del_sm_schema(["active", "legacy_bad", "doomed"], [
    ("active", "legacy_bad", "flag"),
    ("active", "doomed", "doom"),
  ])
  let c_del1 = @runtime.Controller::new(s_del_v1, driver, clock~)
  @computations.register_builtin_computations_on_controller(
    c_del1,
    callbacks=Some(make_del_job_cbs()),
  )
  let _ = engine.setup(c_del1, options=SetupMigrationOptions::install())
  let j1 = c_del1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("DelJob", Map([("name", @driver.SqlValue::Text("bad-job"))]))
  let j1_id = j1.id().unwrap_or("")
  let j2 = c_del1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("DelJob", Map([("name", @driver.SqlValue::Text("good-job"))]))
  let j2_id = j2.id().unwrap_or("")
  let sb1 = c_del1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("DelSub", Map([("label", @driver.SqlValue::Text("sub-1"))]))
  let sb2 = c_del1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("DelSub", Map([("label", @driver.SqlValue::Text("sub-2"))]))
  let _ = c_del1
    .test_writer(@test_support.TestCap::mint())
    .create_relation("DelJobSub", j1_id, sb1.id().unwrap_or(""))
  let _ = c_del1
    .test_writer(@test_support.TestCap::mint())
    .create_relation("DelJobSub", j2_id, sb2.id().unwrap_or(""))
  let _ = c_del1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "DelSignal",
      Map([
        ("job_id", @driver.SqlValue::Text(j1_id)),
        ("action", @driver.SqlValue::Text("flag")),
      ]),
    )
  assert_eq(c_del1.find_records("DelJob").length(), 2)
  assert_eq(
    c_del1.get_global_value("delSubCount"),
    Some(@driver.SqlValue::Int(2L)),
  )

  // v2 removes "legacy_bad"; map legacy_bad -> Some("doomed") with StateOnly!
  let s_del_v2 = build_del_sm_schema(["active", "doomed"], [
    ("active", "doomed", "doom"),
  ])
  let c_del2 = @runtime.Controller::new(s_del_v2, driver, clock~)
  @computations.register_builtin_computations_on_controller(
    c_del2,
    callbacks=Some(make_del_job_cbs()),
  )
  let diff_del = engine.generate_migration_diff(c_del2)
  let del_overrides : Map[String, ComputationDecisionKind] = Map([
    ("DelJob.status", ComputationDecisionKind::StateOnly),
  ])
  let del_sm_maps : Map[String, Map[String, String?]] = Map([
    ("DelJob.status", Map([("legacy_bad", Some("doomed"))])),
  ])
  let del_decs_wrong = sm_test_build_decisions(
    diff_del,
    comp_overrides=del_overrides,
    state_mappings=del_sm_maps,
  ).map(fn(d) {
    match d {
      MigrationDecision::DestructiveScope(
        data_context="DelJob._isDeleted_",
        record_name~,
        reason~,
        ..
      ) =>
        MigrationDecision::DestructiveScope(
          data_context="DelJob._isDeleted_",
          record_name~,
          ids=[],
          reason~,
        )
      other => other
    }
  })
  let mut rejected_del_wrong = false
  try {
    let _ = engine.migrate(
      c_del2,
      options=MigrationOptions::new(
        approved_diff=Some(approve_migration_diff(diff_del, del_decs_wrong)),
      ),
    )
  } catch {
    MigrationError::DestructiveComputedOutput(
      data_context="DelJob._isDeleted_",
      ..
    ) => rejected_del_wrong = true
    err =>
      fail(
        "expected DestructiveComputedOutput for DelJob._isDeleted_, got: " +
        err.message(),
      )
  }
  assert_true(rejected_del_wrong)
  assert_eq(c_del1.find_records("DelJob").length(), 2)
  assert_eq(c_del1.find_records("DelSub").length(), 2)

  let del_decs_exact = del_decs_wrong.map(fn(d) {
    match d {
      MigrationDecision::DestructiveScope(
        data_context="DelJob._isDeleted_",
        record_name~,
        reason~,
        ..
      ) =>
        MigrationDecision::DestructiveScope(
          data_context="DelJob._isDeleted_",
          record_name~,
          ids=[j1_id],
          reason~,
        )
      other => other
    }
  })
  // The part of the job goes with it.
  del_decs_exact.push(
    MigrationDecision::DestructiveScope(
      data_context="DelJob._isDeleted_",
      record_name=Some("DelSub"),
      ids=[sb1.id().unwrap_or("")],
      reason="goes with bad-job",
    ),
  )
  let appr_del = approve_migration_diff(diff_del, del_decs_exact)
  let del_dry = engine.migrate(
    c_del2,
    options=MigrationOptions::new(approved_diff=Some(appr_del), dry_run=true),
  )
  let mut saw_del_exact_id = false
  for ds in del_dry.deletion_scope {
    if ds.data_context == "DelJob._isDeleted_" &&
      ds.record_name == Some("DelJob") {
      assert_eq(ds.ids, [j1_id])
      saw_del_exact_id = true
    }
  }
  assert_true(saw_del_exact_id)

  let _ = engine.migrate(
    c_del2,
    options=MigrationOptions::new(approved_diff=Some(appr_del)),
  )
  let remaining_jobs = c_del2.find_records("DelJob")
  assert_eq(remaining_jobs.length(), 1)
  assert_eq(remaining_jobs[0].id(), Some(j2_id))
  assert_eq(c_del2.find_records("DelSub").length(), 1)
  assert_eq(
    c_del2.get_global_value("delSubCount"),
    Some(@driver.SqlValue::Int(1L)),
  )

  // =========================================================================
  // Case (c): Relation Property StateMachine -> FilteredRelation -> Count,
  //   Global StateMachine -> DictionaryDep RealDictionary,
  //   AND pure StateOnly (NO StateGraphMapping) negative control!
  // =========================================================================
  sm_reset_driver_tables(driver)
  let build_rel_global_sm_schema = fn(
    rel_states : Array[String],
    rel_transfers : Array[(String, String, String)],
    global_states : Array[String],
    global_initial : String,
    global_transfers : Array[(String, String, String)],
  ) -> @core.Schema raise {
    let member_ent = @core.Entity::new("Member", properties=[
      @core.Property::string("name"),
    ])
    let team_ent = @core.Entity::new("Team", properties=[
      @core.Property::string("name"),
    ])
    let mem_sig = @core.Entity::new("MemSignal", properties=[
      @core.Property::string("link_id"),
      @core.Property::string("action"),
    ])
    let mode_sig = @core.Entity::new("ModeSignal", properties=[
      @core.Property::string("action"),
    ])
    let r_nodes = rel_states.map(fn(s) { @core.StateNodeSpec::new(s) })
    let r_trs = rel_transfers.map(fn(t) {
      @core.StateTransferSpec::new(
        current=t.0,
        next=t.1,
        trigger_record="MemSignal",
        trigger_mutation=@core.MutationEventKind::Create,
        trigger_match=Some(
          @core.BoolExp::atom("action", @core.MatchOp::eq(Json::string(t.2))),
        ),
        target_id_path="record.link_id",
      )
    })
    let mem_rel = @core.Relation::new(
      name=Some("Membership"),
      source="Member",
      source_property="teams",
      target="Team",
      target_property="members",
      cardinality=@core.Cardinality::ManyToMany,
      properties=[
        @core.Property::string(
          "role",
          nullable=true,
          computation=Some(
            @core.ComputationSpec::StateMachine(
              @core.StateMachineSpec::new(
                states=r_nodes,
                transfers=r_trs,
                initial_state="member",
              ),
            ),
          ),
        ),
      ],
    )
    let lead_rel = @core.Relation::filtered(
      name="LeadMembership",
      base_relation="Membership",
      source="Member",
      source_property="leadTeams",
      target="Team",
      target_property="leads",
      cardinality=@core.Cardinality::ManyToMany,
      match_exp=@core.BoolExp::atom(
        "role",
        @core.MatchOp::eq(Json::string("lead")),
      ),
    )
    let g_nodes = global_states.map(fn(s) { @core.StateNodeSpec::new(s) })
    let g_trs = global_transfers.map(fn(t) {
      @core.StateTransferSpec::new(
        current=t.0,
        next=t.1,
        trigger_record="ModeSignal",
        trigger_mutation=@core.MutationEventKind::Create,
        trigger_match=Some(
          @core.BoolExp::atom("action", @core.MatchOp::eq(Json::string(t.2))),
        ),
        target_id_path="id",
      )
    })
    let mode_dict = @core.RealDictionary::new(
      "appMode",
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
    let banner_dict = @core.RealDictionary::new(
      "modeBanner",
      @core.ScalarType::String,
      computation=Some(
        @core.ComputationSpec::RealDictionary({
          dictionary_name: "modeBanner",
          data_deps: [
            @core.DataDepSpec::new(
              "mode",
              @core.DataDepKind::DictionaryDep(dictionary_name="appMode"),
            ),
          ],
          callback_name: "compute_mode_banner",
        }),
      ),
    )
    let lead_cnt = @core.RealDictionary::new(
      "leadCount",
      @core.ScalarType::Int,
      computation=Some(
        @core.ComputationSpec::Count({
          record_name: "LeadMembership",
          property_name: None,
          attribute_query: [],
          match_exp: None,
          callback_name: None,
        }),
      ),
    )
    @core.Schema::new(
      entities=[member_ent, team_ent, mem_sig, mode_sig],
      relations=[mem_rel, lead_rel],
      dictionaries=[mode_dict, banner_dict, lead_cnt],
    )
  }
  let make_banner_cbs = fn() {
    let cbs = @computations.ComputationCallbacks::new()
    cbs.register_dictionary_compute("compute_mode_banner", fn(_ctx, deps) {
      let cur = match deps.get_value("mode") {
        Some(@driver.SqlValue::Text(s)) => s
        _ => "none"
      }
      @driver.SqlValue::Text("banner:" + cur)
    })
    cbs
  }

  let s_rg_v1 = build_rel_global_sm_schema(
    ["member", "legacy_lead", "lead"],
    [("member", "legacy_lead", "promote_old"), ("member", "lead", "promote")],
    ["v1_beta", "prod"],
    "v1_beta",
    [("v1_beta", "prod", "go_prod")],
  )
  let c_rg1 = @runtime.Controller::new(s_rg_v1, driver, clock~)
  @computations.register_builtin_computations_on_controller(
    c_rg1,
    callbacks=Some(make_banner_cbs()),
  )
  let _ = engine.setup(c_rg1, options=SetupMigrationOptions::install())
  let m1 = c_rg1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Member", Map([("name", @driver.SqlValue::Text("Alice"))]))
  let tm1 = c_rg1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Team", Map([("name", @driver.SqlValue::Text("Core"))]))
  let link1 = c_rg1
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "Membership",
      m1.id().unwrap_or(""),
      tm1.id().unwrap_or(""),
    )
  let _ = c_rg1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "MemSignal",
      Map([
        ("link_id", @driver.SqlValue::Text(link1.id().unwrap_or(""))),
        ("action", @driver.SqlValue::Text("promote_old")),
      ]),
    )
  assert_eq(
    c_rg1.get_global_value("leadCount"),
    Some(@driver.SqlValue::Int(0L)),
  )
  assert_eq(
    c_rg1.get_global_value("modeBanner"),
    Some(@driver.SqlValue::Text("banner:v1_beta")),
  )

  // v2 removes legacy_lead & v1_beta; approve BOTH as StateOnly + StateGraphMapping (NO EventRebuildHandler!)
  let s_rg_v2 = build_rel_global_sm_schema(
    ["member", "lead"],
    [("member", "lead", "promote")],
    ["prod", "maintenance"],
    "prod",
    [("prod", "maintenance", "maint")],
  )
  let c_rg2 = @runtime.Controller::new(s_rg_v2, driver, clock~)
  @computations.register_builtin_computations_on_controller(
    c_rg2,
    callbacks=Some(make_banner_cbs()),
  )
  let diff_rg = engine.generate_migration_diff(c_rg2)
  let rg_overrides : Map[String, ComputationDecisionKind] = Map([
    ("Membership.role", ComputationDecisionKind::StateOnly),
    ("global:appMode", ComputationDecisionKind::StateOnly),
  ])
  let rg_maps : Map[String, Map[String, String?]] = Map([
    ("Membership.role", Map([("legacy_lead", Some("lead"))])),
    ("global:appMode", Map([("v1_beta", Some("prod"))])),
  ])
  let appr_rg = approve_migration_diff(
    diff_rg,
    sm_test_build_decisions(
      diff_rg,
      comp_overrides=rg_overrides,
      state_mappings=rg_maps,
    ),
  )
  let _ = engine.migrate(
    c_rg2,
    options=MigrationOptions::new(approved_diff=Some(appr_rg)),
  )
  assert_eq(
    c_rg2.get_global_value("leadCount"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    c_rg2.get_global_value("modeBanner"),
    Some(@driver.SqlValue::Text("banner:prod")),
  )

  // Pure StateOnly (WITHOUT StateGraphMapping): add new state & transfer only ->
  // MUST NOT trigger downstream global:leadCount or global:modeBanner rebuilds!
  let s_rg_v3 = build_rel_global_sm_schema(
    ["member", "lead", "super_lead"],
    [("member", "lead", "promote"), ("lead", "super_lead", "elevate")],
    ["prod", "maintenance", "drain"],
    "prod",
    [("prod", "maintenance", "maint"), ("maintenance", "drain", "drain")],
  )
  let c_rg3 = @runtime.Controller::new(s_rg_v3, driver, clock~)
  @computations.register_builtin_computations_on_controller(
    c_rg3,
    callbacks=Some(make_banner_cbs()),
  )
  let diff_rg3 = engine.generate_migration_diff(c_rg3)
  let appr_rg3 = approve_migration_diff(
    diff_rg3,
    sm_test_build_decisions(diff_rg3, comp_overrides=rg_overrides),
  )
  let dry_rg3 = engine.migrate(
    c_rg3,
    options=MigrationOptions::new(approved_diff=Some(appr_rg3), dry_run=true),
  )
  for item in dry_rg3.rebuild_plan {
    assert_true(item.data_context != "global:leadCount")
    assert_true(item.data_context != "global:modeBanner")
  }
}

///|
priv struct SimSpyHook {
  mut before_commit_calls : Int32
  mut after_commit_calls : Int32
}

///|
impl @runtime.RuntimeHook for SimSpyHook with fn on_setup(
  _self,
  _storage,
  _driver,
) {
  ()
}

///|
impl @runtime.RuntimeHook for SimSpyHook with fn before_commit(
  self,
  _tx,
  _events,
) {
  self.before_commit_calls = self.before_commit_calls + 1
}

///|
impl @runtime.RuntimeHook for SimSpyHook with fn after_commit(
  self,
  _interaction,
  _events,
) {
  self.after_commit_calls = self.after_commit_calls + 1
}

///|
impl @runtime.RuntimeHook for SimSpyHook with fn on_async_scheduled(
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
  let build_chain_schema = fn(add_extra_table : Bool) -> @core.Schema raise {
    let order = @core.Entity::new("Order", properties=[
      @core.Property::string("code"),
      @core.Property::int("amount"),
    ])
    let bonus = @core.Entity::new(
      "Bonus",
      properties=[@core.Property::string("tag"), @core.Property::int("pts")],
      computation=Some(
        @core.ComputationSpec::Transform({
          track: @core.TransformTrack::DataTrack(record_name="Order", attribute_query=[
            "code", "amount",
          ]),
          callback_name: "order_to_bonus",
          async_config: None,
        }),
      ),
    )
    let high_bonus = @core.Entity::filtered(
      "HighBonus",
      base_entity="Bonus",
      match_exp=@core.BoolExp::atom(
        "pts",
        @core.MatchOp::gte(Json::number(50.0)),
      ),
    )
    let vip_reward = @core.Entity::new(
      "VipReward",
      properties=[@core.Property::string("label")],
      computation=Some(
        @core.ComputationSpec::Transform({
          track: @core.TransformTrack::DataTrack(record_name="HighBonus", attribute_query=[
            "tag", "pts",
          ]),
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

  let engine_ch_v1 = MigrationEngine::new(
    function_versions=Map([("entity:Bonus", "v1"), ("entity:VipReward", "v1")]),
  )
  let c_ch1 = @runtime.Controller::new(
    build_chain_schema(false),
    driver,
    clock~,
  )
  @computations.register_builtin_computations_on_controller(
    c_ch1,
    callbacks=Some(cbs_ch_v1),
  )
  let _ = engine_ch_v1.setup(c_ch1, options=SetupMigrationOptions::install())
  let _ = c_ch1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Order",
      Map([
        ("code", @driver.SqlValue::Text("O1")),
        ("amount", @driver.SqlValue::Int(100L)),
      ]),
    )
  let _ = c_ch1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Order",
      Map([
        ("code", @driver.SqlValue::Text("O2")),
        ("amount", @driver.SqlValue::Int(60L)),
      ]),
    )
  let _ = c_ch1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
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
  let engine_ch_v2 = MigrationEngine::new(
    function_versions=Map([("entity:Bonus", "v2"), ("entity:VipReward", "v1")]),
  )
  let c_ch2 = @runtime.Controller::new(build_chain_schema(true), driver, clock~)
  @computations.register_builtin_computations_on_controller(
    c_ch2,
    callbacks=Some(cbs_ch_v2),
  )
  let spy_hook : SimSpyHook = { before_commit_calls: 0, after_commit_calls: 0, }
  c_ch2.register_hook(spy_hook)

  let diff_ch = engine_ch_v2.generate_migration_diff(c_ch2)

  // Verify simulation rollback left ZERO DDL/DML/side-effect residue!
  assert_eq(spy_hook.before_commit_calls, 0)
  assert_eq(spy_hook.after_commit_calls, 0)
  let cat_after_sim = introspect_database_catalog(driver)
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
      MigrationDecisionRequirement::DestructiveScope(
        data_context="entity:Bonus",
        record_name=Some("Bonus"),
        ids~,
        ..
      ) => {
        assert_eq(ids, [b3_id])
        saw_bonus_scope = true
      }
      MigrationDecisionRequirement::DestructiveScope(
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
      MigrationDecision::DestructiveScope(data_context="entity:VipReward", ..) =>
        false
      _ => true
    }
  })
  let mut rejected_missing_vip = false
  try {
    let _ = engine_ch_v2.migrate(
      c_ch2,
      options=MigrationOptions::new(
        approved_diff=Some(approve_migration_diff(diff_ch, ch_missing_vip)),
      ),
    )
  } catch {
    MigrationError::DestructiveComputedOutput(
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
  let appr_ch = approve_migration_diff(
    diff_ch,
    sm_test_build_decisions(diff_ch),
  )
  let plan_ch = engine_ch_v2.migrate(
    c_ch2,
    options=MigrationOptions::new(approved_diff=Some(appr_ch)),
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
  let _ = engine_ch_v2.setup(twin_ch, options=SetupMigrationOptions::install())
  for pair in [("O1", 100L), ("O2", 60L), ("O3", 20L)] {
    let _ = twin_ch
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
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
    c_ch2
    .find_records("VipReward")
    .map(fn(r) { r.get("label").bind(@driver.SqlValue::as_text).unwrap_or("") }),
    twin_ch
    .find_records("VipReward")
    .map(fn(r) { r.get("label").bind(@driver.SqlValue::as_text).unwrap_or("") }),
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
  let engine = MigrationEngine::new()
  let c_r1 = @runtime.Controller::new(s_rel_v1, driver, clock~)
  @computations.register_builtin_computations_on_controller(c_r1)
  let _ = engine.setup(c_r1, options=SetupMigrationOptions::install())

  let p_arch = c_r1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Project",
      Map([
        ("name", @driver.SqlValue::Text("Old")),
        ("state", @driver.SqlValue::Text("archived")),
      ]),
    )
  let p_live = c_r1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Project",
      Map([
        ("name", @driver.SqlValue::Text("Active")),
        ("state", @driver.SqlValue::Text("active")),
      ]),
    )
  let p_arch_id = p_arch.id().unwrap_or("")
  let p_live_id = p_live.id().unwrap_or("")
  let t1 = c_r1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Task", Map([("title", @driver.SqlValue::Text("T1"))]))
  let t2 = c_r1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Task", Map([("title", @driver.SqlValue::Text("T2"))]))
  let t3 = c_r1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Task", Map([("title", @driver.SqlValue::Text("T3"))]))
  let _ = c_r1
    .test_writer(@test_support.TestCap::mint())
    .create_relation("ProjectTask", p_arch_id, t1.id().unwrap_or(""))
  let _ = c_r1
    .test_writer(@test_support.TestCap::mint())
    .create_relation("ProjectTask", p_arch_id, t2.id().unwrap_or(""))
  let _ = c_r1
    .test_writer(@test_support.TestCap::mint())
    .create_relation("ProjectTask", p_live_id, t3.id().unwrap_or(""))
  let m1 = c_r1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Member", Map([("handle", @driver.SqlValue::Text("alice"))]))
  let m2 = c_r1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Member", Map([("handle", @driver.SqlValue::Text("bob"))]))
  let link_exp = c_r1
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "Membership",
      p_live_id,
      m1.id().unwrap_or(""),
      properties=Map([("expired", @driver.SqlValue::Bool(true))]),
    )
  let link_act = c_r1
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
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
          track: @core.TransformTrack::DataTrack(record_name="Project", attribute_query=[
            "state",
          ]),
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
            track: @core.TransformTrack::DataTrack(record_name="Membership", attribute_query=[
              "expired",
            ]),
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
      MigrationDecisionRequirement::DestructiveScope(
        data_context="Project._isDeleted_",
        record_name=Some("Project"),
        ids~,
        ..
      ) => {
        // Must ONLY contain p_arch_id (NOT p_live_id, NOT reliant Task IDs!)
        assert_eq(ids, [p_arch_id])
        saw_proj_exact = true
      }
      MigrationDecisionRequirement::DestructiveScope(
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

  let appr_r2 = approve_migration_diff(
    diff_r2,
    sm_test_build_decisions(diff_r2),
  )
  let _ = engine.migrate(
    c_r2,
    options=MigrationOptions::new(approved_diff=Some(appr_r2)),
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
  let _ = engine.setup(c_m1, options=SetupMigrationOptions::install())
  for lbl in ["keep-1", "gone-1", "keep-2", "gone-2"] {
    let _ = c_m1
      .test_writer(@test_support.TestCap::mint())
      .create_fact("MirrorSrc", Map([("label", @driver.SqlValue::Text(lbl))]))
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
            track: @core.TransformTrack::DataTrack(record_name="Mirror", attribute_query=[
              "label",
            ]),
            callback_name: "mirror_is_gone",
            async_config: None,
          }),
        ),
      ),
    ],
    computation=Some(
      @core.ComputationSpec::Transform({
        track: @core.TransformTrack::DataTrack(record_name="MirrorSrc", attribute_query=[
          "label",
        ]),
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
      MigrationDecisionRequirement::DestructiveScope(..) =>
        fail("newly created Mirror host must not require DestructiveScope")
      _ => ()
    }
  }
  let appr_m2 = approve_migration_diff(
    diff_m2,
    sm_test_build_decisions(diff_m2),
  )
  let dry_m2 = engine.migrate(
    c_m2,
    options=MigrationOptions::new(approved_diff=Some(appr_m2), dry_run=true),
  )
  assert_eq(dry_m2.deletion_scope.length(), 0)
  let _ = engine.migrate(
    c_m2,
    options=MigrationOptions::new(approved_diff=Some(appr_m2)),
  )
  let mirror_labels = c_m2
    .find_records("Mirror")
    .map(fn(r) { r.get("label").bind(@driver.SqlValue::as_text).unwrap_or("") })
  mirror_labels.sort()
  assert_eq(mirror_labels, ["keep-1", "keep-2"])
  // Post-migration live write: gone-3 mirrored and hard-deleted immediately; keep-3 retained!
  let _ = c_m2
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "MirrorSrc",
      Map([("label", @driver.SqlValue::Text("gone-3"))]),
    )
  let _ = c_m2
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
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
          track: @core.TransformTrack::DataTrack(record_name="MirrorSrc", attribute_query=[
            "label",
          ]),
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
    MigrationDecision::Computation(
      id="MirrorSrc._isDeleted_",
      data_context="MirrorSrc._isDeleted_",
      decision=ComputationDecisionKind::StateOnly,
      reason="keep existing rows",
    ),
    MigrationDecision::DestructiveScope(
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
      options=MigrationOptions::new(
        approved_diff=Some(approve_migration_diff(diff_m3, so_non_empty)),
      ),
    )
  } catch {
    MigrationError::DestructiveComputedOutput(..) =>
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
    MigrationDecision::Computation(
      id="MirrorSrc._isDeleted_",
      data_context="MirrorSrc._isDeleted_",
      decision=ComputationDecisionKind::StateOnly,
      reason="keep existing rows",
    ),
    MigrationDecision::DestructiveScope(
      data_context="MirrorSrc._isDeleted_",
      record_name=Some("MirrorSrc"),
      ids=[],
      reason="empty leftover scope",
    ),
  ]
  let dry_so_empty = engine.migrate(
    c_m3,
    options=MigrationOptions::new(
      approved_diff=Some(approve_migration_diff(diff_m3, so_empty)),
      dry_run=true,
    ),
  )
  assert_eq(dry_so_empty.deletion_scope.length(), 0)

  // StateOnly with NO DestructiveScope decision succeeds and deletes 0 rows!
  let so_none = [
    MigrationDecision::Computation(
      id="MirrorSrc._isDeleted_",
      data_context="MirrorSrc._isDeleted_",
      decision=ComputationDecisionKind::StateOnly,
      reason="keep existing rows",
    ),
  ]
  let _ = engine.migrate(
    c_m3,
    options=MigrationOptions::new(
      approved_diff=Some(approve_migration_diff(diff_m3, so_none)),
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
  let _ = engine.setup(c_g1, options=SetupMigrationOptions::install())
  let ga = c_g1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "GuardHost",
      Map([("name", @driver.SqlValue::Text("stored-a"))]),
    )
  let gb = c_g1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "GuardHost",
      Map([("name", @driver.SqlValue::Text("stored-b"))]),
    )
  let ga_id = ga.id().unwrap_or("")
  let gb_id = gb.id().unwrap_or("")
  let g1_hash = load_migration_manifest(driver).unwrap().model_hash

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

  let det_handlers = MigrationHandlers::new(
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
  let appr_g2_empty = approve_migration_diff(
    diff_g2,
    sm_test_build_decisions(diff_g2, event_handler_ref="mark_stored_a"),
  )
  let mut rejected_g2_empty = false
  try {
    let _ = engine.migrate(
      c_g2,
      options=MigrationOptions::new(
        approved_diff=Some(appr_g2_empty),
        handlers=det_handlers,
      ),
    )
  } catch {
    MigrationError::DestructiveComputedOutput(missing_ids~, ..) => {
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
  let appr_g2_exact = approve_migration_diff(
    diff_g2,
    sm_test_build_decisions(diff_g2, event_handler_ref="toctou_handler").map(fn(
      d,
    ) {
      match d {
        MigrationDecision::DestructiveScope(
          data_context~,
          record_name~,
          reason~,
          ..
        ) =>
          MigrationDecision::DestructiveScope(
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
  let toctou_handlers = MigrationHandlers::new(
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
      options=MigrationOptions::new(
        approved_diff=Some(appr_g2_exact),
        handlers=toctou_handlers,
      ),
    )
  } catch {
    MigrationError::DestructiveComputedOutput(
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
  assert_eq(load_migration_manifest(driver).unwrap().model_hash, g1_hash)

  // (4c-2) Bidirectional execution-time TOCTOU (`missing_ids`):
  //        Simulation deletes BOTH `[ga_id, gb_id]` (matching approval `[ga_id, gb_id]`),
  //        then real execution deletes ONLY `ga_id` -> `assert_executed_deletions_approved`
  //        MUST raise `DestructiveComputedOutput` with `missing_ids == [gb_id]`, `unexpected_ids == []`
  //        and roll back the ENTIRE transaction!
  let both_g_ids = [ga_id, gb_id]
  both_g_ids.sort()
  let appr_g2_both = approve_migration_diff(
    diff_g2,
    sm_test_build_decisions(diff_g2, event_handler_ref="toctou_shrink").map(fn(
      d,
    ) {
      match d {
        MigrationDecision::DestructiveScope(
          data_context~,
          record_name~,
          reason~,
          ..
        ) =>
          MigrationDecision::DestructiveScope(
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
  let toctou_shrink_handlers = MigrationHandlers::new(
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
      options=MigrationOptions::new(
        approved_diff=Some(appr_g2_both),
        handlers=toctou_shrink_handlers,
      ),
    )
  } catch {
    MigrationError::DestructiveComputedOutput(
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
  assert_eq(load_migration_manifest(driver).unwrap().model_hash, g1_hash)

  // (4d) Exact approval with deterministic handler commits cleanly!
  let appr_g2_det = approve_migration_diff(
    diff_g2,
    sm_test_build_decisions(diff_g2, event_handler_ref="mark_stored_a").map(fn(
      d,
    ) {
      match d {
        MigrationDecision::DestructiveScope(
          data_context~,
          record_name~,
          reason~,
          ..
        ) =>
          MigrationDecision::DestructiveScope(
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
    options=MigrationOptions::new(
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
  let _ = engine.setup(c_tk1, options=SetupMigrationOptions::install())
  let s1 = c_tk1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("TkSrc", Map([("code", @driver.SqlValue::Text("A"))]))
  let s2 = c_tk1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("TkSrc", Map([("code", @driver.SqlValue::Text("B"))]))
  let tg1 = c_tk1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("TkTag", Map([("tag", @driver.SqlValue::Text("primary"))]))
  let old_sum1 = c_tk1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("TkSum", Map([("label", @driver.SqlValue::Text("legacy-1"))]))
  let old_sum2 = c_tk1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("TkSum", Map([("label", @driver.SqlValue::Text("legacy-2"))]))
  let old_link1 = c_tk1
    .test_writer(@test_support.TestCap::mint())
    .create_relation("TkLink", s1.id().unwrap_or(""), tg1.id().unwrap_or(""))
  let old_sum_ids = [old_sum1.id().unwrap_or(""), old_sum2.id().unwrap_or("")]
  old_sum_ids.sort()
  let old_link_id = old_link1.id().unwrap_or("")
  let tg1_id = tg1.id().unwrap_or("")

  let tk_ent_v2 = @core.Entity::new(
    "TkSum",
    properties=[@core.Property::string("label")],
    computation=Some(
      @core.ComputationSpec::Transform({
        track: @core.TransformTrack::DataTrack(record_name="TkSrc", attribute_query=[
          "code",
        ]),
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
        track: @core.TransformTrack::DataTrack(record_name="TkSrc", attribute_query=[
          "code",
        ]),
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
    [
      @computations.TransformRowOutput::relation(
        source_id=sid,
        target_id=tg1_id,
      ),
    ]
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
      MigrationDecisionRequirement::DestructiveScope(
        data_context="entity:TkSum",
        ids~,
        ..
      ) => {
        assert_eq(ids, old_sum_ids)
        saw_tk_ent = true
      }
      MigrationDecisionRequirement::DestructiveScope(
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
      MigrationDecision::DestructiveScope(
        data_context="entity:TkSum",
        record_name~,
        reason~,
        ..
      ) =>
        MigrationDecision::DestructiveScope(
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
      options=MigrationOptions::new(
        approved_diff=Some(approve_migration_diff(diff_tk, bad_tk_decs)),
      ),
    )
  } catch {
    MigrationError::DestructiveComputedOutput(data_context="entity:TkSum", ..) =>
      rejected_tk_wrong = true
    err =>
      fail(
        "expected DestructiveComputedOutput for partial takeover IDs, got: " +
        err.message(),
      )
  }
  assert_true(rejected_tk_wrong)
  assert_eq(c_tk1.find_records("TkSum").length(), 2)

  // Approve exact takeover scopes -> discards legacy rows/links and rebuilds from TkSrc!
  let appr_tk = approve_migration_diff(
    diff_tk,
    sm_test_build_decisions(diff_tk),
  )
  let _ = engine.migrate(
    c_tk2,
    options=MigrationOptions::new(approved_diff=Some(appr_tk)),
  )
  let new_sum_labels = c_tk2
    .find_records("TkSum")
    .map(fn(r) { r.get("label").bind(@driver.SqlValue::as_text).unwrap_or("") })
  new_sum_labels.sort()
  assert_eq(new_sum_labels, ["derived-A", "derived-B"])
  let new_links = c_tk2.find_relations("TkLink")
  assert_eq(new_links.length(), 2)
  ignore(s2)

  // Regression suite for transitive reliance cascade deletion scope
  run_c2_e4_def_c7_01_regressions(driver)
  // Structural regression suite for star-reliance dependency closure
  run_c2_e4_def_c8_02_regressions(driver)
  // Regression suite for MergedEntity / MergedRelation sibling isolation
  run_c2_e4_def_c10_01_regressions(driver)
}

///|
async fn run_c2_e4_def_c7_01_regressions(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let clock = @runtime.ManualClock::new(initial_ms=1700000300000L)
  let engine = MigrationEngine::new()

  // =========================================================================
  // Reliance case (a1): Entity Transform shrink -> `is_target_reliance` ChildEnt
  //   -> FilteredEntity(ActiveChildEnt) -> Count(ActiveChildEnt)
  //   (must converge to 1, NOT stale 2!)
  // =========================================================================
  sm_reset_driver_tables(driver)
  let build_rel_view_schema = fn(cb_name : String) -> @core.Schema raise {
    let src_ent = @core.Entity::new("RelSrc", properties=[
      @core.Property::string("code"),
    ])
    let parent_ent = @core.Entity::new(
      "RelParent",
      properties=[@core.Property::string("code")],
      computation=Some(
        @core.ComputationSpec::Transform({
          track: @core.TransformTrack::DataTrack(record_name="RelSrc", attribute_query=[
            "code",
          ]),
          callback_name: cb_name,
          async_config: None,
        }),
      ),
    )
    let child_ent = @core.Entity::new("RelChild", properties=[
      @core.Property::boolean("active"),
    ])
    let active_child = @core.Entity::filtered(
      "ActiveRelChild",
      base_entity="RelChild",
      match_exp=@core.BoolExp::atom(
        "active",
        @core.MatchOp::eq(Json::boolean(true)),
      ),
    )
    let pc_rel = @core.Relation::new(
      name=Some("RelParentChild"),
      source="RelParent",
      source_property="children",
      target="RelChild",
      target_property="parent",
      cardinality=@core.Cardinality::OneToMany,
      is_target_reliance=true,
    )
    let active_cnt = @core.RealDictionary::new(
      "activeRelChildCount",
      @core.ScalarType::Int,
      computation=Some(
        @core.ComputationSpec::Count({
          record_name: "ActiveRelChild",
          property_name: None,
          attribute_query: [],
          match_exp: None,
          callback_name: None,
        }),
      ),
    )
    @core.Schema::new(
      entities=[src_ent, parent_ent, child_ent, active_child],
      relations=[pc_rel],
      dictionaries=[active_cnt],
    )
  }
  let make_rel_view_cbs = fn() {
    let cbs = @computations.ComputationCallbacks::new()
    cbs.register_transform_data("rel_parent_all", fn(_ctx, rec) {
      let code = rec.get("code").bind(@driver.SqlValue::as_text).unwrap_or("")
      [
        @computations.TransformRowOutput::entity(
          Map([("code", @driver.SqlValue::Text(code))]),
        ),
      ]
    })
    cbs.register_transform_data("rel_parent_keep", fn(_ctx, rec) {
      let code = rec.get("code").bind(@driver.SqlValue::as_text).unwrap_or("")
      if code == "keep" {
        [
          @computations.TransformRowOutput::entity(
            Map([("code", @driver.SqlValue::Text(code))]),
          ),
        ]
      } else {
        []
      }
    })
    cbs
  }

  let c_rv1 = @runtime.Controller::new(
    build_rel_view_schema("rel_parent_all"),
    driver,
    clock~,
  )
  @computations.register_builtin_computations_on_controller(
    c_rv1,
    callbacks=Some(make_rel_view_cbs()),
  )
  let _ = engine.setup(c_rv1, options=SetupMigrationOptions::install())
  let _ = c_rv1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("RelSrc", Map([("code", @driver.SqlValue::Text("keep"))]))
  let _ = c_rv1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("RelSrc", Map([("code", @driver.SqlValue::Text("drop"))]))
  let parents_rv1 = c_rv1.find_records("RelParent")
  assert_eq(parents_rv1.length(), 2)
  let mut drop_parent_id = ""
  for p in parents_rv1 {
    let pid = p.id().unwrap_or("")
    let code = p.get("code").bind(@driver.SqlValue::as_text).unwrap_or("")
    if code == "drop" {
      drop_parent_id = pid
    }
    let ch = c_rv1
      .test_writer(@test_support.TestCap::mint())
      .create_fact("RelChild", Map([("active", @driver.SqlValue::Bool(true))]))
    let _ = c_rv1
      .test_writer(@test_support.TestCap::mint())
      .create_relation("RelParentChild", pid, ch.id().unwrap_or(""))
  }
  assert_eq(
    c_rv1.get_global_value("activeRelChildCount"),
    Some(@driver.SqlValue::Int(2L)),
  )

  let s_rv2 = build_rel_view_schema("rel_parent_keep")
  let c_rv2 = @runtime.Controller::new(s_rv2, driver, clock~)
  @computations.register_builtin_computations_on_controller(
    c_rv2,
    callbacks=Some(make_rel_view_cbs()),
  )
  let diff_rv = engine.generate_migration_diff(c_rv2)
  let mut saw_rv_drop = false
  for req in diff_rv.required_decisions {
    match req {
      MigrationDecisionRequirement::DestructiveScope(
        data_context="entity:RelParent",
        record_name=Some("RelParent"),
        ids~,
        ..
      ) => {
        assert_eq(ids, [drop_parent_id])
        saw_rv_drop = true
      }
      _ => ()
    }
  }
  assert_true(saw_rv_drop)
  let appr_rv = approve_migration_diff(
    diff_rv,
    sm_test_build_decisions(diff_rv),
  )
  let _ = engine.migrate(
    c_rv2,
    options=MigrationOptions::new(approved_diff=Some(appr_rv)),
  )
  assert_eq(c_rv2.find_records("RelParent").length(), 1)
  assert_eq(c_rv2.find_records("RelChild").length(), 1)
  assert_eq(c_rv2.find_records("ActiveRelChild").length(), 1)
  assert_eq(
    c_rv2.get_global_value("activeRelChildCount"),
    Some(@driver.SqlValue::Int(1L)),
  )

  // =========================================================================
  // Reliance case (a2): `_isDeleted_` hard deletion -> `is_target_reliance` Child
  //   -> FilteredEntity(ActiveDelChild) -> Count(ActiveDelChild)
  // =========================================================================
  sm_reset_driver_tables(driver)
  let build_hard_del_rel_schema = fn(with_del : Bool) -> @core.Schema raise {
    let p_props : Array[@core.Property] = [@core.Property::string("code")]
    if with_del {
      p_props.push(
        @core.Property::boolean(
          @core.hard_deletion_property_name,
          nullable=true,
          computation=Some(
            @core.ComputationSpec::Transform({
              track: @core.TransformTrack::DataTrack(record_name="HdParent", attribute_query=[
                "code",
              ]),
              callback_name: "drop_parent_del",
              async_config: None,
            }),
          ),
        ),
      )
    }
    let parent_ent = @core.Entity::new("HdParent", properties=p_props)
    let child_ent = @core.Entity::new("HdChild", properties=[
      @core.Property::boolean("active"),
    ])
    let active_child = @core.Entity::filtered(
      "ActiveHdChild",
      base_entity="HdChild",
      match_exp=@core.BoolExp::atom(
        "active",
        @core.MatchOp::eq(Json::boolean(true)),
      ),
    )
    let rel = @core.Relation::new(
      name=Some("HdParentChild"),
      source="HdParent",
      source_property="children",
      target="HdChild",
      target_property="parent",
      cardinality=@core.Cardinality::OneToMany,
      is_target_reliance=true,
    )
    let cnt = @core.RealDictionary::new(
      "activeHdChildCount",
      @core.ScalarType::Int,
      computation=Some(
        @core.ComputationSpec::Count({
          record_name: "ActiveHdChild",
          property_name: None,
          attribute_query: [],
          match_exp: None,
          callback_name: None,
        }),
      ),
    )
    @core.Schema::new(
      entities=[parent_ent, child_ent, active_child],
      relations=[rel],
      dictionaries=[cnt],
    )
  }
  let make_hd_cbs = fn() {
    let cbs = @computations.ComputationCallbacks::new()
    cbs.register_transform_property("drop_parent_del", fn(_ctx, rec_opt) {
      let code = match rec_opt {
        Some(r) => r.get("code").bind(@driver.SqlValue::as_text).unwrap_or("")
        None => ""
      }
      Some(@driver.SqlValue::Bool(code == "drop"))
    })
    cbs
  }

  let c_hd1 = @runtime.Controller::new(
    build_hard_del_rel_schema(false),
    driver,
    clock~,
  )
  @computations.register_builtin_computations_on_controller(c_hd1)
  let _ = engine.setup(c_hd1, options=SetupMigrationOptions::install())
  let hp_keep = c_hd1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("HdParent", Map([("code", @driver.SqlValue::Text("keep"))]))
  let hp_drop = c_hd1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("HdParent", Map([("code", @driver.SqlValue::Text("drop"))]))
  let hp_drop_id = hp_drop.id().unwrap_or("")
  let hc1 = c_hd1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("HdChild", Map([("active", @driver.SqlValue::Bool(true))]))
  let hc2 = c_hd1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("HdChild", Map([("active", @driver.SqlValue::Bool(true))]))
  let _ = c_hd1
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "HdParentChild",
      hp_keep.id().unwrap_or(""),
      hc1.id().unwrap_or(""),
    )
  let _ = c_hd1
    .test_writer(@test_support.TestCap::mint())
    .create_relation("HdParentChild", hp_drop_id, hc2.id().unwrap_or(""))
  assert_eq(
    c_hd1.get_global_value("activeHdChildCount"),
    Some(@driver.SqlValue::Int(2L)),
  )

  let c_hd2 = @runtime.Controller::new(
    build_hard_del_rel_schema(true),
    driver,
    clock~,
  )
  @computations.register_builtin_computations_on_controller(
    c_hd2,
    callbacks=Some(make_hd_cbs()),
  )
  let diff_hd = engine.generate_migration_diff(c_hd2)
  let mut saw_hd_scope = false
  for req in diff_hd.required_decisions {
    match req {
      MigrationDecisionRequirement::DestructiveScope(
        data_context="HdParent._isDeleted_",
        record_name=Some("HdParent"),
        ids~,
        ..
      ) => {
        assert_eq(ids, [hp_drop_id])
        saw_hd_scope = true
      }
      _ => ()
    }
  }
  assert_true(saw_hd_scope)
  let appr_hd = approve_migration_diff(
    diff_hd,
    sm_test_build_decisions(diff_hd),
  )
  let _ = engine.migrate(
    c_hd2,
    options=MigrationOptions::new(approved_diff=Some(appr_hd)),
  )
  assert_eq(c_hd2.find_records("HdParent").length(), 1)
  assert_eq(c_hd2.find_records("HdChild").length(), 1)
  assert_eq(c_hd2.find_records("ActiveHdChild").length(), 1)
  assert_eq(
    c_hd2.get_global_value("activeHdChildCount"),
    Some(@driver.SqlValue::Int(1L)),
  )

  // =========================================================================
  // Reliance case (b): Reversed declaration order transitive reliance chain:
  //   Root1d -> Mid1d -> ZParent1d(rank 3) -> is_target_reliance Child1d
  //   -> AChildMirror1d(orig rank 0) -> aMirror1dCount(orig rank 2)
  //   Verifies BOTH simulation & execution preserve strict topological order
  //   ZParent1d -> AChildMirror1d -> aMirror1dCount regardless of orig_rank!
  // =========================================================================
  sm_reset_driver_tables(driver)
  let build_rev_chain_schema = fn(parent_cb : String) -> @core.Schema raise {
    let child_1d = @core.Entity::new("Child1d", properties=[
      @core.Property::string("tag"),
    ])
    // Declared FIRST alphabetically -> orig_rank 0 in ComputationSourceMap
    let mirror_1d = @core.Entity::new(
      "AChildMirror1d",
      properties=[@core.Property::string("tag")],
      computation=Some(
        @core.ComputationSpec::Transform({
          track: @core.TransformTrack::DataTrack(record_name="Child1d", attribute_query=[
            "tag",
          ]),
          callback_name: "mirror_child_1d",
          async_config: None,
        }),
      ),
    )
    let root_1d = @core.Entity::new("Root1d", properties=[
      @core.Property::string("code"),
    ])
    let mid_1d = @core.Entity::new(
      "Mid1d",
      properties=[@core.Property::string("code")],
      computation=Some(
        @core.ComputationSpec::Transform({
          track: @core.TransformTrack::DataTrack(record_name="Root1d", attribute_query=[
            "code",
          ]),
          callback_name: "root_to_mid_1d",
          async_config: None,
        }),
      ),
    )
    // Higher orig_rank (depends on Mid1d <- Root1d) than BOTH AChildMirror1d & aMirror1dCount!
    let zparent_1d = @core.Entity::new(
      "ZParent1d",
      properties=[@core.Property::string("code")],
      computation=Some(
        @core.ComputationSpec::Transform({
          track: @core.TransformTrack::DataTrack(record_name="Mid1d", attribute_query=[
            "code",
          ]),
          callback_name: parent_cb,
          async_config: None,
        }),
      ),
    )
    let rel_1d = @core.Relation::new(
      name=Some("ZParentChild1d"),
      source="ZParent1d",
      source_property="children",
      target="Child1d",
      target_property="parent",
      cardinality=@core.Cardinality::OneToMany,
      is_target_reliance=true,
    )
    let mirror_cnt = @core.RealDictionary::new(
      "aMirror1dCount",
      @core.ScalarType::Int,
      computation=Some(
        @core.ComputationSpec::Count({
          record_name: "AChildMirror1d",
          property_name: None,
          attribute_query: [],
          match_exp: None,
          callback_name: None,
        }),
      ),
    )
    @core.Schema::new(
      entities=[child_1d, mirror_1d, root_1d, mid_1d, zparent_1d],
      relations=[rel_1d],
      dictionaries=[mirror_cnt],
    )
  }
  let make_rev_chain_cbs = fn() {
    let cbs = @computations.ComputationCallbacks::new()
    cbs.register_transform_data("mirror_child_1d", fn(_ctx, rec) {
      let tag = rec.get("tag").bind(@driver.SqlValue::as_text).unwrap_or("")
      [
        @computations.TransformRowOutput::entity(
          Map([("tag", @driver.SqlValue::Text("m:" + tag))]),
        ),
      ]
    })
    cbs.register_transform_data("root_to_mid_1d", fn(_ctx, rec) {
      let code = rec.get("code").bind(@driver.SqlValue::as_text).unwrap_or("")
      [
        @computations.TransformRowOutput::entity(
          Map([("code", @driver.SqlValue::Text(code))]),
        ),
      ]
    })
    cbs.register_transform_data("mid_to_zparent_all", fn(_ctx, rec) {
      let code = rec.get("code").bind(@driver.SqlValue::as_text).unwrap_or("")
      [
        @computations.TransformRowOutput::entity(
          Map([("code", @driver.SqlValue::Text(code))]),
        ),
      ]
    })
    cbs.register_transform_data("mid_to_zparent_keep", fn(_ctx, rec) {
      let code = rec.get("code").bind(@driver.SqlValue::as_text).unwrap_or("")
      if code == "keep" {
        [
          @computations.TransformRowOutput::entity(
            Map([("code", @driver.SqlValue::Text(code))]),
          ),
        ]
      } else {
        []
      }
    })
    cbs
  }

  let c_1d_v1 = @runtime.Controller::new(
    build_rev_chain_schema("mid_to_zparent_all"),
    driver,
    clock~,
  )
  @computations.register_builtin_computations_on_controller(
    c_1d_v1,
    callbacks=Some(make_rev_chain_cbs()),
  )
  let _ = engine.setup(c_1d_v1, options=SetupMigrationOptions::install())
  let _ = c_1d_v1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Root1d", Map([("code", @driver.SqlValue::Text("keep"))]))
  let _ = c_1d_v1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Root1d", Map([("code", @driver.SqlValue::Text("drop"))]))
  let zparents_v1 = c_1d_v1.find_records("ZParent1d")
  assert_eq(zparents_v1.length(), 2)
  let mut drop_zp_id = ""
  for zp in zparents_v1 {
    let zpid = zp.id().unwrap_or("")
    let code = zp.get("code").bind(@driver.SqlValue::as_text).unwrap_or("")
    if code == "drop" {
      drop_zp_id = zpid
    }
    let ch = c_1d_v1
      .test_writer(@test_support.TestCap::mint())
      .create_fact("Child1d", Map([("tag", @driver.SqlValue::Text(code))]))
    let _ = c_1d_v1
      .test_writer(@test_support.TestCap::mint())
      .create_relation("ZParentChild1d", zpid, ch.id().unwrap_or(""))
  }
  let mirrors_v1 = c_1d_v1.find_records("AChildMirror1d")
  assert_eq(mirrors_v1.length(), 2)
  let mut drop_mirror_id = ""
  for mr in mirrors_v1 {
    if mr.get("tag") == Some(@driver.SqlValue::Text("m:drop")) {
      drop_mirror_id = mr.id().unwrap_or("")
    }
  }
  assert_true(drop_zp_id.length() > 0)
  assert_true(drop_mirror_id.length() > 0)
  assert_eq(
    c_1d_v1.get_global_value("aMirror1dCount"),
    Some(@driver.SqlValue::Int(2L)),
  )

  let s_1d_v2 = build_rev_chain_schema("mid_to_zparent_keep")
  let c_1d_v2 = @runtime.Controller::new(s_1d_v2, driver, clock~)
  @computations.register_builtin_computations_on_controller(
    c_1d_v2,
    callbacks=Some(make_rev_chain_cbs()),
  )
  let diff_1d = engine.generate_migration_diff(c_1d_v2)
  let mut saw_zp_scope = false
  let mut saw_mirror_scope = false
  for req in diff_1d.required_decisions {
    match req {
      MigrationDecisionRequirement::DestructiveScope(
        data_context="entity:ZParent1d",
        record_name=Some("ZParent1d"),
        ids~,
        ..
      ) => {
        assert_eq(ids, [drop_zp_id])
        saw_zp_scope = true
      }
      MigrationDecisionRequirement::DestructiveScope(
        data_context="entity:AChildMirror1d",
        record_name=Some("AChildMirror1d"),
        ids~,
        ..
      ) => {
        assert_eq(ids, [drop_mirror_id])
        saw_mirror_scope = true
      }
      _ => ()
    }
  }
  assert_true(saw_zp_scope)
  assert_true(saw_mirror_scope)

  let appr_1d = approve_migration_diff(
    diff_1d,
    sm_test_build_decisions(diff_1d),
  )
  let _ = engine.migrate(
    c_1d_v2,
    options=MigrationOptions::new(approved_diff=Some(appr_1d)),
  )
  assert_eq(c_1d_v2.find_records("ZParent1d").length(), 1)
  assert_eq(c_1d_v2.find_records("Child1d").length(), 1)
  assert_eq(c_1d_v2.find_records("AChildMirror1d").length(), 1)
  assert_eq(
    c_1d_v2.get_global_value("aMirror1dCount"),
    Some(@driver.SqlValue::Int(1L)),
  )

  // Fresh-install twin equivalence check for reliance case (b)
  let twin_drv = @driver.SqliteDriver::open_memory()
  let twin_c = @runtime.Controller::new(s_1d_v2, twin_drv, clock~)
  @computations.register_builtin_computations_on_controller(
    twin_c,
    callbacks=Some(make_rev_chain_cbs()),
  )
  let _ = engine.setup(twin_c, options=SetupMigrationOptions::install())
  let _ = twin_c
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Root1d", Map([("code", @driver.SqlValue::Text("keep"))]))
  let _ = twin_c
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Root1d", Map([("code", @driver.SqlValue::Text("drop"))]))
  let twin_zps = twin_c.find_records("ZParent1d")
  assert_eq(twin_zps.length(), 1)
  let twin_ch = twin_c
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Child1d", Map([("tag", @driver.SqlValue::Text("keep"))]))
  let _ = twin_c
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "ZParentChild1d",
      twin_zps[0].id().unwrap_or(""),
      twin_ch.id().unwrap_or(""),
    )
  assert_eq(
    twin_c.find_records("ZParent1d").length(),
    c_1d_v2.find_records("ZParent1d").length(),
  )
  assert_eq(
    twin_c.find_records("Child1d").length(),
    c_1d_v2.find_records("Child1d").length(),
  )
  assert_eq(
    twin_c.find_records("AChildMirror1d").length(),
    c_1d_v2.find_records("AChildMirror1d").length(),
  )
  assert_eq(
    twin_c.get_global_value("aMirror1dCount"),
    c_1d_v2.get_global_value("aMirror1dCount"),
  )
  @driver.DatabaseDriver::close(twin_drv)
}

///|
async fn run_c2_e3_def_c8_01_regressions(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let clock = @runtime.ManualClock::new(initial_ms=1700000400000L)
  let engine = MigrationEngine::new()

  let make_del_sm_callbacks = fn() -> @computations.ComputationCallbacks {
    let cbs = @computations.ComputationCallbacks::new()
    cbs.register_state_value("val_false", fn(_p, _e) {
      @driver.SqlValue::Bool(false)
    })
    cbs.register_state_value("val_true", fn(_p, _e) {
      @driver.SqlValue::Bool(true)
    })
    cbs
  }
  let sv_handlers : Map[String, @computations.StateValueFn] = Map([
    ("val_false", fn(_p, _e) { @driver.SqlValue::Bool(false) }),
    ("val_true", fn(_p, _e) { @driver.SqlValue::Bool(true) }),
  ])

  // =========================================================================
  // Destructive-scope case (a): Entity `_isDeleted_` `StateOnly + StateGraphMapping`
  //   - Mapping removed state to a deleting state (`purged` -> Bool(true))
  //     WITHOUT DestructiveScope MUST fail fast with DestructiveComputedOutput
  //     and roll back the SERIALIZABLE transaction (zero silent row loss).
  //   - Mapping removed state to a non-deleting state (`active` -> Bool(false))
  //     WITHOUT DestructiveScope MUST succeed with 0 deletions & no superfluous
  // DestructiveScope requirement.
  // =========================================================================
  sm_reset_driver_tables(driver)
  let build_probe_d_schema = fn(include_legacy : Bool) -> @core.Schema raise {
    let nodes : Array[@core.StateNodeSpec] = [
      @core.StateNodeSpec::new("active", compute_value_name=Some("val_false")),
      @core.StateNodeSpec::new("purged", compute_value_name=Some("val_true")),
    ]
    let transfers : Array[@core.StateTransferSpec] = [
      @core.StateTransferSpec::new(
        current="active",
        next="purged",
        trigger_record="DocCmd",
        trigger_mutation=@core.MutationEventKind::Create,
        trigger_match=Some(
          @core.BoolExp::atom(
            "action",
            @core.MatchOp::eq(Json::string("purge")),
          ),
        ),
        target_id_path="record.doc_id",
      ),
    ]
    if include_legacy {
      nodes.push(
        @core.StateNodeSpec::new(
          "legacy_hold",
          compute_value_name=Some("val_false"),
        ),
      )
      transfers.push(
        @core.StateTransferSpec::new(
          current="active",
          next="legacy_hold",
          trigger_record="DocCmd",
          trigger_mutation=@core.MutationEventKind::Create,
          trigger_match=Some(
            @core.BoolExp::atom(
              "action",
              @core.MatchOp::eq(Json::string("hold")),
            ),
          ),
          target_id_path="record.doc_id",
        ),
      )
    }
    let doc_ent = @core.Entity::new("SmDoc", properties=[
      @core.Property::string("title"),
      @core.Property::boolean(
        @core.hard_deletion_property_name,
        nullable=true,
        computation=Some(
          @core.ComputationSpec::StateMachine(
            @core.StateMachineSpec::new(
              states=nodes,
              transfers~,
              initial_state="active",
            ),
          ),
        ),
      ),
    ])
    let cmd_ent = @core.Entity::new("DocCmd", properties=[
      @core.Property::string("doc_id"),
      @core.Property::string("action"),
    ])
    @core.Schema::new(entities=[doc_ent, cmd_ent])
  }

  let s_d1 = build_probe_d_schema(true)
  let c_d1 = @runtime.Controller::new(s_d1, driver, clock~)
  @computations.register_builtin_computations_on_controller(
    c_d1,
    callbacks=Some(make_del_sm_callbacks()),
  )
  let _ = engine.setup(c_d1, options=SetupMigrationOptions::install())
  let doc1 = c_d1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("SmDoc", Map([("title", @driver.SqlValue::Text("doc-1"))]))
  let doc1_id = doc1.id().unwrap_or("")
  let doc2 = c_d1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("SmDoc", Map([("title", @driver.SqlValue::Text("doc-2"))]))
  let doc2_id = doc2.id().unwrap_or("")
  let _ = c_d1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "DocCmd",
      Map([
        ("doc_id", @driver.SqlValue::Text(doc1_id)),
        ("action", @driver.SqlValue::Text("hold")),
      ]),
    )
  assert_eq(c_d1.find_records("SmDoc").length(), 2)
  assert_eq(
    read_sm_persisted_state(
      c_d1,
      "SmDoc." + @core.hard_deletion_property_name,
      Some(doc1_id),
    ),
    Some("legacy_hold"),
  )
  let hash_d1 = load_migration_manifest(driver).unwrap().model_hash

  let s_d2 = build_probe_d_schema(false)
  let c_d2 = @runtime.Controller::new(s_d2, driver, clock~)
  @computations.register_builtin_computations_on_controller(
    c_d2,
    callbacks=Some(make_del_sm_callbacks()),
  )
  let diff_d = engine.generate_migration_diff(c_d2)
  let del_ctx = "SmDoc." + @core.hard_deletion_property_name
  // Approve StateOnly + StateGraphMapping("legacy_hold" -> Some("purged")) WITHOUT DestructiveScope
  let decs_d_purge = sm_test_build_decisions(
    diff_d,
    comp_overrides=Map([(del_ctx, ComputationDecisionKind::StateOnly)]),
    state_mappings=Map([(del_ctx, Map([("legacy_hold", Some("purged"))]))]),
  )
  let appr_d_purge = approve_migration_diff(diff_d, decs_d_purge)
  let mut rejected_d_purge = false
  try {
    let _ = engine.migrate(
      c_d2,
      options=MigrationOptions::new(
        approved_diff=Some(appr_d_purge),
        handlers=MigrationHandlers::new(state_values=sv_handlers),
      ),
    )
  } catch {
    MigrationError::DestructiveComputedOutput(data_context~, ..) => {
      assert_eq(data_context, del_ctx)
      rejected_d_purge = true
    }
    other =>
      fail(
        "Probe D expected DestructiveComputedOutput, got: " + other.message(),
      )
  }
  assert_true(rejected_d_purge)
  // Full rollback: zero rows lost & manifest unchanged!
  assert_eq(c_d1.find_records("SmDoc").length(), 2)
  assert_eq(load_migration_manifest(driver).unwrap().model_hash, hash_d1)

  // Non-deleting StateOnly + StateGraphMapping("legacy_hold" -> Some("active")):
  // MUST succeed with ZERO DestructiveScope decision and keep both rows intact.
  let decs_d_safe = sm_test_build_decisions(
    diff_d,
    comp_overrides=Map([(del_ctx, ComputationDecisionKind::StateOnly)]),
    state_mappings=Map([(del_ctx, Map([("legacy_hold", Some("active"))]))]),
  )
  let appr_d_safe = approve_migration_diff(diff_d, decs_d_safe)
  let _ = engine.migrate(
    c_d2,
    options=MigrationOptions::new(
      approved_diff=Some(appr_d_safe),
      handlers=MigrationHandlers::new(state_values=sv_handlers),
    ),
  )
  assert_eq(c_d2.find_records("SmDoc").length(), 2)
  assert_eq(
    read_sm_persisted_state(c_d2, del_ctx, Some(doc1_id)),
    Some("active"),
  )
  assert_eq(
    read_sm_persisted_state(c_d2, del_ctx, Some(doc2_id)),
    Some("active"),
  )

  // =========================================================================
  // Destructive-scope case (b): Entity `_isDeleted_` `Changed + StateGraphMapping + EventRebuildHandler`
  //   - When `item.rebuild_output == true`, `apply_state_graph_mapping_in_tx` MUST ONLY
  //     migrate persisted `__axiom_sm__` state and NEVER pre-delete rows before
  //     `EventRebuildHandler` runs.
  //   - (1) Approved DestructiveScope(ids=[]) + handler returning Bool(false) for all rows:
  //         handler sees BOTH rows (with remapped persisted_state="purged" on doc1) and
  //         migration commits with remaining SmDoc == 2!
  //   - (2) Approved DestructiveScope(ids=[]) + handler returning Bool(true) on "purged":
  //         MUST fail fast with DestructiveComputedOutput and roll back (remaining == 2)!
  //   - (3) Approved DestructiveScope(ids=[doc1_id]) + handler returning Bool(true) on "purged":
  //         deletes ONLY doc1 and commits cleanly (remaining == 1)!
  // =========================================================================
  sm_reset_driver_tables(driver)
  let s_d2_v1 = build_probe_d_schema(true)
  let c_d2_v1 = @runtime.Controller::new(s_d2_v1, driver, clock~)
  @computations.register_builtin_computations_on_controller(
    c_d2_v1,
    callbacks=Some(make_del_sm_callbacks()),
  )
  let _ = engine.setup(c_d2_v1, options=SetupMigrationOptions::install())
  let d2_r1 = c_d2_v1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("SmDoc", Map([("title", @driver.SqlValue::Text("d2-hold"))]))
  let d2_r1_id = d2_r1.id().unwrap_or("")
  let d2_r2 = c_d2_v1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("SmDoc", Map([("title", @driver.SqlValue::Text("d2-active"))]))
  let d2_r2_id = d2_r2.id().unwrap_or("")
  let _ = c_d2_v1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "DocCmd",
      Map([
        ("doc_id", @driver.SqlValue::Text(d2_r1_id)),
        ("action", @driver.SqlValue::Text("hold")),
      ]),
    )

  let s_d2_v2 = build_probe_d_schema(false)
  let c_d2_v2 = @runtime.Controller::new(s_d2_v2, driver, clock~)
  @computations.register_builtin_computations_on_controller(
    c_d2_v2,
    callbacks=Some(make_del_sm_callbacks()),
  )
  let diff_d2 = engine.generate_migration_diff(c_d2_v2)

  // (D2-2 first, so DB stays at v1 via rollback): approved ids=[] but handler returns Bool(true) for "purged"
  let base_d2_decs = sm_test_build_decisions(
    diff_d2,
    event_handler_ref="d2_handler",
    comp_overrides=Map([(del_ctx, ComputationDecisionKind::Changed)]),
    state_mappings=Map([(del_ctx, Map([("legacy_hold", Some("purged"))]))]),
  )
  let decs_d2_empty_scope = base_d2_decs.map(fn(d) {
    match d {
      MigrationDecision::DestructiveScope(
        data_context~,
        record_name~,
        reason~,
        ..
      ) =>
        MigrationDecision::DestructiveScope(
          data_context~,
          record_name~,
          ids=[],
          reason~,
        )
      other => other
    }
  })
  let appr_d2_empty = approve_migration_diff(diff_d2, decs_d2_empty_scope)
  let mut rejected_d2_unapproved = false
  try {
    let _ = engine.migrate(
      c_d2_v2,
      options=MigrationOptions::new(
        approved_diff=Some(appr_d2_empty),
        handlers=MigrationHandlers::new(
          event_rebuild=Map([
            (
              "d2_handler",
              fn(hctx) {
                let _ = hctx.controller.now_ms()
                Some(
                  @driver.SqlValue::Bool(hctx.persisted_state == Some("purged")),
                )
              },
            ),
          ]),
          state_values=sv_handlers,
        ),
      ),
    )
  } catch {
    MigrationError::DestructiveComputedOutput(
      data_context~,
      unexpected_ids~,
      missing_ids~,
      ..
    ) => {
      assert_eq(data_context, del_ctx)
      assert_true(
        unexpected_ids.contains(d2_r1_id) || missing_ids.contains(d2_r1_id),
      )
      rejected_d2_unapproved = true
    }
    other =>
      fail(
        "Probe D2 unapproved delete expected DestructiveComputedOutput, got: " +
        other.message(),
      )
  }
  assert_true(rejected_d2_unapproved)
  assert_eq(c_d2_v1.find_records("SmDoc").length(), 2)

  // (D2-1): approved ids=[] AND handler returns Bool(false) for every row!
  let observed_d2 : Array[String] = []
  let _ = engine.migrate(
    c_d2_v2,
    options=MigrationOptions::new(
      approved_diff=Some(appr_d2_empty),
      handlers=MigrationHandlers::new(
        event_rebuild=Map([
          (
            "d2_handler",
            fn(hctx) {
              let _ = hctx.controller.now_ms()
              let rid = match hctx.record {
                Some(r) => r.id().unwrap_or("")
                None => ""
              }
              let pst = hctx.persisted_state.unwrap_or("none")
              let entry = rid + ":" + pst
              if !observed_d2.contains(entry) {
                observed_d2.push(entry)
              }
              Some(@driver.SqlValue::Bool(false))
            },
          ),
        ]),
        state_values=sv_handlers,
      ),
    ),
  )
  assert_eq(c_d2_v2.find_records("SmDoc").length(), 2)
  assert_true(observed_d2.contains(d2_r1_id + ":purged"))
  assert_true(observed_d2.contains(d2_r2_id + ":active"))

  // (D2-3): Fresh v1 -> v2 with approved DestructiveScope(ids=[r1]) and handler deleting "purged"
  sm_reset_driver_tables(driver)
  let c_d2b_v1 = @runtime.Controller::new(s_d2_v1, driver, clock~)
  @computations.register_builtin_computations_on_controller(
    c_d2b_v1,
    callbacks=Some(make_del_sm_callbacks()),
  )
  let _ = engine.setup(c_d2b_v1, options=SetupMigrationOptions::install())
  let b_r1 = c_d2b_v1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("SmDoc", Map([("title", @driver.SqlValue::Text("b-hold"))]))
  let b_r1_id = b_r1.id().unwrap_or("")
  let b_r2 = c_d2b_v1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("SmDoc", Map([("title", @driver.SqlValue::Text("b-active"))]))
  let b_r2_id = b_r2.id().unwrap_or("")
  let _ = c_d2b_v1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "DocCmd",
      Map([
        ("doc_id", @driver.SqlValue::Text(b_r1_id)),
        ("action", @driver.SqlValue::Text("hold")),
      ]),
    )
  let c_d2b_v2 = @runtime.Controller::new(s_d2_v2, driver, clock~)
  @computations.register_builtin_computations_on_controller(
    c_d2b_v2,
    callbacks=Some(make_del_sm_callbacks()),
  )
  let diff_d2b = engine.generate_migration_diff(c_d2b_v2)
  let decs_d2b = sm_test_build_decisions(
    diff_d2b,
    event_handler_ref="d2_del_purged",
    comp_overrides=Map([(del_ctx, ComputationDecisionKind::Changed)]),
    state_mappings=Map([(del_ctx, Map([("legacy_hold", Some("purged"))]))]),
  ).map(fn(d) {
    match d {
      MigrationDecision::DestructiveScope(
        data_context~,
        record_name~,
        reason~,
        ..
      ) =>
        MigrationDecision::DestructiveScope(
          data_context~,
          record_name~,
          ids=[b_r1_id],
          reason~,
        )
      other => other
    }
  })
  let appr_d2b = approve_migration_diff(diff_d2b, decs_d2b)
  let _ = engine.migrate(
    c_d2b_v2,
    options=MigrationOptions::new(
      approved_diff=Some(appr_d2b),
      handlers=MigrationHandlers::new(
        event_rebuild=Map([
          (
            "d2_del_purged",
            fn(hctx) {
              let _ = hctx.controller.now_ms()
              Some(
                @driver.SqlValue::Bool(hctx.persisted_state == Some("purged")),
              )
            },
          ),
        ]),
        state_values=sv_handlers,
      ),
    ),
  )
  let rem_b = c_d2b_v2.find_records("SmDoc")
  assert_eq(rem_b.length(), 1)
  assert_eq(rem_b[0].id(), Some(b_r2_id))

  // =========================================================================
  // Destructive-scope case (c) (Relation host): Relation-host `_isDeleted_`
  //   `StateMachine + StateGraphMapping` (JoinTable `SmTeamLink._isDeleted_`)
  //   + downstream `SmTeam.linkCount = Count(property_name="members")`!
  //   Verifies BOTH `StateOnly` unapproved-delete rejection AND `Changed`
  //   EventRebuildHandler ownership + downstream Count convergence!
  // =========================================================================
  sm_reset_driver_tables(driver)
  let build_rel_del_sm_schema = fn(
    include_legacy : Bool,
  ) -> @core.Schema raise {
    let nodes : Array[@core.StateNodeSpec] = [
      @core.StateNodeSpec::new("active", compute_value_name=Some("val_false")),
      @core.StateNodeSpec::new("revoked", compute_value_name=Some("val_true")),
    ]
    let transfers : Array[@core.StateTransferSpec] = [
      @core.StateTransferSpec::new(
        current="active",
        next="revoked",
        trigger_record="LinkCmd",
        trigger_mutation=@core.MutationEventKind::Create,
        trigger_match=Some(
          @core.BoolExp::atom(
            "action",
            @core.MatchOp::eq(Json::string("revoke")),
          ),
        ),
        target_id_path="record.link_id",
      ),
    ]
    if include_legacy {
      nodes.push(
        @core.StateNodeSpec::new(
          "legacy_suspended",
          compute_value_name=Some("val_false"),
        ),
      )
      transfers.push(
        @core.StateTransferSpec::new(
          current="active",
          next="legacy_suspended",
          trigger_record="LinkCmd",
          trigger_mutation=@core.MutationEventKind::Create,
          trigger_match=Some(
            @core.BoolExp::atom(
              "action",
              @core.MatchOp::eq(Json::string("suspend")),
            ),
          ),
          target_id_path="record.link_id",
        ),
      )
    }
    let team_ent = @core.Entity::new("SmTeam", properties=[
      @core.Property::string("name"),
      @core.Property::int(
        "linkCount",
        nullable=true,
        computation=Some(
          @core.ComputationSpec::Count({
            record_name: "SmTeam",
            property_name: Some("members"),
            attribute_query: [],
            match_exp: None,
            callback_name: None,
          }),
        ),
      ),
    ])
    let user_ent = @core.Entity::new("SmUser", properties=[
      @core.Property::string("name"),
    ])
    let link_cmd = @core.Entity::new("LinkCmd", properties=[
      @core.Property::string("link_id"),
      @core.Property::string("action"),
    ])
    let team_link = @core.Relation::new(
      name=Some("SmTeamLink"),
      source="SmTeam",
      source_property="members",
      target="SmUser",
      target_property="teams",
      cardinality=@core.Cardinality::ManyToMany,
      properties=[
        @core.Property::boolean(
          @core.hard_deletion_property_name,
          nullable=true,
          computation=Some(
            @core.ComputationSpec::StateMachine(
              @core.StateMachineSpec::new(
                states=nodes,
                transfers~,
                initial_state="active",
              ),
            ),
          ),
        ),
      ],
    )
    @core.Schema::new(entities=[team_ent, user_ent, link_cmd], relations=[
      team_link,
    ])
  }

  let s_rd1 = build_rel_del_sm_schema(true)
  let c_rd1 = @runtime.Controller::new(s_rd1, driver, clock~)
  @computations.register_builtin_computations_on_controller(
    c_rd1,
    callbacks=Some(make_del_sm_callbacks()),
  )
  let _ = engine.setup(c_rd1, options=SetupMigrationOptions::install())
  let tm = c_rd1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("SmTeam", Map([("name", @driver.SqlValue::Text("core"))]))
  let tm_id = tm.id().unwrap_or("")
  let u1 = c_rd1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("SmUser", Map([("name", @driver.SqlValue::Text("alice"))]))
  let u2 = c_rd1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("SmUser", Map([("name", @driver.SqlValue::Text("bob"))]))
  let lnk1 = c_rd1
    .test_writer(@test_support.TestCap::mint())
    .create_relation("SmTeamLink", tm_id, u1.id().unwrap_or(""))
  let lnk1_id = lnk1.id().unwrap_or("")
  let lnk2 = c_rd1
    .test_writer(@test_support.TestCap::mint())
    .create_relation("SmTeamLink", tm_id, u2.id().unwrap_or(""))
  let lnk2_id = lnk2.id().unwrap_or("")
  let _ = c_rd1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "LinkCmd",
      Map([
        ("link_id", @driver.SqlValue::Text(lnk1_id)),
        ("action", @driver.SqlValue::Text("suspend")),
      ]),
    )
  assert_eq(c_rd1.find_relations("SmTeamLink").length(), 2)
  assert_eq(
    c_rd1
    .find_one(
      "SmTeam",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(tm_id)),
    )
    .unwrap()
    .get("linkCount"),
    Some(@driver.SqlValue::Int(2L)),
  )

  let s_rd2 = build_rel_del_sm_schema(false)
  let c_rd2 = @runtime.Controller::new(s_rd2, driver, clock~)
  @computations.register_builtin_computations_on_controller(
    c_rd2,
    callbacks=Some(make_del_sm_callbacks()),
  )
  let diff_rd = engine.generate_migration_diff(c_rd2)
  let rel_del_ctx = "SmTeamLink." + @core.hard_deletion_property_name

  // (c1) StateOnly + mapping to revoked (Bool(true)) without DestructiveScope MUST fail & roll back!
  let decs_rd_so = sm_test_build_decisions(
    diff_rd,
    comp_overrides=Map([(rel_del_ctx, ComputationDecisionKind::StateOnly)]),
    state_mappings=Map([
      (rel_del_ctx, Map([("legacy_suspended", Some("revoked"))])),
    ]),
  )
  let appr_rd_so = approve_migration_diff(diff_rd, decs_rd_so)
  let mut rejected_rd_so = false
  try {
    let _ = engine.migrate(
      c_rd2,
      options=MigrationOptions::new(
        approved_diff=Some(appr_rd_so),
        handlers=MigrationHandlers::new(state_values=sv_handlers),
      ),
    )
  } catch {
    MigrationError::DestructiveComputedOutput(data_context~, ..) => {
      assert_eq(data_context, rel_del_ctx)
      rejected_rd_so = true
    }
    other =>
      fail(
        "Relation _isDeleted_ StateOnly expected DestructiveComputedOutput, got: " +
        other.message(),
      )
  }
  assert_true(rejected_rd_so)
  assert_eq(c_rd1.find_relations("SmTeamLink").length(), 2)

  // (c2) Changed + mapping to revoked + EventRebuildHandler returning Bool(true) on revoked
  //      with approved DestructiveScope(ids=[lnk1_id]): deletes lnk1 AND converges SmTeam.linkCount -> 1!
  let decs_rd_ch = sm_test_build_decisions(
    diff_rd,
    event_handler_ref="rel_del_revoked",
    comp_overrides=Map([(rel_del_ctx, ComputationDecisionKind::Changed)]),
    state_mappings=Map([
      (rel_del_ctx, Map([("legacy_suspended", Some("revoked"))])),
    ]),
  ).map(fn(d) {
    match d {
      MigrationDecision::DestructiveScope(
        data_context~,
        record_name~,
        reason~,
        ..
      ) =>
        MigrationDecision::DestructiveScope(
          data_context~,
          record_name~,
          ids=[lnk1_id],
          reason~,
        )
      other => other
    }
  })
  let appr_rd_ch = approve_migration_diff(diff_rd, decs_rd_ch)
  let _ = engine.migrate(
    c_rd2,
    options=MigrationOptions::new(
      approved_diff=Some(appr_rd_ch),
      handlers=MigrationHandlers::new(
        event_rebuild=Map([
          (
            "rel_del_revoked",
            fn(hctx) {
              let _ = hctx.controller.now_ms()
              Some(
                @driver.SqlValue::Bool(hctx.persisted_state == Some("revoked")),
              )
            },
          ),
        ]),
        state_values=sv_handlers,
      ),
    ),
  )
  let rem_links = c_rd2.find_relations("SmTeamLink")
  assert_eq(rem_links.length(), 1)
  assert_eq(rem_links[0].id(), Some(lnk2_id))
  assert_eq(
    c_rd2
    .find_one(
      "SmTeam",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(tm_id)),
    )
    .unwrap()
    .get("linkCount"),
    Some(@driver.SqlValue::Int(1L)),
  )
}

///|
async fn run_c2_e4_def_c8_02_regressions(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let clock = @runtime.ManualClock::new(initial_ms=1700000500000L)
  let engine = MigrationEngine::new()

  // =========================================================================
  // Dependency-closure case (a): Cross-property-entity star reliance topology
  //   - `AOwner` (declared FIRST) has fact `code` + derived `childCount = Count(AOwnerChildE)`.
  //   - `ZDerivedParent` (declared LAST) is Entity Transform(record_name="AOwner",
  //     attribute_query=["code"]) (disjoint from `childCount`!) with `is_target_reliance`
  //     relation to `ChildE`.
  //   - v2 shrinks `ZDerivedParent`, cascade-deleting 1 `ChildE`.
  //   - `AOwner.childCount` MUST run AFTER `ZDerivedParent` and converge to 1 (NOT stale 2!),
  //     matching a fresh-install twin!
  // =========================================================================
  sm_reset_driver_tables(driver)
  let build_probe_e_schema = fn(cb_name : String) -> @core.Schema raise {
    let owner_ent = @core.Entity::new("AOwner", properties=[
      @core.Property::string("code"),
      @core.Property::int(
        "childCount",
        nullable=true,
        computation=Some(
          @core.ComputationSpec::Count({
            record_name: "AOwner",
            property_name: Some("children"),
            attribute_query: [],
            match_exp: None,
            callback_name: None,
          }),
        ),
      ),
    ])
    let child_ent = @core.Entity::new("ChildE", properties=[
      @core.Property::string("tag"),
    ])
    let parent_ent = @core.Entity::new(
      "ZDerivedParent",
      properties=[@core.Property::string("code")],
      computation=Some(
        @core.ComputationSpec::Transform({
          track: @core.TransformTrack::DataTrack(record_name="AOwner", attribute_query=[
            "code",
          ]),
          callback_name: cb_name,
          async_config: None,
        }),
      ),
    )
    let owner_child_rel = @core.Relation::new(
      name=Some("AOwnerChildE"),
      source="AOwner",
      source_property="children",
      target="ChildE",
      target_property="owner",
      cardinality=@core.Cardinality::OneToMany,
    )
    let parent_child_rel = @core.Relation::new(
      name=Some("ParentChildRel"),
      source="ZDerivedParent",
      source_property="reliantChildren",
      target="ChildE",
      target_property="derivedParent",
      cardinality=@core.Cardinality::OneToMany,
      is_target_reliance=true,
    )
    @core.Schema::new(entities=[owner_ent, child_ent, parent_ent], relations=[
      owner_child_rel, parent_child_rel,
    ])
  }

  let make_probe_e_cbs = fn() -> @computations.ComputationCallbacks {
    let cbs = @computations.ComputationCallbacks::new()
    cbs.register_transform_data("parent_v1", fn(_ctx, rec) {
      let code = rec.get("code").bind(@driver.SqlValue::as_text).unwrap_or("")
      [
        @computations.TransformRowOutput::entity(
          Map([("code", @driver.SqlValue::Text(code))]),
        ),
      ]
    })
    cbs.register_transform_data("parent_v2", fn(_ctx, rec) {
      let code = rec.get("code").bind(@driver.SqlValue::as_text).unwrap_or("")
      if code == "keep" {
        [
          @computations.TransformRowOutput::entity(
            Map([("code", @driver.SqlValue::Text(code))]),
          ),
        ]
      } else {
        []
      }
    })
    cbs
  }

  let s_e1 = build_probe_e_schema("parent_v1")
  let c_e1 = @runtime.Controller::new(s_e1, driver, clock~)
  @computations.register_builtin_computations_on_controller(
    c_e1,
    callbacks=Some(make_probe_e_cbs()),
  )
  let _ = engine.setup(c_e1, options=SetupMigrationOptions::install())
  let own_keep = c_e1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("AOwner", Map([("code", @driver.SqlValue::Text("keep"))]))
  let own_keep_id = own_keep.id().unwrap_or("")
  let _ = c_e1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("AOwner", Map([("code", @driver.SqlValue::Text("drop"))]))
  let zps = c_e1.find_records("ZDerivedParent")
  assert_eq(zps.length(), 2)
  let mut zp_keep_id = ""
  let mut zp_drop_id = ""
  for zp in zps {
    match zp.get("code") {
      Some(@driver.SqlValue::Text("keep")) => zp_keep_id = zp.id().unwrap_or("")
      Some(@driver.SqlValue::Text("drop")) => zp_drop_id = zp.id().unwrap_or("")
      _ => ()
    }
  }
  let ch1 = c_e1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("ChildE", Map([("tag", @driver.SqlValue::Text("c-keep"))]))
  let ch2 = c_e1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("ChildE", Map([("tag", @driver.SqlValue::Text("c-drop"))]))
  let _ = c_e1
    .test_writer(@test_support.TestCap::mint())
    .create_relation("AOwnerChildE", own_keep_id, ch1.id().unwrap_or(""))
  let _ = c_e1
    .test_writer(@test_support.TestCap::mint())
    .create_relation("AOwnerChildE", own_keep_id, ch2.id().unwrap_or(""))
  let _ = c_e1
    .test_writer(@test_support.TestCap::mint())
    .create_relation("ParentChildRel", zp_keep_id, ch1.id().unwrap_or(""))
  let _ = c_e1
    .test_writer(@test_support.TestCap::mint())
    .create_relation("ParentChildRel", zp_drop_id, ch2.id().unwrap_or(""))
  assert_eq(
    c_e1
    .find_one(
      "AOwner",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(own_keep_id)),
    )
    .unwrap()
    .get("childCount"),
    Some(@driver.SqlValue::Int(2L)),
  )

  let s_e2 = build_probe_e_schema("parent_v2")
  let c_e2 = @runtime.Controller::new(s_e2, driver, clock~)
  @computations.register_builtin_computations_on_controller(
    c_e2,
    callbacks=Some(make_probe_e_cbs()),
  )
  let diff_e = engine.generate_migration_diff(c_e2)
  let appr_e = approve_migration_diff(diff_e, sm_test_build_decisions(diff_e))
  let _ = engine.migrate(
    c_e2,
    options=MigrationOptions::new(approved_diff=Some(appr_e)),
  )
  assert_eq(c_e2.find_records("ZDerivedParent").length(), 1)
  assert_eq(c_e2.find_records("ChildE").length(), 1)
  assert_eq(
    c_e2
    .find_one(
      "AOwner",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(own_keep_id)),
    )
    .unwrap()
    .get("childCount"),
    Some(@driver.SqlValue::Int(1L)),
  )

  // Fresh-install twin equivalence for Probe E
  let twin_e_drv = @driver.SqliteDriver::open_memory()
  let twin_e = @runtime.Controller::new(s_e2, twin_e_drv, clock~)
  @computations.register_builtin_computations_on_controller(
    twin_e,
    callbacks=Some(make_probe_e_cbs()),
  )
  let _ = engine.setup(twin_e, options=SetupMigrationOptions::install())
  let t_own = twin_e
    .test_writer(@test_support.TestCap::mint())
    .create_fact("AOwner", Map([("code", @driver.SqlValue::Text("keep"))]))
  let _ = twin_e
    .test_writer(@test_support.TestCap::mint())
    .create_fact("AOwner", Map([("code", @driver.SqlValue::Text("drop"))]))
  let t_zps = twin_e.find_records("ZDerivedParent")
  assert_eq(t_zps.length(), 1)
  let t_ch = twin_e
    .test_writer(@test_support.TestCap::mint())
    .create_fact("ChildE", Map([("tag", @driver.SqlValue::Text("c-keep"))]))
  let _ = twin_e
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "AOwnerChildE",
      t_own.id().unwrap_or(""),
      t_ch.id().unwrap_or(""),
    )
  let _ = twin_e
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "ParentChildRel",
      t_zps[0].id().unwrap_or(""),
      t_ch.id().unwrap_or(""),
    )
  assert_eq(
    twin_e
    .find_one(
      "AOwner",
      @storage.MatchExp::Eq(
        "id",
        @driver.SqlValue::Text(t_own.id().unwrap_or("")),
      ),
    )
    .unwrap()
    .get("childCount"),
    c_e2
    .find_one(
      "AOwner",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(own_keep_id)),
    )
    .unwrap()
    .get("childCount"),
  )
  @driver.DatabaseDriver::close(twin_e_drv)

  // =========================================================================
  // Dependency-closure case (b): 2-hop star reliance +
  //   FilteredEntity (`GoldGrandView` filtering on computed `GrandNode2.tier`
  //   StateMachine `StateOnly + StateGraphMapping`) + disjoint `ZParent2`
  //   Transform(AOwner2, attribute_query=["code"]) + `AOwner2.goldGrandCount`!
  // =========================================================================
  sm_reset_driver_tables(driver)
  let build_2hop_star_schema = fn(
    cb_name : String,
    include_legacy_tier : Bool,
  ) -> @core.Schema raise {
    let tier_nodes : Array[@core.StateNodeSpec] = [
      @core.StateNodeSpec::new("silver"),
      @core.StateNodeSpec::new("gold"),
    ]
    let tier_transfers : Array[@core.StateTransferSpec] = [
      @core.StateTransferSpec::new(
        current="silver",
        next="gold",
        trigger_record="TierCmd",
        trigger_mutation=@core.MutationEventKind::Create,
        trigger_match=Some(
          @core.BoolExp::atom(
            "action",
            @core.MatchOp::eq(Json::string("promote")),
          ),
        ),
        target_id_path="record.grand_id",
      ),
    ]
    if include_legacy_tier {
      tier_nodes.push(@core.StateNodeSpec::new("legacy_vip"))
      tier_transfers.push(
        @core.StateTransferSpec::new(
          current="silver",
          next="legacy_vip",
          trigger_record="TierCmd",
          trigger_mutation=@core.MutationEventKind::Create,
          trigger_match=Some(
            @core.BoolExp::atom(
              "action",
              @core.MatchOp::eq(Json::string("vip")),
            ),
          ),
          target_id_path="record.grand_id",
        ),
      )
    }
    let owner2 = @core.Entity::new("AOwner2", properties=[
      @core.Property::string("code"),
      @core.Property::int(
        "goldGrandCount",
        nullable=true,
        computation=Some(
          @core.ComputationSpec::Count({
            record_name: "GrandNode2",
            property_name: Some("grands"),
            attribute_query: [],
            match_exp: Some(
              @core.BoolExp::atom(
                "tier",
                @core.MatchOp::eq(Json::string("gold")),
              ),
            ),
            callback_name: None,
          }),
        ),
      ),
    ])
    let mid2 = @core.Entity::new("MidNode2", properties=[
      @core.Property::string("label"),
    ])
    let grand2 = @core.Entity::new("GrandNode2", properties=[
      @core.Property::string("label"),
      @core.Property::string(
        "tier",
        nullable=true,
        computation=Some(
          @core.ComputationSpec::StateMachine(
            @core.StateMachineSpec::new(
              states=tier_nodes,
              transfers=tier_transfers,
              initial_state="silver",
            ),
          ),
        ),
      ),
    ])
    let gold_view = @core.Entity::filtered(
      "GoldGrandView",
      base_entity="GrandNode2",
      match_exp=@core.BoolExp::atom(
        "tier",
        @core.MatchOp::eq(Json::string("gold")),
      ),
    )
    let tier_cmd = @core.Entity::new("TierCmd", properties=[
      @core.Property::string("grand_id"),
      @core.Property::string("action"),
    ])
    let parent2 = @core.Entity::new(
      "ZParent2",
      properties=[@core.Property::string("code")],
      computation=Some(
        @core.ComputationSpec::Transform({
          track: @core.TransformTrack::DataTrack(record_name="AOwner2", attribute_query=[
            "code",
          ]),
          callback_name: cb_name,
          async_config: None,
        }),
      ),
    )
    let owner_grand_rel = @core.Relation::new(
      name=Some("AOwner2Grand"),
      source="AOwner2",
      source_property="grands",
      target="GrandNode2",
      target_property="owner",
      cardinality=@core.Cardinality::OneToMany,
    )
    let p_mid_rel = @core.Relation::new(
      name=Some("ZParent2Mid"),
      source="ZParent2",
      source_property="mids",
      target="MidNode2",
      target_property="parent",
      cardinality=@core.Cardinality::OneToMany,
      is_target_reliance=true,
    )
    let mid_grand_rel = @core.Relation::new(
      name=Some("Mid2Grand"),
      source="MidNode2",
      source_property="grands",
      target="GrandNode2",
      target_property="mid",
      cardinality=@core.Cardinality::OneToMany,
      is_target_reliance=true,
    )
    let global_gold_cnt = @core.RealDictionary::new(
      "aGlobalGoldCount",
      @core.ScalarType::Int,
      computation=Some(
        @core.ComputationSpec::Count({
          record_name: "GoldGrandView",
          property_name: None,
          attribute_query: [],
          match_exp: None,
          callback_name: None,
        }),
      ),
    )
    @core.Schema::new(
      entities=[owner2, mid2, grand2, gold_view, tier_cmd, parent2],
      relations=[owner_grand_rel, p_mid_rel, mid_grand_rel],
      dictionaries=[global_gold_cnt],
    )
  }

  let s_2h1 = build_2hop_star_schema("parent_v1", true)
  let c_2h1 = @runtime.Controller::new(s_2h1, driver, clock~)
  @computations.register_builtin_computations_on_controller(
    c_2h1,
    callbacks=Some(make_probe_e_cbs()),
  )
  let _ = engine.setup(c_2h1, options=SetupMigrationOptions::install())
  let o2_keep = c_2h1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("AOwner2", Map([("code", @driver.SqlValue::Text("keep"))]))
  let o2_keep_id = o2_keep.id().unwrap_or("")
  let _ = c_2h1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("AOwner2", Map([("code", @driver.SqlValue::Text("drop"))]))
  let mut p2_keep_id = ""
  let mut p2_drop_id = ""
  for p in c_2h1.find_records("ZParent2") {
    match p.get("code") {
      Some(@driver.SqlValue::Text("keep")) => p2_keep_id = p.id().unwrap_or("")
      Some(@driver.SqlValue::Text("drop")) => p2_drop_id = p.id().unwrap_or("")
      _ => ()
    }
  }
  let m_keep = c_2h1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("MidNode2", Map([("label", @driver.SqlValue::Text("m-keep"))]))
  let m_drop = c_2h1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("MidNode2", Map([("label", @driver.SqlValue::Text("m-drop"))]))
  let _ = c_2h1
    .test_writer(@test_support.TestCap::mint())
    .create_relation("ZParent2Mid", p2_keep_id, m_keep.id().unwrap_or(""))
  let _ = c_2h1
    .test_writer(@test_support.TestCap::mint())
    .create_relation("ZParent2Mid", p2_drop_id, m_drop.id().unwrap_or(""))
  // g1 (under keep): silver -> legacy_vip (v2 remaps legacy_vip -> gold!)
  // g2 (under drop): silver -> gold (v2 2-hop reliance deletes g2!)
  // g3 (under drop): silver -> gold (v2 2-hop reliance deletes g3!)
  let g1 = c_2h1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "GrandNode2",
      Map([("label", @driver.SqlValue::Text("g-vip-keep"))]),
    )
  let g2 = c_2h1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "GrandNode2",
      Map([("label", @driver.SqlValue::Text("g-gold-drop-1"))]),
    )
  let g3 = c_2h1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "GrandNode2",
      Map([("label", @driver.SqlValue::Text("g-gold-drop-2"))]),
    )
  let _ = c_2h1
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "Mid2Grand",
      m_keep.id().unwrap_or(""),
      g1.id().unwrap_or(""),
    )
  let _ = c_2h1
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "Mid2Grand",
      m_drop.id().unwrap_or(""),
      g2.id().unwrap_or(""),
    )
  let _ = c_2h1
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "Mid2Grand",
      m_drop.id().unwrap_or(""),
      g3.id().unwrap_or(""),
    )
  let _ = c_2h1
    .test_writer(@test_support.TestCap::mint())
    .create_relation("AOwner2Grand", o2_keep_id, g1.id().unwrap_or(""))
  let _ = c_2h1
    .test_writer(@test_support.TestCap::mint())
    .create_relation("AOwner2Grand", o2_keep_id, g2.id().unwrap_or(""))
  let _ = c_2h1
    .test_writer(@test_support.TestCap::mint())
    .create_relation("AOwner2Grand", o2_keep_id, g3.id().unwrap_or(""))
  let _ = c_2h1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "TierCmd",
      Map([
        ("grand_id", @driver.SqlValue::Text(g1.id().unwrap_or(""))),
        ("action", @driver.SqlValue::Text("vip")),
      ]),
    )
  let _ = c_2h1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "TierCmd",
      Map([
        ("grand_id", @driver.SqlValue::Text(g2.id().unwrap_or(""))),
        ("action", @driver.SqlValue::Text("promote")),
      ]),
    )
  let _ = c_2h1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "TierCmd",
      Map([
        ("grand_id", @driver.SqlValue::Text(g3.id().unwrap_or(""))),
        ("action", @driver.SqlValue::Text("promote")),
      ]),
    )
  // Before v2: g1 is legacy_vip, g2 & g3 are gold => goldGrandCount=2, aGlobalGoldCount=2
  assert_eq(
    c_2h1
    .find_one(
      "AOwner2",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(o2_keep_id)),
    )
    .unwrap()
    .get("goldGrandCount"),
    Some(@driver.SqlValue::Int(2L)),
  )
  assert_eq(
    c_2h1.get_global_value("aGlobalGoldCount"),
    Some(@driver.SqlValue::Int(2L)),
  )

  // v2: ZParent2 drops "drop" (2-hop reliance deletes g2 & g3) AND GrandNode2.tier remaps legacy_vip -> gold (StateOnly)!
  // Surviving g1 becomes gold, g2 & g3 deleted => goldGrandCount MUST converge 2 -> 1, aGlobalGoldCount MUST converge 2 -> 1!
  let s_2h2 = build_2hop_star_schema("parent_v2", false)
  let c_2h2 = @runtime.Controller::new(s_2h2, driver, clock~)
  @computations.register_builtin_computations_on_controller(
    c_2h2,
    callbacks=Some(make_probe_e_cbs()),
  )
  let diff_2h = engine.generate_migration_diff(c_2h2)
  let decs_2h = sm_test_build_decisions(
    diff_2h,
    comp_overrides=Map([("GrandNode2.tier", ComputationDecisionKind::StateOnly)]),
    state_mappings=Map([
      ("GrandNode2.tier", Map([("legacy_vip", Some("gold"))])),
    ]),
  )
  // The rows that go are listed whole: the parent, what relies on it and the links of both.
  assert_true(
    decs_2h.any(d => {
      d
      is DestructiveScope(
        data_context="entity:ZParent2",
        record_name=Some("ZParent2"),
        ids=[id],
        ..
      ) &&
      id == p2_drop_id
    }),
  )
  let appr_2h = approve_migration_diff(diff_2h, decs_2h)
  let _ = engine.migrate(
    c_2h2,
    options=MigrationOptions::new(approved_diff=Some(appr_2h)),
  )
  let rem_grands = c_2h2.find_records("GrandNode2")
  assert_eq(rem_grands.length(), 1)
  assert_eq(rem_grands[0].id(), g1.id())
  assert_eq(rem_grands[0].get("tier"), Some(@driver.SqlValue::Text("gold")))
  assert_eq(
    c_2h2
    .find_one(
      "AOwner2",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(o2_keep_id)),
    )
    .unwrap()
    .get("goldGrandCount"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    c_2h2.get_global_value("aGlobalGoldCount"),
    Some(@driver.SqlValue::Int(1L)),
  )

  // =========================================================================
  // Dependency-closure case (c): Wildcard `Transform` (`["*"]`)
  //   MUST still consume `prop:WOwner.*` so changing `WOwner.badge` dirties
  //   and precedes `AWildcardCard` (even when `AWildcardCard` is declared first!).
  // =========================================================================
  sm_reset_driver_tables(driver)
  let build_wildcard_schema = fn(badge_cb : String) -> @core.Schema raise {
    let card_ent = @core.Entity::new(
      "AWildcardCard",
      properties=[@core.Property::string("summary")],
      computation=Some(
        @core.ComputationSpec::Transform({
          track: @core.TransformTrack::DataTrack(record_name="WOwner", attribute_query=[
            "*",
          ]),
          callback_name: "card_from_owner",
          async_config: None,
        }),
      ),
    )
    let owner_ent = @core.Entity::new("WOwner", properties=[
      @core.Property::int("points"),
      @core.Property::string(
        "badge",
        nullable=true,
        computation=Some(
          @core.ComputationSpec::Custom({
            name: badge_cb,
            data_deps: [],
            event_deps: [],
            attribute_query: ["points"],
            use_last_value: false,
            async_config: None,
            config: None,
          }),
        ),
      ),
    ])
    @core.Schema::new(entities=[card_ent, owner_ent])
  }

  let make_wildcard_cbs = fn() -> @computations.ComputationCallbacks {
    let cbs = @computations.ComputationCallbacks::new()
    cbs.register_transform_data("card_from_owner", fn(_ctx, rec) {
      let b = rec.get("badge").bind(@driver.SqlValue::as_text).unwrap_or("none")
      [
        @computations.TransformRowOutput::entity(
          Map([("summary", @driver.SqlValue::Text("card:" + b))]),
        ),
      ]
    })
    cbs.register_custom_handlers(
      "badge_v1",
      @computations.CustomComputationHandlers::new(
        compute_full=Some(async fn(
          ctx,
          host_opt,
          _deps,
        ) raise @runtime.RuntimeError {
          let pts = match host_opt {
            Some(hid) => {
              let found = ctx.find_one(
                "WOwner",
                @storage.MatchExp::Eq("id", @driver.SqlValue::Text(hid)),
              )
              match found {
                Some(r) =>
                  r.get("points").bind(@driver.SqlValue::as_int).unwrap_or(0L)
                None => 0L
              }
            }
            None => 0L
          }
          @runtime.ComputationOutput::Value(
            @driver.SqlValue::Text(if pts >= 10L { "v1-pro" } else { "v1-std" }),
          )
        }),
      ),
    )
    cbs.register_custom_handlers(
      "badge_v2",
      @computations.CustomComputationHandlers::new(
        compute_full=Some(async fn(
          ctx,
          host_opt,
          _deps,
        ) raise @runtime.RuntimeError {
          let pts = match host_opt {
            Some(hid) => {
              let found = ctx.find_one(
                "WOwner",
                @storage.MatchExp::Eq("id", @driver.SqlValue::Text(hid)),
              )
              match found {
                Some(r) =>
                  r.get("points").bind(@driver.SqlValue::as_int).unwrap_or(0L)
                None => 0L
              }
            }
            None => 0L
          }
          @runtime.ComputationOutput::Value(
            @driver.SqlValue::Text(
              if pts >= 10L {
                "v2-elite"
              } else {
                "v2-basic"
              },
            ),
          )
        }),
      ),
    )
    cbs
  }

  let s_w1 = build_wildcard_schema("badge_v1")
  let c_w1 = @runtime.Controller::new(s_w1, driver, clock~)
  @computations.register_builtin_computations_on_controller(
    c_w1,
    callbacks=Some(make_wildcard_cbs()),
  )
  let _ = engine.setup(c_w1, options=SetupMigrationOptions::install())
  let _ = c_w1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("WOwner", Map([("points", @driver.SqlValue::Int(20L))]))
  let cards_w1 = c_w1.find_records("AWildcardCard")
  assert_eq(cards_w1.length(), 1)
  assert_eq(
    cards_w1[0].get("summary"),
    Some(@driver.SqlValue::Text("card:v1-pro")),
  )

  let s_w2 = build_wildcard_schema("badge_v2")
  let c_w2 = @runtime.Controller::new(s_w2, driver, clock~)
  @computations.register_builtin_computations_on_controller(
    c_w2,
    callbacks=Some(make_wildcard_cbs()),
  )
  let diff_w = engine.generate_migration_diff(c_w2)
  let appr_w = approve_migration_diff(diff_w, sm_test_build_decisions(diff_w))
  let _ = engine.migrate(
    c_w2,
    options=MigrationOptions::new(approved_diff=Some(appr_w)),
  )
  let cards_w2 = c_w2.find_records("AWildcardCard")
  assert_eq(cards_w2.length(), 1)
  assert_eq(
    cards_w2[0].get("summary"),
    Some(@driver.SqlValue::Text("card:v2-elite")),
  )
}

///|
async fn run_c2_e4_def_c10_01_regressions(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let clock = @runtime.ManualClock::new(initial_ms=1700000600000L)
  let engine = MigrationEngine::new()

  // =========================================================================
  // Sibling-isolation case (a): MergedEntity([AA_Host, ZMid]) sharing property
  //   name `cnt` MUST NOT rebound `prop:AA_Host.cnt -> prop:AllNode.cnt ->
  //   prop:ZMid.cnt` to create a spurious 2-cycle with `ZParent -> AA_Host.cnt`!
  //   After `ZParent` shrinks and reliance-deletes 1 `ZChild`, `AA_Host.cnt`
  //   MUST converge to 1 (NOT stale 2) and match a fresh-install twin!
  // =========================================================================
  sm_reset_driver_tables(driver)
  let build_v1a_schema = fn(parent_cb : String) -> @core.Schema raise {
    let aa_host = @core.Entity::new("AA_Host", properties=[
      @core.Property::string("label"),
      @core.Property::int(
        "cnt",
        nullable=true,
        computation=Some(
          @core.ComputationSpec::Count({
            record_name: "ZChild",
            property_name: Some("children"),
            attribute_query: [],
            match_exp: None,
            callback_name: None,
          }),
        ),
      ),
    ])
    let zmid = @core.Entity::new("ZMid", properties=[
      @core.Property::string("label"),
      @core.Property::int("cnt"),
    ])
    let all_node = @core.Entity::merged(
      "AllNode",
      input_entities=["AA_Host", "ZMid"],
      common_properties=[
        @core.Property::string("label"),
        @core.Property::int("cnt", nullable=true),
      ],
    )
    let zchild = @core.Entity::new("ZChild", properties=[
      @core.Property::string("tag"),
    ])
    let zparent = @core.Entity::new(
      "ZParent",
      properties=[@core.Property::int("cnt")],
      computation=Some(
        @core.ComputationSpec::Transform({
          track: @core.TransformTrack::DataTrack(record_name="ZMid", attribute_query=[
            "cnt",
          ]),
          callback_name: parent_cb,
          async_config: None,
        }),
      ),
    )
    let host_child_rel = @core.Relation::new(
      name=Some("AA_HostChild"),
      source="AA_Host",
      source_property="children",
      target="ZChild",
      target_property="host",
      cardinality=@core.Cardinality::OneToMany,
    )
    let parent_child_rel = @core.Relation::new(
      name=Some("ZParentChild"),
      source="ZParent",
      source_property="reliantChildren",
      target="ZChild",
      target_property="parent",
      cardinality=@core.Cardinality::OneToMany,
      is_target_reliance=true,
    )
    @core.Schema::new(entities=[aa_host, zmid, all_node, zchild, zparent], relations=[
      host_child_rel, parent_child_rel,
    ])
  }

  let make_v1a_cbs = fn() -> @computations.ComputationCallbacks {
    let cbs = @computations.ComputationCallbacks::new()
    cbs.register_transform_data("v1a_parent_v1", fn(_ctx, rec) {
      let c = rec.get("cnt").bind(@driver.SqlValue::as_int).unwrap_or(0L)
      [
        @computations.TransformRowOutput::entity(
          Map([("cnt", @driver.SqlValue::Int(c))]),
        ),
      ]
    })
    cbs.register_transform_data("v1a_parent_v2", fn(_ctx, rec) {
      let c = rec.get("cnt").bind(@driver.SqlValue::as_int).unwrap_or(0L)
      if c == 10L {
        [
          @computations.TransformRowOutput::entity(
            Map([("cnt", @driver.SqlValue::Int(c))]),
          ),
        ]
      } else {
        []
      }
    })
    cbs
  }

  let s_v1a_1 = build_v1a_schema("v1a_parent_v1")
  let c_v1a_1 = @runtime.Controller::new(s_v1a_1, driver, clock~)
  @computations.register_builtin_computations_on_controller(
    c_v1a_1,
    callbacks=Some(make_v1a_cbs()),
  )
  let _ = engine.setup(c_v1a_1, options=SetupMigrationOptions::install())
  let host_rec = c_v1a_1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("AA_Host", Map([("label", @driver.SqlValue::Text("host-1"))]))
  let host_id = host_rec.id().unwrap_or("")
  let _ = c_v1a_1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "ZMid",
      Map([
        ("label", @driver.SqlValue::Text("mid-keep")),
        ("cnt", @driver.SqlValue::Int(10L)),
      ]),
    )
  let _ = c_v1a_1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "ZMid",
      Map([
        ("label", @driver.SqlValue::Text("mid-drop")),
        ("cnt", @driver.SqlValue::Int(20L)),
      ]),
    )
  let mut p_keep_id = ""
  let mut p_drop_id = ""
  for p in c_v1a_1.find_records("ZParent") {
    match p.get("cnt") {
      Some(@driver.SqlValue::Int(10L)) => p_keep_id = p.id().unwrap_or("")
      Some(@driver.SqlValue::Int(20L)) => p_drop_id = p.id().unwrap_or("")
      _ => ()
    }
  }
  let c1 = c_v1a_1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("ZChild", Map([("tag", @driver.SqlValue::Text("c-keep"))]))
  let c2 = c_v1a_1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("ZChild", Map([("tag", @driver.SqlValue::Text("c-drop"))]))
  let _ = c_v1a_1
    .test_writer(@test_support.TestCap::mint())
    .create_relation("AA_HostChild", host_id, c1.id().unwrap_or(""))
  let _ = c_v1a_1
    .test_writer(@test_support.TestCap::mint())
    .create_relation("AA_HostChild", host_id, c2.id().unwrap_or(""))
  let _ = c_v1a_1
    .test_writer(@test_support.TestCap::mint())
    .create_relation("ZParentChild", p_keep_id, c1.id().unwrap_or(""))
  let _ = c_v1a_1
    .test_writer(@test_support.TestCap::mint())
    .create_relation("ZParentChild", p_drop_id, c2.id().unwrap_or(""))
  assert_eq(
    c_v1a_1
    .find_one(
      "AA_Host",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(host_id)),
    )
    .unwrap()
    .get("cnt"),
    Some(@driver.SqlValue::Int(2L)),
  )

  let s_v1a_2 = build_v1a_schema("v1a_parent_v2")
  let c_v1a_2 = @runtime.Controller::new(s_v1a_2, driver, clock~)
  @computations.register_builtin_computations_on_controller(
    c_v1a_2,
    callbacks=Some(make_v1a_cbs()),
  )
  let diff_v1a = engine.generate_migration_diff(c_v1a_2)
  let appr_v1a = approve_migration_diff(
    diff_v1a,
    sm_test_build_decisions(diff_v1a),
  )
  let _ = engine.migrate(
    c_v1a_2,
    options=MigrationOptions::new(approved_diff=Some(appr_v1a)),
  )
  assert_eq(c_v1a_2.find_records("ZParent").length(), 1)
  assert_eq(c_v1a_2.find_records("ZChild").length(), 1)
  assert_eq(
    c_v1a_2
    .find_one(
      "AA_Host",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(host_id)),
    )
    .unwrap()
    .get("cnt"),
    Some(@driver.SqlValue::Int(1L)),
  )

  // Fresh-install twin equivalence for Probe V1a
  let twin_v1a_drv = @driver.SqliteDriver::open_memory()
  let twin_v1a = @runtime.Controller::new(s_v1a_2, twin_v1a_drv, clock~)
  @computations.register_builtin_computations_on_controller(
    twin_v1a,
    callbacks=Some(make_v1a_cbs()),
  )
  let _ = engine.setup(twin_v1a, options=SetupMigrationOptions::install())
  let t_host = twin_v1a
    .test_writer(@test_support.TestCap::mint())
    .create_fact("AA_Host", Map([("label", @driver.SqlValue::Text("host-1"))]))
  let _ = twin_v1a
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "ZMid",
      Map([
        ("label", @driver.SqlValue::Text("mid-keep")),
        ("cnt", @driver.SqlValue::Int(10L)),
      ]),
    )
  let _ = twin_v1a
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "ZMid",
      Map([
        ("label", @driver.SqlValue::Text("mid-drop")),
        ("cnt", @driver.SqlValue::Int(20L)),
      ]),
    )
  let t_zps = twin_v1a.find_records("ZParent")
  assert_eq(t_zps.length(), 1)
  let t_c1 = twin_v1a
    .test_writer(@test_support.TestCap::mint())
    .create_fact("ZChild", Map([("tag", @driver.SqlValue::Text("c-keep"))]))
  let _ = twin_v1a
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "AA_HostChild",
      t_host.id().unwrap_or(""),
      t_c1.id().unwrap_or(""),
    )
  let _ = twin_v1a
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "ZParentChild",
      t_zps[0].id().unwrap_or(""),
      t_c1.id().unwrap_or(""),
    )
  assert_eq(
    twin_v1a
    .find_one(
      "AA_Host",
      @storage.MatchExp::Eq(
        "id",
        @driver.SqlValue::Text(t_host.id().unwrap_or("")),
      ),
    )
    .unwrap()
    .get("cnt"),
    c_v1a_2
    .find_one(
      "AA_Host",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(host_id)),
    )
    .unwrap()
    .get("cnt"),
  )
  @driver.DatabaseDriver::close(twin_v1a_drv)

  // =========================================================================
  // Sibling-isolation case (b): MergedEntity([SideA, SideB]) when ONLY SideA
  //   changes MUST NOT rebound `deleting_records: SideA -> Combined -> SideB`
  //   to falsely dirty untouched sibling `SideB.asyncNote` (or require an
  //   `AsyncCompletionHandler`), while a consumer of `Combined` (`combinedCount`)
  //   IS properly dirtied and converged!
  // =========================================================================
  sm_reset_driver_tables(driver)
  let build_v1b_schema = fn(side_a_cb : String) -> @core.Schema raise {
    let seed_a = @core.Entity::new("SeedA", properties=[
      @core.Property::string("code"),
    ])
    let side_a = @core.Entity::new(
      "SideA",
      properties=[@core.Property::string("title")],
      computation=Some(
        @core.ComputationSpec::Transform({
          track: @core.TransformTrack::DataTrack(record_name="SeedA", attribute_query=[
            "code",
          ]),
          callback_name: side_a_cb,
          async_config: None,
        }),
      ),
    )
    let side_b = @core.Entity::new("SideB", properties=[
      @core.Property::string("title"),
      @core.Property::string(
        "asyncNote",
        nullable=true,
        computation=Some(
          @core.ComputationSpec::Custom({
            name: "side_b_async",
            data_deps: [],
            event_deps: [],
            attribute_query: ["title"],
            use_last_value: false,
            async_config: Some(
              @core.AsyncConfig::new(task_record_name="SideBAsyncTasks"),
            ),
            config: None,
          }),
        ),
      ),
    ])
    let combined = @core.Entity::merged(
      "CombinedSide",
      input_entities=["SideA", "SideB"],
      common_properties=[@core.Property::string("title")],
    )
    let combined_cnt = @core.RealDictionary::new(
      "combinedSideCount",
      @core.ScalarType::Int,
      computation=Some(
        @core.ComputationSpec::Count({
          record_name: "CombinedSide",
          property_name: None,
          attribute_query: [],
          match_exp: None,
          callback_name: None,
        }),
      ),
    )
    @core.Schema::new(entities=[seed_a, side_a, side_b, combined], dictionaries=[
      combined_cnt,
    ])
  }

  let make_v1b_cbs = fn() -> @computations.ComputationCallbacks {
    let cbs = @computations.ComputationCallbacks::new()
    cbs.register_transform_data("side_a_v1", fn(_ctx, rec) {
      let code = rec.get("code").bind(@driver.SqlValue::as_text).unwrap_or("")
      [
        @computations.TransformRowOutput::entity(
          Map([("title", @driver.SqlValue::Text("a:" + code))]),
        ),
      ]
    })
    cbs.register_transform_data("side_a_v2", fn(_ctx, rec) {
      let code = rec.get("code").bind(@driver.SqlValue::as_text).unwrap_or("")
      if code == "keep" {
        [
          @computations.TransformRowOutput::entity(
            Map([("title", @driver.SqlValue::Text("a2:" + code))]),
          ),
        ]
      } else {
        []
      }
    })
    cbs.register_custom_handlers(
      "side_b_async",
      @computations.CustomComputationHandlers::new(
        compute_full=Some(fn(_ctx, _hid, _deps) {
          @runtime.ComputationOutput::Value(
            @driver.SqlValue::Text("synced-note"),
          )
        }),
      ),
    )
    cbs
  }

  let s_v1b_1 = build_v1b_schema("side_a_v1")
  let c_v1b_1 = @runtime.Controller::new(s_v1b_1, driver, clock~)
  @computations.register_builtin_computations_on_controller(
    c_v1b_1,
    callbacks=Some(make_v1b_cbs()),
  )
  let _ = engine.setup(c_v1b_1, options=SetupMigrationOptions::install())
  let _ = c_v1b_1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("SeedA", Map([("code", @driver.SqlValue::Text("keep"))]))
  let _ = c_v1b_1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("SeedA", Map([("code", @driver.SqlValue::Text("drop"))]))
  let sb = c_v1b_1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("SideB", Map([("title", @driver.SqlValue::Text("b-1"))]))
  let sb_id = sb.id().unwrap_or("")
  assert_eq(c_v1b_1.find_records("SideA").length(), 2)
  assert_eq(
    c_v1b_1.get_global_value("combinedSideCount"),
    Some(@driver.SqlValue::Int(3L)),
  )

  let s_v1b_2 = build_v1b_schema("side_a_v2")
  let c_v1b_2 = @runtime.Controller::new(s_v1b_2, driver, clock~)
  @computations.register_builtin_computations_on_controller(
    c_v1b_2,
    callbacks=Some(make_v1b_cbs()),
  )
  let diff_v1b = engine.generate_migration_diff(c_v1b_2)
  // MUST NOT require AsyncCompletionHandler for untouched sibling SideB.asyncNote!
  for req in diff_v1b.required_decisions {
    match req {
      MigrationDecisionRequirement::AsyncCompletionHandler(data_context~, ..) =>
        fail(
          "Untouched sibling falsely required AsyncCompletionHandler: " +
          data_context,
        )
      _ => ()
    }
  }
  let appr_v1b = approve_migration_diff(
    diff_v1b,
    sm_test_build_decisions(diff_v1b),
  )
  // Succeeds with ZERO async handlers!
  let _ = engine.migrate(
    c_v1b_2,
    options=MigrationOptions::new(approved_diff=Some(appr_v1b)),
  )
  assert_eq(c_v1b_2.find_records("SideA").length(), 1)
  assert_eq(
    c_v1b_2
    .find_one(
      "SideB",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(sb_id)),
    )
    .unwrap()
    .get("asyncNote"),
    Some(@driver.SqlValue::Text("synced-note")),
  )
  // Downward propagation into CombinedSide still works: 1 SideA + 1 SideB = 2!
  assert_eq(
    c_v1b_2.get_global_value("combinedSideCount"),
    Some(@driver.SqlValue::Int(2L)),
  )

  // =========================================================================
  // Sibling-isolation case (c): MergedRelation([RelA, RelB]) sibling isolation:
  //   - Modifying `RelA.weight` (StateOnly + StateGraphMapping OR Custom)
  //     MUST propagate downward to `AllLinks` (`Summation(AllLinks, weight)`),
  //     and MUST NOT rebound across `AllLinks` to dirty untouched sibling
  //     `RelB.asyncTag` (no false `AsyncCompletionHandler`)!
  // =========================================================================
  sm_reset_driver_tables(driver)
  let build_merged_rel_schema = fn(rel_a_cb : String) -> @core.Schema raise {
    let org = @core.Entity::new("MROrg", properties=[
      @core.Property::string("name"),
    ])
    let usr = @core.Entity::new("MRUser", properties=[
      @core.Property::string("name"),
    ])
    let rel_a = @core.Relation::new(
      name=Some("RelA"),
      source="MROrg",
      source_property="linksA",
      target="MRUser",
      target_property="orgsA",
      cardinality=@core.Cardinality::ManyToMany,
      properties=[
        @core.Property::int("baseScore"),
        @core.Property::int(
          "weight",
          nullable=true,
          computation=Some(
            @core.ComputationSpec::Custom({
              name: rel_a_cb,
              data_deps: [],
              event_deps: [],
              attribute_query: ["baseScore"],
              use_last_value: false,
              async_config: None,
              config: None,
            }),
          ),
        ),
      ],
    )
    let rel_b = @core.Relation::new(
      name=Some("RelB"),
      source="MROrg",
      source_property="linksB",
      target="MRUser",
      target_property="orgsB",
      cardinality=@core.Cardinality::ManyToMany,
      properties=[
        @core.Property::int("weight"),
        @core.Property::string(
          "asyncTag",
          nullable=true,
          computation=Some(
            @core.ComputationSpec::Custom({
              name: "rel_b_async",
              data_deps: [],
              event_deps: [],
              attribute_query: ["weight"],
              use_last_value: false,
              async_config: Some(
                @core.AsyncConfig::new(task_record_name="RelBAsyncTasks"),
              ),
              config: None,
            }),
          ),
        ),
      ],
    )
    let all_links = @core.Relation::merged(
      name="AllLinks",
      input_relations=["RelA", "RelB"],
      source="MROrg",
      source_property="allLinks",
      target="MRUser",
      target_property="allOrgs",
      cardinality=@core.Cardinality::ManyToMany,
      common_properties=[@core.Property::int("weight", nullable=true)],
    )
    let total_weight = @core.RealDictionary::new(
      "allLinksTotalWeight",
      @core.ScalarType::Float,
      computation=Some(
        @core.ComputationSpec::Summation({
          record_name: "AllLinks",
          property_name: None,
          attribute_query: [],
          value_field: "weight",
          match_exp: None,
          callback_name: None,
        }),
      ),
    )
    @core.Schema::new(
      entities=[org, usr],
      relations=[rel_a, rel_b, all_links],
      dictionaries=[total_weight],
    )
  }

  let make_mr_cbs = fn() -> @computations.ComputationCallbacks {
    let cbs = @computations.ComputationCallbacks::new()
    cbs.register_custom_handlers(
      "rel_a_w1",
      @computations.CustomComputationHandlers::new(
        compute_full=Some(async fn(
          ctx,
          host_opt,
          _deps,
        ) raise @runtime.RuntimeError {
          let base = match host_opt {
            Some(hid) => {
              let found = ctx.find_relation_by_id("RelA", hid)
              match found {
                Some(r) =>
                  r
                  .get("baseScore")
                  .bind(@driver.SqlValue::as_int)
                  .unwrap_or(0L)
                None => 0L
              }
            }
            None => 0L
          }
          @runtime.ComputationOutput::Value(@driver.SqlValue::Int(base))
        }),
      ),
    )
    cbs.register_custom_handlers(
      "rel_a_w2",
      @computations.CustomComputationHandlers::new(
        compute_full=Some(async fn(
          ctx,
          host_opt,
          _deps,
        ) raise @runtime.RuntimeError {
          let base = match host_opt {
            Some(hid) => {
              let found = ctx.find_relation_by_id("RelA", hid)
              match found {
                Some(r) =>
                  r
                  .get("baseScore")
                  .bind(@driver.SqlValue::as_int)
                  .unwrap_or(0L)
                None => 0L
              }
            }
            None => 0L
          }
          @runtime.ComputationOutput::Value(@driver.SqlValue::Int(base * 3L))
        }),
      ),
    )
    cbs.register_custom_handlers(
      "rel_b_async",
      @computations.CustomComputationHandlers::new(
        compute_full=Some(fn(_ctx, _hid, _deps) {
          @runtime.ComputationOutput::Value(@driver.SqlValue::Text("b-ok"))
        }),
      ),
    )
    cbs
  }

  let s_mr1 = build_merged_rel_schema("rel_a_w1")
  let c_mr1 = @runtime.Controller::new(s_mr1, driver, clock~)
  @computations.register_builtin_computations_on_controller(
    c_mr1,
    callbacks=Some(make_mr_cbs()),
  )
  let _ = engine.setup(c_mr1, options=SetupMigrationOptions::install())
  let org_r = c_mr1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("MROrg", Map([("name", @driver.SqlValue::Text("org1"))]))
  let usr_r = c_mr1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("MRUser", Map([("name", @driver.SqlValue::Text("u1"))]))
  let _ = c_mr1
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "RelA",
      org_r.id().unwrap_or(""),
      usr_r.id().unwrap_or(""),
      properties=Map([("baseScore", @driver.SqlValue::Int(5L))]),
    )
  let rb = c_mr1
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "RelB",
      org_r.id().unwrap_or(""),
      usr_r.id().unwrap_or(""),
      properties=Map([("weight", @driver.SqlValue::Int(7L))]),
    )
  let rb_id = rb.id().unwrap_or("")
  // v1: RelA.weight=5, RelB.weight=7 => allLinksTotalWeight=12.0
  assert_eq(
    c_mr1.get_global_value("allLinksTotalWeight"),
    Some(@driver.SqlValue::Float(12.0)),
  )

  let s_mr2 = build_merged_rel_schema("rel_a_w2")
  let c_mr2 = @runtime.Controller::new(s_mr2, driver, clock~)
  @computations.register_builtin_computations_on_controller(
    c_mr2,
    callbacks=Some(make_mr_cbs()),
  )
  let diff_mr = engine.generate_migration_diff(c_mr2)
  // MUST NOT falsely dirty untouched sibling RelB.asyncTag via MergedRelation AllLinks!
  for req in diff_mr.required_decisions {
    match req {
      MigrationDecisionRequirement::AsyncCompletionHandler(data_context~, ..) =>
        fail(
          "Untouched sibling RelB falsely required AsyncCompletionHandler: " +
          data_context,
        )
      _ => ()
    }
  }
  let appr_mr = approve_migration_diff(
    diff_mr,
    sm_test_build_decisions(diff_mr),
  )
  let _ = engine.migrate(
    c_mr2,
    options=MigrationOptions::new(approved_diff=Some(appr_mr)),
  )
  // v2: RelA.weight=15, RelB.weight=7 => allLinksTotalWeight=22.0, RelB.asyncTag untouched!
  assert_eq(
    c_mr2.get_global_value("allLinksTotalWeight"),
    Some(@driver.SqlValue::Float(22.0)),
  )
  let rb_after = c_mr2.find_relations("RelB")
  assert_eq(rb_after.length(), 1)
  assert_eq(rb_after[0].id(), Some(rb_id))
  assert_eq(rb_after[0].get("asyncTag"), Some(@driver.SqlValue::Text("b-ok")))
}

///|
async test "StateMachine state-graph migration remapping, compute_value alignment, event-rebuild integration, and persisted-state legality guard on SQLite and real PostgreSQL" {
  let sqlite_drv = @driver.SqliteDriver::open_memory()
  run_c2_e3_suite(sqlite_drv)
  @driver.DatabaseDriver::close(sqlite_drv)

  @driver.with_isolated_pg_db("q07_c2_e3", async fn(pg_drv) {
    run_c2_e3_suite(pg_drv)
  })
}

///|
async test "cascade-aware destructive deletion scope simulation, approval necessity invariant, and runtime bidirectional audit on SQLite and real PostgreSQL" {
  let sqlite_drv = @driver.SqliteDriver::open_memory()
  run_c2_e4_suite(sqlite_drv)
  @driver.DatabaseDriver::close(sqlite_drv)

  @driver.with_isolated_pg_db("q07_c2_e4", async fn(pg_drv) {
    run_c2_e4_suite(pg_drv)
  })
}
