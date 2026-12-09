///|
fn build_default_decisions(
  diff : @migration.MigrationDiff,
  event_handler_ref~ : String = "default_event_handler",
  async_handler_ref~ : String = "default_async_handler",
) -> Array[@migration.MigrationDecision] {
  let decisions : Array[@migration.MigrationDecision] = []
  for req in diff.required_decisions {
    match req {
      @migration.MigrationDecisionRequirement::Computation(
        id~,
        data_context~,
        recommended_decision~,
        reason~,
      ) =>
        decisions.push(
          @migration.MigrationDecision::Computation(
            id~,
            data_context~,
            decision=recommended_decision,
            reason~,
          ),
        )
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
      ) =>
        decisions.push(
          @migration.MigrationDecision::EventRebuildHandler(
            data_context~,
            handler_ref=event_handler_ref,
            reason~,
          ),
        )
      @migration.MigrationDecisionRequirement::StateGraphMapping(
        data_context~,
        removed_state_names~,
        reason~,
        ..
      ) => {
        let mapping : Map[String, String?] = Map([])
        for rem in removed_state_names {
          mapping.set(rem, None)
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
            handler_ref=async_handler_ref,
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
fn make_default_test_handlers() -> @migration.MigrationHandlers {
  let er : Map[String, @migration.EventRebuildHandlerFn] = Map([])
  er.set("default_event_handler", fn(_ctx) {
    Some(@driver.SqlValue::Text("rebuilt"))
  })
  let ac : Map[String, @migration.AsyncCompletionHandlerFn] = Map([])
  ac.set("default_async_handler", fn(_ctx) { Some(@driver.SqlValue::Int(1L)) })
  @migration.MigrationHandlers::new(event_rebuild=er, async_completion=ac)
}

///|
async fn reset_driver_tables(driver : &@driver.DatabaseDriver) -> Unit {
  match driver.dialect() {
    @driver.Dialect::Sqlite => {
      let rows = driver.query(
        "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%'",
        [],
      )
      let _ = driver.execute("PRAGMA foreign_keys = OFF", [])
      for row in rows {
        match row.get("name") {
          Some(@driver.SqlValue::Text(tname)) => {
            let _ = driver.execute("DROP TABLE IF EXISTS \"" + tname + "\"", [])
          }
          _ => ()
        }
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
fn make_controller_with_builtins(
  driver : &@driver.DatabaseDriver,
  schema : @core.Schema,
) -> @runtime.Controller {
  let ctrl = @runtime.Controller::new(schema, driver)
  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_transform_data("identity_tx", fn(_ctx, rec) {
    let fields : Map[String, @driver.SqlValue] = Map([])
    match rec.get("name") {
      Some(v) => fields.set("label", v)
      None => fields.set("label", @driver.SqlValue::Text("default"))
    }
    [@computations.TransformRowOutput::entity(fields)]
  })
  cbs.register_transform_data("link_tx", fn(_ctx, rec) {
    let src = rec.id().unwrap_or("")
    [@computations.TransformRowOutput::relation(source_id=src, target_id=src)]
  })
  cbs.register_transform_event("event_tx", fn(_ctx, _ev) { [] })
  cbs.register_transform_event_property("event_prop_tx", fn(
    _ctx,
    _ev,
    _hid,
    _last,
  ) {
    Some(@driver.SqlValue::Int(0L))
  })
  cbs.register_realtime_value("rt_val", fn(_ctx, now, _deps) {
    @driver.SqlValue::Int(now)
  })
  cbs.register_dictionary_compute("dict_cb", fn(_ctx, _deps) {
    @driver.SqlValue::Int(1L)
  })
  cbs.register_custom_handlers(
    "async_scorer",
    @computations.CustomComputationHandlers::new(
      compute_full=Some(fn(_ctx, _hid, _deps) {
        @runtime.ComputationOutput::Value(@driver.SqlValue::Int(10L))
      }),
    ),
  )
  @computations.register_builtin_computations_on_controller(
    ctrl,
    callbacks=Some(cbs),
  )
  ctrl
}

///|
async fn run_c1_d1_suite(driver : &@driver.DatabaseDriver) -> Unit {
  let engine = @migration.MigrationEngine::new()

  // =========================================================================
  // 1. Missing baseline error (MigrationBaseline)
  // =========================================================================
  reset_driver_tables(driver)
  let _ = driver.execute("CREATE TABLE legacy_data (id TEXT PRIMARY KEY)", [])
  let simple_schema = @core.Schema::new(entities=[
    @core.Entity::new("Item", properties=[@core.Property::string("name")]),
  ])
  let legacy_ctrl = make_controller_with_builtins(driver, simple_schema)
  let mut got_baseline_on_diff = false
  try {
    let _ = engine.generate_migration_diff(legacy_ctrl)
  } catch {
    @migration.MigrationError::MigrationBaseline(..) =>
      got_baseline_on_diff = true
    err =>
      fail(
        "expected MigrationBaseline on generate_migration_diff, got: " +
        err.message(),
      )
  }
  assert_true(got_baseline_on_diff)

  let mut got_baseline_on_validate = false
  try {
    let _ = engine.validate_approved_diff(legacy_ctrl, None)
  } catch {
    @migration.MigrationError::MigrationBaseline(..) =>
      got_baseline_on_validate = true
    err =>
      fail(
        "expected MigrationBaseline on validate_approved_diff, got: " +
        err.message(),
      )
  }
  assert_true(got_baseline_on_validate)

  // =========================================================================
  // 2. Comprehensive structural/property/relation/dict/filtered/constraint/
  //    computation diffing, determinism, dry-run immutability, provisional vs
  //    final compatibility, and live constraint fingerprint drift
  // =========================================================================
  reset_driver_tables(driver)
  let user_v1 = @core.Entity::new(
    "User",
    properties=[
      @core.Property::string("email", nullable=false),
      @core.Property::string("status"),
      @core.Property::int("score", nullable=true),
    ],
    identity=Some(@core.EntityIdentity::new("user_ident", ["email"])),
    constraints=[
      @core.UniqueConstraint::new(
        "active_email_uq",
        ["email"],
        where_clause=Some(
          @core.BoolExp::atom(
            "status",
            @core.MatchOp::Eq(Json::string("active")),
          ),
        ),
      ),
      @core.UniqueConstraint::new("drop_me_uq", ["status", "email"]),
    ],
    non_null_constraints=[@core.NonNullConstraint::new("email_nn", "email")],
  )
  let active_users_v1 = @core.Entity::filtered(
    "ActiveUser",
    base_entity="User",
    match_exp=@core.BoolExp::atom(
      "status",
      @core.MatchOp::Eq(Json::string("active")),
    ),
  )
  let team_v1 = @core.Entity::new("Team", properties=[
    @core.Property::string("name"),
  ])
  let membership_v1 = @core.Relation::new(
    name=Some("UserTeam"),
    source="User",
    source_property="teams",
    target="Team",
    target_property="members",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[@core.Property::string("role", nullable=true)],
  )
  let admin_membership_v1 = @core.Relation::filtered(
    name="AdminUserTeam",
    base_relation="UserTeam",
    source="User",
    source_property="adminTeams",
    target="Team",
    target_property="admins",
    cardinality=@core.Cardinality::ManyToMany,
    match_exp=@core.BoolExp::atom(
      "role",
      @core.MatchOp::Eq(Json::string("admin")),
    ),
  )
  let active_count_v1 = @core.RealDictionary::new(
    "activeUserCount",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(
        @core.CountSpec::new(record_name="ActiveUser"),
      ),
    ),
  )
  let total_score_v1 = @core.RealDictionary::new(
    "totalUserScore",
    @core.ScalarType::Float,
    computation=Some(
      @core.ComputationSpec::Summation({
        record_name: "User",
        property_name: None,
        value_field: "score",
        match_exp: None,
        attribute_query: [],
        callback_name: None,
      }),
    ),
  )
  let every_active_v1 = @core.RealDictionary::new(
    "everyActive",
    @core.ScalarType::Boolean,
    computation=Some(
      @core.ComputationSpec::Every({
        record_name: "User",
        property_name: None,
        not_empty: false,
        match_exp: Some(
          @core.BoolExp::atom(
            "status",
            @core.MatchOp::Eq(Json::string("active")),
          ),
        ),
        attribute_query: [],
        callback_name: None,
      }),
    ),
  )
  let avg_score_v1 = @core.RealDictionary::new(
    "avgScore",
    @core.ScalarType::Float,
    computation=Some(
      @core.ComputationSpec::Average({
        record_name: "User",
        property_name: None,
        value_field: "score",
        match_exp: None,
        attribute_query: [],
        callback_name: None,
      }),
    ),
  )
  let schema_v1 = @core.Schema::new(
    entities=[user_v1, active_users_v1, team_v1],
    relations=[membership_v1, admin_membership_v1],
    dictionaries=[
      active_count_v1, total_score_v1, every_active_v1, avg_score_v1,
    ],
  )
  let c1 = make_controller_with_builtins(driver, schema_v1)
  let _ = engine.setup(c1, options=@migration.SetupMigrationOptions::install())

  // 2a. Purely additive compatible v2 (new entity, new nullable property without default,
  //     new constraint on NEW entity only) -> provisional & final compatible == true
  let user_v2_compat = @core.Entity::new(
    "User",
    properties=[
      @core.Property::string("email", nullable=false),
      @core.Property::string("status"),
      @core.Property::int("score", nullable=true),
      @core.Property::string("bio", nullable=true),
    ],
    identity=Some(@core.EntityIdentity::new("user_ident", ["email"])),
    constraints=[
      @core.UniqueConstraint::new(
        "active_email_uq",
        ["email"],
        where_clause=Some(
          @core.BoolExp::atom(
            "status",
            @core.MatchOp::Eq(Json::string("active")),
          ),
        ),
      ),
      @core.UniqueConstraint::new("drop_me_uq", ["status", "email"]),
    ],
    non_null_constraints=[@core.NonNullConstraint::new("email_nn", "email")],
  )
  let audit_v2 = @core.Entity::new(
    "AuditLog",
    properties=[@core.Property::string("code", nullable=false)],
    constraints=[@core.UniqueConstraint::new("audit_code_uq", ["code"])],
  )
  let schema_v2_compat = @core.Schema::new(
    entities=[user_v2_compat, active_users_v1, team_v1, audit_v2],
    relations=[membership_v1, admin_membership_v1],
    dictionaries=[
      active_count_v1, total_score_v1, every_active_v1, avg_score_v1,
    ],
  )
  let c2_compat = make_controller_with_builtins(driver, schema_v2_compat)
  let diff_compat_a = engine.generate_migration_diff(c2_compat)
  let diff_compat_b = engine.generate_migration_diff(c2_compat)
  // Determinism check
  assert_eq(diff_compat_a.diff_hash, diff_compat_b.diff_hash)
  assert_eq(diff_compat_a.changes, diff_compat_b.changes)
  assert_eq(diff_compat_a.required_decisions, diff_compat_b.required_decisions)
  assert_true(diff_compat_a.compatibility.compatible)
  assert_eq(diff_compat_a.summary.blocking_change_count, 0)
  // Dry-run immutability: stored manifest must still be v1
  let stored_after_diff = @migration.load_migration_manifest(driver).unwrap()
  assert_eq(stored_after_diff.model_hash, diff_compat_a.from_model_hash)
  // Approve and validate compatible diff
  let approved_compat = @migration.approve_migration_diff(
    diff_compat_a,
    build_default_decisions(diff_compat_a),
  )
  let plan_compat = engine.validate_approved_diff(
    c2_compat,
    Some(approved_compat),
  )
  assert_true(plan_compat.final_compatibility.compatible)

  // 2b. Function-version bump on existing computation: provisional incompatible,
  //     final compatible ONLY when approved as Unchanged!
  let engine_fn_v2 = @migration.MigrationEngine::new(
    function_versions=Map([("global:totalUserScore", "v2")]),
  )
  let c_fn_v2 = make_controller_with_builtins(driver, schema_v1)
  let diff_fn = engine_fn_v2.generate_migration_diff(c_fn_v2)
  assert_false(diff_fn.compatibility.compatible)
  let plan_unchanged = engine_fn_v2.validate_approved_diff(
    c_fn_v2,
    Some(
      @migration.approve_migration_diff(diff_fn, [
        @migration.MigrationDecision::Computation(
          id="global:totalUserScore",
          data_context="global:totalUserScore",
          decision=@migration.ComputationDecisionKind::Unchanged,
          reason="refactor only",
        ),
      ]),
    ),
  )
  assert_true(plan_unchanged.final_compatibility.compatible)
  assert_eq(plan_unchanged.rebuild_plan.length(), 0)
  let plan_changed = engine_fn_v2.validate_approved_diff(
    c_fn_v2,
    Some(
      @migration.approve_migration_diff(diff_fn, [
        @migration.MigrationDecision::Computation(
          id="global:totalUserScore",
          data_context="global:totalUserScore",
          decision=@migration.ComputationDecisionKind::Changed,
          reason="semantic change",
        ),
      ]),
    ),
  )
  assert_false(plan_changed.final_compatibility.compatible)
  assert_eq(plan_changed.rebuild_plan.length(), 1)

  // 2c. Rich diff: filtered entity + filtered relation predicate changes -> downstream rebuild propagation,
  //     new fact property with default -> incompatible, constraint removal (Unique + NonNull) +
  //     redefinition (PartialUnique + Entity.identity), Every.not_empty arg change
  let user_v2_rich = @core.Entity::new(
    "User",
    properties=[
      @core.Property::string("email", nullable=false),
      @core.Property::string("status"),
      @core.Property::int("score", nullable=true),
      @core.Property::string(
        "tier",
        nullable=true,
        default_value=Some(
          @core.DefaultValueSpec::Literal(Json::string("free")),
        ),
      ),
    ],
    // Redefined Entity.identity with same name "user_ident" over different properties
    identity=Some(@core.EntityIdentity::new("user_ident", ["email", "status"])),
    constraints=[
      // Redefined predicate for same constraint name active_email_uq
      @core.UniqueConstraint::new(
        "active_email_uq",
        ["email"],
        where_clause=Some(
          @core.BoolExp::atom(
            "status",
            @core.MatchOp::Eq(Json::string("verified")),
          ),
        ),
      ),
      // drop_me_uq removed!
      // new_score_uq added on existing table!
      @core.UniqueConstraint::new("new_score_uq", ["score"]),
    ],
    // email_nn NonNullConstraint removed!
    non_null_constraints=[],
  )
  let active_users_v2 = @core.Entity::filtered(
    "ActiveUser",
    base_entity="User",
    match_exp=@core.BoolExp::atom(
      "status",
      @core.MatchOp::Eq(Json::string("verified")),
    ),
  )
  let admin_membership_v2 = @core.Relation::filtered(
    name="AdminUserTeam",
    base_relation="UserTeam",
    source="User",
    source_property="adminTeams",
    target="Team",
    target_property="admins",
    cardinality=@core.Cardinality::ManyToMany,
    match_exp=@core.BoolExp::atom(
      "role",
      @core.MatchOp::Eq(Json::string("owner")),
    ),
  )
  let every_active_v2 = @core.RealDictionary::new(
    "everyActive",
    @core.ScalarType::Boolean,
    computation=Some(
      @core.ComputationSpec::Every({
        record_name: "User",
        property_name: None,
        not_empty: true,
        match_exp: Some(
          @core.BoolExp::atom(
            "status",
            @core.MatchOp::Eq(Json::string("active")),
          ),
        ),
        attribute_query: [],
        callback_name: None,
      }),
    ),
  )
  let schema_v2_rich = @core.Schema::new(
    entities=[user_v2_rich, active_users_v2, team_v1],
    relations=[membership_v1, admin_membership_v2],
    dictionaries=[
      active_count_v1, total_score_v1, every_active_v2, avg_score_v1,
    ],
  )
  let c2_rich = make_controller_with_builtins(driver, schema_v2_rich)
  let diff_rich = engine.generate_migration_diff(c2_rich)
  assert_false(diff_rich.compatibility.compatible)
  // Verify FilteredPredicate changes (entity + relation), Every.not_empty change, and
  // 4 ConstraintRemoval requirements (PartialUnique redefined, Unique removed, EntityIdentity redefined, NonNull removed)
  let mut saw_filtered_pred = false
  let mut saw_filtered_rel_pred = false
  let mut saw_every_changed = false
  let mut constraint_removal_count = 0
  let mut saw_nonnull_removal = false
  let mut saw_identity_redef = false
  for ch in diff_rich.changes {
    match ch {
      @migration.MigrationChange::FilteredPredicate(
        record_name="ActiveUser",
        is_relation=false,
        ..
      ) => saw_filtered_pred = true
      @migration.MigrationChange::FilteredPredicate(
        record_name="AdminUserTeam",
        is_relation=true,
        ..
      ) => saw_filtered_rel_pred = true
      @migration.MigrationChange::Computation(
        id="global:everyActive",
        change_type=@migration.ComputationChangeType::Changed,
        ..
      ) => saw_every_changed = true
      _ => ()
    }
  }
  for req in diff_rich.required_decisions {
    match req {
      @migration.MigrationDecisionRequirement::ConstraintRemoval(
        constraint_kind~,
        ..
      ) => {
        constraint_removal_count = constraint_removal_count + 1
        if constraint_kind == @storage.ManagedConstraintKind::NonNull {
          saw_nonnull_removal = true
        }
        if constraint_kind == @storage.ManagedConstraintKind::EntityIdentity {
          saw_identity_redef = true
        }
      }
      _ => ()
    }
  }
  assert_true(saw_filtered_pred)
  assert_true(saw_filtered_rel_pred)
  assert_true(saw_every_changed)
  assert_true(saw_nonnull_removal)
  assert_true(saw_identity_redef)
  assert_eq(constraint_removal_count, 4)

  // Validation rejection tests on diff_rich:
  // (a) None approved_diff
  let mut rejected_none = false
  try {
    let _ = engine.validate_approved_diff(c2_rich, None)
  } catch {
    @migration.MigrationError::InvalidApprovedDiff(..) => rejected_none = true
    err => fail("expected InvalidApprovedDiff for None, got: " + err.message())
  }
  assert_true(rejected_none)

  // (b) Generated (not Approved) status
  let mut rejected_unapproved = false
  try {
    let _ = engine.validate_approved_diff(c2_rich, Some(diff_rich))
  } catch {
    @migration.MigrationError::InvalidApprovedDiff(..) =>
      rejected_unapproved = true
    err =>
      fail(
        "expected InvalidApprovedDiff for Generated status, got: " +
        err.message(),
      )
  }
  assert_true(rejected_unapproved)

  let rich_decisions = build_default_decisions(diff_rich)
  let approved_rich = @migration.approve_migration_diff(
    diff_rich, rich_decisions,
  )

  // (c) Stale from_model_hash (with valid diff_hash for the stale diff!)
  let stale_from_base : @migration.MigrationDiff = {
    ..approved_rich,
    from_model_hash: "0000stale",
  }
  let stale_from_diff : @migration.MigrationDiff = {
    ..stale_from_base,
    diff_hash: @migration.compute_migration_diff_hash(stale_from_base),
  }
  let mut rejected_stale_from = false
  try {
    let _ = engine.validate_approved_diff(c2_rich, Some(stale_from_diff))
  } catch {
    @migration.MigrationError::InvalidApprovedDiff(message~) => {
      assert_true(message.contains("from_model_hash"))
      rejected_stale_from = true
    }
    err =>
      fail(
        "expected InvalidApprovedDiff for stale from_model_hash, got: " +
        err.message(),
      )
  }
  assert_true(rejected_stale_from)

  // (d) Target drift to_model_hash (with valid diff_hash for the drifted diff!)
  let stale_to_base : @migration.MigrationDiff = {
    ..approved_rich,
    to_model_hash: "9999drift",
  }
  let stale_to_diff : @migration.MigrationDiff = {
    ..stale_to_base,
    diff_hash: @migration.compute_migration_diff_hash(stale_to_base),
  }
  let mut rejected_stale_to = false
  try {
    let _ = engine.validate_approved_diff(c2_rich, Some(stale_to_diff))
  } catch {
    @migration.MigrationError::InvalidApprovedDiff(message~) => {
      assert_true(message.contains("to_model_hash"))
      rejected_stale_to = true
    }
    err =>
      fail(
        "expected InvalidApprovedDiff for stale to_model_hash, got: " +
        err.message(),
      )
  }
  assert_true(rejected_stale_to)

  // (e) Tampered diff_hash AND forged changes with recomputed diff_hash
  let mut rejected_tampered_hash = false
  try {
    let _ = engine.validate_approved_diff(
      c2_rich,
      Some({ ..approved_rich, diff_hash: "deadbeef_tampered", }),
    )
  } catch {
    @migration.MigrationError::InvalidApprovedDiff(message~) => {
      assert_true(message.contains("diff_hash"))
      rejected_tampered_hash = true
    }
    err =>
      fail(
        "expected InvalidApprovedDiff for tampered diff_hash, got: " +
        err.message(),
      )
  }
  assert_true(rejected_tampered_hash)

  let forged_base : @migration.MigrationDiff = { ..approved_rich, changes: [], }
  let forged_rehashed : @migration.MigrationDiff = {
    ..forged_base,
    diff_hash: @migration.compute_migration_diff_hash(forged_base),
  }
  let mut rejected_forged_changes = false
  try {
    let _ = engine.validate_approved_diff(c2_rich, Some(forged_rehashed))
  } catch {
    @migration.MigrationError::InvalidApprovedDiff(..) =>
      rejected_forged_changes = true
    err =>
      fail(
        "expected InvalidApprovedDiff for forged changes, got: " + err.message(),
      )
  }
  assert_true(rejected_forged_changes)

  // (f) Missing ConstraintRemoval decision
  let mut rejected_missing_constraint = false
  try {
    let _ = engine.validate_approved_diff(
      c2_rich,
      Some(@migration.approve_migration_diff(diff_rich, [])),
    )
  } catch {
    @migration.MigrationError::InvalidApprovedDiff(..) =>
      rejected_missing_constraint = true
    err =>
      fail(
        "expected InvalidApprovedDiff for missing constraint removal, got: " +
        err.message(),
      )
  }
  assert_true(rejected_missing_constraint)

  // (g) Duplicate decision
  let dup_decisions = rich_decisions.copy()
  dup_decisions.push(rich_decisions[0])
  let mut rejected_dup = false
  try {
    let _ = engine.validate_approved_diff(
      c2_rich,
      Some(@migration.approve_migration_diff(diff_rich, dup_decisions)),
    )
  } catch {
    @migration.MigrationError::InvalidApprovedDiff(..) => rejected_dup = true
    err =>
      fail("expected InvalidApprovedDiff for duplicate, got: " + err.message())
  }
  assert_true(rejected_dup)

  // (h) Unknown computation decision
  let extra_decisions = rich_decisions.copy()
  extra_decisions.push(
    @migration.MigrationDecision::Computation(
      id="global:nonexistent",
      data_context="global:nonexistent",
      decision=@migration.ComputationDecisionKind::Changed,
      reason="bogus",
    ),
  )
  let mut rejected_unknown_comp = false
  try {
    let _ = engine.validate_approved_diff(
      c2_rich,
      Some(@migration.approve_migration_diff(diff_rich, extra_decisions)),
    )
  } catch {
    @migration.MigrationError::InvalidApprovedDiff(..) =>
      rejected_unknown_comp = true
    err =>
      fail(
        "expected InvalidApprovedDiff for unknown computation, got: " +
        err.message(),
      )
  }
  assert_true(rejected_unknown_comp)

  // (i) Valid approval passes and downstream activeUserCount is scheduled in rebuild_plan!
  let plan_rich = engine.validate_approved_diff(c2_rich, Some(approved_rich))
  let mut saw_downstream_active_count = false
  for item in plan_rich.rebuild_plan {
    if item.computation_id == "global:activeUserCount" && item.rebuild_output {
      saw_downstream_active_count = true
    }
  }
  assert_true(saw_downstream_active_count)

  // (j) Live catalog constraint fingerprint drift invalidates old ConstraintRemoval approval!
  let active_uq_name = @storage.managed_unique_index_name(
    "User",
    "active_email_uq",
    ["email"],
  )
  let _ = driver.execute(
    "DROP INDEX " +
    c2_rich.storage.schema_dialect.quote_identifier(active_uq_name),
    [],
  )
  let _ = driver.execute(
    "CREATE UNIQUE INDEX " +
    c2_rich.storage.schema_dialect.quote_identifier(active_uq_name) +
    " ON \"User\" (\"email\") WHERE \"status\" = 'pending'",
    [],
  )
  let mut rejected_fingerprint_drift = false
  try {
    let _ = engine.validate_approved_diff(c2_rich, Some(approved_rich))
  } catch {
    @migration.MigrationError::InvalidApprovedDiff(message~) => {
      assert_true(message.contains("fingerprint"))
      rejected_fingerprint_drift = true
    }
    err =>
      fail(
        "expected InvalidApprovedDiff on constraint fingerprint drift, got: " +
        err.message(),
      )
  }
  assert_true(rejected_fingerprint_drift)

  // Regenerating diff picks up new live fingerprint and validates cleanly
  let diff_rich_fresh = engine.generate_migration_diff(c2_rich)
  let _ = engine.validate_approved_diff(
    c2_rich,
    Some(
      @migration.approve_migration_diff(
        diff_rich_fresh,
        build_default_decisions(diff_rich_fresh),
      ),
    ),
  )

  // =========================================================================
  // 3. Blocking error matrix:
  //    PhysicalLayoutChange (column type, computed column type, layout move,
  //    non-empty fact table removal), UnrebuildableComputation,
  //    AsyncMigrationComputation, DestructiveComputedOutput (existing vs new host)
  // =========================================================================
  reset_driver_tables(driver)
  let a_v1 = @core.Entity::new("Parent", properties=[
    @core.Property::string("code"),
    @core.Property::int(
      "childCount",
      computation=Some(
        @core.ComputationSpec::Count(@core.CountSpec::new(record_name="Child")),
      ),
    ),
  ])
  let b_v1 = @core.Entity::new("Child", properties=[
    @core.Property::string("label"),
  ])
  let rel_v1 = @core.Relation::new(
    name=Some("ParentChild"),
    source="Child",
    source_property="parent",
    target="Parent",
    target_property="children",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let block_v1 = @core.Schema::new(entities=[a_v1, b_v1], relations=[rel_v1])
  let c_blk_v1 = make_controller_with_builtins(driver, block_v1)
  let _ = engine.setup(
    c_blk_v1,
    options=@migration.SetupMigrationOptions::install(),
  )
  let _ = c_blk_v1.create_fact(
    "Parent",
    Map([("code", @driver.SqlValue::Text("P1"))]),
  )
  let _ = c_blk_v1.create_fact(
    "Child",
    Map([("label", @driver.SqlValue::Text("C1"))]),
  )

  // 3a. Fact column type change -> PhysicalLayoutChange
  let a_bad_type = @core.Entity::new("Parent", properties=[
    @core.Property::int("code"),
    @core.Property::int(
      "childCount",
      computation=Some(
        @core.ComputationSpec::Count(@core.CountSpec::new(record_name="Child")),
      ),
    ),
  ])
  let c_bad_type = make_controller_with_builtins(
    driver,
    @core.Schema::new(entities=[a_bad_type, b_v1], relations=[rel_v1]),
  )
  let diff_bad_type = engine.generate_migration_diff(c_bad_type)
  assert_true(diff_bad_type.summary.blocking_change_count > 0)
  let mut got_col_type_err = false
  try {
    let _ = engine.validate_approved_diff(
      c_bad_type,
      Some(
        @migration.approve_migration_diff(
          diff_bad_type,
          build_default_decisions(diff_bad_type),
        ),
      ),
    )
  } catch {
    @migration.MigrationError::PhysicalLayoutChange(..) =>
      got_col_type_err = true
    err =>
      fail(
        "expected PhysicalLayoutChange on fact column type change, got: " +
        err.message(),
      )
  }
  assert_true(got_col_type_err)

  // 3b. Computed column type change (Int -> String) -> PhysicalLayoutChange (NOT exempt!)
  let a_bad_comp_type = @core.Entity::new("Parent", properties=[
    @core.Property::string("code"),
    @core.Property::string(
      "childCount",
      computation=Some(
        @core.ComputationSpec::Count(@core.CountSpec::new(record_name="Child")),
      ),
    ),
  ])
  let c_bad_comp_type = make_controller_with_builtins(
    driver,
    @core.Schema::new(entities=[a_bad_comp_type, b_v1], relations=[rel_v1]),
  )
  let diff_bad_comp_type = engine.generate_migration_diff(c_bad_comp_type)
  assert_true(diff_bad_comp_type.summary.blocking_change_count > 0)
  let mut got_comp_type_err = false
  try {
    let _ = engine.validate_approved_diff(
      c_bad_comp_type,
      Some(
        @migration.approve_migration_diff(
          diff_bad_comp_type,
          build_default_decisions(diff_bad_comp_type),
        ),
      ),
    )
  } catch {
    @migration.MigrationError::PhysicalLayoutChange(..) =>
      got_comp_type_err = true
    err =>
      fail(
        "expected PhysicalLayoutChange on computed column type change, got: " +
        err.message(),
      )
  }
  assert_true(got_comp_type_err)

  // 3c. Relation layout change InlineForeignKey -> JoinTable -> PhysicalLayoutChange
  let rel_join = @core.Relation::new(
    name=Some("ParentChild"),
    source="Child",
    source_property="parents",
    target="Parent",
    target_property="children",
    cardinality=@core.Cardinality::ManyToMany,
  )
  let c_bad_layout = make_controller_with_builtins(
    driver,
    @core.Schema::new(entities=[a_v1, b_v1], relations=[rel_join]),
  )
  let diff_bad_layout = engine.generate_migration_diff(c_bad_layout)
  assert_true(diff_bad_layout.summary.blocking_change_count > 0)
  let mut got_layout_err = false
  try {
    let _ = engine.validate_approved_diff(
      c_bad_layout,
      Some(
        @migration.approve_migration_diff(
          diff_bad_layout,
          build_default_decisions(diff_bad_layout),
        ),
      ),
    )
  } catch {
    @migration.MigrationError::PhysicalLayoutChange(..) => got_layout_err = true
    err =>
      fail(
        "expected PhysicalLayoutChange on relation layout change, got: " +
        err.message(),
      )
  }
  assert_true(got_layout_err)

  // 3d. Non-empty fact table deletion -> PhysicalLayoutChange
  let a_no_child_count = @core.Entity::new("Parent", properties=[
    @core.Property::string("code"),
  ])
  let c_drop_nonempty = make_controller_with_builtins(
    driver,
    @core.Schema::new(entities=[a_no_child_count]),
  )
  let diff_drop_nonempty = engine.generate_migration_diff(c_drop_nonempty)
  assert_true(diff_drop_nonempty.summary.blocking_change_count > 0)
  let mut got_nonempty_drop_err = false
  try {
    let _ = engine.validate_approved_diff(
      c_drop_nonempty,
      Some(
        @migration.approve_migration_diff(
          diff_drop_nonempty,
          build_default_decisions(diff_drop_nonempty),
        ),
      ),
    )
  } catch {
    @migration.MigrationError::PhysicalLayoutChange(..) =>
      got_nonempty_drop_err = true
    err =>
      fail(
        "expected PhysicalLayoutChange on non-empty fact deletion, got: " +
        err.message(),
      )
  }
  assert_true(got_nonempty_drop_err)

  // 3e. UnrebuildableComputation: Event-based computation without handler -> blocked; with handler -> passes
  let a_ev_comp = @core.Entity::new("Parent", properties=[
    @core.Property::string("code"),
    @core.Property::int(
      "childCount",
      computation=Some(
        @core.ComputationSpec::Count(@core.CountSpec::new(record_name="Child")),
      ),
    ),
    @core.Property::int(
      "evScore",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::Transform({
          track: @core.TransformTrack::EventTrack(event_deps=[
            {
              alias_name: "child_ev",
              record_name: "Child",
              mutation_type: @core.MutationEventKind::Create,
              keys: [],
              phase: @core.ComputationPhase::Normal,
            },
          ]),
          callback_name: "event_prop_tx",
          async_config: None,
        }),
      ),
    ),
  ])
  let c_ev = make_controller_with_builtins(
    driver,
    @core.Schema::new(entities=[a_ev_comp, b_v1], relations=[rel_v1]),
  )
  let diff_ev = engine.generate_migration_diff(c_ev)
  // Missing event-rebuild-handler decision -> UnrebuildableComputation
  let ev_decisions_no_handler = build_default_decisions(diff_ev).filter(fn(d) {
    match d {
      @migration.MigrationDecision::EventRebuildHandler(..) => false
      _ => true
    }
  })
  let mut got_unrebuildable_missing_dec = false
  try {
    let _ = engine.validate_approved_diff(
      c_ev,
      Some(@migration.approve_migration_diff(diff_ev, ev_decisions_no_handler)),
    )
  } catch {
    @migration.MigrationError::UnrebuildableComputation(..) =>
      got_unrebuildable_missing_dec = true
    err =>
      fail(
        "expected UnrebuildableComputation for missing decision, got: " +
        err.message(),
      )
  }
  assert_true(got_unrebuildable_missing_dec)

  // Decision present but handler missing from MigrationHandlers -> UnrebuildableComputation
  let ev_decisions_full = build_default_decisions(diff_ev)
  let mut got_unrebuildable_missing_fn = false
  try {
    let _ = engine.validate_approved_diff(
      c_ev,
      Some(@migration.approve_migration_diff(diff_ev, ev_decisions_full)),
    )
  } catch {
    @migration.MigrationError::UnrebuildableComputation(..) =>
      got_unrebuildable_missing_fn = true
    err =>
      fail(
        "expected UnrebuildableComputation for missing handler fn, got: " +
        err.message(),
      )
  }
  assert_true(got_unrebuildable_missing_fn)

  // With registered handler -> passes!
  let _ = engine.validate_approved_diff(
    c_ev,
    Some(@migration.approve_migration_diff(diff_ev, ev_decisions_full)),
    handlers=make_default_test_handlers(),
  )

  // 3f. AsyncMigrationComputation: Async computation without completion handler -> blocked; with handler -> passes
  let a_async = @core.Entity::new("Parent", properties=[
    @core.Property::string("code"),
    @core.Property::int(
      "childCount",
      computation=Some(
        @core.ComputationSpec::Count(@core.CountSpec::new(record_name="Child")),
      ),
    ),
    @core.Property::int(
      "asyncScore",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::Custom({
          name: "async_scorer",
          data_deps: [],
          event_deps: [],
          attribute_query: [],
          use_last_value: false,
          async_config: Some(
            @core.AsyncConfig::new(task_record_name="ParentAsyncScoreTask"),
          ),
          config: None,
        }),
      ),
    ),
  ])
  let c_async = make_controller_with_builtins(
    driver,
    @core.Schema::new(entities=[a_async, b_v1], relations=[rel_v1]),
  )
  let diff_async = engine.generate_migration_diff(c_async)
  let async_no_dec = build_default_decisions(diff_async).filter(fn(d) {
    match d {
      @migration.MigrationDecision::AsyncCompletionHandler(..) => false
      _ => true
    }
  })
  let mut got_async_missing_dec = false
  try {
    let _ = engine.validate_approved_diff(
      c_async,
      Some(@migration.approve_migration_diff(diff_async, async_no_dec)),
    )
  } catch {
    @migration.MigrationError::AsyncMigrationComputation(..) =>
      got_async_missing_dec = true
    err =>
      fail(
        "expected AsyncMigrationComputation for missing decision, got: " +
        err.message(),
      )
  }
  assert_true(got_async_missing_dec)

  let async_full = build_default_decisions(diff_async)
  let mut got_async_missing_fn = false
  try {
    let _ = engine.validate_approved_diff(
      c_async,
      Some(@migration.approve_migration_diff(diff_async, async_full)),
    )
  } catch {
    @migration.MigrationError::AsyncMigrationComputation(..) =>
      got_async_missing_fn = true
    err =>
      fail(
        "expected AsyncMigrationComputation for missing handler fn, got: " +
        err.message(),
      )
  }
  assert_true(got_async_missing_fn)

  let _ = engine.validate_approved_diff(
    c_async,
    Some(@migration.approve_migration_diff(diff_async, async_full)),
    handlers=make_default_test_handlers(),
  )

  // 3g. DestructiveComputedOutput: _isDeleted_ on existing host vs brand-new host
  let b_hard_del = @core.Entity::new("Child", properties=[
    @core.Property::string("label"),
    @core.Property::boolean(
      @core.hard_deletion_property_name,
      nullable=true,
      computation=Some(
        @core.ComputationSpec::Any({
          record_name: "Child",
          property_name: None,
          match_exp: Some(
            @core.BoolExp::atom("label", @core.MatchOp::Eq(Json::string("C1"))),
          ),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
  ])
  let brand_new_hard_del = @core.Entity::new("Ephemeral", properties=[
    @core.Property::string("tag"),
    @core.Property::boolean(
      @core.hard_deletion_property_name,
      nullable=true,
      computation=Some(
        @core.ComputationSpec::Any({
          record_name: "Ephemeral",
          property_name: None,
          match_exp: None,
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
  ])
  let c_hdel = make_controller_with_builtins(
    driver,
    @core.Schema::new(entities=[a_v1, b_hard_del, brand_new_hard_del], relations=[
      rel_v1,
    ]),
  )
  let diff_hdel = engine.generate_migration_diff(c_hdel)
  // Verify DestructiveScope required for existing Child ONLY, NOT for brand-new Ephemeral
  let mut saw_child_scope = false
  let mut saw_ephemeral_scope = false
  for req in diff_hdel.required_decisions {
    match req {
      @migration.MigrationDecisionRequirement::DestructiveScope(
        record_name=Some("Child"),
        ids~,
        ..
      ) => {
        saw_child_scope = true
        assert_eq(ids.length(), 1)
      }
      @migration.MigrationDecisionRequirement::DestructiveScope(
        record_name=Some("Ephemeral"),
        ..
      ) => saw_ephemeral_scope = true
      _ => ()
    }
  }
  assert_true(saw_child_scope)
  assert_false(saw_ephemeral_scope)

  // Missing DestructiveScope -> DestructiveComputedOutput
  let hdel_no_scope = build_default_decisions(diff_hdel).filter(fn(d) {
    match d {
      @migration.MigrationDecision::DestructiveScope(..) => false
      _ => true
    }
  })
  let mut got_destructive_missing = false
  try {
    let _ = engine.validate_approved_diff(
      c_hdel,
      Some(@migration.approve_migration_diff(diff_hdel, hdel_no_scope)),
    )
  } catch {
    @migration.MigrationError::DestructiveComputedOutput(..) =>
      got_destructive_missing = true
    err =>
      fail(
        "expected DestructiveComputedOutput for missing scope, got: " +
        err.message(),
      )
  }
  assert_true(got_destructive_missing)

  // Mismatched IDs in DestructiveScope -> DestructiveComputedOutput
  let hdel_bad_ids = build_default_decisions(diff_hdel).map(fn(d) {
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
          ids=["wrong-id"],
          reason~,
        )
      other => other
    }
  })
  let mut got_destructive_mismatch = false
  try {
    let _ = engine.validate_approved_diff(
      c_hdel,
      Some(@migration.approve_migration_diff(diff_hdel, hdel_bad_ids)),
    )
  } catch {
    @migration.MigrationError::DestructiveComputedOutput(
      unexpected_ids~,
      missing_ids~,
      ..
    ) => {
      assert_true(unexpected_ids.contains("wrong-id"))
      assert_eq(missing_ids.length(), 1)
      got_destructive_mismatch = true
    }
    err =>
      fail(
        "expected DestructiveComputedOutput for mismatched IDs, got: " +
        err.message(),
      )
  }
  assert_true(got_destructive_mismatch)

  // Exact matching DestructiveScope -> PASSES!
  let _ = engine.validate_approved_diff(
    c_hdel,
    Some(
      @migration.approve_migration_diff(
        diff_hdel,
        build_default_decisions(diff_hdel),
      ),
    ),
  )

  // =========================================================================
  // 4. DEF-C3-01 regression: Unrebuildable decision on ANY non-ScopedSequence
  //    computation (existing Count, StateMachine, Async; both live and pure)
  //    must raise MigrationError::UnrebuildableComputation!
  // =========================================================================
  reset_driver_tables(driver)
  let order_u1 = @core.Entity::new("UOrder", properties=[
    @core.Property::string("status"),
    @core.Property::string(
      "smState",
      computation=Some(
        @core.ComputationSpec::StateMachine(
          @core.StateMachineSpec::new(
            states=[
              @core.StateNodeSpec::new("open"),
              @core.StateNodeSpec::new("closed"),
            ],
            initial_state="open",
            transfers=[
              @core.StateTransferSpec::new(
                current="open",
                next="closed",
                trigger_record="UOrder",
                target_id_path="id",
                trigger_mutation=@core.MutationEventKind::Update,
              ),
            ],
          ),
        ),
      ),
    ),
    @core.Property::int(
      "asyncVal",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::Custom({
          name: "async_scorer",
          data_deps: [],
          event_deps: [],
          attribute_query: [],
          use_last_value: false,
          async_config: Some(
            @core.AsyncConfig::new(task_record_name="UOrderAsyncTask"),
          ),
          config: None,
        }),
      ),
    ),
  ])
  let u_count_v1 = @core.RealDictionary::new(
    "uOrderCount",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(@core.CountSpec::new(record_name="UOrder")),
    ),
  )
  let u_schema_v1 = @core.Schema::new(entities=[order_u1], dictionaries=[
    u_count_v1,
  ])
  let c_u_v1 = make_controller_with_builtins(driver, u_schema_v1)
  let _ = engine.setup(
    c_u_v1,
    options=@migration.SetupMigrationOptions::install(),
  )

  // Bump function versions on existing Count, StateMachine, and Async computations
  let engine_u_v2 = @migration.MigrationEngine::new(
    function_versions=Map([
      ("global:uOrderCount", "v2"),
      ("UOrder.smState", "v2"),
      ("UOrder.asyncVal", "v2"),
    ]),
  )
  let c_u_v2 = make_controller_with_builtins(driver, u_schema_v1)
  let diff_u = engine_u_v2.generate_migration_diff(c_u_v2)

  // (a) Existing Count marked Unrebuildable -> UnrebuildableComputation (live & pure)
  let u_count_unreb = @migration.approve_migration_diff(diff_u, [
    @migration.MigrationDecision::Computation(
      id="global:uOrderCount",
      data_context="global:uOrderCount",
      decision=@migration.ComputationDecisionKind::Unrebuildable,
      reason="cannot rebuild count",
    ),
    @migration.MigrationDecision::Computation(
      id="UOrder.smState",
      data_context="UOrder.smState",
      decision=@migration.ComputationDecisionKind::Unchanged,
      reason="unchanged",
    ),
    @migration.MigrationDecision::Computation(
      id="UOrder.asyncVal",
      data_context="UOrder.asyncVal",
      decision=@migration.ComputationDecisionKind::Unchanged,
      reason="unchanged",
    ),
  ])
  let mut got_unreb_count = false
  try {
    let _ = engine_u_v2.validate_approved_diff(c_u_v2, Some(u_count_unreb))
  } catch {
    @migration.MigrationError::UnrebuildableComputation(
      computation_id="global:uOrderCount",
      ..
    ) => got_unreb_count = true
    err =>
      fail(
        "expected UnrebuildableComputation for Count marked Unrebuildable, got: " +
        err.message(),
      )
  }
  assert_true(got_unreb_count)

  // Verify pure validator also rejects Unrebuildable directly
  let m_u_v1 = @migration.load_migration_manifest(driver).unwrap()
  let m_u_v2 = engine_u_v2.build_manifest(u_schema_v1)
  let mut got_unreb_pure = false
  try {
    let _ = @migration.validate_approved_diff_pure(
      Some(u_count_unreb),
      m_u_v1,
      m_u_v2,
      @migration.MigrationHandlers::empty(),
      diff_u,
    )
  } catch {
    @migration.MigrationError::UnrebuildableComputation(
      computation_id="global:uOrderCount",
      ..
    ) => got_unreb_pure = true
    err =>
      fail(
        "expected UnrebuildableComputation from validate_approved_diff_pure, got: " +
        err.message(),
      )
  }
  assert_true(got_unreb_pure)

  // (b) Existing StateMachine marked Unrebuildable -> UnrebuildableComputation
  let u_sm_unreb = @migration.approve_migration_diff(diff_u, [
    @migration.MigrationDecision::Computation(
      id="global:uOrderCount",
      data_context="global:uOrderCount",
      decision=@migration.ComputationDecisionKind::Unchanged,
      reason="unchanged",
    ),
    @migration.MigrationDecision::Computation(
      id="UOrder.smState",
      data_context="UOrder.smState",
      decision=@migration.ComputationDecisionKind::Unrebuildable,
      reason="cannot rebuild sm",
    ),
    @migration.MigrationDecision::Computation(
      id="UOrder.asyncVal",
      data_context="UOrder.asyncVal",
      decision=@migration.ComputationDecisionKind::Unchanged,
      reason="unchanged",
    ),
  ])
  let mut got_unreb_sm = false
  try {
    let _ = engine_u_v2.validate_approved_diff(c_u_v2, Some(u_sm_unreb))
  } catch {
    @migration.MigrationError::UnrebuildableComputation(
      computation_id="UOrder.smState",
      ..
    ) => got_unreb_sm = true
    err =>
      fail(
        "expected UnrebuildableComputation for StateMachine marked Unrebuildable, got: " +
        err.message(),
      )
  }
  assert_true(got_unreb_sm)

  // (c) Existing Async computation marked Unrebuildable -> UnrebuildableComputation
  let u_async_unreb = @migration.approve_migration_diff(diff_u, [
    @migration.MigrationDecision::Computation(
      id="global:uOrderCount",
      data_context="global:uOrderCount",
      decision=@migration.ComputationDecisionKind::Unchanged,
      reason="unchanged",
    ),
    @migration.MigrationDecision::Computation(
      id="UOrder.smState",
      data_context="UOrder.smState",
      decision=@migration.ComputationDecisionKind::Unchanged,
      reason="unchanged",
    ),
    @migration.MigrationDecision::Computation(
      id="UOrder.asyncVal",
      data_context="UOrder.asyncVal",
      decision=@migration.ComputationDecisionKind::Unrebuildable,
      reason="cannot rebuild async",
    ),
  ])
  let mut got_unreb_async = false
  try {
    let _ = engine_u_v2.validate_approved_diff(c_u_v2, Some(u_async_unreb))
  } catch {
    @migration.MigrationError::UnrebuildableComputation(
      computation_id="UOrder.asyncVal",
      ..
    ) => got_unreb_async = true
    err =>
      fail(
        "expected UnrebuildableComputation for Async marked Unrebuildable, got: " +
        err.message(),
      )
  }
  assert_true(got_unreb_async)

  // =========================================================================
  // 5. DEF-C3-02 regression:
  //    (a) FilteredRelation predicate change propagates to property-level
  //        aggregations on BOTH source_property and target_property AND
  //        relation-bound _isDeleted_ DestructiveScope!
  //    (b) MergedEntity & MergedRelation propagate derived input changes
  //        through multi-level views to downstream Count, property-level
  //        aggregation, and Async completion handler requirements!
  // =========================================================================
  reset_driver_tables(driver)
  let p_user_v1 = @core.Entity::new("PUser", properties=[
    @core.Property::string("name"),
    @core.Property::int("score", nullable=true),
    @core.Property::int(
      "adminTeamCount",
      computation=Some(
        @core.ComputationSpec::Count(
          @core.CountSpec::new(
            record_name="PTeam",
            property_name=Some("adminTeams"),
          ),
        ),
      ),
    ),
    @core.Property::boolean(
      @core.hard_deletion_property_name,
      nullable=true,
      computation=Some(
        @core.ComputationSpec::Any({
          record_name: "PTeam",
          property_name: Some("adminTeams"),
          match_exp: None,
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
  ])
  let p_team_v1 = @core.Entity::new("PTeam", properties=[
    @core.Property::string("title"),
    @core.Property::float(
      "adminAvgScore",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::Average({
          record_name: "PUser",
          property_name: Some("admins"),
          value_field: "score",
          match_exp: None,
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
  ])
  let p_mem_v1 = @core.Relation::new(
    name=Some("PUserTeam"),
    source="PUser",
    source_property="teams",
    target="PTeam",
    target_property="members",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[@core.Property::string("role", nullable=true)],
  )
  let p_admin_v1 = @core.Relation::filtered(
    name="PAdminTeam",
    base_relation="PUserTeam",
    source="PUser",
    source_property="adminTeams",
    target="PTeam",
    target_property="admins",
    cardinality=@core.Cardinality::ManyToMany,
    match_exp=@core.BoolExp::atom(
      "role",
      @core.MatchOp::Eq(Json::string("admin")),
    ),
  )
  let p_schema_v1 = @core.Schema::new(entities=[p_user_v1, p_team_v1], relations=[
    p_mem_v1, p_admin_v1,
  ])
  let c_p_v1 = make_controller_with_builtins(driver, p_schema_v1)
  let _ = engine.setup(
    c_p_v1,
    options=@migration.SetupMigrationOptions::install(),
  )
  let pu1 = c_p_v1.create_fact(
    "PUser",
    Map([
      ("name", @driver.SqlValue::Text("Alice")),
      ("score", @driver.SqlValue::Int(10L)),
    ]),
  )
  let pu1_id = pu1.id().unwrap_or("")
  let pt1 = c_p_v1.create_fact(
    "PTeam",
    Map([("title", @driver.SqlValue::Text("Core"))]),
  )
  let pt1_id = pt1.id().unwrap_or("")
  // In v1 (`role == "admin"`), this `owner` link does not match `PAdminTeam` so `pu1` survives;
  // in v2 (`role == "owner"`), `pu1` enters `adminTeams`, so `PUser._isDeleted_` actually deletes `pu1`!
  let _ = c_p_v1.create_relation(
    "PUserTeam",
    pu1_id,
    pt1_id,
    properties=Map([("role", @driver.SqlValue::Text("owner"))]),
  )

  // Change FilteredRelation PAdminTeam predicate: role == "admin" -> role == "owner"
  let p_admin_v2 = @core.Relation::filtered(
    name="PAdminTeam",
    base_relation="PUserTeam",
    source="PUser",
    source_property="adminTeams",
    target="PTeam",
    target_property="admins",
    cardinality=@core.Cardinality::ManyToMany,
    match_exp=@core.BoolExp::atom(
      "role",
      @core.MatchOp::Eq(Json::string("owner")),
    ),
  )
  let c_p_v2 = make_controller_with_builtins(
    driver,
    @core.Schema::new(entities=[p_user_v1, p_team_v1], relations=[
      p_mem_v1, p_admin_v2,
    ]),
  )
  let diff_p = engine.generate_migration_diff(c_p_v2)
  // Downstream _isDeleted_ on PUser (bound via property_name="adminTeams") MUST require DestructiveScope with pu1_id!
  let mut saw_puser_hdel_scope = false
  for req in diff_p.required_decisions {
    match req {
      @migration.MigrationDecisionRequirement::DestructiveScope(
        data_context="PUser._isDeleted_",
        record_name=Some("PUser"),
        ids~,
        ..
      ) => {
        assert_eq(ids, [pu1_id])
        saw_puser_hdel_scope = true
      }
      _ => ()
    }
  }
  assert_true(saw_puser_hdel_scope)
  let plan_p = engine.validate_approved_diff(
    c_p_v2,
    Some(
      @migration.approve_migration_diff(diff_p, build_default_decisions(diff_p)),
    ),
  )
  let mut saw_src_agg = false
  let mut saw_tgt_agg = false
  let mut saw_hdel_agg = false
  for item in plan_p.rebuild_plan {
    if item.computation_id == "PUser.adminTeamCount" && item.rebuild_output {
      saw_src_agg = true
    }
    if item.computation_id == "PTeam.adminAvgScore" && item.rebuild_output {
      saw_tgt_agg = true
    }
    if item.computation_id == "PUser._isDeleted_" && item.rebuild_output {
      saw_hdel_agg = true
    }
  }
  assert_true(saw_src_agg)
  assert_true(saw_tgt_agg)
  assert_true(saw_hdel_agg)

  // 5b. MergedEntity + FilteredEntity-over-MergedEntity + MergedRelation propagation
  //     to downstream Count, property-level Count, and Async completion handler!
  reset_driver_tables(driver)
  let m_src = @core.Entity::new("MSrc", properties=[
    @core.Property::string("name"),
  ])
  let m_target = @core.Entity::new("MTarget", properties=[
    @core.Property::string("title"),
    @core.Property::int(
      "mergedRelCount",
      computation=Some(
        @core.ComputationSpec::Count(
          @core.CountSpec::new(
            record_name="MSrc",
            property_name=Some("mergedLinksIn"),
          ),
        ),
      ),
    ),
  ])
  let m_derived_a = @core.Entity::new(
    "MDerivedA",
    properties=[@core.Property::string("label")],
    computation=Some(
      @core.ComputationSpec::Transform({
        track: @core.TransformTrack::DataTrack(record_name="MSrc", attribute_query=[]),
        callback_name: "identity_tx",
        async_config: None,
      }),
    ),
  )
  let m_plain_b = @core.Entity::new("MPlainB", properties=[
    @core.Property::string("label"),
  ])
  let m_merged_ab = @core.Entity::merged(
    "MMergedAB",
    input_entities=["MDerivedA", "MPlainB"],
    common_properties=[@core.Property::string("label")],
  )
  let m_filtered_merged = @core.Entity::filtered(
    "MFilteredMergedAB",
    base_entity="MMergedAB",
    match_exp=@core.BoolExp::atom(
      "label",
      @core.MatchOp::Ne(Json::string("skip")),
    ),
  )
  let m_derived_rel_a = @core.Relation::new(
    name=Some("MDerivedRelA"),
    source="MSrc",
    source_property="dLinksOut",
    target="MTarget",
    target_property="dLinksIn",
    cardinality=@core.Cardinality::ManyToMany,
    computation=Some(
      @core.ComputationSpec::Transform({
        track: @core.TransformTrack::DataTrack(record_name="MSrc", attribute_query=[]),
        callback_name: "link_tx",
        async_config: None,
      }),
    ),
  )
  let m_plain_rel_b = @core.Relation::new(
    name=Some("MPlainRelB"),
    source="MSrc",
    source_property="pLinksOut",
    target="MTarget",
    target_property="pLinksIn",
    cardinality=@core.Cardinality::ManyToMany,
  )
  let m_merged_rel = @core.Relation::merged(
    name="MMergedRelAB",
    input_relations=["MDerivedRelA", "MPlainRelB"],
    source="MSrc",
    source_property="mergedLinksOut",
    target="MTarget",
    target_property="mergedLinksIn",
    cardinality=@core.Cardinality::ManyToMany,
  )
  let m_count_dict = @core.RealDictionary::new(
    "mergedFilteredCount",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(
        @core.CountSpec::new(record_name="MFilteredMergedAB"),
      ),
    ),
  )
  let m_async_dict = @core.RealDictionary::new(
    "mergedAsyncScore",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Custom({
        name: "async_scorer",
        data_deps: [
          {
            alias_name: "merged",
            dep: @core.DataDepKind::RecordDep(
              record_name="MMergedAB",
              attribute_query=["label"],
              match_exp=None,
            ),
          },
        ],
        event_deps: [],
        attribute_query: [],
        use_last_value: false,
        async_config: Some(
          @core.AsyncConfig::new(task_record_name="MergedAsyncTask"),
        ),
        config: None,
      }),
    ),
  )
  let m_schema = @core.Schema::new(
    entities=[
      m_src, m_target, m_derived_a, m_plain_b, m_merged_ab, m_filtered_merged,
    ],
    relations=[m_derived_rel_a, m_plain_rel_b, m_merged_rel],
    dictionaries=[m_count_dict, m_async_dict],
  )
  let c_m_v1 = make_controller_with_builtins(driver, m_schema)
  let _ = engine.setup(
    c_m_v1,
    options=@migration.SetupMigrationOptions::install(),
  )

  // Bump function versions on MDerivedA and MDerivedRelA
  let engine_m_v2 = @migration.MigrationEngine::new(
    function_versions=Map([
      ("entity:MDerivedA", "v2"),
      ("relation:MDerivedRelA", "v2"),
    ]),
  )
  let c_m_v2 = make_controller_with_builtins(driver, m_schema)
  let diff_m = engine_m_v2.generate_migration_diff(c_m_v2)
  // Downstream global:mergedAsync MUST require AsyncCompletionHandler!
  let mut saw_merged_async_req = false
  for req in diff_m.required_decisions {
    match req {
      @migration.MigrationDecisionRequirement::AsyncCompletionHandler(
        data_context="global:mergedAsyncScore",
        ..
      ) => saw_merged_async_req = true
      _ => ()
    }
  }
  assert_true(saw_merged_async_req)
  let plan_m = engine_m_v2.validate_approved_diff(
    c_m_v2,
    Some(
      @migration.approve_migration_diff(diff_m, build_default_decisions(diff_m)),
    ),
    handlers=make_default_test_handlers(),
  )
  let mut saw_merged_count = false
  let mut saw_merged_async = false
  let mut saw_merged_rel_count = false
  for item in plan_m.rebuild_plan {
    if item.computation_id == "global:mergedFilteredCount" &&
      item.rebuild_output {
      saw_merged_count = true
    }
    if item.computation_id == "global:mergedAsyncScore" && item.rebuild_output {
      saw_merged_async = true
    }
    if item.computation_id == "MTarget.mergedRelCount" && item.rebuild_output {
      saw_merged_rel_count = true
    }
  }
  assert_true(saw_merged_count)
  assert_true(saw_merged_async)
  assert_true(saw_merged_rel_count)

  // =========================================================================
  // 6. DEF-C3-03 regression: Manual/newly-promoted rebuild of existing-host
  //    `_isDeleted_` MUST reconcile against LIVE DB row IDs (accept real IDs,
  //    reject fake empty [] / partial / extra IDs with DestructiveComputedOutput),
  //    including InlineForeignKey relation filtered to non-null FK rows!
  // =========================================================================
  reset_driver_tables(driver)
  let d3_item = @core.Entity::new("D3Item", properties=[
    @core.Property::string("name"),
    @core.Property::boolean(
      @core.hard_deletion_property_name,
      nullable=true,
      computation=Some(
        @core.ComputationSpec::Any({
          record_name: "D3Item",
          property_name: None,
          match_exp: None,
          attribute_query: ["name"],
          callback_name: Some("d3_should_del"),
        }),
      ),
    ),
  ])
  let d3_owner = @core.Entity::new("D3Owner", properties=[
    @core.Property::string("label"),
  ])
  let d3_inline_rel = @core.Relation::new(
    name=Some("D3ItemOwner"),
    source="D3Item",
    source_property="owner",
    target="D3Owner",
    target_property="items",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let d3_schema = @core.Schema::new(entities=[d3_item, d3_owner], relations=[
    d3_inline_rel,
  ])
  let d3_cbs_v1 = @computations.ComputationCallbacks::new()
  d3_cbs_v1.register_any_predicate("d3_should_del", fn(_rec) { false })
  let c_d3_v1 = @runtime.Controller::new(d3_schema, driver)
  @computations.register_builtin_computations_on_controller(
    c_d3_v1,
    callbacks=Some(d3_cbs_v1),
  )
  let _ = engine.setup(
    c_d3_v1,
    options=@migration.SetupMigrationOptions::install(),
  )
  let own1 = c_d3_v1.create_fact(
    "D3Owner",
    Map([("label", @driver.SqlValue::Text("O1"))]),
  )
  let it1 = c_d3_v1.create_fact(
    "D3Item",
    Map([("name", @driver.SqlValue::Text("keep1"))]),
  )
  let it2 = c_d3_v1.create_fact(
    "D3Item",
    Map([("name", @driver.SqlValue::Text("keep2"))]),
  )
  let it1_id = it1.id().unwrap_or("")
  let it2_id = it2.id().unwrap_or("")
  let own1_id = own1.id().unwrap_or("")
  // Link ONLY it1 -> own1 (so InlineForeignKey relation D3ItemOwner has 1 linked row, NOT 2!)
  let _ = c_d3_v1.create_relation("D3ItemOwner", it1_id, own1_id)
  let live_item_ids = [it1_id, it2_id]
  live_item_ids.sort()

  // Same schema v2 (callback body changed in-place without bumping function_version):
  // D3Item._isDeleted_ is unchanged in provisional diff (required_decisions == []),
  // and manually forcing rebuild triggers real cascade simulation deleting [it1_id, it2_id]!
  let d3_cbs_v2 = @computations.ComputationCallbacks::new()
  d3_cbs_v2.register_any_predicate("d3_should_del", fn(_rec) { true })
  let c_d3_v2 = @runtime.Controller::new(d3_schema, driver)
  @computations.register_builtin_computations_on_controller(
    c_d3_v2,
    callbacks=Some(d3_cbs_v2),
  )
  let diff_d3 = engine.generate_migration_diff(c_d3_v2)
  assert_eq(diff_d3.required_decisions.length(), 0)

  // (a) Manual force-rebuild with FAKE EMPTY ids=[] -> MUST REJECT with DestructiveComputedOutput!
  let mut rejected_d3_empty = false
  try {
    let _ = engine.validate_approved_diff(
      c_d3_v2,
      Some(
        @migration.approve_migration_diff(diff_d3, [
          @migration.MigrationDecision::Computation(
            id="D3Item._isDeleted_",
            data_context="D3Item._isDeleted_",
            decision=@migration.ComputationDecisionKind::Changed,
            reason="force rebuild",
          ),
          @migration.MigrationDecision::DestructiveScope(
            data_context="D3Item._isDeleted_",
            record_name=Some("D3Item"),
            ids=[],
            reason="fake empty scope",
          ),
        ]),
      ),
    )
  } catch {
    @migration.MigrationError::DestructiveComputedOutput(
      unexpected_ids~,
      missing_ids~,
      ..
    ) => {
      assert_eq(unexpected_ids, [])
      assert_eq(missing_ids, live_item_ids)
      rejected_d3_empty = true
    }
    err =>
      fail(
        "expected DestructiveComputedOutput for fake empty ids on forced _isDeleted_, got: " +
        err.message(),
      )
  }
  assert_true(rejected_d3_empty)

  // (b) Manual force-rebuild with PARTIAL ids ([live_item_ids[0]]) -> MUST REJECT with missing_ids=[live_item_ids[1]]!
  let mut rejected_d3_partial = false
  try {
    let _ = engine.validate_approved_diff(
      c_d3_v2,
      Some(
        @migration.approve_migration_diff(diff_d3, [
          @migration.MigrationDecision::Computation(
            id="D3Item._isDeleted_",
            data_context="D3Item._isDeleted_",
            decision=@migration.ComputationDecisionKind::Changed,
            reason="force rebuild",
          ),
          @migration.MigrationDecision::DestructiveScope(
            data_context="D3Item._isDeleted_",
            record_name=Some("D3Item"),
            ids=[live_item_ids[0]],
            reason="partial scope",
          ),
        ]),
      ),
    )
  } catch {
    @migration.MigrationError::DestructiveComputedOutput(
      unexpected_ids~,
      missing_ids~,
      ..
    ) => {
      assert_eq(unexpected_ids, [])
      assert_eq(missing_ids, [live_item_ids[1]])
      rejected_d3_partial = true
    }
    err =>
      fail(
        "expected DestructiveComputedOutput for partial ids on forced _isDeleted_, got: " +
        err.message(),
      )
  }
  assert_true(rejected_d3_partial)

  // (c) Manual force-rebuild with EXTRA id -> MUST REJECT with unexpected_ids=["bogus"]!
  let extra_ids = live_item_ids.copy()
  extra_ids.push("bogus")
  let mut rejected_d3_extra = false
  try {
    let _ = engine.validate_approved_diff(
      c_d3_v2,
      Some(
        @migration.approve_migration_diff(diff_d3, [
          @migration.MigrationDecision::Computation(
            id="D3Item._isDeleted_",
            data_context="D3Item._isDeleted_",
            decision=@migration.ComputationDecisionKind::Changed,
            reason="force rebuild",
          ),
          @migration.MigrationDecision::DestructiveScope(
            data_context="D3Item._isDeleted_",
            record_name=Some("D3Item"),
            ids=extra_ids,
            reason="extra id scope",
          ),
        ]),
      ),
    )
  } catch {
    @migration.MigrationError::DestructiveComputedOutput(
      unexpected_ids~,
      missing_ids~,
      ..
    ) => {
      assert_eq(unexpected_ids, ["bogus"])
      assert_eq(missing_ids, [])
      rejected_d3_extra = true
    }
    err =>
      fail(
        "expected DestructiveComputedOutput for extra id on forced _isDeleted_, got: " +
        err.message(),
      )
  }
  assert_true(rejected_d3_extra)

  // (d) Manual force-rebuild with EXACT LIVE IDs -> ACCEPTED!
  let plan_d3_ok = engine.validate_approved_diff(
    c_d3_v2,
    Some(
      @migration.approve_migration_diff(diff_d3, [
        @migration.MigrationDecision::Computation(
          id="D3Item._isDeleted_",
          data_context="D3Item._isDeleted_",
          decision=@migration.ComputationDecisionKind::Changed,
          reason="force rebuild",
        ),
        @migration.MigrationDecision::DestructiveScope(
          data_context="D3Item._isDeleted_",
          record_name=Some("D3Item"),
          ids=live_item_ids,
          reason="exact live scope",
        ),
      ]),
    ),
  )
  let mut saw_d3_in_plan = false
  for item in plan_d3_ok.rebuild_plan {
    if item.computation_id == "D3Item._isDeleted_" && item.rebuild_output {
      saw_d3_in_plan = true
    }
  }
  assert_true(saw_d3_in_plan)

  // (e) InlineForeignKey relation takeover: ONLY the 1 linked row (it1_id) is in live scope
  //     (unlinked host row it2_id MUST NOT be included)!
  let d3_inline_rel_v2 = @core.Relation::new(
    name=Some("D3ItemOwner"),
    source="D3Item",
    source_property="owner",
    target="D3Owner",
    target_property="items",
    cardinality=@core.Cardinality::ManyToOne,
    computation=Some(
      @core.ComputationSpec::Transform({
        track: @core.TransformTrack::DataTrack(record_name="D3Owner", attribute_query=[]),
        callback_name: "link_tx",
        async_config: None,
      }),
    ),
  )
  let c_d3_rel_v2 = make_controller_with_builtins(
    driver,
    @core.Schema::new(entities=[d3_item, d3_owner], relations=[d3_inline_rel_v2]),
  )
  let diff_d3_rel = engine.generate_migration_diff(c_d3_rel_v2)
  let mut saw_inline_rel_single_id = false
  for req in diff_d3_rel.required_decisions {
    match req {
      @migration.MigrationDecisionRequirement::DestructiveScope(
        data_context="relation:D3ItemOwner",
        record_name=Some("D3ItemOwner"),
        ids~,
        ..
      ) => {
        assert_eq(ids, [it1_id])
        saw_inline_rel_single_id = true
      }
      _ => ()
    }
  }
  assert_true(saw_inline_rel_single_id)
  let bad_inline_decs = build_default_decisions(diff_d3_rel).map(fn(d) {
    match d {
      @migration.MigrationDecision::DestructiveScope(
        data_context="relation:D3ItemOwner",
        record_name~,
        reason~,
        ..
      ) =>
        @migration.MigrationDecision::DestructiveScope(
          data_context="relation:D3ItemOwner",
          record_name~,
          ids=live_item_ids,
          reason~,
        )
      other => other
    }
  })
  let mut rejected_inline_all_rows = false
  try {
    let _ = engine.validate_approved_diff(
      c_d3_rel_v2,
      Some(@migration.approve_migration_diff(diff_d3_rel, bad_inline_decs)),
    )
  } catch {
    @migration.MigrationError::DestructiveComputedOutput(
      unexpected_ids~,
      missing_ids~,
      ..
    ) => {
      assert_eq(unexpected_ids, [it2_id])
      assert_eq(missing_ids, [])
      rejected_inline_all_rows = true
    }
    err =>
      fail(
        "expected DestructiveComputedOutput for InlineForeignKey unlinked row, got: " +
        err.message(),
      )
  }
  assert_true(rejected_inline_all_rows)
  let _ = engine.validate_approved_diff(
    c_d3_rel_v2,
    Some(
      @migration.approve_migration_diff(
        diff_d3_rel,
        build_default_decisions(diff_d3_rel),
      ),
    ),
  )
}

///|
async fn run_c1_d2_suite(driver : &@driver.DatabaseDriver) -> Unit {
  let engine = @migration.MigrationEngine::new()

  // =========================================================================
  // 1. computation-takeover across property, entity, and relation scopes
  // =========================================================================
  reset_driver_tables(driver)
  let order_v1 = @core.Entity::new("Order", properties=[
    @core.Property::string("name"),
    @core.Property::int("amount", nullable=true),
    @core.Property::int("total", nullable=true),
  ])
  let summary_v1 = @core.Entity::new("Summary", properties=[
    @core.Property::string("label"),
  ])
  let tag_link_v1 = @core.Relation::new(
    name=Some("OrderLink"),
    source="Order",
    source_property="linkedOut",
    target="Order",
    target_property="linkedIn",
    cardinality=@core.Cardinality::ManyToMany,
  )
  let takeover_v1 = @core.Schema::new(entities=[order_v1, summary_v1], relations=[
    tag_link_v1,
  ])
  let c_tk_v1 = make_controller_with_builtins(driver, takeover_v1)
  let _ = engine.setup(
    c_tk_v1,
    options=@migration.SetupMigrationOptions::install(),
  )
  let o1 = c_tk_v1.create_fact(
    "Order",
    Map([
      ("name", @driver.SqlValue::Text("O1")),
      ("amount", @driver.SqlValue::Int(10L)),
      ("total", @driver.SqlValue::Int(100L)),
    ]),
  )
  let o2 = c_tk_v1.create_fact(
    "Order",
    Map([
      ("name", @driver.SqlValue::Text("O2")),
      ("amount", @driver.SqlValue::Int(20L)),
      ("total", @driver.SqlValue::Int(200L)),
    ]),
  )
  let _ = c_tk_v1.create_fact(
    "Order",
    Map([
      ("name", @driver.SqlValue::Text("O3")),
      ("amount", @driver.SqlValue::Int(30L)),
      // total is NULL -> existing non-null count = 2, host count = 3
    ]),
  )
  let _ = c_tk_v1.create_fact(
    "Summary",
    Map([("label", @driver.SqlValue::Text("S1"))]),
  )
  let _ = c_tk_v1.create_fact(
    "Summary",
    Map([("label", @driver.SqlValue::Text("S2"))]),
  )
  let o1_id = o1.id().unwrap_or("")
  let o2_id = o2.id().unwrap_or("")
  let _ = c_tk_v1.create_relation("OrderLink", o1_id, o2_id)
  let _ = c_tk_v1.create_relation("OrderLink", o2_id, o1_id)

  let order_v2 = @core.Entity::new("Order", properties=[
    @core.Property::string("name"),
    @core.Property::int("amount", nullable=true),
    @core.Property::int(
      "total",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::Summation({
          record_name: "Order",
          property_name: None,
          value_field: "amount",
          match_exp: None,
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
  ])
  let summary_v2 = @core.Entity::new(
    "Summary",
    properties=[@core.Property::string("label")],
    computation=Some(
      @core.ComputationSpec::Transform({
        track: @core.TransformTrack::DataTrack(record_name="Order", attribute_query=[]),
        callback_name: "identity_tx",
        async_config: None,
      }),
    ),
  )
  let tag_link_v2 = @core.Relation::new(
    name=Some("OrderLink"),
    source="Order",
    source_property="linkedOut",
    target="Order",
    target_property="linkedIn",
    cardinality=@core.Cardinality::ManyToMany,
    computation=Some(
      @core.ComputationSpec::Transform({
        track: @core.TransformTrack::DataTrack(record_name="Order", attribute_query=[]),
        callback_name: "link_tx",
        async_config: None,
      }),
    ),
  )
  let takeover_v2 = @core.Schema::new(entities=[order_v2, summary_v2], relations=[
    tag_link_v2,
  ])
  let c_tk_v2 = make_controller_with_builtins(driver, takeover_v2)
  let diff_tk = engine.generate_migration_diff(c_tk_v2)
  assert_false(diff_tk.compatibility.compatible)
  assert_eq(diff_tk.summary.computation_takeovers.length(), 3)

  let mut saw_prop_tk = false
  let mut saw_ent_tk = false
  let mut saw_rel_tk = false
  for req in diff_tk.required_decisions {
    match req {
      @migration.MigrationDecisionRequirement::ComputationTakeover(
        data_context="Order.total",
        target_type=@migration.TakeoverTargetType::Property,
        expected_existing_count=2,
        expected_host_count=Some(3),
        ..
      ) => saw_prop_tk = true
      @migration.MigrationDecisionRequirement::ComputationTakeover(
        data_context="entity:Summary",
        target_type=@migration.TakeoverTargetType::Entity,
        expected_existing_count=2,
        expected_host_count=None,
        destructive_scope_ref=Some("entity:Summary:Summary"),
        ..
      ) => saw_ent_tk = true
      @migration.MigrationDecisionRequirement::ComputationTakeover(
        data_context="relation:OrderLink",
        target_type=@migration.TakeoverTargetType::Relation,
        expected_existing_count=2,
        expected_host_count=None,
        destructive_scope_ref=Some("relation:OrderLink:OrderLink"),
        ..
      ) => saw_rel_tk = true
      _ => ()
    }
  }
  assert_true(saw_prop_tk)
  assert_true(saw_ent_tk)
  assert_true(saw_rel_tk)

  // Missing takeover decision -> rejected
  let tk_missing = build_default_decisions(diff_tk).filter(fn(d) {
    match d {
      @migration.MigrationDecision::ComputationTakeover(
        data_context="Order.total",
        ..
      ) => false
      _ => true
    }
  })
  let mut rejected_missing_tk = false
  try {
    let _ = engine.validate_approved_diff(
      c_tk_v2,
      Some(@migration.approve_migration_diff(diff_tk, tk_missing)),
    )
  } catch {
    @migration.MigrationError::InvalidApprovedDiff(..) =>
      rejected_missing_tk = true
    err =>
      fail(
        "expected InvalidApprovedDiff for missing takeover, got: " +
        err.message(),
      )
  }
  assert_true(rejected_missing_tk)

  // Missing DestructiveScope for entity takeover -> DestructiveComputedOutput
  let tk_no_ds = build_default_decisions(diff_tk).filter(fn(d) {
    match d {
      @migration.MigrationDecision::DestructiveScope(
        data_context="entity:Summary",
        ..
      ) => false
      _ => true
    }
  })
  let mut rejected_tk_no_ds = false
  try {
    let _ = engine.validate_approved_diff(
      c_tk_v2,
      Some(@migration.approve_migration_diff(diff_tk, tk_no_ds)),
    )
  } catch {
    @migration.MigrationError::DestructiveComputedOutput(..) =>
      rejected_tk_no_ds = true
    err =>
      fail(
        "expected DestructiveComputedOutput for entity takeover missing scope, got: " +
        err.message(),
      )
  }
  assert_true(rejected_tk_no_ds)

  // Valid approval passes
  let approved_tk = @migration.approve_migration_diff(
    diff_tk,
    build_default_decisions(diff_tk),
  )
  let _ = engine.validate_approved_diff(c_tk_v2, Some(approved_tk))

  // Live count drift after diff generation -> old takeover approval MUST be rejected!
  let _ = c_tk_v1.create_fact(
    "Order",
    Map([
      ("name", @driver.SqlValue::Text("O4")),
      ("amount", @driver.SqlValue::Int(40L)),
      ("total", @driver.SqlValue::Int(400L)),
    ]),
  )
  let mut rejected_tk_drift = false
  try {
    let _ = engine.validate_approved_diff(c_tk_v2, Some(approved_tk))
  } catch {
    @migration.MigrationError::InvalidApprovedDiff(..) =>
      rejected_tk_drift = true
    err =>
      fail(
        "expected InvalidApprovedDiff for takeover count drift, got: " +
        err.message(),
      )
  }
  assert_true(rejected_tk_drift)

  // =========================================================================
  // 2. empty-fact-record-removal (0 rows allowed, >0 rows blocked as PhysicalLayoutChange)
  // =========================================================================
  reset_driver_tables(driver)
  let keep_e = @core.Entity::new("KeepEntity", properties=[
    @core.Property::string("title"),
  ])
  let obs_e = @core.Entity::new("ObsoleteEntity", properties=[
    @core.Property::string("oldCol"),
  ])
  let c_ef_v1 = make_controller_with_builtins(
    driver,
    @core.Schema::new(entities=[keep_e, obs_e]),
  )
  let _ = engine.setup(
    c_ef_v1,
    options=@migration.SetupMigrationOptions::install(),
  )
  let c_ef_v2 = make_controller_with_builtins(
    driver,
    @core.Schema::new(entities=[keep_e]),
  )
  let diff_ef = engine.generate_migration_diff(c_ef_v2)
  assert_eq(diff_ef.summary.blocking_change_count, 0)
  let mut saw_empty_req = false
  for req in diff_ef.required_decisions {
    match req {
      @migration.MigrationDecisionRequirement::EmptyFactRecordRemoval(
        record_name="ObsoleteEntity",
        expected_count=0,
        ..
      ) => saw_empty_req = true
      _ => ()
    }
  }
  assert_true(saw_empty_req)

  // Missing approval -> rejected
  let mut rejected_ef_missing = false
  try {
    let _ = engine.validate_approved_diff(
      c_ef_v2,
      Some(@migration.approve_migration_diff(diff_ef, [])),
    )
  } catch {
    @migration.MigrationError::InvalidApprovedDiff(..) =>
      rejected_ef_missing = true
    err =>
      fail(
        "expected InvalidApprovedDiff for missing empty removal, got: " +
        err.message(),
      )
  }
  assert_true(rejected_ef_missing)

  // Approved while empty -> PASSES!
  let approved_ef = @migration.approve_migration_diff(
    diff_ef,
    build_default_decisions(diff_ef),
  )
  let _ = engine.validate_approved_diff(c_ef_v2, Some(approved_ef))

  // Now insert 1 row into ObsoleteEntity -> old approval MUST be rejected with PhysicalLayoutChange!
  let _ = c_ef_v1.create_fact(
    "ObsoleteEntity",
    Map([("oldCol", @driver.SqlValue::Text("alive"))]),
  )
  let mut rejected_ef_now_nonempty = false
  try {
    let _ = engine.validate_approved_diff(c_ef_v2, Some(approved_ef))
  } catch {
    @migration.MigrationError::PhysicalLayoutChange(..) =>
      rejected_ef_now_nonempty = true
    err =>
      fail(
        "expected PhysicalLayoutChange when empty table gained rows, got: " +
        err.message(),
      )
  }
  assert_true(rejected_ef_now_nonempty)

  // Regenerating diff now blocks as PhysicalLayoutChange (no EmptyFactRecordRemoval requirement)
  let diff_ef_nonempty = engine.generate_migration_diff(c_ef_v2)
  assert_eq(diff_ef_nonempty.summary.blocking_change_count, 1)

  // =========================================================================
  // 3. scoped-sequence-seed (Max / Replace) & scoped-sequence-no-seed
  // =========================================================================
  reset_driver_tables(driver)
  let inv_v1 = @core.Entity::new("Invoice", properties=[
    @core.Property::string("tenant"),
    @core.Property::int("legacyNum", nullable=true),
  ])
  let tkt_v1 = @core.Entity::new("EmptyTicket", properties=[
    @core.Property::string("title"),
  ])
  let c_seq_v1 = make_controller_with_builtins(
    driver,
    @core.Schema::new(entities=[inv_v1, tkt_v1]),
  )
  let _ = engine.setup(
    c_seq_v1,
    options=@migration.SetupMigrationOptions::install(),
  )
  let _ = c_seq_v1.create_fact(
    "Invoice",
    Map([
      ("tenant", @driver.SqlValue::Text("T1")),
      ("legacyNum", @driver.SqlValue::Int(5L)),
    ]),
  )

  // 3a. Seeded ScopedSequence on non-empty Invoice + No-seed ScopedSequence on empty EmptyTicket
  let inv_v2 = @core.Entity::new("Invoice", properties=[
    @core.Property::string("tenant"),
    @core.Property::int("legacyNum", nullable=true),
    @core.Property::int(
      "seqNo",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::ScopedSequence(
          @core.ScopedSequenceSpec::new(
            name="invoice_seq",
            scope=[
              @core.ScopedSequenceScopeItem::ScalarScope(
                name="tenant",
                scalar_type=@core.ScalarType::String,
                path="tenant",
              ),
            ],
            initialize_from=Some({
              record_name: "Invoice",
              value_path: "legacyNum",
              scope_paths: [("tenant", "tenant")],
              match_exp: None,
            }),
          ),
        ),
      ),
    ),
  ])
  let tkt_v2 = @core.Entity::new("EmptyTicket", properties=[
    @core.Property::string("title"),
    @core.Property::int(
      "ticketNo",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::ScopedSequence(
          @core.ScopedSequenceSpec::new(name="ticket_seq", scope=[
            @core.ScopedSequenceScopeItem::ScalarScope(
              name="project",
              scalar_type=@core.ScalarType::String,
              path="title",
            ),
          ]),
        ),
      ),
    ),
  ])
  let c_seq_v2 = make_controller_with_builtins(
    driver,
    @core.Schema::new(entities=[inv_v2, tkt_v2]),
  )
  let diff_seq = engine.generate_migration_diff(c_seq_v2)
  let mut saw_seed_req = false
  let mut saw_no_seed_req = false
  for req in diff_seq.required_decisions {
    match req {
      @migration.MigrationDecisionRequirement::ScopedSequenceSeed(
        sequence_name="invoice_seq",
        value_path="legacyNum",
        mode=@migration.ScopedSequenceSeedMode::Max,
        ..
      ) => saw_seed_req = true
      @migration.MigrationDecisionRequirement::ScopedSequenceNoSeed(
        sequence_name="ticket_seq",
        expected_host_count=0,
        ..
      ) => saw_no_seed_req = true
      _ => ()
    }
  }
  assert_true(saw_seed_req)
  assert_true(saw_no_seed_req)

  // Valid approval with Max mode -> PASSES
  let seq_decisions_max = build_default_decisions(diff_seq)
  let approved_seq_max = @migration.approve_migration_diff(
    diff_seq, seq_decisions_max,
  )
  let _ = engine.validate_approved_diff(c_seq_v2, Some(approved_seq_max))

  // Valid approval switching seed mode to Replace -> PASSES
  let seq_decisions_replace = seq_decisions_max.map(fn(d) {
    match d {
      @migration.MigrationDecision::ScopedSequenceSeed(
        id~,
        data_context~,
        sequence_name~,
        host_record~,
        target_property~,
        scope_signature~,
        value_path~,
        reason~,
        ..
      ) =>
        @migration.MigrationDecision::ScopedSequenceSeed(
          id~,
          data_context~,
          sequence_name~,
          host_record~,
          target_property~,
          scope_signature~,
          value_path~,
          mode=@migration.ScopedSequenceSeedMode::Replace,
          reason~,
        )
      other => other
    }
  })
  let _ = engine.validate_approved_diff(
    c_seq_v2,
    Some(@migration.approve_migration_diff(diff_seq, seq_decisions_replace)),
  )

  // Missing seed decision -> UnrebuildableComputation
  let seq_missing_seed = seq_decisions_max.filter(fn(d) {
    match d {
      @migration.MigrationDecision::ScopedSequenceSeed(..) => false
      _ => true
    }
  })
  let mut rejected_missing_seed = false
  try {
    let _ = engine.validate_approved_diff(
      c_seq_v2,
      Some(@migration.approve_migration_diff(diff_seq, seq_missing_seed)),
    )
  } catch {
    @migration.MigrationError::UnrebuildableComputation(..) =>
      rejected_missing_seed = true
    err =>
      fail(
        "expected UnrebuildableComputation for missing seed, got: " +
        err.message(),
      )
  }
  assert_true(rejected_missing_seed)

  // Now insert a row into EmptyTicket -> old no-seed approval MUST be rejected!
  let _ = c_seq_v1.create_fact(
    "EmptyTicket",
    Map([("title", @driver.SqlValue::Text("not-empty"))]),
  )
  let mut rejected_no_seed_drift = false
  try {
    let _ = engine.validate_approved_diff(c_seq_v2, Some(approved_seq_max))
  } catch {
    @migration.MigrationError::InvalidApprovedDiff(..) =>
      rejected_no_seed_drift = true
    err =>
      fail(
        "expected InvalidApprovedDiff when no-seed host became non-empty, got: " +
        err.message(),
      )
  }
  assert_true(rejected_no_seed_drift)

  // Regenerating diff on now-non-empty EmptyTicket produces NO no-seed requirement -> UnrebuildableComputation!
  let diff_seq_nonempty = engine.generate_migration_diff(c_seq_v2)
  let mut saw_no_seed_after_insert = false
  for req in diff_seq_nonempty.required_decisions {
    match req {
      @migration.MigrationDecisionRequirement::ScopedSequenceNoSeed(..) =>
        saw_no_seed_after_insert = true
      _ => ()
    }
  }
  assert_false(saw_no_seed_after_insert)
  let mut blocked_nonempty_unseeded = false
  try {
    let _ = engine.validate_approved_diff(
      c_seq_v2,
      Some(
        @migration.approve_migration_diff(
          diff_seq_nonempty,
          build_default_decisions(diff_seq_nonempty),
        ),
      ),
    )
  } catch {
    @migration.MigrationError::UnrebuildableComputation(..) =>
      blocked_nonempty_unseeded = true
    err =>
      fail(
        "expected UnrebuildableComputation for non-empty unseeded ScopedSequence, got: " +
        err.message(),
      )
  }
  assert_true(blocked_nonempty_unseeded)

  // 3b. Scope change on an existing ScopedSequence -> alters allocation_signature & requires seed/no-seed;
  //     mismatched scope_signature in decision is rejected!
  reset_driver_tables(driver)
  let sc_v1 = @core.Entity::new("ScopedDoc", properties=[
    @core.Property::string("org"),
    @core.Property::string("region"),
    @core.Property::int("legacySeq", nullable=true),
    @core.Property::int(
      "docNo",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::ScopedSequence(
          @core.ScopedSequenceSpec::new(
            name="doc_seq",
            scope=[
              @core.ScopedSequenceScopeItem::ScalarScope(
                name="org",
                scalar_type=@core.ScalarType::String,
                path="org",
              ),
            ],
            initialize_from=Some({
              record_name: "ScopedDoc",
              value_path: "legacySeq",
              scope_paths: [("org", "org")],
              match_exp: None,
            }),
          ),
        ),
      ),
    ),
  ])
  let c_sc_v1 = make_controller_with_builtins(
    driver,
    @core.Schema::new(entities=[sc_v1]),
  )
  let _ = engine.setup(
    c_sc_v1,
    options=@migration.SetupMigrationOptions::install(),
  )

  let sc_v2 = @core.Entity::new("ScopedDoc", properties=[
    @core.Property::string("org"),
    @core.Property::string("region"),
    @core.Property::int("legacySeq", nullable=true),
    @core.Property::int(
      "docNo",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::ScopedSequence(
          @core.ScopedSequenceSpec::new(
            name="doc_seq",
            scope=[
              @core.ScopedSequenceScopeItem::ScalarScope(
                name="org",
                scalar_type=@core.ScalarType::String,
                path="org",
              ),
              @core.ScopedSequenceScopeItem::ScalarScope(
                name="region",
                scalar_type=@core.ScalarType::String,
                path="region",
              ),
            ],
            initialize_from=Some({
              record_name: "ScopedDoc",
              value_path: "legacySeq",
              scope_paths: [("org", "org"), ("region", "region")],
              match_exp: None,
            }),
          ),
        ),
      ),
    ),
  ])
  let c_sc_v2 = make_controller_with_builtins(
    driver,
    @core.Schema::new(entities=[sc_v2]),
  )
  let diff_sc_change = engine.generate_migration_diff(c_sc_v2)
  let mut saw_sc_alloc_changed = false
  for ch in diff_sc_change.changes {
    match ch {
      @migration.MigrationChange::Computation(
        id="ScopedDoc.docNo",
        detected~,
        ..
      ) => saw_sc_alloc_changed = detected.allocation_signature_changed
      _ => ()
    }
  }
  assert_true(saw_sc_alloc_changed)
  // Mismatched scope_signature in ScopedSequenceSeed decision -> rejected!
  let bad_scope_sig_decs = build_default_decisions(diff_sc_change).map(fn(d) {
    match d {
      @migration.MigrationDecision::ScopedSequenceSeed(
        id~,
        data_context~,
        sequence_name~,
        host_record~,
        target_property~,
        value_path~,
        mode~,
        reason~,
        ..
      ) =>
        @migration.MigrationDecision::ScopedSequenceSeed(
          id~,
          data_context~,
          sequence_name~,
          host_record~,
          target_property~,
          scope_signature="wrong_scope_sig",
          value_path~,
          mode~,
          reason~,
        )
      other => other
    }
  })
  let mut rejected_bad_scope_sig = false
  try {
    let _ = engine.validate_approved_diff(
      c_sc_v2,
      Some(
        @migration.approve_migration_diff(diff_sc_change, bad_scope_sig_decs),
      ),
    )
  } catch {
    @migration.MigrationError::InvalidApprovedDiff(..) =>
      rejected_bad_scope_sig = true
    err =>
      fail(
        "expected InvalidApprovedDiff for wrong scope_signature, got: " +
        err.message(),
      )
  }
  assert_true(rejected_bad_scope_sig)
  // Valid scope-change seed approval -> PASSES!
  let _ = engine.validate_approved_diff(
    c_sc_v2,
    Some(
      @migration.approve_migration_diff(
        diff_sc_change,
        build_default_decisions(diff_sc_change),
      ),
    ),
  )

  // =========================================================================
  // 4. state-graph-mapping (StateMachine node add, remove, rename, initial change)
  // =========================================================================
  reset_driver_tables(driver)
  let make_sm_schema = fn(
    states : Array[String],
    initial : String,
    transfers : Array[(String, String)],
  ) -> @core.Schema raise @core.SchemaError {
    let state_nodes = states.map(fn(s) { @core.StateNodeSpec::new(s) })
    let prop_transfers = transfers.map(fn(pair) {
      @core.StateTransferSpec::new(
        current=pair.0,
        next=pair.1,
        trigger_record="Workflow",
        target_id_path="id",
        trigger_mutation=@core.MutationEventKind::Update,
      )
    })
    let global_transfers = transfers.map(fn(pair) {
      @core.StateTransferSpec::new(
        current=pair.0,
        next=pair.1,
        trigger_record="Workflow",
        target_id_path="id",
        trigger_mutation=@core.MutationEventKind::Update,
      )
    })
    let wf = @core.Entity::new("Workflow", properties=[
      @core.Property::string("title"),
      @core.Property::string(
        "state",
        computation=Some(
          @core.ComputationSpec::StateMachine(
            @core.StateMachineSpec::new(
              states=state_nodes,
              initial_state=initial,
              transfers=prop_transfers,
            ),
          ),
        ),
      ),
    ])
    let g_sm = @core.RealDictionary::new(
      "globalPhase",
      @core.ScalarType::String,
      computation=Some(
        @core.ComputationSpec::StateMachine(
          @core.StateMachineSpec::new(
            states=state_nodes,
            initial_state=initial,
            transfers=global_transfers,
          ),
        ),
      ),
    )
    @core.Schema::new(entities=[wf], dictionaries=[g_sm])
  }

  let sm_v1 = make_sm_schema(["pending", "approved", "archived"], "pending", [
    ("pending", "approved"),
    ("approved", "archived"),
  ])
  let c_sm_v1 = make_controller_with_builtins(driver, sm_v1)
  let _ = engine.setup(
    c_sm_v1,
    options=@migration.SetupMigrationOptions::install(),
  )

  // 4a. Purely added node ("refunded") with no removals and same initial -> NO state-graph-mapping required!
  let sm_add_only = make_sm_schema(
    ["pending", "approved", "archived", "refunded"],
    "pending",
    [("pending", "approved"), ("approved", "archived")],
  )
  let c_sm_add = make_controller_with_builtins(driver, sm_add_only)
  let diff_sm_add = engine.generate_migration_diff(c_sm_add)
  for req in diff_sm_add.required_decisions {
    match req {
      @migration.MigrationDecisionRequirement::StateGraphMapping(..) =>
        fail("purely added node must not require state-graph-mapping")
      _ => ()
    }
  }

  // 4b. Removed / renamed non-initial node ("approved" -> "accepted")
  let sm_rename = make_sm_schema(
    ["pending", "accepted", "archived"],
    "pending",
    [("pending", "accepted"), ("accepted", "archived")],
  )
  let c_sm_rename = make_controller_with_builtins(driver, sm_rename)
  let diff_sm_rename = engine.generate_migration_diff(c_sm_rename)
  assert_false(diff_sm_rename.compatibility.compatible)
  let mut saw_prop_sg = false
  let mut saw_global_sg = false
  for req in diff_sm_rename.required_decisions {
    match req {
      @migration.MigrationDecisionRequirement::StateGraphMapping(
        data_context="Workflow.state",
        removed_state_names~,
        added_state_names~,
        next_initial_state_name="pending",
        ..
      ) => {
        assert_eq(removed_state_names, ["approved"])
        assert_eq(added_state_names, ["accepted"])
        saw_prop_sg = true
      }
      @migration.MigrationDecisionRequirement::StateGraphMapping(
        data_context="global:globalPhase",
        removed_state_names~,
        added_state_names~,
        ..
      ) => {
        assert_eq(removed_state_names, ["approved"])
        assert_eq(added_state_names, ["accepted"])
        saw_global_sg = true
      }
      _ => ()
    }
  }
  assert_true(saw_prop_sg)
  assert_true(saw_global_sg)

  let sm_handlers = make_default_test_handlers()

  // Missing mapping key (empty map) -> rejected
  let bad_missing_key = build_default_decisions(diff_sm_rename).map(fn(d) {
    match d {
      @migration.MigrationDecision::StateGraphMapping(
        data_context="Workflow.state",
        reason~,
        ..
      ) =>
        @migration.MigrationDecision::StateGraphMapping(
          data_context="Workflow.state",
          mapping=Map([]),
          reason~,
        )
      other => other
    }
  })
  let mut rejected_sm_missing_key = false
  try {
    let _ = engine.validate_approved_diff(
      c_sm_rename,
      Some(@migration.approve_migration_diff(diff_sm_rename, bad_missing_key)),
      handlers=sm_handlers,
    )
  } catch {
    @migration.MigrationError::InvalidApprovedDiff(..) =>
      rejected_sm_missing_key = true
    err =>
      fail(
        "expected InvalidApprovedDiff for missing mapping key, got: " +
        err.message(),
      )
  }
  assert_true(rejected_sm_missing_key)

  // Extra mapping key (mapping still-legal "pending") -> rejected
  let bad_extra_key = build_default_decisions(diff_sm_rename).map(fn(d) {
    match d {
      @migration.MigrationDecision::StateGraphMapping(
        data_context="Workflow.state",
        reason~,
        ..
      ) =>
        @migration.MigrationDecision::StateGraphMapping(
          data_context="Workflow.state",
          mapping=Map([
            ("approved", Some("accepted")),
            ("pending", Some("pending")),
          ]),
          reason~,
        )
      other => other
    }
  })
  let mut rejected_sm_extra_key = false
  try {
    let _ = engine.validate_approved_diff(
      c_sm_rename,
      Some(@migration.approve_migration_diff(diff_sm_rename, bad_extra_key)),
      handlers=sm_handlers,
    )
  } catch {
    @migration.MigrationError::InvalidApprovedDiff(..) =>
      rejected_sm_extra_key = true
    err =>
      fail(
        "expected InvalidApprovedDiff for extra mapping key, got: " +
        err.message(),
      )
  }
  assert_true(rejected_sm_extra_key)

  // Illegal target state ("ghost") -> rejected
  let bad_target = build_default_decisions(diff_sm_rename).map(fn(d) {
    match d {
      @migration.MigrationDecision::StateGraphMapping(
        data_context="Workflow.state",
        reason~,
        ..
      ) =>
        @migration.MigrationDecision::StateGraphMapping(
          data_context="Workflow.state",
          mapping=Map([("approved", Some("ghost"))]),
          reason~,
        )
      other => other
    }
  })
  let mut rejected_sm_illegal_target = false
  try {
    let _ = engine.validate_approved_diff(
      c_sm_rename,
      Some(@migration.approve_migration_diff(diff_sm_rename, bad_target)),
      handlers=sm_handlers,
    )
  } catch {
    @migration.MigrationError::InvalidApprovedDiff(..) =>
      rejected_sm_illegal_target = true
    err =>
      fail(
        "expected InvalidApprovedDiff for illegal mapping target, got: " +
        err.message(),
      )
  }
  assert_true(rejected_sm_illegal_target)

  // Contradiction: pairing StateGraphMapping with Computation(Unchanged) -> rejected
  let bad_contradiction = [
    @migration.MigrationDecision::Computation(
      id="Workflow.state",
      data_context="Workflow.state",
      decision=@migration.ComputationDecisionKind::Unchanged,
      reason="contradictory",
    ),
    @migration.MigrationDecision::Computation(
      id="global:globalPhase",
      data_context="global:globalPhase",
      decision=@migration.ComputationDecisionKind::StateOnly,
      reason="state-only",
    ),
    @migration.MigrationDecision::StateGraphMapping(
      data_context="Workflow.state",
      mapping=Map([("approved", Some("accepted"))]),
      reason="map",
    ),
    @migration.MigrationDecision::StateGraphMapping(
      data_context="global:globalPhase",
      mapping=Map([("approved", None)]),
      reason="map",
    ),
  ]
  let mut rejected_sm_contradiction = false
  try {
    let _ = engine.validate_approved_diff(
      c_sm_rename,
      Some(@migration.approve_migration_diff(diff_sm_rename, bad_contradiction)),
    )
  } catch {
    @migration.MigrationError::InvalidApprovedDiff(..) =>
      rejected_sm_contradiction = true
    err =>
      fail(
        "expected InvalidApprovedDiff for state-graph contradiction, got: " +
        err.message(),
      )
  }
  assert_true(rejected_sm_contradiction)

  // Valid StateOnly approval + valid explicit mapping (Some & None) -> PASSES without EventRebuildHandler!
  let valid_state_only = [
    @migration.MigrationDecision::Computation(
      id="Workflow.state",
      data_context="Workflow.state",
      decision=@migration.ComputationDecisionKind::StateOnly,
      reason="state-only remap",
    ),
    @migration.MigrationDecision::Computation(
      id="global:globalPhase",
      data_context="global:globalPhase",
      decision=@migration.ComputationDecisionKind::StateOnly,
      reason="state-only remap",
    ),
    @migration.MigrationDecision::StateGraphMapping(
      data_context="Workflow.state",
      mapping=Map([("approved", Some("accepted"))]),
      reason="map to accepted",
    ),
    @migration.MigrationDecision::StateGraphMapping(
      data_context="global:globalPhase",
      mapping=Map([("approved", None)]),
      reason="fallback to initial",
    ),
  ]
  let plan_sm_state_only = engine.validate_approved_diff(
    c_sm_rename,
    Some(@migration.approve_migration_diff(diff_sm_rename, valid_state_only)),
  )
  assert_eq(plan_sm_state_only.rebuild_plan.length(), 2)
  assert_false(plan_sm_state_only.rebuild_plan[0].rebuild_output)

  // 4c. Initial state renamed (old initial state "pending" removed, replaced by "queued")
  let sm_init_rename = make_sm_schema(
    ["queued", "approved", "archived"],
    "queued",
    [("queued", "approved"), ("approved", "archived")],
  )
  let c_sm_init_rename = make_controller_with_builtins(driver, sm_init_rename)
  let diff_sm_init_rename = engine.generate_migration_diff(c_sm_init_rename)
  let mut saw_init_rename_req = false
  for req in diff_sm_init_rename.required_decisions {
    match req {
      @migration.MigrationDecisionRequirement::StateGraphMapping(
        data_context="Workflow.state",
        removed_state_names~,
        added_state_names~,
        previous_initial_state_name="pending",
        next_initial_state_name="queued",
        ..
      ) => {
        assert_eq(removed_state_names, ["pending"])
        assert_eq(added_state_names, ["queued"])
        saw_init_rename_req = true
      }
      _ => ()
    }
  }
  assert_true(saw_init_rename_req)
  let _ = engine.validate_approved_diff(
    c_sm_init_rename,
    Some(
      @migration.approve_migration_diff(
        diff_sm_init_rename,
        build_default_decisions(diff_sm_init_rename),
      ),
    ),
    handlers=sm_handlers,
  )

  // 4d. Initial state changed while keeping same node names -> requires StateGraphMapping with empty map
  let sm_init_switch = make_sm_schema(
    ["pending", "approved", "archived"],
    "approved",
    [("pending", "approved"), ("approved", "archived")],
  )
  let c_sm_init = make_controller_with_builtins(driver, sm_init_switch)
  let diff_sm_init = engine.generate_migration_diff(c_sm_init)
  let mut saw_init_switch_req = false
  for req in diff_sm_init.required_decisions {
    match req {
      @migration.MigrationDecisionRequirement::StateGraphMapping(
        data_context="Workflow.state",
        removed_state_names~,
        previous_initial_state_name="pending",
        next_initial_state_name="approved",
        ..
      ) => {
        assert_eq(removed_state_names, [])
        saw_init_switch_req = true
      }
      _ => ()
    }
  }
  assert_true(saw_init_switch_req)
  let _ = engine.validate_approved_diff(
    c_sm_init,
    Some(
      @migration.approve_migration_diff(
        diff_sm_init,
        build_default_decisions(diff_sm_init),
      ),
    ),
    handlers=sm_handlers,
  )

  // =========================================================================
  // 5. Custom PropertyType extension migration (entity + relation, args vs dialect type)
  // =========================================================================
  reset_driver_tables(driver)
  let token_v1 = @core.CustomPropertyTypeDesc::new(
    "opaque_token",
    sqlite_type="TEXT",
    postgres_type="TEXT",
    args=Some(Json::object(Map([("version", Json::number(1.0))]))),
  )
  let vec_v1 = @core.CustomPropertyTypeDesc::new(
    "pte_vec",
    sqlite_type="TEXT",
    postgres_type="TEXT",
    args=Some(Json::object(Map([("dims", Json::number(4.0))]))),
  )
  let doc_v1 = @core.Entity::new("Doc", properties=[
    @core.Property::string("title"),
    @core.Property::custom("token", token_v1, nullable=true),
    @core.Property::custom("vec", vec_v1, nullable=true),
  ])
  let doc_rel_v1 = @core.Relation::new(
    name=Some("DocRef"),
    source="Doc",
    source_property="refsOut",
    target="Doc",
    target_property="refsIn",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[@core.Property::custom("edgeToken", token_v1, nullable=true)],
  )
  let pte_schema_v1 = @core.Schema::new(
    entities=[doc_v1],
    relations=[doc_rel_v1],
    custom_property_types=[token_v1, vec_v1],
  )
  let c_pte_v1 = make_controller_with_builtins(driver, pte_schema_v1)
  let _ = engine.setup(
    c_pte_v1,
    options=@migration.SetupMigrationOptions::install(),
  )

  // 5a. Same custom PropertyType contract -> identical hash, zero property changes
  let c_pte_same = make_controller_with_builtins(driver, pte_schema_v1)
  let diff_pte_same = engine.generate_migration_diff(c_pte_same)
  assert_eq(diff_pte_same.from_model_hash, diff_pte_same.to_model_hash)
  assert_eq(diff_pte_same.changes.length(), 0)
  assert_true(diff_pte_same.compatibility.compatible)

  // 5b. Args-only change (physical sqlite_type & postgres_type unchanged) on BOTH entity & relation,
  //     plus adding a new custom PropertyType column -> detected as Property(Changed), NOT physically blocked!
  let token_v2_args = @core.CustomPropertyTypeDesc::new(
    "opaque_token",
    sqlite_type="TEXT",
    postgres_type="TEXT",
    args=Some(Json::object(Map([("version", Json::number(2.0))]))),
  )
  let tag_type_new = @core.CustomPropertyTypeDesc::new(
    "tag_blob",
    sqlite_type="TEXT",
    postgres_type="JSONB",
  )
  let doc_v2_args = @core.Entity::new("Doc", properties=[
    @core.Property::string("title"),
    @core.Property::custom("token", token_v2_args, nullable=true),
    @core.Property::custom("vec", vec_v1, nullable=true),
    @core.Property::custom("extraTag", tag_type_new, nullable=true),
  ])
  let doc_rel_v2_args = @core.Relation::new(
    name=Some("DocRef"),
    source="Doc",
    source_property="refsOut",
    target="Doc",
    target_property="refsIn",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::custom("edgeToken", token_v2_args, nullable=true),
    ],
  )
  let c_pte_v2_args = make_controller_with_builtins(
    driver,
    @core.Schema::new(entities=[doc_v2_args], relations=[doc_rel_v2_args], custom_property_types=[
      token_v2_args, vec_v1, tag_type_new,
    ]),
  )
  let diff_pte_args = engine.generate_migration_diff(c_pte_v2_args)
  assert_true(diff_pte_args.from_model_hash != diff_pte_args.to_model_hash)
  assert_eq(diff_pte_args.summary.blocking_change_count, 0)
  let mut saw_entity_args_chg = false
  let mut saw_rel_args_chg = false
  let mut saw_new_custom_prop = false
  for ch in diff_pte_args.changes {
    match ch {
      @migration.MigrationChange::Property(
        data_context="property:Doc.token",
        change_type=@migration.ChangeType::Changed,
        reason~,
        ..
      ) => {
        assert_true(reason.contains("args"))
        saw_entity_args_chg = true
      }
      @migration.MigrationChange::Property(
        data_context="property:DocRef.edgeToken",
        change_type=@migration.ChangeType::Changed,
        reason~,
        ..
      ) => {
        assert_true(reason.contains("args"))
        saw_rel_args_chg = true
      }
      @migration.MigrationChange::Property(
        data_context="property:Doc.extraTag",
        change_type=@migration.ChangeType::Added,
        ..
      ) => saw_new_custom_prop = true
      _ => ()
    }
  }
  assert_true(saw_entity_args_chg)
  assert_true(saw_rel_args_chg)
  assert_true(saw_new_custom_prop)
  let _ = engine.validate_approved_diff(
    c_pte_v2_args,
    Some(
      @migration.approve_migration_diff(
        diff_pte_args,
        build_default_decisions(diff_pte_args),
      ),
    ),
  )

  // 5c. Dialect column type change on custom PropertyType (TEXT -> JSONB / BLOB) -> PhysicalLayoutChange!
  let vec_v2_retype = @core.CustomPropertyTypeDesc::new(
    "pte_vec",
    sqlite_type="BLOB",
    postgres_type="BYTEA",
    args=Some(Json::object(Map([("dims", Json::number(8.0))]))),
  )
  let doc_v2_retype = @core.Entity::new("Doc", properties=[
    @core.Property::string("title"),
    @core.Property::custom("token", token_v1, nullable=true),
    @core.Property::custom("vec", vec_v2_retype, nullable=true),
  ])
  let c_pte_retype = make_controller_with_builtins(
    driver,
    @core.Schema::new(entities=[doc_v2_retype], relations=[doc_rel_v1], custom_property_types=[
      token_v1, vec_v2_retype,
    ]),
  )
  let diff_pte_retype = engine.generate_migration_diff(c_pte_retype)
  assert_false(diff_pte_retype.compatibility.compatible)
  assert_true(diff_pte_retype.summary.blocking_change_count > 0)
  let mut got_pte_block = false
  try {
    let _ = engine.validate_approved_diff(
      c_pte_retype,
      Some(
        @migration.approve_migration_diff(
          diff_pte_retype,
          build_default_decisions(diff_pte_retype),
        ),
      ),
    )
  } catch {
    @migration.MigrationError::PhysicalLayoutChange(logical_path="Doc.vec", ..) =>
      got_pte_block = true
    err =>
      fail(
        "expected PhysicalLayoutChange for Doc.vec dialect type change, got: " +
        err.message(),
      )
  }
  assert_true(got_pte_block)
}

///|
async test "[Q07-C1-D1] two-phase generate_migration_diff, validate_approved_diff, compatibility, constraint fingerprint drift, and blocking errors on SQLite and PostgreSQL" {
  // 1. SQLite
  let sqlite_driver = @driver.SqliteDriver::open_memory()
  run_c1_d1_suite(sqlite_driver)
  @driver.DatabaseDriver::close(sqlite_driver)

  // 2. Real PostgreSQL (127.0.0.1:55439, isolated DB)
  let pg_ok : Bool = @driver.with_isolated_pg_db("q07_c1_d1", async fn(pg) {
    run_c1_d1_suite(pg)
    true
  })
  assert_true(pg_ok)
}

///|
async test "[Q07-C1-D2] specialized diff and approval contracts (computation-takeover, empty-fact-record-removal, scoped-sequence seed/no-seed, state-graph-mapping, custom PropertyType) on SQLite and PostgreSQL" {
  // 1. SQLite
  let sqlite_driver = @driver.SqliteDriver::open_memory()
  run_c1_d2_suite(sqlite_driver)
  @driver.DatabaseDriver::close(sqlite_driver)

  // 2. Real PostgreSQL (127.0.0.1:55439, isolated DB)
  let pg_ok : Bool = @driver.with_isolated_pg_db("q07_c1_d2", async fn(pg) {
    run_c1_d2_suite(pg)
    true
  })
  assert_true(pg_ok)
}
