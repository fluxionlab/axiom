///|
fn assert_float_close(
  actual : @driver.SqlValue?,
  expected : Double,
  tol~ : Double = 1.0e-9,
) -> Unit raise Error {
  match actual {
    Some(@driver.SqlValue::Float(v)) => {
      let diff = (v - expected).abs()
      if diff > tol {
        fail(
          "float mismatch: expected " +
          expected.to_string() +
          ", got " +
          v.to_string() +
          " (diff=" +
          diff.to_string() +
          ")",
        )
      }
    }
    Some(@driver.SqlValue::Int(i)) => {
      let diff = (i.to_double() - expected).abs()
      if diff > tol {
        fail(
          "numeric mismatch: expected " +
          expected.to_string() +
          ", got Int(" +
          i.to_string() +
          ")",
        )
      }
    }
    None => fail("expected Float(" + expected.to_string() + "), got None")
    Some(_) =>
      fail(
        "expected Float(" + expected.to_string() + "), got non-numeric SqlValue",
      )
  }
}

///|
/// Builds the comprehensive Count schema covering:
/// - Global counts over Entity, FilteredEntity, MergedEntity, Relation, FilteredRelation, MergedRelation
/// - Property counts on Entity, MergedEntity, Relation (relation-hosted derived property!)
/// - 1:1 (InlineFkHost + InlineFkChild), 1:n (incl. FilteredEntity child), n:n, self-symmetric n:n
/// - 3-level nested agg-over-agg (Post -> Team.pub_post_count -> Org.active_team_count -> Global.active_org_count)
fn build_c1_a1_count_schema() -> @core.Schema raise Error {
  let person = @core.Entity::new("Person", properties=[
    @core.Property::string("name", nullable=false),
  ])
  let bot = @core.Entity::new("Bot", properties=[
    @core.Property::string("name", nullable=false),
  ])
  let actor = @core.Entity::merged("Actor", input_entities=["Person", "Bot"], common_properties=[
    @core.Property::int(
      "social_count",
      computation=Some(
        @core.ComputationSpec::Count(
          @core.CountSpec::new(
            record_name="ActorSocial",
            property_name=Some("socials"),
          ),
        ),
      ),
    ),
    @core.Property::int(
      "strong_follow_count",
      computation=Some(
        @core.ComputationSpec::Count(
          @core.CountSpec::new(
            record_name="StrongFollow",
            property_name=Some("strongFollows"),
          ),
        ),
      ),
    ),
    @core.Property::int(
      "friend_count",
      computation=Some(
        @core.ComputationSpec::Count(
          @core.CountSpec::new(
            record_name="Friendship",
            property_name=Some("friends"),
          ),
        ),
      ),
    ),
    @core.Property::int(
      "badge_count",
      computation=Some(
        @core.ComputationSpec::Count(
          @core.CountSpec::new(record_name="Badge", property_name=Some("badge")),
        ),
      ),
    ),
  ])
  let badge = @core.Entity::new("Badge", properties=[
    @core.Property::string("label", nullable=false),
    @core.Property::int(
      "holder_count",
      computation=Some(
        @core.ComputationSpec::Count(
          @core.CountSpec::new(
            record_name="Actor",
            property_name=Some("holder"),
          ),
        ),
      ),
    ),
  ])

  let org = @core.Entity::new("Org", properties=[
    @core.Property::string("name", nullable=false),
    @core.Property::int(
      "active_team_count",
      computation=Some(
        @core.ComputationSpec::Count(
          @core.CountSpec::new(
            record_name="Team",
            property_name=Some("teams"),
            match_exp=Some(
              @core.BoolExp::atom(
                "pub_post_count",
                @core.MatchOp::Gt(Json::number(0.0)),
              ),
            ),
          ),
        ),
      ),
    ),
  ])
  let team = @core.Entity::new("Team", properties=[
    @core.Property::string("name", nullable=false),
    @core.Property::int(
      "pub_post_count",
      computation=Some(
        @core.ComputationSpec::Count(
          @core.CountSpec::new(
            record_name="PublishedPost",
            property_name=Some("posts"),
          ),
        ),
      ),
    ),
  ])
  let post = @core.Entity::new("Post", properties=[
    @core.Property::string("title", nullable=false),
    @core.Property::string("status", nullable=false),
  ])
  let published_post = @core.Entity::filtered(
    "PublishedPost",
    base_entity="Post",
    match_exp=@core.BoolExp::atom(
      "status",
      @core.MatchOp::Eq(Json::string("published")),
    ),
  )

  // 1:1 relation (InlineFkHost on Actor.badge, InlineFkChild on Badge.holder)
  let actor_badge = @core.Relation::new(
    name=Some("ActorBadge"),
    source="Actor",
    source_property="badge",
    target="Badge",
    target_property="holder",
    cardinality=@core.Cardinality::OneToOne,
  )
  // 1:n / n:1 hierarchy for 3-level agg-over-agg
  let org_teams = @core.Relation::new(
    name=Some("OrgTeams"),
    source="Team",
    source_property="org",
    target="Org",
    target_property="teams",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let team_posts = @core.Relation::new(
    name=Some("TeamPosts"),
    source="Post",
    source_property="team",
    target="Team",
    target_property="posts",
    cardinality=@core.Cardinality::ManyToOne,
  )
  // n:n relations + Relation-hosted derived property + FilteredRelation + MergedRelation
  let follow = @core.Relation::new(
    name=Some("Follow"),
    source="Actor",
    source_property="follows",
    target="Actor",
    target_property="followedBy",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::int("strength"),
      @core.Property::int(
        "global_actor_snapshot",
        computation=Some(
          @core.ComputationSpec::Count(
            @core.CountSpec::new(record_name="Actor"),
          ),
        ),
      ),
    ],
  )
  let endorse = @core.Relation::new(
    name=Some("Endorse"),
    source="Actor",
    source_property="endorses",
    target="Actor",
    target_property="endorsedBy",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[@core.Property::int("strength")],
  )
  let actor_social = @core.Relation::merged(
    name="ActorSocial",
    source="Actor",
    source_property="socials",
    target="Actor",
    target_property="socialOf",
    cardinality=@core.Cardinality::ManyToMany,
    input_relations=["Follow", "Endorse"],
  )
  let strong_follow = @core.Relation::filtered(
    name="StrongFollow",
    base_relation="Follow",
    source="Actor",
    source_property="strongFollows",
    target="Actor",
    target_property="strongFollowedBy",
    cardinality=@core.Cardinality::ManyToMany,
    match_exp=@core.BoolExp::atom(
      "strength",
      @core.MatchOp::Gte(Json::number(5.0)),
    ),
  )
  // Self-symmetric n:n relation
  let friendship = @core.Relation::new(
    name=Some("Friendship"),
    source="Actor",
    source_property="friends",
    target="Actor",
    target_property="friends",
    cardinality=@core.Cardinality::ManyToMany,
    is_symmetric=true,
  )

  let total_actors = @core.RealDictionary::new(
    "total_actors",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(@core.CountSpec::new(record_name="Actor")),
    ),
  )
  let total_published = @core.RealDictionary::new(
    "total_published",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(
        @core.CountSpec::new(record_name="PublishedPost"),
      ),
    ),
  )
  let total_social = @core.RealDictionary::new(
    "total_social",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(
        @core.CountSpec::new(record_name="ActorSocial"),
      ),
    ),
  )
  let total_strong = @core.RealDictionary::new(
    "total_strong",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(
        @core.CountSpec::new(record_name="StrongFollow"),
      ),
    ),
  )
  let active_org_count = @core.RealDictionary::new(
    "active_org_count",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(
        @core.CountSpec::new(
          record_name="Org",
          match_exp=Some(
            @core.BoolExp::atom(
              "active_team_count",
              @core.MatchOp::Gt(Json::number(0.0)),
            ),
          ),
        ),
      ),
    ),
  )

  @core.Schema::new(
    entities=[person, bot, actor, badge, org, team, post, published_post],
    relations=[
      actor_badge, org_teams, team_posts, follow, endorse, actor_social, strong_follow,
      friendship,
    ],
    dictionaries=[
      total_actors, total_published, total_social, total_strong, active_org_count,
    ],
  )
}

///|
/// Runs the full Count scenario on `driver` and reconciles every derived value
/// against a fresh-database full-recompute oracle built from the exact final fact snapshot.
async fn verify_q04_c1_a1_count_suite(driver : &@driver.DatabaseDriver) -> Unit {
  let schema = build_c1_a1_count_schema()
  let tracer = @computations.ExecutionTraceBook::new()
  let registry = @computations.builtin_computation_registry(
    schema,
    tracer=Some(tracer),
  )
  let ctrl = @runtime.Controller::new(schema, driver, registry~)
  ctrl.setup()

  let tr_actors = tracer.get("global:total_actors").unwrap()
  let tr_pub = tracer.get("global:total_published").unwrap()
  let tr_social = tracer.get("global:total_social").unwrap()
  let tr_strong = tracer.get("global:total_strong").unwrap()
  let tr_active_org = tracer.get("global:active_org_count").unwrap()
  let tr_team_pub = tracer.get("Team.pub_post_count").unwrap()
  let tr_org_active = tracer.get("Org.active_team_count").unwrap()
  let tr_actor_social = tracer.get("Actor.social_count").unwrap()
  let tr_actor_strong = tracer.get("Actor.strong_follow_count").unwrap()
  let tr_actor_friend = tracer.get("Actor.friend_count").unwrap()
  let tr_actor_badge = tracer.get("Actor.badge_count").unwrap()
  let tr_badge_holder = tracer.get("Badge.holder_count").unwrap()
  let tr_follow_snap = tracer.get("Follow.global_actor_snapshot").unwrap()

  // Record baselines after initial setup
  assert_eq(tr_actors.full_recompute_count(), 1)
  assert_eq(tr_pub.full_recompute_count(), 1)
  assert_eq(tr_social.full_recompute_count(), 1)
  assert_eq(tr_strong.full_recompute_count(), 1)
  assert_eq(tr_active_org.full_recompute_count(), 1)

  // 1. Create MergedEntity concrete inputs (Person + Bot) + Badge (1:1)
  let p1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Person", Map([("name", @driver.SqlValue::Text("Alice"))]))
  let b1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Bot", Map([("name", @driver.SqlValue::Text("HelperBot"))]))
  let badge1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Badge", Map([("label", @driver.SqlValue::Text("Gold"))]))
  let p1_id = p1.id().unwrap()
  let b1_id = b1.id().unwrap()
  let badge1_id = badge1.id().unwrap()

  assert_eq(
    ctrl.get_global_value("total_actors"),
    Some(@driver.SqlValue::Int(2L)),
  )
  assert_eq(tr_actors.incremental_count(), 2)
  assert_eq(tr_actors.full_recompute_count(), 1)

  // 1:1 link via InlineFkHost (Person.badge = badge1_id)
  let badge_full_base = tr_actor_badge.full_recompute_count()
  let holder_full_base = tr_badge_holder.full_recompute_count()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Person",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1_id)),
      Map([("badge", @driver.SqlValue::Text(badge1_id))]),
    )
  assert_eq(
    ctrl
    .find_one(
      "Actor",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1_id)),
    )
    .unwrap()
    .get("badge_count"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    ctrl
    .find_one(
      "Badge",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(badge1_id)),
    )
    .unwrap()
    .get("holder_count"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(tr_actor_badge.full_recompute_count(), badge_full_base)
  assert_eq(tr_badge_holder.full_recompute_count(), holder_full_base)
  assert_true(tr_actor_badge.incremental_count() >= 1)
  assert_true(tr_badge_holder.incremental_count() >= 1)

  // 2. MergedRelation (Follow + Endorse -> ActorSocial) + FilteredRelation (StrongFollow)
  //    + Relation-hosted derived property (Follow.global_actor_snapshot)
  let social_prop_full_base = tr_actor_social.full_recompute_count()
  let strong_prop_full_base = tr_actor_strong.full_recompute_count()
  let follow1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "Follow",
      p1_id,
      b1_id,
      properties=Map([("strength", @driver.SqlValue::Int(3L))]),
    )
  let follow1_id = follow1.id().unwrap()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "Endorse",
      p1_id,
      b1_id,
      properties=Map([("strength", @driver.SqlValue::Int(8L))]),
    )
  assert_eq(
    ctrl.get_global_value("total_social"),
    Some(@driver.SqlValue::Int(2L)),
  )
  assert_eq(
    ctrl.get_global_value("total_strong"),
    Some(@driver.SqlValue::Int(0L)),
  )
  assert_eq(
    ctrl
    .find_one(
      "Actor",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1_id)),
    )
    .unwrap()
    .get("social_count"),
    Some(@driver.SqlValue::Int(2L)),
  )
  assert_eq(
    ctrl
    .find_one(
      "Actor",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1_id)),
    )
    .unwrap()
    .get("strong_follow_count"),
    Some(@driver.SqlValue::Int(0L)),
  )
  // Relation-hosted property initialized to current Actor count (2)
  assert_eq(
    ctrl
    .storage(@kernel.Cap::mint())
    .find_relation_by_id(driver, "Follow", follow1_id)
    .unwrap()
    .get("global_actor_snapshot"),
    Some(@driver.SqlValue::Int(2L)),
  )

  // Adding a third Actor must incrementally update Follow.global_actor_snapshot 2 -> 3!
  let follow_snap_full_base = tr_follow_snap.full_recompute_count()
  let p2 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Person", Map([("name", @driver.SqlValue::Text("Bob"))]))
  let p2_id = p2.id().unwrap()
  assert_eq(
    ctrl
    .storage(@kernel.Cap::mint())
    .find_relation_by_id(driver, "Follow", follow1_id)
    .unwrap()
    .get("global_actor_snapshot"),
    Some(@driver.SqlValue::Int(3L)),
  )
  assert_eq(tr_follow_snap.full_recompute_count(), follow_snap_full_base)
  assert_eq(tr_follow_snap.incremental_count(), 1)

  // Promote Follow strength 3 -> 7 -> enters FilteredRelation StrongFollow incrementally
  let social_prop_full_after_p2 = tr_actor_social.full_recompute_count()
  let strong_prop_full_after_p2 = tr_actor_strong.full_recompute_count()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_relation(
      "Follow",
      follow1_id,
      Map([("strength", @driver.SqlValue::Int(7L))]),
    )
  assert_eq(
    ctrl.get_global_value("total_strong"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    ctrl
    .find_one(
      "Actor",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1_id)),
    )
    .unwrap()
    .get("strong_follow_count"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(tr_social.full_recompute_count(), 1)
  assert_eq(tr_strong.full_recompute_count(), 1)
  assert_eq(tr_actor_social.full_recompute_count(), social_prop_full_after_p2)
  assert_eq(tr_actor_strong.full_recompute_count(), strong_prop_full_after_p2)
  assert_eq(social_prop_full_after_p2, social_prop_full_base + 1)
  assert_eq(strong_prop_full_after_p2, strong_prop_full_base + 1)
  assert_true(tr_strong.incremental_count() >= 1)
  assert_true(tr_actor_strong.incremental_count() >= 1)

  // 3. Self-symmetric n:n relation (p1 <-> b1 AND self-loop p1 <-> p1)
  let friend_full_base = tr_actor_friend.full_recompute_count()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation("Friendship", p1_id, b1_id)
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation("Friendship", p1_id, p1_id)
  assert_eq(
    ctrl
    .find_one(
      "Actor",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1_id)),
    )
    .unwrap()
    .get("friend_count"),
    Some(@driver.SqlValue::Int(2L)),
  )
  assert_eq(
    ctrl
    .find_one(
      "Actor",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(b1_id)),
    )
    .unwrap()
    .get("friend_count"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(tr_actor_friend.full_recompute_count(), friend_full_base)
  assert_eq(tr_actor_friend.incremental_count(), 3)

  // 4. 3-level agg-over-agg: Post (FilteredEntity PublishedPost) -> Team.pub_post_count -> Org.active_team_count -> Global.active_org_count
  let o1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Org", Map([("name", @driver.SqlValue::Text("Acme"))]))
  let o2 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Org", Map([("name", @driver.SqlValue::Text("Beta"))]))
  let o1_id = o1.id().unwrap()
  let o2_id = o2.id().unwrap()
  let t1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Team",
      Map([
        ("name", @driver.SqlValue::Text("Core")),
        ("org", @driver.SqlValue::Text(o1_id)),
      ]),
    )
  let t2 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Team",
      Map([
        ("name", @driver.SqlValue::Text("Labs")),
        ("org", @driver.SqlValue::Text(o2_id)),
      ]),
    )
  let t1_id = t1.id().unwrap()
  let t2_id = t2.id().unwrap()

  let team_pub_full_base = tr_team_pub.full_recompute_count()
  let org_active_full_base = tr_org_active.full_recompute_count()

  let post1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Post",
      Map([
        ("title", @driver.SqlValue::Text("Draft1")),
        ("status", @driver.SqlValue::Text("draft")),
        ("team", @driver.SqlValue::Text(t1_id)),
      ]),
    )
  let post1_id = post1.id().unwrap()
  assert_eq(
    ctrl.get_global_value("total_published"),
    Some(@driver.SqlValue::Int(0L)),
  )
  assert_eq(
    ctrl.get_global_value("active_org_count"),
    Some(@driver.SqlValue::Int(0L)),
  )

  // Publish post1 -> ripples across all 3 levels incrementally!
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Post",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(post1_id)),
      Map([("status", @driver.SqlValue::Text("published"))]),
    )
  assert_eq(
    ctrl.get_global_value("total_published"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    ctrl
    .find_one(
      "Team",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t1_id)),
    )
    .unwrap()
    .get("pub_post_count"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    ctrl
    .find_one("Org", @storage.MatchExp::Eq("id", @driver.SqlValue::Text(o1_id)))
    .unwrap()
    .get("active_team_count"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    ctrl.get_global_value("active_org_count"),
    Some(@driver.SqlValue::Int(1L)),
  )

  // Rebind post1 from Team t1 (Org o1) -> Team t2 (Org o2)
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Post",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(post1_id)),
      Map([("team", @driver.SqlValue::Text(t2_id))]),
    )
  assert_eq(
    ctrl
    .find_one(
      "Team",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t1_id)),
    )
    .unwrap()
    .get("pub_post_count"),
    Some(@driver.SqlValue::Int(0L)),
  )
  assert_eq(
    ctrl
    .find_one(
      "Team",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t2_id)),
    )
    .unwrap()
    .get("pub_post_count"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    ctrl
    .find_one("Org", @storage.MatchExp::Eq("id", @driver.SqlValue::Text(o1_id)))
    .unwrap()
    .get("active_team_count"),
    Some(@driver.SqlValue::Int(0L)),
  )
  assert_eq(
    ctrl
    .find_one("Org", @storage.MatchExp::Eq("id", @driver.SqlValue::Text(o2_id)))
    .unwrap()
    .get("active_team_count"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    ctrl.get_global_value("active_org_count"),
    Some(@driver.SqlValue::Int(1L)),
  )

  // Verify ZERO extra full recomputes across all 3 levels during incremental mutations
  assert_eq(tr_pub.full_recompute_count(), 1)
  assert_eq(tr_team_pub.full_recompute_count(), team_pub_full_base)
  assert_eq(tr_org_active.full_recompute_count(), org_active_full_base)
  assert_eq(tr_active_org.full_recompute_count(), 1)
  assert_true(tr_team_pub.incremental_count() >= 3)
  assert_true(tr_org_active.incremental_count() >= 3)
  assert_true(tr_active_org.incremental_count() >= 1)

  // 5. Reconcile final state against a fresh-DB from-scratch full-recompute oracle
  let oracle_db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let oracle_schema = build_c1_a1_count_schema()
  let oracle_storage = @storage.ERStorage::new(
    oracle_schema,
    oracle_db.dialect(),
  )
  oracle_storage.setup(oracle_db)
  let evs : Array[@storage.RecordMutationEvent] = []
  let ob1 = oracle_storage.create(
    @kernel.Cap::mint(),
    oracle_db,
    "Badge",
    Map([("label", @driver.SqlValue::Text("Gold"))]),
    evs,
  )
  let op1 = oracle_storage.create(
    @kernel.Cap::mint(),
    oracle_db,
    "Person",
    Map([
      ("name", @driver.SqlValue::Text("Alice")),
      ("badge", @driver.SqlValue::Text(ob1.id().unwrap())),
    ]),
    evs,
  )
  let op2 = oracle_storage.create(
    @kernel.Cap::mint(),
    oracle_db,
    "Person",
    Map([("name", @driver.SqlValue::Text("Bob"))]),
    evs,
  )
  let obot = oracle_storage.create(
    @kernel.Cap::mint(),
    oracle_db,
    "Bot",
    Map([("name", @driver.SqlValue::Text("HelperBot"))]),
    evs,
  )
  let _ = oracle_storage.create_relation(
    @kernel.Cap::mint(),
    oracle_db,
    "Follow",
    op1.id().unwrap(),
    obot.id().unwrap(),
    evs,
    properties=Map([("strength", @driver.SqlValue::Int(7L))]),
  )
  let _ = oracle_storage.create_relation(
    @kernel.Cap::mint(),
    oracle_db,
    "Endorse",
    op1.id().unwrap(),
    obot.id().unwrap(),
    evs,
    properties=Map([("strength", @driver.SqlValue::Int(8L))]),
  )
  let _ = oracle_storage.create_relation(
    @kernel.Cap::mint(),
    oracle_db,
    "Friendship",
    op1.id().unwrap(),
    obot.id().unwrap(),
    evs,
  )
  let _ = oracle_storage.create_relation(
    @kernel.Cap::mint(),
    oracle_db,
    "Friendship",
    op1.id().unwrap(),
    op1.id().unwrap(),
    evs,
  )
  let oo1 = oracle_storage.create(
    @kernel.Cap::mint(),
    oracle_db,
    "Org",
    Map([("name", @driver.SqlValue::Text("Acme"))]),
    evs,
  )
  let oo2 = oracle_storage.create(
    @kernel.Cap::mint(),
    oracle_db,
    "Org",
    Map([("name", @driver.SqlValue::Text("Beta"))]),
    evs,
  )
  let _ = oracle_storage.create(
    @kernel.Cap::mint(),
    oracle_db,
    "Team",
    Map([
      ("name", @driver.SqlValue::Text("Core")),
      ("org", @driver.SqlValue::Text(oo1.id().unwrap())),
    ]),
    evs,
  )
  let ot2 = oracle_storage.create(
    @kernel.Cap::mint(),
    oracle_db,
    "Team",
    Map([
      ("name", @driver.SqlValue::Text("Labs")),
      ("org", @driver.SqlValue::Text(oo2.id().unwrap())),
    ]),
    evs,
  )
  let _ = oracle_storage.create(
    @kernel.Cap::mint(),
    oracle_db,
    "Post",
    Map([
      ("title", @driver.SqlValue::Text("Draft1")),
      ("status", @driver.SqlValue::Text("published")),
      ("team", @driver.SqlValue::Text(ot2.id().unwrap())),
    ]),
    evs,
  )
  let oracle_ctrl = @runtime.Controller::new(
    oracle_schema,
    oracle_db,
    registry=@computations.builtin_computation_registry(oracle_schema),
  )
  oracle_ctrl.setup()
  assert_eq(
    ctrl.get_global_value("total_actors"),
    oracle_ctrl.get_global_value("total_actors"),
  )
  assert_eq(
    ctrl.get_global_value("total_published"),
    oracle_ctrl.get_global_value("total_published"),
  )
  assert_eq(
    ctrl.get_global_value("total_social"),
    oracle_ctrl.get_global_value("total_social"),
  )
  assert_eq(
    ctrl.get_global_value("total_strong"),
    oracle_ctrl.get_global_value("total_strong"),
  )
  assert_eq(
    ctrl.get_global_value("active_org_count"),
    oracle_ctrl.get_global_value("active_org_count"),
  )
  assert_eq(
    ctrl
    .find_one(
      "Actor",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p2_id)),
    )
    .unwrap()
    .get("friend_count"),
    oracle_ctrl
    .find_one(
      "Actor",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(op2.id().unwrap())),
    )
    .unwrap()
    .get("friend_count"),
  )
  oracle_db.close()
}

///|
async test "Count across full scopes, relation-hosted property, views, symmetric relations, and 3-level agg-over-agg on SQLite" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  verify_q04_c1_a1_count_suite(db)
  db.close()
}

///|
async test "Count across full scopes, relation-hosted property, views, symmetric relations, and 3-level agg-over-agg on PostgreSQL" {
  @driver.with_isolated_pg_db("q04_c1_a1", async fn(pg) {
    verify_q04_c1_a1_count_suite(pg)
  })
}

///|
fn build_c1_a2_summation_schema() -> @core.Schema raise Error {
  let shipping_tier = @core.Entity::new("ShippingTier", properties=[
    @core.Property::string("code", nullable=false),
    @core.Property::float("base_fee", nullable=true),
  ])
  let product = @core.Entity::new("Product", properties=[
    @core.Property::string("sku", nullable=false),
    @core.Property::float("price", nullable=true),
    @core.Property::boolean(
      "active",
      default_value=Some(@core.DefaultValueSpec::Literal(Json::boolean(true))),
    ),
  ])
  let active_product = @core.Entity::filtered(
    "ActiveProduct",
    base_entity="Product",
    match_exp=@core.BoolExp::atom(
      "active",
      @core.MatchOp::Eq(Json::boolean(true)),
    ),
  )
  let order = @core.Entity::new("Order", properties=[
    @core.Property::string("code", nullable=false),
    @core.Property::string("status", nullable=false),
    // Link-only Summation on JoinTableLink (ZERO DB query incremental!)
    @core.Property::int(
      "link_qty_sum",
      computation=Some(
        @core.ComputationSpec::Summation({
          record_name: "OrderItem",
          property_name: Some("items"),
          value_field: "qty",
          match_exp: None,
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    // Cross-entity WeightedSummation: link.qty * target.price!
    @core.Property::float(
      "weighted_total",
      computation=Some(
        @core.ComputationSpec::WeightedSummation({
          record_name: "OrderItem",
          property_name: Some("items"),
          weight_field: "qty",
          value_field: "price",
          match_exp: None,
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    // Cross-entity WeightedSummation over FilteredEntity target ActiveProduct!
    @core.Property::float(
      "active_weighted_total",
      computation=Some(
        @core.ComputationSpec::WeightedSummation({
          record_name: "ActiveProduct",
          property_name: Some("items"),
          weight_field: "qty",
          value_field: "price",
          match_exp: None,
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    // InlineFkHost Summation: reads ShippingTier.base_fee (single-target FK lookup)
    @core.Property::float(
      "shipping_fee_view",
      computation=Some(
        @core.ComputationSpec::Summation({
          record_name: "ShippingTier",
          property_name: Some("shipping_tier"),
          value_field: "base_fee",
          match_exp: None,
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
  ])
  let customer_with_bonus = @core.Entity::new("Customer", properties=[
    @core.Property::string("name", nullable=false),
    @core.Property::float(
      "lifetime_spend",
      computation=Some(
        @core.ComputationSpec::Summation({
          record_name: "Order",
          property_name: Some("orders"),
          value_field: "weighted_total",
          match_exp: None,
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.Property::float(
      "paid_order_sum",
      computation=Some(
        @core.ComputationSpec::Summation({
          record_name: "PaidOrder",
          property_name: Some("orders"),
          value_field: "weighted_total",
          match_exp: None,
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.Property::int(
      "int_qty_total",
      computation=Some(
        @core.ComputationSpec::Summation({
          record_name: "Order",
          property_name: Some("orders"),
          value_field: "link_qty_sum",
          match_exp: None,
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
  ])
  let paid_order = @core.Entity::filtered(
    "PaidOrder",
    base_entity="Order",
    match_exp=@core.BoolExp::atom(
      "status",
      @core.MatchOp::Eq(Json::string("paid")),
    ),
  )
  let customer_orders = @core.Relation::new(
    name=Some("CustomerOrders"),
    source="Order",
    source_property="customer",
    target="Customer",
    target_property="orders",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let order_shipping = @core.Relation::new(
    name=Some("OrderShipping"),
    source="Order",
    source_property="shipping_tier",
    target="ShippingTier",
    target_property="orders",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let order_items = @core.Relation::new(
    name=Some("OrderItem"),
    source="Order",
    source_property="items",
    target="Product",
    target_property="orders",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::int("qty", nullable=true),
      @core.Property::float("discount", nullable=true),
    ],
  )
  let grand_revenue = @core.RealDictionary::new(
    "grand_revenue",
    @core.ScalarType::Float,
    computation=Some(
      @core.ComputationSpec::Summation({
        record_name: "Customer",
        property_name: None,
        value_field: "lifetime_spend",
        match_exp: None,
        attribute_query: [],
        callback_name: None,
      }),
    ),
  )
  let global_custom_sum = @core.RealDictionary::new(
    "global_custom_sum",
    @core.ScalarType::Float,
    computation=Some(
      @core.ComputationSpec::Summation({
        record_name: "Product",
        property_name: None,
        value_field: "price",
        match_exp: None,
        attribute_query: ["price"],
        callback_name: Some("double_price"),
      }),
    ),
  )
  let global_custom_weighted = @core.RealDictionary::new(
    "global_custom_weighted",
    @core.ScalarType::Float,
    computation=Some(
      @core.ComputationSpec::WeightedSummation({
        record_name: "OrderItem",
        property_name: None,
        weight_field: "qty",
        value_field: "discount",
        match_exp: None,
        attribute_query: ["qty", "discount"],
        callback_name: Some("qty_times_discount"),
      }),
    ),
  )
  let dual_update_ix = @core.Interaction::new(
    name="DualUpdateAndMaybeAbort",
    action=@core.Action::new("dualUpdate", kind=@core.ActionKind::Update),
  )

  @core.Schema::new(
    entities=[
      customer_with_bonus, shipping_tier, order, paid_order, product, active_product,
    ],
    relations=[customer_orders, order_shipping, order_items],
    dictionaries=[grand_revenue, global_custom_sum, global_custom_weighted],
    interactions=[dual_update_ix],
  )
}

///|
async fn verify_q04_c1_a2_summation_suite(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let schema = build_c1_a2_summation_schema()
  let tracer = @computations.ExecutionTraceBook::new()
  let callbacks = @computations.ComputationCallbacks::new()
  callbacks.register_summation_callback("double_price", fn(rec) {
    match rec.get("price") {
      Some(@driver.SqlValue::Float(p)) => p * 2.0
      Some(@driver.SqlValue::Int(i)) => i.to_double() * 2.0
      _ => 0.0
    }
  })
  callbacks.register_weighted_summation_callback("qty_times_discount", fn(rec) {
    let w = match rec.get("qty") {
      Some(@driver.SqlValue::Int(i)) => i.to_double()
      Some(@driver.SqlValue::Float(f)) => f
      _ => 0.0
    }
    let v = match rec.get("discount") {
      Some(@driver.SqlValue::Float(f)) => f
      Some(@driver.SqlValue::Int(i)) => i.to_double()
      _ => 0.0
    }
    (w, v)
  })
  let ctrl = @runtime.Controller::new(schema, driver)
  @computations.register_builtin_computations_on_controller(
    ctrl,
    tracer=Some(tracer),
    callbacks=Some(callbacks),
  )

  ctrl.register_action("DualUpdateAndMaybeAbort", async fn(wctx, ictx) {
    let link_id = match ictx.payload.get("link_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let prod_id = match ictx.payload.get("prod_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let new_qty = ictx.payload.get("qty").unwrap_or(@driver.SqlValue::Int(1L))
    let new_price = ictx.payload
      .get("price")
      .unwrap_or(@driver.SqlValue::Float(0.0))
    let _ = wctx.update_relation("OrderItem", link_id, Map([("qty", new_qty)]))
    let _ = wctx.update_fact(
      "Product",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(prod_id)),
      Map([("price", new_price)]),
    )
    if ictx.payload.get("abort") == Some(@driver.SqlValue::Bool(true)) {
      raise @runtime.RuntimeError::ActionFailed(
        interaction="DualUpdateAndMaybeAbort",
        message="injected rollback",
      )
    }
  })

  ctrl.setup()

  let tr_grand = tracer.get("global:grand_revenue").unwrap()
  let tr_custom_sum = tracer.get("global:global_custom_sum").unwrap()
  let tr_custom_w = tracer.get("global:global_custom_weighted").unwrap()
  let tr_order_w = tracer.get("Order.weighted_total").unwrap()
  let tr_order_active_w = tracer.get("Order.active_weighted_total").unwrap()
  let tr_order_qty = tracer.get("Order.link_qty_sum").unwrap()
  let tr_order_fee = tracer.get("Order.shipping_fee_view").unwrap()
  let tr_cust_spend = tracer.get("Customer.lifetime_spend").unwrap()
  let tr_cust_paid = tracer.get("Customer.paid_order_sum").unwrap()

  // Empty set -> 0.0
  assert_float_close(ctrl.get_global_value("grand_revenue"), 0.0)
  assert_float_close(ctrl.get_global_value("global_custom_sum"), 0.0)
  assert_float_close(ctrl.get_global_value("global_custom_weighted"), 0.0)

  let c1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Customer", Map([("name", @driver.SqlValue::Text("Alice"))]))
  let c2 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Customer", Map([("name", @driver.SqlValue::Text("Bob"))]))
  let tier1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "ShippingTier",
      Map([
        ("code", @driver.SqlValue::Text("EXPRESS")),
        ("base_fee", @driver.SqlValue::Float(12.5)),
      ]),
    )
  let tier2 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "ShippingTier",
      Map([
        ("code", @driver.SqlValue::Text("FREE")),
        ("base_fee", @driver.SqlValue::Null),
      ]),
    )
  let c1_id = c1.id().unwrap()
  let c2_id = c2.id().unwrap()
  let tier1_id = tier1.id().unwrap()
  let tier2_id = tier2.id().unwrap()

  let o1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Order",
      Map([
        ("code", @driver.SqlValue::Text("ORD-1")),
        ("status", @driver.SqlValue::Text("draft")),
        ("customer", @driver.SqlValue::Text(c1_id)),
        ("shipping_tier", @driver.SqlValue::Text(tier1_id)),
      ]),
    )
  let o1_id = o1.id().unwrap()

  // InlineFkHost Summation read tier1.base_fee = 12.5
  assert_float_close(
    ctrl
    .find_one(
      "Order",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(o1_id)),
    )
    .unwrap()
    .get("shipping_fee_view"),
    12.5,
  )

  let p1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Product",
      Map([
        ("sku", @driver.SqlValue::Text("SKU-A")),
        ("price", @driver.SqlValue::Float(10.0)),
      ]),
    )
  let p2 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Product",
      Map([
        ("sku", @driver.SqlValue::Text("SKU-B")),
        ("price", @driver.SqlValue::Null),
      ]),
    )
  let p1_id = p1.id().unwrap()
  let p2_id = p2.id().unwrap()

  let full_grand_base = tr_grand.full_recompute_count()
  let full_custom_sum_base = tr_custom_sum.full_recompute_count()
  let full_custom_w_base = tr_custom_w.full_recompute_count()
  let full_order_w_base = tr_order_w.full_recompute_count()
  let full_order_active_w_base = tr_order_active_w.full_recompute_count()
  let full_order_qty_base = tr_order_qty.full_recompute_count()
  let full_order_fee_base = tr_order_fee.full_recompute_count()
  let full_cust_spend_base = tr_cust_spend.full_recompute_count()
  let full_cust_paid_base = tr_cust_paid.full_recompute_count()

  // Link p1 (qty=2, price=10, discount=1.5) and p2 (qty=3, price=NULL -> 0.0, discount=NULL -> 0.0)
  let l1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "OrderItem",
      o1_id,
      p1_id,
      properties=Map([
        ("qty", @driver.SqlValue::Int(2L)),
        ("discount", @driver.SqlValue::Float(1.5)),
      ]),
    )
  let l2 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "OrderItem",
      o1_id,
      p2_id,
      properties=Map([
        ("qty", @driver.SqlValue::Int(3L)),
        ("discount", @driver.SqlValue::Null),
      ]),
    )
  let l1_id = l1.id().unwrap()
  let l2_id = l2.id().unwrap()
  ignore(l2_id)

  // Weighted: 2*10 + 3*0 = 20.0; link_qty_sum = 5; paid_order_sum = 0.0 (draft)
  assert_float_close(
    ctrl
    .find_one(
      "Order",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(o1_id)),
    )
    .unwrap()
    .get("weighted_total"),
    20.0,
  )
  assert_eq(
    ctrl
    .find_one(
      "Order",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(o1_id)),
    )
    .unwrap()
    .get("link_qty_sum"),
    Some(@driver.SqlValue::Int(5L)),
  )
  assert_float_close(
    ctrl
    .find_one(
      "Customer",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(c1_id)),
    )
    .unwrap()
    .get("lifetime_spend"),
    20.0,
  )
  assert_float_close(
    ctrl
    .find_one(
      "Customer",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(c1_id)),
    )
    .unwrap()
    .get("paid_order_sum"),
    0.0,
  )
  assert_eq(
    ctrl
    .find_one(
      "Customer",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(c1_id)),
    )
    .unwrap()
    .get("int_qty_total"),
    Some(@driver.SqlValue::Int(5L)),
  )
  assert_float_close(ctrl.get_global_value("grand_revenue"), 20.0)
  assert_float_close(ctrl.get_global_value("global_custom_sum"), 20.0)
  assert_float_close(ctrl.get_global_value("global_custom_weighted"), 3.0)

  // Unrelated update (Product.sku) must Skip!
  let skips_before = tr_order_w.skip_count()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Product",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1_id)),
      Map([("sku", @driver.SqlValue::Text("SKU-A-V2"))]),
    )
  assert_true(tr_order_w.skip_count() > skips_before)

  // CRITICAL: Simultaneous link.qty (2 -> 3) AND Product.price (10 -> 15) in ONE transaction!
  // Expected weighted_total = 3 * 15 = 45.0 (no cross-term double counting!)
  let _ = ctrl.dispatch(
    "DualUpdateAndMaybeAbort",
    @runtime.InteractionContext::new(
      payload=Map([
        ("link_id", @driver.SqlValue::Text(l1_id)),
        ("prod_id", @driver.SqlValue::Text(p1_id)),
        ("qty", @driver.SqlValue::Int(3L)),
        ("price", @driver.SqlValue::Float(15.0)),
      ]),
    ),
  )
  assert_float_close(
    ctrl
    .find_one(
      "Order",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(o1_id)),
    )
    .unwrap()
    .get("weighted_total"),
    45.0,
  )
  assert_float_close(ctrl.get_global_value("grand_revenue"), 45.0)
  assert_float_close(ctrl.get_global_value("global_custom_sum"), 30.0)
  assert_float_close(ctrl.get_global_value("global_custom_weighted"), 4.5)

  // Aborted dual update must roll back both DB values and per-link item states cleanly!
  let mut aborted = false
  try {
    let _ = ctrl.dispatch(
      "DualUpdateAndMaybeAbort",
      @runtime.InteractionContext::new(
        payload=Map([
          ("link_id", @driver.SqlValue::Text(l1_id)),
          ("prod_id", @driver.SqlValue::Text(p1_id)),
          ("qty", @driver.SqlValue::Int(10L)),
          ("price", @driver.SqlValue::Float(100.0)),
          ("abort", @driver.SqlValue::Bool(true)),
        ]),
      ),
    )
  } catch {
    @runtime.RuntimeError::ActionFailed(..) => aborted = true
    _ => ()
  }
  assert_true(aborted)
  assert_float_close(
    ctrl
    .find_one(
      "Order",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(o1_id)),
    )
    .unwrap()
    .get("weighted_total"),
    45.0,
  )
  assert_float_close(ctrl.get_global_value("grand_revenue"), 45.0)

  // Subsequent price update on p2 (NULL -> 4.0) adds 3*4 = 12.0 -> 57.0
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Product",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p2_id)),
      Map([("price", @driver.SqlValue::Float(4.0))]),
    )
  assert_float_close(
    ctrl
    .find_one(
      "Order",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(o1_id)),
    )
    .unwrap()
    .get("weighted_total"),
    57.0,
  )

  // Mark Order paid -> PaidOrder FilteredEntity entry -> c1.paid_order_sum = 57.0
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Order",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(o1_id)),
      Map([("status", @driver.SqlValue::Text("paid"))]),
    )
  assert_float_close(
    ctrl
    .find_one(
      "Customer",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(c1_id)),
    )
    .unwrap()
    .get("paid_order_sum"),
    57.0,
  )

  // Update ShippingTier tier1.base_fee 12.5 -> 25.0 -> Order.shipping_fee_view updates incrementally!
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "ShippingTier",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(tier1_id)),
      Map([("base_fee", @driver.SqlValue::Float(25.0))]),
    )
  assert_float_close(
    ctrl
    .find_one(
      "Order",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(o1_id)),
    )
    .unwrap()
    .get("shipping_fee_view"),
    25.0,
  )

  // Rebind Order o1 from Customer c1 -> Customer c2 and ShippingTier tier1 -> tier2 (base_fee = NULL -> 0.0)
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Order",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(o1_id)),
      Map([
        ("customer", @driver.SqlValue::Text(c2_id)),
        ("shipping_tier", @driver.SqlValue::Text(tier2_id)),
      ]),
    )
  assert_float_close(
    ctrl
    .find_one(
      "Customer",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(c1_id)),
    )
    .unwrap()
    .get("lifetime_spend"),
    0.0,
  )
  assert_float_close(
    ctrl
    .find_one(
      "Customer",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(c1_id)),
    )
    .unwrap()
    .get("paid_order_sum"),
    0.0,
  )
  assert_float_close(
    ctrl
    .find_one(
      "Customer",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(c2_id)),
    )
    .unwrap()
    .get("lifetime_spend"),
    57.0,
  )
  assert_float_close(
    ctrl
    .find_one(
      "Customer",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(c2_id)),
    )
    .unwrap()
    .get("paid_order_sum"),
    57.0,
  )
  assert_float_close(
    ctrl
    .find_one(
      "Order",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(o1_id)),
    )
    .unwrap()
    .get("shipping_fee_view"),
    0.0,
  )

  // Delete physical Product p2 -> cascades OrderItem l2 -> weighted_total 57 -> 45, link_qty_sum 6 -> 3
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "Product",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p2_id)),
    )
  assert_float_close(
    ctrl
    .find_one(
      "Order",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(o1_id)),
    )
    .unwrap()
    .get("weighted_total"),
    45.0,
  )
  assert_eq(
    ctrl
    .find_one(
      "Order",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(o1_id)),
    )
    .unwrap()
    .get("link_qty_sum"),
    Some(@driver.SqlValue::Int(3L)),
  )
  assert_float_close(ctrl.get_global_value("grand_revenue"), 45.0)

  // FilteredEntity target on JoinTableLink: deactivate p1 -> active_weighted_total drops 45 -> 0,
  // mutate qty & price while inactive (stays 0), then reactivate p1 -> jumps directly to new 4*20=80!
  assert_float_close(
    ctrl
    .find_one(
      "Order",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(o1_id)),
    )
    .unwrap()
    .get("active_weighted_total"),
    45.0,
  )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Product",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1_id)),
      Map([("active", @driver.SqlValue::Bool(false))]),
    )
  assert_float_close(
    ctrl
    .find_one(
      "Order",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(o1_id)),
    )
    .unwrap()
    .get("active_weighted_total"),
    0.0,
  )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_relation(
      "OrderItem",
      l1_id,
      Map([("qty", @driver.SqlValue::Int(4L))]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Product",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1_id)),
      Map([("price", @driver.SqlValue::Float(20.0))]),
    )
  assert_float_close(
    ctrl
    .find_one(
      "Order",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(o1_id)),
    )
    .unwrap()
    .get("active_weighted_total"),
    0.0,
  )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Product",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1_id)),
      Map([("active", @driver.SqlValue::Bool(true))]),
    )
  assert_float_close(
    ctrl
    .find_one(
      "Order",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(o1_id)),
    )
    .unwrap()
    .get("active_weighted_total"),
    80.0,
  )
  assert_float_close(
    ctrl
    .find_one(
      "Order",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(o1_id)),
    )
    .unwrap()
    .get("weighted_total"),
    80.0,
  )
  assert_eq(tr_order_active_w.full_recompute_count(), full_order_active_w_base)
  assert_true(tr_order_active_w.incremental_count() >= 4)

  // Non-finite float safety (NaN & Infinity -> normalized to 0.0 without poisoning sum)
  // Note: p1.price is now 20.0 -> global_custom_sum is 40.0
  let nan_val = 0.0 / 0.0
  let inf_val = 1.0 / 0.0
  let p_dirty = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Product",
      Map([
        ("sku", @driver.SqlValue::Text("SKU-DIRTY")),
        ("price", @driver.SqlValue::Float(nan_val)),
      ]),
    )
  let p_dirty_id = p_dirty.id().unwrap()
  assert_float_close(ctrl.get_global_value("global_custom_sum"), 40.0)
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Product",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p_dirty_id)),
      Map([("price", @driver.SqlValue::Float(inf_val))]),
    )
  assert_float_close(ctrl.get_global_value("global_custom_sum"), 40.0)
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Product",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p_dirty_id)),
      Map([("price", @driver.SqlValue::Float(5.0))]),
    )
  assert_float_close(ctrl.get_global_value("global_custom_sum"), 50.0)

  // STRICT ExecutionTrace assertions: ZERO full recomputations after initial setup!
  assert_eq(tr_grand.full_recompute_count(), full_grand_base)
  assert_eq(tr_custom_sum.full_recompute_count(), full_custom_sum_base)
  assert_eq(tr_custom_w.full_recompute_count(), full_custom_w_base)
  assert_eq(tr_order_w.full_recompute_count(), full_order_w_base)
  assert_eq(tr_order_qty.full_recompute_count(), full_order_qty_base)
  assert_eq(tr_order_fee.full_recompute_count(), full_order_fee_base)
  assert_eq(tr_cust_spend.full_recompute_count(), full_cust_spend_base)
  assert_eq(tr_cust_paid.full_recompute_count(), full_cust_paid_base)
  assert_true(tr_grand.incremental_count() >= 4)
  assert_true(tr_order_w.incremental_count() >= 4)
  assert_true(tr_order_qty.incremental_count() >= 4)
  assert_true(tr_order_fee.incremental_count() >= 2)
  assert_true(tr_cust_spend.incremental_count() >= 4)
  assert_true(tr_cust_paid.incremental_count() >= 3)
  assert_true(tr_custom_sum.incremental_count() >= 3)
  assert_true(tr_custom_w.incremental_count() >= 2)

  // Fail-fast check for unregistered Summation / WeightedSummation callbacks
  let missing_cb_schema = @core.Schema::new(
    entities=[@core.Entity::new("Row", properties=[@core.Property::float("v")])],
    dictionaries=[
      @core.RealDictionary::new(
        "bad_sum",
        @core.ScalarType::Float,
        computation=Some(
          @core.ComputationSpec::Summation({
            record_name: "Row",
            property_name: None,
            value_field: "v",
            match_exp: None,
            attribute_query: [],
            callback_name: Some("missing_cb"),
          }),
        ),
      ),
    ],
  )
  let tmp_db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let tmp_ctrl = @runtime.Controller::new(
    missing_cb_schema,
    tmp_db,
    registry=@computations.builtin_computation_registry(missing_cb_schema),
  )
  let mut missing_cb_failed = false
  tmp_ctrl.setup() catch {
    @runtime.RuntimeError::ComputationFailed(..) => missing_cb_failed = true
    _ => ()
  }
  assert_true(missing_cb_failed)
  tmp_db.close()
}

///|
async test "Summation & WeightedSummation across global/property/join-table/callbacks/NULL-as-0 and strict Incremental trace on SQLite" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  verify_q04_c1_a2_summation_suite(db)
  db.close()
}

///|
async test "Summation & WeightedSummation across global/property/join-table/callbacks/NULL-as-0 and strict Incremental trace on PostgreSQL" {
  @driver.with_isolated_pg_db("q04_c1_a2", async fn(pg) {
    verify_q04_c1_a2_summation_suite(pg)
  })
}

///|
fn build_c1_a3_average_schema() -> @core.Schema raise Error {
  let course = @core.Entity::new("Course", properties=[
    @core.Property::string("title", nullable=false),
    @core.Property::boolean("active", nullable=false),
    @core.Property::float(
      "avg_score",
      computation=Some(
        @core.ComputationSpec::Average({
          record_name: "Submission",
          property_name: Some("submissions"),
          value_field: "score",
          match_exp: None,
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.Property::float(
      "passed_avg_score",
      computation=Some(
        @core.ComputationSpec::Average({
          record_name: "Submission",
          property_name: Some("submissions"),
          value_field: "score",
          match_exp: Some(
            @core.BoolExp::atom(
              "graded",
              @core.MatchOp::Eq(Json::boolean(true)),
            ),
          ),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.Property::float(
      "peer_avg_rating",
      computation=Some(
        @core.ComputationSpec::Average({
          record_name: "Reviewer",
          property_name: Some("reviewers"),
          value_field: "rating",
          match_exp: None,
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.Property::float("active_avg_score", nullable=true),
  ])
  let active_course = @core.Entity::filtered(
    "ActiveCourse",
    base_entity="Course",
    match_exp=@core.BoolExp::atom(
      "active",
      @core.MatchOp::Eq(Json::boolean(true)),
    ),
  )
  let submission = @core.Entity::new("Submission", properties=[
    @core.Property::float("score", nullable=true),
    @core.Property::boolean("graded", nullable=false),
  ])
  let reviewer = @core.Entity::new("Reviewer", properties=[
    @core.Property::string("name", nullable=false),
    @core.Property::float("rating", nullable=true),
  ])
  let course_subs = @core.Relation::new(
    name=Some("CourseSubmissions"),
    source="Submission",
    source_property="course",
    target="Course",
    target_property="submissions",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let course_reviewers = @core.Relation::new(
    name=Some("CourseReviewers"),
    source="Course",
    source_property="reviewers",
    target="Reviewer",
    target_property="courses",
    cardinality=@core.Cardinality::ManyToMany,
  )
  let global_avg = @core.RealDictionary::new(
    "global_avg_score",
    @core.ScalarType::Float,
    computation=Some(
      @core.ComputationSpec::Average({
        record_name: "Submission",
        property_name: None,
        value_field: "score",
        match_exp: None,
        attribute_query: [],
        callback_name: None,
      }),
    ),
  )
  let global_cb_avg = @core.RealDictionary::new(
    "global_cb_avg",
    @core.ScalarType::Float,
    computation=Some(
      @core.ComputationSpec::Average({
        record_name: "Submission",
        property_name: None,
        value_field: "score",
        match_exp: None,
        attribute_query: ["score"],
        callback_name: Some("curved_score"),
      }),
    ),
  )
  let submit_ix = @core.Interaction::new(
    name="SubmitAndMaybeAbort",
    action=@core.Action::new("submitScore", kind=@core.ActionKind::Create),
  )

  @core.Schema::new(
    entities=[course, active_course, submission, reviewer],
    relations=[course_subs, course_reviewers],
    dictionaries=[global_avg, global_cb_avg],
    interactions=[submit_ix],
  )
}

///|
async fn verify_q04_c1_a3_average_suite(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let schema = build_c1_a3_average_schema()
  let tracer = @computations.ExecutionTraceBook::new()
  let callbacks = @computations.ComputationCallbacks::new()
  callbacks.register_average_callback("curved_score", fn(rec) {
    match rec.get("score") {
      Some(@driver.SqlValue::Float(s)) => s + 10.0
      Some(@driver.SqlValue::Int(i)) => i.to_double() + 10.0
      _ => 0.0
    }
  })
  let reg = @computations.builtin_computation_registry(
    schema,
    tracer=Some(tracer),
    callbacks=Some(callbacks),
  )
  let active_avg_handle = @computations.AverageHandle::new(
    "ActiveCourse.active_avg_score",
    @runtime.ComputationTarget::Property(
      entity="ActiveCourse",
      property="active_avg_score",
    ),
    {
      record_name: "Submission",
      property_name: Some("submissions"),
      value_field: "score",
      match_exp: None,
      attribute_query: [],
      callback_name: None,
    },
    schema=Some(schema),
    trace=Some(tracer.get_or_create("ActiveCourse.active_avg_score")),
    callbacks=Some(callbacks),
  )
  reg.register_handle(@kernel.Cap::mint(), active_avg_handle)
  let ctrl = @runtime.Controller::new(schema, driver, registry=reg)

  ctrl.register_action("SubmitAndMaybeAbort", async fn(wctx, ictx) {
    let cid = match ictx.payload.get("course_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let score = ictx.payload.get("score").unwrap_or(@driver.SqlValue::Null)
    let _ = wctx.create_fact(
      "Submission",
      Map([
        ("course", @driver.SqlValue::Text(cid)),
        ("score", score),
        ("graded", @driver.SqlValue::Bool(true)),
      ]),
    )
    if ictx.payload.get("abort") == Some(@driver.SqlValue::Bool(true)) {
      raise @runtime.RuntimeError::ActionFailed(
        interaction="SubmitAndMaybeAbort",
        message="rollback average tx",
      )
    }
  })

  ctrl.setup()

  let tr_gavg = tracer.get("global:global_avg_score").unwrap()
  let tr_cb_avg = tracer.get("global:global_cb_avg").unwrap()
  let tr_cavg = tracer.get("Course.avg_score").unwrap()
  let tr_pavg = tracer.get("Course.passed_avg_score").unwrap()
  let tr_ravg = tracer.get("Course.peer_avg_rating").unwrap()
  let tr_active_avg = tracer.get("ActiveCourse.active_avg_score").unwrap()

  // Empty set -> 0.0
  assert_float_close(ctrl.get_global_value("global_avg_score"), 0.0)
  assert_float_close(ctrl.get_global_value("global_cb_avg"), 0.0)
  assert_eq(tr_gavg.full_recompute_count(), 1)

  // Verify _RealDictionary_ transactional state key exists under the `__axiom_avg__:` namespace
  assert_true(
    ctrl.get_global_value(
      @storage.internal_state_key(
        "global:global_avg_score",
        Average(host_id=None),
      ),
    )
    is Some(_),
  )

  let c1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Course",
      Map([
        ("title", @driver.SqlValue::Text("Algorithms")),
        ("active", @driver.SqlValue::Bool(false)),
      ]),
    )
  let c1_id = c1.id().unwrap()

  let full_gavg_base = tr_gavg.full_recompute_count()
  let full_cb_base = tr_cb_avg.full_recompute_count()
  let full_cavg_base = tr_cavg.full_recompute_count()
  let full_pavg_base = tr_pavg.full_recompute_count()
  let full_ravg_base = tr_ravg.full_recompute_count()

  // 1. Same-average count growth: [10.0] -> [10.0, 10.0] -> [10.0, 10.0, 40.0] => 20.0!
  //    Also course c1 is inactive (outside ActiveCourse view), so active_avg_score skips cleanly.
  let s1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Submission",
      Map([
        ("course", @driver.SqlValue::Text(c1_id)),
        ("score", @driver.SqlValue::Float(10.0)),
        ("graded", @driver.SqlValue::Bool(true)),
      ]),
    )
  let s2 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Submission",
      Map([
        ("course", @driver.SqlValue::Text(c1_id)),
        ("score", @driver.SqlValue::Float(10.0)),
        ("graded", @driver.SqlValue::Bool(true)),
      ]),
    )
  assert_float_close(ctrl.get_global_value("global_avg_score"), 10.0)
  assert_float_close(
    ctrl
    .find_one(
      "Course",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(c1_id)),
    )
    .unwrap()
    .get("avg_score"),
    10.0,
  )
  let s3 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Submission",
      Map([
        ("course", @driver.SqlValue::Text(c1_id)),
        ("score", @driver.SqlValue::Float(40.0)),
        ("graded", @driver.SqlValue::Bool(true)),
      ]),
    )
  let s1_id = s1.id().unwrap()
  let s2_id = s2.id().unwrap()
  let s3_id = s3.id().unwrap()
  assert_float_close(ctrl.get_global_value("global_avg_score"), 20.0)
  assert_float_close(ctrl.get_global_value("global_cb_avg"), 30.0)
  assert_float_close(
    ctrl
    .find_one(
      "Course",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(c1_id)),
    )
    .unwrap()
    .get("avg_score"),
    20.0,
  )

  // 2. Activate course c1 -> enters FilteredEntity ActiveCourse -> Phase A computes exact 20.0!
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Course",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(c1_id)),
      Map([("active", @driver.SqlValue::Bool(true))]),
    )
  assert_float_close(
    ctrl
    .find_one(
      "ActiveCourse",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(c1_id)),
    )
    .unwrap()
    .get("active_avg_score"),
    20.0,
  )
  let full_active_base = tr_active_avg.full_recompute_count()

  // 3. NULL value contributes 0.0 to numerator AND +1 to denominator!
  //    [10, 10, 40, NULL] => sum=60, count=4 => avg=15.0!
  //    graded=false excluded from passed_avg_score (stays 20.0)
  let s_null = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Submission",
      Map([
        ("course", @driver.SqlValue::Text(c1_id)),
        ("score", @driver.SqlValue::Null),
        ("graded", @driver.SqlValue::Bool(false)),
      ]),
    )
  let s_null_id = s_null.id().unwrap()
  assert_float_close(ctrl.get_global_value("global_avg_score"), 15.0)
  assert_float_close(
    ctrl
    .find_one(
      "Course",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(c1_id)),
    )
    .unwrap()
    .get("avg_score"),
    15.0,
  )
  assert_float_close(
    ctrl
    .find_one(
      "Course",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(c1_id)),
    )
    .unwrap()
    .get("passed_avg_score"),
    20.0,
  )
  assert_float_close(
    ctrl
    .find_one(
      "ActiveCourse",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(c1_id)),
    )
    .unwrap()
    .get("active_avg_score"),
    15.0,
  )

  // 4. ATOMIC TRANSACTION ROLLBACK TEST:
  //    Abort a submission of score=900.0 -> BOTH Course.avg_score AND _RealDictionary_ sum/count roll back!
  let avg_state_before = ctrl.get_global_value(
    @storage.internal_state_key(
      "Course.avg_score",
      Average(host_id=Some(c1_id)),
    ),
  )
  let mut saw_abort = false
  try {
    let _ = ctrl.dispatch(
      "SubmitAndMaybeAbort",
      @runtime.InteractionContext::new(
        payload=Map([
          ("course_id", @driver.SqlValue::Text(c1_id)),
          ("score", @driver.SqlValue::Float(900.0)),
          ("abort", @driver.SqlValue::Bool(true)),
        ]),
      ),
    )
  } catch {
    @runtime.RuntimeError::ActionFailed(..) => saw_abort = true
    _ => ()
  }
  assert_true(saw_abort)
  assert_float_close(ctrl.get_global_value("global_avg_score"), 15.0)
  assert_float_close(
    ctrl
    .find_one(
      "Course",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(c1_id)),
    )
    .unwrap()
    .get("avg_score"),
    15.0,
  )
  assert_eq(
    ctrl.get_global_value(
      @storage.internal_state_key(
        "Course.avg_score",
        Average(host_id=Some(c1_id)),
      ),
    ),
    avg_state_before,
  )

  // Commit next submission of score=40.0 -> [10, 10, 40, NULL, 40] => sum=100, count=5 => avg=20.0!
  // Proves zero stale numerator/denominator drift from the aborted transaction!
  let _ = ctrl.dispatch(
    "SubmitAndMaybeAbort",
    @runtime.InteractionContext::new(
      payload=Map([
        ("course_id", @driver.SqlValue::Text(c1_id)),
        ("score", @driver.SqlValue::Float(40.0)),
      ]),
    ),
  )
  assert_float_close(ctrl.get_global_value("global_avg_score"), 20.0)
  assert_float_close(
    ctrl
    .find_one(
      "Course",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(c1_id)),
    )
    .unwrap()
    .get("avg_score"),
    20.0,
  )

  // 5. JoinTableLink Average over Reviewer.rating (cross-entity O(1) incremental!)
  let r1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Reviewer",
      Map([
        ("name", @driver.SqlValue::Text("R1")),
        ("rating", @driver.SqlValue::Float(4.0)),
      ]),
    )
  let r2 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Reviewer",
      Map([
        ("name", @driver.SqlValue::Text("R2")),
        ("rating", @driver.SqlValue::Null),
      ]),
    )
  let r1_id = r1.id().unwrap()
  let r2_id = r2.id().unwrap()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation("CourseReviewers", c1_id, r1_id)
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation("CourseReviewers", c1_id, r2_id)
  // [4.0, NULL(0.0)] -> avg = 2.0
  assert_float_close(
    ctrl
    .find_one(
      "Course",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(c1_id)),
    )
    .unwrap()
    .get("peer_avg_rating"),
    2.0,
  )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Reviewer",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(r2_id)),
      Map([("rating", @driver.SqlValue::Float(6.0))]),
    )
  // [4.0, 6.0] -> avg = 5.0
  assert_float_close(
    ctrl
    .find_one(
      "Course",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(c1_id)),
    )
    .unwrap()
    .get("peer_avg_rating"),
    5.0,
  )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .delete_relation("CourseReviewers", c1_id, r1_id)
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .delete_relation("CourseReviewers", c1_id, r2_id)
  // Empty set -> exact 0.0
  assert_float_close(
    ctrl
    .find_one(
      "Course",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(c1_id)),
    )
    .unwrap()
    .get("peer_avg_rating"),
    0.0,
  )

  // 6. Empty-set return with floating-point drift resilience: delete all submissions -> exact 0.0!
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .delete_fact("Submission", @storage.MatchExp::All)
  assert_float_close(ctrl.get_global_value("global_avg_score"), 0.0)
  assert_float_close(
    ctrl
    .find_one(
      "Course",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(c1_id)),
    )
    .unwrap()
    .get("avg_score"),
    0.0,
  )
  assert_float_close(
    ctrl
    .find_one(
      "ActiveCourse",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(c1_id)),
    )
    .unwrap()
    .get("active_avg_score"),
    0.0,
  )

  // Add 0.1 and 0.2 then delete both -> exact 0.0 (no 2.77e-17 residual!)
  let d1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Submission",
      Map([
        ("course", @driver.SqlValue::Text(c1_id)),
        ("score", @driver.SqlValue::Float(0.1)),
        ("graded", @driver.SqlValue::Bool(true)),
      ]),
    )
  let d2 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Submission",
      Map([
        ("course", @driver.SqlValue::Text(c1_id)),
        ("score", @driver.SqlValue::Float(0.2)),
        ("graded", @driver.SqlValue::Bool(true)),
      ]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "Submission",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(d1.id().unwrap())),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "Submission",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(d2.id().unwrap())),
    )
  assert_eq(
    ctrl.get_global_value("global_avg_score"),
    Some(@driver.SqlValue::Float(0.0)),
  )
  assert_eq(
    ctrl
    .find_one(
      "Course",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(c1_id)),
    )
    .unwrap()
    .get("avg_score"),
    Some(@driver.SqlValue::Float(0.0)),
  )

  // Empty -> insert NULL first -> count becomes 1 (avg stays 0.0), then insert 10.0 -> avg MUST be 5.0 (not 10.0)!
  let n_first = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Submission",
      Map([
        ("course", @driver.SqlValue::Text(c1_id)),
        ("score", @driver.SqlValue::Null),
        ("graded", @driver.SqlValue::Bool(true)),
      ]),
    )
  assert_float_close(ctrl.get_global_value("global_avg_score"), 0.0)
  let ten_second = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Submission",
      Map([
        ("course", @driver.SqlValue::Text(c1_id)),
        ("score", @driver.SqlValue::Float(10.0)),
        ("graded", @driver.SqlValue::Bool(true)),
      ]),
    )
  assert_float_close(ctrl.get_global_value("global_avg_score"), 5.0)
  assert_float_close(
    ctrl
    .find_one(
      "Course",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(c1_id)),
    )
    .unwrap()
    .get("avg_score"),
    5.0,
  )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "Submission",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(n_first.id().unwrap())),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "Submission",
      @storage.MatchExp::Eq(
        "id",
        @driver.SqlValue::Text(ten_second.id().unwrap()),
      ),
    )
  assert_eq(
    ctrl.get_global_value("global_avg_score"),
    Some(@driver.SqlValue::Float(0.0)),
  )

  ignore(s1_id)
  ignore(s2_id)
  ignore(s3_id)
  ignore(s_null_id)

  // STRICT ExecutionTrace assertions: ZERO full recomputes after initial setup / view entry!
  assert_eq(tr_gavg.full_recompute_count(), full_gavg_base)
  assert_eq(tr_cb_avg.full_recompute_count(), full_cb_base)
  assert_eq(tr_cavg.full_recompute_count(), full_cavg_base)
  assert_eq(tr_pavg.full_recompute_count(), full_pavg_base)
  assert_eq(tr_ravg.full_recompute_count(), full_ravg_base)
  assert_eq(tr_active_avg.full_recompute_count(), full_active_base)
  assert_true(tr_gavg.incremental_count() >= 10)
  assert_true(tr_cb_avg.incremental_count() >= 10)
  assert_true(tr_cavg.incremental_count() >= 10)
  assert_true(tr_pavg.incremental_count() >= 6)
  assert_true(tr_ravg.incremental_count() >= 5)
  assert_true(tr_active_avg.incremental_count() >= 5)
}

///|
async test "Average transactional sum/count persistence, atomic rollback, NULL-as-0 denominator, empty-set & strict Incremental trace on SQLite" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  verify_q04_c1_a3_average_suite(db)
  db.close()
}

///|
async test "Average transactional sum/count persistence, atomic rollback, NULL-as-0 denominator, empty-set & strict Incremental trace on PostgreSQL" {
  @driver.with_isolated_pg_db("q04_c1_a3", async fn(pg) {
    verify_q04_c1_a3_average_suite(pg)
  })
}

///|
/// Builds the `JoinTableLink` multi-direction / mixed-predicate / nested-path / FilteredEntity-target
/// regression schema covering `Count`, `Summation`, `WeightedSummation`, and `Average` on both
/// `SourceToTarget` (`target.*`) and `TargetToSource` (`source.*`).
fn build_join_table_filter_regression_schema() -> @core.Schema raise Error {
  let category = @core.Entity::new("Cat", properties=[
    @core.Property::string("name", nullable=false),
  ])
  let sku = @core.Entity::new("Sku", properties=[
    @core.Property::string("code", nullable=false),
    @core.Property::float("price", nullable=true),
    @core.Property::boolean("active", nullable=false),
  ])
  let rev_cart = @core.Entity::new("RevCart", properties=[
    @core.Property::string("label", nullable=false),
    @core.Property::boolean("paid", nullable=false),
    @core.Property::float("tier_mult", nullable=false),
  ])
  let rev_sku = @core.Entity::new("RevSku", properties=[
    @core.Property::string("code", nullable=false),
    // Reverse TargetToSource aggregations referencing `source.*`
    @core.Property::int(
      "paid_line_count",
      computation=Some(
        @core.ComputationSpec::Count(
          @core.CountSpec::new(
            record_name="RevLine",
            property_name=Some("lines"),
            match_exp=Some(
              @core.BoolExp::and_(
                @core.BoolExp::atom(
                  "enabled",
                  @core.MatchOp::Eq(Json::boolean(true)),
                ),
                @core.BoolExp::atom(
                  "source.paid",
                  @core.MatchOp::Eq(Json::boolean(true)),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
    @core.Property::float(
      "paid_qty_sum",
      computation=Some(
        @core.ComputationSpec::Summation({
          record_name: "RevLine",
          property_name: Some("lines"),
          value_field: "qty",
          match_exp: Some(
            @core.BoolExp::atom(
              "source.paid",
              @core.MatchOp::Eq(Json::boolean(true)),
            ),
          ),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.Property::float(
      "paid_weighted_sum",
      computation=Some(
        @core.ComputationSpec::WeightedSummation({
          record_name: "RevLine",
          property_name: Some("lines"),
          weight_field: "qty",
          value_field: "source.tier_mult",
          match_exp: Some(
            @core.BoolExp::and_(
              @core.BoolExp::atom(
                "enabled",
                @core.MatchOp::Eq(Json::boolean(true)),
              ),
              @core.BoolExp::atom(
                "source.paid",
                @core.MatchOp::Eq(Json::boolean(true)),
              ),
            ),
          ),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.Property::float(
      "paid_qty_avg",
      computation=Some(
        @core.ComputationSpec::Average({
          record_name: "RevLine",
          property_name: Some("lines"),
          value_field: "qty",
          match_exp: Some(
            @core.BoolExp::atom(
              "source.paid",
              @core.MatchOp::Eq(Json::boolean(true)),
            ),
          ),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
  ])
  let active_sku = @core.Entity::filtered(
    "ActiveSku",
    base_entity="Sku",
    match_exp=@core.BoolExp::atom(
      "active",
      @core.MatchOp::Eq(Json::boolean(true)),
    ),
  )
  let cart = @core.Entity::new("Cart", properties=[
    @core.Property::string("label", nullable=false),
    @core.Property::boolean("paid", nullable=false),
    @core.Property::float("tier_mult", nullable=false),
    // Forward Count with mixed link + target.* predicate
    @core.Property::int(
      "enabled_active_count",
      computation=Some(
        @core.ComputationSpec::Count(
          @core.CountSpec::new(
            record_name="CartLine",
            property_name=Some("lines"),
            match_exp=Some(
              @core.BoolExp::and_(
                @core.BoolExp::atom(
                  "enabled",
                  @core.MatchOp::Eq(Json::boolean(true)),
                ),
                @core.BoolExp::atom(
                  "target.active",
                  @core.MatchOp::Eq(Json::boolean(true)),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
    // Forward Count on FilteredEntity target + link predicate + callback reading target price
    @core.Property::int(
      "filtered_target_link_count",
      computation=Some(
        @core.ComputationSpec::Count(
          @core.CountSpec::new(
            record_name="ActiveCartLine",
            property_name=Some("active_lines"),
            match_exp=Some(
              @core.BoolExp::atom(
                "enabled",
                @core.MatchOp::Eq(Json::boolean(true)),
              ),
            ),
            attribute_query=["price"],
            callback_name=Some("sku_price_at_least_5"),
          ),
        ),
      ),
    ),
    // Forward Count with mixed link + nested target relation path (`target.category.name`)
    @core.Property::int(
      "enabled_book_count",
      computation=Some(
        @core.ComputationSpec::Count(
          @core.CountSpec::new(
            record_name="CartLine",
            property_name=Some("lines"),
            match_exp=Some(
              @core.BoolExp::and_(
                @core.BoolExp::atom(
                  "enabled",
                  @core.MatchOp::Eq(Json::boolean(true)),
                ),
                @core.BoolExp::atom(
                  "target.category.name",
                  @core.MatchOp::Eq(Json::string("books")),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
    // Forward Summation with `target.*` value_field and `target.*` match_exp
    @core.Property::float(
      "active_price_sum",
      computation=Some(
        @core.ComputationSpec::Summation({
          record_name: "CartLine",
          property_name: Some("lines"),
          value_field: "target.price",
          match_exp: Some(
            @core.BoolExp::atom(
              "target.active",
              @core.MatchOp::Eq(Json::boolean(true)),
            ),
          ),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    // Forward WeightedSummation with mixed link + `target.*` predicate & `target.price`
    @core.Property::float(
      "enabled_active_weighted",
      computation=Some(
        @core.ComputationSpec::WeightedSummation({
          record_name: "CartLine",
          property_name: Some("lines"),
          weight_field: "qty",
          value_field: "target.price",
          match_exp: Some(
            @core.BoolExp::and_(
              @core.BoolExp::atom(
                "enabled",
                @core.MatchOp::Eq(Json::boolean(true)),
              ),
              @core.BoolExp::atom(
                "target.active",
                @core.MatchOp::Eq(Json::boolean(true)),
              ),
            ),
          ),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    // Forward Average with mixed link + `target.*` predicate & `target.price`
    @core.Property::float(
      "enabled_active_avg_price",
      computation=Some(
        @core.ComputationSpec::Average({
          record_name: "CartLine",
          property_name: Some("lines"),
          value_field: "target.price",
          match_exp: Some(
            @core.BoolExp::and_(
              @core.BoolExp::atom(
                "enabled",
                @core.MatchOp::Eq(Json::boolean(true)),
              ),
              @core.BoolExp::atom(
                "target.active",
                @core.MatchOp::Eq(Json::boolean(true)),
              ),
            ),
          ),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    // Forward Average on FilteredEntity target + link predicate (`enabled == true`)
    @core.Property::float(
      "filtered_enabled_avg_price",
      computation=Some(
        @core.ComputationSpec::Average({
          record_name: "ActiveCartLine",
          property_name: Some("active_lines"),
          value_field: "price",
          match_exp: Some(
            @core.BoolExp::atom(
              "enabled",
              @core.MatchOp::Eq(Json::boolean(true)),
            ),
          ),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
  ])
  let sku_cat = @core.Relation::new(
    name=Some("SkuCategory"),
    source="Sku",
    source_property="category",
    target="Cat",
    target_property="skus",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let cart_line = @core.Relation::new(
    name=Some("CartLine"),
    source="Cart",
    source_property="lines",
    target="Sku",
    target_property="lines",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::float("qty", nullable=true),
      @core.Property::boolean("enabled", nullable=false),
      @core.Property::string("note", nullable=true),
    ],
  )
  let active_cart_line = @core.Relation::new(
    name=Some("ActiveCartLine"),
    source="Cart",
    source_property="active_lines",
    target="ActiveSku",
    target_property="active_carts",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[@core.Property::boolean("enabled", nullable=false)],
  )
  let rev_line = @core.Relation::new(
    name=Some("RevLine"),
    source="RevCart",
    source_property="lines",
    target="RevSku",
    target_property="lines",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::float("qty", nullable=true),
      @core.Property::boolean("enabled", nullable=false),
      @core.Property::string("note", nullable=true),
    ],
  )
  @core.Schema::new(
    entities=[category, sku, active_sku, cart, rev_cart, rev_sku],
    relations=[sku_cat, cart_line, active_cart_line, rev_line],
  )
}

///|
fn make_join_table_regression_callbacks() -> @computations.ComputationCallbacks {
  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_count_predicate("sku_price_at_least_5", fn(rec) {
    match rec.get("price") {
      Some(@driver.SqlValue::Float(p)) => p >= 5.0
      Some(@driver.SqlValue::Int(i)) => i >= 5L
      _ => false
    }
  })
  cbs
}

///|
async fn verify_join_table_filter_regression(
  driver : &@driver.DatabaseDriver,
  verify_kind : String,
) -> Unit {
  let schema = build_join_table_filter_regression_schema()
  let tracer = @computations.ExecutionTraceBook::new()
  let cbs = make_join_table_regression_callbacks()
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    registry=@computations.builtin_computation_registry(
      schema,
      tracer=Some(tracer),
      callbacks=Some(cbs),
    ),
  )
  ctrl.setup()

  let cat_books = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Cat", Map([("name", @driver.SqlValue::Text("books"))]))
  let cat_toys = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Cat", Map([("name", @driver.SqlValue::Text("toys"))]))
  let cat_books_id = cat_books.id().unwrap()
  let cat_toys_id = cat_toys.id().unwrap()

  let s1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Sku",
      Map([
        ("code", @driver.SqlValue::Text("B1")),
        ("price", @driver.SqlValue::Float(10.0)),
        ("active", @driver.SqlValue::Bool(true)),
        ("category", @driver.SqlValue::Text(cat_books_id)),
      ]),
    )
  let s2 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Sku",
      Map([
        ("code", @driver.SqlValue::Text("T1")),
        ("price", @driver.SqlValue::Float(4.0)),
        ("active", @driver.SqlValue::Bool(false)),
        ("category", @driver.SqlValue::Text(cat_toys_id)),
      ]),
    )
  let s1_id = s1.id().unwrap()
  let s2_id = s2.id().unwrap()

  let c1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Cart",
      Map([
        ("label", @driver.SqlValue::Text("C1")),
        ("paid", @driver.SqlValue::Bool(true)),
        ("tier_mult", @driver.SqlValue::Float(2.0)),
      ]),
    )
  let c2 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Cart",
      Map([
        ("label", @driver.SqlValue::Text("C2")),
        ("paid", @driver.SqlValue::Bool(false)),
        ("tier_mult", @driver.SqlValue::Float(3.0)),
      ]),
    )
  let c1_id = c1.id().unwrap()
  let c2_id = c2.id().unwrap()

  let rs1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("RevSku", Map([("code", @driver.SqlValue::Text("RB1"))]))
  let rc1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "RevCart",
      Map([
        ("label", @driver.SqlValue::Text("RC1")),
        ("paid", @driver.SqlValue::Bool(true)),
        ("tier_mult", @driver.SqlValue::Float(2.0)),
      ]),
    )
  let rc2 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "RevCart",
      Map([
        ("label", @driver.SqlValue::Text("RC2")),
        ("paid", @driver.SqlValue::Bool(false)),
        ("tier_mult", @driver.SqlValue::Float(3.0)),
      ]),
    )
  let rs1_id = rs1.id().unwrap()
  let rc1_id = rc1.id().unwrap()
  let rc2_id = rc2.id().unwrap()

  let tr_c_mixed = tracer.get("Cart.enabled_active_count").unwrap()
  let tr_c_rev = tracer.get("RevSku.paid_line_count").unwrap()
  let tr_s_fwd = tracer.get("Cart.active_price_sum").unwrap()
  let tr_ws_fwd = tracer.get("Cart.enabled_active_weighted").unwrap()
  let tr_s_rev = tracer.get("RevSku.paid_qty_sum").unwrap()
  let tr_ws_rev = tracer.get("RevSku.paid_weighted_sum").unwrap()
  let tr_a_fwd = tracer.get("Cart.enabled_active_avg_price").unwrap()
  let tr_a_flt = tracer.get("Cart.filtered_enabled_avg_price").unwrap()
  let tr_a_rev = tracer.get("RevSku.paid_qty_avg").unwrap()

  let full_c_mixed = tr_c_mixed.full_recompute_count()
  let full_c_rev = tr_c_rev.full_recompute_count()
  let full_s_fwd = tr_s_fwd.full_recompute_count()
  let full_ws_fwd = tr_ws_fwd.full_recompute_count()
  let full_s_rev = tr_s_rev.full_recompute_count()
  let full_ws_rev = tr_ws_rev.full_recompute_count()
  let full_a_fwd = tr_a_fwd.full_recompute_count()
  let full_a_flt = tr_a_flt.full_recompute_count()
  let full_a_rev = tr_a_rev.full_recompute_count()

  // Link c1(paid=true, mult=2) -> s1(active=true, price=10, cat=books) with qty=3, enabled=true
  let l1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "CartLine",
      c1_id,
      s1_id,
      properties=Map([
        ("qty", @driver.SqlValue::Float(3.0)),
        ("enabled", @driver.SqlValue::Bool(true)),
        ("note", @driver.SqlValue::Text("init")),
      ]),
    )
  // Link c1 -> s2(active=false, price=4, cat=toys) with qty=2, enabled=true
  let l2 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "CartLine",
      c1_id,
      s2_id,
      properties=Map([
        ("qty", @driver.SqlValue::Float(2.0)),
        ("enabled", @driver.SqlValue::Bool(true)),
        ("note", @driver.SqlValue::Text("toy")),
      ]),
    )
  // Link c2(paid=false, mult=3) -> s1 with qty=5, enabled=true
  let _l3 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "CartLine",
      c2_id,
      s1_id,
      properties=Map([
        ("qty", @driver.SqlValue::Float(5.0)),
        ("enabled", @driver.SqlValue::Bool(true)),
      ]),
    )
  // Also link ActiveCartLine (target=ActiveSku) for FilteredEntity target + link predicate tests
  let al1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "ActiveCartLine",
      c1_id,
      s1_id,
      properties=Map([("enabled", @driver.SqlValue::Bool(true))]),
    )
  let s3 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Sku",
      Map([
        ("code", @driver.SqlValue::Text("A3")),
        ("price", @driver.SqlValue::Float(20.0)),
        ("active", @driver.SqlValue::Bool(true)),
        ("category", @driver.SqlValue::Text(cat_toys_id)),
      ]),
    )
  let s3_id = s3.id().unwrap()
  let al2 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "ActiveCartLine",
      c1_id,
      s3_id,
      properties=Map([("enabled", @driver.SqlValue::Bool(true))]),
    )
  // Deactivate s3 -> exits ActiveSku view!
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Sku",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(s3_id)),
      Map([("active", @driver.SqlValue::Bool(false))]),
    )
  // Reverse links: rc1(paid=true, mult=2) -> rs1(qty=3, enabled=true), rc2(paid=false, mult=3) -> rs1(qty=5, enabled=true)
  let rl1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "RevLine",
      rc1_id,
      rs1_id,
      properties=Map([
        ("qty", @driver.SqlValue::Float(3.0)),
        ("enabled", @driver.SqlValue::Bool(true)),
        ("note", @driver.SqlValue::Text("r1")),
      ]),
    )
  let _rl2 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "RevLine",
      rc2_id,
      rs1_id,
      properties=Map([
        ("qty", @driver.SqlValue::Float(5.0)),
        ("enabled", @driver.SqlValue::Bool(true)),
      ]),
    )
  let l1_id = l1.id().unwrap()
  let l2_id = l2.id().unwrap()
  let al1_id = al1.id().unwrap()
  let al2_id = al2.id().unwrap()
  let rl1_id = rl1.id().unwrap()

  // Toggle unrelated link.note -> must Skip on all local handles!
  let skip_before = tr_ws_fwd.skip_count()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_relation(
      "CartLine",
      l1_id,
      Map([("note", @driver.SqlValue::Text("renamed"))]),
    )
  assert_true(tr_ws_fwd.skip_count() > skip_before)

  // Toggle l1.enabled true -> false -> true (verifies Count & numeric handles don't skip link updates!)
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_relation(
      "CartLine",
      l1_id,
      Map([("enabled", @driver.SqlValue::Bool(false))]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_relation(
      "ActiveCartLine",
      al1_id,
      Map([("enabled", @driver.SqlValue::Bool(false))]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_relation(
      "RevLine",
      rl1_id,
      Map([("enabled", @driver.SqlValue::Bool(false))]),
    )
  if verify_kind == "count" {
    assert_eq(
      ctrl
      .find_one(
        "Cart",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(c1_id)),
      )
      .unwrap()
      .get("enabled_active_count"),
      Some(@driver.SqlValue::Int(0L)),
    )
    assert_eq(
      ctrl
      .find_one(
        "Cart",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(c1_id)),
      )
      .unwrap()
      .get("filtered_target_link_count"),
      Some(@driver.SqlValue::Int(0L)),
    )
    assert_eq(
      ctrl
      .find_one(
        "RevSku",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rs1_id)),
      )
      .unwrap()
      .get("paid_line_count"),
      Some(@driver.SqlValue::Int(0L)),
    )
  }
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_relation(
      "CartLine",
      l1_id,
      Map([("enabled", @driver.SqlValue::Bool(true))]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_relation(
      "ActiveCartLine",
      al1_id,
      Map([("enabled", @driver.SqlValue::Bool(true))]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_relation(
      "RevLine",
      rl1_id,
      Map([("enabled", @driver.SqlValue::Bool(true))]),
    )

  // Activate s2 (active=true, price=4 -> 20) & promote cat_toys -> "books" & mark c2 paid=true!
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Sku",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(s2_id)),
      Map([
        ("active", @driver.SqlValue::Bool(true)),
        ("price", @driver.SqlValue::Float(20.0)),
      ]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Cat",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(cat_toys_id)),
      Map([("name", @driver.SqlValue::Text("books"))]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "RevCart",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rc2_id)),
      Map([("paid", @driver.SqlValue::Bool(true))]),
    )

  // Reactivate s3 -> re-enters ActiveSku view!
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Sku",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(s3_id)),
      Map([("active", @driver.SqlValue::Bool(true))]),
    )
  // Disable l2 & al2 so mixed predicates exclude them while target-only active_price_sum includes s2!
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_relation(
      "CartLine",
      l2_id,
      Map([("enabled", @driver.SqlValue::Bool(false))]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_relation(
      "ActiveCartLine",
      al2_id,
      Map([("enabled", @driver.SqlValue::Bool(false))]),
    )

  // Expected final state:
  // - c1 links: l1(s1: active=true, price=10, qty=3, enabled=true, cat=books),
  //             l2(s2: active=true, price=20, qty=2, enabled=false, cat=books)
  //   * c1.enabled_active_count = 1
  //   * c1.filtered_target_link_count = 1 (s1 active & price>=5 & enabled)
  //   * c1.enabled_book_count = 1 (l1 enabled & books; l2 disabled)
  //   * c1.active_price_sum = 10 + 20 = 30.0 (target.active only, ignores enabled)
  //   * c1.enabled_active_weighted = 3 * 10 = 30.0
  //   * c1.enabled_active_avg_price = 10.0
  //   * c1.filtered_enabled_avg_price = 10.0
  // - s1 links: l1(c1: paid=true, mult=2, qty=3, enabled=true),
  //             l3(c2: paid=true, mult=3, qty=5, enabled=true)
  //   * s1.paid_line_count = 2
  //   * s1.paid_qty_sum = 3 + 5 = 8.0
  //   * s1.paid_weighted_sum = 3*2 + 5*3 = 21.0
  //   * s1.paid_qty_avg = (3 + 5) / 2 = 4.0
  let c1_final = ctrl
    .find_one(
      "Cart",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(c1_id)),
    )
    .unwrap()
  let s1_final = ctrl
    .find_one(
      "RevSku",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rs1_id)),
    )
    .unwrap()

  if verify_kind == "count" {
    assert_eq(
      c1_final.get("enabled_active_count"),
      Some(@driver.SqlValue::Int(1L)),
    )
    assert_eq(
      c1_final.get("filtered_target_link_count"),
      Some(@driver.SqlValue::Int(1L)),
    )
    assert_eq(
      c1_final.get("enabled_book_count"),
      Some(@driver.SqlValue::Int(1L)),
    )
    assert_eq(s1_final.get("paid_line_count"), Some(@driver.SqlValue::Int(2L)))
    assert_eq(tr_c_mixed.full_recompute_count(), full_c_mixed)
    assert_eq(tr_c_rev.full_recompute_count(), full_c_rev)
    assert_true(tr_c_mixed.incremental_count() >= 4)
    assert_true(tr_c_rev.incremental_count() >= 4)
  } else if verify_kind == "summation" {
    assert_float_close(c1_final.get("active_price_sum"), 30.0)
    assert_float_close(c1_final.get("enabled_active_weighted"), 30.0)
    assert_float_close(s1_final.get("paid_qty_sum"), 8.0)
    assert_float_close(s1_final.get("paid_weighted_sum"), 21.0)
    assert_eq(tr_s_fwd.full_recompute_count(), full_s_fwd)
    assert_eq(tr_ws_fwd.full_recompute_count(), full_ws_fwd)
    assert_eq(tr_s_rev.full_recompute_count(), full_s_rev)
    assert_eq(tr_ws_rev.full_recompute_count(), full_ws_rev)
    assert_true(tr_s_fwd.incremental_count() >= 2)
    assert_true(tr_ws_fwd.incremental_count() >= 4)
    assert_true(tr_s_rev.incremental_count() >= 2)
    assert_true(tr_ws_rev.incremental_count() >= 4)
  } else {
    assert_float_close(c1_final.get("enabled_active_avg_price"), 10.0)
    assert_float_close(c1_final.get("filtered_enabled_avg_price"), 10.0)
    assert_float_close(s1_final.get("paid_qty_avg"), 4.0)
    assert_eq(tr_a_fwd.full_recompute_count(), full_a_fwd)
    assert_eq(tr_a_flt.full_recompute_count(), full_a_flt)
    assert_eq(tr_a_rev.full_recompute_count(), full_a_rev)
    assert_true(tr_a_fwd.incremental_count() >= 4)
    assert_true(tr_a_flt.incremental_count() >= 4)
    assert_true(tr_a_rev.incremental_count() >= 2)
  }

  // CRITICAL: Populated-DB from-scratch `compute_full` reconciliation!
  // Seed exact final facts into a fresh DB BEFORE running `ctrl.setup()` so EVERY computation
  // exercises `compute_full` on populated rows and must match 100% without crashing!
  let oracle_db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let oracle_schema = build_join_table_filter_regression_schema()
  let oracle_storage = @storage.ERStorage::new(
    oracle_schema,
    oracle_db.dialect(),
  )
  oracle_storage.setup(oracle_db)
  let evs : Array[@storage.RecordMutationEvent] = []
  let ocat1 = oracle_storage.create(
    @kernel.Cap::mint(),
    oracle_db,
    "Cat",
    Map([("name", @driver.SqlValue::Text("books"))]),
    evs,
  )
  let ocat2 = oracle_storage.create(
    @kernel.Cap::mint(),
    oracle_db,
    "Cat",
    Map([("name", @driver.SqlValue::Text("books"))]),
    evs,
  )
  let os1 = oracle_storage.create(
    @kernel.Cap::mint(),
    oracle_db,
    "Sku",
    Map([
      ("code", @driver.SqlValue::Text("B1")),
      ("price", @driver.SqlValue::Float(10.0)),
      ("active", @driver.SqlValue::Bool(true)),
      ("category", @driver.SqlValue::Text(ocat1.id().unwrap())),
    ]),
    evs,
  )
  let os2 = oracle_storage.create(
    @kernel.Cap::mint(),
    oracle_db,
    "Sku",
    Map([
      ("code", @driver.SqlValue::Text("T1")),
      ("price", @driver.SqlValue::Float(20.0)),
      ("active", @driver.SqlValue::Bool(true)),
      ("category", @driver.SqlValue::Text(ocat2.id().unwrap())),
    ]),
    evs,
  )
  let oc1 = oracle_storage.create(
    @kernel.Cap::mint(),
    oracle_db,
    "Cart",
    Map([
      ("label", @driver.SqlValue::Text("C1")),
      ("paid", @driver.SqlValue::Bool(true)),
      ("tier_mult", @driver.SqlValue::Float(2.0)),
    ]),
    evs,
  )
  let oc2 = oracle_storage.create(
    @kernel.Cap::mint(),
    oracle_db,
    "Cart",
    Map([
      ("label", @driver.SqlValue::Text("C2")),
      ("paid", @driver.SqlValue::Bool(true)),
      ("tier_mult", @driver.SqlValue::Float(3.0)),
    ]),
    evs,
  )
  let _ = oracle_storage.create_relation(
    @kernel.Cap::mint(),
    oracle_db,
    "CartLine",
    oc1.id().unwrap(),
    os1.id().unwrap(),
    evs,
    properties=Map([
      ("qty", @driver.SqlValue::Float(3.0)),
      ("enabled", @driver.SqlValue::Bool(true)),
      ("note", @driver.SqlValue::Text("renamed")),
    ]),
  )
  let _ = oracle_storage.create_relation(
    @kernel.Cap::mint(),
    oracle_db,
    "CartLine",
    oc1.id().unwrap(),
    os2.id().unwrap(),
    evs,
    properties=Map([
      ("qty", @driver.SqlValue::Float(2.0)),
      ("enabled", @driver.SqlValue::Bool(false)),
      ("note", @driver.SqlValue::Text("toy")),
    ]),
  )
  let _ = oracle_storage.create_relation(
    @kernel.Cap::mint(),
    oracle_db,
    "CartLine",
    oc2.id().unwrap(),
    os1.id().unwrap(),
    evs,
    properties=Map([
      ("qty", @driver.SqlValue::Float(5.0)),
      ("enabled", @driver.SqlValue::Bool(true)),
    ]),
  )
  let os3 = oracle_storage.create(
    @kernel.Cap::mint(),
    oracle_db,
    "Sku",
    Map([
      ("code", @driver.SqlValue::Text("A3")),
      ("price", @driver.SqlValue::Float(20.0)),
      ("active", @driver.SqlValue::Bool(true)),
      ("category", @driver.SqlValue::Text(ocat2.id().unwrap())),
    ]),
    evs,
  )
  let _ = oracle_storage.create_relation(
    @kernel.Cap::mint(),
    oracle_db,
    "ActiveCartLine",
    oc1.id().unwrap(),
    os1.id().unwrap(),
    evs,
    properties=Map([("enabled", @driver.SqlValue::Bool(true))]),
  )
  let _ = oracle_storage.create_relation(
    @kernel.Cap::mint(),
    oracle_db,
    "ActiveCartLine",
    oc1.id().unwrap(),
    os3.id().unwrap(),
    evs,
    properties=Map([("enabled", @driver.SqlValue::Bool(false))]),
  )
  let ors1 = oracle_storage.create(
    @kernel.Cap::mint(),
    oracle_db,
    "RevSku",
    Map([("code", @driver.SqlValue::Text("RB1"))]),
    evs,
  )
  let orc1 = oracle_storage.create(
    @kernel.Cap::mint(),
    oracle_db,
    "RevCart",
    Map([
      ("label", @driver.SqlValue::Text("RC1")),
      ("paid", @driver.SqlValue::Bool(true)),
      ("tier_mult", @driver.SqlValue::Float(2.0)),
    ]),
    evs,
  )
  let orc2 = oracle_storage.create(
    @kernel.Cap::mint(),
    oracle_db,
    "RevCart",
    Map([
      ("label", @driver.SqlValue::Text("RC2")),
      ("paid", @driver.SqlValue::Bool(true)),
      ("tier_mult", @driver.SqlValue::Float(3.0)),
    ]),
    evs,
  )
  let _ = oracle_storage.create_relation(
    @kernel.Cap::mint(),
    oracle_db,
    "RevLine",
    orc1.id().unwrap(),
    ors1.id().unwrap(),
    evs,
    properties=Map([
      ("qty", @driver.SqlValue::Float(3.0)),
      ("enabled", @driver.SqlValue::Bool(true)),
      ("note", @driver.SqlValue::Text("r1")),
    ]),
  )
  let _ = oracle_storage.create_relation(
    @kernel.Cap::mint(),
    oracle_db,
    "RevLine",
    orc2.id().unwrap(),
    ors1.id().unwrap(),
    evs,
    properties=Map([
      ("qty", @driver.SqlValue::Float(5.0)),
      ("enabled", @driver.SqlValue::Bool(true)),
    ]),
  )
  let oracle_ctrl = @runtime.Controller::new(
    oracle_schema,
    oracle_db,
    registry=@computations.builtin_computation_registry(
      oracle_schema,
      callbacks=Some(make_join_table_regression_callbacks()),
    ),
  )
  oracle_ctrl.setup()

  let oc1_final = oracle_ctrl
    .find_one(
      "Cart",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(oc1.id().unwrap())),
    )
    .unwrap()
  let os1_final = oracle_ctrl
    .find_one(
      "RevSku",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(ors1.id().unwrap())),
    )
    .unwrap()

  assert_eq(
    c1_final.get("enabled_active_count"),
    oc1_final.get("enabled_active_count"),
  )
  assert_eq(
    c1_final.get("filtered_target_link_count"),
    oc1_final.get("filtered_target_link_count"),
  )
  assert_eq(
    c1_final.get("enabled_book_count"),
    oc1_final.get("enabled_book_count"),
  )
  assert_eq(s1_final.get("paid_line_count"), os1_final.get("paid_line_count"))
  assert_eq(c1_final.get("active_price_sum"), oc1_final.get("active_price_sum"))
  assert_eq(
    c1_final.get("enabled_active_weighted"),
    oc1_final.get("enabled_active_weighted"),
  )
  assert_eq(s1_final.get("paid_qty_sum"), os1_final.get("paid_qty_sum"))
  assert_eq(
    s1_final.get("paid_weighted_sum"),
    os1_final.get("paid_weighted_sum"),
  )
  assert_eq(
    c1_final.get("enabled_active_avg_price"),
    oc1_final.get("enabled_active_avg_price"),
  )
  assert_eq(
    c1_final.get("filtered_enabled_avg_price"),
    oc1_final.get("filtered_enabled_avg_price"),
  )
  assert_eq(s1_final.get("paid_qty_avg"), os1_final.get("paid_qty_avg"))
  oracle_db.close()
}

///|
async fn verify_int_target_fractional_sum_regression(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let build_schema = fn() -> @core.Schema raise Error {
    let box_ent = @core.Entity::new("Box", properties=[
      @core.Property::string("name", nullable=false),
      @core.Property::int(
        "int_sum_frac",
        computation=Some(
          @core.ComputationSpec::Summation({
            record_name: "Parcel",
            property_name: Some("parcels"),
            value_field: "amount",
            match_exp: None,
            attribute_query: [],
            callback_name: None,
          }),
        ),
      ),
      @core.Property::int(
        "int_wsum_frac",
        computation=Some(
          @core.ComputationSpec::WeightedSummation({
            record_name: "Parcel",
            property_name: Some("parcels"),
            weight_field: "weight",
            value_field: "score",
            match_exp: None,
            attribute_query: [],
            callback_name: None,
          }),
        ),
      ),
    ])
    let parcel = @core.Entity::new("Parcel", properties=[
      @core.Property::float("amount", nullable=true),
      @core.Property::float("weight", nullable=true),
      @core.Property::int("score", nullable=true),
    ])
    let box_parcels = @core.Relation::new(
      name=Some("BoxParcels"),
      source="Parcel",
      source_property="box",
      target="Box",
      target_property="parcels",
      cardinality=@core.Cardinality::ManyToOne,
    )
    let add_ix = @core.Interaction::new(
      name="AddParcelMaybeAbort",
      action=@core.Action::new("addParcel", kind=@core.ActionKind::Create),
    )
    @core.Schema::new(entities=[box_ent, parcel], relations=[box_parcels], interactions=[
      add_ix,
    ])
  }

  let schema = build_schema()
  let tracer = @computations.ExecutionTraceBook::new()
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    registry=@computations.builtin_computation_registry(
      schema,
      tracer=Some(tracer),
    ),
  )
  ctrl.register_action("AddParcelMaybeAbort", async fn(wctx, ictx) {
    let bid = match ictx.payload.get("box_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let _ = wctx.create_fact(
      "Parcel",
      Map([
        ("box", @driver.SqlValue::Text(bid)),
        (
          "amount",
          ictx.payload.get("amount").unwrap_or(@driver.SqlValue::Float(0.0)),
        ),
        (
          "weight",
          ictx.payload.get("weight").unwrap_or(@driver.SqlValue::Float(0.0)),
        ),
        (
          "score",
          ictx.payload.get("score").unwrap_or(@driver.SqlValue::Int(0L)),
        ),
      ]),
    )
    if ictx.payload.get("abort") == Some(@driver.SqlValue::Bool(true)) {
      raise @runtime.RuntimeError::ActionFailed(
        interaction="AddParcelMaybeAbort",
        message="abort fractional sum tx",
      )
    }
  })
  ctrl.setup()

  let tr_sum = tracer.get("Box.int_sum_frac").unwrap()
  let tr_wsum = tracer.get("Box.int_wsum_frac").unwrap()

  let b = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Box", Map([("name", @driver.SqlValue::Text("B1"))]))
  let b_id = b.id().unwrap()
  let full_sum_base = tr_sum.full_recompute_count()
  let full_wsum_base = tr_wsum.full_recompute_count()

  // Two fractional items: amount=1.5 + 1.5 = 3.0 -> 3L; weighted=0.5*3 + 0.5*3 = 3.0 -> 3L (NOT 2L!)
  let p1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Parcel",
      Map([
        ("box", @driver.SqlValue::Text(b_id)),
        ("amount", @driver.SqlValue::Float(1.5)),
        ("weight", @driver.SqlValue::Float(0.5)),
        ("score", @driver.SqlValue::Int(3L)),
      ]),
    )
  let p2 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Parcel",
      Map([
        ("box", @driver.SqlValue::Text(b_id)),
        ("amount", @driver.SqlValue::Float(1.5)),
        ("weight", @driver.SqlValue::Float(0.5)),
        ("score", @driver.SqlValue::Int(3L)),
      ]),
    )
  let p1_id = p1.id().unwrap()
  let p2_id = p2.id().unwrap()
  assert_eq(
    ctrl
    .find_one("Box", @storage.MatchExp::Eq("id", @driver.SqlValue::Text(b_id)))
    .unwrap()
    .get("int_sum_frac"),
    Some(@driver.SqlValue::Int(3L)),
  )
  assert_eq(
    ctrl
    .find_one("Box", @storage.MatchExp::Eq("id", @driver.SqlValue::Text(b_id)))
    .unwrap()
    .get("int_wsum_frac"),
    Some(@driver.SqlValue::Int(3L)),
  )

  // Add +0.4, +0.4 -> running exact = 3.8 (Int 3L); then aborted +0.6 must NOT advance running sum!
  let p3 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Parcel",
      Map([
        ("box", @driver.SqlValue::Text(b_id)),
        ("amount", @driver.SqlValue::Float(0.4)),
        ("weight", @driver.SqlValue::Float(0.4)),
        ("score", @driver.SqlValue::Int(1L)),
      ]),
    )
  let _p4 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Parcel",
      Map([
        ("box", @driver.SqlValue::Text(b_id)),
        ("amount", @driver.SqlValue::Float(0.4)),
        ("weight", @driver.SqlValue::Float(0.4)),
        ("score", @driver.SqlValue::Int(1L)),
      ]),
    )
  assert_eq(
    ctrl
    .find_one("Box", @storage.MatchExp::Eq("id", @driver.SqlValue::Text(b_id)))
    .unwrap()
    .get("int_sum_frac"),
    Some(@driver.SqlValue::Int(3L)),
  )

  let mut saw_abort = false
  try {
    let _ = ctrl.dispatch(
      "AddParcelMaybeAbort",
      @runtime.InteractionContext::new(
        payload=Map([
          ("box_id", @driver.SqlValue::Text(b_id)),
          ("amount", @driver.SqlValue::Float(0.6)),
          ("weight", @driver.SqlValue::Float(0.6)),
          ("score", @driver.SqlValue::Int(1L)),
          ("abort", @driver.SqlValue::Bool(true)),
        ]),
      ),
    )
  } catch {
    @runtime.RuntimeError::ActionFailed(..) => saw_abort = true
    _ => ()
  }
  assert_true(saw_abort)
  assert_eq(
    ctrl
    .find_one("Box", @storage.MatchExp::Eq("id", @driver.SqlValue::Text(b_id)))
    .unwrap()
    .get("int_sum_frac"),
    Some(@driver.SqlValue::Int(3L)),
  )

  // Now commit +0.3 -> 3.8 + 0.3 = 4.1 -> Int(4L)!
  let _ = ctrl.dispatch(
    "AddParcelMaybeAbort",
    @runtime.InteractionContext::new(
      payload=Map([
        ("box_id", @driver.SqlValue::Text(b_id)),
        ("amount", @driver.SqlValue::Float(0.3)),
        ("weight", @driver.SqlValue::Float(0.3)),
        ("score", @driver.SqlValue::Int(1L)),
      ]),
    ),
  )
  assert_eq(
    ctrl
    .find_one("Box", @storage.MatchExp::Eq("id", @driver.SqlValue::Text(b_id)))
    .unwrap()
    .get("int_sum_frac"),
    Some(@driver.SqlValue::Int(4L)),
  )
  assert_eq(
    ctrl
    .find_one("Box", @storage.MatchExp::Eq("id", @driver.SqlValue::Text(b_id)))
    .unwrap()
    .get("int_wsum_frac"),
    Some(@driver.SqlValue::Int(4L)),
  )

  // Update p1 to negative -1.2 (delta = -2.7 -> 4.1 - 2.7 = 1.4 -> Int 1L) and delete p2 (1.4 - 1.5 = -0.1 -> Int 0L)
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Parcel",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1_id)),
      Map([
        ("amount", @driver.SqlValue::Float(-1.2)),
        ("weight", @driver.SqlValue::Float(-0.4)),
        ("score", @driver.SqlValue::Int(3L)),
      ]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "Parcel",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p2_id)),
    )
  // Delete p3 (0.4) -> -0.1 - 0.4 = -0.5 -> Int(0L); add -0.6 -> -1.1 -> Int(-1L)
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "Parcel",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p3.id().unwrap())),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Parcel",
      Map([
        ("box", @driver.SqlValue::Text(b_id)),
        ("amount", @driver.SqlValue::Float(-0.6)),
        ("weight", @driver.SqlValue::Float(-0.6)),
        ("score", @driver.SqlValue::Int(1L)),
      ]),
    )
  assert_eq(
    ctrl
    .find_one("Box", @storage.MatchExp::Eq("id", @driver.SqlValue::Text(b_id)))
    .unwrap()
    .get("int_sum_frac"),
    Some(@driver.SqlValue::Int(-1L)),
  )
  assert_eq(
    ctrl
    .find_one("Box", @storage.MatchExp::Eq("id", @driver.SqlValue::Text(b_id)))
    .unwrap()
    .get("int_wsum_frac"),
    Some(@driver.SqlValue::Int(-1L)),
  )

  // Reconcile against populated-DB compute_full oracle
  let oracle_db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let oracle_schema = build_schema()
  let oracle_storage = @storage.ERStorage::new(
    oracle_schema,
    oracle_db.dialect(),
  )
  oracle_storage.setup(oracle_db)
  let evs : Array[@storage.RecordMutationEvent] = []
  let ob = oracle_storage.create(
    @kernel.Cap::mint(),
    oracle_db,
    "Box",
    Map([("name", @driver.SqlValue::Text("B1"))]),
    evs,
  )
  let ob_id = ob.id().unwrap()
  let _ = oracle_storage.create(
    @kernel.Cap::mint(),
    oracle_db,
    "Parcel",
    Map([
      ("box", @driver.SqlValue::Text(ob_id)),
      ("amount", @driver.SqlValue::Float(-1.2)),
      ("weight", @driver.SqlValue::Float(-0.4)),
      ("score", @driver.SqlValue::Int(3L)),
    ]),
    evs,
  )
  let _ = oracle_storage.create(
    @kernel.Cap::mint(),
    oracle_db,
    "Parcel",
    Map([
      ("box", @driver.SqlValue::Text(ob_id)),
      ("amount", @driver.SqlValue::Float(0.4)),
      ("weight", @driver.SqlValue::Float(0.4)),
      ("score", @driver.SqlValue::Int(1L)),
    ]),
    evs,
  )
  let _ = oracle_storage.create(
    @kernel.Cap::mint(),
    oracle_db,
    "Parcel",
    Map([
      ("box", @driver.SqlValue::Text(ob_id)),
      ("amount", @driver.SqlValue::Float(0.3)),
      ("weight", @driver.SqlValue::Float(0.3)),
      ("score", @driver.SqlValue::Int(1L)),
    ]),
    evs,
  )
  let _ = oracle_storage.create(
    @kernel.Cap::mint(),
    oracle_db,
    "Parcel",
    Map([
      ("box", @driver.SqlValue::Text(ob_id)),
      ("amount", @driver.SqlValue::Float(-0.6)),
      ("weight", @driver.SqlValue::Float(-0.6)),
      ("score", @driver.SqlValue::Int(1L)),
    ]),
    evs,
  )
  let oracle_ctrl = @runtime.Controller::new(
    oracle_schema,
    oracle_db,
    registry=@computations.builtin_computation_registry(oracle_schema),
  )
  oracle_ctrl.setup()
  assert_eq(
    ctrl
    .find_one("Box", @storage.MatchExp::Eq("id", @driver.SqlValue::Text(b_id)))
    .unwrap()
    .get("int_sum_frac"),
    oracle_ctrl
    .find_one("Box", @storage.MatchExp::Eq("id", @driver.SqlValue::Text(ob_id)))
    .unwrap()
    .get("int_sum_frac"),
  )
  assert_eq(
    ctrl
    .find_one("Box", @storage.MatchExp::Eq("id", @driver.SqlValue::Text(b_id)))
    .unwrap()
    .get("int_wsum_frac"),
    oracle_ctrl
    .find_one("Box", @storage.MatchExp::Eq("id", @driver.SqlValue::Text(ob_id)))
    .unwrap()
    .get("int_wsum_frac"),
  )
  oracle_db.close()

  // Strict ExecutionTrace assertions: ZERO full recomputations after Box creation!
  assert_eq(tr_sum.full_recompute_count(), full_sum_base)
  assert_eq(tr_wsum.full_recompute_count(), full_wsum_base)
  assert_true(tr_sum.incremental_count() >= 9)
  assert_true(tr_wsum.incremental_count() >= 9)
}

///|
async test "JoinTableLink Count with target.*/source.*/mixed/nested/FilteredEntity+link predicates and populated compute_full on SQLite" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  verify_join_table_filter_regression(db, "count")
  db.close()
}

///|
async test "JoinTableLink Count with target.*/source.*/mixed/nested/FilteredEntity+link predicates and populated compute_full on PostgreSQL" {
  @driver.with_isolated_pg_db("q04_c1_a1_jt", async fn(pg) {
    verify_join_table_filter_regression(pg, "count")
  })
}

///|
async test "JoinTableLink Summation/WeightedSummation target.*/source.*/mixed & Int-target fractional precision on SQLite" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  verify_join_table_filter_regression(db, "summation")
  db.close()
  let db2 : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  verify_int_target_fractional_sum_regression(db2)
  db2.close()
}

///|
async test "JoinTableLink Summation/WeightedSummation target.*/source.*/mixed & Int-target fractional precision on PostgreSQL" {
  @driver.with_isolated_pg_db("q04_c1_a2_jt", async fn(pg) {
    verify_join_table_filter_regression(pg, "summation")
  })
  @driver.with_isolated_pg_db("q04_c1_a2_int", async fn(pg) {
    verify_int_target_fractional_sum_regression(pg)
  })
}

///|
async test "JoinTableLink Average with target.*/source.*/mixed/FilteredEntity+link predicates and populated compute_full on SQLite" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  verify_join_table_filter_regression(db, "average")
  db.close()
}

///|
async test "JoinTableLink Average with target.*/source.*/mixed/FilteredEntity+link predicates and populated compute_full on PostgreSQL" {
  @driver.with_isolated_pg_db("q04_c1_a3_jt", async fn(pg) {
    verify_join_table_filter_regression(pg, "average")
  })
}

///|
/// Regression schema for colliding link vs FilteredEntity endpoint fields: forward (`SourceToTarget`) and reverse (`TargetToSource`)
/// `JoinTableLink` relations whose opposite endpoints are `FilteredEntity` views AND where
/// both the link table and the opposite entity declare colliding same-name fields (`active`, `score`).
fn build_d_c2_01_colliding_view_schema() -> @core.Schema raise Error {
  // Forward group: CollCart --(CollLine)--> ActiveCollSku (FilteredEntity over CollSku)
  let coll_sku = @core.Entity::new("CollSku", properties=[
    @core.Property::string("code", nullable=false),
    @core.Property::boolean("active", nullable=false),
    @core.Property::float("score", nullable=false),
    @core.Property::string("note", nullable=true),
  ])
  let active_coll_sku = @core.Entity::filtered(
    "ActiveCollSku",
    base_entity="CollSku",
    match_exp=@core.BoolExp::atom(
      "active",
      @core.MatchOp::Eq(Json::boolean(true)),
    ),
  )
  let coll_cart = @core.Entity::new("CollCart", properties=[
    @core.Property::string("name", nullable=false),
    // record_name = relation -> unprefixed `active` MUST read link.active (while enforcing ActiveCollSku!)
    @core.Property::int(
      "link_inactive_count",
      computation=Some(
        @core.ComputationSpec::Count(
          @core.CountSpec::new(
            record_name="CollLine",
            property_name=Some("lines"),
            match_exp=Some(
              @core.BoolExp::atom(
                "active",
                @core.MatchOp::Eq(Json::boolean(false)),
              ),
            ),
          ),
        ),
      ),
    ),
    // record_name = relation -> unprefixed `score` MUST read link.score
    @core.Property::float(
      "link_score_sum",
      computation=Some(
        @core.ComputationSpec::Summation({
          record_name: "CollLine",
          property_name: Some("lines"),
          value_field: "score",
          match_exp: None,
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    // record_name = relation -> weight `score` (link.score) * value `target.score` (target.score)
    @core.Property::float(
      "link_times_target_score",
      computation=Some(
        @core.ComputationSpec::WeightedSummation({
          record_name: "CollLine",
          property_name: Some("lines"),
          weight_field: "score",
          value_field: "target.score",
          match_exp: None,
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    // record_name = relation -> unprefixed `score` Average MUST read link.score
    @core.Property::float(
      "link_score_avg",
      computation=Some(
        @core.ComputationSpec::Average({
          record_name: "CollLine",
          property_name: Some("lines"),
          value_field: "score",
          match_exp: None,
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    // record_name = target view ActiveCollSku -> unprefixed `score` MUST read target.score
    @core.Property::float(
      "view_target_score_sum",
      computation=Some(
        @core.ComputationSpec::Summation({
          record_name: "ActiveCollSku",
          property_name: Some("lines"),
          value_field: "score",
          match_exp: None,
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    // record_name = base entity CollSku -> unprefixed `score` MUST read target.score
    @core.Property::float(
      "base_target_score_sum",
      computation=Some(
        @core.ComputationSpec::Summation({
          record_name: "CollSku",
          property_name: Some("lines"),
          value_field: "score",
          match_exp: None,
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
  ])
  let coll_line = @core.Relation::new(
    name=Some("CollLine"),
    source="CollCart",
    source_property="lines",
    target="ActiveCollSku",
    target_property="carts",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::boolean("active", nullable=false),
      @core.Property::float("score", nullable=false),
      @core.Property::string("note", nullable=true),
    ],
  )

  // Reverse group: PaidCollOrd (FilteredEntity over CollOrd) --(CollRevLine)--> CollProd
  let coll_ord = @core.Entity::new("CollOrd", properties=[
    @core.Property::string("code", nullable=false),
    @core.Property::boolean("paid", nullable=false),
    @core.Property::boolean("active", nullable=false),
    @core.Property::float("score", nullable=false),
    @core.Property::string("note", nullable=true),
  ])
  let paid_coll_ord = @core.Entity::filtered(
    "PaidCollOrd",
    base_entity="CollOrd",
    match_exp=@core.BoolExp::atom(
      "paid",
      @core.MatchOp::Eq(Json::boolean(true)),
    ),
  )
  let coll_prod = @core.Entity::new("CollProd", properties=[
    @core.Property::string("name", nullable=false),
    // Reverse TargetToSource with record_name = relation: unprefixed `active` reads link.active
    @core.Property::int(
      "rev_link_inactive_count",
      computation=Some(
        @core.ComputationSpec::Count(
          @core.CountSpec::new(
            record_name="CollRevLine",
            property_name=Some("paid_lines"),
            match_exp=Some(
              @core.BoolExp::atom(
                "active",
                @core.MatchOp::Eq(Json::boolean(false)),
              ),
            ),
          ),
        ),
      ),
    ),
    // Reverse TargetToSource with record_name = relation: unprefixed `score` reads link.score
    @core.Property::float(
      "rev_link_score_sum",
      computation=Some(
        @core.ComputationSpec::Summation({
          record_name: "CollRevLine",
          property_name: Some("paid_lines"),
          value_field: "score",
          match_exp: None,
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    // Reverse TargetToSource: link.score * source.score (3.0 * 10.0 = 30.0, NOT 100.0!)
    @core.Property::float(
      "rev_link_times_source_score",
      computation=Some(
        @core.ComputationSpec::WeightedSummation({
          record_name: "CollRevLine",
          property_name: Some("paid_lines"),
          weight_field: "score",
          value_field: "source.score",
          match_exp: None,
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    // Reverse TargetToSource: unprefixed `score` Average reads link.score
    @core.Property::float(
      "rev_link_score_avg",
      computation=Some(
        @core.ComputationSpec::Average({
          record_name: "CollRevLine",
          property_name: Some("paid_lines"),
          value_field: "score",
          match_exp: None,
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    // Reverse TargetToSource with record_name = source view PaidCollOrd: unprefixed `score` reads source.score
    @core.Property::float(
      "rev_view_source_score_sum",
      computation=Some(
        @core.ComputationSpec::Summation({
          record_name: "PaidCollOrd",
          property_name: Some("paid_lines"),
          value_field: "score",
          match_exp: None,
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
  ])
  let coll_rev_line = @core.Relation::new(
    name=Some("CollRevLine"),
    source="PaidCollOrd",
    source_property="prod_lines",
    target="CollProd",
    target_property="paid_lines",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::boolean("active", nullable=false),
      @core.Property::float("score", nullable=false),
      @core.Property::string("note", nullable=true),
    ],
  )

  @core.Schema::new(
    entities=[
      coll_sku, active_coll_sku, coll_cart, coll_ord, paid_coll_ord, coll_prod,
    ],
    relations=[coll_line, coll_rev_line],
  )
}

///|
async fn verify_d_c2_01_colliding_view_fields(
  driver : &@driver.DatabaseDriver,
  verify_kind : String,
) -> Unit {
  let schema = build_d_c2_01_colliding_view_schema()
  let tracer = @computations.ExecutionTraceBook::new()
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    registry=@computations.builtin_computation_registry(
      schema,
      tracer=Some(tracer),
    ),
  )
  ctrl.setup()

  let tr_fwd_cnt = tracer.get("CollCart.link_inactive_count").unwrap()
  let tr_fwd_sum = tracer.get("CollCart.link_score_sum").unwrap()
  let tr_fwd_w = tracer.get("CollCart.link_times_target_score").unwrap()
  let tr_fwd_avg = tracer.get("CollCart.link_score_avg").unwrap()
  let tr_fwd_vsum = tracer.get("CollCart.view_target_score_sum").unwrap()
  let tr_fwd_bsum = tracer.get("CollCart.base_target_score_sum").unwrap()
  let tr_rev_cnt = tracer.get("CollProd.rev_link_inactive_count").unwrap()
  let tr_rev_sum = tracer.get("CollProd.rev_link_score_sum").unwrap()
  let tr_rev_w = tracer.get("CollProd.rev_link_times_source_score").unwrap()
  let tr_rev_avg = tracer.get("CollProd.rev_link_score_avg").unwrap()
  let tr_rev_vsum = tracer.get("CollProd.rev_view_source_score_sum").unwrap()

  // Seed forward entities
  let sku1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "CollSku",
      Map([
        ("code", @driver.SqlValue::Text("S1")),
        ("active", @driver.SqlValue::Bool(true)),
        ("score", @driver.SqlValue::Float(100.0)),
      ]),
    )
  let cart1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("CollCart", Map([("name", @driver.SqlValue::Text("Cart1"))]))
  let sku1_id = sku1.id().unwrap()
  let cart1_id = cart1.id().unwrap()

  // Seed reverse entities
  let ord1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "CollOrd",
      Map([
        ("code", @driver.SqlValue::Text("O1")),
        ("paid", @driver.SqlValue::Bool(true)),
        ("active", @driver.SqlValue::Bool(true)),
        ("score", @driver.SqlValue::Float(10.0)),
      ]),
    )
  let prod1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("CollProd", Map([("name", @driver.SqlValue::Text("Prod1"))]))
  let ord1_id = ord1.id().unwrap()
  let prod1_id = prod1.id().unwrap()

  let full_fwd_cnt = tr_fwd_cnt.full_recompute_count()
  let full_fwd_sum = tr_fwd_sum.full_recompute_count()
  let full_fwd_w = tr_fwd_w.full_recompute_count()
  let full_fwd_avg = tr_fwd_avg.full_recompute_count()
  let full_fwd_vsum = tr_fwd_vsum.full_recompute_count()
  let full_fwd_bsum = tr_fwd_bsum.full_recompute_count()
  let full_rev_cnt = tr_rev_cnt.full_recompute_count()
  let full_rev_sum = tr_rev_sum.full_recompute_count()
  let full_rev_w = tr_rev_w.full_recompute_count()
  let full_rev_avg = tr_rev_avg.full_recompute_count()
  let full_rev_vsum = tr_rev_vsum.full_recompute_count()

  // Create forward link with link.active=false (target.active=true), link.score=7.0 (target.score=100.0)
  let fl1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "CollLine",
      cart1_id,
      sku1_id,
      properties=Map([
        ("active", @driver.SqlValue::Bool(false)),
        ("score", @driver.SqlValue::Float(7.0)),
      ]),
    )
  let fl1_id = fl1.id().unwrap()

  // Create reverse link with link.active=false (source.active=true), link.score=3.0 (source.score=10.0)
  let rl1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "CollRevLine",
      ord1_id,
      prod1_id,
      properties=Map([
        ("active", @driver.SqlValue::Bool(false)),
        ("score", @driver.SqlValue::Float(3.0)),
      ]),
    )
  let rl1_id = rl1.id().unwrap()

  // Verify initial values BEFORE any update (catches merge overwrite immediately!)
  let c_init = ctrl
    .find_one(
      "CollCart",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(cart1_id)),
    )
    .unwrap()
  let p_init = ctrl
    .find_one(
      "CollProd",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(prod1_id)),
    )
    .unwrap()
  if verify_kind == "count" {
    assert_eq(
      c_init.get("link_inactive_count"),
      Some(@driver.SqlValue::Int(1L)),
    )
    assert_eq(
      p_init.get("rev_link_inactive_count"),
      Some(@driver.SqlValue::Int(1L)),
    )
  } else if verify_kind == "summation" {
    assert_float_close(c_init.get("link_score_sum"), 7.0)
    assert_float_close(c_init.get("link_times_target_score"), 700.0)
    assert_float_close(c_init.get("view_target_score_sum"), 100.0)
    assert_float_close(c_init.get("base_target_score_sum"), 100.0)
    assert_float_close(p_init.get("rev_link_score_sum"), 3.0)
    assert_float_close(p_init.get("rev_link_times_source_score"), 30.0)
    assert_float_close(p_init.get("rev_view_source_score_sum"), 10.0)
  } else {
    assert_float_close(c_init.get("link_score_avg"), 7.0)
    assert_float_close(p_init.get("rev_link_score_avg"), 3.0)
  }

  // Update colliding LINK fields: fl1.score 7 -> 9, fl1.active false -> true -> false; rl1.score 3 -> 4
  // Must trigger incremental updates on relation-owned aggregates and Skip on target-owned aggregates!
  let vsum_skips_before = tr_fwd_vsum.skip_count()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_relation(
      "CollLine",
      fl1_id,
      Map([("score", @driver.SqlValue::Float(9.0))]),
    )
  assert_true(tr_fwd_vsum.skip_count() > vsum_skips_before)
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_relation(
      "CollLine",
      fl1_id,
      Map([("active", @driver.SqlValue::Bool(true))]),
    )
  if verify_kind == "count" {
    assert_eq(
      ctrl
      .find_one(
        "CollCart",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(cart1_id)),
      )
      .unwrap()
      .get("link_inactive_count"),
      Some(@driver.SqlValue::Int(0L)),
    )
  }
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_relation(
      "CollLine",
      fl1_id,
      Map([("active", @driver.SqlValue::Bool(false))]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_relation(
      "CollRevLine",
      rl1_id,
      Map([("score", @driver.SqlValue::Float(4.0))]),
    )

  // Update colliding TARGET/SOURCE fields: sku1.score 100 -> 50, ord1.score 10 -> 20
  // Must Skip on link-only `link_score_sum` & `rev_link_score_sum`, and increment on target/source aggregates!
  let fwd_sum_skips_before = tr_fwd_sum.skip_count()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "CollSku",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(sku1_id)),
      Map([("score", @driver.SqlValue::Float(50.0))]),
    )
  assert_true(tr_fwd_sum.skip_count() > fwd_sum_skips_before)
  let rev_sum_skips_before = tr_rev_sum.skip_count()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "CollOrd",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(ord1_id)),
      Map([("score", @driver.SqlValue::Float(20.0))]),
    )
  assert_true(tr_rev_sum.skip_count() > rev_sum_skips_before)

  // Unrelated note update -> Skip everywhere!
  let fwd_w_skips_before = tr_fwd_w.skip_count()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_relation(
      "CollLine",
      fl1_id,
      Map([("note", @driver.SqlValue::Text("noop"))]),
    )
  assert_true(tr_fwd_w.skip_count() > fwd_w_skips_before)

  // View exit & re-entry: sku1 exits ActiveCollSku (active: true -> false) -> all forward values drop to 0,
  // then re-enters (false -> true) -> all forward values restore accurately!
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "CollSku",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(sku1_id)),
      Map([("active", @driver.SqlValue::Bool(false))]),
    )
  let c_out = ctrl
    .find_one(
      "CollCart",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(cart1_id)),
    )
    .unwrap()
  assert_eq(c_out.get("link_inactive_count"), Some(@driver.SqlValue::Int(0L)))
  assert_float_close(c_out.get("link_score_sum"), 0.0)
  assert_float_close(c_out.get("link_times_target_score"), 0.0)
  assert_float_close(c_out.get("link_score_avg"), 0.0)
  assert_float_close(c_out.get("view_target_score_sum"), 0.0)
  assert_float_close(c_out.get("base_target_score_sum"), 0.0)

  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "CollSku",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(sku1_id)),
      Map([("active", @driver.SqlValue::Bool(true))]),
    )
  // Also test reverse view exit & re-entry (ord1.paid: true -> false -> true)
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "CollOrd",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(ord1_id)),
      Map([("paid", @driver.SqlValue::Bool(false))]),
    )
  assert_float_close(
    ctrl
    .find_one(
      "CollProd",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(prod1_id)),
    )
    .unwrap()
    .get("rev_link_times_source_score"),
    0.0,
  )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "CollOrd",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(ord1_id)),
      Map([("paid", @driver.SqlValue::Bool(true))]),
    )

  let c_fin = ctrl
    .find_one(
      "CollCart",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(cart1_id)),
    )
    .unwrap()
  let p_fin = ctrl
    .find_one(
      "CollProd",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(prod1_id)),
    )
    .unwrap()

  // Final expected values:
  // Forward: fl1(active=false, score=9.0) -> sku1(active=true, score=50.0)
  // Reverse: rl1(active=false, score=4.0) <- ord1(paid=true, active=true, score=20.0)
  if verify_kind == "count" {
    assert_eq(c_fin.get("link_inactive_count"), Some(@driver.SqlValue::Int(1L)))
    assert_eq(
      p_fin.get("rev_link_inactive_count"),
      Some(@driver.SqlValue::Int(1L)),
    )
    assert_eq(tr_fwd_cnt.full_recompute_count(), full_fwd_cnt)
    assert_eq(tr_rev_cnt.full_recompute_count(), full_rev_cnt)
    assert_true(tr_fwd_cnt.incremental_count() >= 5)
    assert_true(tr_rev_cnt.incremental_count() >= 3)
  } else if verify_kind == "summation" {
    assert_float_close(c_fin.get("link_score_sum"), 9.0)
    assert_float_close(c_fin.get("link_times_target_score"), 450.0)
    assert_float_close(c_fin.get("view_target_score_sum"), 50.0)
    assert_float_close(c_fin.get("base_target_score_sum"), 50.0)
    assert_float_close(p_fin.get("rev_link_score_sum"), 4.0)
    assert_float_close(p_fin.get("rev_link_times_source_score"), 80.0)
    assert_float_close(p_fin.get("rev_view_source_score_sum"), 20.0)
    assert_eq(tr_fwd_sum.full_recompute_count(), full_fwd_sum)
    assert_eq(tr_fwd_w.full_recompute_count(), full_fwd_w)
    assert_eq(tr_fwd_vsum.full_recompute_count(), full_fwd_vsum)
    assert_eq(tr_fwd_bsum.full_recompute_count(), full_fwd_bsum)
    assert_eq(tr_rev_sum.full_recompute_count(), full_rev_sum)
    assert_eq(tr_rev_w.full_recompute_count(), full_rev_w)
    assert_eq(tr_rev_vsum.full_recompute_count(), full_rev_vsum)
    assert_true(tr_fwd_sum.incremental_count() >= 4)
    assert_true(tr_fwd_w.incremental_count() >= 5)
    assert_true(tr_rev_sum.incremental_count() >= 4)
    assert_true(tr_rev_w.incremental_count() >= 5)
  } else {
    assert_float_close(c_fin.get("link_score_avg"), 9.0)
    assert_float_close(p_fin.get("rev_link_score_avg"), 4.0)
    assert_eq(tr_fwd_avg.full_recompute_count(), full_fwd_avg)
    assert_eq(tr_rev_avg.full_recompute_count(), full_rev_avg)
    assert_true(tr_fwd_avg.incremental_count() >= 4)
    assert_true(tr_rev_avg.incremental_count() >= 4)
  }

  // Reconcile against populated-DB compute_full oracle
  let oracle_db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let oracle_schema = build_d_c2_01_colliding_view_schema()
  let oracle_storage = @storage.ERStorage::new(
    oracle_schema,
    oracle_db.dialect(),
  )
  oracle_storage.setup(oracle_db)
  let evs : Array[@storage.RecordMutationEvent] = []
  let osku = oracle_storage.create(
    @kernel.Cap::mint(),
    oracle_db,
    "CollSku",
    Map([
      ("code", @driver.SqlValue::Text("S1")),
      ("active", @driver.SqlValue::Bool(true)),
      ("score", @driver.SqlValue::Float(50.0)),
    ]),
    evs,
  )
  let ocart = oracle_storage.create(
    @kernel.Cap::mint(),
    oracle_db,
    "CollCart",
    Map([("name", @driver.SqlValue::Text("Cart1"))]),
    evs,
  )
  let _ = oracle_storage.create_relation(
    @kernel.Cap::mint(),
    oracle_db,
    "CollLine",
    ocart.id().unwrap(),
    osku.id().unwrap(),
    evs,
    properties=Map([
      ("active", @driver.SqlValue::Bool(false)),
      ("score", @driver.SqlValue::Float(9.0)),
      ("note", @driver.SqlValue::Text("noop")),
    ]),
  )
  let oord = oracle_storage.create(
    @kernel.Cap::mint(),
    oracle_db,
    "CollOrd",
    Map([
      ("code", @driver.SqlValue::Text("O1")),
      ("paid", @driver.SqlValue::Bool(true)),
      ("active", @driver.SqlValue::Bool(true)),
      ("score", @driver.SqlValue::Float(20.0)),
    ]),
    evs,
  )
  let oprod = oracle_storage.create(
    @kernel.Cap::mint(),
    oracle_db,
    "CollProd",
    Map([("name", @driver.SqlValue::Text("Prod1"))]),
    evs,
  )
  let _ = oracle_storage.create_relation(
    @kernel.Cap::mint(),
    oracle_db,
    "CollRevLine",
    oord.id().unwrap(),
    oprod.id().unwrap(),
    evs,
    properties=Map([
      ("active", @driver.SqlValue::Bool(false)),
      ("score", @driver.SqlValue::Float(4.0)),
    ]),
  )
  let oracle_ctrl = @runtime.Controller::new(
    oracle_schema,
    oracle_db,
    registry=@computations.builtin_computation_registry(oracle_schema),
  )
  oracle_ctrl.setup()
  let oc_fin = oracle_ctrl
    .find_one(
      "CollCart",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(ocart.id().unwrap())),
    )
    .unwrap()
  let op_fin = oracle_ctrl
    .find_one(
      "CollProd",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(oprod.id().unwrap())),
    )
    .unwrap()
  assert_eq(c_fin.get("link_inactive_count"), oc_fin.get("link_inactive_count"))
  assert_eq(c_fin.get("link_score_sum"), oc_fin.get("link_score_sum"))
  assert_eq(
    c_fin.get("link_times_target_score"),
    oc_fin.get("link_times_target_score"),
  )
  assert_eq(c_fin.get("link_score_avg"), oc_fin.get("link_score_avg"))
  assert_eq(
    c_fin.get("view_target_score_sum"),
    oc_fin.get("view_target_score_sum"),
  )
  assert_eq(
    c_fin.get("base_target_score_sum"),
    oc_fin.get("base_target_score_sum"),
  )
  assert_eq(
    p_fin.get("rev_link_inactive_count"),
    op_fin.get("rev_link_inactive_count"),
  )
  assert_eq(p_fin.get("rev_link_score_sum"), op_fin.get("rev_link_score_sum"))
  assert_eq(
    p_fin.get("rev_link_times_source_score"),
    op_fin.get("rev_link_times_source_score"),
  )
  assert_eq(p_fin.get("rev_link_score_avg"), op_fin.get("rev_link_score_avg"))
  assert_eq(
    p_fin.get("rev_view_source_score_sum"),
    op_fin.get("rev_view_source_score_sum"),
  )
  oracle_db.close()
}

///|
async test "colliding link vs FilteredEntity-view endpoint fields on Count (SQLite)" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  verify_d_c2_01_colliding_view_fields(db, "count")
  db.close()
}

///|
async test "colliding link vs FilteredEntity-view endpoint fields on Count (PostgreSQL)" {
  @driver.with_isolated_pg_db("q04_c1_a1_c201", async fn(pg) {
    verify_d_c2_01_colliding_view_fields(pg, "count")
  })
}

///|
async test "colliding link vs FilteredEntity-view endpoint fields on Summation & WeightedSummation (SQLite)" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  verify_d_c2_01_colliding_view_fields(db, "summation")
  db.close()
}

///|
async test "colliding link vs FilteredEntity-view endpoint fields on Summation & WeightedSummation (PostgreSQL)" {
  @driver.with_isolated_pg_db("q04_c1_a2_c201", async fn(pg) {
    verify_d_c2_01_colliding_view_fields(pg, "summation")
  })
}

///|
async test "colliding link vs FilteredEntity-view endpoint fields on Average (SQLite)" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  verify_d_c2_01_colliding_view_fields(db, "average")
  db.close()
}

///|
async test "colliding link vs FilteredEntity-view endpoint fields on Average (PostgreSQL)" {
  @driver.with_isolated_pg_db("q04_c1_a3_c201", async fn(pg) {
    verify_d_c2_01_colliding_view_fields(pg, "average")
  })
}
