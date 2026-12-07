///|
fn filter_events_for(
  events : Array[@storage.RecordMutationEvent],
  record_name : String,
) -> Array[(@core.MutationEventKind, String)] {
  let out : Array[(@core.MutationEventKind, String)] = []
  for ev in events {
    if ev.record_name == record_name {
      out.push((ev.kind, ev.record_id))
    }
  }
  out
}

///|
fn build_f1_filtered_entity_schema() -> @core.Schema raise @core.SchemaError {
  let user = @core.Entity::new(
    "User",
    properties=[
      @core.Property::string("email"),
      @core.Property::string("name"),
      @core.Property::int("age", nullable=true),
      @core.Property::boolean("isActive", nullable=true),
      @core.Property::string("dept", nullable=true),
    ],
    identity=Some(@core.EntityIdentity::new("user_email_id", ["email"])),
  )
  let badge = @core.Entity::new("Badge", properties=[
    @core.Property::string("label"),
  ])
  let user_badges = @core.Relation::new(
    name=Some("UserBadges"),
    source="User",
    source_property="badges",
    target="Badge",
    target_property="owner",
    cardinality=@core.Cardinality::OneToMany,
    is_target_reliance=true,
  )
  // Intentionally declare nested views in reverse order (child before parent) to verify topological compilation
  let senior_tech_active = @core.Entity::filtered(
    "SeniorTechActiveUsers",
    base_entity="SeniorActiveUsers",
    match_exp=@core.BoolExp::atom(
      "dept",
      @core.MatchOp::Eq(Json::string("Tech")),
    ),
  )
  let senior_active = @core.Entity::filtered(
    "SeniorActiveUsers",
    base_entity="ActiveUsers",
    match_exp=@core.BoolExp::atom("age", @core.MatchOp::Gte(Json::number(30.0))),
  )
  let active_users = @core.Entity::filtered(
    "ActiveUsers",
    base_entity="User",
    match_exp=@core.BoolExp::atom(
      "isActive",
      @core.MatchOp::Eq(Json::boolean(true)),
    ),
  )
  let non_banned_3vl = @core.Entity::filtered(
    "NotSalesUsers",
    base_entity="User",
    match_exp=@core.BoolExp::not_(
      @core.BoolExp::atom("dept", @core.MatchOp::Eq(Json::string("Sales"))),
    ),
  )
  @core.Schema::new(
    entities=[
      user, badge, senior_tech_active, senior_active, active_users, non_banned_3vl,
    ],
    relations=[user_badges],
  )
}

///|
async fn verify_f1_filtered_entity_suite(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let schema = build_f1_filtered_entity_schema()
  let storage = @storage.ERStorage::new(schema, driver.dialect())
  storage.setup(driver)

  // 1. Direct create on FilteredEntity must fail fast
  let create_view_err = try {
    let evs : Array[@storage.RecordMutationEvent] = []
    let _ = storage.create(
      driver,
      "ActiveUsers",
      Map([
        ("email", @driver.SqlValue::Text("bad@x.com")),
        ("name", @driver.SqlValue::Text("Bad")),
        ("isActive", @driver.SqlValue::Bool(true)),
      ]),
      evs,
    )
    false
  } catch {
    @storage.StorageError::InvalidRecord(_) => true
    _ => false
  }
  assert_true(create_view_err)

  // 2. Create users: enter events across 3-level nested FilteredEntity + 3VL NULL check
  let ev_create : Array[@storage.RecordMutationEvent] = []
  let alice = storage.create(
    driver,
    "User",
    Map([
      ("id", @driver.SqlValue::Text("u_alice")),
      ("email", @driver.SqlValue::Text("alice@x.com")),
      ("name", @driver.SqlValue::Text("Alice")),
      ("age", @driver.SqlValue::Int(35L)),
      ("isActive", @driver.SqlValue::Bool(true)),
      ("dept", @driver.SqlValue::Text("Tech")),
    ]),
    ev_create,
  )
  assert_eq(alice.id(), Some("u_alice"))
  assert_eq(filter_events_for(ev_create, "ActiveUsers"), [
    (@core.MutationEventKind::Create, "u_alice"),
  ])
  assert_eq(filter_events_for(ev_create, "SeniorActiveUsers"), [
    (@core.MutationEventKind::Create, "u_alice"),
  ])
  assert_eq(filter_events_for(ev_create, "SeniorTechActiveUsers"), [
    (@core.MutationEventKind::Create, "u_alice"),
  ])
  assert_eq(filter_events_for(ev_create, "NotSalesUsers"), [
    (@core.MutationEventKind::Create, "u_alice"),
  ])

  // Entity.identity duplicate observe must NOT emit duplicate FilteredEntity Create events
  let ev_dup : Array[@storage.RecordMutationEvent] = []
  let alice_again = storage.create(
    driver,
    "User",
    Map([
      ("email", @driver.SqlValue::Text("alice@x.com")),
      ("name", @driver.SqlValue::Text("AliceDup")),
      ("age", @driver.SqlValue::Int(35L)),
      ("isActive", @driver.SqlValue::Bool(true)),
      ("dept", @driver.SqlValue::Text("Tech")),
    ]),
    ev_dup,
  )
  assert_eq(alice_again.id(), Some("u_alice"))
  assert_eq(ev_dup.length(), 0)

  // Create Bob (inactive, NULL dept -> SQL 3VL NOT(NULL = 'Sales') is UNKNOWN -> NOT in NotSalesUsers!)
  let ev_bob : Array[@storage.RecordMutationEvent] = []
  let _ = storage.create(
    driver,
    "User",
    Map([
      ("id", @driver.SqlValue::Text("u_bob")),
      ("email", @driver.SqlValue::Text("bob@x.com")),
      ("name", @driver.SqlValue::Text("Bob")),
      ("age", @driver.SqlValue::Int(24L)),
      ("isActive", @driver.SqlValue::Bool(false)),
      ("dept", @driver.SqlValue::Null),
    ]),
    ev_bob,
  )
  assert_eq(filter_events_for(ev_bob, "ActiveUsers"), [])
  assert_eq(filter_events_for(ev_bob, "SeniorActiveUsers"), [])
  assert_eq(filter_events_for(ev_bob, "NotSalesUsers"), [])
  assert_eq(rec_ids(storage.find(driver, "NotSalesUsers")), ["u_alice"])

  // Create Charlie with nested badges via create_with_relations (shared MembershipLedger dedup check)
  let ev_charlie : Array[@storage.RecordMutationEvent] = []
  let w_charlie = @storage.WriteWithRelations::new(
    fields=Map([
      ("id", @driver.SqlValue::Text("u_charlie")),
      ("email", @driver.SqlValue::Text("charlie@x.com")),
      ("name", @driver.SqlValue::Text("Charlie")),
      ("age", @driver.SqlValue::Int(32L)),
      ("isActive", @driver.SqlValue::Bool(true)),
      ("dept", @driver.SqlValue::Text("Ops")),
    ]),
  )
  let b1 = w_charlie.add_nested(
    @storage.NestedWriteNode::new(
      fields=Map([
        ("id", @driver.SqlValue::Text("b_1")),
        ("label", @driver.SqlValue::Text("Staff")),
      ]),
    ),
  )
  w_charlie.relations.set(
    "badges",
    @storage.RelationWriteOp::create_nested_many([(b1, Map([]))]),
  )
  let _ = storage.create_with_relations(driver, "User", w_charlie, ev_charlie)
  assert_eq(filter_events_for(ev_charlie, "ActiveUsers"), [
    (@core.MutationEventKind::Create, "u_charlie"),
  ])
  assert_eq(filter_events_for(ev_charlie, "SeniorActiveUsers"), [
    (@core.MutationEventKind::Create, "u_charlie"),
  ])
  assert_eq(filter_events_for(ev_charlie, "SeniorTechActiveUsers"), [])

  // 3. Query FilteredEntity with additional MatchExp, Modifier, and AttributeQuery::Tree hydration
  let hydrated = storage.find(
    driver,
    "SeniorActiveUsers",
    match_exp=@storage.MatchExp::All,
    query=@storage.AttributeQuery::Tree(fields=["id", "name", "age"], relations=[
      @storage.RelationQuery::new("badges", fields=["id", "label"]),
    ]),
    modifier=Some(
      @storage.Modifier::new(order_by=[@storage.OrderBy::desc("age")]),
    ),
  )
  assert_eq(rec_ids(hydrated), ["u_alice", "u_charlie"])
  assert_eq(hydrated[1].get_related_many("badges").unwrap().length(), 1)
  assert_eq(
    hydrated[1].get_related_many("badges").unwrap()[0].get("label"),
    Some(@driver.SqlValue::Text("Staff")),
  )

  // Unknown field on FilteredEntity find or update fails fast
  let unknown_find_err = try {
    let _ = storage.find(
      driver,
      "ActiveUsers",
      match_exp=@storage.MatchExp::Eq("no_such_col", @driver.SqlValue::Int(1L)),
    )
    false
  } catch {
    @storage.StorageError::UnknownProperty(..) => true
    _ => false
  }
  assert_true(unknown_find_err)

  let unknown_upd_err = try {
    let evs : Array[@storage.RecordMutationEvent] = []
    let _ = storage.update(
      driver,
      "ActiveUsers",
      @storage.MatchExp::All,
      Map([("no_such_col", @driver.SqlValue::Int(1L))]),
      evs,
    )
    false
  } catch {
    @storage.StorageError::UnknownProperty(..) => true
    _ => false
  }
  assert_true(unknown_upd_err)

  // 4. Update non-predicate field (stay -> Update across all member views, exact changed_keys)
  let ev_stay : Array[@storage.RecordMutationEvent] = []
  let _ = storage.update(
    driver,
    "User",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("u_alice")),
    Map([("name", @driver.SqlValue::Text("AliceRenamed"))]),
    ev_stay,
  )
  assert_eq(filter_events_for(ev_stay, "ActiveUsers"), [
    (@core.MutationEventKind::Update, "u_alice"),
  ])
  assert_eq(filter_events_for(ev_stay, "SeniorActiveUsers"), [
    (@core.MutationEventKind::Update, "u_alice"),
  ])
  assert_eq(filter_events_for(ev_stay, "SeniorTechActiveUsers"), [
    (@core.MutationEventKind::Update, "u_alice"),
  ])
  for ev in ev_stay {
    if ev.record_name == "SeniorTechActiveUsers" {
      assert_eq(ev.changed_keys, ["name"])
      assert_eq(
        ev.old_record.unwrap().get("name"),
        Some(@driver.SqlValue::Text("Alice")),
      )
      assert_eq(
        ev.record.unwrap().get("name"),
        Some(@driver.SqlValue::Text("AliceRenamed")),
      )
    }
  }

  // 5. Partial leave: Alice leaves SeniorTechActiveUsers (dept Tech -> Sales) while staying in ActiveUsers & SeniorActiveUsers
  // Also test direct update on FilteredEntity name scopes ONLY to members (Bob is NOT in ActiveUsers so unaffected)
  let ev_partial : Array[@storage.RecordMutationEvent] = []
  let _ = storage.update(
    driver,
    "SeniorTechActiveUsers",
    @storage.MatchExp::All,
    Map([("dept", @driver.SqlValue::Text("Sales"))]),
    ev_partial,
  )
  assert_eq(filter_events_for(ev_partial, "ActiveUsers"), [
    (@core.MutationEventKind::Update, "u_alice"),
  ])
  assert_eq(filter_events_for(ev_partial, "SeniorActiveUsers"), [
    (@core.MutationEventKind::Update, "u_alice"),
  ])
  assert_eq(filter_events_for(ev_partial, "SeniorTechActiveUsers"), [
    (@core.MutationEventKind::Delete, "u_alice"),
  ])
  assert_eq(filter_events_for(ev_partial, "NotSalesUsers"), [
    (@core.MutationEventKind::Delete, "u_alice"),
  ])
  assert_eq(rec_ids(storage.find(driver, "SeniorTechActiveUsers")), [])

  // 6. Enter via update: Bob becomes active + age 31 + Tech -> enters all 4 views
  let ev_enter : Array[@storage.RecordMutationEvent] = []
  let _ = storage.update(
    driver,
    "User",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("u_bob")),
    Map([
      ("isActive", @driver.SqlValue::Bool(true)),
      ("age", @driver.SqlValue::Int(31L)),
      ("dept", @driver.SqlValue::Text("Tech")),
    ]),
    ev_enter,
  )
  assert_eq(filter_events_for(ev_enter, "ActiveUsers"), [
    (@core.MutationEventKind::Create, "u_bob"),
  ])
  assert_eq(filter_events_for(ev_enter, "SeniorActiveUsers"), [
    (@core.MutationEventKind::Create, "u_bob"),
  ])
  assert_eq(filter_events_for(ev_enter, "SeniorTechActiveUsers"), [
    (@core.MutationEventKind::Create, "u_bob"),
  ])
  assert_eq(filter_events_for(ev_enter, "NotSalesUsers"), [
    (@core.MutationEventKind::Create, "u_bob"),
  ])

  // 7. Parent leave cascades leave to child views (Bob becomes inactive)
  let ev_leave : Array[@storage.RecordMutationEvent] = []
  let _ = storage.update(
    driver,
    "User",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("u_bob")),
    Map([("isActive", @driver.SqlValue::Bool(false))]),
    ev_leave,
  )
  assert_eq(filter_events_for(ev_leave, "ActiveUsers"), [
    (@core.MutationEventKind::Delete, "u_bob"),
  ])
  assert_eq(filter_events_for(ev_leave, "SeniorActiveUsers"), [
    (@core.MutationEventKind::Delete, "u_bob"),
  ])
  assert_eq(filter_events_for(ev_leave, "SeniorTechActiveUsers"), [
    (@core.MutationEventKind::Delete, "u_bob"),
  ])
  assert_eq(filter_events_for(ev_leave, "NotSalesUsers"), [
    (@core.MutationEventKind::Update, "u_bob"),
  ])

  // 8. Direct delete on FilteredEntity scopes only to view members and cascades reliance cleanly
  let ev_del : Array[@storage.RecordMutationEvent] = []
  let deleted = storage.delete(
    driver,
    "SeniorActiveUsers",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("u_charlie")),
    ev_del,
  )
  assert_eq(rec_ids(deleted), ["u_charlie"])
  assert_eq(filter_events_for(ev_del, "ActiveUsers"), [
    (@core.MutationEventKind::Delete, "u_charlie"),
  ])
  assert_eq(filter_events_for(ev_del, "SeniorActiveUsers"), [
    (@core.MutationEventKind::Delete, "u_charlie"),
  ])
  assert_eq(filter_events_for(ev_del, "SeniorTechActiveUsers"), [])
  assert_eq(filter_events_for(ev_del, "Badge"), [
    (@core.MutationEventKind::Delete, "b_1"),
  ])
  // Trying to delete Bob (inactive) through ActiveUsers must match 0 rows and preserve Bob
  let ev_del_bob : Array[@storage.RecordMutationEvent] = []
  let deleted_bob = storage.delete(
    driver,
    "ActiveUsers",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("u_bob")),
    ev_del_bob,
  )
  assert_eq(deleted_bob.length(), 0)
  assert_eq(ev_del_bob.length(), 0)
  assert_eq(rec_ids(storage.find(driver, "User")), ["u_alice", "u_bob"])
}

///|
async test "[Q03-C2-F1] FilteredEntity stateless SQL rewrite, membership diff, ledger dedup, and nested views on SQLite" {
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  verify_f1_filtered_entity_suite(driver)
  driver.close()
}

///|
async test "[Q03-C2-F1] FilteredEntity stateless SQL rewrite, membership diff, ledger dedup, and nested views on PostgreSQL" {
  @driver.with_isolated_pg_db("q03_c2_f1", async fn(pg) {
    let driver : &@driver.DatabaseDriver = pg
    verify_f1_filtered_entity_suite(driver)
  })
}

///|
fn build_f2_cross_entity_and_filtered_rel_schema() -> @core.Schema raise @core.SchemaError {
  let company = @core.Entity::new("Company", properties=[
    @core.Property::string("name"),
    @core.Property::boolean("isPublic"),
  ])
  let department = @core.Entity::new("Department", properties=[
    @core.Property::string("name"),
    @core.Property::int("budget"),
    @core.Property::boolean("isOperational"),
  ])
  let team = @core.Entity::new("Team", properties=[
    @core.Property::string("name"),
    @core.Property::string("teamType"),
  ])
  let employee = @core.Entity::new("Employee", properties=[
    @core.Property::string("name"),
    @core.Property::boolean("isActive"),
    @core.Property::int("level"),
  ])
  let task = @core.Entity::new("Task", properties=[
    @core.Property::string("title"),
    @core.Property::int("priority"),
  ])

  // InlineForeignKey relations (x:1 / 1:n)
  let comp_dept = @core.Relation::new(
    name=Some("CompanyDepartments"),
    source="Company",
    source_property="departments",
    target="Department",
    target_property="company",
    cardinality=@core.Cardinality::OneToMany,
  )
  let dept_team = @core.Relation::new(
    name=Some("DepartmentTeams"),
    source="Department",
    source_property="teams",
    target="Team",
    target_property="department",
    cardinality=@core.Cardinality::OneToMany,
  )
  let team_emp = @core.Relation::new(
    name=Some("TeamEmployees"),
    source="Team",
    source_property="members",
    target="Employee",
    target_property="team",
    cardinality=@core.Cardinality::OneToMany,
  )

  // JoinTable relation with attached properties
  let emp_task = @core.Relation::new(
    name=Some("EmployeeTaskRelation"),
    source="Employee",
    source_property="tasks",
    target="Task",
    target_property="assignees",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::string("role"),
      @core.Property::boolean("isActive"),
    ],
  )

  // Cross-entity FilteredEntities (2-hop & 1-hop & to-many)
  let high_budget_emps = @core.Entity::filtered(
    "HighBudgetEmployees",
    base_entity="Employee",
    match_exp=@core.BoolExp::atom(
      "team.department.budget",
      @core.MatchOp::Gt(Json::number(100.0)),
    ),
  )
  let active_tech_emps = @core.Entity::filtered(
    "ActiveTechEmployees",
    base_entity="Employee",
    match_exp=@core.BoolExp::and_(
      @core.BoolExp::atom("isActive", @core.MatchOp::Eq(Json::boolean(true))),
      @core.BoolExp::atom(
        "team.teamType",
        @core.MatchOp::Eq(Json::string("tech")),
      ),
    ),
  )
  let teams_with_active = @core.Entity::filtered(
    "TeamsWithActiveMembers",
    base_entity="Team",
    match_exp=@core.BoolExp::atom(
      "members.isActive",
      @core.MatchOp::Eq(Json::boolean(true)),
    ),
  )

  // FilteredRelations over InlineForeignKey (source.* and target.* predicates)
  let public_op_depts = @core.Relation::filtered(
    name="PublicOperationalDepartments",
    base_relation="CompanyDepartments",
    source="Company",
    source_property="activeDepartments",
    target="Department",
    target_property="activeCompany",
    cardinality=@core.Cardinality::OneToMany,
    match_exp=@core.BoolExp::and_(
      @core.BoolExp::atom(
        "source.isPublic",
        @core.MatchOp::Eq(Json::boolean(true)),
      ),
      @core.BoolExp::atom(
        "target.isOperational",
        @core.MatchOp::Eq(Json::boolean(true)),
      ),
    ),
  )
  let op_teams = @core.Relation::filtered(
    name="OperationalDeptTeams",
    base_relation="DepartmentTeams",
    source="Department",
    source_property="operationalTeams",
    target="Team",
    target_property="operationalDepartment",
    cardinality=@core.Cardinality::OneToMany,
    match_exp=@core.BoolExp::and_(
      @core.BoolExp::atom(
        "source.isOperational",
        @core.MatchOp::Eq(Json::boolean(true)),
      ),
      @core.BoolExp::atom(
        "target.teamType",
        @core.MatchOp::Eq(Json::string("tech")),
      ),
    ),
  )

  // Multi-level FilteredRelations over JoinTable (target.*, source.*, and attached rel properties)
  let high_prio_tasks = @core.Relation::filtered(
    name="HighPriorityTaskRelation",
    base_relation="EmployeeTaskRelation",
    source="Employee",
    source_property="highPriorityTasks",
    target="Task",
    target_property="highPriorityAssignees",
    cardinality=@core.Cardinality::ManyToMany,
    match_exp=@core.BoolExp::and_(
      @core.BoolExp::atom("isActive", @core.MatchOp::Eq(Json::boolean(true))),
      @core.BoolExp::atom(
        "target.priority",
        @core.MatchOp::Gt(Json::number(5.0)),
      ),
    ),
  )
  let senior_lead_high_prio = @core.Relation::filtered(
    name="SeniorLeadHighPriorityRelation",
    base_relation="HighPriorityTaskRelation",
    source="Employee",
    source_property="seniorLeadTasks",
    target="Task",
    target_property="seniorLeadAssignees",
    cardinality=@core.Cardinality::ManyToMany,
    match_exp=@core.BoolExp::and_(
      @core.BoolExp::atom("source.level", @core.MatchOp::Gte(Json::number(3.0))),
      @core.BoolExp::atom("role", @core.MatchOp::Eq(Json::string("lead"))),
    ),
  )

  @core.Schema::new(
    entities=[
      company, department, team, employee, task, high_budget_emps, active_tech_emps,
      teams_with_active,
    ],
    relations=[
      comp_dept, dept_team, team_emp, emp_task, public_op_depts, op_teams, high_prio_tasks,
      senior_lead_high_prio,
    ],
  )
}

///|
async fn verify_f2_cross_entity_and_filtered_rel_suite(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let schema = build_f2_cross_entity_and_filtered_rel_schema()
  let storage = @storage.ERStorage::new(schema, driver.dialect())
  storage.setup(driver)

  let seed_ev : Array[@storage.RecordMutationEvent] = []
  let _ = storage.create(
    driver,
    "Company",
    Map([
      ("id", @driver.SqlValue::Text("c1")),
      ("name", @driver.SqlValue::Text("Acme")),
      ("isPublic", @driver.SqlValue::Bool(true)),
    ]),
    seed_ev,
  )
  let _ = storage.create(
    driver,
    "Company",
    Map([
      ("id", @driver.SqlValue::Text("c2")),
      ("name", @driver.SqlValue::Text("Stealth")),
      ("isPublic", @driver.SqlValue::Bool(false)),
    ]),
    seed_ev,
  )
  let _ = storage.create(
    driver,
    "Department",
    Map([
      ("id", @driver.SqlValue::Text("d1")),
      ("name", @driver.SqlValue::Text("R&D")),
      ("budget", @driver.SqlValue::Int(80L)),
      ("isOperational", @driver.SqlValue::Bool(true)),
      ("company", @driver.SqlValue::Text("c1")),
    ]),
    seed_ev,
  )
  let _ = storage.create(
    driver,
    "Department",
    Map([
      ("id", @driver.SqlValue::Text("d2")),
      ("name", @driver.SqlValue::Text("Legacy")),
      ("budget", @driver.SqlValue::Int(500L)),
      ("isOperational", @driver.SqlValue::Bool(false)),
      ("company", @driver.SqlValue::Text("c1")),
    ]),
    seed_ev,
  )
  let _ = storage.create(
    driver,
    "Department",
    Map([
      ("id", @driver.SqlValue::Text("d3")),
      ("name", @driver.SqlValue::Text("PrivateLab")),
      ("budget", @driver.SqlValue::Int(300L)),
      ("isOperational", @driver.SqlValue::Bool(true)),
      ("company", @driver.SqlValue::Text("c2")),
    ]),
    seed_ev,
  )
  // Verify InlineFK FilteredRelation creation event fired for (c1, d1) only
  assert_eq(filter_events_for(seed_ev, "PublicOperationalDepartments"), [
    (@core.MutationEventKind::Create, "c1->d1"),
  ])

  let _ = storage.create(
    driver,
    "Team",
    Map([
      ("id", @driver.SqlValue::Text("t1")),
      ("name", @driver.SqlValue::Text("Core")),
      ("teamType", @driver.SqlValue::Text("tech")),
      ("department", @driver.SqlValue::Text("d1")),
    ]),
    seed_ev,
  )
  let _ = storage.create(
    driver,
    "Team",
    Map([
      ("id", @driver.SqlValue::Text("t2")),
      ("name", @driver.SqlValue::Text("Sales")),
      ("teamType", @driver.SqlValue::Text("sales")),
      ("department", @driver.SqlValue::Text("d1")),
    ]),
    seed_ev,
  )

  let ev_emp : Array[@storage.RecordMutationEvent] = []
  let _ = storage.create(
    driver,
    "Employee",
    Map([
      ("id", @driver.SqlValue::Text("e1")),
      ("name", @driver.SqlValue::Text("Ada")),
      ("isActive", @driver.SqlValue::Bool(true)),
      ("level", @driver.SqlValue::Int(4L)),
      ("team", @driver.SqlValue::Text("t1")),
    ]),
    ev_emp,
  )
  // Creating active employee in t1 enters ActiveTechEmployees AND triggers TeamsWithActiveMembers for t1!
  assert_eq(filter_events_for(ev_emp, "ActiveTechEmployees"), [
    (@core.MutationEventKind::Create, "e1"),
  ])
  assert_eq(filter_events_for(ev_emp, "TeamsWithActiveMembers"), [
    (@core.MutationEventKind::Create, "t1"),
  ])
  assert_eq(filter_events_for(ev_emp, "HighBudgetEmployees"), [])

  // 1. Cross-entity 2-hop update: Department d1 budget 80 -> 250 causes e1 to ENTER HighBudgetEmployees
  let ev_budget_up : Array[@storage.RecordMutationEvent] = []
  let _ = storage.update(
    driver,
    "Department",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("d1")),
    Map([("budget", @driver.SqlValue::Int(250L))]),
    ev_budget_up,
  )
  assert_eq(filter_events_for(ev_budget_up, "HighBudgetEmployees"), [
    (@core.MutationEventKind::Create, "e1"),
  ])
  assert_eq(rec_ids(storage.find(driver, "HighBudgetEmployees")), ["e1"])

  // Stay check on cross-entity update (250 -> 400): e1 stays member and was NOT directly updated -> no spurious event!
  let ev_budget_stay : Array[@storage.RecordMutationEvent] = []
  let _ = storage.update(
    driver,
    "Department",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("d1")),
    Map([("budget", @driver.SqlValue::Int(400L))]),
    ev_budget_stay,
  )
  assert_eq(filter_events_for(ev_budget_stay, "HighBudgetEmployees"), [])

  // Drop budget 400 -> 50 -> e1 LEAVES HighBudgetEmployees
  let ev_budget_down : Array[@storage.RecordMutationEvent] = []
  let _ = storage.update(
    driver,
    "Department",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("d1")),
    Map([("budget", @driver.SqlValue::Int(50L))]),
    ev_budget_down,
  )
  assert_eq(filter_events_for(ev_budget_down, "HighBudgetEmployees"), [
    (@core.MutationEventKind::Delete, "e1"),
  ])
  assert_eq(rec_ids(storage.find(driver, "HighBudgetEmployees")), [])

  // 2. Rebind Team t1.department d1 (budget 50) -> d2 (budget 500, isOperational false):
  //    - e1 ENTERS HighBudgetEmployees
  //    - (d1, t1) LEAVES OperationalDeptTeams (InlineFK FilteredRelation!)
  let ev_rebind : Array[@storage.RecordMutationEvent] = []
  let _ = storage.update(
    driver,
    "Team",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("t1")),
    Map([("department", @driver.SqlValue::Text("d2"))]),
    ev_rebind,
  )
  assert_eq(filter_events_for(ev_rebind, "HighBudgetEmployees"), [
    (@core.MutationEventKind::Create, "e1"),
  ])
  assert_eq(filter_events_for(ev_rebind, "OperationalDeptTeams"), [
    (@core.MutationEventKind::Delete, "d1->t1"),
  ])
  assert_eq(storage.find_relations(driver, "OperationalDeptTeams").length(), 0)

  // Rebind t1 back to d1 and check multi-level x:1 nested read parity through FilteredRelations!
  let ev_rebind_back : Array[@storage.RecordMutationEvent] = []
  let _ = storage.update(
    driver,
    "Team",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("t1")),
    Map([("department", @driver.SqlValue::Text("d1"))]),
    ev_rebind_back,
  )
  assert_eq(filter_events_for(ev_rebind_back, "HighBudgetEmployees"), [
    (@core.MutationEventKind::Delete, "e1"),
  ])
  assert_eq(filter_events_for(ev_rebind_back, "OperationalDeptTeams"), [
    (@core.MutationEventKind::Create, "d1->t1"),
  ])

  // Nested x:1 read through FilteredRelation -> FilteredRelation: Team -> operationalDepartment -> activeCompany
  let rq_op_dept = @storage.RelationQuery::new("operationalDepartment", fields=[
    "id", "name",
  ])
  let _ = rq_op_dept.add_child(
    @storage.NestedRelationQueryNode::new("activeCompany", fields=["id", "name"]),
  )
  let teams_hydrated = storage.find(
    driver,
    "Team",
    query=@storage.AttributeQuery::Tree(fields=["id", "name"], relations=[
      rq_op_dept,
    ]),
  )
  assert_eq(rec_ids(teams_hydrated), ["t1", "t2"])
  // t1 is tech in operational d1 in public c1 -> hydrated 2 hops!
  let t1_dept = teams_hydrated[0]
    .get_related_one("operationalDepartment")
    .unwrap()
  assert_eq(t1_dept.id(), Some("d1"))
  let t1_comp = t1_dept.get_nested_one("activeCompany").unwrap()
  assert_eq(t1_comp.id(), Some("c1"))
  // t2 is sales -> fails OperationalDeptTeams predicate -> None!
  assert_eq(teams_hydrated[1].get_related_one("operationalDepartment"), None)

  // Dotted path through FilteredRelation -> FilteredRelation in MatchExp
  let dotted_teams = storage.find(
    driver,
    "Team",
    match_exp=@storage.MatchExp::Eq(
      "operationalDepartment.activeCompany.name",
      @driver.SqlValue::Text("Acme"),
    ),
  )
  assert_eq(rec_ids(dotted_teams), ["t1"])

  // Flip Company c1 isPublic -> false: PublicOperationalDepartments emits Delete for c1->d1 and nested activeCompany becomes None
  let ev_comp : Array[@storage.RecordMutationEvent] = []
  let _ = storage.update(
    driver,
    "Company",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("c1")),
    Map([("isPublic", @driver.SqlValue::Bool(false))]),
    ev_comp,
  )
  assert_eq(filter_events_for(ev_comp, "PublicOperationalDepartments"), [
    (@core.MutationEventKind::Delete, "c1->d1"),
  ])
  assert_eq(
    storage.find_relations(driver, "PublicOperationalDepartments").length(),
    0,
  )
  let dotted_after = storage.find(
    driver,
    "Team",
    match_exp=@storage.MatchExp::Eq(
      "operationalDepartment.activeCompany.name",
      @driver.SqlValue::Text("Acme"),
    ),
  )
  assert_eq(dotted_after.length(), 0)

  // 3. JoinTable multi-level FilteredRelations (attached props + target.priority + source.level)
  let ev_tasks : Array[@storage.RecordMutationEvent] = []
  let _ = storage.create(
    driver,
    "Task",
    Map([
      ("id", @driver.SqlValue::Text("tk1")),
      ("title", @driver.SqlValue::Text("Incident")),
      ("priority", @driver.SqlValue::Int(9L)),
    ]),
    ev_tasks,
  )
  let _ = storage.create(
    driver,
    "Task",
    Map([
      ("id", @driver.SqlValue::Text("tk2")),
      ("title", @driver.SqlValue::Text("Chore")),
      ("priority", @driver.SqlValue::Int(2L)),
    ]),
    ev_tasks,
  )
  // Direct create_relation on FilteredRelation must fail fast
  let create_frel_err = try {
    let evs : Array[@storage.RecordMutationEvent] = []
    let _ = storage.create_relation(
      driver, "HighPriorityTaskRelation", "e1", "tk1", evs,
    )
    false
  } catch {
    @storage.StorageError::InvalidRecord(_) => true
    _ => false
  }
  assert_true(create_frel_err)

  let ev_link1 : Array[@storage.RecordMutationEvent] = []
  let link1 = storage.create_relation(
    driver,
    "EmployeeTaskRelation",
    "e1",
    "tk1",
    ev_link1,
    properties=Map([
      ("role", @driver.SqlValue::Text("member")),
      ("isActive", @driver.SqlValue::Bool(true)),
    ]),
  )
  let link1_id = link1.id().unwrap()
  assert_eq(filter_events_for(ev_link1, "HighPriorityTaskRelation"), [
    (@core.MutationEventKind::Create, link1_id),
  ])
  assert_eq(filter_events_for(ev_link1, "SeniorLeadHighPriorityRelation"), [])

  // Update attached relation property role: member -> lead
  // HighPriorityTaskRelation stays (emits Update), SeniorLeadHighPriorityRelation enters (emits Create)!
  let ev_link_upd : Array[@storage.RecordMutationEvent] = []
  let _ = storage.update_relation_by_id(
    driver,
    "EmployeeTaskRelation",
    link1_id,
    Map([("role", @driver.SqlValue::Text("lead"))]),
    ev_link_upd,
  )
  assert_eq(filter_events_for(ev_link_upd, "HighPriorityTaskRelation"), [
    (@core.MutationEventKind::Update, link1_id),
  ])
  assert_eq(filter_events_for(ev_link_upd, "SeniorLeadHighPriorityRelation"), [
    (@core.MutationEventKind::Create, link1_id),
  ])

  // Query via find_relations, RelationMatch, and AttributeQuery::Tree through FilteredRelation
  assert_eq(
    rec_ids(storage.find_relations(driver, "SeniorLeadHighPriorityRelation")),
    [link1_id],
  )
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Employee",
        match_exp=@storage.MatchExp::RelationMatch(
          "seniorLeadTasks",
          @storage.MatchExp::Eq("title", @driver.SqlValue::Text("Incident")),
        ),
      ),
    ),
    ["e1"],
  )
  let emp_hydrated = storage.find(
    driver,
    "Employee",
    query=@storage.AttributeQuery::Tree(fields=["id", "name"], relations=[
      @storage.RelationQuery::new("seniorLeadTasks", fields=["id", "title"]),
    ]),
  )
  assert_eq(
    emp_hydrated[0].get_related_many("seniorLeadTasks").unwrap().length(),
    1,
  )

  // Update endpoint entity source.level (4 -> 2): link1 LEAVES SeniorLeadHighPriorityRelation, stays in HighPriorityTaskRelation!
  let ev_lvl : Array[@storage.RecordMutationEvent] = []
  let _ = storage.update(
    driver,
    "Employee",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("e1")),
    Map([("level", @driver.SqlValue::Int(2L))]),
    ev_lvl,
  )
  assert_eq(filter_events_for(ev_lvl, "SeniorLeadHighPriorityRelation"), [
    (@core.MutationEventKind::Delete, link1_id),
  ])
  assert_eq(filter_events_for(ev_lvl, "HighPriorityTaskRelation"), [])
  assert_eq(
    storage.find_relations(driver, "SeniorLeadHighPriorityRelation").length(),
    0,
  )
  assert_eq(
    rec_ids(storage.find_relations(driver, "HighPriorityTaskRelation")),
    [link1_id],
  )

  // Update endpoint entity target.priority (9 -> 3): link1 LEAVES HighPriorityTaskRelation!
  let ev_prio : Array[@storage.RecordMutationEvent] = []
  let _ = storage.update(
    driver,
    "Task",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("tk1")),
    Map([("priority", @driver.SqlValue::Int(3L))]),
    ev_prio,
  )
  assert_eq(filter_events_for(ev_prio, "HighPriorityTaskRelation"), [
    (@core.MutationEventKind::Delete, link1_id),
  ])
  assert_eq(
    storage.find_relations(driver, "HighPriorityTaskRelation").length(),
    0,
  )

  // Restore priority 3 -> 8 & level 2 -> 5 -> re-enters both FilteredRelations, then delete Task tk1 -> emits Delete for both!
  let ev_restore : Array[@storage.RecordMutationEvent] = []
  let _ = storage.update(
    driver,
    "Task",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("tk1")),
    Map([("priority", @driver.SqlValue::Int(8L))]),
    ev_restore,
  )
  let _ = storage.update(
    driver,
    "Employee",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("e1")),
    Map([("level", @driver.SqlValue::Int(5L))]),
    ev_restore,
  )
  assert_eq(filter_events_for(ev_restore, "HighPriorityTaskRelation"), [
    (@core.MutationEventKind::Create, link1_id),
  ])
  assert_eq(filter_events_for(ev_restore, "SeniorLeadHighPriorityRelation"), [
    (@core.MutationEventKind::Create, link1_id),
  ])

  let ev_del_task : Array[@storage.RecordMutationEvent] = []
  let _ = storage.delete(
    driver,
    "Task",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("tk1")),
    ev_del_task,
  )
  assert_eq(filter_events_for(ev_del_task, "HighPriorityTaskRelation"), [
    (@core.MutationEventKind::Delete, link1_id),
  ])
  assert_eq(filter_events_for(ev_del_task, "SeniorLeadHighPriorityRelation"), [
    (@core.MutationEventKind::Delete, link1_id),
  ])
  assert_eq(filter_events_for(ev_del_task, "EmployeeTaskRelation"), [
    (@core.MutationEventKind::Delete, link1_id),
  ])
}

///|
async test "[Q03-C2-F2] Cross-entity FilteredEntity & FilteredRelation rewrite, nested reads, and diff events on SQLite" {
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  verify_f2_cross_entity_and_filtered_rel_suite(driver)
  driver.close()
}

///|
async test "[Q03-C2-F2] Cross-entity FilteredEntity & FilteredRelation rewrite, nested reads, and diff events on PostgreSQL" {
  @driver.with_isolated_pg_db("q03_c2_f2", async fn(pg) {
    let driver : &@driver.DatabaseDriver = pg
    verify_f2_cross_entity_and_filtered_rel_suite(driver)
  })
}
