///|
fn count_events_by_name_and_kind(
  events : Array[@storage.RecordMutationEvent],
  record_name : String,
  kind : @core.MutationEventKind,
) -> Int32 {
  let mut count = 0
  for ev in events {
    if ev.record_name == record_name && ev.kind == kind {
      count = count + 1
    }
  }
  count
}

///|
fn find_first_event(
  events : Array[@storage.RecordMutationEvent],
  record_name : String,
  kind : @core.MutationEventKind,
) -> @storage.RecordMutationEvent? {
  for ev in events {
    if ev.record_name == record_name && ev.kind == kind {
      return Some(ev)
    }
  }
  None
}

///|
fn build_m1_merged_entity_schema() -> @core.Schema raise @core.SchemaError {
  let customer = @core.Entity::new(
    "Customer",
    properties=[
      @core.Property::string("name"),
      @core.Property::string("email"),
      @core.Property::string(
        "customerLevel",
        default_value=Some(
          @core.DefaultValueSpec::literal(Json::string("bronze")),
        ),
      ),
      @core.Property::boolean(
        "isActive",
        default_value=Some(@core.DefaultValueSpec::literal(Json::boolean(true))),
      ),
    ],
    constraints=[@core.UniqueConstraint::new("uniq_cust_email", ["email"])],
  )
  let vendor = @core.Entity::new("Vendor", properties=[
    @core.Property::string("name", nullable=false),
    @core.Property::string("email", nullable=false),
    @core.Property::string("vendorCode", nullable=false),
    @core.Property::boolean(
      "isActive",
      default_value=Some(@core.DefaultValueSpec::literal(Json::boolean(false))),
    ),
  ])
  let employee = @core.Entity::new("Employee", properties=[
    @core.Property::string("name"),
    @core.Property::string("email"),
    @core.Property::string("employeeId"),
    @core.Property::string("department", nullable=true),
    @core.Property::boolean(
      "isActive",
      default_value=Some(@core.DefaultValueSpec::literal(Json::boolean(true))),
    ),
  ])
  let contact = @core.Entity::merged(
    "Contact",
    input_entities=["Customer", "Vendor", "Employee"],
    common_properties=[
      @core.Property::string("name"),
      @core.Property::string("email"),
    ],
  )
  let active_contact = @core.Entity::filtered(
    "ActiveContact",
    base_entity="Contact",
    match_exp=@core.BoolExp::atom(
      "isActive",
      @core.MatchOp::eq(Json::boolean(true)),
    ),
  )
  let gold_customer = @core.Entity::filtered(
    "GoldCustomer",
    base_entity="Customer",
    match_exp=@core.BoolExp::atom(
      "customerLevel",
      @core.MatchOp::eq(Json::string("gold")),
    ),
  )
  // Filtered-input MergedEntity tree (VipCustomer + Partner -> VipDirectory)
  let member_base = @core.Entity::new("MemberBase", properties=[
    @core.Property::string("label"),
    @core.Property::string("tier"),
  ])
  let vip_member = @core.Entity::filtered(
    "VipMember",
    base_entity="MemberBase",
    match_exp=@core.BoolExp::atom(
      "tier",
      @core.MatchOp::eq(Json::string("vip")),
    ),
  )
  let partner = @core.Entity::new("Partner", properties=[
    @core.Property::string("label"),
    @core.Property::string("partnerCode"),
  ])
  let vip_directory = @core.Entity::merged("VipDirectory", input_entities=[
    "VipMember", "Partner",
  ])
  @core.Schema::new(entities=[
    customer, vendor, employee, contact, active_contact, gold_customer, member_base,
    vip_member, partner, vip_directory,
  ])
}

///|
async fn verify_m1_merged_entity_suite(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let schema = build_m1_merged_entity_schema()
  let storage = @storage.ERStorage::new(schema, driver.dialect())
  storage.setup(driver)

  // 1. Plain-input MergedEntity ("Contact") is the physical STI table; no virtual base created
  assert_true(
    storage.table_map(@kernel.Cap::mint()).get_entity("Contact") is Some(_),
  )
  assert_true(
    storage.table_map(@kernel.Cap::mint()).get_entity("__Contact_base") is None,
  )
  assert_true(
    storage.table_map(@kernel.Cap::mint()).is_abstract_entity("Contact"),
  )
  assert_true(
    storage.table_map(@kernel.Cap::mint()).is_abstract_entity("ActiveContact"),
  )
  assert_true(
    !storage.table_map(@kernel.Cap::mint()).is_abstract_entity("Customer"),
  )

  // 2. Direct create on abstract MergedEntity and FilteredEntity-over-MergedEntity MUST fail fast
  let abstract_create_err = try {
    let evs : Array[@storage.RecordMutationEvent] = []
    let _ = storage.create(
      @kernel.Cap::mint(),
      driver,
      "Contact",
      Map([
        ("name", @driver.SqlValue::Text("Nope")),
        ("email", @driver.SqlValue::Text("nope@x.com")),
      ]),
      evs,
    )
    false
  } catch {
    @storage.StorageError::InvalidRecord(_) => true
    _ => false
  }
  assert_true(abstract_create_err)

  let filtered_over_merged_create_err = try {
    let evs : Array[@storage.RecordMutationEvent] = []
    let _ = storage.create(
      @kernel.Cap::mint(),
      driver,
      "ActiveContact",
      Map([
        ("name", @driver.SqlValue::Text("Nope2")),
        ("email", @driver.SqlValue::Text("nope2@x.com")),
      ]),
      evs,
    )
    false
  } catch {
    @storage.StorageError::InvalidRecord(_) => true
    _ => false
  }
  assert_true(filtered_over_merged_create_err)

  // 3. Explicit __type on concrete input create MUST fail fast
  let explicit_type_err = try {
    let evs : Array[@storage.RecordMutationEvent] = []
    let _ = storage.create(
      @kernel.Cap::mint(),
      driver,
      "Customer",
      Map([
        ("name", @driver.SqlValue::Text("Spoof")),
        ("email", @driver.SqlValue::Text("spoof@x.com")),
        ("__type", @driver.SqlValue::Text("Vendor")),
      ]),
      evs,
    )
    false
  } catch {
    @storage.StorageError::InvalidRecord(_) => true
    _ => false
  }
  assert_true(explicit_type_err)

  // 4. Sibling column pollution on concrete input create MUST fail fast
  let sibling_create_err = try {
    let evs : Array[@storage.RecordMutationEvent] = []
    let _ = storage.create(
      @kernel.Cap::mint(),
      driver,
      "Customer",
      Map([
        ("name", @driver.SqlValue::Text("Polluted")),
        ("email", @driver.SqlValue::Text("polluted@x.com")),
        ("vendorCode", @driver.SqlValue::Text("V999")),
      ]),
      evs,
    )
    false
  } catch {
    @storage.StorageError::UnknownProperty(
      entity="Customer",
      property="vendorCode",
    ) => true
    _ => false
  }
  assert_true(sibling_create_err)

  // 5. Required non-nullable sibling property enforced on its own input (while nullable for siblings)
  let missing_req_err = try {
    let evs : Array[@storage.RecordMutationEvent] = []
    let _ = storage.create(
      @kernel.Cap::mint(),
      driver,
      "Vendor",
      Map([
        ("name", @driver.SqlValue::Text("NoCode")),
        ("email", @driver.SqlValue::Text("nocode@x.com")),
      ]),
      evs,
    )
    false
  } catch {
    @storage.StorageError::InvalidRecord(_) => true
    _ => false
  }
  assert_true(missing_req_err)

  // 6. Concrete input writes dispatch per-input defaults and stamp __type accurately
  let ev_c1 : Array[@storage.RecordMutationEvent] = []
  let c1 = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Customer",
    Map([
      ("name", @driver.SqlValue::Text("Alice")),
      ("email", @driver.SqlValue::Text("alice@example.com")),
    ]),
    ev_c1,
  )
  let c1_id = c1.id().unwrap()
  assert_eq(c1.get("__type"), Some(@driver.SqlValue::Text("Customer")))
  assert_eq(c1.get("customerLevel"), Some(@driver.SqlValue::Text("bronze")))
  assert_eq(c1.get("isActive"), Some(@driver.SqlValue::Bool(true)))
  // Events: Contact (physical), Customer (view), ActiveContact (view); NOT Vendor or GoldCustomer
  assert_eq(
    count_events_by_name_and_kind(
      ev_c1,
      "Contact",
      @core.MutationEventKind::Create,
    ),
    1,
  )
  assert_eq(
    count_events_by_name_and_kind(
      ev_c1,
      "Customer",
      @core.MutationEventKind::Create,
    ),
    1,
  )
  assert_eq(
    count_events_by_name_and_kind(
      ev_c1,
      "ActiveContact",
      @core.MutationEventKind::Create,
    ),
    1,
  )
  assert_eq(
    count_events_by_name_and_kind(
      ev_c1,
      "Vendor",
      @core.MutationEventKind::Create,
    ),
    0,
  )
  assert_eq(
    count_events_by_name_and_kind(
      ev_c1,
      "GoldCustomer",
      @core.MutationEventKind::Create,
    ),
    0,
  )

  let ev_v1 : Array[@storage.RecordMutationEvent] = []
  let v1 = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Vendor",
    Map([
      ("name", @driver.SqlValue::Text("Acme Corp")),
      // Same email as Customer is allowed because uniq_cust_email is scoped to __type='Customer'
      ("email", @driver.SqlValue::Text("alice@example.com")),
      ("vendorCode", @driver.SqlValue::Text("V001")),
    ]),
    ev_v1,
  )
  let v1_id = v1.id().unwrap()
  assert_eq(v1.get("__type"), Some(@driver.SqlValue::Text("Vendor")))
  assert_eq(v1.get("isActive"), Some(@driver.SqlValue::Bool(false)))
  assert_eq(
    count_events_by_name_and_kind(
      ev_v1,
      "ActiveContact",
      @core.MutationEventKind::Create,
    ),
    0,
  )

  // Duplicate Customer email still rejected by partial unique constraint
  let dup_cust_email = try {
    let evs : Array[@storage.RecordMutationEvent] = []
    let _ = storage.create(
      @kernel.Cap::mint(),
      driver,
      "Customer",
      Map([
        ("name", @driver.SqlValue::Text("Alice2")),
        ("email", @driver.SqlValue::Text("alice@example.com")),
      ]),
      evs,
    )
    false
  } catch {
    @storage.StorageError::UniqueConstraintViolation(..) => true
    _ => false
  }
  assert_true(dup_cust_email)

  let ev_e1 : Array[@storage.RecordMutationEvent] = []
  let e1 = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Employee",
    Map([
      ("name", @driver.SqlValue::Text("Bob")),
      ("email", @driver.SqlValue::Text("bob@company.com")),
      ("employeeId", @driver.SqlValue::Text("E001")),
      ("department", @driver.SqlValue::Text("Eng")),
    ]),
    ev_e1,
  )
  let e1_id = e1.id().unwrap()
  assert_eq(e1.get("__type"), Some(@driver.SqlValue::Text("Employee")))

  // 7. Unified query on Contact vs isolated concrete input queries vs FilteredEntity over MergedEntity
  let all_contacts = storage.find(
    driver,
    "Contact",
    modifier=Some(
      @storage.Modifier::new(order_by=[@storage.OrderBy::asc("name")]),
    ),
  )
  assert_eq(all_contacts.length(), 3)
  assert_eq(
    all_contacts[0].get("__type"),
    Some(@driver.SqlValue::Text("Vendor")),
  )
  assert_eq(
    all_contacts[1].get("__type"),
    Some(@driver.SqlValue::Text("Customer")),
  )
  assert_eq(
    all_contacts[2].get("__type"),
    Some(@driver.SqlValue::Text("Employee")),
  )
  assert_eq(storage.find(driver, "Customer").length(), 1)
  assert_eq(storage.find(driver, "Vendor").length(), 1)
  assert_eq(storage.find(driver, "Employee").length(), 1)
  assert_eq(storage.find(driver, "ActiveContact").length(), 2)

  // 8. Reject __type mutation via update (concrete input & abstract MergedEntity) and atomic CAS
  let upd_type_err = try {
    let evs : Array[@storage.RecordMutationEvent] = []
    let _ = storage.update(
      @kernel.Cap::mint(),
      driver,
      "Contact",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(c1_id)),
      Map([("__type", @driver.SqlValue::Text("Vendor"))]),
      evs,
    )
    false
  } catch {
    @storage.StorageError::InvalidRecord(_) => true
    _ => false
  }
  assert_true(upd_type_err)

  let atomic_type_err = try {
    let _ = storage.atomic_compare_and_set(
      @kernel.Cap::mint(),
      driver,
      @storage.AtomicTarget::RecordField(
        entity="Contact",
        record_id=c1_id,
        property="__type",
      ),
      @driver.SqlValue::Text("Customer"),
      @driver.SqlValue::Text("Vendor"),
    )
    false
  } catch {
    @storage.StorageError::InvalidRecord(_) => true
    _ => false
  }
  assert_true(atomic_type_err)

  // 9. Reject sibling column pollution on update BOTH via concrete input AND via abstract Contact!
  let sibling_upd_concrete_err = try {
    let evs : Array[@storage.RecordMutationEvent] = []
    let _ = storage.update(
      @kernel.Cap::mint(),
      driver,
      "Customer",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(c1_id)),
      Map([("vendorCode", @driver.SqlValue::Text("HACK"))]),
      evs,
    )
    false
  } catch {
    @storage.StorageError::UnknownProperty(
      entity="Customer",
      property="vendorCode",
    ) => true
    _ => false
  }
  assert_true(sibling_upd_concrete_err)

  let sibling_upd_abstract_err = try {
    let evs : Array[@storage.RecordMutationEvent] = []
    let _ = storage.update(
      @kernel.Cap::mint(),
      driver,
      "Contact",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(c1_id)),
      Map([("vendorCode", @driver.SqlValue::Text("HACK"))]),
      evs,
    )
    false
  } catch {
    @storage.StorageError::UnknownProperty(
      entity="Customer",
      property="vendorCode",
    ) => true
    _ => false
  }
  assert_true(sibling_upd_abstract_err)

  // Setting required Vendor property to Null via abstract Contact also fails fast
  let null_req_upd_err = try {
    let evs : Array[@storage.RecordMutationEvent] = []
    let _ = storage.update(
      @kernel.Cap::mint(),
      driver,
      "Contact",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(v1_id)),
      Map([("vendorCode", @driver.SqlValue::Null)]),
      evs,
    )
    false
  } catch {
    @storage.StorageError::InvalidRecord(_) => true
    _ => false
  }
  assert_true(null_req_upd_err)

  // 10. Valid update through Contact & Customer triggers exact FilteredEntity enter/stay/leave events
  let ev_upd_v : Array[@storage.RecordMutationEvent] = []
  let _ = storage.update(
    @kernel.Cap::mint(),
    driver,
    "Contact",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text(v1_id)),
    Map([("isActive", @driver.SqlValue::Bool(true))]),
    ev_upd_v,
  )
  assert_eq(
    count_events_by_name_and_kind(
      ev_upd_v,
      "Contact",
      @core.MutationEventKind::Update,
    ),
    1,
  )
  assert_eq(
    count_events_by_name_and_kind(
      ev_upd_v,
      "Vendor",
      @core.MutationEventKind::Update,
    ),
    1,
  )
  assert_eq(
    count_events_by_name_and_kind(
      ev_upd_v,
      "ActiveContact",
      @core.MutationEventKind::Create,
    ),
    1,
  )
  assert_eq(
    count_events_by_name_and_kind(
      ev_upd_v,
      "Customer",
      @core.MutationEventKind::Update,
    ),
    0,
  )
  assert_eq(storage.find(driver, "ActiveContact").length(), 3)

  let ev_upd_c : Array[@storage.RecordMutationEvent] = []
  let _ = storage.update(
    @kernel.Cap::mint(),
    driver,
    "Customer",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text(c1_id)),
    Map([("customerLevel", @driver.SqlValue::Text("gold"))]),
    ev_upd_c,
  )
  assert_eq(
    count_events_by_name_and_kind(
      ev_upd_c,
      "GoldCustomer",
      @core.MutationEventKind::Create,
    ),
    1,
  )
  assert_eq(storage.find(driver, "GoldCustomer").length(), 1)

  // 11. Delete via abstract Contact emits exact 1 physical + 1 concrete view + 1 ActiveContact delete
  let ev_del_e : Array[@storage.RecordMutationEvent] = []
  let _ = storage.delete(
    @kernel.Cap::mint(),
    driver,
    "Contact",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text(e1_id)),
    ev_del_e,
  )
  assert_eq(
    count_events_by_name_and_kind(
      ev_del_e,
      "Contact",
      @core.MutationEventKind::Delete,
    ),
    1,
  )
  assert_eq(
    count_events_by_name_and_kind(
      ev_del_e,
      "Employee",
      @core.MutationEventKind::Delete,
    ),
    1,
  )
  assert_eq(
    count_events_by_name_and_kind(
      ev_del_e,
      "ActiveContact",
      @core.MutationEventKind::Delete,
    ),
    1,
  )
  assert_eq(storage.find(driver, "Contact").length(), 2)

  // 12. Filtered-input MergedEntity ("VipDirectory" = VipMember | Partner):
  // MemberBase with tier='bronze' is NOT in VipMember or VipDirectory until promoted to 'vip'
  let ev_mb : Array[@storage.RecordMutationEvent] = []
  let mb = storage.create(
    @kernel.Cap::mint(),
    driver,
    "MemberBase",
    Map([
      ("label", @driver.SqlValue::Text("m1")),
      ("tier", @driver.SqlValue::Text("bronze")),
    ]),
    ev_mb,
  )
  let mb_id = mb.id().unwrap()
  assert_eq(storage.find(driver, "MemberBase").length(), 1)
  assert_eq(storage.find(driver, "VipMember").length(), 0)
  assert_eq(storage.find(driver, "VipDirectory").length(), 0)
  assert_eq(
    count_events_by_name_and_kind(
      ev_mb,
      "VipDirectory",
      @core.MutationEventKind::Create,
    ),
    0,
  )

  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Partner",
    Map([
      ("label", @driver.SqlValue::Text("p1")),
      ("partnerCode", @driver.SqlValue::Text("P1")),
    ]),
    [],
  )
  assert_eq(storage.find(driver, "VipDirectory").length(), 1)

  let ev_promote : Array[@storage.RecordMutationEvent] = []
  let _ = storage.update(
    @kernel.Cap::mint(),
    driver,
    "MemberBase",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text(mb_id)),
    Map([("tier", @driver.SqlValue::Text("vip"))]),
    ev_promote,
  )
  assert_eq(storage.find(driver, "VipMember").length(), 1)
  assert_eq(storage.find(driver, "VipDirectory").length(), 2)
  assert_eq(
    count_events_by_name_and_kind(
      ev_promote,
      "VipMember",
      @core.MutationEventKind::Create,
    ),
    1,
  )
  assert_eq(
    count_events_by_name_and_kind(
      ev_promote,
      "VipDirectory",
      @core.MutationEventKind::Create,
    ),
    1,
  )
}

///|
async test "MergedEntity STI discriminator, conflicts, anti-pollution and Filtered* views on SQLite" {
  let db = @driver.SqliteDriver::open_memory()
  verify_m1_merged_entity_suite(db)
  @driver.DatabaseDriver::close(db)
}

///|
async test "MergedEntity STI discriminator, conflicts, anti-pollution and Filtered* views on PostgreSQL" {
  @driver.with_isolated_pg_db("q03_c2_m1", async fn(pg) {
    verify_m1_merged_entity_suite(pg)
  })
}

///|
fn build_m2_merged_relation_schema() -> @core.Schema raise @core.SchemaError {
  let user = @core.Entity::new("User", properties=[
    @core.Property::string("username"),
  ])
  let post = @core.Entity::new("Post", properties=[
    @core.Property::string("title"),
  ])
  let likes = @core.Relation::new(
    name=Some("UserLikesPost"),
    source="User",
    source_property="likedPosts",
    target="Post",
    target_property="likedBy",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::int(
        "rating",
        default_value=Some(@core.DefaultValueSpec::literal(Json::number(5.0))),
      ),
    ],
  )
  let bookmarks = @core.Relation::new(
    name=Some("UserBookmarksPost"),
    source="User",
    source_property="bookmarkedPosts",
    target="Post",
    target_property="bookmarkedBy",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::string(
        "category",
        default_value=Some(
          @core.DefaultValueSpec::literal(Json::string("general")),
        ),
      ),
    ],
  )
  let shares = @core.Relation::new(
    name=Some("UserSharesPost"),
    source="User",
    source_property="sharedPosts",
    target="Post",
    target_property="sharedBy",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::string("platform", nullable=false),
      @core.Property::string("message", nullable=true),
    ],
  )
  let interacts = @core.Relation::merged(
    name="UserInteractsWithPost",
    input_relations=["UserLikesPost", "UserBookmarksPost", "UserSharesPost"],
    source="User",
    source_property="interactedPosts",
    target="Post",
    target_property="interactedByUsers",
    cardinality=@core.Cardinality::ManyToMany,
  )
  let high_rating = @core.Relation::filtered(
    name="HighRatingInteractions",
    base_relation="UserInteractsWithPost",
    source="User",
    source_property="highRatedPosts",
    target="Post",
    target_property="highRatedBy",
    cardinality=@core.Cardinality::ManyToMany,
    match_exp=@core.BoolExp::atom(
      "rating",
      @core.MatchOp::gte(Json::number(4.0)),
    ),
  )
  // Exclusive n:1 MergedRelation (verifies per-__type exclusive unique constraint)
  let primary_post = @core.Relation::new(
    name=Some("UserPrimaryPost"),
    source="User",
    source_property="primaryPost",
    target="Post",
    target_property="primaryUsers",
    cardinality=@core.Cardinality::ManyToOne,
    properties=[@core.Property::string("note", nullable=true)],
  )
  let pinned_post = @core.Relation::new(
    name=Some("UserPinnedPost"),
    source="User",
    source_property="pinnedPost",
    target="Post",
    target_property="pinnedUsers",
    cardinality=@core.Cardinality::ManyToOne,
    properties=[@core.Property::int("pinOrder", nullable=true)],
  )
  let featured_post = @core.Relation::merged(
    name="UserFeaturedPost",
    input_relations=["UserPrimaryPost", "UserPinnedPost"],
    source="User",
    source_property="featuredPost",
    target="Post",
    target_property="featuredUsers",
    cardinality=@core.Cardinality::ManyToOne,
  )
  // Symmetric MergedRelation (verifies per-__type symmetric dedup)
  let friend_rel = @core.Relation::new(
    name=Some("UserFriend"),
    source="User",
    source_property="friends",
    target="User",
    target_property="friends",
    cardinality=@core.Cardinality::ManyToMany,
    is_symmetric=true,
  )
  let colleague_rel = @core.Relation::new(
    name=Some("UserColleague"),
    source="User",
    source_property="colleagues",
    target="User",
    target_property="colleagues",
    cardinality=@core.Cardinality::ManyToMany,
    is_symmetric=true,
  )
  let social_rel = @core.Relation::merged(
    name="UserSocial",
    input_relations=["UserFriend", "UserColleague"],
    source="User",
    source_property="socialConnections",
    target="User",
    target_property="socialConnections",
    cardinality=@core.Cardinality::ManyToMany,
    is_symmetric=true,
  )
  @core.Schema::new(entities=[user, post], relations=[
    likes, bookmarks, shares, interacts, high_rating, primary_post, pinned_post,
    featured_post, friend_rel, colleague_rel, social_rel,
  ])
}

///|
async fn verify_m2_merged_relation_and_regressions_suite(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  // === Part A: MergedRelation STI, FilteredRelation over MergedRelation, anti-pollution ===
  let schema = build_m2_merged_relation_schema()
  let storage = @storage.ERStorage::new(schema, driver.dialect())
  storage.setup(driver)

  let u1 = storage.create(
    @kernel.Cap::mint(),
    driver,
    "User",
    Map([("username", @driver.SqlValue::Text("alice"))]),
    [],
  )
  let u2 = storage.create(
    @kernel.Cap::mint(),
    driver,
    "User",
    Map([("username", @driver.SqlValue::Text("bob"))]),
    [],
  )
  let p1 = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Post",
    Map([("title", @driver.SqlValue::Text("Post 1"))]),
    [],
  )
  let p2 = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Post",
    Map([("title", @driver.SqlValue::Text("Post 2"))]),
    [],
  )
  let u1_id = u1.id().unwrap()
  let u2_id = u2.id().unwrap()
  let p1_id = p1.id().unwrap()
  let p2_id = p2.id().unwrap()

  // 1. Direct create on abstract MergedRelation and FilteredRelation-over-MergedRelation fails fast
  let abstract_rel_err = try {
    let _ = storage.create_relation(
      @kernel.Cap::mint(),
      driver,
      "UserInteractsWithPost",
      u1_id,
      p1_id,
      [],
    )
    false
  } catch {
    @storage.StorageError::InvalidRecord(_) => true
    _ => false
  }
  assert_true(abstract_rel_err)

  let filtered_over_merged_rel_err = try {
    let _ = storage.create_relation(
      @kernel.Cap::mint(),
      driver,
      "HighRatingInteractions",
      u1_id,
      p1_id,
      [],
    )
    false
  } catch {
    @storage.StorageError::InvalidRecord(_) => true
    _ => false
  }
  assert_true(filtered_over_merged_rel_err)

  // 2. Sibling property pollution & explicit __type & missing required property fail fast
  let sibling_rel_prop_err = try {
    let _ = storage.create_relation(
      @kernel.Cap::mint(),
      driver,
      "UserLikesPost",
      u1_id,
      p1_id,
      [],
      properties=Map([("category", @driver.SqlValue::Text("polluted"))]),
    )
    false
  } catch {
    @storage.StorageError::UnknownProperty(
      entity="UserLikesPost",
      property="category",
    ) => true
    _ => false
  }
  assert_true(sibling_rel_prop_err)

  let explicit_rel_type_err = try {
    let _ = storage.create_relation(
      @kernel.Cap::mint(),
      driver,
      "UserLikesPost",
      u1_id,
      p1_id,
      [],
      properties=Map([("__type", @driver.SqlValue::Text("UserBookmarksPost"))]),
    )
    false
  } catch {
    @storage.StorageError::InvalidRecord(_) => true
    _ => false
  }
  assert_true(explicit_rel_type_err)

  let missing_share_platform_err = try {
    let _ = storage.create_relation(
      @kernel.Cap::mint(),
      driver,
      "UserSharesPost",
      u1_id,
      p1_id,
      [],
    )
    false
  } catch {
    @storage.StorageError::InvalidRecord(_) => true
    _ => false
  }
  assert_true(missing_share_platform_err)

  // 3. Same (u1, p1) pair can belong to BOTH UserLikesPost and UserBookmarksPost!
  let ev_like : Array[@storage.RecordMutationEvent] = []
  let like_rec = storage.create_relation(
    @kernel.Cap::mint(),
    driver,
    "UserLikesPost",
    u1_id,
    p1_id,
    ev_like,
  )
  let like_id = like_rec.id().unwrap()
  assert_eq(
    like_rec.get("__type"),
    Some(@driver.SqlValue::Text("UserLikesPost")),
  )
  assert_eq(like_rec.get("rating"), Some(@driver.SqlValue::Int(5L)))
  assert_eq(
    count_events_by_name_and_kind(
      ev_like,
      "UserInteractsWithPost",
      @core.MutationEventKind::Create,
    ),
    1,
  )
  assert_eq(
    count_events_by_name_and_kind(
      ev_like,
      "UserLikesPost",
      @core.MutationEventKind::Create,
    ),
    1,
  )
  assert_eq(
    count_events_by_name_and_kind(
      ev_like,
      "HighRatingInteractions",
      @core.MutationEventKind::Create,
    ),
    1,
  )

  let ev_bm : Array[@storage.RecordMutationEvent] = []
  let bm_rec = storage.create_relation(
    @kernel.Cap::mint(),
    driver,
    "UserBookmarksPost",
    u1_id,
    p1_id,
    ev_bm,
    properties=Map([("category", @driver.SqlValue::Text("tech"))]),
  )
  assert_eq(
    bm_rec.get("__type"),
    Some(@driver.SqlValue::Text("UserBookmarksPost")),
  )
  assert_eq(bm_rec.get("category"), Some(@driver.SqlValue::Text("tech")))
  // rating is NULL on UserBookmarksPost -> 3VL: NULL >= 4 is UNKNOWN -> must NOT enter HighRatingInteractions
  assert_eq(
    count_events_by_name_and_kind(
      ev_bm,
      "HighRatingInteractions",
      @core.MutationEventKind::Create,
    ),
    0,
  )

  let _ = storage.create_relation(
    @kernel.Cap::mint(),
    driver,
    "UserSharesPost",
    u2_id,
    p2_id,
    [],
    properties=Map([("platform", @driver.SqlValue::Text("web"))]),
  )

  assert_eq(storage.find_relations(driver, "UserInteractsWithPost").length(), 3)
  assert_eq(storage.find_relations(driver, "UserLikesPost").length(), 1)
  assert_eq(storage.find_relations(driver, "UserBookmarksPost").length(), 1)
  assert_eq(
    storage.find_relations(driver, "HighRatingInteractions").length(),
    1,
  )

  // Relation endpoint hydration & MatchExp on User across merged & concrete relations
  let hydrated_users = storage.find(
    driver,
    "User",
    match_exp=@storage.MatchExp::Eq("id", @driver.SqlValue::Text(u1_id)),
    query=@storage.AttributeQuery::Tree(fields=["id", "username"], relations=[
      @storage.RelationQuery::new("likedPosts", fields=["id", "title"]),
      @storage.RelationQuery::new("bookmarkedPosts", fields=["id", "title"]),
      @storage.RelationQuery::new("interactedPosts", fields=["id", "title"]),
      @storage.RelationQuery::new("highRatedPosts", fields=["id", "title"]),
    ]),
  )
  assert_eq(hydrated_users.length(), 1)
  assert_eq(
    hydrated_users[0].get_related_many("likedPosts").unwrap().length(),
    1,
  )
  assert_eq(
    hydrated_users[0].get_related_many("bookmarkedPosts").unwrap().length(),
    1,
  )
  assert_eq(
    hydrated_users[0].get_related_many("interactedPosts").unwrap().length(),
    1,
  )
  assert_eq(
    hydrated_users[0].get_related_many("highRatedPosts").unwrap().length(),
    1,
  )

  // 4. Update through abstract MergedRelation enforces sibling pollution & triggers FilteredRelation leave
  let rel_pollute_abstract = try {
    let _ = storage.update_relation_by_id(
      @kernel.Cap::mint(),
      driver,
      "UserInteractsWithPost",
      like_id,
      Map([("category", @driver.SqlValue::Text("bad"))]),
      [],
    )
    false
  } catch {
    @storage.StorageError::UnknownProperty(
      entity="UserLikesPost",
      property="category",
    ) => true
    _ => false
  }
  assert_true(rel_pollute_abstract)

  let ev_downgrade : Array[@storage.RecordMutationEvent] = []
  let updated_like = storage.update_relation_by_id(
    @kernel.Cap::mint(),
    driver,
    "UserInteractsWithPost",
    like_id,
    Map([("rating", @driver.SqlValue::Int(2L))]),
    ev_downgrade,
  )
  assert_eq(updated_like.get("rating"), Some(@driver.SqlValue::Int(2L)))
  assert_eq(
    updated_like.get("__type"),
    Some(@driver.SqlValue::Text("UserLikesPost")),
  )
  assert_eq(
    count_events_by_name_and_kind(
      ev_downgrade,
      "HighRatingInteractions",
      @core.MutationEventKind::Delete,
    ),
    1,
  )
  assert_eq(
    storage.find_relations(driver, "HighRatingInteractions").length(),
    0,
  )

  // 5. Delete via concrete input UserLikesPost leaves UserBookmarksPost on same (u1, p1) intact
  let ev_del_like : Array[@storage.RecordMutationEvent] = []
  let _ = storage.delete_relation(
    @kernel.Cap::mint(),
    driver,
    "UserLikesPost",
    u1_id,
    p1_id,
    ev_del_like,
  )
  assert_eq(storage.find_relations(driver, "UserLikesPost").length(), 0)
  assert_eq(storage.find_relations(driver, "UserBookmarksPost").length(), 1)
  assert_eq(storage.find_relations(driver, "UserInteractsWithPost").length(), 2)

  // 6. Exclusive n:1 MergedRelation allows same source u1 to hold BOTH primaryPost and pinnedPost
  let _ = storage.create_relation(
    @kernel.Cap::mint(),
    driver,
    "UserPrimaryPost",
    u1_id,
    p1_id,
    [],
    properties=Map([("note", @driver.SqlValue::Text("main"))]),
  )
  let _ = storage.create_relation(
    @kernel.Cap::mint(),
    driver,
    "UserPinnedPost",
    u1_id,
    p1_id,
    [],
    properties=Map([("pinOrder", @driver.SqlValue::Int(1L))]),
  )
  assert_eq(storage.find_relations(driver, "UserFeaturedPost").length(), 2)

  // 7. Symmetric MergedRelation allows same (u1, u2) as BOTH Friend and Colleague, while blocking reverse Friend (u2, u1)
  let _ = storage.create_relation(
    @kernel.Cap::mint(),
    driver,
    "UserFriend",
    u1_id,
    u2_id,
    [],
  )
  let _ = storage.create_relation(
    @kernel.Cap::mint(),
    driver,
    "UserColleague",
    u1_id,
    u2_id,
    [],
  )
  assert_eq(storage.find_relations(driver, "UserSocial").length(), 2)
  let rev_friend_dup = try {
    let _ = storage.create_relation(
      @kernel.Cap::mint(),
      driver,
      "UserFriend",
      u2_id,
      u1_id,
      [],
    )
    false
  } catch {
    @storage.StorageError::Driver(@driver.DriverError::UniqueViolation(..)) =>
      true
    _ => false
  }
  assert_true(rev_friend_dup)

  // === Part B: All 4 mergedWritePathRegressions ===
  // Regression 1: removeRelation on a merged FK / join-table link MUST NOT destroy the merged-input host row
  let r1_schema = @core.Schema::new(
    entities=[
      @core.Entity::new("MwrA", properties=[@core.Property::string("label")]),
      @core.Entity::new("MwrB", properties=[@core.Property::string("label")]),
      @core.Entity::new("MwrC", properties=[@core.Property::string("label")]),
      @core.Entity::merged("MwrM", input_entities=["MwrA", "MwrC"]),
    ],
    relations=[
      // JoinTable variant (n:1 with weight property)
      @core.Relation::new(
        name=Some("MwrAOutB"),
        source="MwrA",
        source_property="out",
        target="MwrB",
        target_property="inA",
        cardinality=@core.Cardinality::ManyToOne,
        properties=[
          @core.Property::int(
            "weight",
            default_value=Some(
              @core.DefaultValueSpec::literal(Json::number(1.0)),
            ),
          ),
        ],
      ),
      // InlineForeignKey variant (n:1 without properties)
      @core.Relation::new(
        name=Some("MwrAInlineB"),
        source="MwrA",
        source_property="inlineB",
        target="MwrB",
        target_property="inlineAs",
        cardinality=@core.Cardinality::ManyToOne,
      ),
    ],
  )
  let r1_storage = @storage.ERStorage::new(r1_schema, driver.dialect())
  r1_storage.setup(driver)
  let b1 = r1_storage.create(
    @kernel.Cap::mint(),
    driver,
    "MwrB",
    Map([("label", @driver.SqlValue::Text("b1"))]),
    [],
  )
  let b1_id = b1.id().unwrap()
  let a1 = r1_storage.create_with_relations(
    @kernel.Cap::mint(),
    driver,
    "MwrA",
    @storage.WriteWithRelations::new(
      fields=Map([("label", @driver.SqlValue::Text("a1"))]),
      relations=Map([
        ("out", @storage.RelationWriteOp::LinkId(id=b1_id, properties=Map([]))),
        (
          "inlineB",
          @storage.RelationWriteOp::LinkId(id=b1_id, properties=Map([])),
        ),
      ]),
    ),
    [],
  )
  let a1_id = a1.id().unwrap()
  assert_eq(r1_storage.find_relations(driver, "MwrAOutB").length(), 1)
  assert_eq(r1_storage.find_relations(driver, "MwrAInlineB").length(), 1)

  let ev_unlink : Array[@storage.RecordMutationEvent] = []
  let _ = r1_storage.delete_relation(
    @kernel.Cap::mint(),
    driver,
    "MwrAOutB",
    a1_id,
    b1_id,
    ev_unlink,
  )
  let _ = r1_storage.delete_relation(
    @kernel.Cap::mint(),
    driver,
    "MwrAInlineB",
    a1_id,
    b1_id,
    ev_unlink,
  )
  // Host MwrA / MwrM MUST survive with zero Delete events for MwrA or MwrM
  assert_eq(r1_storage.find(driver, "MwrA").length(), 1)
  assert_eq(r1_storage.find(driver, "MwrM").length(), 1)
  assert_eq(
    count_events_by_name_and_kind(
      ev_unlink,
      "MwrA",
      @core.MutationEventKind::Delete,
    ),
    0,
  )
  assert_eq(
    count_events_by_name_and_kind(
      ev_unlink,
      "MwrM",
      @core.MutationEventKind::Delete,
    ),
    0,
  )

  // Regression 2 & 3 & 4: Unified physical ID sequence, combined nested-new create payload (__type + defaults),
  // and reliance cascade delete emitting exact 1 physical Delete + exact 1 view Delete.
  let r234_schema = @core.Schema::new(
    entities=[
      @core.Entity::new("MwrDefC", properties=[
        @core.Property::string("label"),
        @core.Property::int(
          "score",
          default_value=Some(@core.DefaultValueSpec::literal(Json::number(7.0))),
        ),
      ]),
      @core.Entity::new("MwrDefD", properties=[@core.Property::string("label")]),
      @core.Entity::new("MwrDefE", properties=[@core.Property::string("label")]),
      @core.Entity::merged("MwrDefM", input_entities=["MwrDefC", "MwrDefE"]),
    ],
    relations=[
      @core.Relation::new(
        name=Some("MwrDOwnC"),
        source="MwrDefD",
        source_property="own",
        target="MwrDefC",
        target_property="owner",
        cardinality=@core.Cardinality::OneToOne,
        is_target_reliance=true,
      ),
    ],
  )
  let r234_storage = @storage.ERStorage::new(r234_schema, driver.dialect())
  r234_storage.setup(driver)

  // First create MwrDefE to advance physical sequence, then nested-create MwrDefC via MwrDefD.own
  let e_rec = r234_storage.create(
    @kernel.Cap::mint(),
    driver,
    "MwrDefE",
    Map([("label", @driver.SqlValue::Text("e1"))]),
    [],
  )
  let e_id = e_rec.id().unwrap()

  let ev_nested : Array[@storage.RecordMutationEvent] = []
  let d_rec = r234_storage.create_with_relations(
    @kernel.Cap::mint(),
    driver,
    "MwrDefD",
    @storage.WriteWithRelations::new(
      fields=Map([("label", @driver.SqlValue::Text("d1"))]),
      relations=Map([
        (
          "own",
          @storage.RelationWriteOp::CreateNested(
            node_index=0,
            properties=Map([]),
          ),
        ),
      ]),
      nested_nodes=[
        @storage.NestedWriteNode::new(
          fields=Map([("label", @driver.SqlValue::Text("c-nested"))]),
        ),
      ],
    ),
    ev_nested,
  )
  let d_id = d_rec.id().unwrap()

  // Regression 2: All physical IDs in MwrDefM are distinct and e1 is untouched
  let m_rows = r234_storage.find(driver, "MwrDefM")
  assert_eq(m_rows.length(), 2)
  let id_set : Map[String, Bool] = Map([])
  let mut found_e1_label : String? = None
  for r in m_rows {
    let rid = r.id().unwrap()
    assert_true(!id_set.contains(rid))
    id_set.set(rid, true)
    if rid == e_id {
      found_e1_label = match r.get("label") {
        Some(@driver.SqlValue::Text(s)) => Some(s)
        _ => None
      }
    }
  }
  assert_eq(found_e1_label, Some("e1"))

  // Regression 3: Combined nested-new create event carries type-dispatched default (score=7) and __type='MwrDefC'
  let m_create_ev = find_first_event(
    ev_nested,
    "MwrDefM",
    @core.MutationEventKind::Create,
  )
  assert_true(m_create_ev is Some(_))
  match m_create_ev {
    Some(ev) => {
      let rec = ev.record.unwrap()
      assert_eq(rec.get("score"), Some(@driver.SqlValue::Int(7L)))
      assert_eq(rec.get("__type"), Some(@driver.SqlValue::Text("MwrDefC")))
    }
    None => ()
  }
  assert_eq(
    count_events_by_name_and_kind(
      ev_nested,
      "MwrDefC",
      @core.MutationEventKind::Create,
    ),
    1,
  )

  // Regression 4: Reliance cascade deleting MwrDefD deletes dependent MwrDefC and emits
  // EXACT 1 Delete under physical name MwrDefM AND EXACT 1 Delete under view name MwrDefC
  let ev_cascade : Array[@storage.RecordMutationEvent] = []
  let _ = r234_storage.delete(
    @kernel.Cap::mint(),
    driver,
    "MwrDefD",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text(d_id)),
    ev_cascade,
  )
  assert_eq(r234_storage.find(driver, "MwrDefC").length(), 0)
  // MwrDefE survives!
  assert_eq(r234_storage.find(driver, "MwrDefM").length(), 1)
  assert_eq(r234_storage.find(driver, "MwrDefE").length(), 1)
  assert_eq(
    count_events_by_name_and_kind(
      ev_cascade,
      "MwrDefM",
      @core.MutationEventKind::Delete,
    ),
    1,
  )
  assert_eq(
    count_events_by_name_and_kind(
      ev_cascade,
      "MwrDefC",
      @core.MutationEventKind::Delete,
    ),
    1,
  )
  assert_eq(
    count_events_by_name_and_kind(
      ev_cascade,
      "MwrDefE",
      @core.MutationEventKind::Delete,
    ),
    0,
  )
}

///|
async test "MergedRelation STI, Filtered* over Merged*, and 4 mergedWritePathRegressions on SQLite" {
  let db = @driver.SqliteDriver::open_memory()
  verify_m2_merged_relation_and_regressions_suite(db)
  @driver.DatabaseDriver::close(db)
}

///|
async test "MergedRelation STI, Filtered* over Merged*, and 4 mergedWritePathRegressions on PostgreSQL" {
  @driver.with_isolated_pg_db("q03_c2_m2", async fn(pg) {
    verify_m2_merged_relation_and_regressions_suite(pg)
  })
}

///|
/// Regression suite for abstract MergedEntity isolation (abstract MergedEntity update_with_relations sibling JoinTable/InlineFK
/// pollution, >=2-level nested FilteredEntity/FilteredRelation over concrete merged inputs incl. 0-row fail-fast,
/// direct create_relation sibling endpoint guard), MergedRelation reliance cascade (MergedRelation per-input is_target_reliance cascade +
/// Schema::new conflict fail-fast), and synthetic event isolation (zero "__<Name>_base" synthetic record_name event leakage).
async fn verify_c5_storage_regressions_suite(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  // ---- Part A: (abstract JoinTable/InlineFK pollution + 2/3-level nested Filtered*) ----
  let person = @core.Entity::new("Person", properties=[
    @core.Property::string("name", nullable=false),
    @core.Property::boolean(
      "isActive",
      default_value=Some(@core.DefaultValueSpec::literal(Json::boolean(true))),
    ),
    @core.Property::boolean(
      "isVip",
      default_value=Some(@core.DefaultValueSpec::literal(Json::boolean(false))),
    ),
    @core.Property::int(
      "tier",
      default_value=Some(@core.DefaultValueSpec::literal(Json::number(1.0))),
    ),
    @core.Property::string("nick"),
  ])
  let org = @core.Entity::new("Org", properties=[
    @core.Property::string("name", nullable=false),
    @core.Property::boolean(
      "isActive",
      default_value=Some(@core.DefaultValueSpec::literal(Json::boolean(true))),
    ),
    @core.Property::boolean(
      "isVip",
      default_value=Some(@core.DefaultValueSpec::literal(Json::boolean(false))),
    ),
    @core.Property::string("orgCode", nullable=false),
  ])
  let actor = @core.Entity::merged("Actor", input_entities=["Person", "Org"])
  let active_person = @core.Entity::filtered(
    "ActivePerson",
    base_entity="Person",
    match_exp=@core.BoolExp::atom(
      "isActive",
      @core.MatchOp::eq(Json::boolean(true)),
    ),
  )
  let vip_active_person = @core.Entity::filtered(
    "VipActivePerson",
    base_entity="ActivePerson",
    match_exp=@core.BoolExp::atom(
      "isVip",
      @core.MatchOp::eq(Json::boolean(true)),
    ),
  )
  let super_vip_person = @core.Entity::filtered(
    "SuperVipPerson",
    base_entity="VipActivePerson",
    match_exp=@core.BoolExp::atom("tier", @core.MatchOp::gte(Json::number(2.0))),
  )
  let active_actor = @core.Entity::filtered(
    "ActiveActor",
    base_entity="Actor",
    match_exp=@core.BoolExp::atom(
      "isActive",
      @core.MatchOp::eq(Json::boolean(true)),
    ),
  )
  let vip_active_actor = @core.Entity::filtered(
    "VipActiveActor",
    base_entity="ActiveActor",
    match_exp=@core.BoolExp::atom(
      "isVip",
      @core.MatchOp::eq(Json::boolean(true)),
    ),
  )
  let book = @core.Entity::new("Book", properties=[
    @core.Property::string("title", nullable=false),
  ])
  let contract = @core.Entity::new("Contract", properties=[
    @core.Property::string("code", nullable=false),
  ])
  let dept = @core.Entity::new("Dept", properties=[
    @core.Property::string("title", nullable=false),
  ])
  let person_books = @core.Relation::new(
    name=Some("PersonBooks"),
    source="Person",
    source_property="books",
    target="Book",
    target_property="readers",
    cardinality=@core.Cardinality::ManyToMany,
  )
  let org_contracts = @core.Relation::new(
    name=Some("OrgContracts"),
    source="Org",
    source_property="contracts",
    target="Contract",
    target_property="orgs",
    cardinality=@core.Cardinality::ManyToMany,
  )
  let person_dept = @core.Relation::new(
    name=Some("PersonDept"),
    source="Person",
    source_property="dept",
    target="Dept",
    target_property="members",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let like_rel = @core.Relation::new(
    name=Some("LikeRel"),
    source="Actor",
    source_property="likedActors",
    target="Actor",
    target_property="likedByActors",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::boolean(
        "active",
        default_value=Some(@core.DefaultValueSpec::literal(Json::boolean(true))),
      ),
      @core.Property::int(
        "stars",
        default_value=Some(@core.DefaultValueSpec::literal(Json::number(1.0))),
      ),
    ],
  )
  let mute_rel = @core.Relation::new(
    name=Some("MuteRel"),
    source="Actor",
    source_property="mutedActors",
    target="Actor",
    target_property="mutedByActors",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[@core.Property::string("muteReason")],
  )
  let all_social = @core.Relation::merged(
    name="AllSocial",
    source="Actor",
    source_property="allSocials",
    target="Actor",
    target_property="allSocialOf",
    cardinality=@core.Cardinality::ManyToMany,
    input_relations=["LikeRel", "MuteRel"],
  )
  let active_like_rel = @core.Relation::filtered(
    name="ActiveLikeRel",
    base_relation="LikeRel",
    source="Actor",
    source_property="activeLiked",
    target="Actor",
    target_property="activeLikedBy",
    cardinality=@core.Cardinality::ManyToMany,
    match_exp=@core.BoolExp::atom(
      "active",
      @core.MatchOp::eq(Json::boolean(true)),
    ),
  )
  let star_active_like_rel = @core.Relation::filtered(
    name="StarActiveLikeRel",
    base_relation="ActiveLikeRel",
    source="Actor",
    source_property="starActiveLiked",
    target="Actor",
    target_property="starActiveLikedBy",
    cardinality=@core.Cardinality::ManyToMany,
    match_exp=@core.BoolExp::atom(
      "stars",
      @core.MatchOp::gte(Json::number(3.0)),
    ),
  )
  let top_star_like_rel = @core.Relation::filtered(
    name="TopStarLikeRel",
    base_relation="StarActiveLikeRel",
    source="Actor",
    source_property="topStarLiked",
    target="Actor",
    target_property="topStarLikedBy",
    cardinality=@core.Cardinality::ManyToMany,
    match_exp=@core.BoolExp::atom(
      "stars",
      @core.MatchOp::gte(Json::number(5.0)),
    ),
  )

  let schema_a = @core.Schema::new(
    entities=[
      person, org, actor, active_person, vip_active_person, super_vip_person, active_actor,
      vip_active_actor, book, contract, dept,
    ],
    relations=[
      person_books, org_contracts, person_dept, like_rel, mute_rel, all_social, active_like_rel,
      star_active_like_rel, top_star_like_rel,
    ],
  )
  let storage_a = @storage.ERStorage::new(schema_a, driver.dialect())
  storage_a.setup(driver)

  let p1 = storage_a.create(
    @kernel.Cap::mint(),
    driver,
    "Person",
    Map([
      ("name", @driver.SqlValue::Text("Alice")),
      ("isVip", @driver.SqlValue::Bool(true)),
      ("tier", @driver.SqlValue::Int(3L)),
    ]),
    [],
  )
  let p1_id = p1.id().unwrap()
  let o1 = storage_a.create(
    @kernel.Cap::mint(),
    driver,
    "Org",
    Map([
      ("name", @driver.SqlValue::Text("Acme")),
      ("isVip", @driver.SqlValue::Bool(true)),
      ("orgCode", @driver.SqlValue::Text("ORG-1")),
    ]),
    [],
  )
  let o1_id = o1.id().unwrap()
  let b1 = storage_a.create(
    @kernel.Cap::mint(),
    driver,
    "Book",
    Map([("title", @driver.SqlValue::Text("MoonBit"))]),
    [],
  )
  let b1_id = b1.id().unwrap()
  let c1 = storage_a.create(
    @kernel.Cap::mint(),
    driver,
    "Contract",
    Map([("code", @driver.SqlValue::Text("C-1"))]),
    [],
  )
  let c1_id = c1.id().unwrap()
  let d1 = storage_a.create(
    @kernel.Cap::mint(),
    driver,
    "Dept",
    Map([("title", @driver.SqlValue::Text("Eng"))]),
    [],
  )
  let d1_id = d1.id().unwrap()

  // 1. Abstract MergedEntity update_with_relations MUST reject sibling JoinTable relation (`books` on Org)
  let blocked_abs_jt = try {
    let _ = storage_a.update_with_relations(
      @kernel.Cap::mint(),
      driver,
      "Actor",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(o1_id)),
      @storage.WriteWithRelations::new(
        relations=Map([
          (
            "books",
            @storage.RelationWriteOp::LinkId(id=b1_id, properties=Map([])),
          ),
        ]),
      ),
      [],
    )
    false
  } catch {
    @storage.StorageError::UnknownRelation(owner="Org", relation="books") =>
      true
    _ => false
  }
  assert_true(blocked_abs_jt)
  assert_eq(storage_a.find_relations(driver, "PersonBooks").length(), 0)

  // 2. 2-level abstract FilteredEntity (VipActiveActor) MUST also reject sibling JoinTable & InlineFK relations
  let blocked_2lvl_abs_jt = try {
    let _ = storage_a.update_with_relations(
      @kernel.Cap::mint(),
      driver,
      "VipActiveActor",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(o1_id)),
      @storage.WriteWithRelations::new(
        relations=Map([
          (
            "books",
            @storage.RelationWriteOp::LinkId(id=b1_id, properties=Map([])),
          ),
        ]),
      ),
      [],
    )
    false
  } catch {
    @storage.StorageError::UnknownRelation(owner="Org", relation="books") =>
      true
    _ => false
  }
  assert_true(blocked_2lvl_abs_jt)

  let blocked_abs_fk = try {
    let _ = storage_a.update_with_relations(
      @kernel.Cap::mint(),
      driver,
      "Actor",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(o1_id)),
      @storage.WriteWithRelations::new(
        relations=Map([
          (
            "dept",
            @storage.RelationWriteOp::LinkId(id=d1_id, properties=Map([])),
          ),
        ]),
      ),
      [],
    )
    false
  } catch {
    @storage.StorageError::UnknownRelation(owner="Org", relation="dept") => true
    _ => false
  }
  assert_true(blocked_abs_fk)

  // 3. Direct create_relation MUST reject sibling-type source/target endpoint pollution
  let blocked_direct_cr = try {
    let _ = storage_a.create_relation(
      @kernel.Cap::mint(),
      driver,
      "PersonBooks",
      o1_id,
      b1_id,
      [],
    )
    false
  } catch {
    @storage.StorageError::InvalidRecord(_) => true
    _ => false
  }
  assert_true(blocked_direct_cr)
  assert_eq(storage_a.find_relations(driver, "PersonBooks").length(), 0)

  // 4. 2-level & 3-level nested FilteredEntity over concrete merged input MUST reject sibling relation & property (incl. 0-row match)
  let blocked_2lvl_rel = try {
    let _ = storage_a.update_with_relations(
      @kernel.Cap::mint(),
      driver,
      "VipActivePerson",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1_id)),
      @storage.WriteWithRelations::new(
        relations=Map([
          (
            "contracts",
            @storage.RelationWriteOp::LinkId(id=c1_id, properties=Map([])),
          ),
        ]),
      ),
      [],
    )
    false
  } catch {
    @storage.StorageError::UnknownRelation(
      owner="VipActivePerson",
      relation="contracts",
    ) => true
    _ => false
  }
  assert_true(blocked_2lvl_rel)
  assert_eq(storage_a.find_relations(driver, "OrgContracts").length(), 0)

  let blocked_3lvl_0row_prop = try {
    let _ = storage_a.update(
      @kernel.Cap::mint(),
      driver,
      "SuperVipPerson",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("no_such_row")),
      Map([("orgCode", @driver.SqlValue::Text("HACK"))]),
      [],
    )
    false
  } catch {
    @storage.StorageError::UnknownProperty(
      entity="SuperVipPerson",
      property="orgCode",
    ) => true
    _ => false
  }
  assert_true(blocked_3lvl_0row_prop)

  // 5. 2-level & 3-level nested FilteredRelation over concrete merged input MUST fail-fast on sibling property even on 0 matching rows
  let blocked_2lvl_frel = try {
    let _ = storage_a.update_relation(
      @kernel.Cap::mint(),
      driver,
      "StarActiveLikeRel",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("no_such_link")),
      Map([("muteReason", @driver.SqlValue::Text("bad"))]),
      [],
    )
    false
  } catch {
    @storage.StorageError::UnknownProperty(
      entity="StarActiveLikeRel",
      property="muteReason",
    ) => true
    _ => false
  }
  assert_true(blocked_2lvl_frel)

  let blocked_3lvl_frel_by_id = try {
    let _ = storage_a.update_relation_by_id(
      @kernel.Cap::mint(),
      driver,
      "TopStarLikeRel",
      "no_such_link",
      Map([("muteReason", @driver.SqlValue::Text("bad"))]),
      [],
    )
    false
  } catch {
    @storage.StorageError::UnknownProperty(
      entity="TopStarLikeRel",
      property="muteReason",
    ) => true
    _ => false
  }
  assert_true(blocked_3lvl_frel_by_id)

  // ---- Part B: (MergedRelation per-input is_target_reliance cascade + conflict fail-fast) ----
  let folder = @core.Entity::new("Folder", properties=[
    @core.Property::string("name", nullable=false),
  ])
  let item = @core.Entity::new("Item", properties=[
    @core.Property::string("label", nullable=false),
  ])
  let owned_link = @core.Relation::new(
    name=Some("OwnedLink"),
    source="Folder",
    source_property="ownedItems",
    target="Item",
    target_property="ownerFolder",
    cardinality=@core.Cardinality::OneToMany,
    is_target_reliance=true,
  )
  let ref_link = @core.Relation::new(
    name=Some("RefLink"),
    source="Folder",
    source_property="refItems",
    target="Item",
    target_property="refFolder",
    cardinality=@core.Cardinality::OneToMany,
    is_target_reliance=false,
  )
  let all_folder_items = @core.Relation::merged(
    name="AllFolderItems",
    source="Folder",
    source_property="allItems",
    target="Item",
    target_property="allFolder",
    cardinality=@core.Cardinality::OneToMany,
    input_relations=["OwnedLink", "RefLink"],
    is_target_reliance=false,
  )
  // Conflicting top is_target_reliance=true with input is_target_reliance=false MUST fail-fast in Schema::new
  let conflict_reliance_rejected = try {
    let bad_rel = @core.Relation::merged(
      name="BadAllItems",
      source="Folder",
      source_property="badItems",
      target="Item",
      target_property="badFolder",
      cardinality=@core.Cardinality::OneToMany,
      input_relations=["OwnedLink", "RefLink"],
      is_target_reliance=true,
    )
    let _ = @core.Schema::new(entities=[folder, item], relations=[
      owned_link, ref_link, bad_rel,
    ])
    false
  } catch {
    @core.SchemaError::ConflictingDeclaration(kind="MergedRelation", ..) => true
    _ => false
  }
  assert_true(conflict_reliance_rejected)

  let schema_b = @core.Schema::new(entities=[folder, item], relations=[
    owned_link, ref_link, all_folder_items,
  ])
  let storage_b = @storage.ERStorage::new(schema_b, driver.dialect())
  storage_b.setup(driver)

  let f1 = storage_b.create(
    @kernel.Cap::mint(),
    driver,
    "Folder",
    Map([("name", @driver.SqlValue::Text("Root"))]),
    [],
  )
  let f1_id = f1.id().unwrap()
  let owned_item = storage_b.create(
    @kernel.Cap::mint(),
    driver,
    "Item",
    Map([("label", @driver.SqlValue::Text("OwnedDoc"))]),
    [],
  )
  let owned_item_id = owned_item.id().unwrap()
  let ref_item = storage_b.create(
    @kernel.Cap::mint(),
    driver,
    "Item",
    Map([("label", @driver.SqlValue::Text("SharedDoc"))]),
    [],
  )
  let ref_item_id = ref_item.id().unwrap()
  let _ = storage_b.create_relation(
    @kernel.Cap::mint(),
    driver,
    "OwnedLink",
    f1_id,
    owned_item_id,
    [],
  )
  let _ = storage_b.create_relation(
    @kernel.Cap::mint(),
    driver,
    "RefLink",
    f1_id,
    ref_item_id,
    [],
  )

  let ev_del_folder : Array[@storage.RecordMutationEvent] = []
  let _ = storage_b.delete(
    @kernel.Cap::mint(),
    driver,
    "Folder",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text(f1_id)),
    ev_del_folder,
  )
  // OwnedLink target MUST be cascade-deleted, while RefLink target MUST survive!
  assert_true(
    storage_b.find_one(
      driver,
      "Item",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(owned_item_id)),
    )
    is None,
  )
  assert_true(
    storage_b.find_one(
      driver,
      "Item",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(ref_item_id)),
    )
    is Some(_),
  )
  assert_eq(storage_b.find_relations(driver, "AllFolderItems").length(), 0)
  assert_eq(
    count_events_by_name_and_kind(
      ev_del_folder,
      "Item",
      @core.MutationEventKind::Delete,
    ),
    1,
  )
  assert_eq(
    count_events_by_name_and_kind(
      ev_del_folder,
      "OwnedLink",
      @core.MutationEventKind::Delete,
    ),
    1,
  )
  assert_eq(
    count_events_by_name_and_kind(
      ev_del_folder,
      "RefLink",
      @core.MutationEventKind::Delete,
    ),
    1,
  )

  // ---- Part C: (Zero "__<Name>_base" synthetic record_name event leakage on filtered-input MergedEntity & MergedRelation) ----
  let fi_person = @core.Entity::new("FiPerson", properties=[
    @core.Property::string("name", nullable=false),
    @core.Property::boolean(
      "active",
      default_value=Some(@core.DefaultValueSpec::literal(Json::boolean(false))),
    ),
  ])
  let fi_org = @core.Entity::new("FiOrg", properties=[
    @core.Property::string("name", nullable=false),
  ])
  let fi_active_person = @core.Entity::filtered(
    "FiActivePerson",
    base_entity="FiPerson",
    match_exp=@core.BoolExp::atom(
      "active",
      @core.MatchOp::eq(Json::boolean(true)),
    ),
  )
  let fi_active_actor = @core.Entity::merged("FiActiveActor", input_entities=[
    "FiActivePerson", "FiOrg",
  ])
  let fi_follow = @core.Relation::new(
    name=Some("FiFollow"),
    source="FiActiveActor",
    source_property="fiFollows",
    target="FiActiveActor",
    target_property="fiFollowedBy",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::boolean(
        "enabled",
        default_value=Some(
          @core.DefaultValueSpec::literal(Json::boolean(false)),
        ),
      ),
    ],
  )
  let fi_active_follow = @core.Relation::filtered(
    name="FiActiveFollow",
    base_relation="FiFollow",
    source="FiActiveActor",
    source_property="fiActiveFollows",
    target="FiActiveActor",
    target_property="fiActiveFollowedBy",
    cardinality=@core.Cardinality::ManyToMany,
    match_exp=@core.BoolExp::atom(
      "enabled",
      @core.MatchOp::eq(Json::boolean(true)),
    ),
  )
  let fi_mute = @core.Relation::new(
    name=Some("FiMute"),
    source="FiActiveActor",
    source_property="fiMutes",
    target="FiActiveActor",
    target_property="fiMutedBy",
    cardinality=@core.Cardinality::ManyToMany,
  )
  let fi_active_social = @core.Relation::merged(
    name="FiActiveSocial",
    source="FiActiveActor",
    source_property="fiActiveSocials",
    target="FiActiveActor",
    target_property="fiActiveSocialOf",
    cardinality=@core.Cardinality::ManyToMany,
    input_relations=["FiActiveFollow", "FiMute"],
  )
  let schema_c = @core.Schema::new(
    entities=[fi_person, fi_org, fi_active_person, fi_active_actor],
    relations=[fi_follow, fi_active_follow, fi_mute, fi_active_social],
  )
  let declared_names : Map[String, Bool] = Map([])
  for e in schema_c.entities {
    declared_names.set(e.name, true)
  }
  for r in schema_c.relations {
    declared_names.set(r.name, true)
  }
  let assert_no_synthetic_events = fn(
    evs : Array[@storage.RecordMutationEvent],
  ) -> Unit raise {
    for ev in evs {
      assert_true(!ev.record_name.has_prefix("__"))
      assert_true(declared_names.contains(ev.record_name))
    }
  }
  let storage_c = @storage.ERStorage::new(schema_c, driver.dialect())
  storage_c.setup(driver)
  // Confirm internal physical base IS marked synthetic
  assert_true(
    storage_c
    .table_map(@kernel.Cap::mint())
    .is_synthetic_record("__FiActiveActor_base"),
  )
  assert_true(
    storage_c
    .table_map(@kernel.Cap::mint())
    .is_synthetic_record("__FiActiveSocial_base"),
  )

  let all_evs : Array[@storage.RecordMutationEvent] = []
  let fo = storage_c.create(
    @kernel.Cap::mint(),
    driver,
    "FiOrg",
    Map([("name", @driver.SqlValue::Text("Org1"))]),
    all_evs,
  )
  assert_no_synthetic_events(all_evs)
  assert_eq(
    count_events_by_name_and_kind(
      all_evs,
      "FiOrg",
      @core.MutationEventKind::Create,
    ),
    1,
  )
  assert_eq(
    count_events_by_name_and_kind(
      all_evs,
      "FiActiveActor",
      @core.MutationEventKind::Create,
    ),
    1,
  )

  let fp_evs : Array[@storage.RecordMutationEvent] = []
  let fp = storage_c.create(
    @kernel.Cap::mint(),
    driver,
    "FiPerson",
    Map([("name", @driver.SqlValue::Text("Bob"))]),
    fp_evs,
  )
  assert_no_synthetic_events(fp_evs)
  assert_eq(
    count_events_by_name_and_kind(
      fp_evs,
      "FiPerson",
      @core.MutationEventKind::Create,
    ),
    1,
  )
  assert_eq(
    count_events_by_name_and_kind(
      fp_evs,
      "FiActiveActor",
      @core.MutationEventKind::Create,
    ),
    0,
  )

  let fp_upd_evs : Array[@storage.RecordMutationEvent] = []
  let _ = storage_c.update(
    @kernel.Cap::mint(),
    driver,
    "FiPerson",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text(fp.id().unwrap())),
    Map([("active", @driver.SqlValue::Bool(true))]),
    fp_upd_evs,
  )
  assert_no_synthetic_events(fp_upd_evs)
  assert_eq(
    count_events_by_name_and_kind(
      fp_upd_evs,
      "FiActivePerson",
      @core.MutationEventKind::Create,
    ),
    1,
  )
  assert_eq(
    count_events_by_name_and_kind(
      fp_upd_evs,
      "FiActiveActor",
      @core.MutationEventKind::Create,
    ),
    1,
  )

  // Relation create / update / delete with synthetic "__FiActiveSocial_base"
  let rel_cr_evs : Array[@storage.RecordMutationEvent] = []
  let fl = storage_c.create_relation(
    @kernel.Cap::mint(),
    driver,
    "FiFollow",
    fo.id().unwrap(),
    fp.id().unwrap(),
    rel_cr_evs,
  )
  assert_no_synthetic_events(rel_cr_evs)
  assert_eq(
    count_events_by_name_and_kind(
      rel_cr_evs,
      "FiFollow",
      @core.MutationEventKind::Create,
    ),
    1,
  )
  assert_eq(
    count_events_by_name_and_kind(
      rel_cr_evs,
      "FiActiveSocial",
      @core.MutationEventKind::Create,
    ),
    0,
  )

  let rel_upd_evs : Array[@storage.RecordMutationEvent] = []
  let _ = storage_c.update_relation_by_id(
    @kernel.Cap::mint(),
    driver,
    "FiFollow",
    fl.id().unwrap(),
    Map([("enabled", @driver.SqlValue::Bool(true))]),
    rel_upd_evs,
  )
  assert_no_synthetic_events(rel_upd_evs)
  assert_eq(
    count_events_by_name_and_kind(
      rel_upd_evs,
      "FiActiveFollow",
      @core.MutationEventKind::Create,
    ),
    1,
  )
  assert_eq(
    count_events_by_name_and_kind(
      rel_upd_evs,
      "FiActiveSocial",
      @core.MutationEventKind::Create,
    ),
    1,
  )

  let rel_del_evs : Array[@storage.RecordMutationEvent] = []
  let _ = storage_c.delete_relation(
    @kernel.Cap::mint(),
    driver,
    "FiFollow",
    fo.id().unwrap(),
    fp.id().unwrap(),
    rel_del_evs,
  )
  assert_no_synthetic_events(rel_del_evs)
  assert_eq(
    count_events_by_name_and_kind(
      rel_del_evs,
      "FiActiveSocial",
      @core.MutationEventKind::Delete,
    ),
    1,
  )

  let del_org_evs : Array[@storage.RecordMutationEvent] = []
  let _ = storage_c.delete(
    @kernel.Cap::mint(),
    driver,
    "FiOrg",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text(fo.id().unwrap())),
    del_org_evs,
  )
  assert_no_synthetic_events(del_org_evs)
  assert_eq(
    count_events_by_name_and_kind(
      del_org_evs,
      "FiActiveActor",
      @core.MutationEventKind::Delete,
    ),
    1,
  )
}

///|
async test "regressions (abstract JoinTable/InlineFK pollution, 2/3-level Filtered*, per-input reliance, zero synthetic base event leak) on SQLite" {
  let db = @driver.SqliteDriver::open_memory()
  verify_c5_storage_regressions_suite(db)
  @driver.DatabaseDriver::close(db)
}

///|
async test "regressions (abstract JoinTable/InlineFK pollution, 2/3-level Filtered*, per-input reliance, zero synthetic base event leak) on PostgreSQL" {
  @driver.with_isolated_pg_db("q03_c2_c5_stor", async fn(pg) {
    verify_c5_storage_regressions_suite(pg)
  })
}
