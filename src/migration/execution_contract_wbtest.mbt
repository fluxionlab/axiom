///|
fn exec_test_build_decisions(
  diff : MigrationDiff,
  event_handler_ref~ : String = "default_event_handler",
  async_handler_ref~ : String = "default_async_handler",
  comp_overrides~ : Map[String, ComputationDecisionKind] = Map([]),
  seq_seed_mode_override~ : ScopedSequenceSeedMode? = None,
  unclaimed? : UnclaimedStateDecision,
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
      MigrationDecisionRequirement::EventRebuildHandler(data_context~, reason~) =>
        decisions.push(
          MigrationDecision::EventRebuildHandler(
            data_context~,
            handler_ref=event_handler_ref,
            reason~,
          ),
        )
      MigrationDecisionRequirement::StateGraphMapping(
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
            handler_ref=async_handler_ref,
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
            mode=seq_seed_mode_override.unwrap_or(mode),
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
      UnfinishedWork(..) | UnclaimedLinks(..) => ()
      // Only what a test gives a decision on has one.
      UnclaimedComputationState(computation_id~, data_context~, reason~, ..) =>
        if unclaimed is Some(decision) {
          decisions.push(
            UnclaimedComputationState(
              computation_id~,
              data_context~,
              decision~,
              reason~,
            ),
          )
        }
    }
  }
  decisions
}

///|
fn make_e1_v1_schema() -> @core.Schema raise @core.SchemaError {
  let account = @core.Entity::new(
    "Account",
    properties=[
      @core.Property::string("handle", nullable=false),
      @core.Property::string("email", nullable=false),
      @core.Property::string("status", nullable=false),
      @core.Property::string("code"),
      @core.Property::string("region"),
    ],
    identity=Some(@core.EntityIdentity::new("acct_handle_id", ["handle"])),
    constraints=[
      @core.UniqueConstraint::new("email_uq", ["email"]),
      @core.UniqueConstraint::new(
        "active_code_uq",
        ["code"],
        where_clause=Some(
          @core.BoolExp::atom(
            "status",
            @core.MatchOp::eq(Json::string("active")),
          ),
        ),
      ),
    ],
    non_null_constraints=[@core.NonNullConstraint::new("handle_nn", "handle")],
  )
  let unused_legacy = @core.Entity::new("UnusedLegacy", properties=[
    @core.Property::string("note"),
  ])
  @core.Schema::new(entities=[account, unused_legacy])
}

///|
/// Compatible additive v1 -> v1b schema (only adds nullable column & new entity/join table)
/// so `DeclaredCompatible` read-only attach by v1 can be verified.
fn make_e1_v1b_compat_schema() -> @core.Schema raise @core.SchemaError {
  let account = @core.Entity::new(
    "Account",
    properties=[
      @core.Property::string("handle", nullable=false),
      @core.Property::string("email", nullable=false),
      @core.Property::string("status", nullable=false),
      @core.Property::string("code"),
      @core.Property::string("region"),
      @core.Property::string("nickname"),
    ],
    identity=Some(@core.EntityIdentity::new("acct_handle_id", ["handle"])),
    constraints=[
      @core.UniqueConstraint::new("email_uq", ["email"]),
      @core.UniqueConstraint::new(
        "active_code_uq",
        ["code"],
        where_clause=Some(
          @core.BoolExp::atom(
            "status",
            @core.MatchOp::eq(Json::string("active")),
          ),
        ),
      ),
    ],
    non_null_constraints=[@core.NonNullConstraint::new("handle_nn", "handle")],
  )
  let unused_legacy = @core.Entity::new("UnusedLegacy", properties=[
    @core.Property::string("note"),
  ])
  let project = @core.Entity::new(
    "Project",
    properties=[
      @core.Property::string("slug", nullable=false),
      @core.Property::string("title", nullable=false),
      @core.Property::string("summary"),
    ],
    identity=Some(@core.EntityIdentity::new("project_slug_id", ["slug"])),
    constraints=[@core.UniqueConstraint::new("project_title_uq", ["title"])],
    non_null_constraints=[@core.NonNullConstraint::new("summary_nn", "summary")],
  )
  // Task references Project (tests FK topological table creation order)
  let task = @core.Entity::new("Task", properties=[
    @core.Property::string("title", nullable=false),
  ])
  let task_project = @core.Relation::new(
    name=Some("TaskProject"),
    source="Task",
    source_property="project",
    target="Project",
    target_property="tasks",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let task_assignee = @core.Relation::new(
    name=Some("TaskAssignee"),
    source="Task",
    source_property="assignee",
    target="Account",
    target_property="assigned_tasks",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let acct_project = @core.Relation::new(
    name=Some("AccountProject"),
    source="Account",
    source_property="projects",
    target="Project",
    target_property="members",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[@core.Property::string("role")],
  )
  @core.Schema::new(entities=[account, unused_legacy, project, task], relations=[
    task_project, task_assignee, acct_project,
  ])
}

///|
/// v2 schema: relaxes `email_uq` to partial unique (status == 'active'), removes `active_code_uq`,
/// adds `tag_uq` on `tag`, changes `Entity.identity` to `["handle", "region"]`,
/// drops empty `UnusedLegacy`, and keeps unchanged `handle_nn` on Account.
fn make_e1_v2_reconcile_schema(
  add_pg_plan_non_null~ : Bool = false,
  remove_handle_nn~ : Bool = false,
) -> @core.Schema raise @core.SchemaError {
  let nn_list : Array[@core.NonNullConstraint] = []
  if !remove_handle_nn {
    nn_list.push(@core.NonNullConstraint::new("handle_nn", "handle"))
  }
  if add_pg_plan_non_null {
    nn_list.push(@core.NonNullConstraint::new("plan_nn", "plan"))
  }
  let account = @core.Entity::new(
    "Account",
    properties=[
      @core.Property::string("handle", nullable=false),
      @core.Property::string("email", nullable=false),
      @core.Property::string("status", nullable=false),
      @core.Property::string("code"),
      @core.Property::string("region"),
      @core.Property::string("nickname"),
      @core.Property::string(
        "plan",
        default_value=Some(@core.DefaultValueSpec::literal(Json::string("pro"))),
      ),
      @core.Property::string("tag"),
    ],
    identity=Some(
      @core.EntityIdentity::new("acct_handle_region_id", ["handle", "region"]),
    ),
    constraints=[
      // Redefined same physical name: previously global Unique, now PartialUnique where status=='active'
      @core.UniqueConstraint::new(
        "email_uq",
        ["email"],
        where_clause=Some(
          @core.BoolExp::atom(
            "status",
            @core.MatchOp::eq(Json::string("active")),
          ),
        ),
      ),
      // Brand new unique constraint on tag
      @core.UniqueConstraint::new("tag_uq", ["tag"]),
    ],
    non_null_constraints=nn_list,
  )
  let project = @core.Entity::new(
    "Project",
    properties=[
      @core.Property::string("slug", nullable=false),
      @core.Property::string("title", nullable=false),
      @core.Property::string("summary"),
    ],
    identity=Some(@core.EntityIdentity::new("project_slug_id", ["slug"])),
    constraints=[@core.UniqueConstraint::new("project_title_uq", ["title"])],
    non_null_constraints=[@core.NonNullConstraint::new("summary_nn", "summary")],
  )
  let task = @core.Entity::new("Task", properties=[
    @core.Property::string("title", nullable=false),
  ])
  let task_project = @core.Relation::new(
    name=Some("TaskProject"),
    source="Task",
    source_property="project",
    target="Project",
    target_property="tasks",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let task_assignee = @core.Relation::new(
    name=Some("TaskAssignee"),
    source="Task",
    source_property="assignee",
    target="Account",
    target_property="assigned_tasks",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let acct_project = @core.Relation::new(
    name=Some("AccountProject"),
    source="Account",
    source_property="projects",
    target="Project",
    target_property="members",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[@core.Property::string("role")],
  )
  @core.Schema::new(entities=[account, project, task], relations=[
    task_project, task_assignee, acct_project,
  ])
}

///|
async fn run_e1_suite_on_driver(
  driver : &@driver.DatabaseDriver,
  is_pg : Bool,
) -> Unit {
  let clock = @runtime.ManualClock::new(initial_ms=1700000000000L)
  let engine = MigrationEngine::new()

  // 1. Install v1 and populate initial facts
  let s_v1 = make_e1_v1_schema()
  let ctrl_v1 = @runtime.Controller::new(s_v1, driver, clock~)
  let install_out = engine.setup(
    ctrl_v1,
    options=SetupMigrationOptions::install(),
  )
  assert_true(install_out.installed)
  let v1_hash = install_out.model_hash

  let a1 = ctrl_v1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Account",
      Map([
        ("handle", @driver.SqlValue::Text("alice")),
        ("email", @driver.SqlValue::Text("alice@ex.com")),
        ("status", @driver.SqlValue::Text("active")),
        ("code", @driver.SqlValue::Text("C1")),
        ("region", @driver.SqlValue::Text("us")),
      ]),
    )
  let a2 = ctrl_v1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Account",
      Map([
        ("handle", @driver.SqlValue::Text("bob")),
        ("email", @driver.SqlValue::Text("bob@ex.com")),
        ("status", @driver.SqlValue::Text("archived")),
        ("code", @driver.SqlValue::Text("C1")),
        ("region", @driver.SqlValue::Text("eu")),
      ]),
    )
  let a1_id = a1.id().unwrap()
  let a2_id = a2.id().unwrap()

  // 2. Compatible additive migration v1 -> v1b (dry_run first, then real)
  let s_v1b = make_e1_v1b_compat_schema()
  let ctrl_v1b = @runtime.Controller::new(s_v1b, driver, clock~)
  let diff_1b = engine.generate_migration_diff(ctrl_v1b)
  let approved_1b = approve_migration_diff(
    diff_1b,
    exec_test_build_decisions(diff_1b),
  )

  // Dry-run must not mutate catalog or manifest
  let dry_plan = engine.migrate(
    ctrl_v1b,
    options=MigrationOptions::new(approved_diff=Some(approved_1b), dry_run=true),
  )
  assert_true(dry_plan.dry_run)
  let cat_after_dry = introspect_database_catalog(driver)
  assert_false(cat_after_dry.tables.contains("Project"))
  assert_eq(load_migration_manifest(driver).unwrap().model_hash, v1_hash)

  // Real additive migration v1 -> v1b
  let plan_1b = engine.migrate(
    ctrl_v1b,
    options=MigrationOptions::new(approved_diff=Some(approved_1b)),
  )
  assert_false(plan_1b.dry_run)
  assert_true(plan_1b.compatibility.compatible)

  let m_after_1b = load_migration_manifest(driver).unwrap()
  assert_eq(m_after_1b.model_hash, plan_1b.to_model_hash)
  assert_eq(m_after_1b.compatible_from, Some([v1_hash]))

  // Verify new entity tables (Project before Task), join table, new column, and inline NonNull CHECK
  let cat_1b = introspect_database_catalog(driver)
  let join_table_name = match
    ctrl_v1b
    .storage(@kernel.Cap::mint())
    .table_map(@kernel.Cap::mint())
    .get_relation("AccountProject")
    .unwrap().layout {
    @storage.RelationLayout::JoinTable(table_name~, ..) => table_name
    _ => fail("expected JoinTable for AccountProject")
  }
  assert_true(cat_1b.tables.contains("Project"))
  assert_true(cat_1b.tables.contains("Task"))
  assert_true(cat_1b.tables.contains(join_table_name))
  assert_true(
    cat_1b.tables.get("Account").unwrap().columns.contains("nickname"),
  )
  assert_eq(
    find_constraint_reconciliation_violations(
      ctrl_v1b.storage(@kernel.Cap::mint()),
      cat_1b,
    ).length(),
    0,
  )

  // Verify existing Account rows survived v1 -> v1b intact
  let a1_after_1b = ctrl_v1b
    .find_one(
      "Account",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(a1_id)),
    )
    .unwrap()
  assert_eq(a1_after_1b.get("handle"), Some(@driver.SqlValue::Text("alice")))

  // Verify new table inline NonNullConstraint CHECK is actually enforced by SQLite & PG!
  let mut proj_nn_rejected = false
  try {
    let _ = ctrl_v1b
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "Project",
        Map([
          ("slug", @driver.SqlValue::Text("no_summary")),
          ("title", @driver.SqlValue::Text("No Summary")),
          ("summary", @driver.SqlValue::Null),
        ]),
      )
  } catch {
    @runtime.RuntimeError::Storage(
      @storage.StorageError::NonNullConstraintViolation(
        constraint="summary_nn",
        ..
      ),
    ) => proj_nn_rejected = true
    other =>
      fail(
        "expected Project summary_nn NonNullConstraintViolation, got " +
        @debug.to_string(other),
      )
  }
  assert_true(proj_nn_rejected)

  // Verify new tables & join table accept writes (including Entity.identity ON CONFLICT on Project!)
  let proj1 = ctrl_v1b
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Project",
      Map([
        ("slug", @driver.SqlValue::Text("core")),
        ("title", @driver.SqlValue::Text("Core Engine")),
        ("summary", @driver.SqlValue::Text("Core summary")),
      ]),
    )
  let proj1_dup = ctrl_v1b
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Project",
      Map([
        ("slug", @driver.SqlValue::Text("core")),
        ("title", @driver.SqlValue::Text("Ignored Dup")),
        ("summary", @driver.SqlValue::Text("Ignored summary")),
      ]),
    )
  assert_eq(proj1.id(), proj1_dup.id())
  let _ = ctrl_v1b
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Task",
      Map([
        ("title", @driver.SqlValue::Text("Ship DDL")),
        ("project", @driver.SqlValue::Text(proj1.id().unwrap())),
        ("assignee", @driver.SqlValue::Text(a1_id)),
      ]),
    )
  let _ = ctrl_v1b
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "AccountProject",
      a1_id,
      proj1.id().unwrap(),
      properties=Map([("role", @driver.SqlValue::Text("owner"))]),
    )

  // Verify setup(Attach): Exact for v1b AND DeclaredCompatible read-only for v1!
  let ctrl_v1b_attach = @runtime.Controller::new(s_v1b, driver, clock~)
  let out_exact = engine.setup(
    ctrl_v1b_attach,
    options=SetupMigrationOptions::attach(),
  )
  assert_eq(out_exact.mode, Some(SetupManifestMode::Exact))

  let ctrl_v1_readonly = @runtime.Controller::new(s_v1, driver, clock~)
  let out_compat = engine.setup(
    ctrl_v1_readonly,
    options=SetupMigrationOptions::attach(),
  )
  assert_eq(out_compat.mode, Some(SetupManifestMode::DeclaredCompatible))
  assert_eq(ctrl_v1_readonly.find_records("Account").length(), 2)

  // 3. Test SQLite DialectCapability explicit rejection on existing-table NonNullConstraint add/drop
  if !is_pg {
    let s_sqlite_add_nn = make_e1_v2_reconcile_schema(add_pg_plan_non_null=true)
    let ctrl_add_nn = @runtime.Controller::new(s_sqlite_add_nn, driver, clock~)
    let diff_add_nn = engine.generate_migration_diff(ctrl_add_nn)
    let appr_add_nn = approve_migration_diff(
      diff_add_nn,
      exec_test_build_decisions(diff_add_nn),
    )
    let mut got_cap_add = false
    try {
      let _ = engine.migrate(
        ctrl_add_nn,
        options=MigrationOptions::new(approved_diff=Some(appr_add_nn)),
      )
    } catch {
      MigrationError::DialectCapability(
        dialect=@driver.Dialect::Sqlite,
        operation="add-non-null-constraint",
        ..
      ) => got_cap_add = true
      other =>
        fail(
          "expected SQLite DialectCapability on add NonNull, got " +
          @debug.to_string(other),
        )
    }
    assert_true(got_cap_add)

    let s_sqlite_drop_nn = make_e1_v2_reconcile_schema(remove_handle_nn=true)
    let ctrl_drop_nn = @runtime.Controller::new(
      s_sqlite_drop_nn,
      driver,
      clock~,
    )
    let diff_drop_nn = engine.generate_migration_diff(ctrl_drop_nn)
    let appr_drop_nn = approve_migration_diff(
      diff_drop_nn,
      exec_test_build_decisions(diff_drop_nn),
    )
    let mut got_cap_drop = false
    try {
      let _ = engine.migrate(
        ctrl_drop_nn,
        options=MigrationOptions::new(approved_diff=Some(appr_drop_nn)),
      )
    } catch {
      MigrationError::DialectCapability(
        dialect=@driver.Dialect::Sqlite,
        operation="drop-non-null-constraint",
        ..
      ) => got_cap_drop = true
      other =>
        fail(
          "expected SQLite DialectCapability on drop NonNull, got " +
          @debug.to_string(other),
        )
    }
    assert_true(got_cap_drop)
    // Verify manifest was NOT mutated by rejected SQLite capability attempts
    assert_eq(
      load_migration_manifest(driver).unwrap().model_hash,
      plan_1b.to_model_hash,
    )
  }

  // 4. Test stale EmptyFactRecordRemoval rejection when row appears between diff and migrate
  let s_v2 = make_e1_v2_reconcile_schema(add_pg_plan_non_null=is_pg)
  let ctrl_v2_bad = @runtime.Controller::new(s_v2, driver, clock~)
  let diff_v2 = engine.generate_migration_diff(ctrl_v2_bad)
  let appr_v2 = approve_migration_diff(
    diff_v2,
    exec_test_build_decisions(diff_v2),
  )

  let stale_row = ctrl_v1b
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "UnusedLegacy",
      Map([("note", @driver.SqlValue::Text("appeared"))]),
    )
  let mut stale_empty_rejected = false
  try {
    let _ = engine.migrate(
      ctrl_v2_bad,
      options=MigrationOptions::new(approved_diff=Some(appr_v2)),
    )
  } catch {
    MigrationError::PhysicalLayoutChange(..) => stale_empty_rejected = true
    other =>
      fail(
        "expected PhysicalLayoutChange for non-empty UnusedLegacy, got " +
        @debug.to_string(other),
      )
  }
  assert_true(stale_empty_rejected)
  let _ = ctrl_v1b
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "UnusedLegacy",
      @storage.MatchExp::Eq(
        "id",
        @driver.SqlValue::Text(stale_row.id().unwrap()),
      ),
    )

  // 5. Real v1b -> v2 migration with:
  //    - drop empty UnusedLegacy table
  //    - redefine email_uq (global Unique -> PartialUnique status=='active')
  //    - drop active_code_uq
  //    - replace Entity.identity (handle -> handle+region)
  //    - add tag_uq
  //    - keep unchanged handle_nn (idempotent skip on SQLite!)
  //    - on PG: add plan_nn NonNullConstraint CHECK via ALTER TABLE ADD CONSTRAINT
  let ctrl_v2 = @runtime.Controller::new(s_v2, driver, clock~)
  let diff_v2_fresh = engine.generate_migration_diff(ctrl_v2)
  let appr_v2_fresh = approve_migration_diff(
    diff_v2_fresh,
    exec_test_build_decisions(diff_v2_fresh),
  )
  let plan_v2 = engine.migrate(
    ctrl_v2,
    options=MigrationOptions::new(approved_diff=Some(appr_v2_fresh)),
  )
  assert_eq(plan_v2.dropped_empty_tables, ["UnusedLegacy"])

  let cat_v2 = introspect_database_catalog(driver)
  assert_false(cat_v2.tables.contains("UnusedLegacy"))
  assert_eq(
    find_constraint_reconciliation_violations(
      ctrl_v2.storage(@kernel.Cap::mint()),
      cat_v2,
    ).length(),
    0,
  )

  // Verify relaxed partial email_uq now allows duplicate email for archived accounts!
  let _ = ctrl_v2
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Account",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(a2_id)),
      Map([("email", @driver.SqlValue::Text("alice@ex.com"))]),
    )
  // Verify active duplicate email is STILL rejected by redefined email_uq!
  let mut active_dup_rejected = false
  try {
    let _ = ctrl_v2
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "Account",
        Map([
          ("handle", @driver.SqlValue::Text("charlie")),
          ("email", @driver.SqlValue::Text("alice@ex.com")),
          ("status", @driver.SqlValue::Text("active")),
          ("region", @driver.SqlValue::Text("us")),
          ("tag", @driver.SqlValue::Text("t_charlie")),
        ]),
      )
  } catch {
    @runtime.RuntimeError::Storage(
      @storage.StorageError::UniqueConstraintViolation(
        constraint="email_uq",
        ..
      ),
    ) => active_dup_rejected = true
    other =>
      fail(
        "expected email_uq UniqueConstraintViolation, got " +
        @debug.to_string(other),
      )
  }
  assert_true(active_dup_rejected)

  // Verify removed active_code_uq no longer blocks duplicate active code!
  let _ = ctrl_v2
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Account",
      Map([
        ("handle", @driver.SqlValue::Text("dave")),
        ("email", @driver.SqlValue::Text("dave@ex.com")),
        ("status", @driver.SqlValue::Text("active")),
        ("code", @driver.SqlValue::Text("C1")),
        ("region", @driver.SqlValue::Text("us")),
        ("tag", @driver.SqlValue::Text("t_dave")),
      ]),
    )

  // Verify new tag_uq enforces uniqueness!
  let mut tag_dup_rejected = false
  try {
    let _ = ctrl_v2
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "Account",
        Map([
          ("handle", @driver.SqlValue::Text("eve")),
          ("email", @driver.SqlValue::Text("eve@ex.com")),
          ("status", @driver.SqlValue::Text("archived")),
          ("region", @driver.SqlValue::Text("us")),
          ("tag", @driver.SqlValue::Text("t_dave")),
        ]),
      )
  } catch {
    @runtime.RuntimeError::Storage(
      @storage.StorageError::UniqueConstraintViolation(constraint="tag_uq", ..),
    ) => tag_dup_rejected = true
    other =>
      fail(
        "expected tag_uq UniqueConstraintViolation, got " +
        @debug.to_string(other),
      )
  }
  assert_true(tag_dup_rejected)

  // Verify new composite Entity.identity (handle, region) converges duplicates cleanly
  let a1_same_ident = ctrl_v2
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Account",
      Map([
        ("handle", @driver.SqlValue::Text("alice")),
        ("email", @driver.SqlValue::Text("ignored@ex.com")),
        ("status", @driver.SqlValue::Text("archived")),
        ("region", @driver.SqlValue::Text("us")),
      ]),
    )
  assert_eq(a1_same_ident.id(), Some(a1_id))

  // On PG, also test removing plan_nn NonNullConstraint in v2 -> v3
  if is_pg {
    let mut pg_nn_rejected = false
    try {
      let _ = ctrl_v2
        .test_writer(@test_support.TestCap::mint())
        .create_fact(
          "Account",
          Map([
            ("handle", @driver.SqlValue::Text("null_plan_blocked")),
            ("email", @driver.SqlValue::Text("npb@ex.com")),
            ("status", @driver.SqlValue::Text("archived")),
            ("region", @driver.SqlValue::Text("ap")),
            ("plan", @driver.SqlValue::Null),
          ]),
        )
    } catch {
      @runtime.RuntimeError::Storage(
        @storage.StorageError::NonNullConstraintViolation(
          constraint="plan_nn",
          ..
        ),
      ) => pg_nn_rejected = true
      other =>
        fail(
          "expected PG plan_nn NonNullConstraintViolation, got " +
          @debug.to_string(other),
        )
    }
    assert_true(pg_nn_rejected)

    let s_v3 = make_e1_v2_reconcile_schema(add_pg_plan_non_null=false)
    let ctrl_v3 = @runtime.Controller::new(s_v3, driver, clock~)
    let diff_v3 = engine.generate_migration_diff(ctrl_v3)
    let appr_v3 = approve_migration_diff(
      diff_v3,
      exec_test_build_decisions(diff_v3),
    )
    let _ = engine.migrate(
      ctrl_v3,
      options=MigrationOptions::new(approved_diff=Some(appr_v3)),
    )
    let cat_v3 = introspect_database_catalog(driver)
    assert_eq(
      find_constraint_reconciliation_violations(
        ctrl_v3.storage(@kernel.Cap::mint()),
        cat_v3,
      ).length(),
      0,
    )
    // Now plan = NULL succeeds!
    let _ = ctrl_v3
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "Account",
        Map([
          ("handle", @driver.SqlValue::Text("null_plan_ok")),
          ("email", @driver.SqlValue::Text("npo@ex.com")),
          ("status", @driver.SqlValue::Text("archived")),
          ("region", @driver.SqlValue::Text("ap")),
          ("plan", @driver.SqlValue::Null),
        ]),
      )
  }

  // 6. Same-migration pre-recompute constraint relaxation + recompute write violating OLD constraint
  //    + post-recompute constraint rebuild + post-recompute constraint violation rollback atomicity!
  let relax_v1_schema = @core.Schema::new(entities=[
    @core.Entity::new(
      "Entry",
      properties=[
        @core.Property::string("status", nullable=false),
        @core.Property::string("dup_key"),
      ],
      constraints=[@core.UniqueConstraint::new("entry_key_uq", ["dup_key"])],
    ),
  ])
  // In v2, relax entry_key_uq to PartialUnique(status == 'active') AND take over dup_key with a
  // Property Transform that writes the SAME value "SHARED" to BOTH archived rows (illegal under v1!)
  // and distinct "ACT" to the active row (legal under v2!).
  let relax_v2_schema = @core.Schema::new(entities=[
    @core.Entity::new(
      "Entry",
      properties=[
        @core.Property::string("status", nullable=false),
        @core.Property::string(
          "dup_key",
          computation=Some(
            @core.ComputationSpec::Transform({
              track: @core.TransformTrack::DataTrack(record_name="Entry", attribute_query=[]),
              callback_name: "compute_entry_key",
              async_config: None,
            }),
          ),
        ),
      ],
      constraints=[
        @core.UniqueConstraint::new(
          "entry_key_uq",
          ["dup_key"],
          where_clause=Some(
            @core.BoolExp::atom(
              "status",
              @core.MatchOp::eq(Json::string("active")),
            ),
          ),
        ),
      ],
    ),
  ])
  let relax_cbs = @computations.ComputationCallbacks::new()
  relax_cbs.register_transform_property("compute_entry_key", fn(
    _ctx,
    host_opt,
  ) {
    match host_opt {
      Some(rec) => {
        let st = rec.get("status").bind(@driver.SqlValue::as_text).unwrap_or("")
        if st == "active" {
          Some(@driver.SqlValue::Text("ACT_KEY"))
        } else {
          // Both archived rows receive the exact same key — only legal because
          // pre-recompute constraint cleanup dropped the strict v1 unique index BEFORE recompute!
          Some(@driver.SqlValue::Text("SHARED_ARCHIVED"))
        }
      }
      None => None
    }
  })

  // Test this in a dedicated fresh driver/schema slice (SQLite in-memory when !is_pg;
  // on PG, create an isolated sub-test DB in the outer test)
  if !is_pg {
    let rdrv = @driver.SqliteDriver::open_memory()
    let rctrl1 = @runtime.Controller::new(relax_v1_schema, rdrv, clock~)
    let _ = engine.setup(rctrl1, options=SetupMigrationOptions::install())
    let _ = rctrl1
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "Entry",
        Map([
          ("status", @driver.SqlValue::Text("active")),
          ("dup_key", @driver.SqlValue::Text("k1")),
        ]),
      )
    let _ = rctrl1
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "Entry",
        Map([
          ("status", @driver.SqlValue::Text("archived")),
          ("dup_key", @driver.SqlValue::Text("k2")),
        ]),
      )
    let _ = rctrl1
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "Entry",
        Map([
          ("status", @driver.SqlValue::Text("archived")),
          ("dup_key", @driver.SqlValue::Text("k3")),
        ]),
      )
    let rctrl2 = @runtime.Controller::new(relax_v2_schema, rdrv, clock~)
    @computations.register_builtin_computations_on_controller(
      rctrl2,
      callbacks=Some(relax_cbs),
    )
    let rdiff = engine.generate_migration_diff(rctrl2)
    let rappr = approve_migration_diff(rdiff, exec_test_build_decisions(rdiff))
    let rplan = engine.migrate(
      rctrl2,
      options=MigrationOptions::new(approved_diff=Some(rappr)),
    )
    let entries = rctrl2.find_records("Entry")
    assert_eq(entries.length(), 3)
    let mut shared_cnt = 0
    for e in entries {
      if e.get("dup_key") == Some(@driver.SqlValue::Text("SHARED_ARCHIVED")) {
        shared_cnt = shared_cnt + 1
      }
    }
    assert_eq(shared_cnt, 2)

    // Now attempt to tighten entry_key_uq back to global Unique while 2 rows share "SHARED_ARCHIVED":
    // post-recompute constraint creation MUST fail and atomically roll back (manifest stays rplan.to_model_hash)!
    let rctrl_tight = @runtime.Controller::new(
      @core.Schema::new(entities=[
        @core.Entity::new(
          "Entry",
          properties=[
            @core.Property::string("status", nullable=false),
            @core.Property::string(
              "dup_key",
              computation=Some(
                @core.ComputationSpec::Transform({
                  track: @core.TransformTrack::DataTrack(record_name="Entry", attribute_query=[]),
                  callback_name: "compute_entry_key",
                  async_config: None,
                }),
              ),
            ),
          ],
          constraints=[@core.UniqueConstraint::new("entry_key_uq", ["dup_key"])],
        ),
      ]),
      rdrv,
      clock~,
    )
    @computations.register_builtin_computations_on_controller(
      rctrl_tight,
      callbacks=Some(relax_cbs),
    )
    let mut tighten_failed = false
    try {
      let tight_diff = engine.generate_migration_diff(rctrl_tight)
      let tight_appr = approve_migration_diff(
        tight_diff,
        exec_test_build_decisions(tight_diff),
      )
      let _ = engine.migrate(
        rctrl_tight,
        options=MigrationOptions::new(approved_diff=Some(tight_appr)),
      )
    } catch {
      MigrationError::RowsAgainstSchema(..) => tighten_failed = true
      other =>
        fail(
          "expected UniqueViolation rollback on tightening constraint, got " +
          @debug.to_string(other),
        )
    }
    assert_true(tighten_failed)
    // Verify atomic rollback: manifest stays at v2 and v2 partial index is still intact!
    assert_eq(
      load_migration_manifest(rdrv).unwrap().model_hash,
      rplan.to_model_hash,
    )
    let cat_after_rb = introspect_database_catalog(rdrv)
    assert_eq(
      find_constraint_reconciliation_violations(
        rctrl2.storage(@kernel.Cap::mint()),
        cat_after_rb,
      ).length(),
      0,
    )
    @driver.DatabaseDriver::close(rdrv)
  }

  // 7. Fresh-install twin equivalence check for v2
  let twin_driver = @driver.SqliteDriver::open_memory()
  let twin_ctrl = @runtime.Controller::new(
    make_e1_v2_reconcile_schema(add_pg_plan_non_null=false),
    twin_driver,
    clock~,
  )
  let _ = engine.setup(twin_ctrl, options=SetupMigrationOptions::install())
  let twin_cat = introspect_database_catalog(twin_driver)
  if !is_pg {
    for ename in ["Account", "Project", "Task", join_table_name] {
      assert_true(cat_v2.tables.contains(ename))
      assert_true(twin_cat.tables.contains(ename))
    }
    assert_eq(
      load_migration_manifest(driver).unwrap().model_hash,
      load_migration_manifest(twin_driver).unwrap().model_hash,
    )
  }
  @driver.DatabaseDriver::close(twin_driver)
}

///|
/// Regression for empty fact table drop: dropping an approved empty fact table that declared a
/// NonNullConstraint (and a UniqueConstraint) MUST succeed on both SQLite and PostgreSQL
/// without raising DialectCapability, while retained-table NonNullConstraint changes on
/// SQLite still raise DialectCapability.
async fn run_e1_drop_empty_table_with_non_null_on_driver(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let clock = @runtime.ManualClock::new(initial_ms=1700000060000L)
  let engine = MigrationEngine::new()
  let v1 = @core.Schema::new(entities=[
    @core.Entity::new(
      "ActiveItem",
      properties=[@core.Property::string("code", nullable=false)],
      non_null_constraints=[
        @core.NonNullConstraint::new("active_code_nn", "code"),
      ],
    ),
    @core.Entity::new(
      "LegacyCode",
      properties=[@core.Property::string("code", nullable=false)],
      constraints=[@core.UniqueConstraint::new("legacy_code_uq", ["code"])],
      non_null_constraints=[
        @core.NonNullConstraint::new("legacy_code_nn", "code"),
      ],
    ),
  ])
  let ctrl1 = @runtime.Controller::new(v1, driver, clock~)
  let _ = engine.setup(ctrl1, options=SetupMigrationOptions::install())
  let _ = ctrl1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("ActiveItem", Map([("code", @driver.SqlValue::Text("A1"))]))

  // v2 removes empty LegacyCode (which has NonNullConstraint + UniqueConstraint) and retains ActiveItem
  let v2 = @core.Schema::new(entities=[
    @core.Entity::new(
      "ActiveItem",
      properties=[@core.Property::string("code", nullable=false)],
      non_null_constraints=[
        @core.NonNullConstraint::new("active_code_nn", "code"),
      ],
    ),
  ])
  let ctrl2 = @runtime.Controller::new(v2, driver, clock~)
  let diff = engine.generate_migration_diff(ctrl2)
  let appr = approve_migration_diff(diff, exec_test_build_decisions(diff))
  let plan = engine.migrate(
    ctrl2,
    options=MigrationOptions::new(approved_diff=Some(appr)),
  )
  assert_eq(plan.dropped_empty_tables, ["LegacyCode"])
  let cat = introspect_database_catalog(driver)
  assert_false(cat.tables.contains("LegacyCode"))
  assert_true(cat.tables.contains("ActiveItem"))
  assert_eq(
    find_constraint_reconciliation_violations(
      ctrl2.storage(@kernel.Cap::mint()),
      cat,
    ).length(),
    0,
  )
}

///|
/// Regression for Entity.identity update: adding/changing Entity.identity on an existing entity while
/// a same-migration Transform or Entity takeover writes rows into it via ON CONFLICT MUST
/// succeed on both SQLite and real PostgreSQL and match fresh-install twin catalog.
async fn run_e1_entity_identity_on_conflict_recompute_on_driver(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let clock = @runtime.ManualClock::new(initial_ms=1700000070000L)
  let engine_v1 = MigrationEngine::new(
    function_versions=Map([("entity:DerivedTag", "v1")]),
  )
  let v1 = @core.Schema::new(entities=[
    @core.Entity::new("Source", properties=[
      @core.Property::string("tag_code", nullable=false),
    ]),
    @core.Entity::new(
      "DerivedTag",
      properties=[
        @core.Property::string("code", nullable=false),
        @core.Property::string("scope", nullable=false),
      ],
      computation=Some(
        @core.ComputationSpec::Transform({
          track: @core.TransformTrack::DataTrack(record_name="Source", attribute_query=[
            "tag_code",
          ]),
          callback_name: "emit_tags",
          async_config: None,
        }),
      ),
    ),
    // Plain fact entity with duplicate codes in v1 that will undergo Entity takeover + new Entity.identity in v2
    @core.Entity::new("TakeoverTag", properties=[
      @core.Property::string("code", nullable=false),
    ]),
  ])
  let cbs_v1 = @computations.ComputationCallbacks::new()
  cbs_v1.register_transform_data("emit_tags", fn(_ctx, rec) {
    let code = rec.get("tag_code").bind(@driver.SqlValue::as_text).unwrap_or("")
    [
      @computations.TransformRowOutput::entity(
        Map([
          ("code", @driver.SqlValue::Text(code)),
          ("scope", @driver.SqlValue::Text("v1")),
        ]),
      ),
    ]
  })
  let ctrl1 = @runtime.Controller::new(v1, driver, clock~)
  @computations.register_builtin_computations_on_controller(
    ctrl1,
    callbacks=Some(cbs_v1),
  )
  let _ = engine_v1.setup(ctrl1, options=SetupMigrationOptions::install())
  let _ = ctrl1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Source", Map([("tag_code", @driver.SqlValue::Text("alpha"))]))
  let _ = ctrl1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Source", Map([("tag_code", @driver.SqlValue::Text("beta"))]))
  // Seed duplicate manual rows into TakeoverTag (Entity takeover must discard them BEFORE creating new identity index!)
  let _ = ctrl1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "TakeoverTag",
      Map([("code", @driver.SqlValue::Text("dup_legacy"))]),
    )
  let _ = ctrl1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "TakeoverTag",
      Map([("code", @driver.SqlValue::Text("dup_legacy"))]),
    )

  // v2: add Entity.identity on DerivedTag (["code", "scope"]) AND emit new rows via Transform,
  // PLUS Entity takeover + new Entity.identity(["code"]) on TakeoverTag!
  let v2 = @core.Schema::new(entities=[
    @core.Entity::new("Source", properties=[
      @core.Property::string("tag_code", nullable=false),
    ]),
    @core.Entity::new(
      "DerivedTag",
      properties=[
        @core.Property::string("code", nullable=false),
        @core.Property::string("scope", nullable=false),
      ],
      identity=Some(
        @core.EntityIdentity::new("derived_tag_id", ["code", "scope"]),
      ),
      computation=Some(
        @core.ComputationSpec::Transform({
          track: @core.TransformTrack::DataTrack(record_name="Source", attribute_query=[
            "tag_code",
          ]),
          callback_name: "emit_tags",
          async_config: None,
        }),
      ),
    ),
    @core.Entity::new(
      "TakeoverTag",
      properties=[@core.Property::string("code", nullable=false)],
      identity=Some(@core.EntityIdentity::new("takeover_tag_id", ["code"])),
      computation=Some(
        @core.ComputationSpec::Transform({
          track: @core.TransformTrack::DataTrack(record_name="Source", attribute_query=[
            "tag_code",
          ]),
          callback_name: "emit_takeover_tags",
          async_config: None,
        }),
      ),
    ),
  ])
  let cbs_v2 = @computations.ComputationCallbacks::new()
  cbs_v2.register_transform_data("emit_tags", fn(_ctx, rec) {
    let code = rec.get("tag_code").bind(@driver.SqlValue::as_text).unwrap_or("")
    [
      @computations.TransformRowOutput::entity(
        Map([
          ("code", @driver.SqlValue::Text(code)),
          ("scope", @driver.SqlValue::Text("v2_a")),
        ]),
      ),
      @computations.TransformRowOutput::entity(
        Map([
          ("code", @driver.SqlValue::Text(code)),
          ("scope", @driver.SqlValue::Text("v2_b")),
        ]),
      ),
    ]
  })
  cbs_v2.register_transform_data("emit_takeover_tags", fn(_ctx, rec) {
    let code = rec.get("tag_code").bind(@driver.SqlValue::as_text).unwrap_or("")
    [
      @computations.TransformRowOutput::entity(
        Map([("code", @driver.SqlValue::Text("tk_" + code))]),
      ),
    ]
  })
  let engine_v2 = MigrationEngine::new(
    function_versions=Map([
      ("entity:DerivedTag", "v2"),
      ("entity:TakeoverTag", "v2"),
    ]),
  )
  let ctrl2 = @runtime.Controller::new(v2, driver, clock~)
  @computations.register_builtin_computations_on_controller(
    ctrl2,
    callbacks=Some(cbs_v2),
  )
  let diff2 = engine_v2.generate_migration_diff(ctrl2)
  let appr2 = approve_migration_diff(diff2, exec_test_build_decisions(diff2))
  let _ = engine_v2.migrate(
    ctrl2,
    options=MigrationOptions::new(approved_diff=Some(appr2)),
  )
  assert_eq(ctrl2.find_records("DerivedTag").length(), 4)
  assert_eq(ctrl2.find_records("TakeoverTag").length(), 2)

  // Also test CHANGING (narrowing) Entity.identity column set on DerivedTag
  // (["code", "scope"] -> ["code"]) in v2 -> v3 while v2 had 2 rows per code and
  // v3 Transform emits duplicate-code outputs that ON CONFLICT (code) DO NOTHING converges!
  let v3 = @core.Schema::new(entities=[
    @core.Entity::new("Source", properties=[
      @core.Property::string("tag_code", nullable=false),
    ]),
    @core.Entity::new(
      "DerivedTag",
      properties=[
        @core.Property::string("code", nullable=false),
        @core.Property::string("scope", nullable=false),
      ],
      identity=Some(@core.EntityIdentity::new("derived_tag_code_id", ["code"])),
      computation=Some(
        @core.ComputationSpec::Transform({
          track: @core.TransformTrack::DataTrack(record_name="Source", attribute_query=[
            "tag_code",
          ]),
          callback_name: "emit_tags",
          async_config: None,
        }),
      ),
    ),
    @core.Entity::new(
      "TakeoverTag",
      properties=[@core.Property::string("code", nullable=false)],
      identity=Some(@core.EntityIdentity::new("takeover_tag_id", ["code"])),
      computation=Some(
        @core.ComputationSpec::Transform({
          track: @core.TransformTrack::DataTrack(record_name="Source", attribute_query=[
            "tag_code",
          ]),
          callback_name: "emit_takeover_tags",
          async_config: None,
        }),
      ),
    ),
  ])
  let cbs_v3 = @computations.ComputationCallbacks::new()
  cbs_v3.register_transform_data("emit_tags", fn(_ctx, rec) {
    let code = rec.get("tag_code").bind(@driver.SqlValue::as_text).unwrap_or("")
    // Emit two rows with the SAME natural key `code`: ON CONFLICT (code) DO NOTHING
    // must converge both to a single row per Source!
    [
      @computations.TransformRowOutput::entity(
        Map([
          ("code", @driver.SqlValue::Text(code)),
          ("scope", @driver.SqlValue::Text("v3_primary")),
        ]),
      ),
      @computations.TransformRowOutput::entity(
        Map([
          ("code", @driver.SqlValue::Text(code)),
          ("scope", @driver.SqlValue::Text("v3_dup")),
        ]),
      ),
    ]
  })
  cbs_v3.register_transform_data("emit_takeover_tags", fn(_ctx, rec) {
    let code = rec.get("tag_code").bind(@driver.SqlValue::as_text).unwrap_or("")
    [
      @computations.TransformRowOutput::entity(
        Map([("code", @driver.SqlValue::Text("tk_" + code))]),
      ),
    ]
  })
  let engine_v3 = MigrationEngine::new(
    function_versions=Map([
      ("entity:DerivedTag", "v3"),
      ("entity:TakeoverTag", "v2"),
    ]),
  )
  let ctrl3 = @runtime.Controller::new(v3, driver, clock~)
  @computations.register_builtin_computations_on_controller(
    ctrl3,
    callbacks=Some(cbs_v3),
  )
  let diff3 = engine_v3.generate_migration_diff(ctrl3)
  let appr3 = approve_migration_diff(diff3, exec_test_build_decisions(diff3))
  let _ = engine_v3.migrate(
    ctrl3,
    options=MigrationOptions::new(approved_diff=Some(appr3)),
  )
  assert_eq(ctrl3.find_records("DerivedTag").length(), 2)
  assert_eq(ctrl3.find_records("TakeoverTag").length(), 2)
  let cat3 = introspect_database_catalog(driver)
  assert_eq(
    find_constraint_reconciliation_violations(
      ctrl3.storage(@kernel.Cap::mint()),
      cat3,
    ).length(),
    0,
  )
}

///|
async test "dual-dialect structural DDL, managed constraint reconciliation, SQLite NonNull DialectCapability & twin equivalence on SQLite and real PostgreSQL" {
  let sqlite_drv = @driver.SqliteDriver::open_memory()
  run_e1_suite_on_driver(sqlite_drv, false)
  @driver.DatabaseDriver::close(sqlite_drv)

  let sqlite_drop_nn = @driver.SqliteDriver::open_memory()
  run_e1_drop_empty_table_with_non_null_on_driver(sqlite_drop_nn)
  @driver.DatabaseDriver::close(sqlite_drop_nn)

  let sqlite_ident = @driver.SqliteDriver::open_memory()
  run_e1_entity_identity_on_conflict_recompute_on_driver(sqlite_ident)
  @driver.DatabaseDriver::close(sqlite_ident)

  @driver.with_isolated_pg_db("mig_c2_e1", async fn(pg_drv) {
    run_e1_suite_on_driver(pg_drv, true)
  })
  @driver.with_isolated_pg_db("mig_c2_e1_dropnn", async fn(pg_drv) {
    run_e1_drop_empty_table_with_non_null_on_driver(pg_drv)
  })
  @driver.with_isolated_pg_db("mig_c2_e1_ident", async fn(pg_drv) {
    run_e1_entity_identity_on_conflict_recompute_on_driver(pg_drv)
  })

  // Also verify same-migration relax + recompute + post-recompute rebuild & rollback atomicity on real PostgreSQL!
  @driver.with_isolated_pg_db("mig_c2_e1_relax", async fn(pg_drv) {
    let clock = @runtime.ManualClock::new(initial_ms=1700000050000L)
    let engine = MigrationEngine::new()
    let relax_v1 = @core.Schema::new(entities=[
      @core.Entity::new(
        "Entry",
        properties=[
          @core.Property::string("status", nullable=false),
          @core.Property::string("dup_key"),
        ],
        constraints=[@core.UniqueConstraint::new("entry_key_uq", ["dup_key"])],
      ),
    ])
    let relax_v2 = @core.Schema::new(entities=[
      @core.Entity::new(
        "Entry",
        properties=[
          @core.Property::string("status", nullable=false),
          @core.Property::string(
            "dup_key",
            computation=Some(
              @core.ComputationSpec::Transform({
                track: @core.TransformTrack::DataTrack(record_name="Entry", attribute_query=[]),
                callback_name: "compute_entry_key",
                async_config: None,
              }),
            ),
          ),
        ],
        constraints=[
          @core.UniqueConstraint::new(
            "entry_key_uq",
            ["dup_key"],
            where_clause=Some(
              @core.BoolExp::atom(
                "status",
                @core.MatchOp::eq(Json::string("active")),
              ),
            ),
          ),
        ],
      ),
    ])
    let relax_cbs = @computations.ComputationCallbacks::new()
    relax_cbs.register_transform_property("compute_entry_key", fn(
      _ctx,
      host_opt,
    ) {
      match host_opt {
        Some(rec) => {
          let st = rec
            .get("status")
            .bind(@driver.SqlValue::as_text)
            .unwrap_or("")
          if st == "active" {
            Some(@driver.SqlValue::Text("ACT_KEY"))
          } else {
            Some(@driver.SqlValue::Text("SHARED_ARCHIVED"))
          }
        }
        None => None
      }
    })
    let c1 = @runtime.Controller::new(relax_v1, pg_drv, clock~)
    let _ = engine.setup(c1, options=SetupMigrationOptions::install())
    let _ = c1
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "Entry",
        Map([
          ("status", @driver.SqlValue::Text("active")),
          ("dup_key", @driver.SqlValue::Text("k1")),
        ]),
      )
    let _ = c1
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "Entry",
        Map([
          ("status", @driver.SqlValue::Text("archived")),
          ("dup_key", @driver.SqlValue::Text("k2")),
        ]),
      )
    let _ = c1
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "Entry",
        Map([
          ("status", @driver.SqlValue::Text("archived")),
          ("dup_key", @driver.SqlValue::Text("k3")),
        ]),
      )
    let c2 = @runtime.Controller::new(relax_v2, pg_drv, clock~)
    @computations.register_builtin_computations_on_controller(
      c2,
      callbacks=Some(relax_cbs),
    )
    let diff = engine.generate_migration_diff(c2)
    let appr = approve_migration_diff(diff, exec_test_build_decisions(diff))
    let plan = engine.migrate(
      c2,
      options=MigrationOptions::new(approved_diff=Some(appr)),
    )
    let entries = c2.find_records("Entry")
    let mut shared_cnt = 0
    for e in entries {
      if e.get("dup_key") == Some(@driver.SqlValue::Text("SHARED_ARCHIVED")) {
        shared_cnt = shared_cnt + 1
      }
    }
    assert_eq(shared_cnt, 2)

    // Now verify tightening rollback on real PG!
    let c_tight = @runtime.Controller::new(
      @core.Schema::new(entities=[
        @core.Entity::new(
          "Entry",
          properties=[
            @core.Property::string("status", nullable=false),
            @core.Property::string(
              "dup_key",
              computation=Some(
                @core.ComputationSpec::Transform({
                  track: @core.TransformTrack::DataTrack(record_name="Entry", attribute_query=[]),
                  callback_name: "compute_entry_key",
                  async_config: None,
                }),
              ),
            ),
          ],
          constraints=[@core.UniqueConstraint::new("entry_key_uq", ["dup_key"])],
        ),
      ]),
      pg_drv,
      clock~,
    )
    @computations.register_builtin_computations_on_controller(
      c_tight,
      callbacks=Some(relax_cbs),
    )
    let mut pg_tighten_failed = false
    try {
      let tdiff = engine.generate_migration_diff(c_tight)
      let tappr = approve_migration_diff(
        tdiff,
        exec_test_build_decisions(tdiff),
      )
      let _ = engine.migrate(
        c_tight,
        options=MigrationOptions::new(approved_diff=Some(tappr)),
      )
    } catch {
      MigrationError::RowsAgainstSchema(..) => pg_tighten_failed = true
      other =>
        fail(
          "expected PG UniqueViolation rollback on tightening constraint, got " +
          @debug.to_string(other),
        )
    }
    assert_true(pg_tighten_failed)
    assert_eq(
      load_migration_manifest(pg_drv).unwrap().model_hash,
      plan.to_model_hash,
    )
    let cat_rb = introspect_database_catalog(pg_drv)
    assert_eq(
      find_constraint_reconciliation_violations(
        c2.storage(@kernel.Cap::mint()),
        cat_rb,
      ).length(),
      0,
    )
  })
}

///|
fn make_e2_backfill_filtered_v1_schema() -> @core.Schema raise @core.SchemaError {
  let customer = @core.Entity::new("Customer", properties=[
    @core.Property::string("name", nullable=false),
    @core.Property::int(
      "order_count",
      computation=Some(
        @core.ComputationSpec::Count(
          @core.CountSpec::new(
            record_name="CustomerOrder",
            property_name=Some("orders"),
          ),
        ),
      ),
    ),
    @core.Property::float(
      "order_total",
      computation=Some(
        @core.ComputationSpec::Summation({
          record_name: "CustomerOrder",
          property_name: Some("orders"),
          value_field: "amount",
          match_exp: None,
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
  ])
  let group = @core.Entity::new("Group", properties=[
    @core.Property::string("title", nullable=false),
  ])
  let order = @core.Entity::new("Order", properties=[
    @core.Property::float("amount", nullable=false),
    @core.Property::float("weight", nullable=false),
    @core.Property::boolean("active", nullable=false),
    @core.Property::boolean("passed", nullable=false),
  ])
  let high_order = @core.Entity::filtered(
    "HighOrder",
    base_entity="Order",
    match_exp=@core.BoolExp::atom(
      "amount",
      @core.MatchOp::gte(Json::number(100.0)),
    ),
  )
  let cust_order = @core.Relation::new(
    name=Some("CustomerOrder"),
    source="Customer",
    source_property="orders",
    target="Order",
    target_property="customer",
    cardinality=@core.Cardinality::OneToMany,
  )
  let paid_link = @core.Relation::filtered(
    name="PaidLink",
    base_relation="CustomerOrder",
    source="Customer",
    source_property="paid_orders",
    target="Order",
    target_property="paid_customer",
    cardinality=@core.Cardinality::OneToMany,
    match_exp=@core.BoolExp::atom(
      "target.amount",
      @core.MatchOp::gte(Json::number(50.0)),
    ),
  )
  let membership = @core.Relation::new(
    name=Some("Membership"),
    source="Customer",
    source_property="groups",
    target="Group",
    target_property="members",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[@core.Property::string("tag")],
  )
  let d_high_cnt = @core.RealDictionary::new(
    "high_order_count",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(
        @core.CountSpec::new(record_name="HighOrder"),
      ),
    ),
  )
  let d_paid_cnt = @core.RealDictionary::new(
    "paid_link_count",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(@core.CountSpec::new(record_name="PaidLink")),
    ),
  )
  let d_wsum = @core.RealDictionary::new(
    "high_wsum",
    @core.ScalarType::Float,
    computation=Some(
      @core.ComputationSpec::WeightedSummation({
        record_name: "HighOrder",
        property_name: None,
        weight_field: "weight",
        value_field: "amount",
        match_exp: None,
        attribute_query: [],
        callback_name: None,
      }),
    ),
  )
  let d_avg = @core.RealDictionary::new(
    "high_avg",
    @core.ScalarType::Float,
    computation=Some(
      @core.ComputationSpec::Average({
        record_name: "HighOrder",
        property_name: None,
        value_field: "amount",
        match_exp: None,
        attribute_query: [],
        callback_name: None,
      }),
    ),
  )
  let d_every = @core.RealDictionary::new(
    "high_every_passed",
    @core.ScalarType::Boolean,
    computation=Some(
      @core.ComputationSpec::Every({
        record_name: "HighOrder",
        property_name: None,
        match_exp: Some(
          @core.BoolExp::atom("passed", @core.MatchOp::eq(Json::boolean(true))),
        ),
        attribute_query: [],
        callback_name: None,
        not_empty: true,
      }),
    ),
  )
  let d_any = @core.RealDictionary::new(
    "high_any_active",
    @core.ScalarType::Boolean,
    computation=Some(
      @core.ComputationSpec::Any({
        record_name: "HighOrder",
        property_name: None,
        match_exp: Some(
          @core.BoolExp::atom("active", @core.MatchOp::eq(Json::boolean(true))),
        ),
        attribute_query: [],
        callback_name: None,
      }),
    ),
  )
  // Computation to be type-replaced in v2 (Count -> Summation)
  let d_replaced = @core.RealDictionary::new(
    "metric_replaced",
    @core.ScalarType::Float,
    computation=Some(
      @core.ComputationSpec::Count(@core.CountSpec::new(record_name="Order")),
    ),
  )
  // Computations to test Unchanged and StateOnly decisions
  let d_unchanged = @core.RealDictionary::new(
    "metric_unchanged",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(
        @core.CountSpec::new(
          record_name="Order",
          callback_name=Some("cb_unchanged"),
        ),
      ),
    ),
  )
  let d_state_only = @core.RealDictionary::new(
    "metric_state_only",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(
        @core.CountSpec::new(
          record_name="Order",
          callback_name=Some("cb_state_only"),
        ),
      ),
    ),
  )
  @core.Schema::new(
    entities=[customer, group, order, high_order],
    relations=[cust_order, paid_link, membership],
    dictionaries=[
      d_high_cnt, d_paid_cnt, d_wsum, d_avg, d_every, d_any, d_replaced, d_unchanged,
      d_state_only,
    ],
  )
}

///|
fn make_e2_backfill_filtered_v2_schema() -> @core.Schema raise @core.SchemaError {
  let customer = @core.Entity::new("Customer", properties=[
    @core.Property::string("name", nullable=false),
    @core.Property::string(
      "tier",
      default_value=Some(
        @core.DefaultValueSpec::literal(Json::string("silver")),
      ),
    ),
    @core.Property::timestamp(
      "migrated_at",
      default_value=Some(@core.DefaultValueSpec::NowMs),
    ),
    @core.Property::string(
      "code",
      default_value=Some(@core.DefaultValueSpec::NamedGenerator("cust_code")),
    ),
    @core.Property::int(
      "order_count",
      computation=Some(
        @core.ComputationSpec::Count(
          @core.CountSpec::new(
            record_name="CustomerOrder",
            property_name=Some("orders"),
          ),
        ),
      ),
    ),
    @core.Property::float(
      "order_total",
      computation=Some(
        @core.ComputationSpec::Summation({
          record_name: "CustomerOrder",
          property_name: Some("orders"),
          value_field: "amount",
          match_exp: None,
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
  ])
  let group = @core.Entity::new("Group", properties=[
    @core.Property::string("title", nullable=false),
  ])
  let order = @core.Entity::new("Order", properties=[
    @core.Property::float("amount", nullable=false),
    @core.Property::float("weight", nullable=false),
    @core.Property::boolean("active", nullable=false),
    @core.Property::boolean("passed", nullable=false),
  ])
  // Predicate narrowed: amount >= 200 (order with 150 leaves HighOrder!)
  let high_order = @core.Entity::filtered(
    "HighOrder",
    base_entity="Order",
    match_exp=@core.BoolExp::atom(
      "amount",
      @core.MatchOp::gte(Json::number(200.0)),
    ),
  )
  // Brand new FilteredEntity
  let vip_order = @core.Entity::filtered(
    "VipOrder",
    base_entity="Order",
    match_exp=@core.BoolExp::atom(
      "amount",
      @core.MatchOp::gte(Json::number(250.0)),
    ),
  )
  let cust_order = @core.Relation::new(
    name=Some("CustomerOrder"),
    source="Customer",
    source_property="orders",
    target="Order",
    target_property="customer",
    cardinality=@core.Cardinality::OneToMany,
  )
  // Predicate narrowed: target.amount >= 150
  let paid_link = @core.Relation::filtered(
    name="PaidLink",
    base_relation="CustomerOrder",
    source="Customer",
    source_property="paid_orders",
    target="Order",
    target_property="paid_customer",
    cardinality=@core.Cardinality::OneToMany,
    match_exp=@core.BoolExp::atom(
      "target.amount",
      @core.MatchOp::gte(Json::number(150.0)),
    ),
  )
  let membership = @core.Relation::new(
    name=Some("Membership"),
    source="Customer",
    source_property="groups",
    target="Group",
    target_property="members",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::string("tag"),
      @core.Property::int(
        "level",
        default_value=Some(@core.DefaultValueSpec::literal(Json::number(2.0))),
      ),
    ],
  )
  let d_high_cnt = @core.RealDictionary::new(
    "high_order_count",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(
        @core.CountSpec::new(record_name="HighOrder"),
      ),
    ),
  )
  let d_vip_cnt = @core.RealDictionary::new(
    "vip_order_count",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(@core.CountSpec::new(record_name="VipOrder")),
    ),
  )
  let d_paid_cnt = @core.RealDictionary::new(
    "paid_link_count",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(@core.CountSpec::new(record_name="PaidLink")),
    ),
  )
  let d_wsum = @core.RealDictionary::new(
    "high_wsum",
    @core.ScalarType::Float,
    computation=Some(
      @core.ComputationSpec::WeightedSummation({
        record_name: "HighOrder",
        property_name: None,
        weight_field: "weight",
        value_field: "amount",
        match_exp: None,
        attribute_query: [],
        callback_name: None,
      }),
    ),
  )
  let d_avg = @core.RealDictionary::new(
    "high_avg",
    @core.ScalarType::Float,
    computation=Some(
      @core.ComputationSpec::Average({
        record_name: "HighOrder",
        property_name: None,
        value_field: "amount",
        match_exp: None,
        attribute_query: [],
        callback_name: None,
      }),
    ),
  )
  let d_every = @core.RealDictionary::new(
    "high_every_passed",
    @core.ScalarType::Boolean,
    computation=Some(
      @core.ComputationSpec::Every({
        record_name: "HighOrder",
        property_name: None,
        match_exp: Some(
          @core.BoolExp::atom("passed", @core.MatchOp::eq(Json::boolean(true))),
        ),
        attribute_query: [],
        callback_name: None,
        not_empty: true,
      }),
    ),
  )
  let d_any = @core.RealDictionary::new(
    "high_any_active",
    @core.ScalarType::Boolean,
    computation=Some(
      @core.ComputationSpec::Any({
        record_name: "HighOrder",
        property_name: None,
        match_exp: Some(
          @core.BoolExp::atom("active", @core.MatchOp::eq(Json::boolean(true))),
        ),
        attribute_query: [],
        callback_name: None,
      }),
    ),
  )
  // Computation type replacement: Count -> Summation
  let d_replaced = @core.RealDictionary::new(
    "metric_replaced",
    @core.ScalarType::Float,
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
  )
  let d_unchanged = @core.RealDictionary::new(
    "metric_unchanged",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(
        @core.CountSpec::new(
          record_name="Order",
          callback_name=Some("cb_unchanged"),
        ),
      ),
    ),
  )
  let d_state_only = @core.RealDictionary::new(
    "metric_state_only",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(
        @core.CountSpec::new(
          record_name="Order",
          callback_name=Some("cb_state_only"),
        ),
      ),
    ),
  )
  @core.Schema::new(
    entities=[customer, group, order, high_order, vip_order],
    relations=[cust_order, paid_link, membership],
    dictionaries=[
      d_high_cnt, d_vip_cnt, d_paid_cnt, d_wsum, d_avg, d_every, d_any, d_replaced,
      d_unchanged, d_state_only,
    ],
  )
}

///|
fn make_e2_transform_takeover_v1_schema() -> @core.Schema raise @core.SchemaError {
  let source_order = @core.Entity::new("SourceOrder", properties=[
    @core.Property::string("label", nullable=false),
    @core.Property::int("score", nullable=false),
    // Plain fact property to be taken over by a Property Transform in v2
    @core.Property::string("badge"),
  ])
  let derived_card = @core.Entity::new(
    "DerivedCard",
    properties=[
      @core.Property::string("code", nullable=false),
      @core.Property::int("score", nullable=false),
    ],
    computation=Some(
      @core.ComputationSpec::Transform({
        track: @core.TransformTrack::DataTrack(record_name="SourceOrder", attribute_query=[]),
        callback_name: "emit_cards",
        async_config: None,
      }),
    ),
  )
  let hot_card = @core.Entity::filtered(
    "HotCard",
    base_entity="DerivedCard",
    match_exp=@core.BoolExp::atom(
      "score",
      @core.MatchOp::gte(Json::number(100.0)),
    ),
  )
  let d_hot_cnt = @core.RealDictionary::new(
    "hot_card_count",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(@core.CountSpec::new(record_name="HotCard")),
    ),
  )
  let d_hot_sum = @core.RealDictionary::new(
    "hot_card_sum",
    @core.ScalarType::Float,
    computation=Some(
      @core.ComputationSpec::Summation({
        record_name: "HotCard",
        property_name: None,
        value_field: "score",
        match_exp: None,
        attribute_query: [],
        callback_name: None,
      }),
    ),
  )
  // Fact entity to be taken over by Entity Transform in v2
  let fact_badge = @core.Entity::new("FactBadge", properties=[
    @core.Property::string("title", nullable=false),
  ])
  // Tag entity + Fact relation to be taken over by Relation Transform in v2
  let tag = @core.Entity::new("Tag", properties=[
    @core.Property::string("name", nullable=false),
  ])
  let fact_tag_link = @core.Relation::new(
    name=Some("FactTagLink"),
    source="SourceOrder",
    source_property="tags",
    target="Tag",
    target_property="orders",
    cardinality=@core.Cardinality::ManyToMany,
  )
  @core.Schema::new(
    entities=[source_order, derived_card, hot_card, fact_badge, tag],
    relations=[fact_tag_link],
    dictionaries=[d_hot_cnt, d_hot_sum],
  )
}

///|
fn make_e2_transform_takeover_v2_schema() -> @core.Schema raise @core.SchemaError {
  let source_order = @core.Entity::new("SourceOrder", properties=[
    @core.Property::string("label", nullable=false),
    @core.Property::int("score", nullable=false),
    // Property takeover!
    @core.Property::string(
      "badge",
      computation=Some(
        @core.ComputationSpec::Transform({
          track: @core.TransformTrack::DataTrack(record_name="SourceOrder", attribute_query=[]),
          callback_name: "compute_badge",
          async_config: None,
        }),
      ),
    ),
  ])
  let derived_card = @core.Entity::new(
    "DerivedCard",
    properties=[
      @core.Property::string("code", nullable=false),
      @core.Property::int("score", nullable=false),
    ],
    computation=Some(
      @core.ComputationSpec::Transform({
        track: @core.TransformTrack::DataTrack(record_name="SourceOrder", attribute_query=[]),
        callback_name: "emit_cards",
        async_config: None,
      }),
    ),
  )
  let hot_card = @core.Entity::filtered(
    "HotCard",
    base_entity="DerivedCard",
    match_exp=@core.BoolExp::atom(
      "score",
      @core.MatchOp::gte(Json::number(100.0)),
    ),
  )
  let d_hot_cnt = @core.RealDictionary::new(
    "hot_card_count",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(@core.CountSpec::new(record_name="HotCard")),
    ),
  )
  let d_hot_sum = @core.RealDictionary::new(
    "hot_card_sum",
    @core.ScalarType::Float,
    computation=Some(
      @core.ComputationSpec::Summation({
        record_name: "HotCard",
        property_name: None,
        value_field: "score",
        match_exp: None,
        attribute_query: [],
        callback_name: None,
      }),
    ),
  )
  // Entity takeover!
  let fact_badge = @core.Entity::new(
    "FactBadge",
    properties=[@core.Property::string("title", nullable=false)],
    computation=Some(
      @core.ComputationSpec::Transform({
        track: @core.TransformTrack::DataTrack(record_name="SourceOrder", attribute_query=[]),
        callback_name: "emit_badges",
        async_config: None,
      }),
    ),
  )
  let tag = @core.Entity::new("Tag", properties=[
    @core.Property::string("name", nullable=false),
  ])
  // Relation takeover!
  let fact_tag_link = @core.Relation::new(
    name=Some("FactTagLink"),
    source="SourceOrder",
    source_property="tags",
    target="Tag",
    target_property="orders",
    cardinality=@core.Cardinality::ManyToMany,
    computation=Some(
      @core.ComputationSpec::Transform({
        track: @core.TransformTrack::DataTrack(record_name="SourceOrder", attribute_query=[]),
        callback_name: "emit_tag_links",
        async_config: None,
      }),
    ),
  )
  @core.Schema::new(
    entities=[source_order, derived_card, hot_card, fact_badge, tag],
    relations=[fact_tag_link],
    dictionaries=[d_hot_cnt, d_hot_sum],
  )
}

///|
fn make_e2_seq_v1_schema() -> @core.Schema raise @core.SchemaError {
  let org = @core.Entity::new("Org", properties=[
    @core.Property::string("name", nullable=false),
  ])
  let ticket = @core.Entity::new("Ticket", properties=[
    @core.Property::string("org", nullable=false),
    @core.Property::int("seq_no"),
    @core.Property::int("ref_seq_no"),
  ])
  let ticket_org = @core.Relation::new(
    name=Some("TicketOrg"),
    source="Ticket",
    source_property="org_ref",
    target="Org",
    target_property="tickets",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let invoice = @core.Entity::new("Invoice", properties=[
    @core.Property::string("tenant", nullable=false),
    @core.Property::int("inv_no"),
  ])
  @core.Schema::new(entities=[org, ticket, invoice], relations=[ticket_org])
}

///|
fn make_e2_seq_v2_schema(
  step~ : Int64 = 1L,
  include_invoice_seq~ : Bool = true,
) -> @core.Schema raise @core.SchemaError {
  let org = @core.Entity::new("Org", properties=[
    @core.Property::string("name", nullable=false),
  ])
  let ticket = @core.Entity::new("Ticket", properties=[
    @core.Property::string("org", nullable=false),
    @core.Property::int(
      "seq_no",
      computation=Some(
        @core.ComputationSpec::ScopedSequence(
          @core.ScopedSequenceSpec::new(
            name="ticket_seq",
            scope=[
              @core.ScopedSequenceScopeItem::ScalarScope(
                name="org",
                scalar_type=@core.ScalarType::String,
                path="org",
              ),
            ],
            initial_value=1L,
            step~,
            initialize_from=Some({
              record_name: "Ticket",
              value_path: "seq_no",
              scope_paths: [("org", "org")],
              match_exp: None,
            }),
          ),
        ),
      ),
    ),
    @core.Property::int(
      "ref_seq_no",
      computation=Some(
        @core.ComputationSpec::ScopedSequence(
          @core.ScopedSequenceSpec::new(
            name="ticket_ref_seq",
            scope=[
              @core.ScopedSequenceScopeItem::RefScope(
                name="org_ref",
                base_entity="Org",
                path="org_ref.id",
              ),
            ],
            initial_value=1L,
            step=1L,
            initialize_from=Some({
              record_name: "Ticket",
              value_path: "ref_seq_no",
              scope_paths: [("org_ref", "org_ref.id")],
              match_exp: None,
            }),
          ),
        ),
      ),
    ),
  ])
  let ticket_org = @core.Relation::new(
    name=Some("TicketOrg"),
    source="Ticket",
    source_property="org_ref",
    target="Org",
    target_property="tickets",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let inv_prop = if include_invoice_seq {
    @core.Property::int(
      "inv_no",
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
            initial_value=100L,
            step=1L,
          ),
        ),
      ),
    )
  } else {
    @core.Property::int("inv_no")
  }
  let invoice = @core.Entity::new("Invoice", properties=[
    @core.Property::string("tenant", nullable=false),
    inv_prop,
  ])
  @core.Schema::new(entities=[org, ticket, invoice], relations=[ticket_org])
}

///|
fn make_e2_async_schema(
  version_tag : String,
) -> @core.Schema raise @core.SchemaError {
  let doc = @core.Entity::new("Doc", properties=[
    @core.Property::string("body", nullable=false),
    @core.Property::string(
      "summary",
      computation=Some(
        @core.ComputationSpec::Custom({
          name: "doc_summary",
          data_deps: [
            @core.DataDepSpec::new(
              "docs",
              @core.DataDepKind::RecordDep(
                record_name="Doc",
                attribute_query=["body"],
                match_exp=None,
              ),
            ),
          ],
          event_deps: [],
          attribute_query: ["body"],
          use_last_value: false,
          async_config: Some(
            @core.AsyncConfig::new(task_record_name="_AsyncTask_Doc_summary"),
          ),
          config: Some(@core.JsonLiteral::new(Json::string(version_tag))),
        }),
      ),
    ),
  ])
  @core.Schema::new(entities=[doc])
}

///|
async fn run_e2_backfill_and_filtered_on_driver(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let clock = @runtime.ManualClock::new(initial_ms=1700000123000L)
  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_count_predicate("cb_unchanged", fn(_r) { true })
  cbs.register_count_predicate("cb_state_only", fn(_r) { true })

  let s_v1 = make_e2_backfill_filtered_v1_schema()
  let engine_v1 = MigrationEngine::new(
    function_versions=Map([("cb_unchanged", "v1"), ("cb_state_only", "v1")]),
  )
  let ctrl_v1 = @runtime.Controller::new(s_v1, driver, clock~)
  @computations.register_builtin_computations_on_controller(
    ctrl_v1,
    callbacks=Some(cbs),
  )
  let _ = engine_v1.setup(ctrl_v1, options=SetupMigrationOptions::install())

  let c1 = ctrl_v1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Customer", Map([("name", @driver.SqlValue::Text("Alice"))]))
  let c2 = ctrl_v1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Customer", Map([("name", @driver.SqlValue::Text("Bob"))]))
  let g1 = ctrl_v1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Group", Map([("title", @driver.SqlValue::Text("Founders"))]))
  let c1_id = c1.id().unwrap()
  let c2_id = c2.id().unwrap()
  let g1_id = g1.id().unwrap()
  let _ = ctrl_v1
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "Membership",
      c1_id,
      g1_id,
      properties=Map([("tag", @driver.SqlValue::Text("alpha"))]),
    )
  let _ = ctrl_v1
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "Membership",
      c2_id,
      g1_id,
      properties=Map([("tag", @driver.SqlValue::Text("beta"))]),
    )

  // Orders:
  // o1: amount=80,  weight=1, active=false, passed=true  (in PaidLink v1; NOT in HighOrder)
  // o2: amount=150, weight=2, active=true,  passed=false (in HighOrder v1, LEAVES HighOrder v2; stays in PaidLink v2)
  // o3: amount=300, weight=3, active=true,  passed=true  (stays in HighOrder v2, enters VipOrder v2, stays in PaidLink v2)
  let _ = ctrl_v1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Order",
      Map([
        ("amount", @driver.SqlValue::Float(80.0)),
        ("weight", @driver.SqlValue::Float(1.0)),
        ("active", @driver.SqlValue::Bool(false)),
        ("passed", @driver.SqlValue::Bool(true)),
        ("customer", @driver.SqlValue::Text(c1_id)),
      ]),
    )
  let _ = ctrl_v1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Order",
      Map([
        ("amount", @driver.SqlValue::Float(150.0)),
        ("weight", @driver.SqlValue::Float(2.0)),
        ("active", @driver.SqlValue::Bool(true)),
        ("passed", @driver.SqlValue::Bool(false)),
        ("customer", @driver.SqlValue::Text(c1_id)),
      ]),
    )
  let _ = ctrl_v1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Order",
      Map([
        ("amount", @driver.SqlValue::Float(300.0)),
        ("weight", @driver.SqlValue::Float(3.0)),
        ("active", @driver.SqlValue::Bool(true)),
        ("passed", @driver.SqlValue::Bool(true)),
        ("customer", @driver.SqlValue::Text(c2_id)),
      ]),
    )

  // Verify v1 computed baselines
  assert_eq(
    ctrl_v1.get_global_value("high_order_count"),
    Some(@driver.SqlValue::Int(2L)),
  )
  assert_eq(
    ctrl_v1.get_global_value("paid_link_count"),
    Some(@driver.SqlValue::Int(3L)),
  )
  assert_eq(
    ctrl_v1.get_global_value("high_every_passed"),
    Some(@driver.SqlValue::Bool(false)),
  )
  assert_eq(
    ctrl_v1.get_global_value("metric_replaced"),
    Some(@driver.SqlValue::Int(3L)),
  )

  // Write sentinel values to metric_unchanged & metric_state_only so we can prove
  // neither Unchanged nor StateOnly overwrites persisted outputs during migration!
  ctrl_v1
  .storage(@kernel.Cap::mint())
  .set_global_value(
    @kernel.Cap::mint(),
    driver,
    "metric_unchanged",
    @driver.SqlValue::Int(777L),
  )
  ctrl_v1
  .storage(@kernel.Cap::mint())
  .set_global_value(
    @kernel.Cap::mint(),
    driver,
    "metric_state_only",
    @driver.SqlValue::Int(888L),
  )

  // Migrate v1 -> v2
  let s_v2 = make_e2_backfill_filtered_v2_schema()
  let engine_v2 = MigrationEngine::new(
    function_versions=Map([("cb_unchanged", "v2"), ("cb_state_only", "v2")]),
  )
  let ctrl_v2 = @runtime.Controller::new(s_v2, driver, clock~)
  @computations.register_builtin_computations_on_controller(
    ctrl_v2,
    callbacks=Some(cbs),
  )
  let diff_v2 = engine_v2.generate_migration_diff(ctrl_v2)
  let overrides : Map[String, ComputationDecisionKind] = Map([
    ("global:metric_unchanged", ComputationDecisionKind::Unchanged),
    ("global:metric_state_only", ComputationDecisionKind::StateOnly),
  ])
  let approved_v2 = approve_migration_diff(
    diff_v2,
    exec_test_build_decisions(diff_v2, comp_overrides=overrides),
  )

  let default_gens : Map[
    String,
    (String, String, @storage.Record, Int64) -> @driver.SqlValue raise MigrationError,
  ] = Map([
    (
      "cust_code",
      fn(_rec_name, _prop_name, rec, _now_ms) {
        let name = rec
          .get("name")
          .bind(@driver.SqlValue::as_text)
          .unwrap_or("UNKNOWN")
        @driver.SqlValue::Text("CUST-" + name)
      },
    ),
  ])
  let handlers = MigrationHandlers::new(default_generators=default_gens)
  let _ = engine_v2.migrate(
    ctrl_v2,
    options=MigrationOptions::new(approved_diff=Some(approved_v2), handlers~),
  )

  // 1. Verify default backfills (Literal, NowMs from ManualClock, NamedGenerator, JoinTable Literal)
  let c1_v2 = ctrl_v2
    .find_one(
      "Customer",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(c1_id)),
    )
    .unwrap()
  assert_eq(c1_v2.get("name"), Some(@driver.SqlValue::Text("Alice")))
  assert_eq(c1_v2.get("tier"), Some(@driver.SqlValue::Text("silver")))
  assert_eq(
    c1_v2.get("migrated_at"),
    Some(@driver.SqlValue::Int(1700000123000L)),
  )
  assert_eq(c1_v2.get("code"), Some(@driver.SqlValue::Text("CUST-Alice")))

  let c2_v2 = ctrl_v2
    .find_one(
      "Customer",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(c2_id)),
    )
    .unwrap()
  assert_eq(c2_v2.get("code"), Some(@driver.SqlValue::Text("CUST-Bob")))
  assert_eq(
    c2_v2.get("migrated_at"),
    Some(@driver.SqlValue::Int(1700000123000L)),
  )

  let mem_links = ctrl_v2.find_relations("Membership")
  assert_eq(mem_links.length(), 2)
  for ml in mem_links {
    assert_eq(ml.get("level"), Some(@driver.SqlValue::Int(2L)))
  }

  // 2. Verify FilteredEntity & FilteredRelation membership diff + all 6 aggregations!
  assert_eq(
    ctrl_v2.get_global_value("high_order_count"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    ctrl_v2.get_global_value("vip_order_count"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    ctrl_v2.get_global_value("paid_link_count"),
    Some(@driver.SqlValue::Int(2L)),
  )
  assert_eq(
    ctrl_v2.get_global_value("high_wsum"),
    Some(@driver.SqlValue::Float(900.0)),
  )
  assert_eq(
    ctrl_v2.get_global_value("high_avg"),
    Some(@driver.SqlValue::Float(300.0)),
  )
  assert_eq(
    ctrl_v2.get_global_value("high_every_passed"),
    Some(@driver.SqlValue::Bool(true)),
  )
  assert_eq(
    ctrl_v2.get_global_value("high_any_active"),
    Some(@driver.SqlValue::Bool(true)),
  )

  // 3. Verify Computation Type Replacement (Count -> Summation: 80 + 150 + 300 = 530.0)
  assert_eq(
    ctrl_v2.get_global_value("metric_replaced"),
    Some(@driver.SqlValue::Float(530.0)),
  )

  // 4. Verify Unchanged and StateOnly did NOT overwrite outputs!
  assert_eq(
    ctrl_v2.get_global_value("metric_unchanged"),
    Some(@driver.SqlValue::Int(777L)),
  )
  assert_eq(
    ctrl_v2.get_global_value("metric_state_only"),
    Some(@driver.SqlValue::Int(888L)),
  )

  // 5. Post-migration incremental write smoke
  let o4 = ctrl_v2
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Order",
      Map([
        ("amount", @driver.SqlValue::Float(260.0)),
        ("weight", @driver.SqlValue::Float(2.0)),
        ("active", @driver.SqlValue::Bool(false)),
        ("passed", @driver.SqlValue::Bool(false)),
        ("customer", @driver.SqlValue::Text(c2_id)),
      ]),
    )
  assert_eq(
    ctrl_v2.get_global_value("high_order_count"),
    Some(@driver.SqlValue::Int(2L)),
  )
  assert_eq(
    ctrl_v2.get_global_value("vip_order_count"),
    Some(@driver.SqlValue::Int(2L)),
  )
  assert_eq(
    ctrl_v2.get_global_value("paid_link_count"),
    Some(@driver.SqlValue::Int(3L)),
  )
  assert_eq(
    ctrl_v2.get_global_value("high_wsum"),
    Some(@driver.SqlValue::Float(1420.0)),
  )
  assert_eq(
    ctrl_v2.get_global_value("high_avg"),
    Some(@driver.SqlValue::Float(280.0)),
  )
  assert_eq(
    ctrl_v2.get_global_value("high_every_passed"),
    Some(@driver.SqlValue::Bool(false)),
  )
  assert_eq(
    ctrl_v2.get_global_value("metric_replaced"),
    Some(@driver.SqlValue::Float(790.0)),
  )
  let _ = ctrl_v2
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "Order",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(o4.id().unwrap())),
    )
  assert_eq(
    ctrl_v2.get_global_value("high_order_count"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    ctrl_v2.get_global_value("metric_replaced"),
    Some(@driver.SqlValue::Float(530.0)),
  )
}

///|
async fn run_e2_transform_and_takeover_on_driver(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let clock = @runtime.ManualClock::new(initial_ms=1700000200000L)

  // v1 callbacks: emit 2 cards for s1 (scores 120, 140) and 1 card for s2 (score 150)
  let cbs_v1 = @computations.ComputationCallbacks::new()
  cbs_v1.register_transform_data("emit_cards", fn(_ctx, rec) {
    let label = rec.get("label").bind(@driver.SqlValue::as_text).unwrap_or("")
    let score = rec.get("score").bind(@driver.SqlValue::as_int).unwrap_or(0L)
    if label == "s1" {
      [
        @computations.TransformRowOutput::entity(
          Map([
            ("code", @driver.SqlValue::Text("s1_a")),
            ("score", @driver.SqlValue::Int(score)),
          ]),
        ),
        @computations.TransformRowOutput::entity(
          Map([
            ("code", @driver.SqlValue::Text("s1_b")),
            ("score", @driver.SqlValue::Int(score + 20L)),
          ]),
        ),
      ]
    } else {
      [
        @computations.TransformRowOutput::entity(
          Map([
            ("code", @driver.SqlValue::Text(label + "_a")),
            ("score", @driver.SqlValue::Int(score)),
          ]),
        ),
      ]
    }
  })

  let s_v1 = make_e2_transform_takeover_v1_schema()
  let engine_v1 = MigrationEngine::new(
    function_versions=Map([("emit_cards", "v1")]),
  )
  let ctrl_v1 = @runtime.Controller::new(s_v1, driver, clock~)
  @computations.register_builtin_computations_on_controller(
    ctrl_v1,
    callbacks=Some(cbs_v1),
  )
  let _ = engine_v1.setup(ctrl_v1, options=SetupMigrationOptions::install())

  let tag1 = ctrl_v1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Tag", Map([("name", @driver.SqlValue::Text("vip"))]))
  let tag1_id = tag1.id().unwrap()
  let s1 = ctrl_v1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "SourceOrder",
      Map([
        ("label", @driver.SqlValue::Text("s1")),
        ("score", @driver.SqlValue::Int(120L)),
        ("badge", @driver.SqlValue::Text("old_manual_s1")),
      ]),
    )
  let s2 = ctrl_v1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "SourceOrder",
      Map([
        ("label", @driver.SqlValue::Text("s2")),
        ("score", @driver.SqlValue::Int(150L)),
        ("badge", @driver.SqlValue::Text("old_manual_s2")),
      ]),
    )
  let s1_id = s1.id().unwrap()
  let s2_id = s2.id().unwrap()

  // Seed manual fact entity rows & manual fact relation links to be taken over in v2
  let _ = ctrl_v1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "FactBadge",
      Map([("title", @driver.SqlValue::Text("manual_badge_1"))]),
    )
  let _ = ctrl_v1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "FactBadge",
      Map([("title", @driver.SqlValue::Text("manual_badge_2"))]),
    )
  let _ = ctrl_v1
    .test_writer(@test_support.TestCap::mint())
    .create_relation("FactTagLink", s1_id, tag1_id)
  let _ = ctrl_v1
    .test_writer(@test_support.TestCap::mint())
    .create_relation("FactTagLink", s2_id, tag1_id)

  // Verify v1 DerivedCard / HotCard state: 3 cards (120, 140, 150) all >= 100
  assert_eq(ctrl_v1.find_records("DerivedCard").length(), 3)
  assert_eq(
    ctrl_v1.get_global_value("hot_card_count"),
    Some(@driver.SqlValue::Int(3L)),
  )
  assert_eq(
    ctrl_v1.get_global_value("hot_card_sum"),
    Some(@driver.SqlValue::Float(410.0)),
  )

  // v2 callbacks
  let cbs_v2 = @computations.ComputationCallbacks::new()
  cbs_v2.register_transform_data("emit_cards", fn(_ctx, rec) {
    let label = rec.get("label").bind(@driver.SqlValue::as_text).unwrap_or("")
    let score = rec.get("score").bind(@driver.SqlValue::as_int).unwrap_or(0L)
    if label == "s2" {
      [
        @computations.TransformRowOutput::entity(
          Map([
            ("code", @driver.SqlValue::Text("s2_a")),
            ("score", @driver.SqlValue::Int(40L)),
          ]),
        ),
      ]
    } else {
      [
        @computations.TransformRowOutput::entity(
          Map([
            ("code", @driver.SqlValue::Text(label + "_a")),
            ("score", @driver.SqlValue::Int(score)),
          ]),
        ),
      ]
    }
  })
  cbs_v2.register_transform_property("compute_badge", fn(_ctx, host_opt) {
    match host_opt {
      Some(rec) => {
        let label = rec
          .get("label")
          .bind(@driver.SqlValue::as_text)
          .unwrap_or("")
        if label == "s1" {
          None
        } else {
          Some(@driver.SqlValue::Text("auto_" + label))
        }
      }
      None => None
    }
  })
  cbs_v2.register_transform_data("emit_badges", fn(_ctx, rec) {
    let label = rec.get("label").bind(@driver.SqlValue::as_text).unwrap_or("")
    if label == "s2" {
      [
        @computations.TransformRowOutput::entity(
          Map([("title", @driver.SqlValue::Text("derived_badge_s2"))]),
        ),
      ]
    } else {
      []
    }
  })
  cbs_v2.register_transform_data("emit_tag_links", fn(_ctx, rec) {
    let label = rec.get("label").bind(@driver.SqlValue::as_text).unwrap_or("")
    let sid = rec.id().unwrap_or("")
    if label == "s1" && sid.length() > 0 {
      [
        @computations.TransformRowOutput::relation(
          source_id=sid,
          target_id=tag1_id,
        ),
      ]
    } else {
      []
    }
  })

  let s_v2 = make_e2_transform_takeover_v2_schema()
  let engine_v2 = MigrationEngine::new(
    function_versions=Map([
      ("emit_cards", "v2"),
      ("compute_badge", "v2"),
      ("emit_badges", "v2"),
      ("emit_tag_links", "v2"),
    ]),
  )
  let ctrl_v2 = @runtime.Controller::new(s_v2, driver, clock~)
  @computations.register_builtin_computations_on_controller(
    ctrl_v2,
    callbacks=Some(cbs_v2),
  )
  let diff_v2 = engine_v2.generate_migration_diff(ctrl_v2)
  let approved_v2 = approve_migration_diff(
    diff_v2,
    exec_test_build_decisions(diff_v2),
  )
  let _ = engine_v2.migrate(
    ctrl_v2,
    options=MigrationOptions::new(approved_diff=Some(approved_v2)),
  )

  // Verify Transform shrink (3 -> 2 cards) + value-change filtered-exit propagation (HotCard: 3 -> 1, sum: 410 -> 120)!
  assert_eq(ctrl_v2.find_records("DerivedCard").length(), 2)
  assert_eq(
    ctrl_v2.get_global_value("hot_card_count"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    ctrl_v2.get_global_value("hot_card_sum"),
    Some(@driver.SqlValue::Float(120.0)),
  )

  // Verify Property takeover discarded old manual value on s1 (to NULL) and computed s2 -> "auto_s2"
  let s1_after = ctrl_v2
    .find_one(
      "SourceOrder",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(s1_id)),
    )
    .unwrap()
  match s1_after.get("badge") {
    None | Some(@driver.SqlValue::Null) => ()
    other =>
      fail(
        "expected s1.badge to be discarded to NULL, got " +
        @debug.to_string(other),
      )
  }
  let s2_after = ctrl_v2
    .find_one(
      "SourceOrder",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(s2_id)),
    )
    .unwrap()
  assert_eq(s2_after.get("badge"), Some(@driver.SqlValue::Text("auto_s2")))

  // Verify Entity takeover discarded manual badges and created only derived_badge_s2
  let badges_after = ctrl_v2.find_records("FactBadge")
  assert_eq(badges_after.length(), 1)
  assert_eq(
    badges_after[0].get("title"),
    Some(@driver.SqlValue::Text("derived_badge_s2")),
  )

  // Verify Relation takeover discarded s2->tag1 and kept only s1->tag1
  let links_after = ctrl_v2.find_relations("FactTagLink")
  assert_eq(links_after.length(), 1)
  assert_eq(
    links_after[0].get("source_id"),
    Some(@driver.SqlValue::Text(s1_id)),
  )
  assert_eq(
    links_after[0].get("target_id"),
    Some(@driver.SqlValue::Text(tag1_id)),
  )

  // Post-migration incremental write smoke
  let _ = ctrl_v2
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "SourceOrder",
      Map([
        ("label", @driver.SqlValue::Text("s3")),
        ("score", @driver.SqlValue::Int(200L)),
      ]),
    )
  assert_eq(ctrl_v2.find_records("DerivedCard").length(), 3)
  assert_eq(
    ctrl_v2.get_global_value("hot_card_count"),
    Some(@driver.SqlValue::Int(2L)),
  )
  assert_eq(
    ctrl_v2.get_global_value("hot_card_sum"),
    Some(@driver.SqlValue::Float(320.0)),
  )
}

///|
async fn run_e2_scoped_sequence_on_driver(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let clock = @runtime.ManualClock::new(initial_ms=1700000300000L)
  let engine = MigrationEngine::new()

  // 1. Install v1 plain fact Ticket + empty Invoice
  let s_v1 = make_e2_seq_v1_schema()
  let ctrl_v1 = @runtime.Controller::new(s_v1, driver, clock~)
  let _ = engine.setup(ctrl_v1, options=SetupMigrationOptions::install())
  let org_a = ctrl_v1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Org", Map([("name", @driver.SqlValue::Text("OrgA"))]))
  let org_b = ctrl_v1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Org", Map([("name", @driver.SqlValue::Text("OrgB"))]))
  let org_a_id = org_a.id().unwrap()
  let org_b_id = org_b.id().unwrap()
  let _ = ctrl_v1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Ticket",
      Map([
        ("org", @driver.SqlValue::Text("A")),
        ("seq_no", @driver.SqlValue::Int(10L)),
        ("ref_seq_no", @driver.SqlValue::Int(100L)),
        ("org_ref", @driver.SqlValue::Text(org_a_id)),
      ]),
    )
  let _ = ctrl_v1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Ticket",
      Map([
        ("org", @driver.SqlValue::Text("A")),
        ("seq_no", @driver.SqlValue::Int(25L)),
        ("ref_seq_no", @driver.SqlValue::Int(105L)),
        ("org_ref", @driver.SqlValue::Text(org_a_id)),
      ]),
    )
  let _ = ctrl_v1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Ticket",
      Map([
        ("org", @driver.SqlValue::Text("B")),
        ("seq_no", @driver.SqlValue::Int(5L)),
        ("ref_seq_no", @driver.SqlValue::Int(7L)),
        ("org_ref", @driver.SqlValue::Text(org_b_id)),
      ]),
    )

  // 2. Migrate v1 -> v2 with ScopedSequenceSeed(Max) on Ticket and ScopedSequenceNoSeed on Invoice
  let s_v2 = make_e2_seq_v2_schema(step=1L, include_invoice_seq=true)
  let ctrl_v2 = @runtime.Controller::new(s_v2, driver, clock~)
  @computations.register_builtin_computations_on_controller(ctrl_v2)
  let diff_v2 = engine.generate_migration_diff(ctrl_v2)
  let appr_v2 = approve_migration_diff(
    diff_v2,
    exec_test_build_decisions(
      diff_v2,
      seq_seed_mode_override=Some(ScopedSequenceSeedMode::Max),
    ),
  )

  // Test stale ScopedSequenceNoSeed refusal when Invoice becomes non-empty after diff
  let stray_inv = ctrl_v1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Invoice",
      Map([
        ("tenant", @driver.SqlValue::Text("T1")),
        ("inv_no", @driver.SqlValue::Int(1L)),
      ]),
    )
  let mut noseed_rejected = false
  try {
    let _ = engine.migrate(
      ctrl_v2,
      options=MigrationOptions::new(approved_diff=Some(appr_v2)),
    )
  } catch {
    MigrationError::InvalidApprovedDiff(..) => noseed_rejected = true
    other =>
      fail(
        "expected InvalidApprovedDiff for non-empty Invoice no-seed, got " +
        @debug.to_string(other),
      )
  }
  assert_true(noseed_rejected)
  let _ = ctrl_v1
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "Invoice",
      @storage.MatchExp::Eq(
        "id",
        @driver.SqlValue::Text(stray_inv.id().unwrap()),
      ),
    )

  // Real v1 -> v2 migration (2 scalar scopes + 2 ref scopes = 4 seeded scopes!)
  let plan_v2 = engine.migrate(
    ctrl_v2,
    options=MigrationOptions::new(approved_diff=Some(appr_v2)),
  )
  assert_eq(plan_v2.seeded_sequence_scopes, 4)

  // Verify post-migration allocations continue monotonically from seeded max (25->26 & 105->106 for A; 5->6 & 7->8 for B) and Invoice starts at 100
  let ta_next_raw = ctrl_v2
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Ticket",
      Map([
        ("org", @driver.SqlValue::Text("A")),
        ("org_ref", @driver.SqlValue::Text(org_a_id)),
      ]),
    )
  let ta_next = ctrl_v2
    .find_one(
      "Ticket",
      @storage.MatchExp::Eq(
        "id",
        @driver.SqlValue::Text(ta_next_raw.id().unwrap()),
      ),
    )
    .unwrap()
  assert_eq(ta_next.get("seq_no"), Some(@driver.SqlValue::Int(26L)))
  assert_eq(ta_next.get("ref_seq_no"), Some(@driver.SqlValue::Int(106L)))
  let tb_next_raw = ctrl_v2
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Ticket",
      Map([
        ("org", @driver.SqlValue::Text("B")),
        ("org_ref", @driver.SqlValue::Text(org_b_id)),
      ]),
    )
  let tb_next = ctrl_v2
    .find_one(
      "Ticket",
      @storage.MatchExp::Eq(
        "id",
        @driver.SqlValue::Text(tb_next_raw.id().unwrap()),
      ),
    )
    .unwrap()
  assert_eq(tb_next.get("seq_no"), Some(@driver.SqlValue::Int(6L)))
  assert_eq(tb_next.get("ref_seq_no"), Some(@driver.SqlValue::Int(8L)))
  let inv1_raw = ctrl_v2
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Invoice", Map([("tenant", @driver.SqlValue::Text("T1"))]))
  let inv1 = ctrl_v2
    .find_one(
      "Invoice",
      @storage.MatchExp::Eq(
        "id",
        @driver.SqlValue::Text(inv1_raw.id().unwrap()),
      ),
    )
    .unwrap()
  assert_eq(inv1.get("inv_no"), Some(@driver.SqlValue::Int(100L)))

  // 3. Test Max mode preserves already-higher counter vs Replace mode lowers counter back to max row
  let org_a_key = @storage.internal_state_key(
    "ticket_seq",
    SequenceCounter(scope_json="[[\"org\",\"string\",\"A\"]]"),
  )
  ctrl_v2
  .storage(@kernel.Cap::mint())
  .set_global_value(
    @kernel.Cap::mint(),
    driver,
    org_a_key,
    @driver.SqlValue::Int(50L),
  )

  // v2 -> v3 (step=2) with Max mode: counter 50 > max row 26 => keeps 50 => next alloc = 52!
  let s_v3 = make_e2_seq_v2_schema(step=2L, include_invoice_seq=true)
  let ctrl_v3 = @runtime.Controller::new(s_v3, driver, clock~)
  @computations.register_builtin_computations_on_controller(ctrl_v3)
  let diff_v3 = engine.generate_migration_diff(ctrl_v3)
  let appr_v3 = approve_migration_diff(
    diff_v3,
    exec_test_build_decisions(
      diff_v3,
      seq_seed_mode_override=Some(ScopedSequenceSeedMode::Max),
    ),
  )
  let _ = engine.migrate(
    ctrl_v3,
    options=MigrationOptions::new(approved_diff=Some(appr_v3)),
  )
  assert_eq(
    ctrl_v3.get_global_value(org_a_key),
    Some(@driver.SqlValue::Int(50L)),
  )
  let ta_after_max_raw = ctrl_v3
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Ticket",
      Map([
        ("org", @driver.SqlValue::Text("A")),
        ("org_ref", @driver.SqlValue::Text(org_a_id)),
      ]),
    )
  let ta_after_max = ctrl_v3
    .find_one(
      "Ticket",
      @storage.MatchExp::Eq(
        "id",
        @driver.SqlValue::Text(ta_after_max_raw.id().unwrap()),
      ),
    )
    .unwrap()
  assert_eq(ta_after_max.get("seq_no"), Some(@driver.SqlValue::Int(52L)))

  // Delete the 52 row and run v3 -> v4 (step=1) with Replace mode:
  // max row in org A is 26, counter is 52 -> Replace resets counter to 26 -> next alloc = 27!
  let _ = ctrl_v3
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "Ticket",
      @storage.MatchExp::Eq(
        "id",
        @driver.SqlValue::Text(ta_after_max.id().unwrap()),
      ),
    )
  let s_v4 = make_e2_seq_v2_schema(step=1L, include_invoice_seq=true)
  let ctrl_v4 = @runtime.Controller::new(s_v4, driver, clock~)
  @computations.register_builtin_computations_on_controller(ctrl_v4)
  let diff_v4 = engine.generate_migration_diff(
    ctrl_v4,
    options=GenerateMigrationDiffOptions::new(
      seed_mode=ScopedSequenceSeedMode::Replace,
    ),
  )
  let appr_v4 = approve_migration_diff(
    diff_v4,
    exec_test_build_decisions(
      diff_v4,
      seq_seed_mode_override=Some(ScopedSequenceSeedMode::Replace),
    ),
  )
  let _ = engine.migrate(
    ctrl_v4,
    options=MigrationOptions::new(approved_diff=Some(appr_v4)),
  )
  assert_eq(
    ctrl_v4.get_global_value(org_a_key),
    Some(@driver.SqlValue::Int(26L)),
  )
  let ta_after_replace_raw = ctrl_v4
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Ticket",
      Map([
        ("org", @driver.SqlValue::Text("A")),
        ("org_ref", @driver.SqlValue::Text(org_a_id)),
      ]),
    )
  let ta_after_replace = ctrl_v4
    .find_one(
      "Ticket",
      @storage.MatchExp::Eq(
        "id",
        @driver.SqlValue::Text(ta_after_replace_raw.id().unwrap()),
      ),
    )
    .unwrap()
  assert_eq(ta_after_replace.get("seq_no"), Some(@driver.SqlValue::Int(27L)))
}

///|
async fn run_e2_async_invalidation_on_driver(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let clock = @runtime.ManualClock::new(initial_ms=1700000400000L)
  let engine = MigrationEngine::new()

  let make_async_engine = fn() -> @async_computations.AsyncComputationEngine raise @async_computations.AsyncError {
    let ae = @async_computations.AsyncComputationEngine::new()
    ae.register(
      @async_computations.AsyncComputationDef::new(
        "Doc.summary",
        @runtime.ComputationTarget::Property(entity="Doc", property="summary"),
        data_dep_sources=["Doc", "Doc.body"],
        config=@core.AsyncConfig::new(task_record_name="_AsyncTask_Doc_summary"),
        compute=async fn(ctx, host_id) {
          let hid = host_id.unwrap_or("")
          let rec = ctx.find_one(
            "Doc",
            @storage.MatchExp::Eq("id", @driver.SqlValue::Text(hid)),
          )
          let body = match rec {
            Some(r) =>
              r.get("body").bind(@driver.SqlValue::as_text).unwrap_or("")
            None => ""
          }
          @async_computations.AsyncComputeOutcome::Async(
            args=Json::string(body),
            freshness_key=None,
          )
        },
        async_return=fn(_rctx, result_opt, _args) {
          match result_opt {
            Some(String(s)) =>
              @async_computations.AsyncReturnApplyResult::Value(
                @driver.SqlValue::Text(s),
              )
            _ => @async_computations.AsyncReturnApplyResult::NoOp
          }
        },
      ),
    )
    ae
  }

  // 1. Install v1 with AsyncComputationEngine attached
  let s_v1 = make_e2_async_schema("v1")
  let ctrl_v1 = @runtime.Controller::new(s_v1, driver, clock~)
  let ae_v1 = make_async_engine()
  ae_v1.attach(ctrl_v1)
  let _ = engine.setup(ctrl_v1, options=SetupMigrationOptions::install())

  let doc1 = ctrl_v1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Doc", Map([("body", @driver.SqlValue::Text("hello"))]))
  let doc2 = ctrl_v1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Doc", Map([("body", @driver.SqlValue::Text("world"))]))
  let doc1_id = doc1.id().unwrap()
  let doc2_id = doc2.id().unwrap()

  let tasks_before = ae_v1.list_tasks(driver, "Doc.summary")
  assert_eq(tasks_before.length(), 2)
  let mut t1_id = 0L
  let mut t2_id = 0L
  for t in tasks_before {
    if t.host_record_id == Some(doc1_id) {
      t1_id = t.id
    } else if t.host_record_id == Some(doc2_id) {
      t2_id = t.id
    }
  }
  assert_true(t1_id > 0L && t2_id > 0L)

  // Worker completes t1 before migration (status='success'), while t2 remains 'pending'
  let completed = ae_v1.complete_task_as_worker(
    driver,
    "Doc.summary",
    t1_id,
    Json::string("stale_v1_summary_1"),
  )
  assert_eq(completed, 1L)

  // 2. Migrate v1 -> v2 with AsyncCompletionHandler
  let s_v2 = make_e2_async_schema("v2")
  let ctrl_v2 = @runtime.Controller::new(s_v2, driver, clock~)
  let ae_v2 = make_async_engine()
  ae_v2.attach(ctrl_v2)

  let diff_v2 = engine.generate_migration_diff(ctrl_v2)
  let appr_v2 = approve_migration_diff(
    diff_v2,
    exec_test_build_decisions(diff_v2, async_handler_ref="migrate_doc_summary"),
  )
  let async_handlers : Map[
    String,
    async (MigrationHandlerContext) -> @driver.SqlValue? raise MigrationError,
  ] = Map([
    (
      "migrate_doc_summary",
      fn(hctx) {
        let body = match hctx.record {
          Some(r) => r.get("body").bind(@driver.SqlValue::as_text).unwrap_or("")
          None => ""
        }
        Some(@driver.SqlValue::Text("migrated_v2_" + body))
      },
    ),
  ])
  let plan_v2 = engine.migrate(
    ctrl_v2,
    options=MigrationOptions::new(
      approved_diff=Some(appr_v2),
      handlers=MigrationHandlers::new(async_completion=async_handlers),
    ),
  )

  // Both 'success' (t1) and 'pending' (t2) tasks must be invalidated inside the migration tx!
  assert_eq(plan_v2.invalidated_async_task_count, 2L)
  assert_eq(ae_v2.list_tasks(driver, "Doc.summary").length(), 0)

  // Verify migrated outputs
  assert_eq(
    ctrl_v2
    .find_one(
      "Doc",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(doc1_id)),
    )
    .unwrap()
    .get("summary"),
    Some(@driver.SqlValue::Text("migrated_v2_hello")),
  )
  assert_eq(
    ctrl_v2
    .find_one(
      "Doc",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(doc2_id)),
    )
    .unwrap()
    .get("summary"),
    Some(@driver.SqlValue::Text("migrated_v2_world")),
  )

  // 3. Verify late old-epoch async delivery CANNOT overwrite migrated outputs!
  let ret1 = ae_v2.handle_async_return(ctrl_v2, "Doc.summary", t1_id)
  assert_eq(
    ret1,
    @async_computations.AsyncReturnOutcome::Skipped(
      @async_computations.AsyncReturnSkipReason::MissingTask,
    ),
  )
  let late_complete2 = ae_v2.complete_task_as_worker(
    driver,
    "Doc.summary",
    t2_id,
    Json::string("stale_v1_summary_2"),
  )
  assert_eq(late_complete2, 0L)
  let ret2 = ae_v2.handle_async_return(ctrl_v2, "Doc.summary", t2_id)
  assert_eq(
    ret2,
    @async_computations.AsyncReturnOutcome::Skipped(
      @async_computations.AsyncReturnSkipReason::MissingTask,
    ),
  )
  assert_eq(
    ctrl_v2
    .find_one(
      "Doc",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(doc1_id)),
    )
    .unwrap()
    .get("summary"),
    Some(@driver.SqlValue::Text("migrated_v2_hello")),
  )
  assert_eq(
    ctrl_v2
    .find_one(
      "Doc",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(doc2_id)),
    )
    .unwrap()
    .get("summary"),
    Some(@driver.SqlValue::Text("migrated_v2_world")),
  )
}

///|
/// Regression for SQL LIKE metacharacter escaping in handle_id: recomputing a computation whose handle_id contains SQL LIKE
/// wildcard characters (`_`, `%`) MUST NOT delete persisted `_RealDictionary_` internal
/// incremental caches belonging to unrelated unchanged computations (e.g. `Bucket.avg_1`
/// vs `Bucket.avgX1`), and post-migration incremental updates on the unrelated computation
/// MUST match fresh-install ground truth.
async fn run_e2_like_wildcard_cache_isolation_on_driver(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let clock = @runtime.ManualClock::new(initial_ms=1700000500000L)
  let make_schema = fn(
    min_v1 : Double,
  ) -> @core.Schema raise @core.SchemaError {
    let bucket = @core.Entity::new("Bucket", properties=[
      @core.Property::string("name", nullable=false),
      @core.Property::float(
        "avg_1",
        computation=Some(
          @core.ComputationSpec::Average({
            record_name: "Sample",
            property_name: Some("samples"),
            value_field: "val",
            match_exp: Some(
              @core.BoolExp::atom(
                "val",
                @core.MatchOp::gte(Json::number(min_v1)),
              ),
            ),
            attribute_query: [],
            callback_name: None,
          }),
        ),
      ),
      @core.Property::float(
        "avgX1",
        computation=Some(
          @core.ComputationSpec::Average({
            record_name: "Sample",
            property_name: Some("samples"),
            value_field: "val",
            match_exp: None,
            attribute_query: [],
            callback_name: None,
          }),
        ),
      ),
    ])
    let sample = @core.Entity::new("Sample", properties=[
      @core.Property::float("val", nullable=false),
    ])
    let rel = @core.Relation::new(
      name=Some("BucketSample"),
      source="Bucket",
      source_property="samples",
      target="Sample",
      target_property="bucket",
      cardinality=@core.Cardinality::OneToMany,
    )
    @core.Schema::new(entities=[bucket, sample], relations=[rel])
  }

  let engine = MigrationEngine::new()
  let ctrl1 = @runtime.Controller::new(make_schema(0.0), driver, clock~)
  @computations.register_builtin_computations_on_controller(ctrl1)
  let _ = engine.setup(ctrl1, options=SetupMigrationOptions::install())

  let b = ctrl1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Bucket", Map([("name", @driver.SqlValue::Text("b1"))]))
  let bid = b.id().unwrap()
  let _ = ctrl1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Sample",
      Map([
        ("val", @driver.SqlValue::Float(10.0)),
        ("bucket", @driver.SqlValue::Text(bid)),
      ]),
    )
  let _ = ctrl1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Sample",
      Map([
        ("val", @driver.SqlValue::Float(30.0)),
        ("bucket", @driver.SqlValue::Text(bid)),
      ]),
    )

  let unrelated_cache_key = @storage.internal_state_key(
    "Bucket.avgX1",
    Average(host_id=Some(bid)),
  )
  assert_true(ctrl1.get_global_value(unrelated_cache_key) is Some(_))

  // Migrate: change ONLY Bucket.avg_1's filter threshold (0.0 -> 20.0); Bucket.avgX1 is UNCHANGED!
  let ctrl2 = @runtime.Controller::new(make_schema(20.0), driver, clock~)
  @computations.register_builtin_computations_on_controller(ctrl2)
  let diff = engine.generate_migration_diff(ctrl2)
  let appr = approve_migration_diff(diff, exec_test_build_decisions(diff))
  let _ = engine.migrate(
    ctrl2,
    options=MigrationOptions::new(approved_diff=Some(appr)),
  )

  // Unrelated computation Bucket.avgX1's persisted incremental cache MUST still exist!
  assert_true(ctrl2.get_global_value(unrelated_cache_key) is Some(_))
  let b_after = ctrl2
    .find_one(
      "Bucket",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(bid)),
    )
    .unwrap()
  assert_eq(b_after.get("avg_1"), Some(@driver.SqlValue::Float(30.0)))
  assert_eq(b_after.get("avgX1"), Some(@driver.SqlValue::Float(20.0)))

  // Post-migration incremental write must update Bucket.avgX1 accurately via its preserved cache
  let _ = ctrl2
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Sample",
      Map([
        ("val", @driver.SqlValue::Float(50.0)),
        ("bucket", @driver.SqlValue::Text(bid)),
      ]),
    )
  let b_inc = ctrl2
    .find_one(
      "Bucket",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(bid)),
    )
    .unwrap()
  assert_eq(b_inc.get("avg_1"), Some(@driver.SqlValue::Float(40.0)))
  assert_eq(b_inc.get("avgX1"), Some(@driver.SqlValue::Float(30.0)))
}

///|
/// Regression for async task invalidation on schema change:
/// (a) v1 -> v2 adding a brand-new async computation creates its `_AsyncTask_*` table & indexes
///     idempotently so post-migration writes enqueue and deliver tasks immediately;
/// (b) v1 async -> v2 renamed `task_record_name` creates the new task table AND invalidates old tasks;
/// (c) v1 async -> v2 sync invalidates old unapplied (`pending`/`success`) tasks inside tx & reports count;
/// (d) v1 async -> v2 removed (empty rebuild_plan!) still invalidates old unapplied tasks inside tx.
async fn run_e2_async_lifecycle_transitions_on_driver(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let clock = @runtime.ManualClock::new(initial_ms=1700000600000L)
  let engine = MigrationEngine::new()

  let make_ae_for_prop = fn(
    prop : String,
    task_table : String,
  ) -> @async_computations.AsyncComputationEngine raise @async_computations.AsyncError {
    let ae = @async_computations.AsyncComputationEngine::new()
    ae.register(
      @async_computations.AsyncComputationDef::new(
        "Note." + prop,
        @runtime.ComputationTarget::Property(entity="Note", property=prop),
        data_dep_sources=["Note", "Note.body"],
        config=@core.AsyncConfig::new(task_record_name=task_table),
        compute=async fn(ctx, host_id) {
          let hid = host_id.unwrap_or("")
          let rec = ctx.find_one(
            "Note",
            @storage.MatchExp::Eq("id", @driver.SqlValue::Text(hid)),
          )
          let body = match rec {
            Some(r) =>
              r.get("body").bind(@driver.SqlValue::as_text).unwrap_or("")
            None => ""
          }
          @async_computations.AsyncComputeOutcome::Async(
            args=Json::string(body),
            freshness_key=None,
          )
        },
        async_return=fn(_rctx, result_opt, _args) {
          match result_opt {
            Some(String(s)) =>
              @async_computations.AsyncReturnApplyResult::Value(
                @driver.SqlValue::Text(s),
              )
            _ => @async_computations.AsyncReturnApplyResult::NoOp
          }
        },
      ),
    )
    ae
  }

  // Step A: Install v1 with plain fact Note (no async computation yet)
  let s_v1 = @core.Schema::new(entities=[
    @core.Entity::new("Note", properties=[
      @core.Property::string("body", nullable=false),
    ]),
  ])
  let ctrl1 = @runtime.Controller::new(s_v1, driver, clock~)
  let _ = engine.setup(ctrl1, options=SetupMigrationOptions::install())
  let n1 = ctrl1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Note", Map([("body", @driver.SqlValue::Text("first"))]))
  let n1_id = n1.id().unwrap()

  // Step B (add async property): v1 -> v2 ADDS brand-new async property Note.ai_tag (_AsyncTask_Note_ai_tag_v2)
  let s_v2 = @core.Schema::new(entities=[
    @core.Entity::new("Note", properties=[
      @core.Property::string("body", nullable=false),
      @core.Property::string(
        "ai_tag",
        computation=Some(
          @core.ComputationSpec::Custom({
            name: "note_ai_tag",
            data_deps: [
              @core.DataDepSpec::new(
                "notes",
                @core.DataDepKind::RecordDep(
                  record_name="Note",
                  attribute_query=["body"],
                  match_exp=None,
                ),
              ),
            ],
            event_deps: [],
            attribute_query: ["body"],
            use_last_value: false,
            async_config: Some(
              @core.AsyncConfig::new(
                task_record_name="_AsyncTask_Note_ai_tag_v2",
              ),
            ),
            config: Some(@core.JsonLiteral::new(Json::string("v2"))),
          }),
        ),
      ),
    ]),
  ])
  let ctrl2 = @runtime.Controller::new(s_v2, driver, clock~)
  let ae2 = make_ae_for_prop("ai_tag", "_AsyncTask_Note_ai_tag_v2")
  ae2.attach(ctrl2)
  let diff2 = engine.generate_migration_diff(ctrl2)
  let appr2 = approve_migration_diff(
    diff2,
    exec_test_build_decisions(diff2, async_handler_ref="fill_ai_tag"),
  )
  let ah2 : Map[
    String,
    async (MigrationHandlerContext) -> @driver.SqlValue? raise MigrationError,
  ] = Map([
    (
      "fill_ai_tag",
      fn(hctx) {
        let body = match hctx.record {
          Some(r) => r.get("body").bind(@driver.SqlValue::as_text).unwrap_or("")
          None => ""
        }
        Some(@driver.SqlValue::Text("mig_" + body))
      },
    ),
  ])
  let _ = engine.migrate(
    ctrl2,
    options=MigrationOptions::new(
      approved_diff=Some(appr2),
      handlers=MigrationHandlers::new(async_completion=ah2),
    ),
  )
  // Verify migrated existing row
  assert_eq(
    ctrl2
    .find_one(
      "Note",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(n1_id)),
    )
    .unwrap()
    .get("ai_tag"),
    Some(@driver.SqlValue::Text("mig_first")),
  )
  // Post-migration write MUST succeed immediately against the newly created _AsyncTask_Note_ai_tag_v2 table!
  let n2 = ctrl2
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Note", Map([("body", @driver.SqlValue::Text("second"))]))
  let n2_id = n2.id().unwrap()
  let tasks_v2 = ae2.list_tasks(driver, "Note.ai_tag")
  assert_eq(tasks_v2.length(), 1)
  let t_v2_id = tasks_v2[0].id
  let _ = ae2.complete_task_as_worker(
    driver,
    "Note.ai_tag",
    t_v2_id,
    Json::string("worker_second"),
  )
  // Leave t_v2_id in status='success' (unapplied) so Step C can verify rename invalidation!

  // Step C (rename task_record_name): v2 -> v3 RENAMES task_record_name to _AsyncTask_Note_ai_tag_v3
  let s_v3 = @core.Schema::new(entities=[
    @core.Entity::new("Note", properties=[
      @core.Property::string("body", nullable=false),
      @core.Property::string(
        "ai_tag",
        computation=Some(
          @core.ComputationSpec::Custom({
            name: "note_ai_tag",
            data_deps: [
              @core.DataDepSpec::new(
                "notes",
                @core.DataDepKind::RecordDep(
                  record_name="Note",
                  attribute_query=["body"],
                  match_exp=None,
                ),
              ),
            ],
            event_deps: [],
            attribute_query: ["body"],
            use_last_value: false,
            async_config: Some(
              @core.AsyncConfig::new(
                task_record_name="_AsyncTask_Note_ai_tag_v3",
              ),
            ),
            config: Some(@core.JsonLiteral::new(Json::string("v3"))),
          }),
        ),
      ),
    ]),
  ])
  let ctrl3 = @runtime.Controller::new(s_v3, driver, clock~)
  let ae3 = make_ae_for_prop("ai_tag", "_AsyncTask_Note_ai_tag_v3")
  ae3.attach(ctrl3)
  let diff3 = engine.generate_migration_diff(ctrl3)
  let appr3 = approve_migration_diff(
    diff3,
    exec_test_build_decisions(diff3, async_handler_ref="fill_ai_tag"),
  )
  let plan3 = engine.migrate(
    ctrl3,
    options=MigrationOptions::new(
      approved_diff=Some(appr3),
      handlers=MigrationHandlers::new(async_completion=ah2),
    ),
  )
  // Old table's unapplied 'success' task MUST be physically invalidated!
  assert_eq(plan3.invalidated_async_task_count, 1L)
  assert_eq(ae2.list_tasks(driver, "Note.ai_tag").length(), 0)
  // New v3 task table MUST be usable immediately!
  let n3 = ctrl3
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Note", Map([("body", @driver.SqlValue::Text("third"))]))
  let n3_id = n3.id().unwrap()
  let tasks_v3 = ae3.list_tasks(driver, "Note.ai_tag")
  assert_eq(tasks_v3.length(), 1)
  let t_v3_id = tasks_v3[0].id

  // Step D (async to sync transition): v3 async -> v4 SYNCHRONOUS Transform MUST invalidate pending task in _AsyncTask_Note_ai_tag_v3!
  let s_v4 = @core.Schema::new(entities=[
    @core.Entity::new("Note", properties=[
      @core.Property::string("body", nullable=false),
      @core.Property::string(
        "ai_tag",
        computation=Some(
          @core.ComputationSpec::Transform({
            track: @core.TransformTrack::DataTrack(record_name="Note", attribute_query=[]),
            callback_name: "sync_ai_tag",
            async_config: None,
          }),
        ),
      ),
    ]),
  ])
  let cbs_v4 = @computations.ComputationCallbacks::new()
  cbs_v4.register_transform_property("sync_ai_tag", fn(_ctx, host_opt) {
    match host_opt {
      Some(r) => {
        let body = r.get("body").bind(@driver.SqlValue::as_text).unwrap_or("")
        Some(@driver.SqlValue::Text("sync_" + body))
      }
      None => None
    }
  })
  let ctrl4 = @runtime.Controller::new(s_v4, driver, clock~)
  @computations.register_builtin_computations_on_controller(
    ctrl4,
    callbacks=Some(cbs_v4),
  )
  let diff4 = engine.generate_migration_diff(ctrl4)
  let appr4 = approve_migration_diff(diff4, exec_test_build_decisions(diff4))
  let plan4 = engine.migrate(
    ctrl4,
    options=MigrationOptions::new(approved_diff=Some(appr4)),
  )
  assert_eq(plan4.invalidated_async_task_count, 1L)
  assert_eq(ae3.list_tasks(driver, "Note.ai_tag").length(), 0)
  // Old worker attempting late completion on t_v3_id MUST affect 0 rows!
  assert_eq(
    ae3.complete_task_as_worker(
      driver,
      "Note.ai_tag",
      t_v3_id,
      Json::string("stale_v3"),
    ),
    0L,
  )
  assert_eq(
    ctrl4
    .find_one(
      "Note",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(n2_id)),
    )
    .unwrap()
    .get("ai_tag"),
    Some(@driver.SqlValue::Text("sync_second")),
  )
  assert_eq(
    ctrl4
    .find_one(
      "Note",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(n3_id)),
    )
    .unwrap()
    .get("ai_tag"),
    Some(@driver.SqlValue::Text("sync_third")),
  )

  // Step E (async removal with empty rebuild_plan): v4 -> v5 re-adds async Note.ai_tag, creates a pending task,
  // then v5 -> v6 REMOVES the async computation (turning Note.ai_tag back into plain fact / removing computation so rebuild_plan is empty!)
  let s_v5 = s_v3
  let ctrl5 = @runtime.Controller::new(s_v5, driver, clock~)
  let ae5 = make_ae_for_prop("ai_tag", "_AsyncTask_Note_ai_tag_v3")
  ae5.attach(ctrl5)
  let diff5 = engine.generate_migration_diff(ctrl5)
  let appr5 = approve_migration_diff(
    diff5,
    exec_test_build_decisions(diff5, async_handler_ref="fill_ai_tag"),
  )
  let _ = engine.migrate(
    ctrl5,
    options=MigrationOptions::new(
      approved_diff=Some(appr5),
      handlers=MigrationHandlers::new(async_completion=ah2),
    ),
  )
  let _ = ctrl5
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Note", Map([("body", @driver.SqlValue::Text("fourth"))]))
  assert_eq(ae5.list_tasks(driver, "Note.ai_tag").length(), 1)

  let s_v6 = @core.Schema::new(entities=[
    @core.Entity::new("Note", properties=[
      @core.Property::string("body", nullable=false),
      @core.Property::string("ai_tag"),
    ]),
  ])
  let ctrl6 = @runtime.Controller::new(s_v6, driver, clock~)
  let diff6 = engine.generate_migration_diff(ctrl6)
  let appr6 = approve_migration_diff(diff6, exec_test_build_decisions(diff6))
  let plan6 = engine.migrate(
    ctrl6,
    options=MigrationOptions::new(approved_diff=Some(appr6)),
  )
  assert_eq(plan6.rebuild_plan.length(), 0)
  assert_eq(plan6.invalidated_async_task_count, 1L)
  assert_eq(ae5.list_tasks(driver, "Note.ai_tag").length(), 0)
}

///|
async test "online default backfill, FilteredEntity/FilteredRelation diff, topological recomputation, takeover, ScopedSequence seeding & async task invalidation on SQLite and real PostgreSQL" {
  // 1. SQLite
  let sq1 = @driver.SqliteDriver::open_memory()
  run_e2_backfill_and_filtered_on_driver(sq1)
  @driver.DatabaseDriver::close(sq1)

  let sq2 = @driver.SqliteDriver::open_memory()
  run_e2_transform_and_takeover_on_driver(sq2)
  @driver.DatabaseDriver::close(sq2)

  let sq3 = @driver.SqliteDriver::open_memory()
  run_e2_scoped_sequence_on_driver(sq3)
  @driver.DatabaseDriver::close(sq3)

  let sq4 = @driver.SqliteDriver::open_memory()
  run_e2_async_invalidation_on_driver(sq4)
  @driver.DatabaseDriver::close(sq4)

  let sq5 = @driver.SqliteDriver::open_memory()
  run_e2_like_wildcard_cache_isolation_on_driver(sq5)
  @driver.DatabaseDriver::close(sq5)

  let sq6 = @driver.SqliteDriver::open_memory()
  run_e2_async_lifecycle_transitions_on_driver(sq6)
  @driver.DatabaseDriver::close(sq6)

  // 2. Real PostgreSQL (isolated databases on 127.0.0.1:55439)
  @driver.with_isolated_pg_db("mig_c2_e2a", async fn(pg_drv) {
    run_e2_backfill_and_filtered_on_driver(pg_drv)
  })
  @driver.with_isolated_pg_db("mig_c2_e2b", async fn(pg_drv) {
    run_e2_transform_and_takeover_on_driver(pg_drv)
  })
  @driver.with_isolated_pg_db("mig_c2_e2c", async fn(pg_drv) {
    run_e2_scoped_sequence_on_driver(pg_drv)
  })
  @driver.with_isolated_pg_db("mig_c2_e2d", async fn(pg_drv) {
    run_e2_async_invalidation_on_driver(pg_drv)
  })
  @driver.with_isolated_pg_db("mig_c2_e2e", async fn(pg_drv) {
    run_e2_like_wildcard_cache_isolation_on_driver(pg_drv)
  })
  @driver.with_isolated_pg_db("mig_c2_e2f", async fn(pg_drv) {
    run_e2_async_lifecycle_transitions_on_driver(pg_drv)
  })
}
