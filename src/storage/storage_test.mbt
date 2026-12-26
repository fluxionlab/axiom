///|
fn build_blog_schema() -> @core.Schema raise @core.SchemaError {
  let user = @core.Entity::new(
    "User",
    properties=[
      @core.Property::string("name"),
      @core.Property::string("email", nullable=true),
      @core.Property::boolean(
        "active",
        default_value=Some(@core.DefaultValueSpec::literal(Json::boolean(true))),
      ),
    ],
    constraints=[@core.UniqueConstraint::new("unique_email", ["email"])],
  )
  let profile = @core.Entity::new("Profile", properties=[
    @core.Property::string("bio"),
  ])
  let post = @core.Entity::new("Post", properties=[
    @core.Property::string("title"),
    @core.Property::int("likes", nullable=true),
    @core.Property::boolean("published", nullable=true),
  ])
  let tag = @core.Entity::new("Tag", properties=[
    @core.Property::string("label"),
    @core.Property::boolean("featured", nullable=true),
  ])

  let post_author = @core.Relation::new(
    name=Some("Post_author_posts_User"),
    source="Post",
    source_property="author",
    target="User",
    target_property="posts",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let user_profile = @core.Relation::new(
    name=Some("Profile_owner_profile_User"),
    source="Profile",
    source_property="owner",
    target="User",
    target_property="profile",
    cardinality=@core.Cardinality::OneToOne,
  )
  let user_reviewed = @core.Relation::new(
    name=Some("User_reviewed_reviewer_Post"),
    source="User",
    source_property="reviewed",
    target="Post",
    target_property="reviewer",
    cardinality=@core.Cardinality::OneToMany,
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
  let user_manager = @core.Relation::new(
    name=Some("User_manager_reports_User"),
    source="User",
    source_property="manager",
    target="User",
    target_property="reports",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let user_friends = @core.Relation::new(
    name=Some("User_friends_User"),
    source="User",
    source_property="friends",
    target="User",
    target_property="friends",
    cardinality=@core.Cardinality::ManyToMany,
    is_symmetric=true,
  )

  @core.Schema::new(entities=[user, profile, post, tag], relations=[
    post_author, user_profile, user_reviewed, post_tags, user_manager, user_friends,
  ])
}

///|
async test "ERStorage compiles acyclic relation table map and sets up inline FK and join tables idempotently" {
  let schema = build_blog_schema()
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let storage = @storage.ERStorage::new(schema, driver.dialect())

  // Verify acyclic EntityToTableMap layouts and inline FK columns
  let post_map = storage
    .table_map(@kernel.Cap::mint())
    .get_entity("Post")
    .unwrap()
  let author_col = post_map.column_by_property.get("author").unwrap()
  assert_eq(author_col.column_name, "fk_author_id")
  assert_true(author_col.is_foreign_key)
  assert_eq(author_col.references_table, Some("User"))

  let reviewer_col = post_map.column_by_property.get("reviewer").unwrap()
  assert_eq(reviewer_col.column_name, "fk_reviewer_id")
  assert_true(reviewer_col.is_foreign_key)
  assert_eq(reviewer_col.references_table, Some("User"))

  let profile_map = storage
    .table_map(@kernel.Cap::mint())
    .get_entity("Profile")
    .unwrap()
  let owner_col = profile_map.column_by_property.get("owner").unwrap()
  assert_eq(owner_col.column_name, "fk_owner_id")

  let tags_rel = storage
    .table_map(@kernel.Cap::mint())
    .get_relation("Post_tags_posts_Tag")
    .unwrap()
  assert_eq(
    tags_rel.layout,
    @storage.RelationLayout::JoinTable(
      table_name="rel_Post_tags_posts_Tag",
      source_column="source_id",
      target_column="target_id",
    ),
  )

  // Verify endpoints on both directions
  let ep_post_author = storage
    .table_map(@kernel.Cap::mint())
    .get_relation_endpoint("Post", "author")
    .unwrap()
  assert_eq(ep_post_author.target_entity, "User")
  assert_eq(ep_post_author.is_to_many, false)
  let ep_user_posts = storage
    .table_map(@kernel.Cap::mint())
    .get_relation_endpoint("User", "posts")
    .unwrap()
  assert_eq(ep_user_posts.target_entity, "Post")
  assert_eq(ep_user_posts.is_to_many, true)

  // Setup twice to confirm full idempotency
  storage.setup(driver)
  storage.setup(driver)

  // Verify physical tables exist in SQLite sqlite_master
  let tables = driver.query(
    "SELECT name FROM sqlite_master WHERE type = 'table' ORDER BY name ASC",
    [],
  )
  let table_names : Array[String] = []
  for row in tables {
    match row.get("name") {
      Some(@driver.SqlValue::Text(s)) => table_names.push(s)
      _ => ()
    }
  }
  assert_true(table_names.contains("User"))
  assert_true(table_names.contains("Profile"))
  assert_true(table_names.contains("Post"))
  assert_true(table_names.contains("Tag"))
  assert_true(table_names.contains(@core.interaction_event_entity_name))
  assert_true(table_names.contains("rel_Post_tags_posts_Tag"))
  assert_true(table_names.contains("rel_User_friends_User"))

  // Verify OneToOne unique index rejects two Profiles for the same User, while allowing multiple NULLs
  let events : Array[@storage.RecordMutationEvent] = []
  let alice_data : Map[String, @driver.SqlValue] = Map([])
  alice_data.set("name", @driver.SqlValue::Text("Alice"))
  alice_data.set("email", @driver.SqlValue::Text("alice@example.com"))
  let alice = storage.create(
    @kernel.Cap::mint(),
    driver,
    "User",
    alice_data,
    events,
  )
  let alice_id = alice.id().unwrap()

  let p1 : Map[String, @driver.SqlValue] = Map([])
  p1.set("bio", @driver.SqlValue::Text("Primary bio"))
  p1.set("owner", @driver.SqlValue::Text(alice_id))
  let _ = storage.create(@kernel.Cap::mint(), driver, "Profile", p1, events)

  let mut saw_one_to_one_unique = false
  let p2 : Map[String, @driver.SqlValue] = Map([])
  p2.set("bio", @driver.SqlValue::Text("Duplicate owner bio"))
  p2.set("owner", @driver.SqlValue::Text(alice_id))
  try {
    let _ = storage.create(@kernel.Cap::mint(), driver, "Profile", p2, events)
  } catch {
    @storage.StorageError::Driver(@driver.DriverError::UniqueViolation(..)) =>
      saw_one_to_one_unique = true
    _ => ()
  }
  assert_true(saw_one_to_one_unique)

  // Multiple Profiles with NULL owner are allowed
  let orphan1 : Map[String, @driver.SqlValue] = Map([])
  orphan1.set("bio", @driver.SqlValue::Text("Unbound 1"))
  let orphan2 : Map[String, @driver.SqlValue] = Map([])
  orphan2.set("bio", @driver.SqlValue::Text("Unbound 2"))
  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Profile",
    orphan1,
    events,
  )
  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Profile",
    orphan2,
    events,
  )
  assert_eq(storage.find(driver, "Profile").length(), 3)

  // ForeignKey constraint rejects dangling inline FK reference and rolls back without leaking events
  let events_before_fk = events.length()
  let bad_post : Map[String, @driver.SqlValue] = Map([])
  bad_post.set("title", @driver.SqlValue::Text("Dangling"))
  bad_post.set("author", @driver.SqlValue::Text("nonexistent_user"))
  let mut saw_fk_err = false
  try {
    let _ = storage.create(
      @kernel.Cap::mint(),
      driver,
      "Post",
      bad_post,
      events,
    )
  } catch {
    @storage.StorageError::Driver(@driver.DriverError::ForeignKeyViolation(..)) =>
      saw_fk_err = true
    _ => ()
  }
  assert_true(saw_fk_err)
  assert_eq(events.length(), events_before_fk)
  driver.close()
}

///|
async test "ERStorage MatchExp supports In, empty In, NULL semantics, nested booleans, and one-level relation EXISTS" {
  let schema = build_blog_schema()
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let storage = @storage.ERStorage::new(schema, driver.dialect())
  storage.setup(driver)
  let events : Array[@storage.RecordMutationEvent] = []

  // Seed users (with self-relation manager + symmetric friends)
  let u1_data : Map[String, @driver.SqlValue] = Map([
    ("id", @driver.SqlValue::Text("u1")),
    ("name", @driver.SqlValue::Text("Alice")),
    ("active", @driver.SqlValue::Bool(true)),
  ])
  let u2_data : Map[String, @driver.SqlValue] = Map([
    ("id", @driver.SqlValue::Text("u2")),
    ("name", @driver.SqlValue::Text("Bob")),
    ("active", @driver.SqlValue::Bool(false)),
    ("manager", @driver.SqlValue::Text("u1")),
  ])
  let u3_data : Map[String, @driver.SqlValue] = Map([
    ("id", @driver.SqlValue::Text("u3")),
    ("name", @driver.SqlValue::Text("Carol")),
    ("active", @driver.SqlValue::Bool(true)),
  ])
  let _ = storage.create(@kernel.Cap::mint(), driver, "User", u1_data, events)
  let _ = storage.create(@kernel.Cap::mint(), driver, "User", u2_data, events)
  let _ = storage.create(@kernel.Cap::mint(), driver, "User", u3_data, events)
  let _ = storage.create_relation(
    @kernel.Cap::mint(),
    driver,
    "User_friends_User",
    "u1",
    "u2",
    events,
  )

  // Seed posts with varied likes (10, 2, NULL) and relations
  let p1_data : Map[String, @driver.SqlValue] = Map([
    ("id", @driver.SqlValue::Text("p1")),
    ("title", @driver.SqlValue::Text("Alpha")),
    ("likes", @driver.SqlValue::Int(10L)),
    ("published", @driver.SqlValue::Bool(true)),
    ("author", @driver.SqlValue::Text("u1")),
    ("reviewer", @driver.SqlValue::Text("u3")),
  ])
  let p2_data : Map[String, @driver.SqlValue] = Map([
    ("id", @driver.SqlValue::Text("p2")),
    ("title", @driver.SqlValue::Text("Beta")),
    ("likes", @driver.SqlValue::Int(2L)),
    ("published", @driver.SqlValue::Bool(false)),
    ("author", @driver.SqlValue::Text("u2")),
  ])
  let p3_data : Map[String, @driver.SqlValue] = Map([
    ("id", @driver.SqlValue::Text("p3")),
    ("title", @driver.SqlValue::Text("Gamma")),
    ("published", @driver.SqlValue::Bool(true)),
  ])
  let _ = storage.create(@kernel.Cap::mint(), driver, "Post", p1_data, events)
  let _ = storage.create(@kernel.Cap::mint(), driver, "Post", p2_data, events)
  let _ = storage.create(@kernel.Cap::mint(), driver, "Post", p3_data, events)

  // Seed tags and n:n links
  let t1_data : Map[String, @driver.SqlValue] = Map([
    ("id", @driver.SqlValue::Text("t1")),
    ("label", @driver.SqlValue::Text("moonbit")),
    ("featured", @driver.SqlValue::Bool(true)),
  ])
  let t2_data : Map[String, @driver.SqlValue] = Map([
    ("id", @driver.SqlValue::Text("t2")),
    ("label", @driver.SqlValue::Text("sql")),
    ("featured", @driver.SqlValue::Bool(false)),
  ])
  let _ = storage.create(@kernel.Cap::mint(), driver, "Tag", t1_data, events)
  let _ = storage.create(@kernel.Cap::mint(), driver, "Tag", t2_data, events)
  let _ = storage.create_relation(
    @kernel.Cap::mint(),
    driver,
    "Post_tags_posts_Tag",
    "p1",
    "t1",
    events,
    properties=Map([("weight", @driver.SqlValue::Int(100L))]),
  )
  let _ = storage.create_relation(
    @kernel.Cap::mint(),
    driver,
    "Post_tags_posts_Tag",
    "p1",
    "t2",
    events,
    properties=Map([("weight", @driver.SqlValue::Int(50L))]),
  )
  let _ = storage.create_relation(
    @kernel.Cap::mint(),
    driver,
    "Post_tags_posts_Tag",
    "p2",
    "t2",
    events,
  )

  // 1. In([]) returns 0 rows; Not(In([])) returns all 3 rows including NULL likes
  assert_eq(
    storage
    .find(driver, "Post", match_exp=@storage.MatchExp::In("likes", []))
    .length(),
    0,
  )
  assert_eq(
    storage
    .find(
      driver,
      "Post",
      match_exp=@storage.MatchExp::Not(@storage.MatchExp::In("likes", [])),
    )
    .length(),
    3,
  )

  // 1b. Exercise all remaining core scalar MatchExp operators (Ne, Gt, Lt, Lte, IsNull, IsNotNull, Or, Eq/Ne Null)
  assert_eq(
    storage
    .find(
      driver,
      "Post",
      match_exp=@storage.MatchExp::Ne("title", @driver.SqlValue::Text("Beta")),
    )
    .map(fn(r) { r.id().unwrap() }),
    ["p1", "p3"],
  )
  assert_eq(
    storage
    .find(
      driver,
      "Post",
      match_exp=@storage.MatchExp::Gt("likes", @driver.SqlValue::Int(2L)),
    )
    .map(fn(r) { r.id().unwrap() }),
    ["p1"],
  )
  assert_eq(
    storage
    .find(
      driver,
      "Post",
      match_exp=@storage.MatchExp::Lt("likes", @driver.SqlValue::Int(10L)),
    )
    .map(fn(r) { r.id().unwrap() }),
    ["p2"],
  )
  assert_eq(
    storage
    .find(
      driver,
      "Post",
      match_exp=@storage.MatchExp::Lte("likes", @driver.SqlValue::Int(10L)),
    )
    .map(fn(r) { r.id().unwrap() }),
    ["p1", "p2"],
  )
  assert_eq(
    storage
    .find(driver, "Post", match_exp=@storage.MatchExp::IsNull("likes"))
    .map(fn(r) { r.id().unwrap() }),
    ["p3"],
  )
  assert_eq(
    storage
    .find(driver, "Post", match_exp=@storage.MatchExp::IsNotNull("likes"))
    .map(fn(r) { r.id().unwrap() }),
    ["p1", "p2"],
  )
  assert_eq(
    storage
    .find(
      driver,
      "Post",
      match_exp=@storage.MatchExp::Or(
        @storage.MatchExp::Eq("likes", @driver.SqlValue::Null),
        @storage.MatchExp::Eq("title", @driver.SqlValue::Text("Alpha")),
      ),
    )
    .map(fn(r) { r.id().unwrap() }),
    ["p1", "p3"],
  )
  assert_eq(
    storage
    .find(
      driver,
      "Post",
      match_exp=@storage.MatchExp::Ne("likes", @driver.SqlValue::Null),
    )
    .map(fn(r) { r.id().unwrap() }),
    ["p1", "p2"],
  )

  // 2. Strict SQL Kleene 3-valued NULL semantics for IN / NOT IN with NULL list elements
  // 10 IN (10, NULL) => TRUE (p1); 2 IN (10, NULL) => UNKNOWN (p2); NULL IN (10, NULL) => UNKNOWN (p3)
  let in_10_or_null = storage.find(
    driver,
    "Post",
    match_exp=@storage.MatchExp::In("likes", [
      @driver.SqlValue::Int(10L),
      @driver.SqlValue::Null,
    ]),
  )
  assert_eq(in_10_or_null.map(fn(r) { r.id().unwrap() }), ["p1"])

  // NOT (likes IN (10, NULL)): 10 => FALSE, 2 => UNKNOWN, NULL => UNKNOWN
  let not_in_10_or_null = storage.find(
    driver,
    "Post",
    match_exp=@storage.MatchExp::Not(
      @storage.MatchExp::In("likes", [
        @driver.SqlValue::Int(10L),
        @driver.SqlValue::Null,
      ]),
    ),
  )
  assert_eq(not_in_10_or_null.map(fn(r) { r.id().unwrap() }), [])

  // Standard SQL 3-valued logic: NOT (likes IN (10)) excludes NULL likes (p3)
  let not_in_10 = storage.find(
    driver,
    "Post",
    match_exp=@storage.MatchExp::Not(
      @storage.MatchExp::In("likes", [@driver.SqlValue::Int(10L)]),
    ),
  )
  assert_eq(not_in_10.map(fn(r) { r.id().unwrap() }), ["p2"])

  // In([Null]): col IN (NULL) evaluates to UNKNOWN for every row (including NULL likes)
  let in_only_null = storage.find(
    driver,
    "Post",
    match_exp=@storage.MatchExp::In("likes", [@driver.SqlValue::Null]),
  )
  assert_eq(in_only_null.map(fn(r) { r.id().unwrap() }), [])

  // 3. One-level RelationMatch EXISTS on n:1 (Post -> author) and reverse (User -> posts)
  let posts_by_active_author = storage.find(
    driver,
    "Post",
    match_exp=@storage.MatchExp::RelationMatch(
      "author",
      @storage.MatchExp::Eq("active", @driver.SqlValue::Bool(true)),
    ),
  )
  assert_eq(posts_by_active_author.map(fn(r) { r.id().unwrap() }), ["p1"])

  let users_with_popular_posts = storage.find(
    driver,
    "User",
    match_exp=@storage.MatchExp::RelationMatch(
      "posts",
      @storage.MatchExp::Gte("likes", @driver.SqlValue::Int(5L)),
    ),
  )
  assert_eq(users_with_popular_posts.map(fn(r) { r.id().unwrap() }), ["u1"])

  // Users with NO posts (NOT EXISTS includes u3 cleanly)
  let users_without_posts = storage.find(
    driver,
    "User",
    match_exp=@storage.MatchExp::Not(
      @storage.MatchExp::RelationMatch("posts", @storage.MatchExp::All),
    ),
  )
  assert_eq(users_without_posts.map(fn(r) { r.id().unwrap() }), ["u3"])

  // 4. One-level RelationMatch on 1:n (User -> reviewed and Post -> reviewer)
  let reviewers = storage.find(
    driver,
    "User",
    match_exp=@storage.MatchExp::RelationMatch(
      "reviewed",
      @storage.MatchExp::Eq("title", @driver.SqlValue::Text("Alpha")),
    ),
  )
  assert_eq(reviewers.map(fn(r) { r.id().unwrap() }), ["u3"])

  // 5. One-level RelationMatch on n:n join table in BOTH directions (Post -> tags, Tag -> posts)
  let featured_tagged_posts = storage.find(
    driver,
    "Post",
    match_exp=@storage.MatchExp::RelationMatch(
      "tags",
      @storage.MatchExp::Eq("featured", @driver.SqlValue::Bool(true)),
    ),
  )
  assert_eq(featured_tagged_posts.map(fn(r) { r.id().unwrap() }), ["p1"])

  let posts_without_moonbit_tag = storage.find(
    driver,
    "Post",
    match_exp=@storage.MatchExp::Not(
      @storage.MatchExp::RelationMatch(
        "tags",
        @storage.MatchExp::Eq("label", @driver.SqlValue::Text("moonbit")),
      ),
    ),
  )
  assert_eq(posts_without_moonbit_tag.map(fn(r) { r.id().unwrap() }), [
    "p2", "p3",
  ])

  let tags_on_beta = storage.find(
    driver,
    "Tag",
    match_exp=@storage.MatchExp::RelationMatch(
      "posts",
      @storage.MatchExp::Eq("title", @driver.SqlValue::Text("Beta")),
    ),
  )
  assert_eq(tags_on_beta.map(fn(r) { r.id().unwrap() }), ["t2"])

  // 6. Self-relation n:1 (manager/reports) and symmetric n:n (friends)
  let reports_of_alice = storage.find(
    driver,
    "User",
    match_exp=@storage.MatchExp::RelationMatch(
      "manager",
      @storage.MatchExp::Eq("name", @driver.SqlValue::Text("Alice")),
    ),
  )
  assert_eq(reports_of_alice.map(fn(r) { r.id().unwrap() }), ["u2"])

  let friends_of_bob = storage.find(
    driver,
    "User",
    match_exp=@storage.MatchExp::RelationMatch(
      "friends",
      @storage.MatchExp::Eq("name", @driver.SqlValue::Text("Bob")),
    ),
  )
  assert_eq(friends_of_bob.map(fn(r) { r.id().unwrap() }), ["u1"])

  driver.close()
}

///|
async test "ERStorage AttributeQuery Tree hydrates n:1, 1:1, 1:n, and n:n relations with subset projections and empty relations" {
  let schema = build_blog_schema()
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let storage = @storage.ERStorage::new(schema, driver.dialect())
  storage.setup(driver)
  let events : Array[@storage.RecordMutationEvent] = []

  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "User",
    Map([
      ("id", @driver.SqlValue::Text("u1")),
      ("name", @driver.SqlValue::Text("Alice")),
    ]),
    events,
  )
  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "User",
    Map([
      ("id", @driver.SqlValue::Text("u2")),
      ("name", @driver.SqlValue::Text("Bob")),
    ]),
    events,
  )
  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Profile",
    Map([
      ("id", @driver.SqlValue::Text("prof1")),
      ("bio", @driver.SqlValue::Text("Alice Bio")),
      ("owner", @driver.SqlValue::Text("u1")),
    ]),
    events,
  )
  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Post",
    Map([
      ("id", @driver.SqlValue::Text("p1")),
      ("title", @driver.SqlValue::Text("First")),
      ("author", @driver.SqlValue::Text("u1")),
    ]),
    events,
  )
  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Post",
    Map([
      ("id", @driver.SqlValue::Text("p2")),
      ("title", @driver.SqlValue::Text("Orphan")),
    ]),
    events,
  )
  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Tag",
    Map([
      ("id", @driver.SqlValue::Text("t1")),
      ("label", @driver.SqlValue::Text("featured-tag")),
      ("featured", @driver.SqlValue::Bool(true)),
    ]),
    events,
  )
  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Tag",
    Map([
      ("id", @driver.SqlValue::Text("t2")),
      ("label", @driver.SqlValue::Text("normal-tag")),
      ("featured", @driver.SqlValue::Bool(false)),
    ]),
    events,
  )
  let _ = storage.create_relation(
    @kernel.Cap::mint(),
    driver,
    "Post_tags_posts_Tag",
    "p1",
    "t1",
    events,
  )
  let _ = storage.create_relation(
    @kernel.Cap::mint(),
    driver,
    "Post_tags_posts_Tag",
    "p1",
    "t2",
    events,
  )

  // AttributeQuery::Fields(["*"]) returns all columns including normalized Bool and inline FK
  let all_star = storage.find(
    driver,
    "User",
    query=@storage.AttributeQuery::Fields(["*"]),
  )
  assert_eq(all_star.length(), 2)
  assert_eq(all_star[0].get("active"), Some(@driver.SqlValue::Bool(true)))

  // Tree query on Post omitting "id" and "author" from parent fields, hydrating both n:1 author and n:n tags
  let posts = storage.find(
    driver,
    "Post",
    query=@storage.AttributeQuery::Tree(fields=["title"], relations=[
      @storage.RelationQuery::new("author", fields=["name"]),
      @storage.RelationQuery::new("tags", fields=["label"]),
    ]),
  )
  assert_eq(posts.length(), 2)
  // Parent projection strictly contains only "title"
  assert_eq(posts[0].get("title"), Some(@driver.SqlValue::Text("First")))
  assert_eq(posts[0].get("id"), None)
  assert_eq(posts[0].get("author"), None)
  // p1 has author Alice and 2 tags
  let p1_author = posts[0].get_related_one("author").unwrap()
  assert_eq(p1_author.get("name"), Some(@driver.SqlValue::Text("Alice")))
  assert_eq(p1_author.get("id"), None)
  let p1_tags = posts[0].get_related_many("tags").unwrap()
  assert_eq(p1_tags.length(), 2)
  assert_eq(p1_tags.map(fn(t) { t.get("label").unwrap() }), [
    @driver.SqlValue::Text("featured-tag"),
    @driver.SqlValue::Text("normal-tag"),
  ])
  // p2 has NULL author -> One(None) and 0 tags -> Many([])
  assert_eq(
    posts[1].get_relation("author"),
    Some(@storage.HydratedRelation::One(None)),
  )
  assert_eq(posts[1].get_related_one("author"), None)
  assert_eq(
    posts[1].get_relation("tags"),
    Some(@storage.HydratedRelation::Many([])),
  )
  assert_eq(posts[1].get_related_many("tags"), Some([]))

  // Filtered relation hydration on Post.tags
  let p1_featured_only = storage
    .find_one(
      driver,
      "Post",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("p1")),
      query=@storage.AttributeQuery::Tree(fields=["*"], relations=[
        @storage.RelationQuery::new(
          "tags",
          fields=["id", "label"],
          match_exp=@storage.MatchExp::Eq(
            "featured",
            @driver.SqlValue::Bool(true),
          ),
        ),
      ]),
    )
    .unwrap()
  let feat_tags = p1_featured_only.get_related_many("tags").unwrap()
  assert_eq(feat_tags.length(), 1)
  assert_eq(feat_tags[0].id(), Some("t1"))

  // Tree query on User hydrating 1:n reverse posts and 1:1 reverse profile
  let users = storage.find(
    driver,
    "User",
    query=@storage.AttributeQuery::Tree(fields=["id", "name"], relations=[
      @storage.RelationQuery::new("posts", fields=["id", "title"]),
      @storage.RelationQuery::new("profile", fields=["bio"]),
    ]),
  )
  assert_eq(users.length(), 2)
  assert_eq(users[0].get_related_many("posts").unwrap().length(), 1)
  assert_eq(
    users[0].get_related_one("profile").unwrap().get("bio"),
    Some(@driver.SqlValue::Text("Alice Bio")),
  )
  // Bob has 0 posts and no profile
  assert_eq(users[1].get_related_many("posts"), Some([]))
  assert_eq(
    users[1].get_relation("profile"),
    Some(@storage.HydratedRelation::One(None)),
  )

  // Tree query on Tag hydrating reverse n:n posts, and symmetric n:n friends hydration
  let tags_with_posts = storage.find(
    driver,
    "Tag",
    query=@storage.AttributeQuery::Tree(fields=["id", "label"], relations=[
      @storage.RelationQuery::new("posts", fields=["id", "title"]),
    ]),
  )
  assert_eq(tags_with_posts.length(), 2)
  assert_eq(tags_with_posts[0].get_related_many("posts").unwrap().length(), 1)
  assert_eq(
    tags_with_posts[0].get_related_many("posts").unwrap()[0].id(),
    Some("p1"),
  )

  let _ = storage.create_relation(
    @kernel.Cap::mint(),
    driver,
    "User_friends_User",
    "u1",
    "u2",
    events,
  )
  let users_friends = storage.find(
    driver,
    "User",
    query=@storage.AttributeQuery::Tree(fields=["id"], relations=[
      @storage.RelationQuery::new("friends", fields=["name"]),
    ]),
  )
  assert_eq(
    users_friends[0]
    .get_related_many("friends")
    .unwrap()
    .map(fn(r) { r.get("name").unwrap() }),
    [@driver.SqlValue::Text("Bob")],
  )
  assert_eq(
    users_friends[1]
    .get_related_many("friends")
    .unwrap()
    .map(fn(r) { r.get("name").unwrap() }),
    [@driver.SqlValue::Text("Alice")],
  )

  // Empty parent result with valid Tree query cleanly returns []
  assert_eq(
    storage
    .find(
      driver,
      "Post",
      match_exp=@storage.MatchExp::Eq("title", @driver.SqlValue::Text("None")),
      query=@storage.AttributeQuery::Tree(fields=["*"], relations=[
        @storage.RelationQuery::new("author"),
        @storage.RelationQuery::new("tags"),
      ]),
    )
    .length(),
    0,
  )

  driver.close()
}

///|
async test "ERStorage emits exact before/after snapshots, normalized changed_keys, and consistent relation cascade events" {
  let schema = build_blog_schema()
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let storage = @storage.ERStorage::new(schema, driver.dialect())
  storage.setup(driver)
  let events : Array[@storage.RecordMutationEvent] = []

  // Create user (default active=true)
  let u1 = storage.create(
    @kernel.Cap::mint(),
    driver,
    "User",
    Map([
      ("id", @driver.SqlValue::Text("u1")),
      ("name", @driver.SqlValue::Text("Alice")),
    ]),
    events,
  )
  assert_eq(u1.get("active"), Some(@driver.SqlValue::Bool(true)))
  assert_eq(events.length(), 1)
  assert_eq(events[0].kind, @core.MutationEventKind::Create)
  assert_eq(events[0].old_record, None)
  assert_eq(
    events[0].record.bind(fn(r) { r.get("active") }),
    Some(@driver.SqlValue::Bool(true)),
  )

  // Updating active=Bool(true) (unchanged from SQLite stored 1) alongside name change:
  // changed_keys MUST contain ONLY ["name"], NOT "active"
  let updated_u1 = storage.update(
    @kernel.Cap::mint(),
    driver,
    "User",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("u1")),
    Map([
      ("active", @driver.SqlValue::Bool(true)),
      ("name", @driver.SqlValue::Text("Alice Cooper")),
    ]),
    events,
  )
  assert_eq(updated_u1.length(), 1)
  assert_eq(events.length(), 2)
  assert_eq(events[1].kind, @core.MutationEventKind::Update)
  assert_eq(events[1].changed_keys, ["name"])
  assert_eq(
    events[1].old_record.bind(fn(r) { r.get("name") }),
    Some(@driver.SqlValue::Text("Alice")),
  )
  assert_eq(
    events[1].old_record.bind(fn(r) { r.get("active") }),
    Some(@driver.SqlValue::Bool(true)),
  )
  assert_eq(
    events[1].record.bind(fn(r) { r.get("name") }),
    Some(@driver.SqlValue::Text("Alice Cooper")),
  )

  // Create post linked to u1, create tag, and link via n:n join table with property weight=42
  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Post",
    Map([
      ("id", @driver.SqlValue::Text("p1")),
      ("title", @driver.SqlValue::Text("Post 1")),
      ("author", @driver.SqlValue::Text("u1")),
    ]),
    events,
  )
  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Tag",
    Map([
      ("id", @driver.SqlValue::Text("t1")),
      ("label", @driver.SqlValue::Text("news")),
    ]),
    events,
  )
  let link_ev_idx = events.length()
  let link = storage.create_relation(
    @kernel.Cap::mint(),
    driver,
    "Post_tags_posts_Tag",
    "p1",
    "t1",
    events,
    properties=Map([("weight", @driver.SqlValue::Int(42L))]),
  )
  let link_id = link.id().unwrap()
  assert_eq(events[link_ev_idx].kind, @core.MutationEventKind::Create)
  assert_eq(events[link_ev_idx].record_name, "Post_tags_posts_Tag")
  assert_eq(events[link_ev_idx].record_id, link_id)
  assert_eq(events[link_ev_idx].old_record, None)
  assert_eq(
    events[link_ev_idx].record.bind(fn(r) { r.get("weight") }),
    Some(@driver.SqlValue::Int(42L)),
  )
  assert_eq(
    storage
    .find_relations(driver, "Post_tags_posts_Tag", source_id=Some("p1"))
    .length(),
    1,
  )

  // Duplicate n:n link fails with UniqueViolation without leaking uncommitted events
  let ev_before_dup = events.length()
  let mut saw_dup_link = false
  try {
    let _ = storage.create_relation(
      @kernel.Cap::mint(),
      driver,
      "Post_tags_posts_Tag",
      "p1",
      "t1",
      events,
    )
  } catch {
    @storage.StorageError::Driver(@driver.DriverError::UniqueViolation(..)) =>
      saw_dup_link = true
    _ => ()
  }
  assert_true(saw_dup_link)
  assert_eq(events.length(), ev_before_dup)

  // Inline FK create_relation / find_relations / delete_relation
  let inline_links = storage.find_relations(
    driver,
    "Post_author_posts_User",
    target_id=Some("u1"),
  )
  assert_eq(inline_links.length(), 1)
  assert_eq(
    inline_links[0].get("source_id"),
    Some(@driver.SqlValue::Text("p1")),
  )
  let _ = storage.delete_relation(
    @kernel.Cap::mint(),
    driver,
    "Post_author_posts_User",
    "p1",
    "u1",
    events,
  )
  assert_eq(
    storage
    .find_relations(driver, "Post_author_posts_User", target_id=Some("u1"))
    .length(),
    0,
  )
  let _ = storage.create_relation(
    @kernel.Cap::mint(),
    driver,
    "Post_author_posts_User",
    "p1",
    "u1",
    events,
  )
  assert_eq(
    storage
    .find_relations(driver, "Post_author_posts_User", target_id=Some("u1"))
    .length(),
    1,
  )

  // Explicit delete_relation emits Delete snapshot for join-table link
  let unlink_ev_idx = events.length()
  let removed_links = storage.delete_relation(
    @kernel.Cap::mint(),
    driver,
    "Post_tags_posts_Tag",
    "p1",
    "t1",
    events,
  )
  assert_eq(removed_links.length(), 1)
  assert_eq(events[unlink_ev_idx].kind, @core.MutationEventKind::Delete)
  assert_eq(events[unlink_ev_idx].record_name, "Post_tags_posts_Tag")
  assert_eq(events[unlink_ev_idx].record_id, link_id)
  assert_eq(events[unlink_ev_idx].record, None)
  assert_eq(
    events[unlink_ev_idx].old_record.bind(fn(r) { r.get("target_id") }),
    Some(@driver.SqlValue::Text("t1")),
  )

  // Re-link and verify deleting User unlinks Post.author (emitting Update) before deleting User (emitting Delete)
  let _ = storage.create_relation(
    @kernel.Cap::mint(),
    driver,
    "Post_tags_posts_Tag",
    "p1",
    "t1",
    events,
  )
  let before_user_del = events.length()
  let del_users = storage.delete(
    @kernel.Cap::mint(),
    driver,
    "User",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("u1")),
    events,
  )
  assert_eq(del_users.length(), 1)
  assert_eq(events.length(), before_user_del + 2)
  // First event: Post.author unlinked -> NULL
  assert_eq(events[before_user_del].kind, @core.MutationEventKind::Update)
  assert_eq(events[before_user_del].record_name, "Post")
  assert_eq(events[before_user_del].record_id, "p1")
  assert_eq(events[before_user_del].changed_keys, ["author"])
  assert_eq(
    events[before_user_del].old_record.bind(fn(r) { r.get("author") }),
    Some(@driver.SqlValue::Text("u1")),
  )
  assert_eq(
    events[before_user_del].record.bind(fn(r) { r.get("author") }),
    Some(@driver.SqlValue::Null),
  )
  // Second event: User deleted
  assert_eq(events[before_user_del + 1].kind, @core.MutationEventKind::Delete)
  assert_eq(events[before_user_del + 1].record_name, "User")
  assert_eq(events[before_user_del + 1].record_id, "u1")
  assert_eq(events[before_user_del + 1].record, None)

  // Deleting Post cascades cleanup of n:n join row with exact Delete event before Post Delete event
  let before_post_del = events.length()
  let _ = storage.delete(
    @kernel.Cap::mint(),
    driver,
    "Post",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("p1")),
    events,
  )
  assert_eq(events.length(), before_post_del + 2)
  assert_eq(events[before_post_del].kind, @core.MutationEventKind::Delete)
  assert_eq(events[before_post_del].record_name, "Post_tags_posts_Tag")
  assert_eq(events[before_post_del].record, None)
  assert_eq(
    events[before_post_del].old_record.bind(fn(r) { r.get("source_id") }),
    Some(@driver.SqlValue::Text("p1")),
  )
  assert_eq(events[before_post_del + 1].kind, @core.MutationEventKind::Delete)
  assert_eq(events[before_post_del + 1].record_name, "Post")
  assert_eq(events[before_post_del + 1].record_id, "p1")
  assert_eq(storage.find_relations(driver, "Post_tags_posts_Tag").length(), 0)

  driver.close()
}

///|
#cfg(target="native")
const REOPEN_TEST_TARGET : String = "native"

///|
#cfg(target="js")
const REOPEN_TEST_TARGET : String = "js"

///|
async test "ERStorage safely parameterizes SQL-injection payloads and avoids auto-ID collision across persistent reopen" {
  let schema = build_blog_schema()
  let db_path = "/tmp/axiom_storage_reopen_test_\{@driver.test_pg_wt_hash()}_\{REOPEN_TEST_TARGET}.db"
  let d1 : &@driver.DatabaseDriver = @driver.SqliteDriver::open(db_path)
  let s1 = @storage.ERStorage::new(schema, d1.dialect())
  s1.setup(d1)
  // Clear prior runs if temp file exists
  let cleanup_events : Array[@storage.RecordMutationEvent] = []
  let _ = s1.delete(
    @kernel.Cap::mint(),
    d1,
    "Profile",
    @storage.MatchExp::All,
    cleanup_events,
  )
  let _ = s1.delete(
    @kernel.Cap::mint(),
    d1,
    "Post",
    @storage.MatchExp::All,
    cleanup_events,
  )
  let _ = s1.delete(
    @kernel.Cap::mint(),
    d1,
    "Tag",
    @storage.MatchExp::All,
    cleanup_events,
  )
  let _ = s1.delete(
    @kernel.Cap::mint(),
    d1,
    "User",
    @storage.MatchExp::All,
    cleanup_events,
  )

  let events : Array[@storage.RecordMutationEvent] = []
  let evil_name = "Alice'; DROP TABLE \"Post\"; --"
  let evil_title = "Hello \"world\" 'quoted' \\slash\nline2 OR 1=1"
  let u = s1.create(
    @kernel.Cap::mint(),
    d1,
    "User",
    Map([("name", @driver.SqlValue::Text(evil_name))]),
    events,
  )
  let u_id = u.id().unwrap()
  let p = s1.create(
    @kernel.Cap::mint(),
    d1,
    "Post",
    Map([
      ("title", @driver.SqlValue::Text(evil_title)),
      ("author", @driver.SqlValue::Text(u_id)),
    ]),
    events,
  )
  let p_id = p.id().unwrap()

  // Query back via Eq, In, and RelationMatch with SQL-injection strings
  let found = s1.find(
    d1,
    "Post",
    match_exp=@storage.MatchExp::And(
      @storage.MatchExp::In("title", [@driver.SqlValue::Text(evil_title)]),
      @storage.MatchExp::RelationMatch(
        "author",
        @storage.MatchExp::Eq("name", @driver.SqlValue::Text(evil_name)),
      ),
    ),
    query=@storage.AttributeQuery::Tree(fields=["id", "title"], relations=[
      @storage.RelationQuery::new("author", fields=["name"]),
    ]),
  )
  assert_eq(found.length(), 1)
  assert_eq(found[0].id(), Some(p_id))
  assert_eq(found[0].get("title"), Some(@driver.SqlValue::Text(evil_title)))
  assert_eq(
    found[0].get_related_one("author").unwrap().get("name"),
    Some(@driver.SqlValue::Text(evil_name)),
  )
  d1.close()

  // Reopen persistent database with a brand-new ERStorage instance (without even calling setup)
  let d2 : &@driver.DatabaseDriver = @driver.SqliteDriver::open(db_path)
  let s2 = @storage.ERStorage::new(schema, d2.dialect())
  let p_next = s2.create(
    @kernel.Cap::mint(),
    d2,
    "Post",
    Map([
      ("title", @driver.SqlValue::Text("After Reopen")),
      ("author", @driver.SqlValue::Text(u_id)),
    ]),
    events,
  )
  let p_next_id = p_next.id().unwrap()
  assert_true(p_next_id != p_id && p_next_id != u_id)
  assert_eq(s2.find(d2, "Post").length(), 2)
  d2.close()
}

///|
async test "ERStorage rejects unknown entity, property, relation, invalid query, and primary key mutation with typed StorageError" {
  let schema = build_blog_schema()
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let storage = @storage.ERStorage::new(schema, driver.dialect())
  storage.setup(driver)
  let events : Array[@storage.RecordMutationEvent] = []

  // 1. UnknownEntity
  let mut saw_unknown_entity = false
  try {
    let _ = storage.find(driver, "Ghost")
  } catch {
    @storage.StorageError::UnknownEntity(name) =>
      saw_unknown_entity = name == "Ghost"
    _ => ()
  }
  assert_true(saw_unknown_entity)

  // 2. UnknownProperty in MatchExp and AttributeQuery
  let mut saw_unknown_prop = false
  try {
    let _ = storage.find(
      driver,
      "User",
      match_exp=@storage.MatchExp::Eq("nope", @driver.SqlValue::Int(1L)),
    )
  } catch {
    @storage.StorageError::UnknownProperty(entity~, property~) =>
      saw_unknown_prop = entity == "User" && property == "nope"
    _ => ()
  }
  assert_true(saw_unknown_prop)

  // 3. UnknownRelation in MatchExp::RelationMatch and AttributeQuery::Tree (even on empty table)
  let mut saw_unknown_rel_match = false
  try {
    let _ = storage.find(
      driver,
      "Post",
      match_exp=@storage.MatchExp::RelationMatch(
        "phantom",
        @storage.MatchExp::All,
      ),
    )
  } catch {
    @storage.StorageError::UnknownRelation(owner~, relation~) =>
      saw_unknown_rel_match = owner == "Post" && relation == "phantom"
    _ => ()
  }
  assert_true(saw_unknown_rel_match)

  let mut saw_unknown_rel_tree = false
  try {
    let _ = storage.find(
      driver,
      "Post",
      query=@storage.AttributeQuery::Tree(fields=["*"], relations=[
        @storage.RelationQuery::new("phantom"),
      ]),
    )
  } catch {
    @storage.StorageError::UnknownRelation(owner~, relation~) =>
      saw_unknown_rel_tree = owner == "Post" && relation == "phantom"
    _ => ()
  }
  assert_true(saw_unknown_rel_tree)

  let mut saw_unknown_rel_link = false
  try {
    let _ = storage.create_relation(
      @kernel.Cap::mint(),
      driver,
      "NoSuchRel",
      "a",
      "b",
      events,
    )
  } catch {
    @storage.StorageError::UnknownRelation(relation~, ..) =>
      saw_unknown_rel_link = relation == "NoSuchRel"
    _ => ()
  }
  assert_true(saw_unknown_rel_link)

  // 4. InvalidQuery: empty Fields([]) and Gt(..., Null)
  let mut saw_empty_fields = false
  try {
    let _ = storage.find(
      driver,
      "User",
      query=@storage.AttributeQuery::Fields([]),
    )
  } catch {
    @storage.StorageError::InvalidQuery(_) => saw_empty_fields = true
    _ => ()
  }
  assert_true(saw_empty_fields)

  let mut saw_gt_null = false
  try {
    let _ = storage.find(
      driver,
      "Post",
      match_exp=@storage.MatchExp::Gt("likes", @driver.SqlValue::Null),
    )
  } catch {
    @storage.StorageError::InvalidQuery(_) => saw_gt_null = true
    _ => ()
  }
  assert_true(saw_gt_null)

  // 5. InvalidRecord: primary key mutation rejected
  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "User",
    Map([
      ("id", @driver.SqlValue::Text("u1")),
      ("name", @driver.SqlValue::Text("Alice")),
    ]),
    events,
  )
  let mut saw_pk_mutate = false
  try {
    let _ = storage.update(
      @kernel.Cap::mint(),
      driver,
      "User",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("u1")),
      Map([("id", @driver.SqlValue::Text("u2"))]),
      events,
    )
  } catch {
    @storage.StorageError::InvalidRecord(_) => saw_pk_mutate = true
    _ => ()
  }
  assert_true(saw_pk_mutate)

  // 6. RecordNotFound when linking inline FK for missing host record
  let mut saw_not_found = false
  try {
    let _ = storage.create_relation(
      @kernel.Cap::mint(),
      driver,
      "Post_author_posts_User",
      "missing_post",
      "u1",
      events,
    )
  } catch {
    @storage.StorageError::RecordNotFound(entity~, id~) =>
      saw_not_found = entity == "Post" && id == "missing_post"
    _ => ()
  }
  assert_true(saw_not_found)

  driver.close()
}
