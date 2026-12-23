///|
fn build_relation_matrix_schema() -> @core.Schema raise @core.SchemaError {
  let person = @core.Entity::new("Person", properties=[
    @core.Property::string("name"),
  ])
  let passport = @core.Entity::new("Passport", properties=[
    @core.Property::string("code"),
  ])
  let secret_note = @core.Entity::new("SecretNote", properties=[
    @core.Property::string("text"),
  ])
  let locker = @core.Entity::new("Locker", properties=[
    @core.Property::string("label"),
  ])
  let dept = @core.Entity::new("Dept", properties=[
    @core.Property::string("title"),
  ])
  let project = @core.Entity::new("Project", properties=[
    @core.Property::string("title"),
  ])
  let task = @core.Entity::new("Task", properties=[
    @core.Property::string("title"),
  ])
  let label = @core.Entity::new("Label", properties=[
    @core.Property::string("name"),
  ])
  let node = @core.Entity::new("Node", properties=[@core.Property::int("seq")])

  // 1:1 peer (inline FK)
  let person_passport = @core.Relation::new(
    name=Some("PersonPassport"),
    source="Person",
    source_property="passport",
    target="Passport",
    target_property="holder",
    cardinality=@core.Cardinality::OneToOne,
  )
  // 1:1 reliance (inline FK)
  let person_secret = @core.Relation::new(
    name=Some("PersonSecret"),
    source="Person",
    source_property="secret",
    target="SecretNote",
    target_property="owner",
    cardinality=@core.Cardinality::OneToOne,
    is_target_reliance=true,
  )
  // 1:1 with attached properties (JoinTable with exclusive unique indexes on both sides)
  let person_locker = @core.Relation::new(
    name=Some("PersonLocker"),
    source="Person",
    source_property="locker",
    target="Locker",
    target_property="assignee",
    cardinality=@core.Cardinality::OneToOne,
    properties=[
      @core.Property::string(
        "pin",
        default_value=Some(
          @core.DefaultValueSpec::Literal(Json::string("0000")),
        ),
      ),
    ],
  )
  // 1:n peer (inline FK)
  let dept_projects = @core.Relation::new(
    name=Some("DeptProjects"),
    source="Dept",
    source_property="projects",
    target="Project",
    target_property="dept",
    cardinality=@core.Cardinality::OneToMany,
  )
  // 1:n with attached properties (JoinTable with unique index on target_id)
  let project_tasks = @core.Relation::new(
    name=Some("ProjectTasks"),
    source="Project",
    source_property="tasks",
    target="Task",
    target_property="project",
    cardinality=@core.Cardinality::OneToMany,
    properties=[@core.Property::int("priority", nullable=true)],
  )
  // n:1 with attached properties (JoinTable with unique index on source_id)
  let task_lead = @core.Relation::new(
    name=Some("TaskLead"),
    source="Task",
    source_property="lead",
    target="Person",
    target_property="led_tasks",
    cardinality=@core.Cardinality::ManyToOne,
    properties=[@core.Property::string("role", nullable=true)],
  )
  // n:n with attached properties (JoinTable)
  let task_labels = @core.Relation::new(
    name=Some("TaskLabels"),
    source="Task",
    source_property="labels",
    target="Label",
    target_property="tasks",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[@core.Property::int("weight", nullable=true)],
  )
  // Self-referencing n:1 (inline FK)
  let person_mentor = @core.Relation::new(
    name=Some("PersonMentor"),
    source="Person",
    source_property="mentor",
    target="Person",
    target_property="mentees",
    cardinality=@core.Cardinality::ManyToOne,
  )
  // Self-referencing 1:1 (inline FK)
  let node_next = @core.Relation::new(
    name=Some("NodeNext"),
    source="Node",
    source_property="next",
    target="Node",
    target_property="prev",
    cardinality=@core.Cardinality::OneToOne,
  )
  // Self-symmetric n:n with attached properties (JoinTable + symmetric expression unique index)
  let person_friends = @core.Relation::new(
    name=Some("PersonFriends"),
    source="Person",
    source_property="friends",
    target="Person",
    target_property="friends",
    cardinality=@core.Cardinality::ManyToMany,
    is_symmetric=true,
    properties=[@core.Property::int("since", nullable=true)],
  )

  @core.Schema::new(
    entities=[
      person, passport, secret_note, locker, dept, project, task, label, node,
    ],
    relations=[
      person_passport, person_secret, person_locker, dept_projects, project_tasks,
      task_lead, task_labels, person_mentor, node_next, person_friends,
    ],
  )
}

///|
async fn verify_complete_relation_matrix(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let schema = build_relation_matrix_schema()
  let storage = @storage.ERStorage::new(schema, driver.dialect())
  storage.setup(driver)

  // 1. Verify EntityToTableMap layouts and is_target_reliance flags
  let r_pass = storage
    .table_map(@kernel.Cap::mint())
    .get_relation("PersonPassport")
    .unwrap()
  assert_false(r_pass.is_target_reliance)
  assert_true(r_pass.layout is @storage.RelationLayout::InlineForeignKey(..))

  let r_sec = storage
    .table_map(@kernel.Cap::mint())
    .get_relation("PersonSecret")
    .unwrap()
  assert_true(r_sec.is_target_reliance)
  assert_true(r_sec.layout is @storage.RelationLayout::InlineForeignKey(..))

  let r_lock = storage
    .table_map(@kernel.Cap::mint())
    .get_relation("PersonLocker")
    .unwrap()
  assert_true(r_lock.layout is @storage.RelationLayout::JoinTable(..))
  assert_true(r_lock.column_by_property.contains("pin"))

  let r_pt = storage
    .table_map(@kernel.Cap::mint())
    .get_relation("ProjectTasks")
    .unwrap()
  assert_true(r_pt.layout is @storage.RelationLayout::JoinTable(..))

  let r_tl = storage
    .table_map(@kernel.Cap::mint())
    .get_relation("TaskLead")
    .unwrap()
  assert_true(r_tl.layout is @storage.RelationLayout::JoinTable(..))

  let events : Array[@storage.RecordMutationEvent] = []
  let p1 = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Person",
    Map([
      ("id", @driver.SqlValue::Text("p1")),
      ("name", @driver.SqlValue::Text("Alice")),
    ]),
    events,
  )
  let p2 = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Person",
    Map([
      ("id", @driver.SqlValue::Text("p2")),
      ("name", @driver.SqlValue::Text("Bob")),
    ]),
    events,
  )
  let p3 = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Person",
    Map([
      ("id", @driver.SqlValue::Text("p3")),
      ("name", @driver.SqlValue::Text("Carol")),
    ]),
    events,
  )
  let _ = (p1, p2, p3)
  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Passport",
    Map([
      ("id", @driver.SqlValue::Text("pp1")),
      ("code", @driver.SqlValue::Text("US-1")),
    ]),
    events,
  )
  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Locker",
    Map([
      ("id", @driver.SqlValue::Text("lk1")),
      ("label", @driver.SqlValue::Text("L1")),
    ]),
    events,
  )
  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Locker",
    Map([
      ("id", @driver.SqlValue::Text("lk2")),
      ("label", @driver.SqlValue::Text("L2")),
    ]),
    events,
  )
  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Dept",
    Map([
      ("id", @driver.SqlValue::Text("d1")),
      ("title", @driver.SqlValue::Text("Eng")),
    ]),
    events,
  )
  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Project",
    Map([
      ("id", @driver.SqlValue::Text("pr1")),
      ("title", @driver.SqlValue::Text("Axiom")),
    ]),
    events,
  )
  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Project",
    Map([
      ("id", @driver.SqlValue::Text("pr2")),
      ("title", @driver.SqlValue::Text("Delta")),
    ]),
    events,
  )
  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Task",
    Map([
      ("id", @driver.SqlValue::Text("tk1")),
      ("title", @driver.SqlValue::Text("T1")),
    ]),
    events,
  )
  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Task",
    Map([
      ("id", @driver.SqlValue::Text("tk2")),
      ("title", @driver.SqlValue::Text("T2")),
    ]),
    events,
  )
  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Label",
    Map([
      ("id", @driver.SqlValue::Text("lb1")),
      ("name", @driver.SqlValue::Text("bug")),
    ]),
    events,
  )

  // 2. 1:1 peer inline FK exclusivity
  let _ = storage.create_relation(
    @kernel.Cap::mint(),
    driver,
    "PersonPassport",
    "p1",
    "pp1",
    events,
  )
  let mut saw_1to1_inline_dup = false
  try {
    let _ = storage.create_relation(
      @kernel.Cap::mint(),
      driver,
      "PersonPassport",
      "p2",
      "pp1",
      events,
    )
  } catch {
    @storage.StorageError::Driver(@driver.DriverError::UniqueViolation(..)) =>
      saw_1to1_inline_dup = true
    _ => ()
  }
  assert_true(saw_1to1_inline_dup)

  // 3. 1:1 with attached properties (JoinTable): both source_id and target_id exclusive
  let lock_link = storage.create_relation(
    @kernel.Cap::mint(),
    driver,
    "PersonLocker",
    "p1",
    "lk1",
    events,
    properties=Map([("pin", @driver.SqlValue::Text("9876"))]),
  )
  assert_eq(lock_link.get("pin"), Some(@driver.SqlValue::Text("9876")))
  // Source exclusive violation (p1 -> lk2)
  let mut saw_1to1_jt_src_dup = false
  try {
    let _ = storage.create_relation(
      @kernel.Cap::mint(),
      driver,
      "PersonLocker",
      "p1",
      "lk2",
      events,
    )
  } catch {
    @storage.StorageError::Driver(@driver.DriverError::UniqueViolation(..)) =>
      saw_1to1_jt_src_dup = true
    _ => ()
  }
  assert_true(saw_1to1_jt_src_dup)
  // Target exclusive violation (p2 -> lk1)
  let mut saw_1to1_jt_tgt_dup = false
  try {
    let _ = storage.create_relation(
      @kernel.Cap::mint(),
      driver,
      "PersonLocker",
      "p2",
      "lk1",
      events,
    )
  } catch {
    @storage.StorageError::Driver(@driver.DriverError::UniqueViolation(..)) =>
      saw_1to1_jt_tgt_dup = true
    _ => ()
  }
  assert_true(saw_1to1_jt_tgt_dup)

  // Verify 1:1 JoinTable hydrates as HydratedRelation::One on BOTH sides
  let hydrated_persons = storage.find(
    driver,
    "Person",
    match_exp=@storage.MatchExp::Eq("id", @driver.SqlValue::Text("p1")),
    query=@storage.AttributeQuery::Tree(fields=["id", "name"], relations=[
      @storage.RelationQuery::new("locker", fields=["id", "label"]),
    ]),
  )
  assert_eq(hydrated_persons.length(), 1)
  assert_eq(
    hydrated_persons[0].get_related_one("locker").bind(fn(r) { r.id() }),
    Some("lk1"),
  )
  let hydrated_lockers = storage.find(
    driver,
    "Locker",
    match_exp=@storage.MatchExp::Eq("id", @driver.SqlValue::Text("lk1")),
    query=@storage.AttributeQuery::Tree(fields=["id", "label"], relations=[
      @storage.RelationQuery::new("assignee", fields=["id", "name"]),
    ]),
  )
  assert_eq(
    hydrated_lockers[0].get_related_one("assignee").bind(fn(r) { r.id() }),
    Some("p1"),
  )

  // 4. 1:n peer inline FK & 1:n with attached properties (JoinTable, target exclusive)
  let _ = storage.create_relation(
    @kernel.Cap::mint(),
    driver,
    "DeptProjects",
    "d1",
    "pr1",
    events,
  )
  let _ = storage.create_relation(
    @kernel.Cap::mint(),
    driver,
    "DeptProjects",
    "d1",
    "pr2",
    events,
  )
  let dept_with_proj = storage
    .find_one(
      driver,
      "Dept",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("d1")),
      query=@storage.AttributeQuery::Tree(fields=["id"], relations=[
        @storage.RelationQuery::new("projects", fields=["id", "title"]),
      ]),
    )
    .unwrap()
  assert_eq(dept_with_proj.get_related_many("projects").unwrap().length(), 2)

  let _ = storage.create_relation(
    @kernel.Cap::mint(),
    driver,
    "ProjectTasks",
    "pr1",
    "tk1",
    events,
    properties=Map([("priority", @driver.SqlValue::Int(1L))]),
  )
  let _ = storage.create_relation(
    @kernel.Cap::mint(),
    driver,
    "ProjectTasks",
    "pr1",
    "tk2",
    events,
    properties=Map([("priority", @driver.SqlValue::Int(2L))]),
  )
  // Target exclusive violation: tk1 already belongs to pr1
  let mut saw_1ton_jt_tgt_dup = false
  try {
    let _ = storage.create_relation(
      @kernel.Cap::mint(),
      driver,
      "ProjectTasks",
      "pr2",
      "tk1",
      events,
    )
  } catch {
    @storage.StorageError::Driver(@driver.DriverError::UniqueViolation(..)) =>
      saw_1ton_jt_tgt_dup = true
    _ => ()
  }
  assert_true(saw_1ton_jt_tgt_dup)
  // Verify 1:n JoinTable hydrates as Many on source side and One on target side
  let pr1_tree = storage
    .find_one(
      driver,
      "Project",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("pr1")),
      query=@storage.AttributeQuery::Tree(fields=["id"], relations=[
        @storage.RelationQuery::new("tasks", fields=["id"]),
      ]),
    )
    .unwrap()
  assert_eq(pr1_tree.get_related_many("tasks").unwrap().length(), 2)
  let tk1_tree = storage
    .find_one(
      driver,
      "Task",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("tk1")),
      query=@storage.AttributeQuery::Tree(fields=["id"], relations=[
        @storage.RelationQuery::new("project", fields=["id"]),
      ]),
    )
    .unwrap()
  assert_eq(
    tk1_tree.get_related_one("project").bind(fn(r) { r.id() }),
    Some("pr1"),
  )

  // 5. n:1 with attached properties (JoinTable, source exclusive)
  let _ = storage.create_relation(
    @kernel.Cap::mint(),
    driver,
    "TaskLead",
    "tk1",
    "p1",
    events,
    properties=Map([("role", @driver.SqlValue::Text("owner"))]),
  )
  let _ = storage.create_relation(
    @kernel.Cap::mint(),
    driver,
    "TaskLead",
    "tk2",
    "p1",
    events,
    properties=Map([("role", @driver.SqlValue::Text("reviewer"))]),
  )
  // Source exclusive violation: tk1 already has lead p1
  let mut saw_nto1_jt_src_dup = false
  try {
    let _ = storage.create_relation(
      @kernel.Cap::mint(),
      driver,
      "TaskLead",
      "tk1",
      "p2",
      events,
    )
  } catch {
    @storage.StorageError::Driver(@driver.DriverError::UniqueViolation(..)) =>
      saw_nto1_jt_src_dup = true
    _ => ()
  }
  assert_true(saw_nto1_jt_src_dup)
  // Verify n:1 JoinTable hydrates as One on source side and Many on target side
  let tk1_lead = storage
    .find_one(
      driver,
      "Task",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("tk1")),
      query=@storage.AttributeQuery::Tree(fields=["id"], relations=[
        @storage.RelationQuery::new("lead", fields=["id", "name"]),
      ]),
    )
    .unwrap()
  assert_eq(tk1_lead.get_related_one("lead").bind(fn(r) { r.id() }), Some("p1"))
  let p1_led = storage
    .find_one(
      driver,
      "Person",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("p1")),
      query=@storage.AttributeQuery::Tree(fields=["id"], relations=[
        @storage.RelationQuery::new("led_tasks", fields=["id"]),
      ]),
    )
    .unwrap()
  assert_eq(p1_led.get_related_many("led_tasks").unwrap().length(), 2)

  // 6. n:n with attached properties
  let _ = storage.create_relation(
    @kernel.Cap::mint(),
    driver,
    "TaskLabels",
    "tk1",
    "lb1",
    events,
    properties=Map([("weight", @driver.SqlValue::Int(10L))]),
  )
  let _ = storage.create_relation(
    @kernel.Cap::mint(),
    driver,
    "TaskLabels",
    "tk2",
    "lb1",
    events,
    properties=Map([("weight", @driver.SqlValue::Int(20L))]),
  )
  assert_eq(
    storage.find_relations(driver, "TaskLabels", target_id=Some("lb1")).length(),
    2,
  )

  // 7. Self-referencing n:1 and 1:1
  let _ = storage.create_relation(
    @kernel.Cap::mint(),
    driver,
    "PersonMentor",
    "p2",
    "p1",
    events,
  )
  let _ = storage.create_relation(
    @kernel.Cap::mint(),
    driver,
    "PersonMentor",
    "p3",
    "p1",
    events,
  )
  let p1_mentees = storage
    .find_one(
      driver,
      "Person",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("p1")),
      query=@storage.AttributeQuery::Tree(fields=["id"], relations=[
        @storage.RelationQuery::new("mentees", fields=["id"]),
      ]),
    )
    .unwrap()
  assert_eq(p1_mentees.get_related_many("mentees").unwrap().length(), 2)

  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Node",
    Map([
      ("id", @driver.SqlValue::Text("n1")),
      ("seq", @driver.SqlValue::Int(1L)),
    ]),
    events,
  )
  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Node",
    Map([
      ("id", @driver.SqlValue::Text("n2")),
      ("seq", @driver.SqlValue::Int(2L)),
    ]),
    events,
  )
  let _ = storage.create_relation(
    @kernel.Cap::mint(),
    driver,
    "NodeNext",
    "n1",
    "n2",
    events,
  )
  let n2_prev = storage
    .find_one(
      driver,
      "Node",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("n2")),
      query=@storage.AttributeQuery::Tree(fields=["id"], relations=[
        @storage.RelationQuery::new("prev", fields=["id"]),
      ]),
    )
    .unwrap()
  assert_eq(n2_prev.get_related_one("prev").bind(fn(r) { r.id() }), Some("n1"))

  // 8. Self-symmetric relation: reverse-edge dedup + bidirectional query/match/hydrate/delete
  let friend_link = storage.create_relation(
    @kernel.Cap::mint(),
    driver,
    "PersonFriends",
    "p1",
    "p2",
    events,
    properties=Map([("since", @driver.SqlValue::Int(2024L))]),
  )
  assert_eq(friend_link.get("since"), Some(@driver.SqlValue::Int(2024L)))

  // Forward duplicate rejected
  let mut saw_sym_fwd_dup = false
  try {
    let _ = storage.create_relation(
      @kernel.Cap::mint(),
      driver,
      "PersonFriends",
      "p1",
      "p2",
      events,
    )
  } catch {
    @storage.StorageError::Driver(@driver.DriverError::UniqueViolation(..)) =>
      saw_sym_fwd_dup = true
    _ => ()
  }
  assert_true(saw_sym_fwd_dup)

  // Reverse duplicate (p2, p1) rejected!
  let mut saw_sym_rev_dup = false
  try {
    let _ = storage.create_relation(
      @kernel.Cap::mint(),
      driver,
      "PersonFriends",
      "p2",
      "p1",
      events,
    )
  } catch {
    @storage.StorageError::Driver(@driver.DriverError::UniqueViolation(..)) =>
      saw_sym_rev_dup = true
    _ => ()
  }
  assert_true(saw_sym_rev_dup)

  // Bidirectional find_relations parity
  let by_src_p1 = storage.find_relations(
    driver,
    "PersonFriends",
    source_id=Some("p1"),
  )
  let by_src_p2 = storage.find_relations(
    driver,
    "PersonFriends",
    source_id=Some("p2"),
  )
  let by_tgt_p1 = storage.find_relations(
    driver,
    "PersonFriends",
    target_id=Some("p1"),
  )
  let by_tgt_p2 = storage.find_relations(
    driver,
    "PersonFriends",
    target_id=Some("p2"),
  )
  let by_pair_fwd = storage.find_relations(
    driver,
    "PersonFriends",
    source_id=Some("p1"),
    target_id=Some("p2"),
  )
  let by_pair_rev = storage.find_relations(
    driver,
    "PersonFriends",
    source_id=Some("p2"),
    target_id=Some("p1"),
  )
  assert_eq(by_src_p1.length(), 1)
  assert_eq(by_src_p2.length(), 1)
  assert_eq(by_tgt_p1.length(), 1)
  assert_eq(by_tgt_p2.length(), 1)
  assert_eq(by_pair_fwd.length(), 1)
  assert_eq(by_pair_rev.length(), 1)
  assert_eq(by_pair_rev[0].id(), friend_link.id())
  assert_eq(by_pair_rev[0].get("since"), Some(@driver.SqlValue::Int(2024L)))

  // Bidirectional RelationMatch & hydration
  let friends_of_bob = storage.find(
    driver,
    "Person",
    match_exp=@storage.MatchExp::RelationMatch(
      "friends",
      @storage.MatchExp::Eq("name", @driver.SqlValue::Text("Bob")),
    ),
    query=@storage.AttributeQuery::Tree(fields=["id", "name"], relations=[
      @storage.RelationQuery::new("friends", fields=["id", "name"]),
    ]),
  )
  assert_eq(friends_of_bob.length(), 1)
  assert_eq(friends_of_bob[0].id(), Some("p1"))
  assert_eq(
    friends_of_bob[0].get_related_many("friends").unwrap()[0].id(),
    Some("p2"),
  )

  let friends_of_alice = storage.find(
    driver,
    "Person",
    match_exp=@storage.MatchExp::RelationMatch(
      "friends",
      @storage.MatchExp::Eq("name", @driver.SqlValue::Text("Alice")),
    ),
    query=@storage.AttributeQuery::Tree(fields=["id", "name"], relations=[
      @storage.RelationQuery::new("friends", fields=["id", "name"]),
    ]),
  )
  assert_eq(friends_of_alice.length(), 1)
  assert_eq(friends_of_alice[0].id(), Some("p2"))
  assert_eq(
    friends_of_alice[0].get_related_many("friends").unwrap()[0].id(),
    Some("p1"),
  )

  // Bidirectional delete_relation using reverse order (p2, p1)
  let ev_before_sym_del = events.length()
  let deleted_sym = storage.delete_relation(
    @kernel.Cap::mint(),
    driver,
    "PersonFriends",
    "p2",
    "p1",
    events,
  )
  assert_eq(deleted_sym.length(), 1)
  assert_eq(deleted_sym[0].id(), friend_link.id())
  assert_eq(events.length(), ev_before_sym_del + 1)
  assert_eq(events[ev_before_sym_del].kind, @core.MutationEventKind::Delete)
  assert_eq(events[ev_before_sym_del].record_name, "PersonFriends")
  assert_eq(storage.find_relations(driver, "PersonFriends").length(), 0)
}

///|
async test "SQLite complete relation matrix, exclusivity, self-ref, and symmetric bidirectional parity" {
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  verify_complete_relation_matrix(driver)
  driver.close()
}

///|
async test "PostgreSQL complete relation matrix, exclusivity, self-ref, and symmetric bidirectional parity" {
  @driver.with_isolated_pg_db("q03_c1_r1", async fn(pg) {
    let driver : &@driver.DatabaseDriver = pg
    verify_complete_relation_matrix(driver)
  })
}

///|
fn build_nested_cascade_schema() -> @core.Schema raise @core.SchemaError {
  let root = @core.Entity::new("Root", properties=[
    @core.Property::string("name"),
  ])
  let mid = @core.Entity::new("Mid", properties=[@core.Property::string("name")])
  let leaf = @core.Entity::new("Leaf", properties=[
    @core.Property::string("name"),
  ])
  let sub_leaf = @core.Entity::new("SubLeaf", properties=[
    @core.Property::string("name"),
  ])
  let tag = @core.Entity::new("Tag", properties=[
    @core.Property::string("label"),
  ])
  let watcher = @core.Entity::new("Watcher", properties=[
    @core.Property::string("name"),
  ])
  let mcyc_a = @core.Entity::new("MCycA", properties=[
    @core.Property::string("name"),
  ])
  let mcyc_b = @core.Entity::new("MCycB", properties=[
    @core.Property::string("name"),
  ])
  let ocyc_a = @core.Entity::new("OCycA", properties=[
    @core.Property::string("name"),
  ])
  let ocyc_b = @core.Entity::new("OCycB", properties=[
    @core.Property::string("name"),
  ])
  let chain = @core.Entity::new("ChainNode", properties=[
    @core.Property::int("idx"),
  ])
  let user = @core.Entity::new("User", properties=[
    @core.Property::string("name"),
  ])
  let profile = @core.Entity::new("Profile", properties=[
    @core.Property::string("bio"),
  ])
  let badge = @core.Entity::new("Badge", properties=[
    @core.Property::string("code"),
  ])

  // Multi-hop mixed reliance chain: Root -(1:n inline)-> Mid -(1:1 JoinTable w/ props)-> Leaf -(1:n inline)-> SubLeaf
  let root_mids = @core.Relation::new(
    name=Some("RootMids"),
    source="Root",
    source_property="mids",
    target="Mid",
    target_property="root",
    cardinality=@core.Cardinality::OneToMany,
    is_target_reliance=true,
  )
  let mid_leaf = @core.Relation::new(
    name=Some("MidLeaf"),
    source="Mid",
    source_property="leaf",
    target="Leaf",
    target_property="mid",
    cardinality=@core.Cardinality::OneToOne,
    is_target_reliance=true,
    properties=[
      @core.Property::string("kind", nullable=true),
      @core.Property::int("rank", nullable=true),
    ],
    constraints=[
      @core.UniqueConstraint::new(
        "uq_mid_leaf_rank",
        ["rank"],
        violation_code=Some("DUP_RANK"),
      ),
    ],
  )
  let leaf_subs = @core.Relation::new(
    name=Some("LeafSubs"),
    source="Leaf",
    source_property="subs",
    target="SubLeaf",
    target_property="leaf",
    cardinality=@core.Cardinality::OneToMany,
    is_target_reliance=true,
  )
  // Surviving non-reliance links to mid & leaf
  let leaf_tags = @core.Relation::new(
    name=Some("LeafTags"),
    source="Leaf",
    source_property="tags",
    target="Tag",
    target_property="leaves",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[@core.Property::int("weight", nullable=true)],
  )
  let watcher_mid = @core.Relation::new(
    name=Some("WatcherMid"),
    source="Watcher",
    source_property="watched_mid",
    target="Mid",
    target_property="watchers",
    cardinality=@core.Cardinality::ManyToOne,
  )
  // 1:n mutual reliance cycle: MCycA <-> MCycB
  let mcyc_ab = @core.Relation::new(
    name=Some("MCycAB"),
    source="MCycA",
    source_property="bs",
    target="MCycB",
    target_property="a_owner",
    cardinality=@core.Cardinality::OneToMany,
    is_target_reliance=true,
  )
  let mcyc_ba = @core.Relation::new(
    name=Some("MCycBA"),
    source="MCycB",
    source_property="as_rel",
    target="MCycA",
    target_property="b_owner",
    cardinality=@core.Cardinality::OneToMany,
    is_target_reliance=true,
  )
  // 1:1 mutual reliance cycle: OCycA <-> OCycB
  let ocyc_ab = @core.Relation::new(
    name=Some("OCycAB"),
    source="OCycA",
    source_property="b",
    target="OCycB",
    target_property="a_owner",
    cardinality=@core.Cardinality::OneToOne,
    is_target_reliance=true,
  )
  let ocyc_ba = @core.Relation::new(
    name=Some("OCycBA"),
    source="OCycB",
    source_property="a",
    target="OCycA",
    target_property="b_owner",
    cardinality=@core.Cardinality::OneToOne,
    is_target_reliance=true,
  )
  // Deep self-reliance chain: ChainNode.next -> ChainNode.prev (1:1 reliance)
  let chain_next = @core.Relation::new(
    name=Some("ChainNext"),
    source="ChainNode",
    source_property="next",
    target="ChainNode",
    target_property="prev",
    cardinality=@core.Cardinality::OneToOne,
    is_target_reliance=true,
  )
  // Rebind relations: 1:1 inline FK (Profile.owner -> User.profile) and 1:1 JoinTable w/ props (User.badge -> Badge.holder)
  let profile_owner = @core.Relation::new(
    name=Some("ProfileOwner"),
    source="Profile",
    source_property="owner",
    target="User",
    target_property="profile",
    cardinality=@core.Cardinality::OneToOne,
  )
  let user_badge = @core.Relation::new(
    name=Some("UserBadge"),
    source="User",
    source_property="badge",
    target="Badge",
    target_property="holder",
    cardinality=@core.Cardinality::OneToOne,
    properties=[@core.Property::string("note", nullable=true)],
  )
  let user_friends = @core.Relation::new(
    name=Some("UserFriends"),
    source="User",
    source_property="friends",
    target="User",
    target_property="friends",
    cardinality=@core.Cardinality::ManyToMany,
    is_symmetric=true,
    properties=[@core.Property::int("closeness", nullable=true)],
  )

  @core.Schema::new(
    entities=[
      root, mid, leaf, sub_leaf, tag, watcher, mcyc_a, mcyc_b, ocyc_a, ocyc_b, chain,
      user, profile, badge,
    ],
    relations=[
      root_mids, mid_leaf, leaf_subs, leaf_tags, watcher_mid, mcyc_ab, mcyc_ba, ocyc_ab,
      ocyc_ba, chain_next, profile_owner, user_badge, user_friends,
    ],
  )
}

///|
async fn verify_relation_props_nested_cascade_and_failfast(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let schema = build_nested_cascade_schema()
  let storage = @storage.ERStorage::new(schema, driver.dialect())
  storage.setup(driver)
  let events : Array[@storage.RecordMutationEvent] = []

  // --- A. Nested creation (3 levels deep across InlineFK + JoinTable with props) ---
  let tag1 = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Tag",
    Map([
      ("id", @driver.SqlValue::Text("tag1")),
      ("label", @driver.SqlValue::Text("keep")),
    ]),
    events,
  )
  let tag1_id = tag1.id().unwrap()

  let write_tree = @storage.WriteWithRelations::new(
    fields=Map([
      ("id", @driver.SqlValue::Text("r1")),
      ("name", @driver.SqlValue::Text("Root1")),
    ]),
  )
  let sub1_idx = write_tree.add_nested(
    @storage.NestedWriteNode::new(
      fields=Map([
        ("id", @driver.SqlValue::Text("s1")),
        ("name", @driver.SqlValue::Text("Sub1")),
      ]),
    ),
  )
  let sub2_idx = write_tree.add_nested(
    @storage.NestedWriteNode::new(
      fields=Map([
        ("id", @driver.SqlValue::Text("s2")),
        ("name", @driver.SqlValue::Text("Sub2")),
      ]),
    ),
  )
  let leaf_idx = write_tree.add_nested(
    @storage.NestedWriteNode::new(
      fields=Map([
        ("id", @driver.SqlValue::Text("l1")),
        ("name", @driver.SqlValue::Text("Leaf1")),
      ]),
      relations=Map([
        (
          "subs",
          @storage.RelationWriteOp::create_nested_many([
            (sub1_idx, Map([])),
            (sub2_idx, Map([])),
          ]),
        ),
        (
          "tags",
          @storage.RelationWriteOp::link_many_with_props([
            (tag1_id, Map([("weight", @driver.SqlValue::Int(7L))])),
          ]),
        ),
      ]),
    ),
  )
  let mid_idx = write_tree.add_nested(
    @storage.NestedWriteNode::new(
      fields=Map([
        ("id", @driver.SqlValue::Text("m1")),
        ("name", @driver.SqlValue::Text("Mid1")),
      ]),
      relations=Map([
        (
          "leaf",
          @storage.RelationWriteOp::create_nested(
            leaf_idx,
            properties=Map([
              ("kind", @driver.SqlValue::Text("primary")),
              ("rank", @driver.SqlValue::Int(1L)),
            ]),
          ),
        ),
      ]),
    ),
  )
  write_tree.relations.set(
    "mids",
    @storage.RelationWriteOp::create_nested_many([(mid_idx, Map([]))]),
  )
  let root_rec = storage.create_with_relations(
    @kernel.Cap::mint(),
    driver,
    "Root",
    write_tree,
    events,
  )
  assert_eq(root_rec.id(), Some("r1"))
  assert_eq(storage.find(driver, "Mid").length(), 1)
  assert_eq(storage.find(driver, "Leaf").length(), 1)
  assert_eq(storage.find(driver, "SubLeaf").length(), 2)

  // --- B. Relation attached properties read & update (by id and by MatchExp) + unique constraint ---
  let ml_links = storage.find_relations(driver, "MidLeaf", source_id=Some("m1"))
  assert_eq(ml_links.length(), 1)
  let ml_id = ml_links[0].id().unwrap()
  let found_by_id = storage
    .find_relation_by_id(driver, "MidLeaf", ml_id)
    .unwrap()
  assert_eq(found_by_id.get("kind"), Some(@driver.SqlValue::Text("primary")))
  assert_eq(found_by_id.get("rank"), Some(@driver.SqlValue::Int(1L)))

  let ev_before_rel_upd = events.length()
  let upd_link = storage.update_relation_by_id(
    @kernel.Cap::mint(),
    driver,
    "MidLeaf",
    ml_id,
    Map([
      ("kind", @driver.SqlValue::Text("promoted")),
      ("rank", @driver.SqlValue::Int(42L)),
    ]),
    events,
  )
  assert_eq(upd_link.get("kind"), Some(@driver.SqlValue::Text("promoted")))
  assert_eq(upd_link.get("rank"), Some(@driver.SqlValue::Int(42L)))
  assert_eq(events.length(), ev_before_rel_upd + 1)
  assert_eq(events[ev_before_rel_upd].kind, @core.MutationEventKind::Update)
  assert_eq(events[ev_before_rel_upd].record_name, "MidLeaf")
  assert_eq(events[ev_before_rel_upd].record_id, ml_id)
  assert_eq(events[ev_before_rel_upd].changed_keys, ["kind", "rank"])
  assert_eq(
    events[ev_before_rel_upd].old_record.bind(fn(r) { r.get("kind") }),
    Some(@driver.SqlValue::Text("primary")),
  )

  // update_relation by MatchExp on LeafTags
  let updated_tags = storage.update_relation(
    @kernel.Cap::mint(),
    driver,
    "LeafTags",
    @storage.MatchExp::Eq("source_id", @driver.SqlValue::Text("l1")),
    Map([("weight", @driver.SqlValue::Int(99L))]),
    events,
  )
  assert_eq(updated_tags.length(), 1)
  assert_eq(updated_tags[0].get("weight"), Some(@driver.SqlValue::Int(99L)))

  // UniqueConstraint on 1:1 JoinTable attached property enforced on update_relation
  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Mid",
    Map([
      ("id", @driver.SqlValue::Text("m2")),
      ("name", @driver.SqlValue::Text("Mid2")),
    ]),
    events,
  )
  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Leaf",
    Map([
      ("id", @driver.SqlValue::Text("l2")),
      ("name", @driver.SqlValue::Text("Leaf2")),
    ]),
    events,
  )
  let ml2 = storage.create_relation(
    @kernel.Cap::mint(),
    driver,
    "MidLeaf",
    "m2",
    "l2",
    events,
    properties=Map([
      ("kind", @driver.SqlValue::Text("sec")),
      ("rank", @driver.SqlValue::Int(10L)),
    ]),
  )
  let mut saw_rel_uq = false
  try {
    let _ = storage.update_relation_by_id(
      @kernel.Cap::mint(),
      driver,
      "MidLeaf",
      ml2.id().unwrap(),
      Map([("rank", @driver.SqlValue::Int(42L))]),
      events,
    )
  } catch {
    @storage.StorageError::UniqueConstraintViolation(
      entity~,
      constraint~,
      violation_code~,
      ..
    ) =>
      saw_rel_uq = entity == "MidLeaf" &&
        constraint == "uq_mid_leaf_rank" &&
        violation_code == Some("DUP_RANK")
    _ => ()
  }
  assert_true(saw_rel_uq)

  // Clean up m2 (which cascades to l2)
  let _ = storage.delete(
    @kernel.Cap::mint(),
    driver,
    "Mid",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("m2")),
    events,
  )
  assert_eq(
    storage.find_one(
      driver,
      "Leaf",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("l2")),
    ),
    None,
  )

  // --- C. Multi-hop reliance cascade with surviving non-reliance links ---
  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Watcher",
    Map([
      ("id", @driver.SqlValue::Text("w1")),
      ("name", @driver.SqlValue::Text("Obs")),
      ("watched_mid", @driver.SqlValue::Text("m1")),
    ]),
    events,
  )
  let ev_before_cascade = events.length()
  let deleted_roots = storage.delete(
    @kernel.Cap::mint(),
    driver,
    "Root",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("r1")),
    events,
  )
  assert_eq(deleted_roots.length(), 1)
  assert_eq(deleted_roots[0].id(), Some("r1"))
  // Entire reliance tree gone
  assert_eq(storage.find(driver, "Root").length(), 0)
  assert_eq(storage.find(driver, "Mid").length(), 0)
  assert_eq(storage.find(driver, "Leaf").length(), 0)
  assert_eq(storage.find(driver, "SubLeaf").length(), 0)
  assert_eq(storage.find_relations(driver, "MidLeaf").length(), 0)
  assert_eq(storage.find_relations(driver, "LeafTags").length(), 0)
  // Surviving non-reliance records stay alive with unlinked FK
  assert_eq(storage.find(driver, "Tag").length(), 1)
  let watcher_after = storage
    .find_one(
      driver,
      "Watcher",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("w1")),
    )
    .unwrap()
  assert_eq(watcher_after.get("watched_mid"), Some(@driver.SqlValue::Null))
  // Verify root Delete event is emitted last, and all 5 dying entities + 2 join links + 1 watcher Update emitted
  let cascade_events = events[ev_before_cascade:]
  assert_eq(
    cascade_events[cascade_events.length() - 1].kind,
    @core.MutationEventKind::Delete,
  )
  assert_eq(cascade_events[cascade_events.length() - 1].record_name, "Root")
  assert_eq(cascade_events[cascade_events.length() - 1].record_id, "r1")
  let mut saw_watcher_unlink = false
  let mut del_entity_count = 0
  for ev in cascade_events {
    if ev.kind == @core.MutationEventKind::Update && ev.record_name == "Watcher" {
      saw_watcher_unlink = true
    }
    if ev.kind == @core.MutationEventKind::Delete &&
      (
        ev.record_name == "Root" ||
        ev.record_name == "Mid" ||
        ev.record_name == "Leaf" ||
        ev.record_name == "SubLeaf"
      ) {
      del_entity_count = del_entity_count + 1
    }
  }
  assert_true(saw_watcher_unlink)
  assert_eq(del_entity_count, 5)

  // --- D. Mutual reliance cycles (1:n cycle AND 1:1 cycle) terminate cleanly ---
  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "MCycA",
    Map([
      ("id", @driver.SqlValue::Text("ma1")),
      ("name", @driver.SqlValue::Text("A1")),
    ]),
    events,
  )
  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "MCycB",
    Map([
      ("id", @driver.SqlValue::Text("mb1")),
      ("name", @driver.SqlValue::Text("B1")),
    ]),
    events,
  )
  let _ = storage.create_relation(
    @kernel.Cap::mint(),
    driver,
    "MCycAB",
    "ma1",
    "mb1",
    events,
  )
  let _ = storage.create_relation(
    @kernel.Cap::mint(),
    driver,
    "MCycBA",
    "mb1",
    "ma1",
    events,
  )
  let del_mcyc = storage.delete(
    @kernel.Cap::mint(),
    driver,
    "MCycA",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("ma1")),
    events,
  )
  assert_eq(del_mcyc.length(), 1)
  assert_eq(storage.find(driver, "MCycA").length(), 0)
  assert_eq(storage.find(driver, "MCycB").length(), 0)

  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "OCycA",
    Map([
      ("id", @driver.SqlValue::Text("oa1")),
      ("name", @driver.SqlValue::Text("OA1")),
    ]),
    events,
  )
  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "OCycB",
    Map([
      ("id", @driver.SqlValue::Text("ob1")),
      ("name", @driver.SqlValue::Text("OB1")),
    ]),
    events,
  )
  let _ = storage.create_relation(
    @kernel.Cap::mint(),
    driver,
    "OCycAB",
    "oa1",
    "ob1",
    events,
  )
  let _ = storage.create_relation(
    @kernel.Cap::mint(),
    driver,
    "OCycBA",
    "ob1",
    "oa1",
    events,
  )
  let del_ocyc = storage.delete(
    @kernel.Cap::mint(),
    driver,
    "OCycA",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("oa1")),
    events,
  )
  assert_eq(del_ocyc.length(), 1)
  assert_eq(storage.find(driver, "OCycA").length(), 0)
  assert_eq(storage.find(driver, "OCycB").length(), 0)

  // Self-loop reliance deletion (cn_self -> cn_self) terminates cleanly with 1 Delete event
  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "ChainNode",
    Map([
      ("id", @driver.SqlValue::Text("cn_self")),
      ("idx", @driver.SqlValue::Int(0L)),
    ]),
    events,
  )
  let _ = storage.create_relation(
    @kernel.Cap::mint(),
    driver,
    "ChainNext",
    "cn_self",
    "cn_self",
    events,
  )
  let self_del_events : Array[@storage.RecordMutationEvent] = []
  let del_self = storage.delete(
    @kernel.Cap::mint(),
    driver,
    "ChainNode",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("cn_self")),
    self_del_events,
  )
  assert_eq(del_self.length(), 1)
  assert_eq(self_del_events.length(), 1)
  assert_eq(self_del_events[0].kind, @core.MutationEventKind::Delete)
  assert_eq(storage.find(driver, "ChainNode").length(), 0)

  // --- E. Deep self-reliance chain (300 nodes) cascades iteratively without stack overflow ---
  let depth = 300
  let _ = @driver.with_transaction(@kernel.Cap::mint(), driver, async fn(tx) {
    let local_ev : Array[@storage.RecordMutationEvent] = []
    let mut prev_id = ""
    for i = 0; i < depth; i = i + 1 {
      let nid = "cn_" + i.to_string()
      let _ = storage.create_in_tx(
        @kernel.Cap::mint(),
        tx,
        "ChainNode",
        Map([
          ("id", @driver.SqlValue::Text(nid)),
          ("idx", @driver.SqlValue::Int(i.to_int64())),
        ]),
        local_ev,
      )
      if i > 0 {
        let _ = storage.create_relation_in_tx(
          @kernel.Cap::mint(),
          tx,
          "ChainNext",
          prev_id,
          nid,
          local_ev,
        )
      }
      prev_id = nid
    }
    ()
  })
  assert_eq(storage.find(driver, "ChainNode").length(), depth)
  let chain_del_events : Array[@storage.RecordMutationEvent] = []
  let del_head = storage.delete(
    @kernel.Cap::mint(),
    driver,
    "ChainNode",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("cn_0")),
    chain_del_events,
  )
  assert_eq(del_head.length(), 1)
  assert_eq(storage.find(driver, "ChainNode").length(), 0)
  assert_eq(chain_del_events.length(), depth)
  assert_eq(chain_del_events[0].record_id, "cn_299")
  assert_eq(chain_del_events[depth - 1].record_id, "cn_0")

  // --- F. Relation rebinding (exclusive-side old-edge unbind) & Unlink via update_with_relations ---
  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "User",
    Map([
      ("id", @driver.SqlValue::Text("u1")),
      ("name", @driver.SqlValue::Text("U1")),
    ]),
    events,
  )
  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "User",
    Map([
      ("id", @driver.SqlValue::Text("u2")),
      ("name", @driver.SqlValue::Text("U2")),
    ]),
    events,
  )
  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "User",
    Map([
      ("id", @driver.SqlValue::Text("u3")),
      ("name", @driver.SqlValue::Text("U3")),
    ]),
    events,
  )
  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Profile",
    Map([
      ("id", @driver.SqlValue::Text("pf1")),
      ("bio", @driver.SqlValue::Text("B1")),
      ("owner", @driver.SqlValue::Text("u1")),
    ]),
    events,
  )
  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Profile",
    Map([
      ("id", @driver.SqlValue::Text("pf2")),
      ("bio", @driver.SqlValue::Text("B2")),
      ("owner", @driver.SqlValue::Text("u2")),
    ]),
    events,
  )

  // Rebind 1:1 inline FK: pf1.owner -> u2 automatically unlinks pf2.owner -> NULL
  let _ = storage.update_with_relations(
    @kernel.Cap::mint(),
    driver,
    "Profile",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("pf1")),
    @storage.WriteWithRelations::new(
      fields=Map([("bio", @driver.SqlValue::Text("B1-rebound"))]),
      relations=Map([("owner", @storage.RelationWriteOp::link("u2"))]),
    ),
    events,
  )
  assert_eq(
    storage
    .find_one(
      driver,
      "Profile",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("pf1")),
    )
    .unwrap()
    .get("owner"),
    Some(@driver.SqlValue::Text("u2")),
  )
  assert_eq(
    storage
    .find_one(
      driver,
      "Profile",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("pf2")),
    )
    .unwrap()
    .get("owner"),
    Some(@driver.SqlValue::Null),
  )

  // Unlink 1:1 inline FK via Null semantics
  let _ = storage.update_with_relations(
    @kernel.Cap::mint(),
    driver,
    "Profile",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("pf1")),
    @storage.WriteWithRelations::new(
      relations=Map([("owner", @storage.RelationWriteOp::Unlink)]),
    ),
    events,
  )
  assert_eq(
    storage
    .find_one(
      driver,
      "Profile",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("pf1")),
    )
    .unwrap()
    .get("owner"),
    Some(@driver.SqlValue::Null),
  )

  // Rebind 1:1 JoinTable with attached properties: u1 <-> bg1, u2 <-> bg2 => u1 <-> bg2
  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Badge",
    Map([
      ("id", @driver.SqlValue::Text("bg1")),
      ("code", @driver.SqlValue::Text("G1")),
    ]),
    events,
  )
  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Badge",
    Map([
      ("id", @driver.SqlValue::Text("bg2")),
      ("code", @driver.SqlValue::Text("G2")),
    ]),
    events,
  )
  let _ = storage.create_relation(
    @kernel.Cap::mint(),
    driver,
    "UserBadge",
    "u1",
    "bg1",
    events,
    properties=Map([("note", @driver.SqlValue::Text("init1"))]),
  )
  let _ = storage.create_relation(
    @kernel.Cap::mint(),
    driver,
    "UserBadge",
    "u2",
    "bg2",
    events,
    properties=Map([("note", @driver.SqlValue::Text("init2"))]),
  )
  let _ = storage.update_with_relations(
    @kernel.Cap::mint(),
    driver,
    "User",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("u1")),
    @storage.WriteWithRelations::new(
      relations=Map([
        (
          "badge",
          @storage.RelationWriteOp::link(
            "bg2",
            properties=Map([("note", @driver.SqlValue::Text("rebound"))]),
          ),
        ),
      ]),
    ),
    events,
  )
  let all_badges = storage.find_relations(driver, "UserBadge")
  assert_eq(all_badges.length(), 1)
  assert_eq(all_badges[0].get("source_id"), Some(@driver.SqlValue::Text("u1")))
  assert_eq(all_badges[0].get("target_id"), Some(@driver.SqlValue::Text("bg2")))
  assert_eq(all_badges[0].get("note"), Some(@driver.SqlValue::Text("rebound")))

  // Symmetric rebind & property update in place + Unlink
  let _ = storage.create_relation(
    @kernel.Cap::mint(),
    driver,
    "UserFriends",
    "u1",
    "u2",
    events,
    properties=Map([("closeness", @driver.SqlValue::Int(5L))]),
  )
  // From u2's side, keep u1 with updated closeness=10 and add u3 with closeness=8
  let _ = storage.update_with_relations(
    @kernel.Cap::mint(),
    driver,
    "User",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("u2")),
    @storage.WriteWithRelations::new(
      relations=Map([
        (
          "friends",
          @storage.RelationWriteOp::link_many_with_props([
            ("u1", Map([("closeness", @driver.SqlValue::Int(10L))])),
            ("u3", Map([("closeness", @driver.SqlValue::Int(8L))])),
          ]),
        ),
      ]),
    ),
    events,
  )
  let u2_friends = storage.find_relations(
    driver,
    "UserFriends",
    source_id=Some("u2"),
  )
  assert_eq(u2_friends.length(), 2)
  let u1_u2_link = storage.find_relations(
    driver,
    "UserFriends",
    source_id=Some("u1"),
    target_id=Some("u2"),
  )
  assert_eq(u1_u2_link.length(), 1)
  assert_eq(u1_u2_link[0].get("closeness"), Some(@driver.SqlValue::Int(10L)))
  // Unlink all of u2's symmetric friends
  let _ = storage.update_with_relations(
    @kernel.Cap::mint(),
    driver,
    "User",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("u2")),
    @storage.WriteWithRelations::new(
      relations=Map([("friends", @storage.RelationWriteOp::Unlink)]),
    ),
    events,
  )
  assert_eq(storage.find_relations(driver, "UserFriends").length(), 0)

  // 1:n inline FK rebind across owners: ra owns [ma, mb], rb owns [mc] -> ra.mids = [mb, mc]
  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Root",
    Map([
      ("id", @driver.SqlValue::Text("ra")),
      ("name", @driver.SqlValue::Text("RA")),
    ]),
    events,
  )
  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Root",
    Map([
      ("id", @driver.SqlValue::Text("rb")),
      ("name", @driver.SqlValue::Text("RB")),
    ]),
    events,
  )
  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Mid",
    Map([
      ("id", @driver.SqlValue::Text("ma")),
      ("name", @driver.SqlValue::Text("MA")),
      ("root", @driver.SqlValue::Text("ra")),
    ]),
    events,
  )
  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Mid",
    Map([
      ("id", @driver.SqlValue::Text("mb")),
      ("name", @driver.SqlValue::Text("MB")),
      ("root", @driver.SqlValue::Text("ra")),
    ]),
    events,
  )
  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Mid",
    Map([
      ("id", @driver.SqlValue::Text("mc")),
      ("name", @driver.SqlValue::Text("MC")),
      ("root", @driver.SqlValue::Text("rb")),
    ]),
    events,
  )
  let _ = storage.update_with_relations(
    @kernel.Cap::mint(),
    driver,
    "Root",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("ra")),
    @storage.WriteWithRelations::new(
      relations=Map([
        ("mids", @storage.RelationWriteOp::link_many(["mb", "mc"])),
      ]),
    ),
    events,
  )
  assert_eq(
    storage
    .find_one(
      driver,
      "Mid",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("ma")),
    )
    .unwrap()
    .get("root"),
    Some(@driver.SqlValue::Null),
  )
  assert_eq(
    storage
    .find_one(
      driver,
      "Mid",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("mb")),
    )
    .unwrap()
    .get("root"),
    Some(@driver.SqlValue::Text("ra")),
  )
  assert_eq(
    storage
    .find_one(
      driver,
      "Mid",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("mc")),
    )
    .unwrap()
    .get("root"),
    Some(@driver.SqlValue::Text("ra")),
  )

  // --- G. Fail-fast validation across ALL write entrances (zero partial writes) ---
  let user_count_before = storage.find(driver, "User").length()

  // 1. Unknown nested child property fails before creating root
  let bad_nested_prop = @storage.WriteWithRelations::new(
    fields=Map([("name", @driver.SqlValue::Text("ShouldNotExist"))]),
  )
  let bad_child_idx = bad_nested_prop.add_nested(
    @storage.NestedWriteNode::new(
      fields=Map([("ghost_field", @driver.SqlValue::Text("x"))]),
    ),
  )
  bad_nested_prop.relations.set(
    "profile",
    @storage.RelationWriteOp::create_nested(bad_child_idx),
  )
  let mut saw_nested_unknown_prop = false
  try {
    let _ = storage.create_with_relations(
      @kernel.Cap::mint(),
      driver,
      "User",
      bad_nested_prop,
      events,
    )
  } catch {
    @storage.StorageError::UnknownProperty(entity~, property~) =>
      saw_nested_unknown_prop = entity == "Profile" && property == "ghost_field"
    _ => ()
  }
  assert_true(saw_nested_unknown_prop)
  assert_eq(storage.find(driver, "User").length(), user_count_before)

  // 2. Unknown relation property in nested write
  let mut saw_bad_rel_prop = false
  try {
    let _ = storage.create_with_relations(
      @kernel.Cap::mint(),
      driver,
      "User",
      @storage.WriteWithRelations::new(
        fields=Map([("name", @driver.SqlValue::Text("NoWrite"))]),
        relations=Map([
          (
            "badge",
            @storage.RelationWriteOp::link(
              "bg1",
              properties=Map([("bogus", @driver.SqlValue::Int(1L))]),
            ),
          ),
        ]),
      ),
      events,
    )
  } catch {
    @storage.StorageError::UnknownProperty(entity~, property~) =>
      saw_bad_rel_prop = entity == "UserBadge" && property == "bogus"
    _ => ()
  }
  assert_true(saw_bad_rel_prop)
  assert_eq(storage.find(driver, "User").length(), user_count_before)

  // 3. Unknown relation name in update_with_relations
  let mut saw_bad_rel_name = false
  try {
    let _ = storage.update_with_relations(
      @kernel.Cap::mint(),
      driver,
      "User",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("u1")),
      @storage.WriteWithRelations::new(
        relations=Map([("nonexistent_rel", @storage.RelationWriteOp::Unlink)]),
      ),
      events,
    )
  } catch {
    @storage.StorageError::UnknownRelation(owner~, relation~) =>
      saw_bad_rel_name = owner == "User" && relation == "nonexistent_rel"
    _ => ()
  }
  assert_true(saw_bad_rel_name)

  // 4. LinkManyIds on to-one relation rejected
  let mut saw_card_err = false
  try {
    let _ = storage.update_with_relations(
      @kernel.Cap::mint(),
      driver,
      "User",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("u1")),
      @storage.WriteWithRelations::new(
        relations=Map([
          ("badge", @storage.RelationWriteOp::link_many(["bg1", "bg2"])),
        ]),
      ),
      events,
    )
  } catch {
    @storage.StorageError::InvalidRecord(_) => saw_card_err = true
    _ => ()
  }
  assert_true(saw_card_err)

  // 5. Cyclic nested_nodes rejected
  let cyc_write = @storage.WriteWithRelations::new(
    fields=Map([("name", @driver.SqlValue::Text("Cyc"))]),
    relations=Map([
      ("friends", @storage.RelationWriteOp::create_nested_many([(0, Map([]))])),
    ]),
    nested_nodes=[
      @storage.NestedWriteNode::new(
        fields=Map([("name", @driver.SqlValue::Text("SelfLoop"))]),
        relations=Map([
          (
            "friends",
            @storage.RelationWriteOp::create_nested_many([(0, Map([]))]),
          ),
        ]),
      ),
    ],
  )
  let mut saw_cyc_err = false
  try {
    let _ = storage.create_with_relations(
      @kernel.Cap::mint(),
      driver,
      "User",
      cyc_write,
      events,
    )
  } catch {
    @storage.StorageError::InvalidRecord(_) => saw_cyc_err = true
    _ => ()
  }
  assert_true(saw_cyc_err)
  assert_eq(storage.find(driver, "User").length(), user_count_before)

  // 6. update_relation fail-fast on reserved column, unknown property, and missing link_id
  let mut saw_reserved = false
  try {
    let _ = storage.update_relation(
      @kernel.Cap::mint(),
      driver,
      "UserBadge",
      @storage.MatchExp::All,
      Map([("source_id", @driver.SqlValue::Text("u2"))]),
      events,
    )
  } catch {
    @storage.StorageError::InvalidRecord(_) => saw_reserved = true
    _ => ()
  }
  assert_true(saw_reserved)

  let mut saw_unknown_rel_upd_prop = false
  try {
    let _ = storage.update_relation(
      @kernel.Cap::mint(),
      driver,
      "UserBadge",
      @storage.MatchExp::All,
      Map([("no_such_col", @driver.SqlValue::Text("x"))]),
      events,
    )
  } catch {
    @storage.StorageError::UnknownProperty(entity~, property~) =>
      saw_unknown_rel_upd_prop = entity == "UserBadge" &&
        property == "no_such_col"
    _ => ()
  }
  assert_true(saw_unknown_rel_upd_prop)

  let mut saw_missing_link = false
  try {
    let _ = storage.update_relation_by_id(
      @kernel.Cap::mint(),
      driver,
      "UserBadge",
      "nonexistent_link_id",
      Map([("note", @driver.SqlValue::Text("x"))]),
      events,
    )
  } catch {
    @storage.StorageError::RecordNotFound(entity~, id~) =>
      saw_missing_link = entity == "UserBadge" && id == "nonexistent_link_id"
    _ => ()
  }
  assert_true(saw_missing_link)
}

///|
async test "SQLite relation properties update, nested create/rebind, multi-hop reliance cascade (cycle + 300 chain), and fail-fast" {
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  verify_relation_props_nested_cascade_and_failfast(driver)
  driver.close()
}

///|
async test "PostgreSQL relation properties update, nested create/rebind, multi-hop reliance cascade (cycle + 300 chain), and fail-fast" {
  @driver.with_isolated_pg_db("q03_c1_r2", async fn(pg) {
    let driver : &@driver.DatabaseDriver = pg
    verify_relation_props_nested_cascade_and_failfast(driver)
  })
}
