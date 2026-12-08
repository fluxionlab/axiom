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
/// Builds the comprehensive `Q04-C1-A1` Count schema covering:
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
/// Runs the full `Q04-C1-A1` Count scenario on `driver` and reconciles every derived value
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
  let p1 = ctrl.create_fact(
    "Person",
    Map([("name", @driver.SqlValue::Text("Alice"))]),
  )
  let b1 = ctrl.create_fact(
    "Bot",
    Map([("name", @driver.SqlValue::Text("HelperBot"))]),
  )
  let badge1 = ctrl.create_fact(
    "Badge",
    Map([("label", @driver.SqlValue::Text("Gold"))]),
  )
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
  let _ = ctrl.update_fact(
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
  let follow1 = ctrl.create_relation(
    "Follow",
    p1_id,
    b1_id,
    properties=Map([("strength", @driver.SqlValue::Int(3L))]),
  )
  let follow1_id = follow1.id().unwrap()
  let _ = ctrl.create_relation(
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
    ctrl.storage
    .find_relation_by_id(driver, "Follow", follow1_id)
    .unwrap()
    .get("global_actor_snapshot"),
    Some(@driver.SqlValue::Int(2L)),
  )

  // Adding a third Actor must incrementally update Follow.global_actor_snapshot 2 -> 3!
  let follow_snap_full_base = tr_follow_snap.full_recompute_count()
  let p2 = ctrl.create_fact(
    "Person",
    Map([("name", @driver.SqlValue::Text("Bob"))]),
  )
  let p2_id = p2.id().unwrap()
  assert_eq(
    ctrl.storage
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
  let _ = ctrl.update_relation(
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
  let _ = ctrl.create_relation("Friendship", p1_id, b1_id)
  let _ = ctrl.create_relation("Friendship", p1_id, p1_id)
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
  let o1 = ctrl.create_fact(
    "Org",
    Map([("name", @driver.SqlValue::Text("Acme"))]),
  )
  let o2 = ctrl.create_fact(
    "Org",
    Map([("name", @driver.SqlValue::Text("Beta"))]),
  )
  let o1_id = o1.id().unwrap()
  let o2_id = o2.id().unwrap()
  let t1 = ctrl.create_fact(
    "Team",
    Map([
      ("name", @driver.SqlValue::Text("Core")),
      ("org", @driver.SqlValue::Text(o1_id)),
    ]),
  )
  let t2 = ctrl.create_fact(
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

  let post1 = ctrl.create_fact(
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
  let _ = ctrl.update_fact(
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
  let _ = ctrl.update_fact(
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
    oracle_db,
    "Badge",
    Map([("label", @driver.SqlValue::Text("Gold"))]),
    evs,
  )
  let op1 = oracle_storage.create(
    oracle_db,
    "Person",
    Map([
      ("name", @driver.SqlValue::Text("Alice")),
      ("badge", @driver.SqlValue::Text(ob1.id().unwrap())),
    ]),
    evs,
  )
  let op2 = oracle_storage.create(
    oracle_db,
    "Person",
    Map([("name", @driver.SqlValue::Text("Bob"))]),
    evs,
  )
  let obot = oracle_storage.create(
    oracle_db,
    "Bot",
    Map([("name", @driver.SqlValue::Text("HelperBot"))]),
    evs,
  )
  let _ = oracle_storage.create_relation(
    oracle_db,
    "Follow",
    op1.id().unwrap(),
    obot.id().unwrap(),
    evs,
    properties=Map([("strength", @driver.SqlValue::Int(7L))]),
  )
  let _ = oracle_storage.create_relation(
    oracle_db,
    "Endorse",
    op1.id().unwrap(),
    obot.id().unwrap(),
    evs,
    properties=Map([("strength", @driver.SqlValue::Int(8L))]),
  )
  let _ = oracle_storage.create_relation(
    oracle_db,
    "Friendship",
    op1.id().unwrap(),
    obot.id().unwrap(),
    evs,
  )
  let _ = oracle_storage.create_relation(
    oracle_db,
    "Friendship",
    op1.id().unwrap(),
    op1.id().unwrap(),
    evs,
  )
  let oo1 = oracle_storage.create(
    oracle_db,
    "Org",
    Map([("name", @driver.SqlValue::Text("Acme"))]),
    evs,
  )
  let oo2 = oracle_storage.create(
    oracle_db,
    "Org",
    Map([("name", @driver.SqlValue::Text("Beta"))]),
    evs,
  )
  let _ = oracle_storage.create(
    oracle_db,
    "Team",
    Map([
      ("name", @driver.SqlValue::Text("Core")),
      ("org", @driver.SqlValue::Text(oo1.id().unwrap())),
    ]),
    evs,
  )
  let ot2 = oracle_storage.create(
    oracle_db,
    "Team",
    Map([
      ("name", @driver.SqlValue::Text("Labs")),
      ("org", @driver.SqlValue::Text(oo2.id().unwrap())),
    ]),
    evs,
  )
  let _ = oracle_storage.create(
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
async test "[Q04-C1-A1] Count across full scopes, relation-hosted property, views, symmetric relations, and 3-level agg-over-agg on SQLite" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  verify_q04_c1_a1_count_suite(db)
  db.close()
}

///|
async test "[Q04-C1-A1] Count across full scopes, relation-hosted property, views, symmetric relations, and 3-level agg-over-agg on PostgreSQL" {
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

  let c1 = ctrl.create_fact(
    "Customer",
    Map([("name", @driver.SqlValue::Text("Alice"))]),
  )
  let c2 = ctrl.create_fact(
    "Customer",
    Map([("name", @driver.SqlValue::Text("Bob"))]),
  )
  let tier1 = ctrl.create_fact(
    "ShippingTier",
    Map([
      ("code", @driver.SqlValue::Text("EXPRESS")),
      ("base_fee", @driver.SqlValue::Float(12.5)),
    ]),
  )
  let tier2 = ctrl.create_fact(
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

  let o1 = ctrl.create_fact(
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

  let p1 = ctrl.create_fact(
    "Product",
    Map([
      ("sku", @driver.SqlValue::Text("SKU-A")),
      ("price", @driver.SqlValue::Float(10.0)),
    ]),
  )
  let p2 = ctrl.create_fact(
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
  let l1 = ctrl.create_relation(
    "OrderItem",
    o1_id,
    p1_id,
    properties=Map([
      ("qty", @driver.SqlValue::Int(2L)),
      ("discount", @driver.SqlValue::Float(1.5)),
    ]),
  )
  let l2 = ctrl.create_relation(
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
  let _ = ctrl.update_fact(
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
  let _ = ctrl.update_fact(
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
  let _ = ctrl.update_fact(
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
  let _ = ctrl.update_fact(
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
  let _ = ctrl.update_fact(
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
  let _ = ctrl.delete_fact(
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
  let _ = ctrl.update_fact(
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
  let _ = ctrl.update_relation(
    "OrderItem",
    l1_id,
    Map([("qty", @driver.SqlValue::Int(4L))]),
  )
  let _ = ctrl.update_fact(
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
  let _ = ctrl.update_fact(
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
  let p_dirty = ctrl.create_fact(
    "Product",
    Map([
      ("sku", @driver.SqlValue::Text("SKU-DIRTY")),
      ("price", @driver.SqlValue::Float(nan_val)),
    ]),
  )
  let p_dirty_id = p_dirty.id().unwrap()
  assert_float_close(ctrl.get_global_value("global_custom_sum"), 40.0)
  let _ = ctrl.update_fact(
    "Product",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p_dirty_id)),
    Map([("price", @driver.SqlValue::Float(inf_val))]),
  )
  assert_float_close(ctrl.get_global_value("global_custom_sum"), 40.0)
  let _ = ctrl.update_fact(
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
async test "[Q04-C1-A2] Summation & WeightedSummation across global/property/join-table/callbacks/NULL-as-0 and strict Incremental trace on SQLite" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  verify_q04_c1_a2_summation_suite(db)
  db.close()
}

///|
async test "[Q04-C1-A2] Summation & WeightedSummation across global/property/join-table/callbacks/NULL-as-0 and strict Incremental trace on PostgreSQL" {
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
  reg.register_handle(active_avg_handle)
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

  // Verify _RealDictionary_ transactional state key exists under D-01 namespace
  assert_true(
    ctrl.get_global_value("__axiom_avg__:global:global_avg_score:__global__")
    is Some(_),
  )

  let c1 = ctrl.create_fact(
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
  let s1 = ctrl.create_fact(
    "Submission",
    Map([
      ("course", @driver.SqlValue::Text(c1_id)),
      ("score", @driver.SqlValue::Float(10.0)),
      ("graded", @driver.SqlValue::Bool(true)),
    ]),
  )
  let s2 = ctrl.create_fact(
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
  let s3 = ctrl.create_fact(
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
  let _ = ctrl.update_fact(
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
  let s_null = ctrl.create_fact(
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
    "__axiom_avg__:Course.avg_score:" + c1_id,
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
    ctrl.get_global_value("__axiom_avg__:Course.avg_score:" + c1_id),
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
  let r1 = ctrl.create_fact(
    "Reviewer",
    Map([
      ("name", @driver.SqlValue::Text("R1")),
      ("rating", @driver.SqlValue::Float(4.0)),
    ]),
  )
  let r2 = ctrl.create_fact(
    "Reviewer",
    Map([
      ("name", @driver.SqlValue::Text("R2")),
      ("rating", @driver.SqlValue::Null),
    ]),
  )
  let r1_id = r1.id().unwrap()
  let r2_id = r2.id().unwrap()
  let _ = ctrl.create_relation("CourseReviewers", c1_id, r1_id)
  let _ = ctrl.create_relation("CourseReviewers", c1_id, r2_id)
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
  let _ = ctrl.update_fact(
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
  let _ = ctrl.delete_relation("CourseReviewers", c1_id, r1_id)
  let _ = ctrl.delete_relation("CourseReviewers", c1_id, r2_id)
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
  let _ = ctrl.delete_fact("Submission", @storage.MatchExp::All)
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
  let d1 = ctrl.create_fact(
    "Submission",
    Map([
      ("course", @driver.SqlValue::Text(c1_id)),
      ("score", @driver.SqlValue::Float(0.1)),
      ("graded", @driver.SqlValue::Bool(true)),
    ]),
  )
  let d2 = ctrl.create_fact(
    "Submission",
    Map([
      ("course", @driver.SqlValue::Text(c1_id)),
      ("score", @driver.SqlValue::Float(0.2)),
      ("graded", @driver.SqlValue::Bool(true)),
    ]),
  )
  let _ = ctrl.delete_fact(
    "Submission",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text(d1.id().unwrap())),
  )
  let _ = ctrl.delete_fact(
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
  let n_first = ctrl.create_fact(
    "Submission",
    Map([
      ("course", @driver.SqlValue::Text(c1_id)),
      ("score", @driver.SqlValue::Null),
      ("graded", @driver.SqlValue::Bool(true)),
    ]),
  )
  assert_float_close(ctrl.get_global_value("global_avg_score"), 0.0)
  let ten_second = ctrl.create_fact(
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
  let _ = ctrl.delete_fact(
    "Submission",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text(n_first.id().unwrap())),
  )
  let _ = ctrl.delete_fact(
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
async test "[Q04-C1-A3] Average transactional sum/count persistence, atomic rollback, NULL-as-0 denominator, empty-set & strict Incremental trace on SQLite" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  verify_q04_c1_a3_average_suite(db)
  db.close()
}

///|
async test "[Q04-C1-A3] Average transactional sum/count persistence, atomic rollback, NULL-as-0 denominator, empty-set & strict Incremental trace on PostgreSQL" {
  @driver.with_isolated_pg_db("q04_c1_a3", async fn(pg) {
    verify_q04_c1_a3_average_suite(pg)
  })
}
