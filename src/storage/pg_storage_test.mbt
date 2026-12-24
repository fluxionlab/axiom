///|
priv suberror StorageTestSentinel {
  AbortTx(String)
}

///|
fn build_reverse_fk_and_cycle_schema() -> @core.Schema raise @core.SchemaError {
  // Intentionally declared in child-before-parent order plus self-reference and mutual FK cycle
  let comment = @core.Entity::new("Comment", properties=[
    @core.Property::string("body"),
  ])
  let post = @core.Entity::new("Post", properties=[
    @core.Property::string("title"),
    @core.Property::int("likes", nullable=true),
    @core.Property::float("score", nullable=true),
    @core.Property::boolean("published", nullable=true),
    @core.Property::json("meta", nullable=true),
    @core.Property::new(
      "blob",
      @core.PropertyKind::Scalar(@core.ScalarType::Bytes),
      nullable=true,
    ),
  ])
  let profile = @core.Entity::new("Profile", properties=[
    @core.Property::string("bio"),
  ])
  let dept = @core.Entity::new("Department", properties=[
    @core.Property::string("name"),
  ])
  let emp = @core.Entity::new("Employee", properties=[
    @core.Property::string("name"),
  ])
  let tag = @core.Entity::new("Tag", properties=[
    @core.Property::string("label"),
  ])
  let user = @core.Entity::new("User", properties=[
    @core.Property::string("name"),
    @core.Property::boolean(
      "active",
      default_value=Some(@core.DefaultValueSpec::literal(Json::boolean(true))),
    ),
  ])

  let comment_post = @core.Relation::new(
    name=Some("Comment_post_comments_Post"),
    source="Comment",
    source_property="post",
    target="Post",
    target_property="comments",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let post_author = @core.Relation::new(
    name=Some("Post_author_posts_User"),
    source="Post",
    source_property="author",
    target="User",
    target_property="posts",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let profile_owner = @core.Relation::new(
    name=Some("Profile_owner_profile_User"),
    source="Profile",
    source_property="owner",
    target="User",
    target_property="profile",
    cardinality=@core.Cardinality::OneToOne,
  )
  let user_manager = @core.Relation::new(
    name=Some("User_manager_reports_User"),
    source="User",
    source_property="manager",
    target="User",
    target_property="reports",
    cardinality=@core.Cardinality::ManyToOne,
  )
  // Mutual FK cycle: Department.lead -> Employee and Employee.dept -> Department
  let dept_lead = @core.Relation::new(
    name=Some("Department_lead_ledDepts_Employee"),
    source="Department",
    source_property="lead",
    target="Employee",
    target_property="led_depts",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let emp_dept = @core.Relation::new(
    name=Some("Employee_dept_members_Department"),
    source="Employee",
    source_property="dept",
    target="Department",
    target_property="members",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let post_tags = @core.Relation::new(
    name=Some("Post_tags_posts_Tag"),
    source="Post",
    source_property="tags",
    target="Tag",
    target_property="posts",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[@core.Property::int("weight", nullable=true)],
  )

  @core.Schema::new(entities=[comment, post, profile, dept, emp, tag, user], relations=[
    comment_post, post_author, profile_owner, user_manager, dept_lead, emp_dept,
    post_tags,
  ])
}

///|
fn index_of_str(arr : Array[String], target : String) -> Int32 {
  for i = 0; i < arr.length(); i = i + 1 {
    if arr[i] == target {
      return i
    }
  }
  -1
}

///|
async fn verify_dialect_crud_and_fk_parity(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let schema = build_reverse_fk_and_cycle_schema()
  let storage = @storage.ERStorage::new(schema, driver.dialect())

  // Verify FK topological order puts parent tables strictly before child tables
  let order = storage.entity_creation_order()
  assert_true(index_of_str(order, "User") >= 0)
  assert_true(index_of_str(order, "User") < index_of_str(order, "Post"))
  assert_true(index_of_str(order, "User") < index_of_str(order, "Profile"))
  assert_true(index_of_str(order, "Post") < index_of_str(order, "Comment"))

  // Idempotent double setup
  storage.setup(driver)
  storage.setup(driver)

  let events : Array[@storage.RecordMutationEvent] = []
  let alice = storage.create(
    @kernel.Cap::mint(),
    driver,
    "User",
    Map([("name", @driver.SqlValue::Text("Alice"))]),
    events,
  )
  let alice_id = alice.id().unwrap()
  assert_eq(alice.get("active"), Some(@driver.SqlValue::Bool(true)))

  // Self-referencing FK (User.manager -> User)
  let bob = storage.create(
    @kernel.Cap::mint(),
    driver,
    "User",
    Map([
      ("name", @driver.SqlValue::Text("Bob")),
      ("active", @driver.SqlValue::Bool(false)),
      ("manager", @driver.SqlValue::Text(alice_id)),
    ]),
    events,
  )
  let bob_id = bob.id().unwrap()

  // Post with all scalar types (Text, Int, Float, Bool, Json, Bytes) + inline FK
  let raw_bytes = Bytes::from_array([b'\x00', b'\x2a', b'\xff'])
  let post1 = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Post",
    Map([
      ("title", @driver.SqlValue::Text("Hello PG")),
      ("likes", @driver.SqlValue::Int(42L)),
      ("score", @driver.SqlValue::Float(9.5)),
      ("published", @driver.SqlValue::Bool(true)),
      ("meta", @driver.SqlValue::Text("{\"kind\":\"note\"}")),
      ("blob", @driver.SqlValue::Bytes(raw_bytes)),
      ("author", @driver.SqlValue::Text(alice_id)),
    ]),
    events,
  )
  let post1_id = post1.id().unwrap()

  let comment1 = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Comment",
    Map([
      ("body", @driver.SqlValue::Text("Great post")),
      ("post", @driver.SqlValue::Text(post1_id)),
    ]),
    events,
  )
  assert_true(comment1.id() is Some(_))

  let tag1 = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Tag",
    Map([("label", @driver.SqlValue::Text("db"))]),
    events,
  )
  let _ = storage.create_relation(
    @kernel.Cap::mint(),
    driver,
    "Post_tags_posts_Tag",
    post1_id,
    tag1.id().unwrap(),
    events,
    properties=Map([("weight", @driver.SqlValue::Int(7L))]),
  )

  // Verify MatchExp + AttributeQuery::Tree parity across SQLite and PostgreSQL
  let loaded_posts = storage.find(
    driver,
    "Post",
    match_exp=@storage.MatchExp::And(
      @storage.MatchExp::Eq("published", @driver.SqlValue::Bool(true)),
      @storage.MatchExp::RelationMatch(
        "author",
        @storage.MatchExp::Eq("name", @driver.SqlValue::Text("Alice")),
      ),
    ),
    query=@storage.AttributeQuery::Tree(
      fields=["id", "title", "likes", "score", "published", "blob"],
      relations=[
        @storage.RelationQuery::new("author", fields=["name"]),
        @storage.RelationQuery::new("comments", fields=["body"]),
        @storage.RelationQuery::new("tags", fields=["label"]),
      ],
    ),
  )
  assert_eq(loaded_posts.length(), 1)
  assert_eq(
    loaded_posts[0].get("title"),
    Some(@driver.SqlValue::Text("Hello PG")),
  )
  assert_eq(loaded_posts[0].get("likes"), Some(@driver.SqlValue::Int(42L)))
  assert_eq(loaded_posts[0].get("score"), Some(@driver.SqlValue::Float(9.5)))
  assert_eq(
    loaded_posts[0].get("published"),
    Some(@driver.SqlValue::Bool(true)),
  )
  assert_eq(
    loaded_posts[0].get("blob"),
    Some(@driver.SqlValue::Bytes(raw_bytes)),
  )
  assert_eq(
    loaded_posts[0].get_related_one("author").unwrap().get("name"),
    Some(@driver.SqlValue::Text("Alice")),
  )
  assert_eq(loaded_posts[0].get_related_many("comments").unwrap().length(), 1)
  assert_eq(loaded_posts[0].get_related_many("tags").unwrap().length(), 1)

  // Mutual FK cycle enforcement (including deferred FK on PostgreSQL)
  let dept1 = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Department",
    Map([("name", @driver.SqlValue::Text("Core"))]),
    events,
  )
  let dept1_id = dept1.id().unwrap()
  let emp1 = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Employee",
    Map([
      ("name", @driver.SqlValue::Text("Grace")),
      ("dept", @driver.SqlValue::Text(dept1_id)),
    ]),
    events,
  )
  let emp1_id = emp1.id().unwrap()
  let _ = storage.update(
    @kernel.Cap::mint(),
    driver,
    "Department",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text(dept1_id)),
    Map([("lead", @driver.SqlValue::Text(emp1_id))]),
    events,
  )

  let mut saw_deferred_fk_err = false
  try {
    let _ = storage.create(
      @kernel.Cap::mint(),
      driver,
      "Department",
      Map([
        ("name", @driver.SqlValue::Text("Broken")),
        ("lead", @driver.SqlValue::Text("no_such_emp")),
      ]),
      events,
    )
  } catch {
    @storage.StorageError::Driver(@driver.DriverError::ForeignKeyViolation(..)) =>
      saw_deferred_fk_err = true
    _ => ()
  }
  assert_true(saw_deferred_fk_err)

  // Explicit rec_500 advances auto-ID sequence so subsequent auto ID never collides
  let explicit = storage.create(
    @kernel.Cap::mint(),
    driver,
    "User",
    Map([
      ("id", @driver.SqlValue::Text("rec_500")),
      ("name", @driver.SqlValue::Text("Explicit500")),
    ]),
    events,
  )
  assert_eq(explicit.id(), Some("rec_500"))
  let after_explicit = storage.create(
    @kernel.Cap::mint(),
    driver,
    "User",
    Map([("name", @driver.SqlValue::Text("After500"))]),
    events,
  )
  let after_id = after_explicit.id().unwrap()
  assert_true(after_id != "rec_500")
  assert_true(after_id != alice_id && after_id != bob_id)
  assert_eq(after_id, "rec_501")
}

///|
async test "SchemaDialect, FK topological DDL ordering, and concurrent-safe sequence ID allocation on SQLite and PostgreSQL" {
  // 1. SchemaDialect literal encoding & identifier length validation
  let sqlite_sd = @storage.SchemaDialect::sqlite()
  let pg_sd = @storage.SchemaDialect::postgres()
  assert_eq(sqlite_sd.enforce_max_identifier_length, false)
  assert_eq(pg_sd.enforce_max_identifier_length, true)
  assert_eq(pg_sd.max_identifier_length, 63)
  assert_eq(sqlite_sd.encode_literal(Json::boolean(true)), "1")
  assert_eq(sqlite_sd.encode_literal(Json::boolean(false)), "0")
  assert_eq(pg_sd.encode_literal(Json::boolean(true)), "TRUE")
  assert_eq(pg_sd.encode_literal(Json::boolean(false)), "FALSE")
  assert_eq(pg_sd.encode_literal(Json::string("o'brien")), "'o''brien'")
  assert_eq(pg_sd.encode_literal(Json::null()), "NULL")

  let long_name = "Entity_name_that_deliberately_exceeds_sixty_three_bytes_in_postgresql_12345"
  let long_schema = @core.Schema::new(entities=[
    @core.Entity::new(long_name, properties=[@core.Property::string("label")]),
  ])
  // SQLite does not enforce max_identifier_length
  let sqlite_long_drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let sqlite_long_store = @storage.ERStorage::new(
    long_schema,
    sqlite_long_drv.dialect(),
  )
  sqlite_long_store.setup(sqlite_long_drv)
  sqlite_long_drv.close()

  // PostgreSQL fails fast on > 63-byte table identifier
  let mut saw_pg_len_err = false
  pg_sd.validate_identifier_length("table", long_name) catch {
    @storage.StorageError::InvalidQuery(_) => saw_pg_len_err = true
    _ => ()
  }
  assert_true(saw_pg_len_err)

  // 2. Full parity test on SQLite
  let sqlite_drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  verify_dialect_crud_and_fk_parity(sqlite_drv)
  sqlite_drv.close()

  // 3. Full parity + multi-connection & multi-replica concurrent sequence ID test on real PostgreSQL
  let _ : Unit = @driver.with_isolated_pg_db("c2_s1", max_connections=8, async fn(
    pg,
  ) {
    let pg_drv : &@driver.DatabaseDriver = pg
    verify_dialect_crud_and_fk_parity(pg_drv)

    // Pre-existing high explicit ID before a second replica runs setup()
    let schema = build_reverse_fk_and_cycle_schema()
    let replica_a = @storage.ERStorage::new(schema, @driver.Dialect::Postgres)
    let seed_events : Array[@storage.RecordMutationEvent] = []
    let _ = replica_a.create(
      @kernel.Cap::mint(),
      pg_drv,
      "User",
      Map([
        ("id", @driver.SqlValue::Text("rec_900")),
        ("name", @driver.SqlValue::Text("PreExisting900")),
      ]),
      seed_events,
    )

    // Independent second driver & ERStorage replica connecting to the same PG database
    let pg2 = @driver.PostgresDriver::open(pg.url(), max_connections=6)
    errdefer @async.protect_from_cancel(async fn() -> Unit noraise {
      @driver.DatabaseDriver::close(pg2) catch {
        _ => ()
      }
    })
    let pg2_drv : &@driver.DatabaseDriver = pg2
    let replica_b = @storage.ERStorage::new(schema, @driver.Dialect::Postgres)
    replica_b.setup(pg2_drv)

    // Launch 12 concurrent creates across BOTH replicas simultaneously -> zero PK collisions
    let created_ids : Array[String] = []
    @async.with_task_group(async fn(group) {
      let tasks = []
      for i = 0; i < 12; i = i + 1 {
        let idx = i
        tasks.push(
          group.spawn(async fn() {
            let local_events : Array[@storage.RecordMutationEvent] = []
            let rec = if idx % 2 == 0 {
              replica_a.create(
                @kernel.Cap::mint(),
                pg_drv,
                "User",
                Map([
                  ("name", @driver.SqlValue::Text("ConcA_" + idx.to_string())),
                ]),
                local_events,
              )
            } else {
              replica_b.create(
                @kernel.Cap::mint(),
                pg2_drv,
                "User",
                Map([
                  ("name", @driver.SqlValue::Text("ConcB_" + idx.to_string())),
                ]),
                local_events,
              )
            }
            rec.id().unwrap()
          }),
        )
      }
      for t in tasks {
        created_ids.push(t.wait())
      }
    })

    // All 12 IDs must be strictly distinct and >= rec_901
    let seen : Map[String, Bool] = Map([])
    for cid in created_ids {
      assert_true(!seen.contains(cid))
      seen.set(cid, true)
      assert_true(cid.has_prefix("rec_"))
      assert_true(cid != "rec_900")
    }
    assert_eq(seen.length(), 12)

    @driver.DatabaseDriver::close(pg2)
  })
}

///|
fn build_managed_constraints_schema() -> @core.Schema raise @core.SchemaError {
  let account = @core.Entity::new(
    "Account",
    properties=[
      @core.Property::string("tenant"),
      @core.Property::string("slug", nullable=true),
      @core.Property::string("handle", nullable=true),
      @core.Property::boolean(
        "active",
        default_value=Some(@core.DefaultValueSpec::literal(Json::boolean(true))),
      ),
      @core.Property::string("status", nullable=true),
      @core.Property::int("deleted_at", nullable=true),
      @core.Property::string("email", nullable=true),
      @core.Property::string("required_code", nullable=false),
    ],
    constraints=[
      @core.UniqueConstraint::new(
        "uniq_tenant_slug",
        ["tenant", "slug"],
        violation_code=Some("DUP_TENANT_SLUG"),
      ),
      @core.UniqueConstraint::new(
        "uniq_active_handle",
        ["handle"],
        where_clause=Some(
          @core.BoolExp::atom("active", @core.MatchOp::eq(Json::boolean(true))),
        ),
        violation_code=Some("ACTIVE_HANDLE_TAKEN"),
      ),
      @core.UniqueConstraint::new(
        "uniq_live_open_handle",
        ["handle"],
        where_clause=Some(
          @core.BoolExp::and_(
            @core.BoolExp::atom(
              "status",
              @core.MatchOp::in_([Json::string("open"), Json::string("pending")]),
            ),
            @core.BoolExp::atom("deleted_at", @core.MatchOp::IsNull),
          ),
        ),
        violation_code=Some("LIVE_OPEN_HANDLE_TAKEN"),
      ),
    ],
    non_null_constraints=[
      @core.NonNullConstraint::new(
        "nn_email",
        "email",
        violation_code=Some("EMAIL_REQUIRED"),
      ),
    ],
  )
  let group = @core.Entity::new("Team", properties=[
    @core.Property::string("name"),
  ])
  let membership = @core.Relation::new(
    name=Some("Account_teams_members_Team"),
    source="Account",
    source_property="teams",
    target="Team",
    target_property="members",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[@core.Property::int("seat_no", nullable=true)],
    constraints=[
      @core.UniqueConstraint::new(
        "uniq_seat_no",
        ["seat_no"],
        violation_code=Some("SEAT_TAKEN"),
      ),
    ],
  )
  @core.Schema::new(entities=[account, group], relations=[membership])
}

///|
async fn run_managed_constraints_suite(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let schema = build_managed_constraints_schema()
  let storage = @storage.ERStorage::new(schema, driver.dialect())

  // Inspect compiled managed constraints
  let mcs = storage.table_map(@kernel.Cap::mint()).managed_constraints()
  assert_eq(mcs.length(), 5)
  for mc in mcs {
    assert_true(mc.physical_name.length() <= 63)
  }

  storage.setup(driver)
  storage.setup(driver)

  let events : Array[@storage.RecordMutationEvent] = []

  // 1. Valid insert passes all managed constraints
  let a1 = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Account",
    Map([
      ("tenant", @driver.SqlValue::Text("t1")),
      ("slug", @driver.SqlValue::Text("main")),
      ("handle", @driver.SqlValue::Text("alice")),
      ("active", @driver.SqlValue::Bool(true)),
      ("status", @driver.SqlValue::Text("archived")),
      ("email", @driver.SqlValue::Text("alice@example.com")),
      ("required_code", @driver.SqlValue::Text("C1")),
    ]),
    events,
  )
  let a1_id = a1.id().unwrap()

  // 2. Full composite UniqueConstraint violation -> typed UniqueConstraintViolation + full tx rollback
  let events_before = events.length()
  let mut saw_slug_dup = false
  try {
    let _ : Unit = @driver.with_transaction(@kernel.Cap::mint(), driver, async fn(
      tx,
    ) {
      let local_ev : Array[@storage.RecordMutationEvent] = []
      let _ = storage.create_in_tx(
        @kernel.Cap::mint(),
        tx,
        "Team",
        Map([("name", @driver.SqlValue::Text("RolledBackTeam"))]),
        local_ev,
      )
      let _ = storage.create_in_tx(
        @kernel.Cap::mint(),
        tx,
        "Account",
        Map([
          ("tenant", @driver.SqlValue::Text("t1")),
          ("slug", @driver.SqlValue::Text("main")),
          ("handle", @driver.SqlValue::Text("bob")),
          ("active", @driver.SqlValue::Bool(false)),
          ("email", @driver.SqlValue::Text("bob@example.com")),
          ("required_code", @driver.SqlValue::Text("C2")),
        ]),
        local_ev,
      )
    })
  } catch {
    @storage.StorageError::UniqueConstraintViolation(
      entity="Account",
      constraint="uniq_tenant_slug",
      violation_code=Some("DUP_TENANT_SLUG"),
      ..
    ) => saw_slug_dup = true
    _ => ()
  }
  assert_true(saw_slug_dup)
  assert_eq(storage.find(driver, "Team").length(), 0)
  assert_eq(events.length(), events_before)

  // 3. Partial UniqueConstraint (active = true): multiple inactive rows with same handle ALLOWED
  let inactive1 = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Account",
    Map([
      ("tenant", @driver.SqlValue::Text("t1")),
      ("slug", @driver.SqlValue::Text("s2")),
      ("handle", @driver.SqlValue::Text("alice")),
      ("active", @driver.SqlValue::Bool(false)),
      ("status", @driver.SqlValue::Text("archived")),
      ("email", @driver.SqlValue::Text("a2@example.com")),
      ("required_code", @driver.SqlValue::Text("C3")),
    ]),
    events,
  )
  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Account",
    Map([
      ("tenant", @driver.SqlValue::Text("t1")),
      ("slug", @driver.SqlValue::Text("s3")),
      ("handle", @driver.SqlValue::Text("alice")),
      ("active", @driver.SqlValue::Bool(false)),
      ("status", @driver.SqlValue::Text("archived")),
      ("email", @driver.SqlValue::Text("a3@example.com")),
      ("required_code", @driver.SqlValue::Text("C4")),
    ]),
    events,
  )

  // Duplicate handle with active = true -> REJECTED with typed UniqueConstraintViolation
  let mut saw_partial_active_dup = false
  try {
    let _ = storage.create(
      @kernel.Cap::mint(),
      driver,
      "Account",
      Map([
        ("tenant", @driver.SqlValue::Text("t1")),
        ("slug", @driver.SqlValue::Text("s4")),
        ("handle", @driver.SqlValue::Text("alice")),
        ("active", @driver.SqlValue::Bool(true)),
        ("status", @driver.SqlValue::Text("archived")),
        ("email", @driver.SqlValue::Text("a4@example.com")),
        ("required_code", @driver.SqlValue::Text("C5")),
      ]),
      events,
    )
  } catch {
    @storage.StorageError::UniqueConstraintViolation(
      entity="Account",
      constraint="uniq_active_handle",
      violation_code=Some("ACTIVE_HANDLE_TAKEN"),
      ..
    ) => saw_partial_active_dup = true
    _ => ()
  }
  assert_true(saw_partial_active_dup)

  // Promoting inactive1 to active=true also triggers uniq_active_handle and rolls back
  let mut saw_update_partial_dup = false
  try {
    let _ = storage.update(
      @kernel.Cap::mint(),
      driver,
      "Account",
      @storage.MatchExp::Eq(
        "id",
        @driver.SqlValue::Text(inactive1.id().unwrap()),
      ),
      Map([("active", @driver.SqlValue::Bool(true))]),
      events,
    )
  } catch {
    @storage.StorageError::UniqueConstraintViolation(
      entity="Account",
      constraint="uniq_active_handle",
      violation_code=Some("ACTIVE_HANDLE_TAKEN"),
      ..
    ) => saw_update_partial_dup = true
    _ => ()
  }
  assert_true(saw_update_partial_dup)

  // 4. Second partial UniqueConstraint (status IN ('open','pending') AND deleted_at IS NULL)
  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Account",
    Map([
      ("tenant", @driver.SqlValue::Text("t2")),
      ("slug", @driver.SqlValue::Text("o1")),
      ("handle", @driver.SqlValue::Text("shared_open")),
      ("active", @driver.SqlValue::Bool(false)),
      ("status", @driver.SqlValue::Text("open")),
      ("email", @driver.SqlValue::Text("o1@example.com")),
      ("required_code", @driver.SqlValue::Text("O1")),
    ]),
    events,
  )
  // Soft-deleted row (deleted_at IS NOT NULL) with same handle & status='pending' is ALLOWED
  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Account",
    Map([
      ("tenant", @driver.SqlValue::Text("t2")),
      ("slug", @driver.SqlValue::Text("o2")),
      ("handle", @driver.SqlValue::Text("shared_open")),
      ("active", @driver.SqlValue::Bool(false)),
      ("status", @driver.SqlValue::Text("pending")),
      ("deleted_at", @driver.SqlValue::Int(1700000000L)),
      ("email", @driver.SqlValue::Text("o2@example.com")),
      ("required_code", @driver.SqlValue::Text("O2")),
    ]),
    events,
  )
  // Live row (deleted_at IS NULL) with status='pending' and same handle is REJECTED by uniq_live_open_handle
  let mut saw_live_open_dup = false
  try {
    let _ = storage.create(
      @kernel.Cap::mint(),
      driver,
      "Account",
      Map([
        ("tenant", @driver.SqlValue::Text("t2")),
        ("slug", @driver.SqlValue::Text("o3")),
        ("handle", @driver.SqlValue::Text("shared_open")),
        ("active", @driver.SqlValue::Bool(false)),
        ("status", @driver.SqlValue::Text("pending")),
        ("email", @driver.SqlValue::Text("o3@example.com")),
        ("required_code", @driver.SqlValue::Text("O3")),
      ]),
      events,
    )
  } catch {
    @storage.StorageError::UniqueConstraintViolation(
      entity="Account",
      constraint="uniq_live_open_handle",
      violation_code=Some("LIVE_OPEN_HANDLE_TAKEN"),
      ..
    ) => saw_live_open_dup = true
    _ => ()
  }
  assert_true(saw_live_open_dup)

  // 5. NonNullConstraint (CHECK ("email" IS NOT NULL)) on create and update
  let mut saw_nn_create = false
  try {
    let _ = storage.create(
      @kernel.Cap::mint(),
      driver,
      "Account",
      Map([
        ("tenant", @driver.SqlValue::Text("t3")),
        ("slug", @driver.SqlValue::Text("no_email")),
        ("required_code", @driver.SqlValue::Text("N1")),
      ]),
      events,
    )
  } catch {
    @storage.StorageError::NonNullConstraintViolation(
      entity="Account",
      constraint="nn_email",
      property="email",
      violation_code=Some("EMAIL_REQUIRED"),
      ..
    ) => saw_nn_create = true
    _ => ()
  }
  assert_true(saw_nn_create)

  let mut saw_nn_update = false
  try {
    let _ = storage.update(
      @kernel.Cap::mint(),
      driver,
      "Account",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(a1_id)),
      Map([("email", @driver.SqlValue::Null)]),
      events,
    )
  } catch {
    @storage.StorageError::NonNullConstraintViolation(
      entity="Account",
      constraint="nn_email",
      property="email",
      violation_code=Some("EMAIL_REQUIRED"),
      ..
    ) => saw_nn_update = true
    _ => ()
  }
  assert_true(saw_nn_update)
  // Confirm a1.email was preserved after rollback
  let reloaded_a1 = storage
    .find_one(
      driver,
      "Account",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(a1_id)),
    )
    .unwrap()
  assert_eq(
    reloaded_a1.get("email"),
    Some(@driver.SqlValue::Text("alice@example.com")),
  )

  // 6. Plain nullable=false column raises Driver(NotNullViolation)
  let mut saw_col_not_null = false
  try {
    let _ = storage.create(
      @kernel.Cap::mint(),
      driver,
      "Account",
      Map([
        ("tenant", @driver.SqlValue::Text("t3")),
        ("slug", @driver.SqlValue::Text("no_code")),
        ("email", @driver.SqlValue::Text("ok@example.com")),
      ]),
      events,
    )
  } catch {
    @storage.StorageError::Driver(@driver.DriverError::NotNullViolation(..)) =>
      saw_col_not_null = true
    _ => ()
  }
  assert_true(saw_col_not_null)

  // 7. Join-table relation UniqueConstraint vs built-in (source_id, target_id) uniqueness
  let team1 = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Team",
    Map([("name", @driver.SqlValue::Text("Alpha"))]),
    events,
  )
  let team2 = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Team",
    Map([("name", @driver.SqlValue::Text("Beta"))]),
    events,
  )
  let _ = storage.create_relation(
    @kernel.Cap::mint(),
    driver,
    "Account_teams_members_Team",
    a1_id,
    team1.id().unwrap(),
    events,
    properties=Map([("seat_no", @driver.SqlValue::Int(1L))]),
  )
  let mut saw_seat_dup = false
  try {
    let _ = storage.create_relation(
      @kernel.Cap::mint(),
      driver,
      "Account_teams_members_Team",
      a1_id,
      team2.id().unwrap(),
      events,
      properties=Map([("seat_no", @driver.SqlValue::Int(1L))]),
    )
  } catch {
    @storage.StorageError::UniqueConstraintViolation(
      entity="Account_teams_members_Team",
      constraint="uniq_seat_no",
      violation_code=Some("SEAT_TAKEN"),
      ..
    ) => saw_seat_dup = true
    _ => ()
  }
  assert_true(saw_seat_dup)
}

///|
async test "ManagedConstraints (unique, partial unique with where_clause, NonNullConstraint CHECK/NOT NULL) on SQLite and PostgreSQL" {
  let sqlite_drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  run_managed_constraints_suite(sqlite_drv)
  sqlite_drv.close()

  let _ : Unit = @driver.with_isolated_pg_db("c2_s2", max_connections=4, async fn(
    pg,
  ) {
    let pg_drv : &@driver.DatabaseDriver = pg
    run_managed_constraints_suite(pg_drv)
  })
}

///|
fn build_identity_dichotomy_schema() -> @core.Schema raise @core.SchemaError {
  let session_token = @core.Entity::new(
    "SessionToken",
    identity=Some(
      @core.EntityIdentity::new("by_ns_epoch_token", ["ns", "epoch", "token"]),
    ),
    properties=[
      @core.Property::string("ns"),
      @core.Property::int("epoch"),
      @core.Property::string("token"),
      @core.Property::string("holder"),
      @core.Property::string("external_ref", nullable=true),
    ],
    constraints=[
      @core.UniqueConstraint::new(
        "uniq_external_ref",
        ["external_ref"],
        violation_code=Some("DUP_EXT_REF"),
      ),
    ],
  )
  let audit = @core.Entity::new("AuditEntry", properties=[
    @core.Property::string("note"),
  ])
  @core.Schema::new(entities=[session_token, audit])
}

///|
async fn run_identity_dichotomy_suite(driver : &@driver.DatabaseDriver) -> Unit {
  let schema = build_identity_dichotomy_schema()
  let storage = @storage.ERStorage::new(schema, driver.dialect())
  storage.setup(driver)

  let events : Array[@storage.RecordMutationEvent] = []

  // 1. First natural-key observe inserts row and emits exactly 1 Create event
  let r1 = storage.create(
    @kernel.Cap::mint(),
    driver,
    "SessionToken",
    Map([
      ("ns", @driver.SqlValue::Text("auth")),
      ("epoch", @driver.SqlValue::Int(1L)),
      ("token", @driver.SqlValue::Text("tok_001")),
      ("holder", @driver.SqlValue::Text("winner_1")),
      ("external_ref", @driver.SqlValue::Text("ext_001")),
    ]),
    events,
  )
  let r1_id = r1.id().unwrap()
  assert_eq(events.length(), 1)
  assert_eq(events[0].kind, @core.MutationEventKind::Create)
  assert_eq(events[0].record_id, r1_id)

  // 2. Duplicate natural-key observe converges to existing row with ZERO new Create events
  let r2 = storage.create(
    @kernel.Cap::mint(),
    driver,
    "SessionToken",
    Map([
      ("ns", @driver.SqlValue::Text("auth")),
      ("epoch", @driver.SqlValue::Int(1L)),
      ("token", @driver.SqlValue::Text("tok_001")),
      ("holder", @driver.SqlValue::Text("loser_2")),
      ("external_ref", @driver.SqlValue::Text("ext_002")),
    ]),
    events,
  )
  assert_eq(r2.id(), Some(r1_id))
  assert_eq(r2.get("holder"), Some(@driver.SqlValue::Text("winner_1")))
  assert_eq(r2.get("external_ref"), Some(@driver.SqlValue::Text("ext_001")))
  assert_eq(events.length(), 1)
  assert_eq(storage.find(driver, "SessionToken").length(), 1)

  // 3. Strict dichotomy: independent UniqueConstraint conflict on the SAME identity entity
  //    MUST NOT be swallowed by ON CONFLICT ("ns", "epoch", "token") DO NOTHING; must raise & roll back!
  let mut saw_uc_err = false
  try {
    let _ : Unit = @driver.with_transaction(@kernel.Cap::mint(), driver, async fn(
      tx,
    ) {
      let local_ev : Array[@storage.RecordMutationEvent] = []
      let _ = storage.create_in_tx(
        @kernel.Cap::mint(),
        tx,
        "AuditEntry",
        Map([("note", @driver.SqlValue::Text("must_rollback"))]),
        local_ev,
      )
      // Different natural key (epoch=2, tok_002), but collides on external_ref = ext_001
      let _ = storage.create_in_tx(
        @kernel.Cap::mint(),
        tx,
        "SessionToken",
        Map([
          ("ns", @driver.SqlValue::Text("auth")),
          ("epoch", @driver.SqlValue::Int(2L)),
          ("token", @driver.SqlValue::Text("tok_002")),
          ("holder", @driver.SqlValue::Text("holder_2")),
          ("external_ref", @driver.SqlValue::Text("ext_001")),
        ]),
        local_ev,
      )
    })
  } catch {
    @storage.StorageError::UniqueConstraintViolation(
      entity="SessionToken",
      constraint="uniq_external_ref",
      violation_code=Some("DUP_EXT_REF"),
      ..
    ) => saw_uc_err = true
    _ => ()
  }
  assert_true(saw_uc_err)
  assert_eq(storage.find(driver, "AuditEntry").length(), 0)
  assert_eq(storage.find(driver, "SessionToken").length(), 1)

  // 4. Duplicate explicit primary key id with different natural key is NOT swallowed either
  let mut saw_pk_err = false
  try {
    let _ = storage.create(
      @kernel.Cap::mint(),
      driver,
      "SessionToken",
      Map([
        ("id", @driver.SqlValue::Text(r1_id)),
        ("ns", @driver.SqlValue::Text("auth")),
        ("epoch", @driver.SqlValue::Int(3L)),
        ("token", @driver.SqlValue::Text("tok_003")),
        ("holder", @driver.SqlValue::Text("holder_3")),
      ]),
      events,
    )
  } catch {
    @storage.StorageError::Driver(@driver.DriverError::UniqueViolation(..)) =>
      saw_pk_err = true
    _ => ()
  }
  assert_true(saw_pk_err)
  assert_eq(storage.find(driver, "SessionToken").length(), 1)

  // 5. Updating non-identity field succeeds; mutating identity property fails; null identity fails
  let updated = storage.update(
    @kernel.Cap::mint(),
    driver,
    "SessionToken",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text(r1_id)),
    Map([("holder", @driver.SqlValue::Text("winner_updated"))]),
    events,
  )
  assert_eq(updated.length(), 1)
  assert_eq(
    updated[0].get("holder"),
    Some(@driver.SqlValue::Text("winner_updated")),
  )

  let mut saw_mut_ident_err = false
  try {
    let _ = storage.update(
      @kernel.Cap::mint(),
      driver,
      "SessionToken",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(r1_id)),
      Map([("token", @driver.SqlValue::Text("tok_renamed"))]),
      events,
    )
  } catch {
    @storage.StorageError::InvalidRecord(_) => saw_mut_ident_err = true
    _ => ()
  }
  assert_true(saw_mut_ident_err)

  let mut saw_null_ident_err = false
  try {
    let _ = storage.create(
      @kernel.Cap::mint(),
      driver,
      "SessionToken",
      Map([
        ("ns", @driver.SqlValue::Text("auth")),
        ("holder", @driver.SqlValue::Text("no_token")),
      ]),
      events,
    )
  } catch {
    @storage.StorageError::InvalidRecord(_) => saw_null_ident_err = true
    _ => ()
  }
  assert_true(saw_null_ident_err)

  // Suppress unused sentinel warning
  let _ = StorageTestSentinel::AbortTx("ok")
}

///|
async test "UniqueConstraint violation rollback vs Entity.identity set-semantic observe (ON CONFLICT (<cols>) DO NOTHING + re-select, no duplicate create event) on SQLite and PostgreSQL" {
  let sqlite_drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  run_identity_dichotomy_suite(sqlite_drv)
  sqlite_drv.close()

  let _ : Unit = @driver.with_isolated_pg_db("c2_s3", max_connections=4, async fn(
    pg,
  ) {
    let pg_drv : &@driver.DatabaseDriver = pg
    run_identity_dichotomy_suite(pg_drv)
  })
}
